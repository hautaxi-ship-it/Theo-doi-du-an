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
| 5 | `migrations/0024_nha_may_cong_doan.sql` → `0025_ma_lsx_chung.sql` → `0026_tai_khoan_msnv.sql` → `0027_nguon_lsx.sql` → `0028_chan_tu_duyet_de_xuat.sql` → `0029_tien_do_quet.sql` → `0030_tien_do_nhu_cu.sql` | Viết mới cho phần mềm này (Mốc 1; 0027–0028 sau Mốc 1; 0029–0030 Mốc 2) |
| 5b | `migrations/0032_don_hang.sql` (số 0031 dành cho Mốc 3 đang tạm dừng ở nhánh `moc-3-dang-lam`) | Mốc 4 |
| 5c | `migrations/0033_giao_dien_don_hang.sql` | Nâng cấp giao diện đơn hàng |
| 5d | `migrations/0034_khach_hang_cay.sql` | Cây khách hàng, dữ liệu demo |
| 5e | `migrations/0035_po_vong_doi.sql` | Trường mới của PO, vòng đời 6 giai đoạn, bất cập & rủi ro |
| 5f | `migrations/0036_pham_vi_nha_may.sql` | Phạm vi xem số liệu theo nhà máy, tổng quan đơn hàng theo nhà máy |
| 5g | `migrations/0037_po_phap_nhan.sql` | PO "chỉ đứng pháp nhân", cách đếm PO có tham gia |
| 5h | `migrations/0038_lsx_phap_nhan.sql` | LSX của PO "chỉ đứng pháp nhân", mã nhà máy mặc định |
| 5i | `migrations/0039_ke_hoach_lsx.sql` | Mốc 5: kế hoạch LSX, duyệt, dừng / hủy, Gantt, cân tải |
| 5j | `migrations/0040_duyet_sx_truoc_phieu.sql` | Quản trị viên duyệt thay, cho phép sản xuất trước, chặn quét LSX chưa phát hành, tệp phiếu |
| 5k | `migrations/0041_lsx_hang_muc.sql` | LSX nhiều hạng mục PO: SL / hạn / BOM / lịch / đợt / % riêng từng hạng mục |
| 5l | `migrations/0042_lsx_vuot_sl.sql` | Cho phép LSX vượt SL đơn hàng: lý do, TP kế hoạch duyệt |
| 5m | `migrations/0043_lsx_khoa_dong.sql` | Khóa dòng hạng mục PO khi lập / sửa / duyệt LSX đồng thời |
| 5n | `migrations/0044_lsx_tinh_nhanh.sql` | Tính tiến độ theo tập, bảng tính sẵn, phân trang màn Kế hoạch |
| 5o | `migrations/0045_du_bao.sql` | Danh mục sản phẩm, dự báo có phiên bản |
| 5p | `migrations/0046_lsx_gom.sql` | LSX gom nhiều PO theo tuần, mốc khóa kế hoạch |
| 5q | `migrations/0047_chuyen_cont.sql` | Chuyến cont, lập BBGH theo chuyến (demo `seed/11`) |
| 5r | `migrations/0048_dong_san_pham.sql` | Dòng sản phẩm bắt buộc, chặn LSX khác dòng, cảnh báo hạn giao |
| 5s | `migrations/0049_lap_va_trinh.sql` | Lập LSX rồi trình / duyệt trong một giao dịch (`lsx_lap`), tên hạng mục ở bảng PO của lệnh gom |
| 5t | `migrations/0050_lenh_f.sql` | Lệnh F làm lại hàng lỗi: lập và phát hành ngay, trừ / cộng trả số LSX gốc, báo cáo lỗi (demo `seed/12_demo_f.sql`) |
| 5u | `migrations/0051_f_sua_tu_cong_doan.sql` | Lệnh F: "Sửa từ công đoạn" không được sau công đoạn gây lỗi |
| 5v | `migrations/0052_cong_doan_bom.sql` | Mốc 5B phần 1: 13 giai đoạn, danh mục công đoạn BOM (cột AY–FX), quyền `danhmuc.cong_doan_bom` |
| 5w | `migrations/0053_anh_xa_diem_quet.sql` | Nhật ký ánh xạ Cột BOM → Điểm quét |
| 5x | `migrations/0054_diem_quet.sql` | Cột ngừng sử dụng, 7 điểm quét cũ, gán người quét, cảnh báo điểm chưa có người quét |
| 5y | `migrations/0055_import_bom.sql` | Import BOM (phiên bản), tạo chi tiết theo danh mục công đoạn, cân đối vật tư |
| 5z | `migrations/0056_tao_diem_quet.sql` | Tạo 84 điểm quét cho các cột BOM còn lại (một lần), điểm quét SMRM đúng nhà máy |
| 5z1 | `migrations/0057_tong_quan_sx.sql` | Tổng quan sản xuất theo LSX, tồn đọng công đoạn, chi tiết cản tiến độ |
| 5z2 | `migrations/0058_kh_tree_nhanh.sql` | Cây khách hàng nhanh hơn: một truy vấn gộp, thêm chỉ mục (kiểm thử `tests/kh_tree.sql`; demo cụm cha – con `seed/13_demo_cum_han.sql`) |
| 5z3 | `migrations/0059_in_nhan_qr.sql` | In nhãn QR chi tiết: nhật ký in / in lại, cài đặt nhãn dùng chung (kiểm thử `tests/in_nhan.sql`) |
| 5z13 | `migrations/0069_toc_do_ke_hoach.sql` | Sửa ngày dự kiến vô lý, cảnh báo giai đoạn > 60 ngày, trang kế hoạch đọc kết quả tính sẵn, lịch pg_cron `kh-tinh-san` |
| 5z12 | `migrations/0068_bang_ke_hoach.sql` | Trang Kế hoạch sản xuất, Gantt LSX → giai đoạn, tải giai đoạn × nhà máy (`tests/bang_kh.sql`) |
| 5z11 | `migrations/0067_don_vi_mau_rut_dong_kien.sql` | Đơn vị diện tích, file mẫu BOM (cần quản trị viên tải lên ở màn Import BOM), rút kế hoạch, đóng kiện theo kiện |
| 5z10 | `migrations/0066_duyet_ke_hoach.sql` | Mốc 5B phần 5: duyệt kế hoạch 3 bước, kế hoạch gốc; sửa lỗi quyền `kh.*` không tới người dùng (`tests/duyet_kh.sql`) |
| 5z9 | `migrations/0065_tai_don_vi_so_tam.sql` | Đơn vị đường hàn / diện tích sơn, số tạm, tải xưởng gồm mọi LSX đang sản xuất |
| 5z8 | `migrations/0064_de_xuat_bom.sql` | Mốc 5B phần 4: đề xuất kế hoạch từ BOM (năng suất, khối lượng, tải, vật tư, sửa tay; kiểm thử `tests/de_xuat.sql`) |
| 5z7 | `migrations/0063_lich_lam_viec.sql` | Lịch làm việc theo nhà máy (lễ, Tết, làm bù), tốc độ thực tế cho giai đoạn đang làm, ẩn giai đoạn không áp dụng |
| 5z6 | `migrations/0062_kh_xep_lich.sql` | Kế hoạch sơ bộ: theo tiến độ thực tế (“Thực tế”, “Đã qua”), xếp sớm nhất / muộn nhất, khoảng dự phòng |
| 5z5 | `migrations/0061_kh_so_bo.sql` | Mốc 5B phần 3: kế hoạch sơ bộ theo giai đoạn (mẫu theo dòng sản phẩm, ngày nghỉ, lùi lịch; kiểm thử `tests/kh_so_bo.sql`) |
| 5z4 | `migrations/0060_lenh_trang_thai_po.sql` | Trang Lệnh & In QR: trạng thái LSX mới, cột PO, không in nhãn LSX chưa phát hành (kiểm thử `tests/lenh_trang_thai.sql`) |
| 6 | `kiem_tra.sql` | `sql/kiem_tra.sql`, chỉ đọc |
| 7 | `seed/01_danh_muc_lenh.sql` → `seed/02_nguon_lsx_demo.sql` → `seed/03_tien_do_demo.sql` → `seed/04_don_hang_demo.sql` → `seed/05_don_hang_demo_them.sql` → `seed/06_demo_po_vong_doi.sql` | Dữ liệu demo, CHỈ cho Supabase thử nghiệm. Xóa demo: `seed/xoa_demo.sql` |

