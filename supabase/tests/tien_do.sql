-- =====================================================================
-- Kiểm thử nhập tiến độ (Mốc 2, 0029). CHỈ chạy trên Supabase thử nghiệm, SAU seed/01 (cần các công đoạn demo).
-- Cả file nằm trong MỘT giao dịch và kết thúc bằng ROLLBACK: không để lại dữ liệu.
-- Đóng vai quản trị viên đầu tiên (quét được mọi công đoạn).
-- Chạy: node scripts/chay-sql.mjs --chi supabase/tests/tien_do.sql
-- Mỗi kiểm tra đạt in NOTICE "ĐẠT ...", sai thì dừng bằng lỗi "KHÔNG ĐẠT ...".
-- Hai người quét cùng lúc: node scripts/test-quet-dong-thoi.mjs
-- =====================================================================
begin;

do $$ declare a uuid; begin
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  if a is null then raise exception 'KHÔNG ĐẠT: cần một quản trị viên đang hoạt động'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  if (select count(*) from public.stages where name in ('Kho THCK', 'Cắt Laser THCK', 'Chấn THCK', 'Kho TBCD', 'Hàn KCT TBCD', 'Kho TBDD', 'Hàn Dân dụng')) < 7 then
    raise exception 'KHÔNG ĐẠT: thiếu công đoạn demo — chạy seed/01_danh_muc_lenh.sql trước';
  end if;
end $$;

create function pg_temp.phai_loi(p_sql text, p_expect text, p_label text) returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm not ilike '%' || p_expect || '%' then
      raise exception 'KHÔNG ĐẠT (%): lỗi khác mong đợi — "%"', p_label, sqlerrm;
    end if;
    return;
  end;
  raise exception 'KHÔNG ĐẠT (%): lẽ ra phải bị chặn', p_label;
end $$;

create function pg_temp.quet(p_item uuid, p_stage text, p_qty numeric) returns jsonb language sql as $$
  select public.save_scans(jsonb_build_array(jsonb_build_object('item_id', p_item, 'stage', p_stage, 'visit', 1, 'qty', p_qty)))
$$;
create function pg_temp.sl(p_item uuid, p_stage text) returns numeric language sql as $$ select public.v81_cum(p_item, p_stage, 1) $$;

-- 0. Dữ liệu thử: 1 LSX, chi tiết A đi THCK → TBCD (qua Kho TBCD), chi tiết B đi THCK → Xưởng Dân dụng
do $$ declare l jsonb; a uuid; b uuid; begin
  l := public.lsx_create('{"plant":"THCK","line":"CKXD","kind":"L","po":"TEST-TD-PO"}');
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, steps, delivery_date, lsx_old)
  values (l ->> 'code', 'TEST-TD-PO', '1', 'TQ-A', 'Chi tiết thử A', 10,
          '["Kho THCK","Cắt Laser THCK","Chấn THCK","Kho TBCD","Hàn KCT TBCD"]'::jsonb, public.v8_today() + 10, 'TESTCU.99/12')
  returning id into a;
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, steps, delivery_date)
  values (l ->> 'code', 'TEST-TD-PO', '2', 'TQ-B', 'Chi tiết thử B', 5,
          '["Kho THCK","Cắt Laser THCK","Kho TBDD","Hàn Dân dụng"]'::jsonb, public.v8_today() - 1)
  returning id into b;
  perform set_config('test.lsx', l ->> 'code', true);
  perform set_config('test.a', a::text, true);
  perform set_config('test.b', b::text, true);
  raise notice 'Dữ liệu thử: LSX %', l ->> 'code';
end $$;

-- 1. Quét vượt số lượng bị chặn
do $$ declare a uuid := current_setting('test.a')::uuid; begin
  perform pg_temp.quet(a, 'Kho THCK', 6);
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 5)', a, 'Kho THCK'), 'Vượt SL/ĐH', 'quét 6 + 5 > 10');
  perform pg_temp.phai_loi(format($q$select public.save_scans(jsonb_build_array(
             jsonb_build_object('item_id', %L, 'stage', 'Kho THCK', 'visit', 1, 'qty', 2),
             jsonb_build_object('item_id', %L, 'stage', 'Kho THCK', 'visit', 1, 'qty', 3)))$q$, a, a), 'Vượt SL/ĐH', 'hai dòng cùng bước trong một lần lưu');
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 0)', a, 'Kho THCK'), 'lớn hơn 0', 'số lượng 0');
  assert pg_temp.sl(a, 'Kho THCK') = 6, 'lần bị chặn không ghi gì';
  raise notice 'ĐẠT 1: quét vượt số lượng còn lại bị chặn (Kho THCK = 6/10)';
