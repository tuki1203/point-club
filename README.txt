POINT CLUB｜線上集點網站

內容
- index.html：網站前端（控制端與使用者端）
- schema.sql：Supabase 資料庫結構、權限政策及核准交易函式

重要：這是一份可部署的網站專案原型。需要先建立 Supabase 專案並設定環境資料，才會有真正的線上帳號及跨裝置同步；目前尚未替你建立 Supabase 專案或代填金鑰。

一、建立 Supabase 專案
1. 到 https://supabase.com 建立專案。
2. 在專案的 SQL Editor 開啟 schema.sql，完整貼上並執行。
3. 到 Project Settings → API，複製 Project URL 與 anon/public key。
4. 編輯 index.html 最前方的兩行：
   const SUPABASE_URL='YOUR_SUPABASE_URL';
   const SUPABASE_ANON_KEY='YOUR_SUPABASE_ANON_KEY';
   把字串替換成自己的 URL 與 anon key。
   絕對不要把 service_role key 放進網站前端。

二、建立唯一管理員
1. 先從網站註冊你自己的管理員帳號，並完成 Email 驗證、登入一次。
2. 在 Supabase → SQL Editor 執行以下 SQL，將 <YOUR_USER_UUID> 換成 Authentication → Users 裡該帳號的 UID：

   update public.profiles set role='admin' where id='<YOUR_USER_UUID>';

3. 不要把管理員權限開放給一般使用者。其他註冊帳號預設都是 user。管理員角色變更由 SQL Dashboard 執行，網站 API 不能自行授權其他管理員。

三、部署網站
- 將 index.html 放到靜態網站託管服務，例如 Netlify、Vercel 或 Cloudflare Pages。
- 網站必須透過 HTTPS 網址開啟，勿只用本機檔案方式測試跨裝置功能。
- 在 Supabase Authentication 設定 Site URL 與允許的 Redirect URLs，填入實際網站網址。
- 若不想使用 Email 驗證，可在 Supabase Authentication 的 Email provider 設定中調整；正式使用建議保留驗證。

四、使用方式
- 管理員登入後會看到「控制端」頁籤，可新增/下架/刪除集點項目與獎品，編輯規則及對話連結，審核申請並查看使用者清單。
- 一般使用者登入後只能看見自己的點數、申請與紀錄。
- 使用者提出集點或兌換申請後，管理員在控制端核准或拒絕。核准點數變更由資料庫函式以交易方式處理。

安全與限制提醒
- 前端的 anon key 是公開用途金鑰，資料安全依賴資料庫 RLS 政策；不要使用 service_role key。
- 本版提供單一管理員角色，但尚未加入管理員邀請/重設流程、完整稽核報表、使用者自行修改名稱介面、圖片上傳或防濫用 CAPTCHA。
- 集點申請可由使用者提出，請管理員核對實際活動後再核准。
- 上線前請用一般使用者帳號測試，確認無法讀取他人資料或執行管理操作。
