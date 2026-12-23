# Đối chiếu chức năng & kế hoạch các mốc

> Đi kèm `docs/cau-truc-phan-mem.md` (cấu trúc phân hệ) và `docs/quy-tac-nghiep-vu.md` (quy tắc).
> Lập: 23/12/2026. Mỗi mốc làm xong thì cập nhật cột "Tình trạng".

## 1. Chức năng hệ thống cũ → phân hệ mới

Hệ thống cũ "Tiến độ SX" (`BaoCaoTienDoSanXuat/web/modules`, quyền ở `PERMS_MATRIX.md`) có 16 tab. Bảng dưới cho biết mỗi tab chuyển sang phân hệ nào. **Yêu cầu chung:** chức năng phải giống hệ thống cũ, trừ chỗ có ghi khác.

| Tab hệ thống cũ | Quyền cũ | Phân hệ mới · mục | SQL trên Supabase | Giao diện mới | Tình trạng |
|---|---|---|---|---|---|
| Tổng quan (`overview`) | `ovw.x` | 6 · Tổng quan sản xuất | có (`ovw_stats` + 0029 `tq_nha_may`) | `/tong-quan` | **Xong** (Mốc 2) |
| Nhập tiến độ, quét (`scan`) | `scan.*` | 6 · Quét QR tiến độ | có (0029, 0030) | `/quet` | **Xong** (Mốc 2) |
| Nhập tiến độ, Excel | `scan.t` | 6 · Nhập tiến độ từ Excel | có (`save_scans`) | — | Chưa |
| Chuyển giao | `scan.cg` | 6 · Chuyển giao | có (`cg_list`…) | `/chuyen-giao` | **Xong** (Mốc 2) |
| Lịch sử (`history`) | `his.*` | 6 · Lịch sử quét | có (`prog_log`) | `/lich-su` | **Xong** (Mốc 2) |
| Báo cáo tiến độ (`report`) | `rep.*` | 6 · Báo cáo tiến độ | có (`bc_tien_do`) | `/bao-cao` | **Xong** (Mốc 2) |
| Báo cáo đồng bộ (`sync-report`) | `syn.*` | 6 · Báo cáo đồng bộ | có (SQL cũ) | — | Chưa |
| Lệnh & In QR (`orders`): xem | `data.x` | 6 · Lệnh & In QR | có (`data_page`) | `/lenh` (chỉ xem) | **Xong** (Mốc 1) |
| Lệnh & In QR: import lệnh / BOM | `data.t` | 3 · Up BOM, Phát hành BOM | có (`import_items`, `import_bom`) + 0031 đang làm dở | đang làm dở (nhánh `moc-3-dang-lam`) | Dở |
| Lệnh & In QR: sửa / xóa chi tiết | `data.s`, `data.d` | 3 · So sánh / đổi BOM; 2 · Dừng / hủy | có (SQL cũ) | — | Chưa |
| Lệnh & In QR: báo hủy / khôi phục | `data.huy` | 6 · Báo hủy chi tiết | có (0018) + giảm SL 0031 dở | đang làm dở (nhánh `moc-3-dang-lam`) | Dở |
| Lệnh & In QR: in nhãn QR | `data.qr` | 6 · Lệnh & In QR | có (`app_settings.label`) + nhật ký in 0031 dở | đang làm dở (nhánh `moc-3-dang-lam`) | Dở |
| Lệnh & In QR: công nghệ máy | `data.cn`, `data.cfg` | 3 · Công nghệ máy | có (0003, 0011) | đang làm dở (nhánh `moc-3-dang-lam`) | Dở |
| Kiểm tra BOM (`bom-check`) | — | 3 · Kiểm tra cấu trúc BOM | có (0022) | — | Chưa |
| Nesting (`nesting`) | `nest.*` | 3 · Nesting (+ gợi ý remnant) | có (0020) | — | Chưa |
| Tạo BBGH (`bbgh`) | `bb.*` | 4 · Biên bản giao hàng | có (0004, 0010) | — | Chưa |
| Ký E-Sign (`esign`) | `esign.*` | 0 · E-Sign dùng chung | có (0007, 0009) | — | Chưa |
| Scan kiểm tra (`check`) | `chk.*` | 7 · Scan kiểm tra (chế độ của màn hình quét chung) | có (0015) | — | Chưa |
| Kiểm soát chất lượng (`qc`) | `qc.*` | 7 · Phiếu lỗi, Xử lý, Lô chờ kiểm | có (0012, 0017) | — | Chưa |
| Danh mục chất lượng | `qcat.*` | 7 · Danh mục chất lượng | có (0012) | — | Chưa |
| Danh mục sản xuất (`catalog`) | `cat.*` | 0 · Danh mục sản xuất | có (+ 0024) | `/danh-muc` | **Xong** (Mốc 1) |
| Thông báo (`notif`) | — | 0 · Thông báo | có (0008) | — | Chưa |
| Nhân sự (`users`) | quản trị | 0 · Nhân sự | có (+ 0026 MSNV) | `/nhan-su` (cơ bản) | **Xong** phần cơ bản |
| Nhân sự › Phân quyền | quản trị | 0 · Phân quyền 3 chiều | có (`role_rights`, 0014, 0020) | — | Chưa |
| Thiết lập (`settings`) | quản trị | 0 · Thiết lập | có (`app_settings`) | — | Chưa |

