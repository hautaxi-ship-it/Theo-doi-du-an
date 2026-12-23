-- =====================================================================
-- seed/05_don_hang_demo_them.sql · DỮ LIỆU DEMO — CHỈ chạy trên Supabase thử nghiệm. Chạy SAU 0033 và seed/04.
-- Chạy lại an toàn (đã có khách DEMO-MB01 thì bỏ qua). Xóa: seed/xoa_demo.sql
--   · Thêm 3 khách demo, 5 PO (đủ 10), mỗi PO 2 đợt (đủ 18 đợt: trễ, sắp đến hạn, đã giao đủ).
--   · BBGH đủ trạng thái (ghi thẳng, người ký là tên giả "Demo · …"), thông tin vận chuyển, người liên hệ.
-- =====================================================================
begin;

do $$
declare a uuid; td date := public.v8_today(); r record; k bigint; p bigint; l bigint; n bigint; d bigint;
begin
  if not exists (select 1 from public.app_migrations m where m.version = '0034') then raise exception 'Chạy migrations đến 0034 trước'; end if;
  if not exists (select 1 from public.po where po_no = 'DEMO-PO-KCT-01') then raise exception 'Chạy seed/04 trước'; end if;
  if exists (select 1 from public.customer where code = 'DEMO-MB01') then raise notice 'Đã có — bỏ qua'; return; end if;
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);

  for r in select * from (values
      ('DEMO-MB01', 'Cơ khí Bắc Hà (demo)', 'Miền Bắc'),
      ('DEMO-MT01', 'Vận tải Miền Trung Xanh (demo)', 'Miền Trung'),
      ('DEMO-EU01', 'Nordhaul GmbH (demo)', 'Thị trường Âu – Á')) v(code, name, node) loop
    perform public.kh_save(jsonb_build_object('node_id', (select id from public.customer_node where name = r.node),
       'code', r.code, 'name', r.name, 'address', 'Địa chỉ mẫu'));
  end loop;
  -- người liên hệ mẫu (mang cờ demo, xóa cùng dữ liệu demo)
  for r in select id, code, name from public.customer k where k.is_demo or k.name in ('Thaco Tải', 'THISO', 'Thaco Bus', 'Thaco Kính') loop
    if not exists (select 1 from public.customer_contact where customer_id = r.id) then
      perform public.kh_contacts_put(r.id, jsonb_build_array(
        jsonb_build_object('name', 'Liên hệ DEMO-' || r.code, 'title', 'Phụ trách mua hàng', 'phone', '0900 000 000', 'email', 'demo@example.com'),
        jsonb_build_object('name', 'Thủ kho DEMO-' || r.code, 'title', 'Nhận hàng', 'phone', '0900 000 001')));
      update public.customer_contact set is_demo = true where customer_id = r.id;
    end if;
  end loop;

  -- số PO · khách · nhà máy · ngày PO (so với hôm nay) · hạng mục · SL · ĐVT · giá USD · giá VNĐ · SL đợt 1 · hạn đợt 1 · hạn đợt 2
  for r in select * from (values
      ('DEMO-PO-BH-01', 'DEMO-MB01', 'THCK', -120, 'Khung nhà xưởng', 40, 'tấn', null, '32000000', 25, -60, 5),
      ('DEMO-PO-MT-01', 'DEMO-MT01', 'TBCD', -90, 'Thùng tải ben', 20, 'cái', null, '215000000', 10, -30, -4),
      ('DEMO-PO-EU-01', 'DEMO-EU01', 'TBCD', -60, 'Sơ mi rơ moóc xương', 12, 'xe', '21500', null, 6, -10, 45),
      ('DEMO-PO-BUS-01', 'Thaco Bus', 'NMK', -40, 'Khuôn dập tấm vỏ xe bus', 8, 'bộ', null, '480000000', 4, 3, 30),
      ('DEMO-PO-KINH-01', 'Thaco Kính', 'NMK', -200, 'Giá đỡ kính xuất xưởng', 300, 'cái', null, '1850000', 150, -150, -100))
      v(no, cus, plant, ngay, hm, sl, dvt, usd, vnd, q1, d1, d2) loop
    select id into k from public.customer where code = r.cus or name = r.cus order by id limit 1;
    if k is null then raise exception 'Không thấy khách %', r.cus; end if;
    p := (public.po_save(jsonb_build_object('customer_id', k, 'po_no', r.no, 'po_date', (td + r.ngay)::text, 'plant', r.plant, 'project', r.hm || ' (demo)',
       'lines', jsonb_build_array(jsonb_build_object('name', r.hm, 'qty', r.sl::text, 'unit', r.dvt, 'price_usd', r.usd, 'price_vnd', r.vnd, 'due', (td + r.d2)::text)),
       'batches', jsonb_build_array(
          jsonb_build_object('due', (td + r.d1)::text, 'lines', jsonb_build_array(jsonb_build_object('idx', 0, 'qty', r.q1::text))),
          jsonb_build_object('due', (td + r.d2)::text, 'lines', jsonb_build_array(jsonb_build_object('idx', 0, 'qty', (r.sl - r.q1)::text)))))) ->> 'id')::bigint;
  end loop;

  -- BBGH: số · PO · đợt · số lượng · ngày giao · trạng thái
  for r in select * from (values
      ('DEMO-BBGH-03', 'DEMO-PO-BH-01', 1, 25, -62, 'DA_DUYET'),
      ('DEMO-BBGH-04', 'DEMO-PO-KINH-01', 1, 150, -152, 'DA_DUYET'),
      ('DEMO-BBGH-05', 'DEMO-PO-KINH-01', 2, 150, -96, 'DA_DUYET'),
      ('DEMO-BBGH-06', 'DEMO-PO-MT-01', 1, 10, -2, 'DA_DUYET'),
      ('DEMO-BBGH-07', 'DEMO-PO-EU-01', 1, 6, -1, 'CHO_DUYET'),
      ('DEMO-BBGH-08', 'DEMO-PO-MT-01', 2, 4, -1, 'TRA_LAI'),
      ('DEMO-BBGH-09', 'DEMO-PO-BH-01', 2, 5, -3, 'HUY'),
      ('DEMO-BBGH-10', 'DEMO-PO-BUS-01', 1, 2, 0, 'NHAP')) v(doc, no, dot, sl, ngay, st) loop
    select x.id into p from public.po x where x.po_no = r.no;
    select z.id into d from public.po_delivery z where z.po_id = p and z.no = r.dot;
    select z.id into l from public.po_line z where z.po_id = p limit 1;
    insert into public.bb_note (doc_no, po_id, delivery_id, deliver_date, status, reject_reason, created_name, created_at, created_by,
                                checked_at, checked_name, approved_at, approved_name)
    values (r.doc, p, d, td + r.ngay, r.st, case when r.st = 'TRA_LAI' then 'Thiếu chữ ký bên nhận trên phiếu (demo)' end,
      'Demo · Nhân viên cung ứng', now() + make_interval(days => r.ngay), case when r.st = 'NHAP' then a end,
      case when r.st in ('DA_DUYET', 'CHO_DUYET') then now() + make_interval(days => r.ngay) end,
      case when r.st in ('DA_DUYET', 'CHO_DUYET') then 'Demo · TB cung ứng' end,
      case when r.st = 'DA_DUYET' then now() + make_interval(days => r.ngay) end,
      case when r.st = 'DA_DUYET' then 'Demo · TP kế hoạch' end)
    returning id into n;
    insert into public.bb_note_line (note_id, po_line_id, qty) values (n, l, r.sl);
  end loop;

  update public.bb_note set truck_no = '51C-' || lpad(id::text, 3, '0') || '.' || lpad((id % 90 + 10)::text, 2, '0'),
         driver = 'Tài xế (demo)', receiver = 'Thủ kho bên khách (demo)', place = 'Kho khách hàng (demo)'
   where doc_no like 'DEMO-%' and truck_no is null;
end $$;

commit;

select 'Khách demo' as muc, count(*)::text as so_luong from public.customer where is_demo
union all select 'PO demo', count(*)::text from public.po where po_no like 'DEMO-%'
union all select 'Đợt giao demo', count(*)::text from public.po_delivery d join public.po p on p.id = d.po_id where p.po_no like 'DEMO-%'
union all select 'BBGH demo', count(*)::text from public.bb_note where doc_no like 'DEMO-%';
