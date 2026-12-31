# Cấu trúc phần mềm — Kế hoạch & sản xuất khối 3 nhà máy (THCK, NMK, TBCD)

> **Bắt buộc đọc trước khi làm bất kỳ phân hệ nào**, cùng với `docs/quy-tac-nghiep-vu.md` (quy tắc nghiệp vụ).
> Tài liệu này chốt **phân hệ nào, gồm mục gì, thứ tự xây, bảng dữ liệu, cách các phân hệ nối với nhau**.
> Kế hoạch các mốc và bảng đối chiếu với hệ thống cũ: `docs/doi-chieu-chuc-nang.md`.
> Menu trong phần mềm lấy từ `src/lib/menu.ts`. Khi đổi cấu trúc, sửa tài liệu này trước, rồi mới sửa menu.
> Chốt: 23/12/2026.

## 1. Nguyên tắc

1. **Mã LSX là khóa nối mọi phân hệ.**
   - Đơn hàng (PO) sinh LSX. LSX chứa BOM và các chi tiết (`items.lsx`).
   - Tiến độ, chất lượng, kho, IO và giá thành đều tham chiếu mã LSX.
   - IO dùng thêm mã IO, nhưng mỗi dòng IO luôn mang mã LSX.
2. **Mỗi phân hệ có một dashboard riêng** (mục "Tổng quan …") và các mục con. Menu có 2 cấp: cấp 1 là phân hệ, cấp 2 là mục.
3. **Cả xưởng dùng một màn hình quét, có nhiều chế độ:**
   - Báo tiến độ (Tiến độ).
   - Scan kiểm tra (Chất lượng).
   - Nhận chuyển giao.
   - Sau này thêm: cấp phát kho, quét remnant.
   - Người dùng chỉ thấy những chế độ mình có quyền.
4. **Phân hệ sở hữu chức năng:**
   - Scan kiểm tra thuộc **Chất lượng**.
   - BBGH (biên bản giao hàng) thuộc **Đơn hàng nội bộ (IO)**.
   - Báo hủy chi tiết thuộc **Tiến độ**, giống hệ thống cũ.
5. **Dữ liệu demo** theo cấu trúc LSX mới, mã dạng `PLANT-LINE-YYYYMM-SEQ-L|M|F` (`supabase/seed/`, chỉ dùng ở dev).
6. **Phân quyền 3 chiều:** phân hệ × chức năng (xem, thêm, sửa, xóa, duyệt, xuất…) × phạm vi (nhà máy và công đoạn).
   - Máy chủ kiểm quyền (`perm_need`, RLS). Giao diện chỉ ẩn bớt nút.
7. **Thứ tự xây:** làm hết Giai đoạn 1, đi từ trên xuống theo số phân hệ (1 → 7), rồi làm Trung tâm điều hành.
   - Phân hệ 6 (Tiến độ) đã làm ở Mốc 1–2 và được giữ nguyên.
8. **Không làm:** kế toán, lương, chấm công.
9. **Khối chung, số liệu tách theo nhà máy** (bắt buộc cho mọi phân hệ): mọi trang có số liệu chọn được Toàn khối / THCK / NMK / TBCD, mọi báo cáo có cột Nhà máy, phạm vi xem do máy chủ kiểm. Quy tắc: `docs/quy-tac-nghiep-vu.md` mục 11; thành phần dùng chung: `docs/chuan-giao-dien.md` mục 6.

## 2. Tổng thể