Thứ tự này dựa trên dòng "Chạy SAU …" ghi trong từng file: v7_1 chạy sau v7, v8 chạy sau v7, 0002 (v8.1) chạy sau v8, các file còn lại nối tiếp nhau.
Đến giờ thứ tự này **chưa chạy thử thật trên Supabase trống**, nên lần chạy đầu ở project `ke-hoach-sx-dev` cũng là lần kiểm chứng.

## Quy ước (theo `BaoCaoTienDoSanXuat/sql/README.md`)

- **Các file 0000–0023 và các file trong `nen/`:** KHÔNG sửa, KHÔNG xóa.
- **Thay đổi mới:** viết thành file mới, đánh số tiếp theo, bắt đầu từ `0024_ten.sql`. Mỗi file phải:
  - chạy lại được nhiều lần một cách an toàn;
  - ghi version vào `public.app_migrations`, và nếu version đã có thì bỏ qua (theo khuôn mẫu của 0018–0023);
  - giữ dòng kiểm quyền `perm_need(...)` ở đầu mọi hàm được dựng lại. Bỏ dòng này đồng nghĩa với mở quyền cho mọi người.
- **Thư mục `migrations/`:** chỉ chứa file bản vá `.sql`. `kiem_tra.sql` để riêng ở thư mục `supabase/`.
- **Thư mục `seed/`:** dữ liệu demo, chỉ dùng cho Supabase thử nghiệm. Tuyệt đối không chạy trên máy chủ thật.
- **Thư mục `tests/`:** kiểm thử SQL chạy trong một giao dịch rồi ROLLBACK, không để lại dữ liệu.

