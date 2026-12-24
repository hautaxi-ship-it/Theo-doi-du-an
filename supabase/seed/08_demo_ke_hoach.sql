-- =====================================================================
-- seed/08_demo_ke_hoach.sql · DỮ LIỆU DEMO Mốc 5 — CHỈ chạy trên Supabase thử nghiệm. Chạy SAU 0039 và seed/07.
-- Thời gian chuẩn, năng lực, kế hoạch + lịch cho LSX demo, 1 LSX đang dừng, 1 chờ duyệt, 1 nháp, 1 đề xuất BLĐ.
-- Chạy lại an toàn (đã có thì bỏ qua). Xóa: seed/xoa_demo.sql
-- =====================================================================
begin;

do $$
declare a uuid; td date := public.v8_today(); r record; x record; c text; s text[]; l bigint;
begin
  if not exists (select 1 from public.app_migrations m where m.version = '0039') then raise exception 'Chạy migrations đến 0039 trước'; end if;
  if exists (select 1 from public.stage_std where is_demo) then raise notice 'Đã có — bỏ qua'; return; end if;
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw and email not like '9999%' order by email limit 1;
  if a is null then raise exception 'Cần một quản trị viên đang hoạt động'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);

  -- thời gian chuẩn (giờ / sản phẩm, ngày chờ chuyển) và năng lực (giờ công / tuần); không đè số thật
  insert into public.stage_std (stage, line, hours_unit, wait_days, is_demo, updated_name)
  select st.name, ln, case when st.name like 'Kho%' then 0 when st.name like 'Hàn%' then 1.5 when st.name like '%CNC%' then 1 else 0.6 end,
         case when st.name like 'Sơn%' then 2 else 1 end, true, 'Dữ liệu demo'
    from public.stages st cross join lateral public.stage_plant(st.name) sp cross join unnest(array['SMRM', 'CKXD', 'TBCN', 'MOLD', 'DBUS']) ln
   where sp.plant in ('THCK', 'NMK', 'TBCD') and st.name not like 'Giao%'
  on conflict do nothing;
  insert into public.stage_cap (stage, hours_week, is_demo, updated_name)
  select st.name, case when st.name = 'Hàn KCT TBCD' then 30 when st.name = 'Sơn TBCD' then 14 when st.name like 'Hàn%' then 96 when st.name like 'Sơn%' then 72 else 80 end, true, 'Dữ liệu demo'
    from public.stages st cross join lateral public.stage_plant(st.name) sp
   where sp.plant in ('THCK', 'NMK', 'TBCD') and st.name not like 'Giao%' and st.name not like 'Kho%'
  on conflict do nothing;

  -- kế hoạch cho LSX demo đã có
  for x in select p.*, (select min(l2.due) from public.lsx_po_line k join public.po_line l2 on l2.id = k.line_id where k.lsx_code = p.code) as han,
                  (select sum(k.qty) from public.lsx_po_line k where k.lsx_code = p.code) as sl
             from public.lsx_plan p
            where (p.po like 'DEMO-%' or coalesce(p.req_no, '') like 'DEMO-%' or coalesce(p.purpose, '') like 'DEMO%') and p.qty is null and p.status <> 'HUY'
            order by p.code loop
    update public.lsx_plan set qty = coalesce(x.sl, (select max(i.qty_required) from public.items i where i.lsx = x.code), 10),
           start_date = td - 18, due_date = greatest(td - 4, coalesce(x.han - 3, td + 30)), is_demo = true where code = x.code;
    s := array(select t from jsonb_array_elements_text(public.lsx_cd_goi_y(x.code, x.line)) t);
    if cardinality(s) > 0 then perform public.lsx_xep_ghi(x.code, s); end if;
  end loop;

  -- đợt cho LSX của PO chỉ đứng pháp nhân
  for x in select * from public.lsx_plan where po = 'DEMO-PO-PN-01' and status <> 'HUY' and due_date is not null limit 1 loop
    insert into public.lsx_dot (lsx_code, no, qty, start_date, due_date) values
      (x.code, 1, ceil(x.qty / 2), x.start_date, x.start_date + (x.due_date - x.start_date) / 2),
      (x.code, 2, x.qty - ceil(x.qty / 2), x.start_date + (x.due_date - x.start_date) / 2 + 1, x.due_date)
    on conflict do nothing;
  end loop;

  -- 1 LSX đang dừng (đề nghị đã duyệt)
  select code into c from public.lsx_plan where po = 'DEMO-PO-THISO-01' and status = 'DANG_CHAY' limit 1;
  if c is not null then
    insert into public.lsx_request (lsx_code, kind, reason, status, requested_by, requested_name, decided_name, decided_at)
    values (c, 'DUNG', 'Khách đề nghị tạm dừng chờ chốt bản vẽ (demo)', 'DA_DUYET', a, 'Dữ liệu demo', 'Dữ liệu demo', now());
    update public.lsx_plan set status = 'TAM_DUNG' where code = c;
    perform public.lsx_log_add(c, 'DUYET_DUNG', 'Dừng chờ chốt bản vẽ (demo)');
  end if;

  -- 1 LSX chờ duyệt (NMK) và 1 LSX nháp (THCK) từ PO demo chưa có LSX
  for r in select * from (values ('DEMO-PO-BUS-01', 'NMK', 'DBUS', true, 40), ('DEMO-PO-BH-01', 'THCK', 'CKXD', false, 25)) v(po, nm, ln, trinh, ngay) loop
    select pl.id, pl.qty - coalesce((select sum(k.qty) from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code
                                       where k.line_id = pl.id and z.status <> 'HUY' and z.kind <> 'F'), 0) as con into x
      from public.po o join public.po_line pl on pl.po_id = o.id where o.po_no = r.po order by pl.seq limit 1;
    if x.id is null or x.con <= 0 then continue; end if;
    c := public.lsx_tao(jsonb_build_object('src', 'PO', 'plant', r.nm, 'line', r.ln, 'kind', 'L', 'order_name', 'Lô ' || r.po || ' (demo)',
           'lines', jsonb_build_array(jsonb_build_object('line_id', x.id, 'qty', x.con)), 'qty', x.con, 'start_date', td::text, 'due_date', (td + r.ngay)::text,
           'stages', to_jsonb(array(select t.stage from public.stage_std t cross join lateral public.stage_plant(t.stage) sp
                                     where t.line = r.ln and sp.plant = r.nm and t.hours_unit > 0 order by t.stage limit 3)))) ->> 'code';
    update public.lsx_plan set is_demo = true where code = c;
    if r.trinh then perform public.lsx_trinh(c); end if;
  end loop;

  -- 1 đề xuất theo chỉ đạo BLĐ (TBCD) và 1 đề nghị đổi hạn chờ duyệt
  perform public.lsx_proposal_create(jsonb_build_object('plant', 'TBCD', 'line', 'TBCN', 'kind', 'M', 'order_name', 'Đồ gá thử (demo)',
            'purpose', 'DEMO · Phục vụ hạng mục cụm khung gầm xuất khẩu'));
  select p.code, p.due_date, public.lsx_han_po(p.code) as han into x from public.lsx_plan p
   where p.po = 'DEMO-PO-SMRM-01' and p.kind = 'L' and p.status = 'DANG_CHAY' and p.due_date is not null limit 1;
  if x.code is not null and x.han is not null then
    perform public.lsx_keo(x.code, 'LSX', td - 18, x.han + 12, 'Chờ vật tư nhập khẩu (demo)');
  end if;
end $$;

commit;

select plant, count(*) as lsx, count(*) filter (where status = 'TAM_DUNG') as dung, count(*) filter (where duyet <> 'PHAT_HANH') as chua_phat_hanh
  from public.lsx_plan where is_demo group by plant order by plant;