| # | Phân hệ | Giai đoạn | Tình trạng (23/12/2026) |
|---|---|---|---|
| 0 | Nền tảng dùng chung | 1 (làm dần cùng các phân hệ) | Có: Nhân sự (MSNV), Danh mục, Đổi mật khẩu. Có SQL cũ: phân quyền theo chức vụ, E-Sign, thông báo, nhật ký cấu hình |
| 1 | Quản trị đơn hàng | 1 | Chưa có. Đã chốt một phần nghiệp vụ (mục 6) |
| 2 | Kế hoạch & lệnh sản xuất | 1 | Có SQL: cấp số LSX, 3 nguồn, đề xuất BLĐ (0025–0028). Có danh sách LSX chỉ xem |
| 3 | Kỹ thuật | 1 | Mốc 3 đang làm dở: đọc BOM, ghép công đoạn, công nghệ máy (để ở nhánh `moc-3-dang-lam`) |
| 4 | Đơn hàng nội bộ (IO) | 1 | Có SQL cũ: BBGH (0004, 0010). IO 5 cấp chưa có trên Supabase |
| 5 | Kho vật tư | 1 | Chưa có (hiện dùng Google Sheet) |
| 6 | Tiến độ sản xuất | 1 | **Đã có (Mốc 1–2):** Tổng quan, Quét, Chuyển giao, Lịch sử, Báo cáo, Lệnh & In QR (chỉ xem) |
| 7 | Chất lượng | 1 | Có SQL cũ: QC (0012, 0015, 0017), chưa có giao diện |
| TT | Trung tâm điều hành | 1 (làm sau cùng) | Chưa có |
| 8 | Mua hàng & gia công ngoài | 2 | — |
| 9 | Thiết bị & bảo trì | 2 | — |
| 10 | Giá thành sản xuất | 3 | — |

Sơ đồ nối dữ liệu:

```
PO khách hàng (1) ──► LSX (2) ──► BOM phát hành vào LSX (3) ──► chi tiết `items` + trình tự công đoạn
       │                 │                     │
       │                 │                     ├──► IO tại điểm đổi mã nhà máy (4) ──► BBGH, đối chiếu, hóa đơn nội bộ
       │                 │                     ├──► cấp phát vật tư theo định mức BOM, cấp phôi, remnant (5)
       │                 │                     └──► quét tiến độ, chuyển giao (6) ──► scan kiểm tra, phiếu lỗi ──► lệnh F (7 → 2)
       └──────── theo dõi giao hàng (1) ◄── tiến độ LSX (6) + BBGH (4)
```

## 3. Từng phân hệ

Mỗi phân hệ ghi bốn ý: các mục con, dashboard hiện gì, bảng dữ liệu chính (bảng đã có ghi tên thật; bảng *in nghiêng* là dự kiến), và liên kết sang phân hệ khác.

### 0. Nền tảng dùng chung

- **Mục:**
  - Danh mục sản xuất (nhà máy, công đoạn, nhóm công đoạn, dòng sản phẩm, đơn vị). **Đã có.**
  - Nhân sự (MSNV). **Đã có.**
  - Phân quyền 3 chiều.
  - E-Sign dùng chung.
  - Thông báo.
  - Nhật ký hệ thống.
  - Thiết lập.
  - Đổi mật khẩu. **Đã có.**
- **Dashboard:** không có riêng. Quản trị viên xem tình trạng tài khoản và nhật ký.
- **Bảng:**
  - Người dùng và quyền: `profiles`, `role_rights`.
  - Danh mục nhà máy và công đoạn: `plant`, `plant_alias`, `stages`, `stage_meta`, `stage_alias`, `processes`, `lsx_cat_map`.
  - Thiết lập và nhật ký: `app_settings`, `cfg_log`.
  - E-Sign: `esign_*` (0007, 0009).
  - Thông báo (0008).
  - Mới: *`perm_scope`*, nếu phạm vi nhà máy cần tách khỏi phạm vi công đoạn.
- **Liên kết:**
  - Mọi phân hệ dùng chung danh mục và quyền.
  - E-Sign phục vụ ký IO 5 cấp, BBGH và phiếu lỗi.
  - Thông báo báo cho người duyệt và người nhận việc.
- **Phân quyền 3 chiều:**
  - Chiều 1 (phân hệ) và chiều 2 (chức năng) = mã quyền dạng `<phân hệ>.<chức năng>`, như hệ thống cũ (`data.t`, `scan.cg`…). Mã mới thêm theo phân hệ: `po.*`, `io.*`, `kho.*`, `kt.*`…
  - Chiều 3 (phạm vi):
    - Nhà máy lấy từ `profiles.plant`. Riêng KHOI xem được cả 3 nhà máy.
    - Công đoạn: "Mọi công đoạn" hoặc "Công đoạn được gán", như hệ thống cũ.

### 1. Quản trị đơn hàng

