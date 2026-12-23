# Giao diện cũ (Firebase) — chỉ để tham khảo

Thư mục này giữ mã giao diện của bản Firebase (PO, LSX/MO, IO, vật tư, kho, tiến độ, Gantt, AppContext, mo-utils, bom-model, delay-utils…)
để **tham khảo bố cục và quy tắc** khi dựng lại trên Supabase ở các mốc sau (Mốc 5: PO / LSX / Tổng quan / Gantt; Mốc 6: IO).

- Không được biên dịch: `tsconfig.json` loại trừ thư mục này, Next.js không coi đây là trang.
- Không import từ `src/` vào đây hay ngược lại. Khi dựng lại một màn hình, chép phần bố cục cần dùng sang `src/` rồi nối với hàm SQL (RPC).
- Firebase, mock-data, process-stages đã bị xóa hẳn; muốn xem lại dùng `git show ca0cea8:<đường dẫn>`.
- Xóa thư mục này khi các màn hình tương ứng đã dựng lại xong.