## Các bản vá mới (từ 0024)

| File | Nội dung |
|---|---|
| `0024_nha_may_cong_doan` | Bảng `plant` (7 nhà máy chuẩn, cờ nội bộ / bên ngoài), `plant_alias` (tên đang dùng → mã chuẩn + xưởng, ví dụ Xưởng Dân dụng → THCK/DD), `stage_meta` (loại công đoạn sửa tay). Hàm `plant_of`, `stage_plant`, `stage_kind_auto`, `plant_alias_put`, `stage_kind_put`. |
| `0025_ma_lsx_chung` | Mã LSX mới `NM-DÒNG-YYYYMM-STT-LOẠI`; 12 dòng sản phẩm (`lsx_cats`); `lsx_cat_map` (mã cũ → dòng SP); `lsx_seq` + `lsx_plan` + `lsx_create` (cấp số ở máy chủ, dãy chung cả khối mỗi tháng); `lsx_next_preview`; `lsx_plan_list`; dựng lại `lsx_norm`, `lsx_bad`, `items_lsx_chk`; `lsx_summary.cat` = dòng SP; cột `items.lsx_old`; `cat_view()` cho màn hình Danh mục. |
| `0027_nguon_lsx` | Nguồn phát sinh LSX (`lsx_plan.src` = PO / PHIEU / BLD + trường theo nguồn, ràng buộc `lsx_plan_src_ok`); bảng `lsx_proposal` (Đề xuất LSX theo chỉ đạo BLĐ, chưa cấp số) và `lsx_src_log` (lịch sử nguồn); hàm nội bộ `lsx_issue` (cấp số, dùng chung); dựng lại `lsx_args`, `lsx_create`, `lsx_plan_list`; `lsx_proposal_create / _approve / _reject / _list` (chỉ TP KH nhà máy đầu mối duyệt, `lsx_is_tpkh`), `lsx_attach_po`, `lsx_src_history`. |
| `0028_chan_tu_duyet_de_xuat` | Dựng lại `lsx_proposal_approve`: người lập đề xuất không tự duyệt được (kể cả TP KH); `lsx_proposal_list` thêm `can_approve`, `mine`. |
| `0029_tien_do_quet` | Mốc 2. Nhãn QR cũ (`scan_code_new`, dựng lại `v81_resolve`); loại chuyển giao `cg_kind` (NHA_MAY / BEN_NGOAI / XUONG / CUNG); `tdq_step_cap`; dựng lại `save_scans` (chặn nhảy cóc, chặn quét thẳng bước nhận từ nhà máy / xưởng khác), `undo_scan` (giữ quy tắc cũ, thêm chặn theo trình tự), `confirm_handovers` / `report_received` (thêm khóa). Hàm cho giao diện: `tdq_stages`, `scan_lookup`, `cg_list`, `prog_log`, `bc_tien_do`, `tq_nha_may`. |
| `0030_tien_do_nhu_cu` | Sau duyệt Mốc 2: quy tắc tiến độ GIỐNG HỆT hệ thống cũ — `save_scans`, `undo_scan` trở về bản cũ (bỏ chặn nhảy cóc / chặn quét thẳng bước nhận của 0029, bỏ `tdq_step_cap`). Nhà máy theo dõi `app_settings.tracked_plants` (`track_plants`, `track_plants_put`), `tdq_esteps` (bước bên ngoài tính vào nhà máy gửi đi), `tdq_plant_of`. Dựng lại `tdq_stages`, `scan_lookup`, `cg_list` (thêm `p_plant`), `prog_log`, `bc_tien_do` (thêm `plant_real`, `ext`, `auto`, `n_auto`), `tq_nha_may`. |
| `0026_tai_khoan_msnv` | `profiles.plant / io_title / must_change_pw`; dựng lại `is_active`, `is_admin`, `can_do`, `perm_need` để chặn khi chưa đổi mật khẩu; `my_profile`, `pw_change`; Nhân sự cơ bản `nv_list / nv_create / nv_update / nv_set_lock / nv_reset_pw` (dùng lại `admin_create_user`, `admin_reset_password`, `admin_set_lock`, `perm_put`). |
| `0032_don_hang` | Mốc 4 Quản trị đơn hàng: cây khách hàng (`customer_node`, `customer`), `po` / `po_line` / `po_delivery`, `quote`, BBGH dùng chung (`bb_note`, loại KHACH / NOI_BO), `lsx_po_line`, trao đổi khách, hồ sơ đính kèm (bucket riêng tư `dh`), nhật ký, thông báo; quyền `po.*`, `bbgh.*` và 3 chức vụ mới; dựng lại `lsx_create` (nguồn PO phải chọn PO + hạng mục) và `perm_codes`. Bảng mới không cấp quyền đọc thẳng, chỉ qua hàm SQL. |
| `0033_giao_dien_don_hang` | Bật / tắt phân hệ Báo giá (`sub_modules`, trigger chặn ghi báo giá khi tắt), `customer_contact`, hồ sơ khách 360° (`kh_ho_so`), BBGH lưu nháp + thông tin vận chuyển. |
| `0034_khach_hang_cay` | Nhánh lá đứng thay khách → bản ghi khách; mã khách tự đặt; `kh_delete`; cờ `is_demo`, `demo_preview` / `demo_delete` / `demo_purge`. |
| `0035_po_vong_doi` | PO: ngày nhận, hạn hợp đồng, NV kinh doanh, CV kế hoạch, chỉ đạo (`po_write`, `po_import` dựng lại); giai đoạn vòng đời tự tính `po_stage_auto`, chỉnh tay `po_stage_set`; `po_risk` + `po_risk_save`; `po_people`; dựng lại `po_row`, `po_get`. |
| `0036_pham_vi_nha_may` | `profiles.xem_nm` + `nm_duoc` / `nm_ok` / `nv_xem_put`; trigger chặn ghi chứng từ nhà máy ngoài phạm vi; hàm đọc đơn hàng và tổng quan sản xuất lọc theo phạm vi; `dh_tong_quan(p)` viết lại; `tq_san_luong`. |
| `0037_po_chi_dung_phap_nhan` | `po.chi_phap_nhan`; dựng lại `po_row`, `po_write`, `po_import`, `dh_tong_quan`. |
| `0038_lsx_po_phap_nhan` | Trigger chặn LSX trái quy tắc; `lsx_create`, `lsx_plan_list` viết lại; `po_chuoi`. |
| `0039_ke_hoach_lsx` | Cột kế hoạch trên `lsx_plan`; bảng `lsx_dot`, `lsx_lich`, `stage_std`, `stage_cap`, `lsx_request`, `lsx_log`; quyền `lsx.*`, `danhmuc.*`; chặn phân bổ vượt và quét khi dừng. Seed demo: `seed/08`, kiểm thử: `tests/ke_hoach.sql`. |
| `0040_duyet_sx_truoc_phieu` | `qtv_duyet()` và công tắc; cột `lsx_plan.sx_truoc`; bảng `lsx_file` + chính sách Storage; `lsx_dung_chan` chặn Nháp / Chờ duyệt. |
| `0041_lsx_hang_muc` | `lsx_po_line.due`, `items.po_line_id`, `lsx_lich.line_id`, bảng `lsx_dot_line`; `lsx_hm_tinh` / `lsx_pct`; thiết lập `lsx_form.lech_ngay`. Seed demo: `seed/09`. |
| `0042_lsx_vuot_sl` | `lsx_plan.vuot_ly_do` / `vuot_ghi_chu` / `vuot_truoc`, `lsx_po_line.xep_at`; `lsx_vuot`, `lsx_line_sl`; bỏ chặn cứng phân bổ vượt. Seed demo: `seed/10`. |
| `0043_lsx_khoa_dong` | `lsx_khoa_dong` / `lsx_khoa_lsx`; thứ tự khóa: `po_line` → `lsx_plan` → `lsx_seq`. |
| `0045_du_bao` | `san_pham`, `du_bao*`; `du_bao_bang` / `du_bao_save`; `gom_cfg`. |
| `0046_lsx_gom` | `lsx_plan.gom/sp_code/customer_id/tuan`, nguồn `DU_BAO`, đề nghị `DOI_KH`; `lsx_gom_*`, `lsx_tuan_bang`. Test `tests/gom.sql`. |
| `0047_chuyen_cont` | `chuyen`, `chuyen_line`, `bb_note.chuyen_id`; `chuyen_*`. Seed demo: `seed/11`. |
| `0048_dong_san_pham` | Trigger dòng sản phẩm (`san_pham`, `lsx_po_line`); `lsx_canh_bao`. |
| `0044_lsx_tinh_nhanh` | `lsx_cd_dem` / `lsx_cd_ban` (tính sẵn SL theo công đoạn, có đánh dấu thay đổi); `lsx_tinh`, `lsx_gon`, `lsx_rows`; `lsx_ds`, `lsx_tq`, `lsx_gantt(p)` theo trang. |

