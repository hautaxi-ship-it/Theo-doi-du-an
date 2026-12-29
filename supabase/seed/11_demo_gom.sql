-- =====================================================================
-- seed/11_demo_gom.sql · DỮ LIỆU DEMO Mốc 5C — CHỈ chạy trên Supabase thử nghiệm. Chạy SAU 0048.
--  · 1 khách xuất khẩu, 3 mẫu sản phẩm (3 BOM), dự báo 3 tháng (v1 rồi v2), 30 PO nhỏ
--  · 4 LSX tuần (dòng LKPT): 2 lệnh tuần này (đóng băng: một đã xong, một đang làm), 1 lệnh tuần sau, 1 lệnh theo dự báo (nháp, Dự kiến)
--    Lệnh nào cũng chỉ gom PO có hạn giao từ tuần sản xuất trở đi.
--  · 3 chuyến cont: 1 đã xuất, 1 đủ hàng, 1 chưa đầy
-- Chạy lại an toàn (đã có thì bỏ qua). Xóa: seed/xoa_demo.sql
-- =====================================================================
begin;

do $$
declare a uuid; td date := public.v8_today(); t0 date := public.tuan_dau(public.v8_today()); kh bigint; node bigint; i int; sp text; q int; han date;
  m date := date_trunc('month', public.v8_today())::date; r jsonb; tw date; c0 text; c1 text; c2 text; cf text; c text; h1 bigint; h2 bigint; x record; lines jsonb; tong numeric; z record;