- **Mục:**
  - Tổng quan đơn hàng.
  - Khách hàng (cây danh mục nhiều cấp).
  - PO khách hàng (nhập tay hoặc từ Excel).
  - Báo giá (tạm chưa dùng, quản trị viên bật lại được).
  - Biên bản giao hàng khách (BBGH 3 bước).
  - Theo dõi giao hàng.
  - Dự báo / Hợp đồng khung, danh mục sản phẩm & đóng kiện, chuyến cont (mốc 5C; quy tắc mục 13).
- **Dashboard:**
  - Số PO đang mở và tổng giá trị.
  - PO sắp đến hạn hoặc trễ giao.
  - Tỷ lệ giao đúng hạn.
  - Báo giá chờ khách phản hồi.
  - Tiến độ của từng PO (lấy từ các LSX của PO đó).
- **Bảng (đã làm ở Mốc 4, migration 0032):**
  - *`customer_node`*: cây danh mục khách hàng nhiều cấp; *`customer`*: khách hàng, gắn vào một nút.
  - *`po`*, *`po_line`*, *`po_delivery`* (+ *`po_delivery_line`*): PO, hạng mục, đợt giao.
  - *`lsx_po_line`*: bảng nối LSX ↔ hạng mục, kèm số lượng (nhiều – nhiều, cùng 1 PO); `lsx_plan.po_id`.
  - *`quote`*, *`quote_line`*: báo giá.
  - *`bb_note`*, *`bb_note_line`*: BBGH dùng chung (loại giao khách / giao nội bộ).
  - *`customer_contact`*: nhiều người liên hệ của khách (0033).
  - *`po_comm`*, *`dh_file`*, *`dh_log`*, *`dh_notice`*: trao đổi khách, hồ sơ đính kèm, nhật ký, thông báo.
- **Liên kết:**
  - PO → LSX qua `lsx_plan.po_id` và `lsx_po_line`. Một PO có thể có nhiều LSX.
  - Theo dõi giao hàng đọc BBGH giao khách đã duyệt; tiến độ LSX (phân hệ 6) chỉ để gợi ý "sẵn sàng giao".
  - Báo giá được khách chấp nhận thì chuyển thành PO.

### 2. Kế hoạch & lệnh sản xuất

- **Mục:**
  - Tổng quan kế hoạch.
  - Lệnh sản xuất: tạo LSX từ 3 nguồn (PO / Phiếu yêu cầu BLĐ / Chỉ đạo BLĐ, đã chốt); lệnh M / L / F.
  - Đề xuất LSX chờ duyệt.
  - Dừng / tiếp tục / hủy LSX.
  - Gantt.
  - Cân tải.
  - Cảnh báo trễ.
- **Dashboard:**
  - LSX theo trạng thái và nhà máy đầu mối.
  - Đề xuất chờ TP KH duyệt.
  - LSX trễ hoặc có nguy cơ trễ (quy tắc `DELAY_RULES` cũ).
  - Tải công đoạn theo tuần.
- **Bảng:**
  - Đã có:
    - `lsx_plan`, `lsx_seq`: LSX và cấp số theo tháng.
    - `lsx_proposal`, `lsx_src_log`: đề xuất BLĐ và nhật ký nguồn.
    - `lsx_stage`, `lsx_summary`, `lsx_history`.
  - Dự kiến:
    - *`lsx_status_log`*: dừng, tiếp tục, hủy.
    - *`lsx_plan_step`*: kế hoạch ngày theo công đoạn, dùng cho Gantt và cân tải.
- **Liên kết:**
  - Nhận PO từ phân hệ 1.
  - Nhận BOM từ phân hệ 3. Phát hành BOM là bước sinh `items`.
  - Lệnh F sinh từ phiếu lỗi (phân hệ 7) và lấy nguồn của LSX gốc.
  - Dừng hoặc hủy LSX chặn quét (phân hệ 6), chặn cấp phát (phân hệ 5) và báo cho các IO liên quan (phân hệ 4).

### 3. Kỹ thuật

- **Mục:**
  - Tổng quan kỹ thuật.
  - Up BOM: đọc BOM chuẩn, sheet ĐMVT(CHÍNH), theo cách đọc của hệ thống cũ.
  - Kiểm tra cấu trúc BOM.
  - Tên tương đương công đoạn.
  - Phát hành BOM vào LSX.
  - So sánh / đổi BOM.
  - Công nghệ máy.
  - Nesting: gợi ý dùng remnant trước tấm mới.