Chức năng hệ thống cũ **không có**, phần mềm mới thêm:

- Phân hệ 1: PO, báo giá, theo dõi giao hàng.
- Phân hệ 2: LSX 3 nguồn (SQL đã có, 0025–0028), Gantt, cân tải.
- Phân hệ 4: IO ký 5 cấp, đối chiếu, hóa đơn nội bộ.
- Phân hệ 5: toàn bộ kho vật tư và remnant.
- Trung tâm điều hành.

## 2. Dùng lại gì cho phân hệ 1, 2, 4

Nguồn đã đối chiếu:

- `giao-dien-cu/`: giao diện bản Firebase, khoảng 23.900 dòng. Không biên dịch.
- Nhánh `lsx-chung-bom`, 2 commit:
  - `03a1bd5`: cảnh báo trễ hạn.
  - `ca0cea8`: mô hình LSX chung và bảng ánh xạ công đoạn.
  - Các file `bom-model.ts`, `delay-utils.ts`, `mo-utils.ts`, `DelayBadge.tsx`, `OrderList.tsx` **giống hệt** bản trong `giao-dien-cu/`.
  - Phần chỉ có trên nhánh này: `src/lib/process-stages.ts` (ánh xạ 117 cột công đoạn của BOM_CHUAN.xlsx) và `ProcessStagesManager.tsx`.

**Quy tắc chung:**

- Toàn bộ phần lấy và lưu dữ liệu đều phải viết lại: `AppContext.tsx` (2.945 dòng, Firebase cùng bộ nhớ đệm phía trình duyệt), `firestore.rules`, mock-data.
- Phần mềm mới không có kho dữ liệu chung phía trình duyệt. Mỗi màn hình tự gọi hàm SQL qua `rpc()`. Quyền kiểm ở máy chủ.
- Thứ dùng lại được là **bố cục màn hình**, **danh sách trường** và **các hàm tính thuần** (không đọc dữ liệu).

