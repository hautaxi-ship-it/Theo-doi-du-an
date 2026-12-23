-- =====================================================================
-- seed/04_don_hang_demo.sql · DỮ LIỆU DEMO — CHỈ chạy trên Supabase thử nghiệm. KHÔNG chạy trên máy chủ thật.
-- Chạy SAU 0032, seed/01 và seed/02. Chạy lại an toàn: đã có PO demo thì bỏ qua. Xóa: seed/xoa_demo.sql
--   · Khách: xuất khẩu (Mỹ, Úc), trong nước (Miền Nam), PO mẫu cho 2 khách THACO có sẵn (Thaco Tải, THISO).
--   · 5 PO: DEMO-PO-SMRM-01 (USD), DEMO-PO-KCT-01 (nhiều hạng mục, TRỄ), DEMO-PO-DOGA-01, DEMO-PO-THISO-01, DEMO-PO-UC-01.
--     SMRM-01 và KCT-01 trùng số PO với LSX demo nên tự ghép, hạng mục nối bằng lsx_lines_write. LSX đồ gá là nguồn BLĐ (seed/02) nên không nối.
--   · 2 BBGH: DEMO-BBGH-01 đã duyệt, DEMO-BBGH-02 chờ kiểm tra (ghi thẳng, người lập / ký là tên giả "Demo · …").
--   · 1 báo giá đang chờ khách, 1 ghi chú trao đổi, 1 link hồ sơ.
-- =====================================================================
begin;

do $$
declare a uuid; td date := public.v8_today(); k_my bigint; k_uc bigint; k_nam bigint; k_tai bigint; k_thiso bigint;
  p_smrm bigint; p_kct bigint; p_doga bigint; q bigint; n bigint; c record;