- **Dashboard:**
  - BOM chờ kiểm tra hoặc chờ phát hành.
  - BOM có lỗi cấu trúc.
  - Cột công đoạn chưa ghép được với danh mục.
  - Số phiếu công nghệ máy đã in.
  - Tỷ lệ nesting có dùng remnant.
- **Bảng:**
  - Đã có:
    - `items`: chi tiết đã phát hành, gồm `parent_id`, `lvl`, `steps`.
    - `stage_alias`: tên tương đương.
    - `cn_config`: công nghệ máy (0003, 0011).
    - Hàm kiểm tra BOM: 0022.
    - Nesting: 0020.
  - Mốc 3 đang làm dở:
    - *`lsx_bom`*: phiên bản BOM theo LSX.
    - *`items.bom_origin`*: nguồn gốc.
  - Dự kiến:
    - *`bom_version`* và *`bom_line`*: BOM lưu riêng trước khi phát hành, để so sánh và đổi BOM.
- **Liên kết:**
  - BOM gắn vào một LSX đã tạo.
  - Trình tự công đoạn của từng chi tiết quyết định: điểm sinh IO (phân hệ 4), định mức cấp phát (phân hệ 5), công đoạn quét (phân hệ 6).
  - Nesting đọc danh sách remnant (phân hệ 5).

### 4. Đơn hàng nội bộ (IO)

- **Mục:**
  - Tổng quan IO.
  - Tạo / danh sách IO. IO chỉ có ở điểm đổi mã nhà máy và không tự sinh.
  - Ký 5 cấp tại nhà máy đặt.
  - Nhận / từ chối.
  - BBGH.
  - Đối chiếu.
  - Hóa đơn nội bộ.
- **Dashboard:**
  - IO theo trạng thái.
  - IO đang chờ mình ký.
  - IO trễ cam kết.
  - Giá trị đặt và nhận giữa các nhà máy.
  - BBGH chưa ký.
- **Bảng:**
  - Đã có, BBGH của hệ thống cũ: `bb_lot`, `bb_scan`, `bbgh_log`, `bbgh_edit_log`. Ký qua `esign_*`.
  - Dự kiến:
    - *`io`*, *`io_line`*. Mỗi IO = 1 LSX × 1 nhà máy thực hiện × 1 đợt giao.
    - *`io_sign`*: 5 cấp, hoặc dùng `esign_req`.
    - *`io_invoice`*.
- **Liên kết:**
  - Mỗi dòng IO mang mã LSX và chi tiết (`items.id`).
  - Số đã giao lấy từ chuyển giao và BBGH (phân hệ 6 và 4).
  - Giá thành (phân hệ 10) đọc đơn giá IO.

- **Luồng PO "chỉ đứng pháp nhân" (đã chốt 24/12/2026, quy tắc mục 10.19; làm khi xây IO):**
  1. IO trọn gói: nhà máy pháp nhân đặt một nhà máy sản xuất chính → LSX mang mã nhà máy sản xuất, gắn PO + hạng mục + IO.
  2. IO gia công: nhà máy sản xuất chính đặt nhà máy cùng làm (không mở LSX riêng).
  3. Ngoại lệ hạng mục tách bạch: nhiều IO trọn gói, mỗi nhà máy sản xuất một LSX.
  4. LSX phải gắn IO trọn gói đã duyệt mới phát hành; TP KH nhà máy sản xuất "cho phép sản xuất trước" (lý do, nhật ký).
- **Form Tạo LSX (mốc 5):** PO loại này bắt buộc chọn nhà máy sản xuất, không chọn được nhà máy pháp nhân; PO khác mặc định mã nhà máy chủ trì. Người lập LSX ở nhà máy sản xuất phải chọn được hạng mục của PO dù không xem được PO đó (đã chốt 24/12/2026: thấy số PO, khách, hạng mục; không thấy giá — 0039, `lsx_po_chon`).
- **Câu hỏi chờ chốt:** đơn giá IO trọn gói lấy theo đâu.

### 5. Kho vật tư

