-- Kiểm thử 0057: tổng quan sản xuất theo LSX và "chi tiết cản tiến độ" (hoàn tác sau khi chạy)
begin;
do $$
declare a uuid; c text; r jsonb; e jsonb; q jsonb; p uuid; k1 uuid; k2 uuid; td date := public.v8_today(); ln bigint; n int;
begin
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  select x.code into c from public.lsx_plan x where x.kind = 'L' and x.status = 'DANG_CHAY' and x.duyet = 'PHAT_HANH' and not x.gom
     and (select count(*) from public.lsx_po_line k where k.lsx_code = x.code) < 2 order by x.code limit 1;
  delete from public.items where lsx = c;
  update public.lsx_plan set due_date = td + 10 where code = c;
  update public.lsx_po_line set due = td + 10 where lsx_code = c;
  select k.line_id into ln from public.lsx_po_line k where k.lsx_code = c limit 1;

  -- cụm (Hàn THCK) và 2 chi tiết con (Laser → Chấn): con 1 xong, con 2 chưa
  insert into public.items (lsx, po_line_id, item_no, part_code, part_name, qty_required, qty_per_product, steps, kl_dh)
  values (c, ln, '1', 'CUM', 'Khung', 10, 1, '["Hàn THCK","Kho THCK"]', 100) returning id into p;
  insert into public.items (lsx, po_line_id, item_no, part_code, part_name, qty_required, qty_per_product, steps, kl_dh, parent_id, lvl)
  values (c, ln, '1.1', 'CON-1', 'Tấm', 10, 1, '["Cắt Laser THCK","Chấn THCK"]', 60, p, 2) returning id into k1;
  insert into public.items (lsx, po_line_id, item_no, part_code, part_name, qty_required, qty_per_product, steps, kl_dh, parent_id, lvl, due_dates)
  values (c, ln, '1.2', 'CON-2', 'Gân', 10, 1, '["Cắt Laser THCK","Chấn THCK"]', 40, p, 2,
          jsonb_build_object('Cắt Laser THCK', (td - 3)::text)) returning id into k2;
  insert into public.progress (item_id, stage, visit, qty, user_id) values (k1, 'Chấn THCK', 1, 10, a), (k2, 'Cắt Laser THCK', 1, 4, a);

  r := public.sx_tong_quan();
  select z into e from jsonb_array_elements(r -> 'ds') z where z ->> 'code' = c;
  assert e is not null and (e ->> 'n_items')::int = 3 and e ->> 'tt' = 'CHAY', e::text;
  -- kg: cụm 0; con 1 100% của 60; con 2 4/20 lượt của 40 = 8
  assert (e #>> '{tong,kg}')::numeric = 200 and (e #>> '{tong,kg_xong}')::numeric = 68 and (e #>> '{tong,thieu_kg}')::int = 0, e #>> '{tong}';
  assert (e #>> '{tong,luot}')::numeric = 60 and (e #>> '{tong,luot_xong}')::numeric = 24, e #>> '{tong}';
  assert (e #>> '{tong,gd}')::int = 5, 'giai đoạn sớm nhất còn dở: ' || (e #>> '{tong}');
  assert (e #>> '{nm,THCK,kg}')::numeric = 200, e #>> '{nm}';
  select z into q from jsonb_array_elements(r -> 'buoc') z where z ->> 'stage' = 'Cắt Laser THCK';
  assert (q ->> 'cho_luot')::int >= 1 and (q ->> 'cho_kg')::numeric >= 24, q::text;   -- con 2 còn 6/10 của 40 kg
  raise notice 'ĐẠT 1: số liệu theo LSX và tồn đọng công đoạn';

  r := public.sx_can_tien_do(c);
  assert jsonb_array_length(r -> 'tre') = 1 and r #>> '{tre,0,part_code}' = 'CON-2' and (r #>> '{tre,0,ngay_tre}')::int = 3, r ->> 'tre';
  assert jsonb_array_length(r -> 'chan') = 1 and r #>> '{chan,0,part_code}' = 'CUM' and jsonb_array_length(r #> '{chan,0,thieu}') = 1
     and r #>> '{chan,0,thieu,0,part_code}' = 'CON-2', r ->> 'chan';
  raise notice 'ĐẠT 2: trễ hạn và cụm bị chặn';

  -- con 2 xong → hết chặn, hết trễ
  insert into public.progress (item_id, stage, visit, qty, user_id) values (k2, 'Chấn THCK', 1, 10, a);
  r := public.sx_can_tien_do(c);
  assert jsonb_array_length(r -> 'tre') = 0 and jsonb_array_length(r -> 'chan') = 0, r::text;
  raise notice 'ĐẠT 3: chi tiết chạy bình thường không liệt kê';

  -- chờ nhận quá hạn thiết lập
  select count(*) into n from public.handover h where h.item_id = k2 and h.pend > 0;
  if n = 0 then
    insert into public.handover (item_id, from_stage, to_stage, qty, created_by, created_at) values (k2, 'Chấn THCK', 'Kho THCK', 2, a, now() - interval '5 days');
  end if;
  update public.handover set created_at = now() - interval '5 days' where item_id = p or item_id = k1 or item_id = k2;
  insert into public.handover (item_id, from_stage, to_stage, qty, created_by, created_at) values (p, 'Cắt Laser THCK', 'Hàn THCK', 2, a, now() - interval '5 days');
  r := public.sx_can_tien_do(c);
  assert exists (select 1 from jsonb_array_elements(r -> 'cho_nhan') z where z ->> 'part_code' = 'CUM' and (z ->> 'ngay')::int >= 4), r ->> 'cho_nhan';
  perform public.sx_rules_put(30);
  r := public.sx_can_tien_do(c);
  assert jsonb_array_length(r -> 'cho_nhan') = 0 and (public.sx_rules_get() ->> 'cho_nhan_ngay')::int = 30, r ->> 'cho_nhan';
  raise notice 'ĐẠT 4: chờ nhận quá số ngày thiết lập';

  -- thiếu kg thì thẻ biết để đổi cách tính; dừng lệnh thì không vào tồn đọng
  update public.items set kl_dh = null where id = k2;
  update public.lsx_plan set status = 'TAM_DUNG' where code = c;
  r := public.sx_tong_quan();
  select z into e from jsonb_array_elements(r -> 'ds') z where z ->> 'code' = c;
  assert e ->> 'tt' = 'DUNG' and (e #>> '{tong,thieu_kg}')::int = 1, e::text;
  raise notice 'ĐẠT 5: lệnh dừng và thiếu khối lượng';
end $$;
rollback;
