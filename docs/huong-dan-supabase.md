# Hướng dẫn cài Supabase thử nghiệm (`ke-hoach-sx-dev`)

Làm lần lượt từ bước 1 đến bước 6. Mỗi bước có phần **Kết quả đúng** để bạn tự kiểm tra.

> **Quy tắc an toàn**
> - Chỉ làm trên project **ke-hoach-sx-dev** của bạn. Không mở hay kết nối tới cơ sở dữ liệu của hệ thống Tiến độ SX cũ.
> - Trình duyệt chỉ được dùng **publishable key**. **Secret key** (`sb_secret_...`) và **service_role** tuyệt đối không dán vào `.env.local`, không gửi qua chat, không đưa lên git.

## Bước 1: lấy địa chỉ và khóa cho phần mềm

1. Vào https://supabase.com/dashboard, mở project **ke-hoach-sx-dev**.
2. Bấm nút **Connect** ở thanh trên cùng, hoặc vào **Project Settings › Data API**. Chép **Project URL**, có dạng `https://xxxx.supabase.co`.
3. Vào **Project Settings › API Keys**. Chép **Publishable key**, có dạng `sb_publishable_...`.
   - Nếu chỉ thấy "Legacy API keys" thì dùng khóa **anon public**. Không dùng khóa service_role.
4. Ở thư mục dự án, tạo file `.env.local` nằm cạnh `package.json`, với nội dung:

   ```
   NEXT_PUBLIC_SUPABASE_URL=https://xxxx.supabase.co
   NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=sb_publishable_...
   ```

   Git đã được cấu hình bỏ qua file `.env.local`, nên file này không bị commit. Phần mềm sẽ bắt đầu đọc hai biến này từ Mốc 1.

**Kết quả đúng:** file `.env.local` có đúng 2 dòng trên, và không có khóa `sb_secret_`.

## Bước 2: cấu hình đăng nhập

Vào **Authentication › Sign In / Providers**:

1. **Email:** để **bật**.
2. **Allow new users to sign up:** **TẮT**. Tài khoản chỉ do quản trị viên tạo trong phần mềm, qua hàm `admin_create_user`.
3. **Confirm email:** **TẮT**. Email có dạng `<mã nhân viên>@nhanvien.vn` là email ảo, không nhận thư được.
4. Bấm **Save**.

**Kết quả đúng:** người lạ không tự đăng ký được tài khoản.

## Bước 3: pg_cron (chưa cần bật lúc này)

`pg_cron` chỉ dùng cho việc **tự chuyển LSX đã xong sang Lịch sử sau 1 ngày, rồi xóa khỏi danh sách Lệnh**. Lịch này nằm trong file nền 02 và 03.

**Đề xuất:** ở giai đoạn thử nghiệm, **chưa bật**. Nếu bật, dữ liệu demo đã hoàn thành sẽ tự biến khỏi danh sách Lệnh sau 1 ngày. Hai file SQL vẫn chạy bình thường khi chưa bật, chỉ bỏ qua phần tạo lịch.

Khi cần bật:
1. Vào **Database › Extensions**, tìm **pg_cron**, bấm **Enable**.
2. Chạy lại `supabase/nen/03_supabase_patch_sg_v8.sql` để tạo lịch `sg_auto_archive`. File này chạy lại an toàn.

## Bước 4: chạy SQL theo đúng thứ tự

Vào **SQL Editor › New query**. Với **mỗi file** bên dưới, làm như sau:
1. Mở file bằng VS Code / Notepad, chọn toàn bộ (Ctrl+A), sao chép.
2. Dán vào một query mới (xóa nội dung cũ trong ô), rồi bấm **Run**.
3. Nếu thấy **Success** (có thể kèm các dòng NOTICE) thì sang file tiếp theo.
4. Nếu có **ERROR** thì **DỪNG LẠI**. Chụp màn hình lỗi và gửi cho tôi, không chạy file sau.

| # | File trong thư mục `supabase/` | Ghi chú |
|---|---|---|
| 1 | `nen/01_SG_toan_bo_SQL_v7.sql` | File lớn, chạy mất khoảng 10–30 giây. Chỉ chạy được trên project trống. |
| 2 | `nen/02_supabase_patch_sg_v7_1.sql` | |
| 3 | `nen/03_supabase_patch_sg_v8.sql` | |
| 4 | `migrations/0000_baseline.sql` | |
| 5–27 | `migrations/0001_…` đến `migrations/0023_sl_sp_le.sql` | Theo thứ tự số, mỗi lần một file |

