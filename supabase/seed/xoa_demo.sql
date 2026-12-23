-- =====================================================================
-- seed/xoa_demo.sql · Xóa dữ liệu demo do seed/01_danh_muc_lenh.sql tạo. CHỈ chạy trên Supabase thử nghiệm.
-- Chạy: node scripts/chay-sql.mjs --chi supabase/seed/xoa_demo.sql
--   · Xóa chi tiết và LSX demo: PO bắt đầu bằng DEMO-, số phiếu DEMO-, mục đích "DEMO · …" (lệnh F trước, LSX gốc sau),
--     và đề xuất LSX demo (seed/02), tiến độ và chuyển giao demo (seed/03). Lịch sử nguồn (lsx_src_log) tự xóa theo LSX.
--   · Xóa quy trình "DEMO · …", danh mục stage_groups / units chỉ khi còn cờ "demo": true (chưa bị sửa thành dữ liệu thật),
--     và các công đoạn demo không còn chi tiết nào dùng.
--   · Bảng đếm STT (lsx_seq) GIỮ NGUYÊN: số đã cấp không cấp lại (docs/quy-tac-nghiep-vu.md mục 2.1).
-- =====================================================================
begin;

create temp table demo_lsx on commit drop as
  select x.code from public.lsx_plan x
   where x.po like 'DEMO-%' or coalesce(x.req_no, '') like 'DEMO-%' or coalesce(x.purpose, '') like 'DEMO%';
-- Tiến độ (progress) tự xóa theo chi tiết; chuyển giao và BBGH theo dòng quét thì xóa trước (seed/03)
delete from public.bb_scan where pid in (select p.id from public.progress p join public.items i on i.id = p.item_id
                                          where i.po like 'DEMO-%' or i.lsx in (select code from demo_lsx));
delete from public.handover where item_id in (select id from public.items where po like 'DEMO-%' or lsx in (select code from demo_lsx));
delete from public.items where po like 'DEMO-%' or lsx in (select code from demo_lsx);
delete from public.lsx_summary s where not exists (select 1 from public.items i where i.lsx = s.lsx)
  and s.lsx in (select code from demo_lsx);
do $$ begin
  if to_regclass('public.lsx_proposal') is not null then delete from public.lsx_proposal where purpose like 'DEMO%'; end if;
end $$;
delete from public.lsx_plan where code in (select code from demo_lsx) and kind = 'F';
delete from public.lsx_plan where code in (select code from demo_lsx);
delete from public.processes where name like 'DEMO · %';
delete from public.app_settings where key in ('stage_groups', 'units') and value -> 'demo' = 'true'::jsonb;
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
