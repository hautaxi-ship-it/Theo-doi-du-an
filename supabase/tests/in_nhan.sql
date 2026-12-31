-- Kiểm thử 0059: nhật ký in / in lại, quyền, phạm vi nhà máy, cài đặt nhãn, nội dung mã quét được. Mọi thay đổi đều rollback.
begin;
do $$
declare adm uuid; u uuid; it record; j jsonb; st text; ma text;
begin
  select id into adm from profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  select id into u from profiles where role <> 'admin' order by id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  select i.id, i.lsx, i.item_no, i.part_code, i.part_name, i.qty_required, i.steps ->> 0 as s0 into it
    from items i join lsx_plan x on x.code = i.lsx where x.plant = 'THCK' and x.duyet = 'PHAT_HANH' and x.status = 'DANG_CHAY' and i.cancel_at is null
   order by (i.part_code = 'KG-CUM-01') desc, i.lsx, i.item_no limit 1;
  delete from qr_print_log where item_id = it.id;

  j := qr_log_add(jsonb_build_array(jsonb_build_object('id', it.id, 'n', 2, 'per', 20)));
  if (j ->> 'n')::int <> 1 or (j ->> 'reprint')::int <> 0 then raise exception 'HỎNG 1: %', j; end if;
  j := qr_log_add(jsonb_build_array(jsonb_build_object('id', it.id, 'n', 1)));
  if (j ->> 'reprint')::int <> 1 then raise exception 'HỎNG 1: in lại %', j; end if;
  j := qr_log_get(array[it.id]) -> it.id::text;
  if (j ->> 'n')::int <> 2 or (j ->> 'labels')::int <> 3 then raise exception 'HỎNG 1: nhật ký %', j; end if;
  raise notice 'ĐẠT 1: in lần đầu, in lại, số nhãn';

  -- không có quyền data.qr / ngoài phạm vi nhà máy
  update profiles set perms = '{"r":["data.x"]}', xem_nm = array['THCK'], locked = false, must_change_pw = false where id = u;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  begin perform qr_log_add(jsonb_build_array(jsonb_build_object('id', it.id, 'n', 1))); raise exception 'HỎNG 2: không quyền vẫn ghi được';
  exception when others then if sqlerrm like 'HỎNG%' then raise; end if; end;
  update profiles set perms = '{"r":["data.x","data.qr"]}', xem_nm = array['NMK'] where id = u;
  begin perform qr_log_add(jsonb_build_array(jsonb_build_object('id', it.id, 'n', 1))); raise exception 'HỎNG 2: ngoài nhà máy vẫn ghi được';
  exception when others then if sqlerrm like 'HỎNG%' then raise; end if; end;
  if qr_log_get(array[it.id]) <> '{}'::jsonb then raise exception 'HỎNG 2: ngoài nhà máy vẫn xem được'; end if;
  begin perform label_cfg_put('{"lw":"70","lh":"40","lq":"28"}'); raise exception 'HỎNG 2: người thường lưu được cài đặt';
  exception when others then if sqlerrm like 'HỎNG%' then raise; end if; end;
  raise notice 'ĐẠT 2: quyền và phạm vi nhà máy do máy chủ kiểm';

  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  perform label_cfg_put('{"lw":"70","lh":"40","lq":"28","lp":"1.5","ldpi":"300"}');
  if app_boot() -> 'settings' -> 'label' ->> 'lw' <> '70' then raise exception 'HỎNG 3'; end if;
  begin perform label_cfg_put('{"lw":"5","lh":"40","lq":"28"}'); raise exception 'HỎNG 3: nhận kích thước sai';
  exception when others then if sqlerrm like 'HỎNG%' then raise; end if; end;
  raise notice 'ĐẠT 3: cài đặt nhãn lưu / đọc / chặn giá trị sai';

  -- nội dung mã đúng định dạng màn hình Quét đang đọc
  st := it.s0;
  ma := concat_ws(' | ', it.lsx, it.item_no, it.part_code, it.part_name, trim_scale(it.qty_required));
  j := scan_lookup(ma, st);
  if j -> 'item' ->> 'id' is distinct from it.id::text then raise exception 'HỎNG 4: % -> %', ma, j; end if;
  raise notice 'ĐẠT 4: mã “%” quét ra đúng chi tiết', ma;
end $$;
rollback;
