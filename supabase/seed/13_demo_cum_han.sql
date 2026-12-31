-- =====================================================================
-- Dữ liệu demo cụm cha – con (0057): 1 cụm hàn gồm 3 chi tiết, 2 chi tiết đã xong, 1 chi tiết chưa xong,
-- để thử nhóm “Thiếu đồng bộ” ở danh sách Chi tiết cản tiến độ (LSX › Tiến độ).
-- CHỈ chạy trên Supabase thử nghiệm, sau seed/09. Chạy lại an toàn (đã có cụm thì bỏ qua).
-- =====================================================================
do $$
declare a uuid; x public.lsx_plan; ln public.lsx_po_line; cum uuid; it uuid; m record; j jsonb;
begin
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw and email not like '9999%' order by email limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);

  select * into x from public.lsx_plan y
   where y.plant = 'THCK' and y.kind = 'L' and not y.gom and y.is_demo and y.duyet = 'PHAT_HANH' and y.status = 'DANG_CHAY' and y.code like 'THCK-SMRM-%'
     and (select count(*) from public.lsx_po_line k where k.lsx_code = y.code) = 1
   order by y.code limit 1;
  if not found then raise exception 'Không có LSX demo phù hợp (chạy seed/09 trước)'; end if;
  if exists (select 1 from public.items where lsx = x.code and part_code = 'KG-CUM-01') then
    raise notice 'Đã có cụm demo ở %', x.code; return;
  end if;
  select * into ln from public.lsx_po_line where lsx_code = x.code;

  insert into public.items (lsx, po, po_line_id, item_no, part_code, part_name, qty_required, qty_per_product, steps, delivery_date, order_name, lvl)
  values (x.code, coalesce(x.po, ''), ln.line_id, '3', 'KG-CUM-01', 'Cụm ngang đầu khung (demo)', ln.qty, 1,
          '["Hàn THCK","Sơn THCK"]', x.due_date, coalesce(x.order_name, ''), 1)
  returning id into cum;

  for m in select * from (values ('3.1', 'KG-CUM-01-01', 'Thanh ngang (demo)', 1.0), ('3.2', 'KG-CUM-01-02', 'Gân tăng cứng (demo)', 1.0),
                                 ('3.3', 'KG-CUM-01-03', 'Tai bắt (demo)', 0.4)) v(muc, ma, ten, tile) loop
    insert into public.items (lsx, po, po_line_id, item_no, part_code, part_name, qty_required, qty_per_product, steps, delivery_date, order_name, parent_id, lvl)
    values (x.code, coalesce(x.po, ''), ln.line_id, m.muc, m.ma, m.ten, ln.qty, 1,
            '["Cắt Laser THCK","Chấn THCK"]', x.due_date, coalesce(x.order_name, ''), cum, 2)
    returning id into it;
    insert into public.progress (item_id, stage, qty, visit) values (it, 'Cắt Laser THCK', ln.qty, 1);
    insert into public.progress (item_id, stage, qty, visit) values (it, 'Chấn THCK', round(ln.qty * m.tile), 1);
  end loop;

  j := public.sx_can_tien_do(x.code) -> 'chan';
  if not exists (select 1 from jsonb_array_elements(j) c where c ->> 'part_code' = 'KG-CUM-01' and jsonb_array_length(c -> 'thieu') = 1) then
    raise exception 'Cụm demo chưa vào nhóm Thiếu đồng bộ: %', j;
  end if;
  raise notice 'Đã thêm cụm demo vào %: %', x.code, j;
end $$;