begin
  if not exists (select 1 from public.app_migrations v where v.version = '0048') then raise exception 'Chạy migrations đến 0048 trước'; end if;
  -- demo bản cũ (mã LSX mang dòng tự đặt CCTR / CSXT / GDLO): xóa đúng phần demo 5C rồi nạp lại
  select id into kh from public.customer where code = 'DEMO-KH-XK' and is_demo;
  if found and exists (select 1 from public.lsx_plan where customer_id = kh and line in ('CCTR', 'CSXT', 'GDLO')) then
    delete from public.chuyen where customer_id = kh;
    delete from public.bb_scan where pid in (select p.id from public.progress p join public.items i on i.id = p.item_id join public.lsx_plan y on y.code = i.lsx where y.customer_id = kh);
    delete from public.handover where item_id in (select i.id from public.items i join public.lsx_plan y on y.code = i.lsx where y.customer_id = kh);
    delete from public.items where lsx in (select code from public.lsx_plan where customer_id = kh);
    delete from public.lsx_summary where lsx in (select code from public.lsx_plan where customer_id = kh);
    delete from public.lsx_po_line where lsx_code in (select code from public.lsx_plan where customer_id = kh);
    delete from public.lsx_plan where customer_id = kh;
    delete from public.du_bao where customer_id = kh;
    delete from public.dh_log where (ent = 'po' and ent_id in (select id from public.po where customer_id = kh))
       or (ent = 'bb' and ent_id in (select b.id from public.bb_note b join public.po o on o.id = b.po_id where o.customer_id = kh)) or (ent = 'kh_cus' and ent_id = kh);
    delete from public.bb_note where po_id in (select id from public.po where customer_id = kh);
    delete from public.po where customer_id = kh;
    delete from public.customer where id = kh;
    raise notice 'Đã xóa demo 5C cũ';
  end if;
  if exists (select 1 from public.customer where code = 'DEMO-KH-XK') then raise notice 'Demo 5C đã có — bỏ qua'; return; end if;
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw and email not like '9999%' order by email limit 1;
  if a is null then raise exception 'Cần một quản trị viên đang hoạt động'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);

  select id into node from public.customer_node where name ilike '%Mỹ%' order by id limit 1;
  insert into public.customer (node_id, code, name, is_demo) values (coalesce(node, (select min(id) from public.customer_node)), 'DEMO-KH-XK', 'Northwind Trailer Parts (demo xuất khẩu)', true) returning id into kh;
  insert into public.san_pham (code, name, unit, line, bo_kien, kien_20, kien_40, is_demo) values
    ('DEMO-SP-A', 'Chân chống trailer 2 tấc', 'bộ', 'LKPT', 10, 45, 100, true),
    ('DEMO-SP-B', 'Cảng sau xe tải', 'bộ', 'LKPT', 20, 24, 50, true),
    ('DEMO-SP-C', 'Giá đỡ lốp dự phòng', 'bộ', 'LKPT', 5, 90, 200, true)
  on conflict (code) do update set line = excluded.line, is_demo = true;

  -- dự báo 3 tháng, v1 rồi v2 (khách tăng mẫu A, giảm mẫu C tháng sau)
  lines := '[]'::jsonb;
  for i in 0 .. 2 loop
    for x in select * from (values ('DEMO-SP-A', 5000), ('DEMO-SP-B', 3000), ('DEMO-SP-C', 2000)) v(sp, q) loop
      lines := lines || jsonb_build_object('sp_code', x.sp, 'thang', (m + make_interval(months => i))::date, 'qty', x.q);
    end loop;
  end loop;
  r := public.du_bao_save(jsonb_build_object('customer_id', kh, 'plant', 'THCK', 'hd_no', 'HĐK-DEMO-2027/01', 'rows', lines));
  update public.du_bao set is_demo = true where id = (r ->> 'id')::bigint;

  -- 30 PO nhỏ, luân phiên 3 mẫu, hạn giao rải 3 – 62 ngày
  for i in 1 .. 30 loop
    sp := (array['DEMO-SP-A', 'DEMO-SP-B', 'DEMO-SP-C'])[1 + (i - 1) % 3];
    q := case sp when 'DEMO-SP-A' then 300 + (i % 4) * 100 when 'DEMO-SP-B' then 200 + (i % 3) * 100 else 100 + (i % 3) * 50 end;
    han := td + 3 + (i - 1) * 2;
    insert into public.po (customer_id, po_no, po_date, plant, project, is_demo)
    values (kh, 'DEMO-PO-XK-' || lpad(i::text, 2, '0'), td - 30, 'THCK', 'Đơn hàng xuất khẩu (demo)', true);
    perform public.po_save(jsonb_build_object('id', (select id from public.po where po_no = 'DEMO-PO-XK-' || lpad(i::text, 2, '0') and customer_id = kh),
      'customer_id', kh, 'po_no', 'DEMO-PO-XK-' || lpad(i::text, 2, '0'), 'po_date', (td - 30)::text, 'plant', 'THCK',
      'lines', jsonb_build_array(jsonb_build_object('name', (select name from public.san_pham where code = sp), 'code', sp, 'qty', q, 'unit', 'bộ', 'due', han::text))));
  end loop;

  -- 3 LSX tuần gom PO mẫu A (tuần này, tuần sau) và mẫu B (tuần này), mỗi lệnh một BOM
  for i in 1 .. 3 loop
    sp := (array['DEMO-SP-A', 'DEMO-SP-A', 'DEMO-SP-B'])[i];
    tw := t0 + (array[0, 7, 0])[i];
    lines := '[]'::jsonb; tong := 0;
    for z in select l.id, l.qty - coalesce((select sum(k.qty) from public.lsx_po_line k where k.line_id = l.id), 0) as con
               from public.po_line l join public.po o on o.id = l.po_id
              where o.customer_id = kh and l.code = sp and l.due >= tw order by l.due loop
      continue when z.con <= 0;
      exit when tong >= (array[1300, 1200, 800])[i];
      lines := lines || jsonb_build_object('line_id', z.id, 'qty', z.con); tong := tong + z.con;
    end loop;
    c := public.lsx_gom_tao(jsonb_build_object('nguon', 'PO', 'plant', 'THCK', 'customer_id', kh, 'sp_code', sp, 'tuan', tw,
           'qty', tong + case when i = 1 then 40 else 0 end, 'vuot_ly_do', case when i = 1 then 'HAO_HUT' end, 'vuot_ghi_chu', case when i = 1 then 'Bù hao hụt (demo)' end,
           'lines', lines)) ->> 'code';
    update public.lsx_plan set is_demo = true where code = c;
    for x in select * from (values ('1', 'CT-10', 'Thân chính', 1, '["Cắt Laser THCK","Chấn THCK","Hàn THCK","Sơn THCK"]'),
                                   ('2', 'CT-20', 'Bản mã', 4, '["Cắt Laser THCK","Sơn THCK"]')) v(muc, ma, ten, dm, steps) loop
      insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, qty_per_product, steps, delivery_date, order_name)
      values (c, '', x.muc, sp || '-' || x.ma, x.ten, 1, x.dm, x.steps::jsonb, td + 7 * i, 'Demo gom PO');
    end loop;
    perform public.lsx_xep_ghi(c, array['Cắt Laser THCK', 'Chấn THCK', 'Hàn THCK', 'Sơn THCK']);
    perform public.lsx_trinh(c);
    perform public.lsx_duyet(c, true);
    if i = 1 then c0 := c; elsif i = 2 then c1 := c; else c2 := c; end if;
  end loop;

  -- tiến độ: lệnh tuần này xong hết; hai lệnh sau làm một phần
  insert into public.item_stage_summary (item_id, stage, visit, k, qty)
  select it.id, s.stage, s.visit, s.k, floor(it.qty_required * case when it.lsx = c0 then 1 when it.lsx = c1 then 0.35 else 0.15 end)
    from public.items it cross join lateral public.v8_steps(it.steps) s where it.lsx in (c0, c1, c2)
  on conflict (item_id, stage, visit) do update set qty = excluded.qty;

  -- LSX theo dự báo (vùng Dự kiến), còn nháp
  cf := public.lsx_gom_tao(jsonb_build_object('nguon', 'DU_BAO', 'plant', 'THCK', 'customer_id', kh, 'sp_code', 'DEMO-SP-C', 'tuan', t0 + 35,
          'qty', ceil(2000.0 / public.thang_so_tuan(public.tuan_thang(t0 + 35))))) ->> 'code';
  update public.lsx_plan set is_demo = true where code = cf;

  -- v2: khách tăng mẫu A, giảm mẫu C ở hai tháng sau → phần mềm tự sửa lệnh nháp / tạo đề nghị
  lines := '[]'::jsonb;
  for i in 1 .. 2 loop
    lines := lines || jsonb_build_object('sp_code', 'DEMO-SP-A', 'thang', (m + make_interval(months => i))::date, 'qty', 6000)
                   || jsonb_build_object('sp_code', 'DEMO-SP-C', 'thang', (m + make_interval(months => i))::date, 'qty', 1600);
  end loop;
  perform public.du_bao_save(jsonb_build_object('customer_id', kh, 'plant', 'THCK', 'reason', 'Khách cập nhật kế hoạch quý (demo)', 'rows', lines));

  -- v3: tăng mẫu A ngay tháng này → đề nghị tăng SL lệnh tuần sau (vùng Chắc chắn), chờ TP kế hoạch duyệt
  perform public.du_bao_save(jsonb_build_object('customer_id', kh, 'plant', 'THCK', 'reason', 'Khách bổ sung sản lượng tháng này (demo)',
    'rows', jsonb_build_array(jsonb_build_object('sp_code', 'DEMO-SP-A', 'thang', public.tuan_thang(t0 + 7), 'qty', 5600))));

  -- Chuyến cont 1: lấy 2 dòng đầu mẫu A (đã xong) → BBGH duyệt → đã xuất
  select jsonb_agg(jsonb_build_object('line_id', line_id, 'qty', qty)) into lines
    from (select k.line_id, k.qty from public.lsx_po_line k where k.lsx_code = c0 order by k.due limit 2) t;
  h1 := (public.chuyen_save(jsonb_build_object('so', 'DEMO-CONT-01', 'customer_id', kh, 'plant', 'THCK', 'loai', '40', 'ngay_dong', td::text, 'etd', (td + 2)::text, 'lines', lines)) ->> 'id')::bigint;
  perform public.chuyen_bbgh(h1);
  update public.bb_note set status = 'DA_DUYET', checked_at = now(), checked_name = 'Demo', approved_at = now(), approved_name = 'Demo' where chuyen_id = h1;
  perform public.chuyen_status(h1, 'DA_DONG');
  perform public.chuyen_status(h1, 'DA_XUAT');
  -- Chuyến 2: hàng đã sẵn (phần còn lại của lệnh tuần này)
  select jsonb_agg(jsonb_build_object('line_id', line_id, 'qty', qty)) into lines
    from (select k.line_id, k.qty, sum(k.qty) over (order by k.due, k.line_id) as cong from public.lsx_po_line k
           where k.lsx_code = c0 and not exists (select 1 from public.chuyen_line cl where cl.po_line_id = k.line_id) order by k.due) t where cong <= 1000;
  if lines is not null then
    h2 := (public.chuyen_save(jsonb_build_object('so', 'DEMO-CONT-02', 'customer_id', kh, 'plant', 'THCK', 'loai', '40', 'ngay_dong', (td + 5)::text, 'etd', (td + 8)::text, 'lines', lines)) ->> 'id')::bigint;
  end if;
  -- Chuyến 3: chưa đầy, hàng chưa đủ, sát ngày đóng
  select jsonb_agg(jsonb_build_object('line_id', line_id, 'qty', qty)) into lines
    from (select k.line_id, k.qty from public.lsx_po_line k where k.lsx_code = c2 order by k.due limit 1) t;
  perform public.chuyen_save(jsonb_build_object('so', 'DEMO-CONT-03', 'customer_id', kh, 'plant', 'THCK', 'loai', '40', 'ngay_dong', (td + 2)::text, 'etd', (td + 4)::text, 'lines', lines));
  update public.chuyen set is_demo = true where customer_id = kh;
  raise notice 'Đã tạo demo 5C: %, %, %, %', c0, c1, c2, cf;
end $$;

commit;
