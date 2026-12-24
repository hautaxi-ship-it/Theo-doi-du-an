-- =====================================================================
-- seed/09_demo_lsx_hang_muc.sql · DỮ LIỆU DEMO LSX nhiều hạng mục — CHỈ chạy trên Supabase thử nghiệm. Chạy SAU 0041 và seed/08.
--  · PO DEMO-PO-HM-01 có 3 hạng mục SL khác nhau (8 cái / 3 bộ / 24 bộ), hạn giao cách nhau hơn 30 ngày, 1 hạng mục quá hạn
--  · 1 LSX gồm cả 3 hạng mục, BOM riêng (Mục 1.x, 2.x, 3.x), 2 đợt, đã phát hành, có vài lần quét
--  · Gắn chi tiết của các LSX demo nhiều hạng mục cũ vào hạng mục
-- Chạy lại an toàn (đã có thì bỏ qua). Xóa: seed/xoa_demo.sql
-- =====================================================================
begin;

do $$
declare a uuid; td date := public.v8_today(); cus bigint; po_ bigint; l1 bigint; l2 bigint; l3 bigint; c text; r record; it uuid;
begin
  if not exists (select 1 from public.app_migrations m where m.version = '0041') then raise exception 'Chạy migrations đến 0041 trước'; end if;
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw and email not like '9999%' order by email limit 1;
  if a is null then raise exception 'Cần một quản trị viên đang hoạt động'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);

  -- chi tiết của LSX demo nhiều hạng mục có từ trước 0041 (không đổi SL, không đổi Mục)
  update public.items set qty_per_product = 1 where lsx like 'THCK-CKXD-%' and po = 'DEMO-PO-KCT-01' and po_line_id is null and qty_per_product = qty_required;
  for r in select i.id, k.line_id
             from public.items i
             join public.lsx_plan x on x.code = i.lsx
             join public.po_line pl on pl.po_id = x.po_id
             join public.lsx_po_line k on k.lsx_code = x.code and k.line_id = pl.id
            where i.po_line_id is null and i.cancel_at is null
              and ((x.po = 'DEMO-PO-KCT-01' and pl.seq = i.item_no::int)
                or (x.po = 'DEMO-PO-SMRM-01' and pl.seq = case when i.part_code = 'KG40-40' or (x.kind = 'L' and i.part_code = 'KG40-30') then 2 else 1 end)) loop
    update public.items set po_line_id = r.line_id where id = r.id;
  end loop;

  if exists (select 1 from public.po where po_no = 'DEMO-PO-HM-01') then raise notice 'PO demo nhiều hạng mục đã có — bỏ qua'; return; end if;
  select customer_id into cus from public.po where po_no = 'DEMO-PO-SMRM-01';
  if cus is null then raise exception 'Cần chạy các seed đơn hàng trước'; end if;
  insert into public.po (customer_id, po_no, po_date, plant, project, value_usd, is_demo)
  values (cus, 'DEMO-PO-HM-01', td - 40, 'TBCD', 'Lô rơ moóc và phụ kiện (demo)', 250000, true) returning id into po_;
  insert into public.po_line (po_id, seq, name, qty, unit, due, price_usd) values (po_, 1, 'Sơ mi rơ moóc xương 40ft', 8, 'cái', td + 75, 25000) returning id into l1;
  insert into public.po_line (po_id, seq, name, qty, unit, due, price_usd) values (po_, 2, 'Thùng ben tháo rời', 3, 'bộ', td + 40, 9000) returning id into l2;
  insert into public.po_line (po_id, seq, name, qty, unit, due, price_usd) values (po_, 3, 'Chân chống dự phòng', 24, 'bộ', td - 3, 900) returning id into l3;

  c := public.lsx_tao(jsonb_build_object('src', 'PO', 'plant', 'TBCD', 'line', 'SMRM', 'kind', 'L',
         'order_name', 'Sơ mi rơ moóc xương 40ft, Thùng ben tháo rời, Chân chống dự phòng',
         'start_date', (td - 20)::text,
         'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 8), jsonb_build_object('line_id', l2, 'qty', 3), jsonb_build_object('line_id', l3, 'qty', 24)),
         'dots', jsonb_build_array(
            jsonb_build_object('start_date', (td - 20)::text, 'due_date', (td - 5)::text, 'lines', jsonb_build_array(
              jsonb_build_object('line_id', l1, 'qty', 4), jsonb_build_object('line_id', l2, 'qty', 1), jsonb_build_object('line_id', l3, 'qty', 24))),
            jsonb_build_object('start_date', (td - 4)::text, 'due_date', (td + 38)::text, 'lines', jsonb_build_array(
              jsonb_build_object('line_id', l1, 'qty', 4), jsonb_build_object('line_id', l2, 'qty', 2))))))  ->> 'code';
  update public.lsx_plan set is_demo = true where code = c;

  -- BOM riêng từng hạng mục: SL cần = SL hạng mục × định mức; Mục đánh theo hạng mục
  for r in select * from (values
      (l1, '1.1', 'XR40-10', 'Dầm dọc chính', 2, '["Cắt Plasma TBCD","Hàn KCT TBCD","Sơn TBCD"]'),
      (l1, '1.2', 'XR40-20', 'Đà ngang', 12, '["Cắt Laser THCK","Chấn THCK","Hàn KCT TBCD"]'),
      (l2, '2.1', 'TB-10', 'Vách thùng', 4, '["Cắt Laser THCK","Chấn THCK","Hàn THCK","Sơn THCK"]'),
      (l3, '3.1', 'CC-10', 'Ống chân chống', 2, '["Tiện NMK","Hàn KCT TBCD"]')) v(line, muc, ma, ten, dm, steps) loop
    insert into public.items (lsx, po, po_line_id, item_no, part_code, part_name, qty_required, qty_per_product, steps, delivery_date, order_name)
    values (c, 'DEMO-PO-HM-01', r.line, r.muc, r.ma, r.ten, 1, r.dm, r.steps::jsonb, td + 40, 'Lô rơ moóc và phụ kiện (demo)');
  end loop;
  perform public.lsx_xep_ghi(c, array['Cắt Laser THCK', 'Chấn THCK', 'Cắt Plasma TBCD', 'Tiện NMK', 'Hàn THCK', 'Hàn KCT TBCD', 'Sơn THCK', 'Sơn TBCD']);
  perform public.lsx_trinh(c);
  perform public.lsx_duyet(c, true);

  -- vài lần quét: hạng mục 1 làm được một phần, hạng mục 3 (quá hạn) còn dở
  for r in select * from (values ('1.1', 'Cắt Plasma TBCD', 16), ('1.1', 'Hàn KCT TBCD', 8), ('1.2', 'Cắt Laser THCK', 96), ('1.2', 'Chấn THCK', 48),
                                 ('2.1', 'Cắt Laser THCK', 6), ('3.1', 'Tiện NMK', 36)) v(muc, cd, sl) loop
    select id into it from public.items where lsx = c and item_no = r.muc;
    perform set_config('app.ho_skip', '', true);
    perform public.save_scans(jsonb_build_array(jsonb_build_object('item_id', it, 'stage', r.cd, 'visit', 1, 'qty', r.sl)));
  end loop;
end $$;

commit;

select x.code, l.name, k.qty, k.due, h.pct
  from public.lsx_plan x join public.lsx_po_line k on k.lsx_code = x.code join public.po_line l on l.id = k.line_id
  cross join lateral public.lsx_hm_tinh(x.code) h
 where x.po like 'DEMO-%' and h.line_id = k.line_id and (select count(*) from public.lsx_po_line z where z.lsx_code = x.code) > 1
 order by x.code, l.seq;