Bảng `lsx_plan` (đầu LSX) có từ 0025 vì `lsx_create` cần nơi lưu mã đã cấp; Mốc 5 bổ sung cột kế hoạch cho bảng này.

## Chạy tự động bằng script

Lệnh `node scripts/chay-sql.mjs` chạy các file nền 02, 03, toàn bộ `migrations/` theo số thứ tự và `kiem_tra.sql`. Script không chạy file 01 và không chạy seed.
- Kết nối tới Supabase thử nghiệm qua Session pooler. Mật khẩu lấy từ `SUPABASE_DB_PASSWORD` trong `.env.local` và không bao giờ được in ra.
- Nếu gặp lỗi, script dừng ngay. Thêm `--tu 0007` để chạy tiếp từ file có tên chứa `0007`.
- Ngày 23/12/2026 đã chạy trên `ke-hoach-sx-dev`. Mọi file đều thành công. `kiem_tra.sql` có 92 dòng OK và 1 dòng THIẾU; dòng THIẾU là "Hạng mục LSX", đúng như dự kiến khi project còn trống.
- Chỉ chạy đúng vài file: `node scripts/chay-sql.mjs --chi supabase/seed/01_danh_muc_lenh.sql` (hoặc một file trong `tests/`).
- Ngày 23/12/2026 đã chạy 0024–0026 và seed trên `ke-hoach-sx-dev`: `kiem_tra.sql` 93/93 OK.
- Ngày 23/12/2026 đã chạy 0027 (`--tu 0027`) và `seed/02_nguon_lsx_demo.sql`, rồi 0028 (`--tu 0028`): `kiem_tra.sql` 93/93 OK.