- **Mục:**
  - Tổng quan kho.
  - Vật tư & tồn kho: mọi loại vật tư, thay Google Sheet.
  - Nhập kho.
  - Cấp phát theo định mức BOM.
  - Cấp phôi gia công.
  - Kiểm kê.
  - Remnant.
  - Đề nghị mua (tạm).
  - Nhập tồn đầu kỳ từ Excel.
- **Remnant:**
  - Thông tin: mã và nhãn QR riêng, vật liệu, độ dày, kích thước còn lại, vị trí, LSX sinh ra nó.
  - Khi cắt xong: tấm cũ hết, các remnant mới được tạo.
- **Dashboard:**
  - Tồn kho theo loại và nhà máy.
  - Vật tư dưới ngưỡng.
  - Remnant dùng được, theo vật liệu và độ dày.
  - Cấp phát theo LSX so với định mức.
  - Đề nghị mua đang chờ.
- **Bảng dự kiến:**
  - *`material`*: danh mục vật tư.
  - *`stock_txn`*: nhập, xuất, chuyển, kiểm kê.
  - *`stock_balance`*: tồn kho.
  - *`remnant`*, cùng *`remnant_txn`*.
  - *`issue_slip`*: phiếu cấp phát hoặc cấp phôi.
  - *`purchase_req`*.
- **Liên kết:**
  - Định mức lấy từ BOM của LSX (phân hệ 3).
  - Mỗi lần cấp phát và mỗi remnant ghi mã LSX.
  - Nesting (phân hệ 3) đề xuất remnant trước.
  - Đề nghị mua chuyển sang Mua hàng (phân hệ 8) ở Giai đoạn 2.

### 6. Tiến độ sản xuất (giống hệ thống cũ)

- **Mục:**
  - Tổng quan. **Đã có.**
  - Quét QR tiến độ. **Đã có.**
  - Nhập tiến độ từ Excel.
  - Chuyển giao. **Đã có.**
  - Lệnh & In QR. **Đã có**: xem lệnh và in nhãn QR chi tiết (0059).
  - Báo hủy chi tiết.
  - Lịch sử. **Đã có.**
  - Báo cáo tiến độ. **Đã có.**
  - Báo cáo đồng bộ.
- **Dashboard:**
  - Đang làm, trễ, xong theo nhà máy.
  - Hàng chờ nhận.
  - Sản lượng 14 ngày.
  - Công đoạn chậm nhất.
- **Bảng:**
  - Tiến độ và chuyển giao: `progress`, `handover`, `scan_batches`, `prog_day`.
  - Tổng hợp: `item_sum`, `item_sum_off`, `item_stage_summary`.
  - Báo hủy: `item_cancel_log`, `sync_deleted`.
- **Liên kết:**
  - Đọc chi tiết của LSX (phân hệ 2 và 3).
  - Chuyển giao giữa hai nhà máy khác mã là căn cứ số giao của IO (phân hệ 4).
  - Màn hình quét dùng chung với Scan kiểm tra (phân hệ 7).
  - Tiến độ LSX nuôi phần Theo dõi giao hàng (phân hệ 1).

### 7. Chất lượng

- **Mục:**
  - Tổng quan chất lượng.
  - Scan kiểm tra: một chế độ của màn hình quét chung.
  - Phiếu lỗi.
  - Xử lý phiếu lỗi.
  - Lô chờ kiểm.
  - Danh mục chất lượng.
- **Dashboard:**
  - Phiếu lỗi đang mở và đã xử lý.
  - Lô chờ kiểm.
  - Tỷ lệ lỗi theo công đoạn và nhà máy.
  - Chi phí lỗi (0017).
  - Lệnh F đã phát sinh.
- **Bảng:** đã có, SQL của hệ thống cũ: `qc_ticket`, `qc_lot`, `qc_log` (0012, 0015, 0017).
- **Liên kết:**
  - Phiếu lỗi mang mã LSX và chi tiết.
  - Xử lý phiếu lỗi có thể sinh **lệnh F** (phân hệ 2), lấy nguồn của LSX gốc.
  - Phiếu lỗi mở chặn báo hủy chi tiết (`item_busy`).

### Trung tâm điều hành (làm sau cùng của Giai đoạn 1)