Một số lỗi có thể gặp:
- **"Project này ĐÃ CÓ cấu trúc app" ở file 1:** project không còn trống, có thể do đã chạy rồi. Báo tôi, không chạy tiếp.
- **Lỗi nhắc tới `storage.buckets` ở 0007 / 0012:** vào mục **Storage** của project một lần cho Storage được khởi tạo, rồi chạy lại file đó.
- **Chạy lại một file đã chạy thành công:** an toàn. Các file migration sẽ báo "bỏ qua".

## Bước 5: kiểm tra

Chạy `supabase/kiem_tra.sql`. File này chỉ đọc, không ghi gì.

**Kết quả đúng:**
- Mọi dòng là **OK**, trừ đúng **1 dòng** được phép **THIẾU**: "Hạng mục LSX (nếu THIẾU: …)". Dòng này THIẾU vì project trống chưa có danh mục. Ở Mốc 1, danh mục này sẽ được thay bằng 12 dòng sản phẩm chuẩn.
- Chụp lại kết quả và gửi cho tôi, hoặc sao chép các dòng THIẾU nếu có.

## Bước 6: tạo quản trị viên đầu tiên

Đây là **tài khoản duy nhất được tạo trên trang Supabase**. Mọi tài khoản khác do bạn tạo trong phần mềm, ở màn hình Nhân sự (có từ Mốc 1).

Trong các câu dưới đây, thay `<MSNV>` bằng **mã số nhân viên của bạn** (chỉ gồm chữ số, ví dụ `205316`).

1. Vào **Authentication › Users › Add user › Create new user**.
   - Email: `<MSNV>@nhanvien.vn`, ví dụ `205316@nhanvien.vn`. Đuôi `@nhanvien.vn` chỉ phải gõ ở đây, đúng một lần. Trong phần mềm bạn chỉ dùng MSNV.
   - Password: **mật khẩu do bạn tự đặt**, tối thiểu 6 ký tự.
     - Không nên dùng mật khẩu mặc định MSNV + `123`.
     - Tài khoản này không bị buộc đổi mật khẩu.
   - Đánh dấu **Auto Confirm User**, rồi bấm **Create user**.
2. Tài khoản tạo từ dashboard sẽ **bị khóa sẵn**, vì đây là cơ chế bảo mật của hệ thống cũ. Vào **SQL Editor** và chạy đoạn dưới đây để mở khóa, đồng thời nâng thành quản trị viên. Nhớ sửa `<MSNV>` (2 chỗ) và họ tên:

   ```sql
   update public.profiles
      set role = 'admin', locked = false, full_name = 'Họ và tên của bạn'
    where email = '<MSNV>@nhanvien.vn';

   select email, role, locked from public.profiles where email = '<MSNV>@nhanvien.vn';
   ```

**Kết quả đúng:** câu `select` trả về đúng 1 dòng `<MSNV>@nhanvien.vn | admin | false`.

Từ Mốc 1, bạn đăng nhập phần mềm bằng **MSNV** và mật khẩu vừa đặt.

Sau khi bạn chạy migration 0026 ở Mốc 1, các trường mới sẽ có giá trị như sau:
- Nhà máy: **Khối**.
- Cờ "phải đổi mật khẩu": tắt.

Bạn không cần làm gì thêm.

## Bước 7: bản vá Mốc 1 và dữ liệu demo

Đã chạy tự động bằng script (bạn không cần dán tay):

```
node scripts/chay-sql.mjs --tu 0024
node scripts/chay-sql.mjs --chi supabase/seed/01_danh_muc_lenh.sql
```

**Kết quả đúng:** 0024, 0025, 0026 báo "Đã chạy"; `kiem_tra.sql` 93/93 OK; seed tạo 4 LSX demo (PO bắt đầu bằng `DEMO-`).
Xóa dữ liệu demo: `node scripts/chay-sql.mjs --chi supabase/seed/xoa_demo.sql` (bảng đếm số thứ tự LSX giữ nguyên, số đã cấp không cấp lại).

## Ghi chú về gói Free

- **Tự tạm dừng:** project sẽ tự **tạm dừng** sau khoảng 7 ngày không có ai dùng. Khi đó vào dashboard bấm **Restore**, dữ liệu vẫn còn.
- **Dung lượng:** cơ sở dữ liệu 500 MB và Storage 1 GB, đủ cho giai đoạn thử nghiệm.
- **Khi chạy thật:** sẽ tự cài Supabase trên máy chủ công ty. Hướng dẫn riêng sẽ có ở Mốc 8.
