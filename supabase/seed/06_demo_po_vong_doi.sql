-- =====================================================================
-- seed/06_demo_po_vong_doi.sql · DỮ LIỆU DEMO — CHỈ chạy trên Supabase thử nghiệm. Chạy SAU 0035 và seed/05.
-- Chạy lại an toàn (PO demo đã có NV kinh doanh thì bỏ qua). Xóa: seed/xoa_demo.sql
--   · Ngày nhận, hạn hợp đồng, NV kinh doanh (chọn từ Nhân sự hoặc gõ tên), CV kế hoạch, chỉ đạo, bất cập cho PO demo.
--   · Đủ 6 giai đoạn vòng đời: THISO-01 có LSX chưa quét (Chuẩn bị), DOGA-01 quét xong chưa giao (Nghiệm thu);
--     các giai đoạn còn lại đã có từ seed/01–05 (UC/EU/BUS: Tiếp nhận · SMRM: Sản xuất · KCT/BH/MT: Đang giao · KINH: Hoàn thành).
-- =====================================================================
begin;

do $$
declare a uuid; kh uuid; td date := public.v8_today(); r record; m jsonb; code_ text; it uuid; st text;
begin
  if not exists (select 1 from public.app_migrations x where x.version = '0035') then raise exception 'Chạy migrations đến 0035 trước'; end if;
  if not exists (select 1 from public.po where po_no = 'DEMO-PO-KINH-01') then raise exception 'Chạy seed/04, seed/05 trước'; end if;
  if exists (select 1 from public.po where po_no like 'DEMO-%' and (sales_user is not null or sales_name is not null)) then raise notice 'Đã có — bỏ qua'; return; end if;
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  if a is null then raise exception 'Cần một quản trị viên đang hoạt động'; end if;
  select id into kh from public.profiles where perms ->> 'cv' = 'khdh' and not locked order by email limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);

  -- NV kinh doanh: '' = chọn từ Nhân sự (quản trị viên), còn lại là tên gõ tay (người chưa có tài khoản)
  for r in select * from (values
      ('DEMO-PO-SMRM-01', '', 'Ưu tiên xe mẫu giao trước để khách nghiệm thu, sau đó mới chạy loạt 10 xe.'),
      ('DEMO-PO-KCT-01', 'Nguyễn Thị Hoa (demo)', 'Đẩy nhanh cột thép đợt 1; bám tiến độ sơn tại THCK.'),
      ('DEMO-PO-DOGA-01', '', 'Nghiệm thu tại xưởng NMK trước khi đóng kiện.'),
      ('DEMO-PO-THISO-01', 'Trần Quốc Bảo (demo)', 'Chờ chốt màu sơn với khách trước khi cắt phôi.'),
      ('DEMO-PO-UC-01', '', 'Hồ sơ xuất khẩu Úc: chuẩn bị chứng nhận vật liệu.'),
      ('DEMO-PO-BH-01', 'Nguyễn Thị Hoa (demo)', null),
      ('DEMO-PO-MT-01', 'Lê Minh Đức (demo)', 'Khách cần gấp đợt 2.'),
      ('DEMO-PO-EU-01', '', null),
      ('DEMO-PO-BUS-01', 'Trần Quốc Bảo (demo)', null),
      ('DEMO-PO-KINH-01', 'Lê Minh Đức (demo)', null)) v(no, sales, cd) loop
    update public.po x set received_date = least(td, x.po_date + 1),
           contract_due = (select max(l.due) from public.po_line l where l.po_id = x.id),
           sales_user = case when r.sales = '' then a end, sales_name = nullif(r.sales, ''),
           planner_user = coalesce(kh, a), directive = r.cd
     where x.po_no = r.no;
  end loop;

  insert into public.po_risk (po_id, content, level, owner_user, owner_name, due, status, note, created_by, created_name)
  select x.id, v.nd, v.lv, case when v.ng = '' then a end, nullif(v.ng, ''), td + v.han, v.tt, v.gc, a, public.cfg_me()
    from (values
      ('DEMO-PO-KCT-01', 'Thép H300 về trễ so với kế hoạch, ảnh hưởng đợt cột thép', 'CAO', '', 2, 'DANG_XL', 'Đã làm việc với nhà cung cấp'),
      ('DEMO-PO-KCT-01', 'Khách yêu cầu đổi quy cách panel cách nhiệt', 'TB', 'Nguyễn Thị Hoa (demo)', 7, 'MO', null),
      ('DEMO-PO-SMRM-01', 'Công suất mạ kẽm bên ngoài hạn chế trong tuần cao điểm', 'TB', '', 5, 'MO', null)) v(no, nd, lv, ng, han, tt, gc)
    join public.po x on x.po_no = v.no;

  -- LSX cho THISO (chưa quét) và DOGA (quét xong công đoạn cuối)
  for r in select * from (values
      ('DEMO-PO-THISO-01', 'TBCD', 'TBCN', 'L', 'Xe đẩy hàng siêu thị', 'XD-01', 'Khung xe đẩy', 200,
       '["Kho TBCD","Cắt Plasma TBCD","Hàn KCT TBCD","Sơn TBCD","Đóng kiện TBCD"]'),
      ('DEMO-PO-DOGA-01', 'NMK', 'MOLD', 'L', 'Đồ gá hàn khung', 'DG-01', 'Thân đồ gá', 2,
       '["Kho NMK","Phay CNC NMK","Mài NMK"]')) v(no, plant, line, kind, ten, ma, ct, sl, steps) loop
    if exists (select 1 from public.lsx_plan z where z.po = r.no) then continue; end if;
    m := public.lsx_issue(jsonb_build_object('plant', r.plant, 'line', r.line, 'kind', r.kind, 'po', r.no, 'order_name', r.ten, 'note', 'Demo'), null, a, public.cfg_me());
    code_ := m ->> 'code';
    update public.lsx_plan set po_id = (select id from public.po where po_no = r.no) where code = code_;
    perform public.lsx_lines_write(code_, (select jsonb_agg(jsonb_build_object('line_id', l.id, 'qty', l.qty))
        from public.po_line l join public.po x on x.id = l.po_id where x.po_no = r.no));
    insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, qty_per_product, steps, delivery_date, order_name)
    values (code_, r.no, '1', r.ma, r.ct, r.sl, 1, r.steps::jsonb, td + 20, r.ten) returning id into it;
    if r.no = 'DEMO-PO-DOGA-01' then
      for st in select jsonb_array_elements_text(r.steps::jsonb) loop
        perform set_config('app.ho_skip', '', true);
        perform public.save_scans(jsonb_build_array(jsonb_build_object('item_id', it, 'stage', st, 'visit', 1, 'qty', r.sl)));
      end loop;
    end if;
  end loop;
end $$;

commit;

select x.po_no, public.po_stage_auto(x.id) as giai_doan from public.po x where x.po_no like 'DEMO-%' order by 1;
