# Chuẩn giao diện dùng chung

**Bắt buộc cho mọi phân hệ làm từ nay.** Thành phần nằm ở `src/components/chung` (import từ `@/components/chung`). Cần khác đi thì sửa thành phần chung và sửa tài liệu này, không làm bản riêng trong phân hệ.

Áp dụng lần đầu: Quản trị đơn hàng. **Tiến độ sản xuất áp dần sau** (xem `docs/doi-chieu-chuc-nang.md` mục 3).

## 1. Bố cục một trang danh sách

`PageHeader` → `ErrorBox` → `KpiStrip` → `Tabs` (nếu có) → `FilterBar` → `DataTable` → `DetailDrawer`.

| Thành phần | Quy định |
|---|---|
| `PageHeader` | Tiêu đề, mô tả một câu, nút thao tác chính (một nút `btnPrimary`, còn lại `btnSecondary`). |
| `KpiStrip` | 4–5 thẻ. Bấm thẻ thì áp bộ lọc / tab tương ứng, bấm lại thì bỏ (`active`). |
| `Tabs` | Luôn có số đếm. Trang có duyệt phải có tab **"Việc của tôi"**. |
| `FilterBar` + `useFilters(trang, mặc định)` | Tìm nhanh, các ô lọc, **Xóa lọc**, **Lưu bộ lọc** (đặt tên, chọn nhanh). Nhớ theo người dùng trên máy. Điện thoại thu thành nút **Bộ lọc**. |
| `DataTable` | Sắp xếp theo cột, chọn cột, tiêu đề cố định, phân trang, gom nhóm (`groupBy`), **Xuất Excel đúng bộ lọc đang áp và cột đang hiện**, bấm dòng mở chi tiết; điện thoại tự đổi thành thẻ (cột đầu làm tiêu đề thẻ). |
| `DetailDrawer` | Chi tiết và nhập nhiều bước trượt từ phải. `Modal` chỉ cho hộp xác nhận / form ngắn. |

## 2. Nhãn và chỉ báo

| Thành phần | Quy định |
|---|---|
| `PlantBadge` | THCK, NMK, TBCD màu cố định (`--plant-*`); nơi khác là "Bên ngoài" màu xám. Biểu đồ dùng `plantFill()` (`--plant-*-fill`), luôn kèm chú giải. |
| `StatusChip` | Trạng thái. `tone`: xam, xanh, xong (xanh lá), cam, do, mo. |
| `WarningChip` | **Trễ hạn = đỏ, Nguy cơ trễ = cam.** Đúng tiến độ thì không hiện. |
| `ProgressBar` | Một thanh, hoặc nhiều phần `parts` (ví dụ đã giao / sẵn sàng / còn lại). Luôn có chữ số đi kèm, không chỉ màu. |
| `ApprovalStepper` | Các bước duyệt: ai làm, lúc nào; `gon` cho bảng. |
| `Countdown` | "Còn N ngày" / "Trễ N ngày". |
| `EmptyState`, `Skeleton` | Trống thì nói rõ vì sao; đang tải dùng khung xương, không dùng chữ "Đang tải" trơn. |

## 3. Màu và giao diện

- Chỉ dùng class Tailwind đã ánh xạ (`blue-*` = màu nhấn, `slate-*` = trung tính) hoặc biến CSS trong `globals.css`. Biến màu nhấn là bộ ba RGB: viết `rgb(var(--acc-600) / 0.5)`.
- Màu trạng thái cố định: xanh lá = xong, cam = đang chờ / nguy cơ, đỏ = trễ / từ chối.
- Ô tô màu theo mức (heatmap): **một màu**, đậm nhạt theo giá trị, luôn có số trong ô.
- Không bao giờ cộng lẫn hai loại tiền; không có quyền xem tiền thì máy chủ không trả số, giao diện không hiện cột.
- Thêm class nền nhạt mới thì kiểm tra giao diện **Tối** (thêm ghi đè trong `globals.css`).