end $$;

-- 2. Quét sai công đoạn / nhảy cóc bị chặn; ngoại lệ "bước trước và bước sau trong cùng lần lưu"
do $$ declare a uuid := current_setting('test.a')::uuid; r jsonb; begin
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 1)', a, 'Sơn TBCD'), 'không đi qua công đoạn', 'công đoạn không có trong trình tự');
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 1)', a, 'Chấn THCK'), 'Không nhảy cóc', 'nhảy từ Kho sang Chấn (Cắt chưa làm)');
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 7)', a, 'Cắt Laser THCK'), 'Không nhảy cóc', 'Cắt 7 > Kho 6');
  perform pg_temp.quet(a, 'Cắt Laser THCK', 4);
  perform pg_temp.quet(a, 'Chấn THCK', 4);
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 1)', a, 'Chấn THCK'), 'Không nhảy cóc', 'Chấn 5 > Cắt 4');
  perform public.save_scans(jsonb_build_array(
            jsonb_build_object('item_id', a, 'stage', 'Cắt Laser THCK', 'visit', 1, 'qty', 2),
            jsonb_build_object('item_id', a, 'stage', 'Chấn THCK', 'visit', 1, 'qty', 1)));
  assert pg_temp.sl(a, 'Cắt Laser THCK') = 6 and pg_temp.sl(a, 'Chấn THCK') = 5, 'bước trước + bước sau trong cùng lần lưu';
  r := public.scan_lookup(format('%s | 1 | TQ-A | Chi tiết thử A | 10', current_setting('test.lsx')), 'Chấn THCK');
  assert (r ->> 'ok')::boolean and (r ->> 'max')::numeric = 1 and r ->> 'block' is null, format('scan_lookup Chấn: tối đa 1 (được %s)', r ->> 'max');
  raise notice 'ĐẠT 2: sai công đoạn và nhảy cóc bị chặn; Cắt 6, Chấn 5, còn báo được 1';
end $$;

-- 3. Chuyển nhà máy THCK → TBCD: Kho TBCD không quét trực tiếp, phải nhận qua Chuyển giao
do $$ declare a uuid := current_setting('test.a')::uuid; r jsonb; h public.handover; n int; begin
  assert public.cg_kind('Chấn THCK', 'Kho TBCD') = 'NHA_MAY', 'Chấn THCK → Kho TBCD là chuyển nhà máy';
  assert public.cg_kind('Cắt Plasma TBCD', 'Mạ kẽm nhúng nóng') = 'BEN_NGOAI', 'bước bên ngoài';
  assert public.cg_kind('Cắt Laser THCK', 'Kho TBDD') = 'XUONG', 'THCK → Xưởng Dân dụng: cùng nhà máy, khác xưởng';
  assert public.cg_kind('Cắt Laser THCK', 'Chấn THCK') = 'CUNG', 'cùng xưởng';
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 1)', a, 'Kho TBCD'), 'Chuyển giao', 'quét thẳng Kho TBCD');
  r := public.scan_lookup(format('%s | 1 | TQ-A | Chi tiết thử A | 10', current_setting('test.lsx')), 'Kho TBCD');
  assert (r ->> 'need_ho')::boolean and r ->> 'kind' = 'NHA_MAY' and r ->> 'block' like '%Chuyển giao%', 'scan_lookup báo phải nhận qua Chuyển giao';
  select count(*) into n from jsonb_array_elements(public.cg_list('in', 'TQ-A', 'Kho TBCD', null, 50) -> 'batches') bt
    cross join lateral jsonb_array_elements(bt -> 'rows') x where x ->> 'kind' = 'NHA_MAY';
  assert n >= 1, 'Chờ nhận có dòng chuyển nhà máy';
  select * into h from public.handover where item_id = a and from_stage = 'Chấn THCK' and to_stage = 'Kho TBCD' and pend >= 4 order by id limit 1;
  perform public.confirm_handovers(jsonb_build_array(jsonb_build_object('id', h.id, 'qty', 4, 'ns', 'Hàn KCT TBCD', 'nv', 1)));
  perform set_config('app.ho_skip', '', true);   -- cờ của confirm_handovers sống hết giao dịch; giao diện gọi mỗi lần một giao dịch riêng
  assert pg_temp.sl(a, 'Kho TBCD') = 4, 'nhận 4 ở Kho TBCD';
  select * into h from public.handover where id = h.id;
  assert h.conf_qty = 4 and h.created_by is not null and h.last_by = auth.uid() and h.last_at is not null, 'ghi bên giao, bên nhận, số lượng, thời gian';
  assert exists (select 1 from public.handover where item_id = a and from_stage = 'Kho TBCD' and to_stage = 'Hàn KCT TBCD' and pend = 4), 'tạo chuyển giao tiếp tới Hàn';
  perform pg_temp.phai_loi(format('select public.confirm_handovers(jsonb_build_array(jsonb_build_object(%L, %s, %L, 1)))', 'id', h.id, 'qty'),
                           'vượt số đang chờ', 'nhận quá số đang chờ');
  perform pg_temp.quet(a, 'Hàn KCT TBCD', 2);                 -- cùng nhà máy TBCD: quét trực tiếp được
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 3)', a, 'Hàn KCT TBCD'), 'Không nhảy cóc', 'Hàn 5 > Kho TBCD 4');
  raise notice 'ĐẠT 3: chuyển nhà máy phải nhận qua Chuyển giao; đã nhận 4 ở Kho TBCD, Hàn 2';
