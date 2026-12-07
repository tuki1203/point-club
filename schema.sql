-- Point Club database schema for Supabase
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  points integer not null default 0 check (points >= 0),
  role text not null default 'user' check (role in ('user','admin')),
  created_at timestamptz not null default now()
);

create table if not exists public.point_items (
  id uuid primary key default gen_random_uuid(), title text not null,
  description text default '', points integer not null check(points > 0),
  category text default '', active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.rewards (
  id uuid primary key default gen_random_uuid(), title text not null,
  description text default '', cost integer not null check(cost > 0),
  stock integer check(stock is null or stock >= 0), active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.site_settings (
  key text primary key, value text not null default ''
);
create table if not exists public.point_requests (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id),
  item_id uuid references public.point_items(id) on delete set null,
  item_title text not null, points integer not null check(points > 0), note text default '',
  status text not null default 'pending' check(status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(), reviewed_at timestamptz
);
create table if not exists public.redemptions (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id),
  reward_id uuid references public.rewards(id) on delete set null,
  reward_title text not null, cost integer not null check(cost > 0),
  status text not null default 'pending' check(status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(), reviewed_at timestamptz
);
create table if not exists public.point_transactions (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id),
  amount integer not null, reason text not null, reference_id uuid,
  created_at timestamptz not null default now()
);

create or replace function public.new_profile_for_user() returns trigger language plpgsql security definer set search_path=public as $$
begin
 insert into public.profiles(id,display_name) values(new.id,coalesce(new.raw_user_meta_data->>'display_name','')) on conflict(id) do nothing;
 return new;
end; $$;
drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile after insert on auth.users for each row execute procedure public.new_profile_for_user();

create or replace function public.is_admin() returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.profiles where id=auth.uid() and role='admin');
$$;

-- Admin-only review. Point changes and request status updates occur atomically.
create or replace function public.admin_review_request(p_table text,p_request_id uuid,p_decision text)
returns void language plpgsql security definer set search_path=public as $$
declare r record;
begin
 if not public.is_admin() then raise exception 'Only the administrator can review requests'; end if;
 if p_decision not in ('approve','reject') then raise exception 'Invalid decision'; end if;
 if p_table='point_requests' then
   select * into r from public.point_requests where id=p_request_id for update;
   if not found or r.status<>'pending' then raise exception 'Request not found or already reviewed'; end if;
   update public.point_requests set status=case when p_decision='approve' then 'approved' else 'rejected' end, reviewed_at=now() where id=p_request_id;
   if p_decision='approve' then
     update public.profiles set points=points+r.points where id=r.user_id;
     insert into public.point_transactions(user_id,amount,reason,reference_id) values(r.user_id,r.points,'集點核准：'||r.item_title,r.id);
   end if;
 elsif p_table='redemptions' then
   select * into r from public.redemptions where id=p_request_id for update;
   if not found or r.status<>'pending' then raise exception 'Request not found or already reviewed'; end if;
   if p_decision='approve' then
     update public.profiles set points=points-r.cost where id=r.user_id and points>=r.cost;
     if not found then raise exception 'User has insufficient points'; end if;
     if r.reward_id is not null then
       update public.rewards set stock=stock-1 where id=r.reward_id and (stock is null or stock>0);
       if not found then raise exception 'Reward is out of stock'; end if;
     end if;
     insert into public.point_transactions(user_id,amount,reason,reference_id) values(r.user_id,-r.cost,'兌換核准：'||r.reward_title,r.id);
   end if;
   update public.redemptions set status=case when p_decision='approve' then 'approved' else 'rejected' end, reviewed_at=now() where id=p_request_id;
 else raise exception 'Invalid request table'; end if;
end; $$;
revoke all on function public.admin_review_request(text,uuid,text) from public;
grant execute on function public.admin_review_request(text,uuid,text) to authenticated;

alter table public.profiles enable row level security;
alter table public.point_items enable row level security;
alter table public.rewards enable row level security;
alter table public.site_settings enable row level security;
alter table public.point_requests enable row level security;
alter table public.redemptions enable row level security;
alter table public.point_transactions enable row level security;

drop policy if exists "profile read self or admin" on public.profiles;
create policy "profile read self or admin" on public.profiles for select to authenticated using(id=auth.uid() or public.is_admin());
drop policy if exists "admin update profiles" on public.profiles;
create policy "admin update profiles" on public.profiles for update to authenticated using(public.is_admin()) with check(public.is_admin());

