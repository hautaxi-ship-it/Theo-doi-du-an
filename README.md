# Phần mềm kế hoạch & tiến độ sản xuất — Khối THCK • TBCD • NMK (THACO ID TECH & AUTO)

Thay thế hệ thống "Tiến độ SX" cũ cho 3 nhà máy. Next.js 14 (App Router) + TypeScript + Tailwind, dữ liệu trên **Supabase (PostgreSQL)**:
mọi nghiệp vụ nằm trong hàm SQL (RPC) và RLS, giao diện chỉ gọi hàm.

- Quy tắc nghiệp vụ: `docs/quy-tac-nghiep-vu.md`
- Cài Supabase thử nghiệm: `docs/huong-dan-supabase.md`
- Cơ sở dữ liệu, thứ tự chạy SQL, kiểm thử: `supabase/README.md`

## Chạy trên máy

1. `npm install`
2. Tạo `.env.local` cạnh `package.json` (mẫu: `.env.example`) với `NEXT_PUBLIC_SUPABASE_URL` và `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`.
   Chỉ dùng publishable key; không bao giờ dùng secret / service_role key.
3. `npm run dev` rồi mở http://localhost:3000, đăng nhập bằng **MSNV** và mật khẩu.

## Đã có (Mốc 1)

- Đăng nhập bằng MSNV, bắt buộc đổi mật khẩu ở lần đầu / sau khi đặt lại, tự đổi mật khẩu.
- Danh mục sản xuất (chỉ xem): nhà máy, công đoạn, nhóm công đoạn, dòng sản phẩm, đối chiếu mã cũ, đơn vị giao nhận, quy trình.
- Lệnh & In QR (chỉ xem): danh sách LSX theo mã mới và chi tiết theo công đoạn, có lọc và phân trang.
- Nhân sự cơ bản (quản trị viên): tạo tài khoản, sửa, khóa / mở khóa, đặt lại mật khẩu.

Các mốc tiếp theo (tiến độ quét QR, quản lý lệnh, giao nhận / chất lượng, PO & kế hoạch, IO, lệnh F, nhân sự nâng cao) theo kế hoạch đã duyệt.
Giao diện bản Firebase cũ nằm trong `giao-dien-cu/` chỉ để tham khảo bố cục.