| File cũ | Dòng | Dùng cho | Dùng lại | Viết lại trên Supabase |
|---|---|---|---|---|
| `types/index.ts`: `CustomerOrder`, `DeliveryBatch`, `CustomerCommunication`, `AuditLogEntry`, `ORDER_STATUS_LABELS` | 931 | PH1 | Danh sách trường của PO: số PO, khách, dự án, XK / trong nước, thị trường / khu vực, ngày PO, hạn giao, ngày giao thực tế, nhà máy chính / tham gia, phụ trách, số lượng, ĐVT, giá trị, tiền tệ, ưu tiên, ghi chú; đợt giao; trao đổi khách; nhật ký | Thành bảng SQL `customer`, `po`, `po_line`, `po_delivery`, `po_log`, đặt tên trường theo SQL. Cần chốt mục 4 |
| `components/orders/OrderList.tsx` | 645 | PH1 | Bố cục danh sách PO: lọc, huy hiệu trạng thái, cột trễ hạn | Dữ liệu (đang đọc `useApp()`) → RPC `po_list` |
| `components/orders/OrderDetailView.tsx` | 1.680 | PH1 (+2, 3, 5) | Bố cục chi tiết PO theo thẻ: Tổng quan · Hồ sơ KT & BOM · LSX · Vật tư · Đề nghị mua · Kế hoạch giao hàng · Trao đổi KH · Nhật ký | Mỗi thẻ đọc từ phân hệ sở hữu (LSX → 2, BOM → 3, vật tư → 5). Viết lại theo mã LSX |
| `components/orders/CreateOrderModal.tsx` | 394 | PH1 | Bố cục form tiếp nhận PO | Kiểm tra dữ liệu ở máy chủ (`po_create`) |
| `lib/delay-utils.ts` + `components/common/DelayBadge.tsx` | 351 + 76 | PH1, 2, 4 | **Dùng lại gần nguyên:** `DELAY_RULES` (7 ngày, 80%, lệch kế hoạch 15 điểm), `getDelayStatus`, `calculatePlannedProgress`, `calculateOnTimeRate`, `summarizeFactoryDelays`, huy hiệu trễ | Đổi kiểu đầu vào sang dữ liệu RPC. Dashboard cần lọc / đếm nên chuyển quy tắc sang hàm SQL; TS giữ để hiển thị |
| `lib/mo-utils.ts` | 512 | PH2 | `getProgressWarningMeta` (màu theo %), `inferProductLine…` (tham khảo) | `generateNextMOCode` **bỏ**: máy chủ cấp số (`lsx_issue`). Tiến độ LSX tính từ `items` / `lsx_summary`. Kế hoạch chuyển mã cũ **bỏ** (đã có `lsx_cat_map`) |
| `components/manufacturing/ManufacturingOrdersList.tsx`, `MODetailView.tsx` | 554 + 1.014 | PH2 | Bố cục danh sách / chi tiết LSX, các giai đoạn chuẩn bị / thực hiện | Dữ liệu → `lsx_plan_list` (đã có). Cột nguồn đã làm ở Mốc 1 |
| `components/orders/CreateManufacturingOrderModal.tsx` | 445 | PH2 | — | **Thay** bằng form Tạo LSX 3 nguồn (đã viết trong Mốc 3 đang cất) |
| `components/manufacturing/MOGanttChart.tsx` | 410 | PH2 · Gantt | **Dùng lại** khung Gantt (`gantt-task-react` đã có trong package.json), phóng to / thu nhỏ, nhóm theo nhà máy | Nguồn ngày: kế hoạch theo công đoạn (`lsx_plan_step`, mới) và hạn `items.due_dates` |
| `MOAdjustmentsPanel.tsx`, `RequestMOAdjustmentModal.tsx` | 320 + 281 | PH2 · Dừng / hủy | Luồng "đề nghị điều chỉnh → chờ duyệt / duyệt / từ chối" | Bảng `lsx_status_log` + hàm SQL. Hủy hoặc giảm chi tiết dùng 0018 + `item_qty_set` |
| `MigrateMOCodesModal.tsx` | 266 | — | — | **Bỏ** |
| `lib/bom-model.ts` | 534 | PH3, **PH4** | **Dùng lại logic:** `analyzeBOMFlows` (nhà máy đầu mối, dòng IO dự kiến ở điểm đổi nhà máy, phiếu cấp vật tư gia công, cảnh báo chuyển nhà máy ngầm), `groupPlannedIOs` (gom dòng IO theo nhà máy × đợt) | Đổi đầu vào sang `items.steps` + `stages` / `plant` của Supabase. Gợi ý IO nên chạy ở máy chủ (SQL) để TP KH và kế toán cùng thấy một kết quả. `parseStepCell` / `validateRouteSequence` đã được thay bằng `src/lib/bom/doc-bom.ts` (Mốc 3 đang cất) |
| `lib/process-stages.ts` (nhánh `lsx-chung-bom`) | 422 | PH3 | **Dùng lại** bảng 117 cột công đoạn BOM_CHUAN.xlsx làm dữ liệu khởi tạo `stage_alias` khi có danh mục công đoạn thật | Lưu vào `stage_alias` (SQL), không để trong code |
| `ProcessStagesManager.tsx` (nhánh) | 412 | — | — | **Thay** bằng Danh mục + Tên tương đương công đoạn |
| `components/internal-orders/InternalOrdersList.tsx` | 353 | PH4 | Bố cục danh sách IO, huy hiệu trạng thái, cột cam kết / trễ | Dữ liệu → `io_list`. Trạng thái theo mục 4.7 quy tắc nghiệp vụ |
| `components/orders/CreateInternalOrderModal.tsx` | 364 | PH4 | Bố cục form | Mô hình mới: IO = 1 LSX × 1 nhà máy thực hiện × 1 đợt giao, nhiều dòng chi tiết, không tự sinh, ký 5 cấp. Viết lại |
| `types`: `InternalOrder`, `InternalOrderLine`, `IO_STATUS_LABELS`, `MaterialSupplySlip` | — | PH4, 5 | Danh sách trường: nhà máy đặt / làm, LSX, ngày cần / cam kết / thực tế, mức khẩn, ảnh hưởng nếu trễ, hóa đơn nội bộ; phiếu cấp vật tư | Bảng `io`, `io_line`, `issue_slip` |
| Hệ thống cũ: `modules/bbgh`, `modules/esign` + SQL 0004, 0007, 0009, 0010 | — | PH4, 0 | **Dùng lại SQL nguyên** (BBGH theo lô, ký E-Sign) | Dựng lại giao diện. Nối BBGH với IO |
| `lib/warehouse-utils.ts`, `MOMaterialFeedbackSection.tsx`, `BOMAIImportPanel.tsx`, `bom-excel-writeback.ts` | 1.146 + 899 + 721 + 1.001 | PH5 (tham khảo) | Ngưỡng tồn, gợi ý vật tư thay thế, đọc Google Sheet "TỒN CHI TIẾT" (dùng cho nhập tồn đầu kỳ), ghi PHVT ngược vào file BOM | Viết lại khi làm PH5 |
| `IssuesManagement.tsx`, `CreateIssueModal.tsx` | 253 + 245 | — | — | **Bỏ**: Chất lượng theo QC của hệ thống cũ (0012) |