- Ngày 23/12/2026 đã chạy 0029 (`--tu 0029`) và `seed/03_tien_do_demo.sql`, rồi 0030 (`--tu 0030`) và chạy lại seed/03 (thêm mã LSX cũ): `kiem_tra.sql` 93/93 OK.

## Kiểm thử

| Lệnh | Kiểm tra |
|---|---|
| `node scripts/chay-sql.mjs --chi supabase/tests/lsx_seq.sql` | Cú pháp mã LSX, cấp số tuần tự, lỗi thì hoàn tác không mất số, hủy / xóa giữ số, lệnh F, chi tiết chỉ vào LSX đã tạo, chặn khi chưa đổi mật khẩu. Kết thúc bằng ROLLBACK. |
| `node scripts/chay-sql.mjs --chi supabase/tests/lsx_nguon.sql` | Nguồn phát sinh: thiếu trường bắt buộc của từng nguồn bị từ chối, nguồn BLĐ không tạo thẳng; đề xuất không cấp số; quản trị viên / TBP KH / TP KH nhà máy khác / người lập tự duyệt đều bị chặn; từ chối bắt buộc lý do, không tốn số; duyệt cấp đúng số tiếp theo; PO bổ sung có lịch sử; lệnh F lấy nguồn LSX gốc; ràng buộc bảng. Kết thúc bằng ROLLBACK. |
| `node scripts/chay-sql.mjs --chi supabase/tests/tien_do.sql` | Tiến độ (quy tắc hệ thống cũ): vượt SL/ĐH và số ≤ 0 bị chặn; ghi bước sau khi bước trước chưa báo thành công và bước trước được tự bù; hoàn tác bước sau thì bước trước trở về số cũ; chuyển giao xác nhận / trả lại, tự đóng theo lũy kế hiệu lực; nhãn QR cũ và mới; nhà máy theo dõi và bước bên ngoài; lịch sử, báo cáo, tổng quan. Kết thúc bằng ROLLBACK. |
| `node scripts/test-quet-dong-thoi.mjs` | Hai người quét cùng lúc: 24 lần quét 1 cái vào chi tiết SL 10 → đúng 10 lần được ghi; 2 người cùng quét 6 → 1 người được ghi; hai bước quét song song → mỗi bước đúng 10. Tạo tài khoản thử 99990002 và LSX thử rồi tự xóa. |
| `node scripts/test-lsx-seq.mjs [50] [10]` | 50 lệnh `lsx_create` song song qua 10 kết nối: không trùng số, không lỗ hổng. Tự xóa dữ liệu thử và đưa bảng đếm về số cũ nếu không ai khác tạo LSX trong lúc chạy. |
| `node scripts/test-tai-khoan.cjs` | Luồng tài khoản qua supabase-js: tạo MSNV, đăng nhập mật khẩu mặc định, bị chặn tới khi đổi, đổi mật khẩu, đặt lại, khóa / mở khóa. Tạo tài khoản thử 99990001 rồi tự xóa. |

Tất cả chỉ chạy trên Supabase thử nghiệm.