- **Bàn làm việc của tôi**, theo người đăng nhập: việc đang chờ mình ở mọi phân hệ. Ví dụ:
  - Đề xuất LSX chờ duyệt.
  - IO chờ ký.
  - Hàng chờ nhận.
  - Phiếu lỗi chờ xử lý.
  - Phiếu cấp phát chờ duyệt.
- **Dashboard lãnh đạo khối**, lấy từ dashboard của các phân hệ:
  - Đơn hàng, LSX, IO.
  - Tiến độ và trễ hạn.
  - Chất lượng.
  - Kho.
  - Tải của 3 nhà máy.

### Giai đoạn 2 – 3

- **8. Mua hàng & gia công ngoài:**
  - Từ đề nghị mua (phân hệ 5) ra đơn mua.
  - Gia công ngoài cho các bước bên ngoài (KTV, SMRM, NMKHAC, NCC).
- **9. Thiết bị & bảo trì:**
  - Danh sách máy (dùng chung với Công nghệ máy).
  - Kế hoạch bảo trì; thời gian bảo trì trừ vào cân tải.
- **10. Giá thành sản xuất:** giá thành theo LSX, gồm vật tư cấp phát, giờ công đoạn, IO, gia công ngoài và chi phí lỗi.

## 4. Menu trong phần mềm