## 3. Kế hoạch các mốc (Giai đoạn 1)

**Đã xong:**

- Mốc 1: nền Supabase, MSNV, danh mục, danh sách Lệnh.
- Bổ sung 0027–0028: nguồn LSX và đề xuất LSX.
- Mốc 2: tiến độ (quét, chuyển giao, lịch sử, báo cáo, tổng quan), cùng bản sửa 0030.

**Đang làm dở, đã cất ngày 23/12/2026** (nhánh `moc-3-dang-lam`, đã push lên GitHub):

- Migration 0031: đã chạy trên dev; test 47/47 đạt.
- Bộ đọc BOM, ghép công đoạn, nhãn QR, công nghệ máy, báo hủy / giảm SL, tạo LSX.
- Chưa đưa vào `chuyen-supabase`. Tới mốc nào thì lấy phần đó từ nhánh: tạo LSX ở Mốc 5, Up BOM và công nghệ máy ở Mốc 7, In QR và báo hủy ở Mốc 10.

Số ngày là ngày làm việc ước tính, gồm cả viết SQL, giao diện, test, tài liệu và một vòng sửa theo góp ý.

| Mốc | Nội dung | Phân hệ | Ngày | Ghi chú |
|---|---|---|---|---|
| **3** | Khung cấu trúc: tài liệu này, menu 2 cấp, trang "Sắp có" | 0 | 1 | Bước hiện tại |
| **4** | Quản trị đơn hàng: danh mục khách hàng; PO + hạng mục + đợt giao; báo giá → PO; theo dõi giao hàng; cảnh báo trễ PO; dashboard; nối `lsx_plan` ↔ PO; mã quyền `po.*` | 1 (+0) | 8 | Cần chốt các câu hỏi ở mục 4 trước |
| **5** | Kế hoạch & LSX (phần 1): màn hình tạo LSX 3 nguồn + đề xuất chờ duyệt (dùng lại phần đang cất); lệnh M / L / F; dừng / tiếp tục / hủy LSX có duyệt; cảnh báo trễ LSX; dashboard | 2 | 5 | SQL đã có 0025–0028 |
| **6** | Kế hoạch & LSX (phần 2): Gantt (dùng lại `MOGanttChart`), kế hoạch ngày theo công đoạn, cân tải theo tuần | 2 | 5 | |
| **7** | Kỹ thuật: Up BOM + kiểm tra cấu trúc + tên tương đương + phát hành vào LSX (dùng lại phần đang cất); so sánh / đổi BOM; công nghệ máy; nesting (chưa có remnant); nạp 117 tên tương đương | 3 | 9 | Up BOM / công nghệ máy đã làm khoảng 70% |
| **8** | Đơn hàng nội bộ (IO): gợi ý IO từ trình tự công đoạn (`bom-model`), tạo IO, ký 5 cấp qua E-Sign dùng chung, nhận / từ chối, BBGH (SQL cũ), đối chiếu, hóa đơn nội bộ, dashboard | 4 (+0 E-Sign, thông báo) | 10 | |
| **9** | Kho vật tư: danh mục vật tư, nhập, tồn, cấp phát theo định mức BOM, cấp phôi gia công, kiểm kê, remnant (mã + QR + sinh khi cắt), đề nghị mua tạm, nhập tồn đầu kỳ từ Excel / Google Sheet; nesting gợi ý remnant | 5 (+3) | 12 | Cần chốt nghiệp vụ kho trước mốc |
| **10** | Tiến độ bổ sung: In QR / in lại, báo hủy / giảm SL (dùng lại phần đang cất), nhập tiến độ Excel, báo cáo đồng bộ; màn hình quét chung nhiều chế độ | 6 | 4 | |
| **11** | Chất lượng: Scan kiểm tra (chế độ quét), phiếu lỗi, xử lý → lệnh F, lô chờ kiểm, danh mục chất lượng, dashboard (SQL cũ 0012 / 0015 / 0017) | 7 | 7 | |
| **12** | Nền tảng còn lại: phân quyền 3 chiều trên giao diện, thông báo, nhật ký, thiết lập | 0 | 4 | Một phần làm dần ở các mốc trên |
| **13** | Trung tâm điều hành: bàn làm việc theo người đăng nhập, dashboard lãnh đạo khối | TT | 4 | |
| **14** | Chuyển dữ liệu cũ (QR cũ vẫn quét được), chạy song song, cài máy chủ tự quản | — | 6 | |
| | **Cộng Giai đoạn 1** | | **≈ 75 ngày** | Khoảng 15 tuần nếu làm liên tục |