end $$;

-- 4. THCK ↔ Xưởng Dân dụng: ghi giao nhận (nhận qua Chuyển giao) nhưng không tính là chuyển nhà máy
do $$ declare b uuid := current_setting('test.b')::uuid; h public.handover; t jsonb; begin
  perform pg_temp.quet(b, 'Kho THCK', 5);
  perform pg_temp.quet(b, 'Cắt Laser THCK', 5);
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 1)', b, 'Kho TBDD'), 'THCK ↔ Xưởng Dân dụng', 'quét thẳng Kho TBDD');
  select * into h from public.handover where item_id = b and to_stage = 'Kho TBDD' and pend > 0 order by id limit 1;
  perform public.confirm_handovers(jsonb_build_array(jsonb_build_object('id', h.id, 'qty', 5, 'ns', 'Hàn Dân dụng', 'nv', 1)));
  perform set_config('app.ho_skip', '', true);
  assert pg_temp.sl(b, 'Kho TBDD') = 5, 'Xưởng Dân dụng nhận 5';
  assert public.cg_kind(h.from_stage, h.to_stage) = 'XUONG', 'dòng giao nhận THCK → Xưởng Dân dụng có loại XUONG (không phải NHA_MAY)';
  assert public.cg_kind('Kho TBDD', 'Hàn Dân dụng') = 'CUNG', 'trong Xưởng Dân dụng là cùng xưởng';
  raise notice 'ĐẠT 4: THCK → Xưởng Dân dụng nhận qua Chuyển giao (loại XUONG, không phải chuyển nhà máy)';
end $$;

-- 5. Nhãn QR cũ (mã LSX cũ ở items.lsx_old) và nhãn mới đều quét được
do $$ declare a uuid := current_setting('test.a')::uuid; r jsonb; begin
  r := public.scan_lookup('TESTCU.99/12 | 1 | TQ-A | Chi tiết thử A | 10', 'Hàn KCT TBCD');
  assert (r ->> 'ok')::boolean and (r -> 'item' ->> 'id')::uuid = a and (r ->> 'old_label')::boolean, 'nhãn cũ → đúng chi tiết';
  r := public.scan_lookup(' testcu.99/12 ｜ 1 ｜ tq-a ｜ Chi tiết thử A ｜ 10 ', 'Hàn KCT TBCD');
  assert (r ->> 'ok')::boolean and (r -> 'item' ->> 'id')::uuid = a, 'nhãn cũ: chữ thường, dấu | toàn chiều rộng';
  r := public.scan_lookup(format('%s | 1 | TQ-A | Chi tiết thử A | 10', current_setting('test.lsx')), 'Hàn KCT TBCD');
  assert (r ->> 'ok')::boolean and (r -> 'item' ->> 'id')::uuid = a and r ->> 'old_label' is null, 'nhãn mới';
  r := public.scan_lookup(a::text, 'Hàn KCT TBCD');
  assert (r ->> 'ok')::boolean and (r -> 'item' ->> 'id')::uuid = a, 'nhãn mã UUID';
  r := public.scan_lookup('TESTCU.98/12 | 1 | TQ-A | Chi tiết thử A | 10', 'Hàn KCT TBCD');
  assert not (r ->> 'ok')::boolean and r ->> 'err' like '%không khớp%', 'mã cũ không có thì báo không khớp';
  assert (public.check_scan('TESTCU.99/12 | 1 | TQ-A | Chi tiết thử A | 10') -> 'item' ->> 'id')::uuid = a, 'Kiểm tra tem (check_scan) cũng nhận nhãn cũ';
  raise notice 'ĐẠT 5: nhãn QR cũ và mới đều quét ra đúng chi tiết';
