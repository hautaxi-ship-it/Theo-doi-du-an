-- =====================================================================
-- seed/01_danh_muc_lenh.sql · DỮ LIỆU DEMO — CHỈ chạy trên Supabase thử nghiệm (ke-hoach-sx-dev). KHÔNG chạy trên máy chủ thật.
-- Chạy SAU 0026. Chạy lại an toàn: phần nào đã có thì bỏ qua. Sau đó chạy seed/02_nguon_lsx_demo.sql (cần 0027). Xóa demo: seed/xoa_demo.sql.
-- Chạy: node scripts/chay-sql.mjs --chi supabase/seed/01_danh_muc_lenh.sql
-- Nội dung:
--   · Danh mục: 8 tên nhà máy (đúng tên hệ thống cũ), nhóm công đoạn, 23 công đoạn (THCK, Xưởng Dân dụng, NMK, TBCD, bước bên ngoài),
--     đơn vị giao nhận, quy trình mẫu. Giá trị app_settings có cờ "demo": true để xoa_demo nhận ra.
--   · 4 LSX tạo bằng lsx_create (máy chủ cấp số như thật), đóng vai quản trị viên đầu tiên; chi tiết có trình tự công đoạn
--     đi qua nhiều nhà máy: THCK → TBCD, NMK → TBCD, bước bên ngoài (mạ kẽm), THCK ↔ Xưởng Dân dụng (cùng nhà máy, không IO).
--   · PO bắt đầu bằng DEMO-. Ngày giao tính theo ngày hiện tại.
-- =====================================================================
begin;

do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0026') then raise exception 'Chạy migrations đến 0026 trước khi nạp demo'; end if;
end $$;

-- 1. Công đoạn
insert into public.stages (name, seq) values
  ('Kho THCK', 100), ('Cắt Laser THCK', 110), ('Chấn THCK', 120), ('Hàn THCK', 130), ('Sơn THCK', 140),
  ('Kho TBDD', 200), ('Hàn Dân dụng', 210), ('Lắp ráp Dân dụng', 220),
  ('Kho NMK', 300), ('Tiện NMK', 310), ('Phay CNC NMK', 320), ('Mài NMK', 330),
  ('Kho TBCD', 400), ('Cắt Plasma TBCD', 410), ('Hàn KCT TBCD', 420), ('Lắp ráp CCCD TBCD', 430), ('Sơn TBCD', 440),
  ('Đóng kiện TBCD', 450), ('Giao hàng TBCD', 460),
  ('Mạ kẽm nhúng nóng', 900), ('Gia công SMRM', 910), ('Composite NM khác', 920), ('Khung thân vỏ KTV', 930)
on conflict (name) do nothing;