Giai đoạn 2 (mua hàng & gia công ngoài; thiết bị & bảo trì) và Giai đoạn 3 (giá thành) sẽ ước tính khi xong Giai đoạn 1.

## 4. Câu hỏi cần chốt trước khi làm phân hệ 1 (Quản trị đơn hàng)

**Câu 1–5 đã chốt ngày 23/12/2026**, xem `docs/quy-tac-nghiep-vu.md` mục 10; chỗ nào khác ĐX dưới đây thì theo mục 10. Các câu còn lại chưa chốt.

Mỗi câu có kèm phương án đề xuất (**ĐX**). Anh/chị chỉ cần trả lời "đồng ý ĐX" hoặc ghi phương án khác.

1. **Số PO:**
   - Câu hỏi: dùng số PO của khách (gõ tự do) hay phần mềm cấp mã PO nội bộ?
   - ĐX: lưu số PO của khách. Số này không trùng trong cùng một khách. Phần mềm không cấp mã riêng.
2. **Ai nhập và ai xem PO:**
   - Câu hỏi: ai nhập PO (Ban KH khối, KH nhà máy hay kinh doanh)? Ai được xem giá trị tiền?
   - ĐX:
     - CV KH của nhà máy đầu mối và Ban KH khối được nhập.
     - Giá trị tiền chỉ những người có quyền `po.gia` thấy.
3. **Hạng mục PO:**
   - Câu hỏi: một PO có nhiều hạng mục (sản phẩm) không? Mỗi hạng mục ứng với LSX thế nào?
   - ĐX:
     - PO có nhiều hạng mục: tên, số lượng, ĐVT, đơn giá, hạn giao.
     - Mỗi LSX gắn một hạng mục. Một hạng mục có thể có nhiều LSX (M, L, F).
