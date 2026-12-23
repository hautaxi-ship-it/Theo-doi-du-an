-- =====================================================================
-- seed/xoa_demo.sql · Xóa dữ liệu demo do seed/01 … 05 tạo. CHỈ chạy trên Supabase thử nghiệm.
-- Chạy: node scripts/chay-sql.mjs --chi supabase/seed/xoa_demo.sql
--   · Xóa chi tiết và LSX demo: PO bắt đầu bằng DEMO-, số phiếu DEMO-, mục đích "DEMO · …" (lệnh F trước, LSX gốc sau),
--     và đề xuất LSX demo (seed/02), tiến độ và chuyển giao demo (seed/03). Lịch sử nguồn (lsx_src_log) tự xóa theo LSX.
--   · Xóa quy trình "DEMO · …", danh mục stage_groups / units chỉ khi còn cờ "demo": true (chưa bị sửa thành dữ liệu thật),
--     và các công đoạn demo không còn chi tiết nào dùng.
--   · Bảng đếm STT (lsx_seq) GIỮ NGUYÊN: số đã cấp không cấp lại (docs/quy-tac-nghiep-vu.md mục 2.1).
-- =====================================================================
begin;

-- Đơn hàng + LSX / tiến độ demo: cùng hàm với nút "Xóa toàn bộ dữ liệu demo" (0034)
select public.demo_purge();

delete from public.stages s
 where s.name in ('Kho THCK', 'Cắt Laser THCK', 'Chấn THCK', 'Hàn THCK', 'Sơn THCK', 'Kho TBDD', 'Hàn Dân dụng', 'Lắp ráp Dân dụng',
                  'Kho NMK', 'Tiện NMK', 'Phay CNC NMK', 'Mài NMK', 'Kho TBCD', 'Cắt Plasma TBCD', 'Hàn KCT TBCD', 'Lắp ráp CCCD TBCD',
                  'Sơn TBCD', 'Đóng kiện TBCD', 'Giao hàng TBCD', 'Mạ kẽm nhúng nóng', 'Gia công SMRM', 'Composite NM khác', 'Khung thân vỏ KTV')
   and not exists (select 1 from public.items i where i.steps ? s.name)
   and not exists (select 1 from public.progress p where p.stage = s.name);

commit;

select 'LSX demo còn lại' as muc, count(*)::text as so_luong from public.lsx_plan
 where po like 'DEMO-%' or coalesce(req_no, '') like 'DEMO-%' or coalesce(purpose, '') like 'DEMO%'
union all select 'Chi tiết demo còn lại', count(*)::text from public.items where po like 'DEMO-%';