-- 2. Nhà máy, nhóm công đoạn (stage_groups) — chỉ nạp khi chưa có
insert into public.app_settings (key, value, updated_at) values ('stage_groups', jsonb_build_object(
  'demo', true,
  'list', jsonb_build_array('THCK', 'NMK', 'SMRM', 'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO', 'Thiết Bị Chuyên Dụng',
                            'TỔNG CÔNG TY THIẾT BỊ CƠ KHÍ DÂN DỤNG', 'NM KHÁC', 'NCC Ngoài'),
  'map', jsonb_build_object(
    'Kho THCK', 'THCK', 'Cắt Laser THCK', 'THCK', 'Chấn THCK', 'THCK', 'Hàn THCK', 'THCK', 'Sơn THCK', 'THCK',
    'Kho TBDD', 'TỔNG CÔNG TY THIẾT BỊ CƠ KHÍ DÂN DỤNG', 'Hàn Dân dụng', 'TỔNG CÔNG TY THIẾT BỊ CƠ KHÍ DÂN DỤNG',
    'Lắp ráp Dân dụng', 'TỔNG CÔNG TY THIẾT BỊ CƠ KHÍ DÂN DỤNG',
    'Kho NMK', 'NMK', 'Tiện NMK', 'NMK', 'Phay CNC NMK', 'NMK', 'Mài NMK', 'NMK',
    'Kho TBCD', 'Thiết Bị Chuyên Dụng', 'Cắt Plasma TBCD', 'Thiết Bị Chuyên Dụng', 'Hàn KCT TBCD', 'Thiết Bị Chuyên Dụng',
    'Lắp ráp CCCD TBCD', 'Thiết Bị Chuyên Dụng', 'Sơn TBCD', 'Thiết Bị Chuyên Dụng', 'Đóng kiện TBCD', 'Thiết Bị Chuyên Dụng',
    'Giao hàng TBCD', 'Thiết Bị Chuyên Dụng',
    'Mạ kẽm nhúng nóng', 'NCC Ngoài', 'Gia công SMRM', 'SMRM', 'Composite NM khác', 'NM KHÁC',
    'Khung thân vỏ KTV', 'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO'),
  'sub', jsonb_build_array(
    jsonb_build_object('id', 'g_thck_ck', 'n', 'THCK · Xưởng Cơ khí'),
    jsonb_build_object('id', 'g_dd', 'n', 'Xưởng Dân dụng'),
    jsonb_build_object('id', 'g_nmk_gc', 'n', 'NMK · Gia công cơ'),
    jsonb_build_object('id', 'g_tbcd_kct', 'n', 'TBCD · Xưởng Kết cấu thép'),
    jsonb_build_object('id', 'g_tbcd_lr', 'n', 'TBCD · Lắp ráp & hoàn thiện'),
    jsonb_build_object('id', 'g_kho', 'n', 'Kho các nhà máy')),
  'smap', jsonb_build_object(
    'Kho THCK', 'g_kho', 'Cắt Laser THCK', 'g_thck_ck', 'Chấn THCK', 'g_thck_ck', 'Hàn THCK', 'g_thck_ck', 'Sơn THCK', 'g_thck_ck',
    'Kho TBDD', 'g_dd', 'Hàn Dân dụng', 'g_dd', 'Lắp ráp Dân dụng', 'g_dd',
    'Kho NMK', 'g_kho', 'Tiện NMK', 'g_nmk_gc', 'Phay CNC NMK', 'g_nmk_gc', 'Mài NMK', 'g_nmk_gc',
    'Kho TBCD', 'g_kho', 'Cắt Plasma TBCD', 'g_tbcd_kct', 'Hàn KCT TBCD', 'g_tbcd_kct', 'Lắp ráp CCCD TBCD', 'g_tbcd_lr',
    'Sơn TBCD', 'g_tbcd_lr', 'Đóng kiện TBCD', 'g_tbcd_lr', 'Giao hàng TBCD', 'g_tbcd_lr')), now())
on conflict (key) do nothing;

-- 3. Đơn vị giao nhận (demo)
insert into public.app_settings (key, value, updated_at) values ('units', jsonb_build_object('demo', true, 'list', jsonb_build_array(
  jsonb_build_object('name', 'Nhà máy THCK (demo)', 'tax', 'DEMO-THCK'),
  jsonb_build_object('name', 'Nhà máy NMK (demo)', 'tax', 'DEMO-NMK'),
  jsonb_build_object('name', 'Nhà máy Thiết Bị Chuyên Dụng (demo)', 'tax', 'DEMO-TBCD'),
  jsonb_build_object('name', 'Xưởng Dân dụng – THCK (demo)', 'tax', 'DEMO-DD'),
  jsonb_build_object('name', 'NCC mạ kẽm (demo)', 'tax', 'DEMO-NCC1'))), now())
on conflict (key) do nothing;

