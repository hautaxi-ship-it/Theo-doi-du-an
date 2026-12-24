-- =====================================================================
-- seed/10_demo_lsx_vuot_sl.sql · DỮ LIỆU DEMO LSX vượt SL đơn hàng — CHỈ chạy trên Supabase thử nghiệm. Chạy SAU 0042 và seed/09.
--  · PO DEMO-PO-VUOT-01: 2 hạng mục, mỗi hạng mục 10
--  · LSX thứ nhất 5 + 8, đã phát hành; LSX thứ hai 5 + 4 (hạng mục 2 vượt 2), có lý do, đang chờ duyệt
-- Chạy lại an toàn (đã có thì bỏ qua). Xóa: seed/xoa_demo.sql
-- =====================================================================
begin;

do $$
declare a uuid; td date := public.v8_today(); cus bigint; po_ bigint; l1 bigint; l2 bigint; base jsonb; c text;
begin
  if not exists (select 1 from public.app_migrations m where m.version = '0042') then raise exception 'Chạy migrations đến 0042 trước'; end if;
  if exists (select 1 from public.po where po_no = 'DEMO-PO-VUOT-01') then raise notice 'PO demo vượt SL đã có — bỏ qua'; return; end if;
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw and email not like '9999%' order by email limit 1;
  if a is null then raise exception 'Cần một quản trị viên đang hoạt động'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  select customer_id into cus from public.po where po_no = 'DEMO-PO-SMRM-01';
  if cus is null then raise exception 'Cần chạy các seed đơn hàng trước'; end if;

  insert into public.po (customer_id, po_no, po_date, plant, project, value_usd, is_demo)
  values (cus, 'DEMO-PO-VUOT-01', td - 10, 'TBCD', 'Lô hàng thử vượt số lượng (demo)', 80000, true) returning id into po_;
  insert into public.po_line (po_id, seq, name, qty, unit, due, price_usd) values (po_, 1, 'Thùng kín 20ft', 10, 'cái', td + 60, 5000) returning id into l1;
  insert into public.po_line (po_id, seq, name, qty, unit, due, price_usd) values (po_, 2, 'Sàn nâng hạ', 10, 'bộ', td + 70, 3000) returning id into l2;

  base := jsonb_build_object('src', 'PO', 'plant', 'TBCD', 'line', 'SMRM', 'kind', 'L', 'start_date', td::text,
                             'stages', '["Cắt Plasma TBCD","Hàn KCT TBCD","Sơn TBCD"]'::jsonb);
  c := public.lsx_tao(base || jsonb_build_object('order_name', 'Thùng kín 20ft, Sàn nâng hạ (đợt đầu)',
         'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 5), jsonb_build_object('line_id', l2, 'qty', 8)))) ->> 'code';
  update public.lsx_plan set is_demo = true where code = c;
  perform public.lsx_trinh(c);
  perform public.lsx_duyet(c, true);

  c := public.lsx_tao(base || jsonb_build_object('order_name', 'Thùng kín 20ft, Sàn nâng hạ (đợt hai)',
         'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 5), jsonb_build_object('line_id', l2, 'qty', 4)),
         'vuot_ly_do', 'HAO_HUT', 'vuot_ghi_chu', 'Bù 2 bộ sàn dễ hỏng khi mạ')) ->> 'code';
  update public.lsx_plan set is_demo = true where code = c;
  perform public.lsx_trinh(c);
end $$;

commit;

select x.code, x.duyet, l.name, k.qty, v.tong, v.vuot
  from public.lsx_plan x join public.po p on p.id = x.po_id join public.lsx_po_line k on k.lsx_code = x.code
  join public.po_line l on l.id = k.line_id cross join lateral public.lsx_vuot(x.code) v
 where p.po_no = 'DEMO-PO-VUOT-01' and v.line_id = k.line_id order by x.code, l.seq;