drop policy if exists "read active point items or admin" on public.point_items;
create policy "read active point items or admin" on public.point_items for select to authenticated using(active or public.is_admin());
drop policy if exists "admin manage point items" on public.point_items;
create policy "admin manage point items" on public.point_items for all to authenticated using(public.is_admin()) with check(public.is_admin());
drop policy if exists "read active rewards or admin" on public.rewards;
create policy "read active rewards or admin" on public.rewards for select to authenticated using(active or public.is_admin());
drop policy if exists "admin manage rewards" on public.rewards;
create policy "admin manage rewards" on public.rewards for all to authenticated using(public.is_admin()) with check(public.is_admin());
drop policy if exists "read settings" on public.site_settings;
create policy "read settings" on public.site_settings for select to authenticated using(true);
drop policy if exists "admin manage settings" on public.site_settings;
create policy "admin manage settings" on public.site_settings for all to authenticated using(public.is_admin()) with check(public.is_admin());

drop policy if exists "users create own point requests" on public.point_requests;
create policy "users create own point requests" on public.point_requests for insert to authenticated with check(user_id=auth.uid() and status='pending');
drop policy if exists "users read own point requests or admin" on public.point_requests;
create policy "users read own point requests or admin" on public.point_requests for select to authenticated using(user_id=auth.uid() or public.is_admin());
drop policy if exists "admin manage point requests" on public.point_requests;
create policy "admin manage point requests" on public.point_requests for all to authenticated using(public.is_admin()) with check(public.is_admin());

drop policy if exists "users create own redemptions" on public.redemptions;
create policy "users create own redemptions" on public.redemptions for insert to authenticated with check(user_id=auth.uid() and status='pending');
drop policy if exists "users read own redemptions or admin" on public.redemptions;
create policy "users read own redemptions or admin" on public.redemptions for select to authenticated using(user_id=auth.uid() or public.is_admin());
drop policy if exists "admin manage redemptions" on public.redemptions;
create policy "admin manage redemptions" on public.redemptions for all to authenticated using(public.is_admin()) with check(public.is_admin());

drop policy if exists "users read own transactions or admin" on public.point_transactions;
create policy "users read own transactions or admin" on public.point_transactions for select to authenticated using(user_id=auth.uid() or public.is_admin());

-- Realtime publication for live data refresh (safe to run repeatedly).
do $$ begin
  alter publication supabase_realtime add table public.point_items;
exception when duplicate_object then null; when others then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.rewards;
exception when duplicate_object then null; when others then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.site_settings;
exception when duplicate_object then null; when others then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.profiles;
exception when duplicate_object then null; when others then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.point_requests;
exception when duplicate_object then null; when others then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.redemptions;
exception when duplicate_object then null; when others then null; end $$;

-- Never trust client-supplied point amounts or redemption costs.
-- Derive the values from the active catalogue on insert.
create or replace function public.validate_user_request()
returns trigger language plpgsql security definer set search_path=public as $$
declare item_row record;
begin
 if new.user_id <> auth.uid() then raise exception 'Cannot submit for another user'; end if;
 if tg_table_name='point_requests' then
   select * into item_row from public.point_items where id=new.item_id and active=true;
   if not found then raise exception 'Point item is unavailable'; end if;
   new.item_title := item_row.title;
   new.points := item_row.points;
   new.status := 'pending';
 elsif tg_table_name='redemptions' then
   select * into item_row from public.rewards where id=new.reward_id and active=true;
   if not found then raise exception 'Reward is unavailable'; end if;
   if item_row.stock is not null and item_row.stock <= 0 then raise exception 'Reward is out of stock'; end if;
   new.reward_title := item_row.title;
   new.cost := item_row.cost;
   new.status := 'pending';
 end if;
 return new;
end; $$;
drop trigger if exists validate_point_request on public.point_requests;
create trigger validate_point_request before insert on public.point_requests for each row execute function public.validate_user_request();
drop trigger if exists validate_redemption_request on public.redemptions;
create trigger validate_redemption_request before insert on public.redemptions for each row execute function public.validate_user_request();

-- Keep the one-admin setup deliberate: role changes are performed only from
-- the Supabase SQL dashboard by the project owner, not from the website API.
create or replace function public.prevent_role_change_from_client()
returns trigger language plpgsql as $$
begin
 if new.role is distinct from old.role and current_user not in ('postgres','supabase_admin') then
   raise exception 'Role changes must be performed by the project owner in the SQL dashboard';
 end if;
 return new;
end; $$;
drop trigger if exists profiles_role_guard on public.profiles;
create trigger profiles_role_guard before update of role on public.profiles
for each row execute function public.prevent_role_change_from_client();