-- 4. Quy trình mẫu
insert into public.processes (name, stages, seq)
select x.n, x.s, x.o from (values
  ('DEMO · Kết cấu thép TBCD', array['Kho TBCD', 'Cắt Plasma TBCD', 'Hàn KCT TBCD', 'Sơn TBCD', 'Đóng kiện TBCD', 'Giao hàng TBCD'], 1),
  ('DEMO · Tấm cắt THCK cấp TBCD', array['Kho THCK', 'Cắt Laser THCK', 'Chấn THCK', 'Kho TBCD', 'Hàn KCT TBCD'], 2),
  ('DEMO · Gia công cơ NMK', array['Kho NMK', 'Tiện NMK', 'Phay CNC NMK', 'Mài NMK'], 3)) x(n, s, o)
where not exists (select 1 from public.processes p where p.name = x.n);

-- 5. LSX và chi tiết (cấp số bằng lsx_issue; LSX chỉ có số PO, seed/04 nhập PO sẽ tự ghép)
do $$
declare a uuid; m jsonb; l jsonb; k jsonb; g jsonb; td date := public.v8_today();
begin
  if exists (select 1 from public.lsx_plan where po like 'DEMO-%') then raise notice 'Đã có LSX demo — bỏ qua phần LSX'; return; end if;
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  if a is null then raise exception 'Cần một quản trị viên đang hoạt động để tạo LSX demo'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);

  m := public.lsx_issue('{"plant":"TBCD","line":"SMRM","kind":"M","po":"DEMO-PO-SMRM-01","order_name":"Sơ mi rơ moóc sàn 40ft (mẫu)","note":"Demo"}', null, a, public.cfg_me());
  l := public.lsx_issue('{"plant":"TBCD","line":"SMRM","kind":"L","po":"DEMO-PO-SMRM-01","order_name":"Sơ mi rơ moóc sàn 40ft (loạt 10 xe)","note":"Demo"}', null, a, public.cfg_me());
  k := public.lsx_issue('{"plant":"THCK","line":"CKXD","kind":"L","po":"DEMO-PO-KCT-01","order_name":"Kết cấu thép kho lạnh","note":"Demo"}', null, a, public.cfg_me());
  g := public.lsx_issue('{"plant":"NMK","line":"MOLD","kind":"L","po":"DEMO-PO-DOGA-01","order_name":"Đồ gá hàn khung","note":"Demo"}', null, a, public.cfg_me());

  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, qty_per_product, steps, delivery_date, order_name, kl_dh)
  select x.lsx, x.po, x.ino, x.code, x.name, x.qty, x.sp, x.steps, td + x.dd, x.ord, x.kl from (values
    -- LSX mẫu SMRM (1 xe)
    (m ->> 'code', 'DEMO-PO-SMRM-01', '1', 'KG40-10', 'Dầm dọc chính', 2::numeric, 2::numeric,
       '["Kho TBCD","Cắt Plasma TBCD","Hàn KCT TBCD","Sơn TBCD","Đóng kiện TBCD","Giao hàng TBCD"]'::jsonb, 20, 'Sơ mi rơ moóc sàn 40ft (mẫu)', 900::numeric),
    (m ->> 'code', 'DEMO-PO-SMRM-01', '2', 'KG40-20', 'Bản mã kingpin (THCK cắt, chấn)', 1, 1,
       '["Kho THCK","Cắt Laser THCK","Chấn THCK","Kho TBCD","Hàn KCT TBCD"]'::jsonb, 12, 'Sơ mi rơ moóc sàn 40ft (mẫu)', 45),
    (m ->> 'code', 'DEMO-PO-SMRM-01', '3', 'KG40-30', 'Chốt kingpin (NMK tiện, phay)', 1, 1,
       '["Kho NMK","Tiện NMK","Phay CNC NMK","Kho TBCD","Lắp ráp CCCD TBCD"]'::jsonb, 12, 'Sơ mi rơ moóc sàn 40ft (mẫu)', 12),
    (m ->> 'code', 'DEMO-PO-SMRM-01', '4', 'KG40-40', 'Chân chống (mạ kẽm bên ngoài)', 2, 2,
       '["Kho TBCD","Cắt Plasma TBCD","Mạ kẽm nhúng nóng","Kho TBCD","Lắp ráp CCCD TBCD"]'::jsonb, 15, 'Sơ mi rơ moóc sàn 40ft (mẫu)', 30),
    -- LSX loạt SMRM (10 xe)
    (l ->> 'code', 'DEMO-PO-SMRM-01', '1', 'KG40-10', 'Dầm dọc chính', 20, 2,
       '["Kho TBCD","Cắt Plasma TBCD","Hàn KCT TBCD","Sơn TBCD","Đóng kiện TBCD","Giao hàng TBCD"]'::jsonb, 45, 'Sơ mi rơ moóc sàn 40ft (loạt 10 xe)', 9000),
    (l ->> 'code', 'DEMO-PO-SMRM-01', '2', 'KG40-20', 'Bản mã kingpin (THCK cắt, chấn)', 10, 1,
       '["Kho THCK","Cắt Laser THCK","Chấn THCK","Kho TBCD","Hàn KCT TBCD"]'::jsonb, 35, 'Sơ mi rơ moóc sàn 40ft (loạt 10 xe)', 450),
    (l ->> 'code', 'DEMO-PO-SMRM-01', '3', 'KG40-30', 'Chốt kingpin (NMK tiện, phay)', 10, 1,
       '["Kho NMK","Tiện NMK","Phay CNC NMK","Kho TBCD","Lắp ráp CCCD TBCD"]'::jsonb, 35, 'Sơ mi rơ moóc sàn 40ft (loạt 10 xe)', 120),
    -- LSX kết cấu thép kho lạnh (THCK đầu mối, qua Xưởng Dân dụng)
    (k ->> 'code', 'DEMO-PO-KCT-01', '1', 'KL-C01', 'Cột thép H300', 24, 24,
       '["Kho THCK","Cắt Laser THCK","Hàn THCK","Sơn THCK"]'::jsonb, -3, 'Kết cấu thép kho lạnh', 4800),
    (k ->> 'code', 'DEMO-PO-KCT-01', '2', 'KL-K01', 'Kèo thép (hàn ở Xưởng Dân dụng)', 12, 12,
       '["Kho THCK","Cắt Laser THCK","Kho TBDD","Hàn Dân dụng","Sơn THCK"]'::jsonb, 6, 'Kết cấu thép kho lạnh', 2400),
    (k ->> 'code', 'DEMO-PO-KCT-01', '3', 'KL-P01', 'Panel cách nhiệt (NM khác)', 120, 120,
       '["Composite NM khác","Kho THCK"]'::jsonb, 10, 'Kết cấu thép kho lạnh', 0),
    -- LSX đồ gá hàn (NMK đầu mối)
    (g ->> 'code', 'DEMO-PO-DOGA-01', '1', 'DG-01', 'Thân đồ gá', 2, 1,
       '["Kho NMK","Phay CNC NMK","Mài NMK"]'::jsonb, 25, 'Đồ gá hàn khung', 160),
    (g ->> 'code', 'DEMO-PO-DOGA-01', '2', 'DG-02', 'Tấm đế (THCK cắt laser)', 2, 1,
       '["Kho THCK","Cắt Laser THCK","Kho NMK","Phay CNC NMK"]'::jsonb, 18, 'Đồ gá hàn khung', 40)
  ) x(lsx, po, ino, code, name, qty, sp, steps, dd, ord, kl)
  on conflict (lsx, po, item_no, part_code) do nothing;

  raise notice 'Đã tạo LSX demo: %, %, %, %', m ->> 'code', l ->> 'code', k ->> 'code', g ->> 'code';
end $$;

commit;

-- Tóm tắt
select 'Công đoạn' as muc, count(*)::text as so_luong from public.stages
union all select 'LSX demo', count(*)::text from public.lsx_plan where po like 'DEMO-%'
union all select 'Chi tiết demo', count(*)::text from public.items where po like 'DEMO-%';
