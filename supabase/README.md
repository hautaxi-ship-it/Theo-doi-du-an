# Cơ sở dữ liệu Supabase

Các file SQL ở đây được **sao chép nguyên văn** từ hệ thống cũ "Tiến độ SX" (`BaoCaoTienDoSanXuat/`, không đưa lên git).
Nội dung không sửa gì; chỉ file nền được đổi tên, thêm số thứ tự ở đầu cho dễ chạy. Hướng dẫn từng bước cho người cài: `docs/huong-dan-supabase.md`.

## Thứ tự chạy trên một Supabase TRỐNG

Chạy trong Supabase › SQL Editor, mỗi lần dán một file, đúng thứ tự. File nào báo lỗi thì dừng lại, không chạy file sau.

| Bước | File | Nguồn gốc |
|---|---|---|
| 1 | `nen/01_SG_toan_bo_SQL_v7.sql` | `db/SG_toan_bo_SQL_v7.sql`: cấu trúc nền và mọi bản vá đến v7. Chỉ chạy được trên project trống. |
| 2 | `nen/02_supabase_patch_sg_v7_1.sql` | `db/supabase_patch_sg_v7_1.sql` |
| 3 | `nen/03_supabase_patch_sg_v8.sql` | `db/supabase_patch_sg_v8.sql` |
| 4 | `migrations/0000_baseline.sql` … `migrations/0023_sl_sp_le.sql` | `sql/migrations/`, chạy lần lượt 24 file |
| 5 | `kiem_tra.sql` | `sql/kiem_tra.sql`, chỉ đọc |

Thứ tự này dựa trên dòng "Chạy SAU …" ghi trong từng file: v7_1 chạy sau v7, v8 chạy sau v7, 0002 (v8.1) chạy sau v8, các file còn lại nối tiếp nhau.
Đến giờ thứ tự này **chưa chạy thử thật trên Supabase trống**, nên lần chạy đầu ở project `ke-hoach-sx-dev` cũng là lần kiểm chứng.

## Quy ước (theo `BaoCaoTienDoSanXuat/sql/README.md`)

- **Các file 0000–0023 và các file trong `nen/`:** KHÔNG sửa, KHÔNG xóa.
- **Thay đổi mới:** viết thành file mới, đánh số tiếp theo, bắt đầu từ `0024_ten.sql`. Mỗi file phải:
  - chạy lại được nhiều lần một cách an toàn;
  - ghi version vào `public.app_migrations`, và nếu version đã có thì bỏ qua (theo khuôn mẫu của 0018–0023);
  - giữ dòng kiểm quyền `perm_need(...)` ở đầu mọi hàm được dựng lại. Bỏ dòng này đồng nghĩa với mở quyền cho mọi người.
- **Thư mục `migrations/`:** chỉ chứa file bản vá `.sql`. `kiem_tra.sql` để riêng ở thư mục `supabase/`.
- **Thư mục `seed/` (sẽ có từ Mốc 1):** dữ liệu demo, chỉ dùng cho Supabase thử nghiệm. Tuyệt đối không chạy trên máy chủ thật.

## Chạy tự động bằng script

Lệnh `node scripts/chay-sql.mjs` chạy các file từ bước 2 đến bước 5. Script không chạy file 01.
- Kết nối tới Supabase thử nghiệm qua Session pooler. Mật khẩu lấy từ `SUPABASE_DB_PASSWORD` trong `.env.local` và không bao giờ được in ra.
- Nếu gặp lỗi, script dừng ngay. Thêm `--tu 0007` để chạy tiếp từ file có tên chứa `0007`.
- Ngày 23/12/2026 đã chạy trên `ke-hoach-sx-dev`. Mọi file đều thành công. `kiem_tra.sql` có 92 dòng OK và 1 dòng THIẾU; dòng THIẾU là "Hạng mục LSX", đúng như dự kiến khi project còn trống.
