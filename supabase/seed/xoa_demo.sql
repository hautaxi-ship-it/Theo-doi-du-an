-- =====================================================================
-- seed/xoa_demo.sql · Xóa dữ liệu demo do seed/01_danh_muc_lenh.sql tạo. CHỈ chạy trên Supabase thử nghiệm.
-- Chạy: node scripts/chay-sql.mjs --chi supabase/seed/xoa_demo.sql
--   · Xóa chi tiết và LSX có PO bắt đầu bằng DEMO- (lệnh F trước, LSX gốc sau).
--   · Xóa quy trình "DEMO · …", danh mục stage_groups / units chỉ khi còn cờ "demo": true (chưa bị sửa thành dữ liệu thật),
--     và các công đoạn demo không còn chi tiết nào dùng.
--   · Bảng đếm STT (lsx_seq) GIỮ NGUYÊN: số đã cấp không cấp lại (docs/quy-tac-nghiep-vu.md mục 2.1).
-- =====================================================================
begin;

delete from public.items where po like 'DEMO-%';
delete from public.lsx_summary s where not exists (select 1 from public.items i where i.lsx = s.lsx)
  and exists (select 1 from public.lsx_plan x where x.code = s.lsx and x.po like 'DEMO-%');
delete from public.lsx_plan where po like 'DEMO-%' and kind = 'F';
delete from public.lsx_plan where po like 'DEMO-%';
delete from public.processes where name like 'DEMO · %';
delete from public.app_settings where key in ('stage_groups', 'units') and value -> 'demo' = 'true'::jsonb;
delete from public.stages s
 where s.name in ('Kho THCK', 'Cắt Laser THCK', 'Chấn THCK', 'Hàn THCK', 'Sơn THCK', 'Kho TBDD', 'Hàn Dân dụng', 'Lắp ráp Dân dụng',
                  'Kho NMK', 'Tiện NMK', 'Phay CNC NMK', 'Mài NMK', 'Kho TBCD', 'Cắt Plasma TBCD', 'Hàn KCT TBCD', 'Lắp ráp CCCD TBCD',
                  'Sơn TBCD', 'Đóng kiện TBCD', 'Giao hàng TBCD', 'Mạ kẽm nhúng nóng', 'Gia công SMRM', 'Composite NM khác', 'Khung thân vỏ KTV')
   and not exists (select 1 from public.items i where i.steps ? s.name)
   and not exists (select 1 from public.progress p where p.stage = s.name);

commit;

select 'LSX demo còn lại' as muc, count(*)::text as so_luong from public.lsx_plan where po like 'DEMO-%'
union all select 'Chi tiết demo còn lại', count(*)::text from public.items where po like 'DEMO-%';