begin
  if not exists (select 1 from public.app_migrations m where m.version = '0034') then raise exception 'Chạy migrations đến 0034 trước'; end if;
  if exists (select 1 from public.po where po_no like 'DEMO-%') then raise notice 'Đã có PO demo — bỏ qua'; return; end if;
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  if a is null then raise exception 'Cần một quản trị viên đang hoạt động'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  -- báo giá đang tạm tắt (0033): bật trong giao dịch này để tạo dữ liệu mẫu, tắt lại ở cuối
  update public.app_settings set value = value || '{"bao_gia": true}' where key = 'sub_modules';

  k_my := (public.kh_save(jsonb_build_object('node_id', (select id from public.customer_node where name = 'Thị trường Mỹ'),
     'code', 'DEMO-US01', 'name', 'Pacific Trailer LLC (demo)', 'address', 'California, USA', 'contact', 'John (demo)')) ->> 'id')::bigint;
  k_uc := (public.kh_save(jsonb_build_object('node_id', (select id from public.customer_node where name = 'Thị trường Úc'),
     'code', 'DEMO-AU01', 'name', 'Southern Cross Haulage (demo)')) ->> 'id')::bigint;
  k_nam := (public.kh_save(jsonb_build_object('node_id', (select id from public.customer_node where name = 'Miền Nam'),
     'code', 'DEMO-MN01', 'name', 'Công ty Kho lạnh Phương Nam (demo)', 'tax_code', 'DEMO-0300000000')) ->> 'id')::bigint;
  -- Thaco Tải, THISO là khách THẬT trên cây (0034): chỉ PO mẫu mang cờ demo
  select id into k_tai from public.customer where name = 'Thaco Tải' order by id limit 1;
  if k_tai is null then k_tai := (public.kh_save(jsonb_build_object('node_id', (select id from public.customer_node where name = 'THACO AUTO'), 'name', 'Thaco Tải')) ->> 'id')::bigint; end if;
  select id into k_thiso from public.customer where name = 'THISO' order by id limit 1;
  if k_thiso is null then k_thiso := (public.kh_save(jsonb_build_object('node_id', (select id from public.customer_node where name = 'Khách hàng trong hệ thống THACO'), 'name', 'THISO')) ->> 'id')::bigint; end if;

  p_smrm := (public.po_save(jsonb_build_object('customer_id', k_my, 'po_no', 'DEMO-PO-SMRM-01', 'po_date', (td - 20)::text, 'plant', 'TBCD',
     'project', 'Sơ mi rơ moóc sàn 40ft xuất Mỹ',
     'lines', jsonb_build_array(
        jsonb_build_object('name', 'Sơ mi rơ moóc sàn 40ft', 'code', 'SMRM-40', 'qty', '11', 'unit', 'xe', 'price_usd', '18500', 'due', (td + 50)::text),
        jsonb_build_object('name', 'Bộ phụ tùng kèm theo', 'qty', '11', 'unit', 'bộ', 'price_usd', '650', 'due', (td + 50)::text)),
     'batches', jsonb_build_array(
        jsonb_build_object('due', (td + 20)::text, 'note', 'Xe mẫu', 'lines', '[{"idx":0,"qty":1},{"idx":1,"qty":1}]'::jsonb),
        jsonb_build_object('due', (td + 50)::text, 'note', 'Loạt 10 xe', 'lines', '[{"idx":0,"qty":10},{"idx":1,"qty":10}]'::jsonb)))) ->> 'id')::bigint;
  p_kct := (public.po_save(jsonb_build_object('customer_id', k_nam, 'po_no', 'DEMO-PO-KCT-01', 'po_date', (td - 45)::text, 'plant', 'THCK',
     'project', 'Kết cấu thép kho lạnh',
     'lines', jsonb_build_array(
        jsonb_build_object('name', 'Cột thép H300', 'code', 'KL-C01', 'qty', '24', 'unit', 'cái', 'price_vnd', '8500000', 'due', (td - 3)::text),
        jsonb_build_object('name', 'Kèo thép', 'code', 'KL-K01', 'qty', '12', 'unit', 'cái', 'price_vnd', '12000000', 'due', (td + 6)::text),
        jsonb_build_object('name', 'Panel cách nhiệt', 'code', 'KL-P01', 'qty', '120', 'unit', 'tấm', 'price_vnd', '950000', 'due', (td + 15)::text)))) ->> 'id')::bigint;
  p_doga := (public.po_save(jsonb_build_object('customer_id', k_tai, 'po_no', 'DEMO-PO-DOGA-01', 'po_date', (td - 15)::text, 'plant', 'NMK',
     'project', 'Đồ gá hàn khung',
     'lines', jsonb_build_array(jsonb_build_object('name', 'Đồ gá hàn khung', 'code', 'DG-01', 'qty', '2', 'unit', 'bộ', 'price_vnd', '145000000', 'due', (td + 25)::text)))) ->> 'id')::bigint;
  perform public.po_save(jsonb_build_object('customer_id', k_thiso, 'po_no', 'DEMO-PO-THISO-01', 'po_date', (td - 2)::text, 'plant', 'TBCD',
     'project', 'Xe đẩy hàng siêu thị',
     'lines', jsonb_build_array(jsonb_build_object('name', 'Xe đẩy hàng', 'qty', '200', 'unit', 'chiếc', 'price_vnd', '1250000', 'due', (td + 40)::text))));
  perform public.po_save(jsonb_build_object('customer_id', k_uc, 'po_no', 'DEMO-PO-UC-01', 'po_date', (td - 5)::text, 'plant', 'TBCD',
     'project', 'Sơ mi rơ moóc ben xuất Úc',
     'lines', jsonb_build_array(jsonb_build_object('name', 'Sơ mi rơ moóc ben 3 trục', 'qty', '5', 'unit', 'xe', 'price_usd', '32000', 'due', (td + 75)::text))));

  -- Nối LSX demo (đã tự ghép po_id theo số PO) với hạng mục
  for c in select x.code, x.kind, x.po_id from public.lsx_plan x where x.po_id in (p_smrm, p_kct, p_doga) and x.kind in ('L', 'M') and x.status <> 'HUY' loop
    perform public.lsx_lines_write(c.code, (select jsonb_agg(jsonb_build_object('line_id', l.id,
        'qty', case when c.po_id = p_smrm then case when c.kind = 'M' then 1 else 10 end else l.qty end)) from public.po_line l where l.po_id = c.po_id));
  end loop;

  -- BBGH
  insert into public.bb_note (doc_no, po_id, delivery_id, deliver_date, status, note, created_name, checked_at, checked_name, approved_at, approved_name)
  select 'DEMO-BBGH-01', p_kct, d.id, td - 4, 'DA_DUYET', 'Giao đợt cột thép đầu tiên', 'Demo · Nhân viên cung ứng', now(), 'Demo · TB cung ứng', now(), 'Demo · TP KH THCK'
    from public.po_delivery d where d.po_id = p_kct order by d.due limit 1 returning id into n;
  insert into public.bb_note_line (note_id, po_line_id, qty) select n, l.id, 10 from public.po_line l where l.po_id = p_kct and l.seq = 1;
  insert into public.bb_note (doc_no, po_id, delivery_id, deliver_date, note, created_name)
  select 'DEMO-BBGH-02', p_doga, d.id, td, 'Giao 1 bộ đồ gá', 'Demo · Nhân viên cung ứng' from public.po_delivery d where d.po_id = p_doga limit 1 returning id into n;
  insert into public.bb_note_line (note_id, po_line_id, qty) select n, l.id, 1 from public.po_line l where l.po_id = p_doga;

  -- Báo giá chờ khách, trao đổi, link hồ sơ
  q := (public.bg_save(jsonb_build_object('quote_no', 'DEMO-BG-01', 'customer_id', k_uc, 'quote_date', (td - 1)::text, 'valid_to', (td + 30)::text, 'plant', 'TBCD',
     'project', 'Rơ moóc lồng', 'lines', jsonb_build_array(jsonb_build_object('name', 'Sơ mi rơ moóc lồng', 'qty', '3', 'unit', 'xe', 'price_usd', '27000')))) ->> 'id')::bigint;
  perform public.bg_status(q, 'DA_GUI');
  perform public.po_comm_add(p_kct, 'Khách hỏi tiến độ kèo thép; hẹn trả lời trong tuần (ghi chú demo).');
  perform public.dh_file_add(jsonb_build_object('ent', 'po', 'ent_id', p_smrm, 'kind', 'LINK', 'url', 'https://example.com/po-demo.pdf', 'name', 'Bản PO khách gửi (link demo)'));
  update public.app_settings set value = value || '{"bao_gia": false}' where key = 'sub_modules';
  raise notice 'Đã tạo dữ liệu demo đơn hàng';
end $$;

commit;

select 'Khách demo' as muc, count(*)::text as so_luong from public.customer where code like 'DEMO-%'
union all select 'PO demo', count(*)::text from public.po where po_no like 'DEMO-%'
union all select 'LSX đã nối hạng mục', count(distinct lsx_code)::text from public.lsx_po_line
union all select 'BBGH demo', count(*)::text from public.bb_note where doc_no like 'DEMO-%';