## 4. Kiểm tra trước khi giao

Máy tính và khổ điện thoại (~390px), đủ 3 giao diện **Xanh nhạt / Sáng / Tối**: không tràn ngang cả trang, không mất cột chính, không lỗi console.

## 5. In chứng từ

Trang in riêng (ví dụ `/bbgh/in?id=`), **mẫu nằm một file riêng** (`src/components/don-hang/mau-bbgh.tsx`) để thay bằng mẫu công ty. Màu cố định trên nền trắng, in / lưu PDF bằng trình duyệt.

## 6. Khối chung, số liệu tách theo nhà máy (bắt buộc)

Quy tắc nghiệp vụ: `docs/quy-tac-nghiep-vu.md` mục 11. Mọi phân hệ làm theo từ đầu.

| Thành phần | Quy định |
|---|---|
| `ScopeSwitcher` + `usePhamVi()` | Đặt **đầu mọi trang có số liệu**. Lọc dòng bằng `trongPv(plant)`; không làm ô lọc "Nhà máy" riêng trong trang. |
| `KpiStrip` / `KpiCard` | Ở Toàn khối, mỗi thẻ có dòng 3 nhà máy (`tach={tachNhaMay(pv, …)}`). So kỳ trước dùng `soSanh` (mũi tên; `tot` = tăng hay giảm là tốt). |
| `PlantCompareTable` | Mỗi dashboard có một bảng: chỉ số × THCK / NMK / TBCD / Toàn khối; tốt nhất nền xanh nhạt, kém nhất đỏ nhạt; điện thoại cuộn ngang. |
| `DataTable` `plantOf` | Mọi danh sách xuất Excel có cột **Nhà máy**, chọn được một sheet hoặc mỗi nhà máy một sheet; đang chọn một nhà máy thì chỉ xuất nhà máy đó. |
| Biểu đồ | Màu nhà máy `plantFill()`; lưới, nền, chữ dùng `--chart-grid`, `--chart-surface`, `--chart-ink`, `--chart-muted`. |

Ẩn trên giao diện là chưa đủ: hàm SQL trả số liệu phải lọc theo `nm_duoc()` / `nm_ok()`.

## 7. BẢNG TỰ SOÁT GIAO DIỆN (bắt buộc)

Trước khi báo xong **bất kỳ** việc giao diện nào: tự chụp màn hình soát, đối chiếu từng mục dưới đây, **mục nào chưa đạt thì sửa rồi mới báo**, và báo kết quả từng mục (đạt / không đạt / không áp dụng, kiểm bằng cách nào). Chưa kiểm được thì ghi rõ là chưa kiểm.

| Mục | Yêu cầu |
|---|---|
| (a) Phân cách, chia nhóm | Danh sách, menu, bảng, thẻ có đường phân cách và nhóm rõ; mục nhiều thì chia nhóm có tiêu đề. |
| (b) Tương phản | Chữ / nền ≥ 4.5:1 ở cả 3 giao diện; không dùng chữ mờ, `opacity` hay `text-slate-300/400` cho thông tin cần đọc. |
| (c) Thẳng hàng | Cột, khoảng cách, chiều cao dòng đều; biểu tượng thẳng hàng với chữ. |
| (d) Không vỡ chữ | Mã, số, ngày không gãy dòng; ô lọc không rớt dòng lẻ; tên dài rút gọn thì có chú thích (`title`) và không mất phần phân biệt. |
| (e) Trạng thái | Có rê chuột, viền khi dùng bàn phím, đang tải (khung xương), rỗng (nói vì sao), lỗi. |
| (f) Kích thước, giao diện | 1366px, 1920px, điện thoại (~390px); Xanh nhạt / Sáng / Tối; không tràn ngang cả trang, không lỗi console. |
| (g) Dùng chung | Thành phần ở `src/components/chung`, màu nhà máy cố định (`PlantBadge`, `--plant-*`). |