end $$;

-- 6. Hoàn tác: chỉ dòng của mình trong 10 phút, chưa bị công đoạn sau xử lý; không làm công đoạn trước ít hơn công đoạn sau
do $$ declare a uuid := current_setting('test.a')::uuid; pid bigint; begin
  select id into pid from public.progress where item_id = a and stage = 'Hàn KCT TBCD' order by id desc limit 1;
  perform public.undo_scan(pid);
  assert pg_temp.sl(a, 'Hàn KCT TBCD') = 0, 'hoàn tác dòng vừa quét';
  select id into pid from public.progress where item_id = a and stage = 'Cắt Laser THCK' and qty = 4 limit 1;
  perform pg_temp.phai_loi(format('select public.undo_scan(%s)', pid), 'Không hoàn tác được', 'hoàn tác làm Cắt (2) < Chấn (5)');
  assert pg_temp.sl(a, 'Cắt Laser THCK') = 6, 'không đổi khi bị chặn';
  select id into pid from public.progress where item_id = a and stage = 'Chấn THCK' and qty = 1 limit 1;
  update public.progress set created_at = now() - interval '11 minutes' where id = pid;
  perform pg_temp.phai_loi(format('select public.undo_scan(%s)', pid), 'trong 10 phút', 'quá 10 phút');
  update public.progress set created_at = now(), user_id = null where id = pid;
  perform pg_temp.phai_loi(format('select public.undo_scan(%s)', pid), 'chính bạn', 'dòng của người khác');
  select id into pid from public.progress where item_id = a and stage = 'Chấn THCK' and qty = 4 limit 1;
  perform pg_temp.phai_loi(format('select public.undo_scan(%s)', pid), 'công đoạn kế tiếp xử lý', 'đã được Kho TBCD nhận');
  raise notice 'ĐẠT 6: hoàn tác theo đúng giới hạn thời gian / quyền của hệ thống cũ và theo trình tự';
end $$;

-- 7. Lịch sử, báo cáo, tổng quan
do $$ declare l text := current_setting('test.lsx'); g jsonb; r jsonb; t jsonb; begin
  g := public.prog_log(jsonb_build_object('q', 'TQ-A'), null, 100);
  assert jsonb_array_length(g -> 'rows') >= 5, 'lịch sử có các lần quét';
  assert exists (select 1 from jsonb_array_elements(g -> 'rows') x where x ->> 'stage' = 'Kho TBCD' and x ->> 'kind' = 'NHAN' and (x ->> 'qty')::numeric = 4
                   and x ->> 'user_msnv' is not null and x ->> 'at' is not null), 'lịch sử: dòng nhận chuyển giao có người, giờ, số lượng';
  assert exists (select 1 from jsonb_array_elements(g -> 'rows') x where x ->> 'kind' = 'QUET' and (x ->> 'can_undo')::boolean), 'có dòng còn hoàn tác được';
  r := public.bc_tien_do(jsonb_build_object('f_lsx', jsonb_build_array(l)));
  assert exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'stage' = 'Kho THCK' and x ->> 'plant' = 'THCK'
                   and (x ->> 'req')::numeric = 15 and (x ->> 'done')::numeric = 11), 'báo cáo: Kho THCK 11/15';
  assert exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'stage' = 'Hàn Dân dụng' and (x ->> 'n_late')::int = 1), 'báo cáo: B trễ hạn';
  t := public.tq_nha_may();
  assert exists (select 1 from jsonb_array_elements(t -> 'plants') x where x ->> 'plant' = 'TBCD' and (x ->> 'doing')::int >= 1), 'tổng quan: TBCD đang làm';
  assert (t -> 'items' ->> 'late')::int >= 1, 'tổng quan: có chi tiết trễ';
  raise notice 'ĐẠT 7: lịch sử (%), báo cáo (% dòng), tổng quan (% nhà máy)', jsonb_array_length(g -> 'rows'), jsonb_array_length(r -> 'rows'), jsonb_array_length(t -> 'plants');
end $$;

rollback;