- Cấu hình ở `src/lib/menu.ts` (`MENU`). Menu **2 tầng** (chốt 24/12/2026):
  - **Thanh phân hệ** (cột trái 88px, nền #00529C): biểu tượng + tên ngắn (`short`). Phân hệ Giai đoạn 2–3 gộp vào một ô "Giai đoạn 2–3".
  - **Khung mục con** (220px) ngay bên phải: tiêu đề là tên đầy đủ của phân hệ; luôn hiện khi đang ở trong phân hệ; nút « thu khung, bấm phân hệ thì mở lại; nhớ theo người dùng. Màu ở biến `--sm-*` (`globals.css`).
  - Bấm phân hệ chỉ mở khung, không chuyển trang.
  - Mục đã làm hiện theo quyền.
  - Mục chưa làm có nhãn "Sắp có" và mở trang chung `/sap-co/<phân hệ>/<mục>`. Trang này hiện mô tả mục và dashboard dự kiến.
- **Nhóm mục con** (khai báo ở `group` của từng mục; mỗi mục có `icon` lucide): tiêu đề nhỏ in hoa, giữa các mục có đường mảnh, giữa các nhóm đường đậm hơn. Ô "Giai đoạn 2–3" chia theo phân hệ rồi theo nhóm.
- **Số việc chờ** cạnh mục (theo người đăng nhập, ẩn khi bằng 0): Biên bản giao hàng = số ở tab "Việc của tôi"; Chuyển giao = số dòng chờ công đoạn của mình nhận. Phân hệ mới làm thì thêm vào `useViecCho`.

| Phân hệ | Nhóm và mục |
|---|---|
| Trung tâm điều hành | **Tổng quan**: Dashboard lãnh đạo khối · **Thực hiện**: Bàn làm việc của tôi |
| Quản trị đơn hàng | **Tổng quan**: Tổng quan đơn hàng · **Danh mục**: Khách hàng, Sản phẩm & đóng kiện · **Giao dịch**: Dự báo / Hợp đồng khung, PO khách hàng, Báo giá, Biên bản giao hàng · **Theo dõi**: Theo dõi giao hàng, Chuyến cont |
| Kế hoạch & lệnh sản xuất | **Tổng quan**: Tổng quan kế hoạch · **Giao dịch**: Lệnh sản xuất (tạo LSX 3 nguồn), Đề xuất LSX chờ duyệt, Dừng / tiếp tục / hủy LSX · **Theo dõi**: Kế hoạch tuần theo sản phẩm, Gantt, Cân tải, Cảnh báo trễ |
| Kỹ thuật | **Tổng quan**: Tổng quan kỹ thuật · **Danh mục**: Tên tương đương công đoạn · **Thực hiện**: Up BOM, Kiểm tra cấu trúc BOM, Phát hành BOM vào LSX, So sánh / đổi BOM, Công nghệ máy, Nesting |
| Đơn hàng nội bộ (IO) | **Tổng quan**: Tổng quan IO · **Giao dịch**: Tạo / danh sách IO, Ký 5 cấp, Nhận / từ chối IO, Biên bản giao hàng (BBGH) · **Theo dõi**: Đối chiếu, Hóa đơn nội bộ |
| Kho vật tư | **Tổng quan**: Tổng quan kho · **Danh mục**: Vật tư & tồn kho, Remnant (tấm dư) · **Giao dịch**: Nhập kho, Cấp phát theo định mức BOM, Cấp phôi gia công, Đề nghị mua (tạm), Kiểm kê, Nhập tồn đầu kỳ từ Excel |
| Tiến độ sản xuất | **Tổng quan**: Tổng quan sản xuất · **Thực hiện**: Quét QR tiến độ, Nhập tiến độ từ Excel, Chuyển giao, Lệnh & In QR, Báo hủy chi tiết · **Báo cáo**: Lịch sử quét, Báo cáo tiến độ, Báo cáo đồng bộ |
| Chất lượng | **Tổng quan**: Tổng quan chất lượng · **Danh mục**: Danh mục chất lượng · **Thực hiện**: Scan kiểm tra, Phiếu lỗi, Xử lý phiếu lỗi, Lô chờ kiểm |
| Mua hàng & gia công ngoài | **Tổng quan**: Tổng quan mua hàng · **Giao dịch**: Đề nghị mua → đơn mua, Gia công ngoài |
| Thiết bị & bảo trì | **Tổng quan**: Tổng quan thiết bị · **Danh mục**: Danh sách thiết bị · **Thực hiện**: Kế hoạch bảo trì |
| Giá thành sản xuất | **Tổng quan**: Giá thành theo LSX |
| Nền tảng dùng chung | **Danh mục**: Danh mục sản xuất, Nhân sự · **Quản trị**: Phân quyền, E-Sign, Nhật ký hệ thống, Thiết lập · **Cá nhân**: Thông báo, Đổi mật khẩu |

- **Thứ tự trong menu:**
  1. Trung tâm điều hành.
  2. Các phân hệ 1 → 7.
  3. Nền tảng dùng chung.
  4. "Giai đoạn 2 – 3".
- **Giữ nguyên đường dẫn của các trang đã có:** `/tong-quan`, `/quet`, `/chuyen-giao`, `/lenh`, `/lich-su`, `/bao-cao`, `/danh-muc`, `/nhan-su`, `/doi-mat-khau`.
- **Trên điện thoại:** ngăn kéo (nút ☰ ở Header) hiện danh sách phân hệ; bấm phân hệ thì trượt sang màn mục con có nút quay lại; Esc hoặc bấm ngoài để đóng.
- Tên đơn vị và 3 nhà máy ở thanh trên cùng (máy tính); tài khoản, đổi mật khẩu, đăng xuất ở ô tài khoản góc phải.

## 5. Dữ liệu và mã

- **Mã LSX:**
  - Dạng `PLANT-LINE-YYYYMM-SEQ-L|M|F`.
  - Máy chủ cấp số (`lsx_issue`). STT chạy liên tục trong tháng, chung cho 3 nhà máy.
- **Mã IO:**
  - Dự kiến dạng `IO-<NM đặt>-<NM làm>-YYYYMM-SEQ`.
  - Phải chốt khi làm phân hệ 4.
- **Mã remnant:**
  - Dự kiến dạng `RM-<NM>-YYYYMM-SEQ`, có nhãn QR riêng, quét bằng màn hình quét chung.
  - Phải chốt khi làm phân hệ 5.
- **Migration mới:** đánh số từ `0031`.
  - Bản Mốc 3 đang làm dở (`0031_quan_ly_lenh.sql`, ở nhánh `moc-3-dang-lam`) **đã chạy trên dev**.
  - Vì vậy migration kế tiếp của bước chốt cấu trúc phải lấy số **0032** trở đi, hoặc dùng lại 0031 khi lấy Mốc 3 ra.

## 6. Câu hỏi nghiệp vụ cần chốt trước khi làm phân hệ 1 (Quản trị đơn hàng)

- **Đã chốt câu 1–5** (23/12/2026): xem `docs/quy-tac-nghiep-vu.md` mục 10.
- **Còn lại:** danh sách kèm phương án đề xuất ở `docs/doi-chieu-chuc-nang.md` mục 4.