4. **Tiền tệ:**
   - Câu hỏi: có PO bằng USD không? Có cần quy đổi VND không?
   - ĐX: lưu tiền tệ và tỷ giá tại ngày PO. Báo cáo quy về VND.
5. **Khách hàng:**
   - Câu hỏi: cần danh mục khách hàng riêng không? Lấy dữ liệu từ đâu?
   - ĐX: có danh mục gồm mã, tên, MST, XK / trong nước, thị trường / khu vực. Nhập ban đầu từ Excel.
6. **Báo giá:**
   - Câu hỏi: Giai đoạn 1 có làm báo giá đầy đủ không? Ai lập, duyệt mấy cấp, có mẫu in không?
   - ĐX:
     - Làm báo giá đơn giản: lập, gửi, khách chấp nhận / từ chối.
     - Báo giá được chấp nhận thì chuyển thành PO.
     - Chưa duyệt nhiều cấp, chưa có mẫu in.
7. **Giao hàng cho khách:**
   - Câu hỏi: ghi nhận đã giao bằng gì? Đúng hạn tính theo hạn PO hay hạn từng đợt?
   - ĐX:
     - PO chia thành các đợt giao, mỗi đợt có hạn riêng.
     - Đã giao = số ở bước "Giao hàng" (đã quét ở Tiến độ) hoặc nhập tay kèm chứng từ.
     - Đúng hạn tính theo hạn của từng đợt.
8. **Trạng thái PO:**
   - Câu hỏi: giữ 7 trạng thái cũ chọn tay hay tự tính?
   - ĐX:
     - Tự tính từ LSX và giao hàng: Tiếp nhận → Đang sản xuất → Đang giao → Hoàn thành.
     - Riêng "Tạm dừng" và "Hủy" chọn tay, có lý do.
     - Trễ hạn là cảnh báo tự tính, không phải trạng thái.
9. **Sửa PO khi đã có LSX:**
   - Câu hỏi: đổi hạn, số lượng hay hủy PO thì LSX bị ảnh hưởng thế nào?
   - ĐX:
     - Mọi lần sửa đều ghi nhật ký.
     - Đổi hạn chỉ báo cho người phụ trách LSX, không tự đổi LSX.
     - Giảm số lượng hoặc hủy PO phải đi qua Dừng / hủy LSX (phân hệ 2).
10. **Hồ sơ đính kèm (PO scan, bản vẽ):**
    - Câu hỏi: lưu trong phần mềm hay chỉ lưu đường link?
    - ĐX: chỉ lưu đường link (thư mục chung / Drive) ở Giai đoạn 1, vì Supabase bản miễn phí chỉ có 1 GB.
11. **PO đang chạy:**
    - Câu hỏi: có file Excel tổng hợp PO để nhập ban đầu không?
    - ĐX: có. Phần mềm sẽ có mẫu Excel để nhập.
12. **LSX nguồn PO:**
    - Câu hỏi: khi đã có danh mục PO, LSX nguồn PO có bắt buộc chọn từ PO đã nhập không?
    - ĐX:
      - Bắt buộc chọn PO đã nhập. Không gõ tay nữa.
      - LSX cũ chỉ có số PO thì phần mềm tự ghép theo số PO.
13. **Ngưỡng cảnh báo trễ:**
    - Câu hỏi: giữ ngưỡng cũ không?
    - ĐX: giữ ngưỡng cũ (còn 7 ngày mà dưới 80%, hoặc chậm hơn kế hoạch 15 điểm). Quản trị viên chỉnh được.
14. **Trao đổi với khách:**
    - Câu hỏi: có cần mục "Trao đổi khách hàng" như bản cũ không?
    - ĐX: có, ở dạng ghi chú theo PO, có người và ngày.
15. **Phần Mốc 3 đang cất:**
    - Câu hỏi: lấy ra làm xong ngay, hay đợi tới mốc 5 / 7 / 10 theo đúng thứ tự?
    - ĐX: lấy ra làm xong ngay sau khi duyệt mốc này (khoảng 2 ngày), trước Mốc 4. Lý do:
      - Đã làm được khoảng 70% và đã chạy trên dev.
      - In QR, báo hủy và Up BOM là những thứ xưởng cần sớm nhất để bỏ hệ thống cũ.
