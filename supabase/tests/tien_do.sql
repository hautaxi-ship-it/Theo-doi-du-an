-- =====================================================================
-- Kiểm thử nhập tiến độ (Mốc 2: 0029 + 0030 — quy tắc giống hệt hệ thống cũ). CHỈ chạy trên Supabase thử nghiệm, SAU seed/01.
-- Cả file nằm trong MỘT giao dịch và kết thúc bằng ROLLBACK: không để lại dữ liệu.
-- Đóng vai quản trị viên đầu tiên (quét được mọi công đoạn).
-- Chạy: node scripts/chay-sql.mjs --chi supabase/tests/tien_do.sql
-- Mỗi kiểm tra đạt in NOTICE "ĐẠT ...", sai thì dừng bằng lỗi "KHÔNG ĐẠT ...".
-- Hai người quét cùng lúc: node scripts/test-quet-dong-thoi.mjs
-- =====================================================================
begin;

-- từ 0040 LSX chưa phát hành không quét được: phát hành luôn LSX thử
create function pg_temp.phat_hanh(r jsonb) returns jsonb language plpgsql as $$
begin
  update public.lsx_plan set duyet = 'PHAT_HANH' where code = r ->> 'code';
  return r;
end $$;
-- LSX nguồn PO (từ 0032) phải chọn hạng mục của PO đã nhập: tạo PO thử cho số PO rồi gọi lsx_create
create function pg_temp.lsx(p jsonb) returns jsonb language plpgsql as $$
declare no_ text := btrim(coalesce(p ->> 'po', '')); pid bigint; lid bigint; cus bigint;
begin
  if upper(coalesce(p ->> 'src', 'PO')) <> 'PO' or upper(coalesce(p ->> 'kind', '')) = 'F' or no_ = '' then return pg_temp.phat_hanh(public.lsx_create(p)); end if;
  select l.id into lid from public.po x join public.po_line l on l.po_id = x.id where x.po_no = no_ limit 1;
  if lid is null then
    insert into public.customer (node_id, code, name) select min(id), 'TEST-KH-LSX', 'Khách thử LSX' from public.customer_node on conflict do nothing;
    select id into cus from public.customer where code = 'TEST-KH-LSX';
    insert into public.po (customer_id, po_no, po_date, plant) values (cus, no_, current_date, 'TBCD') returning id into pid;
    insert into public.po_line (po_id, seq, name, qty, unit, due) values (pid, 1, 'Hạng mục thử', 1000000, 'cái', current_date + 90) returning id into lid;
  end if;
  return pg_temp.phat_hanh(public.lsx_create(p || jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line_id', lid, 'qty', 1)))));
end $$;


do $$ declare a uuid; begin
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  if a is null then raise exception 'KHÔNG ĐẠT: cần một quản trị viên đang hoạt động'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  if (select count(*) from public.stages where name in ('Kho THCK', 'Cắt Laser THCK', 'Chấn THCK', 'Kho TBCD', 'Hàn KCT TBCD', 'Kho TBDD',
                                                        'Hàn Dân dụng', 'Cắt Plasma TBCD', 'Mạ kẽm nhúng nóng', 'Sơn TBCD')) < 10 then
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
create function pg_temp.raw(p_item uuid, p_stage text) returns numeric language sql as $$ select public.v81_cum(p_item, p_stage, 1) $$;
create function pg_temp.hl(p_item uuid, p_stage text) returns numeric language sql as $$ select public.ecum_step(p_item, p_stage, 1) $$;
-- Nhận một dòng chờ nhận (confirm_handovers đặt cờ app.ho_skip cho cả giao dịch; giao diện gọi mỗi lần một giao dịch riêng)
create function pg_temp.nhan(p_id bigint, p_qty numeric, p_ns text) returns void language plpgsql as $$
begin
  perform public.confirm_handovers(jsonb_build_array(jsonb_build_object('id', p_id, 'qty', p_qty, 'ns', p_ns, 'nv', 1)));
  perform set_config('app.ho_skip', '', true);
end $$;
create function pg_temp.cho(p_item uuid, p_to text) returns int language sql as $$
  select count(*)::int from jsonb_array_elements(public.cg_list('in', null, p_to, null, 100) -> 'batches') bt
    cross join lateral jsonb_array_elements(bt -> 'rows') x where (x -> 'item' ->> 'id')::uuid = p_item
$$;

-- 0. Dữ liệu thử: A đi THCK → TBCD (Kho → Kho), B đi THCK → Xưởng Dân dụng (trễ hạn), C của TBCD có bước mạ kẽm bên ngoài
do $$ declare l jsonb; a uuid; b uuid; c uuid; begin
  l := pg_temp.lsx('{"plant":"THCK","line":"CKXD","kind":"L","po":"TEST-TD-PO"}');
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, steps, delivery_date, lsx_old)
  values (l ->> 'code', 'TEST-TD-PO', '1', 'TQ-A', 'Chi tiết thử A', 10,
          '["Kho THCK","Cắt Laser THCK","Chấn THCK","Kho TBCD","Hàn KCT TBCD"]'::jsonb, public.v8_today() + 10, 'TESTCU.99/12')
  returning id into a;
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, steps, delivery_date)
  values (l ->> 'code', 'TEST-TD-PO', '2', 'TQ-B', 'Chi tiết thử B', 5,
          '["Kho THCK","Cắt Laser THCK","Kho TBDD","Hàn Dân dụng"]'::jsonb, public.v8_today() - 1)
  returning id into b;
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, steps, delivery_date)
  values (l ->> 'code', 'TEST-TD-PO', '3', 'TQ-C', 'Chi tiết thử C', 4,
          '["Kho TBCD","Cắt Plasma TBCD","Mạ kẽm nhúng nóng","Sơn TBCD"]'::jsonb, public.v8_today() + 5)
  returning id into c;
  perform set_config('test.lsx', l ->> 'code', true);
  perform set_config('test.a', a::text, true);
  perform set_config('test.b', b::text, true);
  perform set_config('test.c', c::text, true);
  raise notice 'Dữ liệu thử: LSX %', l ->> 'code';
end $$;

-- 1. Vượt SL/ĐH bị chặn (theo số đã báo thật), số ≤ 0 bị chặn
do $$ declare a uuid := current_setting('test.a')::uuid; begin
  perform pg_temp.quet(a, 'Kho THCK', 6);
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 5)', a, 'Kho THCK'), 'Vượt SL/ĐH', 'quét 6 + 5 > 10');
  perform pg_temp.phai_loi(format($q$select public.save_scans(jsonb_build_array(
             jsonb_build_object('item_id', %L, 'stage', 'Kho THCK', 'visit', 1, 'qty', 2),
             jsonb_build_object('item_id', %L, 'stage', 'Kho THCK', 'visit', 1, 'qty', 3)))$q$, a, a), 'Vượt SL/ĐH', 'hai dòng cùng bước trong một lần lưu');
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 0)', a, 'Kho THCK'), 'lớn hơn 0', 'số lượng 0');
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, -2)', a, 'Kho THCK'), 'lớn hơn 0', 'số âm');
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 1)', a, 'Sơn TBCD'), 'không đi qua công đoạn', 'công đoạn không có trong trình tự');
  assert pg_temp.raw(a, 'Kho THCK') = 6, 'lần bị chặn không ghi gì';
  raise notice 'ĐẠT 1: vượt SL/ĐH, số ≤ 0 và công đoạn ngoài trình tự bị chặn (Kho THCK = 6/10)';
end $$;

-- 2. Bước sau ghi được khi bước trước chưa báo; bước trước được tự bù "theo công đoạn sau"
do $$ declare a uuid := current_setting('test.a')::uuid; r jsonb; s jsonb; begin
  perform pg_temp.quet(a, 'Chấn THCK', 3);                       -- Cắt Laser chưa báo
  assert pg_temp.raw(a, 'Cắt Laser THCK') = 0 and pg_temp.hl(a, 'Cắt Laser THCK') = 3, 'Cắt: đã báo 0, hiệu lực 3 (theo Chấn)';
  assert pg_temp.hl(a, 'Kho THCK') = 6, 'Kho đã báo 6 > Chấn 3 thì giữ 6';
  r := public.scan_lookup(format('%s | 1 | TQ-A | Chi tiết thử A | 10', current_setting('test.lsx')), 'Cắt Laser THCK');
  assert (r ->> 'ok')::boolean and (r -> 'step' ->> 'auto')::numeric = 3 and (r -> 'step' ->> 'cum')::numeric = 3
         and (r ->> 'raw')::numeric = 0 and (r ->> 'max')::numeric = 10, format('scan_lookup Cắt: tự bù 3, đã báo 0, tối đa 10 (%s)', r);
  select x into s from jsonb_array_elements(r -> 'steps') x where x ->> 'stage' = 'Cắt Laser THCK';
  assert (s ->> 'auto')::numeric = 3, 'danh sách bước ghi chú phần tự bù';
  perform pg_temp.phai_loi(format('select pg_temp.quet(%L, %L, 8)', a, 'Chấn THCK'), 'Vượt SL/ĐH', 'Chấn 3 + 8 > 10');
  -- khác nhà máy cũng vậy: Kho TBCD quét thẳng được
  perform pg_temp.quet(a, 'Kho TBCD', 2);
  r := public.scan_lookup(format('%s | 1 | TQ-A | Chi tiết thử A | 10', current_setting('test.lsx')), 'Kho TBCD');
  assert r ->> 'kind' = 'NHA_MAY', 'Kho TBCD nhận từ Chấn THCK: loại chuyển nhà máy';
  -- bước đã tự xong theo bước sau thì báo "đã đủ" (như hệ thống cũ)
  perform pg_temp.quet(a, 'Hàn KCT TBCD', 10);
  r := public.scan_lookup(format('%s | 1 | TQ-A | Chi tiết thử A | 10', current_setting('test.lsx')), 'Cắt Laser THCK');
  assert not (r ->> 'ok')::boolean and (r ->> 'dup')::boolean and r ->> 'err' like '%tự xong theo công đoạn sau%', 'bước tự xong báo đã đủ';
  assert pg_temp.raw(a, 'Cắt Laser THCK') = 0, 'tự bù không tạo dòng tiến độ';
  raise notice 'ĐẠT 2: ghi bước sau khi bước trước chưa báo được; bước trước tự bù (Cắt 0 → 3 → 10); vượt SL/ĐH vẫn chặn';
end $$;

-- 3. Hoàn tác bước sau thì bước trước trở về số cũ; quy tắc hoàn tác giữ nguyên hệ thống cũ
do $$ declare a uuid := current_setting('test.a')::uuid; pid bigint; begin
  select id into pid from public.progress where item_id = a and stage = 'Hàn KCT TBCD' order by id desc limit 1;
  perform public.undo_scan(pid);
  assert pg_temp.raw(a, 'Hàn KCT TBCD') = 0 and pg_temp.hl(a, 'Cắt Laser THCK') = 3 and pg_temp.hl(a, 'Kho THCK') = 6,
         'hoàn tác Hàn → Cắt về 3 (theo Chấn), Kho về 6';
  select id into pid from public.progress where item_id = a and stage = 'Chấn THCK' order by id desc limit 1;
  perform public.undo_scan(pid);
  assert pg_temp.hl(a, 'Cắt Laser THCK') = 2 and pg_temp.hl(a, 'Chấn THCK') = 2 and pg_temp.raw(a, 'Chấn THCK') = 0,
         'hoàn tác Chấn → Cắt, Chấn về 2 (theo Kho TBCD đã báo 2)';
  perform pg_temp.quet(a, 'Chấn THCK', 3);
  select id into pid from public.progress where item_id = a and stage = 'Chấn THCK' order by id desc limit 1;
  update public.progress set created_at = now() - interval '11 minutes' where id = pid;
  perform pg_temp.phai_loi(format('select public.undo_scan(%s)', pid), 'trong 10 phút', 'quá 10 phút');
  update public.progress set created_at = now(), user_id = null where id = pid;
  perform pg_temp.phai_loi(format('select public.undo_scan(%s)', pid), 'chính bạn', 'dòng của người khác');
  update public.progress set user_id = auth.uid() where id = pid;
  perform set_config('test.chan_pid', pid::text, true);
  raise notice 'ĐẠT 3: hoàn tác bước sau → bước trước trở về số của nó; giới hạn 10 phút / chỉ dòng của mình như hệ thống cũ';
end $$;

-- 4. Chuyển giao: mỗi lần ghi tạo dòng chờ nhận cho bước kế tiếp; Xác nhận / Trả lại; tự đóng khi bước nhận đủ theo lũy kế hiệu lực
do $$ declare a uuid := current_setting('test.a')::uuid; b uuid := current_setting('test.b')::uuid; h public.handover; n bigint; begin
  assert public.cg_kind('Chấn THCK', 'Kho TBCD') = 'NHA_MAY' and public.cg_kind('Cắt Plasma TBCD', 'Mạ kẽm nhúng nóng') = 'BEN_NGOAI'
     and public.cg_kind('Cắt Laser THCK', 'Kho TBDD') = 'XUONG' and public.cg_kind('Cắt Laser THCK', 'Chấn THCK') = 'CUNG', 'loại chuyển giao';
  select * into h from public.handover where item_id = a and from_stage = 'Chấn THCK' and to_stage = 'Kho TBCD' and pend > 0 order by id desc limit 1;
  assert h.pend = 3, 'Chấn ghi 3 → Kho TBCD có dòng chờ nhận 3';
  assert exists (select 1 from jsonb_array_elements(public.cg_list('in', 'TQ-A', 'Kho TBCD', null, 50, 'TBCD') -> 'batches') bt
                   cross join lateral jsonb_array_elements(bt -> 'rows') x where x ->> 'kind' = 'NHA_MAY' and x ->> 'plant' = 'TBCD'), 'Chờ nhận lọc theo nhà máy TBCD';
  assert jsonb_array_length(public.cg_list('in', 'TQ-A', 'Kho TBCD', null, 50, 'NMK') -> 'batches') = 0, 'lọc NMK không thấy';
  perform pg_temp.nhan(h.id, 3, 'Hàn KCT TBCD');
  assert pg_temp.raw(a, 'Kho TBCD') = 5, 'Xác nhận 3 → Kho TBCD 2 + 3 = 5 (không cần quét lại)';
  perform pg_temp.phai_loi(format('select public.undo_scan(%s)', current_setting('test.chan_pid')), 'công đoạn kế tiếp xử lý', 'hoàn tác dòng đã được nhận');
  select * into h from public.handover where item_id = a and from_stage = 'Kho TBCD' and to_stage = 'Hàn KCT TBCD' and pend = 3;
  assert found, 'Xác nhận tạo dòng chờ nhận tiếp cho Hàn';
  perform pg_temp.phai_loi(format($q$select public.return_handovers('[{"id": %s, "qty": 1, "note": ""}]')$q$, h.id), 'lý do', 'trả lại không lý do');
  perform public.return_handovers(jsonb_build_array(jsonb_build_object('id', h.id, 'qty', 1, 'note', 'Sai kích thước')));
  assert pg_temp.raw(a, 'Kho TBCD') = 4, 'trả lại 1 → trừ số của Kho TBCD';
  -- B: Cắt Laser THCK giao 5 cho Xưởng Dân dụng; Hàn Dân dụng báo thẳng 5 → Kho TBDD đủ theo lũy kế hiệu lực → dòng chờ nhận tự đóng
  perform pg_temp.quet(b, 'Kho THCK', 5);
  perform pg_temp.quet(b, 'Cắt Laser THCK', 5);
  assert pg_temp.cho(b, 'Kho TBDD') = 1, 'Kho TBDD có dòng chờ nhận';
  perform pg_temp.quet(b, 'Hàn Dân dụng', 5);
  assert pg_temp.hl(b, 'Kho TBDD') = 5 and pg_temp.raw(b, 'Kho TBDD') = 0, 'Kho TBDD tự bù 5';
  assert pg_temp.cho(b, 'Kho TBDD') = 0, 'dòng chờ nhận tự đóng';
  select id into n from public.progress where item_id = b and stage = 'Hàn Dân dụng' order by id desc limit 1;
  perform public.undo_scan(n);
  assert pg_temp.hl(b, 'Kho TBDD') = 0 and pg_temp.cho(b, 'Kho TBDD') = 1, 'hoàn tác Hàn → Kho TBDD về 0, dòng chờ nhận mở lại';
  raise notice 'ĐẠT 4: chuyển giao tạo dòng chờ nhận, xác nhận / trả lại đúng, tự đóng theo lũy kế hiệu lực và mở lại khi hoàn tác';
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
  assert not (r ->> 'ok')::boolean, 'mã cũ không có thì không quét ra';
  assert (public.check_scan('TESTCU.99/12 | 1 | TQ-A | Chi tiết thử A | 10') -> 'item' ->> 'id')::uuid = a, 'Kiểm tra tem (check_scan) cũng nhận nhãn cũ';
  raise notice 'ĐẠT 5: nhãn QR cũ và mới đều quét ra đúng chi tiết';
end $$;

-- 6. Nhà máy theo dõi (THCK, NMK, TBCD): bước bên ngoài tính vào nhà máy gửi đi; Tổng quan chỉ 3 nhà máy; lọc "Bên ngoài"
do $$ declare c uuid := current_setting('test.c')::uuid; l text := current_setting('test.lsx'); r jsonb; t jsonb; x jsonb; begin
  assert public.track_plants() @> array['THCK', 'NMK', 'TBCD'] and cardinality(public.track_plants()) = 3, 'mặc định 3 nhà máy';
  perform pg_temp.quet(c, 'Kho TBCD', 4);
  perform pg_temp.quet(c, 'Cắt Plasma TBCD', 4);
  perform pg_temp.quet(c, 'Mạ kẽm nhúng nóng', 2);
  r := public.bc_tien_do(jsonb_build_object('f_lsx', jsonb_build_array(l)));
  select z into x from jsonb_array_elements(r -> 'rows') z where z ->> 'stage' = 'Mạ kẽm nhúng nóng';
  assert x ->> 'plant' = 'TBCD' and (x ->> 'ext')::boolean and x ->> 'plant_real' <> 'TBCD', format('bước mạ kẽm tính vào TBCD gửi đi (%s)', x);
  r := public.bc_tien_do(jsonb_build_object('f_lsx', jsonb_build_array(l), 'plant', 'NGOAI'));
  assert jsonb_array_length(r -> 'rows') = 1 and r -> 'rows' -> 0 ->> 'stage' = 'Mạ kẽm nhúng nóng', 'lọc Bên ngoài: chỉ bước bên ngoài';
  t := public.tq_nha_may();
  assert (select array_agg(z ->> 'plant' order by z ->> 'plant') from jsonb_array_elements(t -> 'plants') z) = array['NMK', 'TBCD', 'THCK'],
         format('Tổng quan chỉ thẻ THCK, NMK, TBCD (%s)', t -> 'plants');
  assert exists (select 1 from jsonb_array_elements(t -> 'handover') z where z ->> 'plant' = 'TBCD' and z ->> 'kind' = 'BEN_NGOAI'),
         'hàng mạ kẽm gửi về Sơn TBCD hiện ở Chờ nhận của TBCD';
  assert jsonb_array_length(public.prog_log(jsonb_build_object('q', 'TQ-C', 'plant', 'NGOAI'), null, 50) -> 'rows') = 1, 'Lịch sử lọc Bên ngoài';
  perform pg_temp.phai_loi($q$select public.track_plants_put('["THCK","KTV"]')$q$, 'nội bộ', 'đơn vị bên ngoài không đưa vào theo dõi');
  perform public.track_plants_put('["THCK","TBCD"]');
  assert (select count(*) from jsonb_array_elements(public.tq_nha_may() -> 'plants')) = 2, 'đổi cấu hình → Tổng quan theo cấu hình mới';
  perform public.track_plants_put('["THCK","NMK","TBCD"]');
  raise notice 'ĐẠT 6: nhà máy theo dõi theo cấu hình; bước bên ngoài tính vào nhà máy gửi đi';
end $$;

-- 7. Lịch sử (số báo thật, không tự bù), báo cáo (có phần tự bù), tổng quan
do $$ declare a uuid := current_setting('test.a')::uuid; l text := current_setting('test.lsx'); g jsonb; r jsonb; t jsonb; begin
  g := public.prog_log(jsonb_build_object('q', 'TQ-A'), null, 100);
  assert not exists (select 1 from jsonb_array_elements(g -> 'rows') x where x ->> 'stage' = 'Cắt Laser THCK'), 'lịch sử không có dòng tự bù';
  assert exists (select 1 from jsonb_array_elements(g -> 'rows') x where x ->> 'stage' = 'Kho TBCD' and x ->> 'kind' = 'NHAN' and (x ->> 'qty')::numeric = 3
                   and x ->> 'user_msnv' is not null and x ->> 'at' is not null), 'lịch sử: dòng xác nhận chuyển giao có người, giờ, số lượng';
  assert exists (select 1 from jsonb_array_elements(g -> 'rows') x where x ->> 'kind' = 'TRA_LAI' and (x ->> 'qty')::numeric = -1), 'lịch sử: dòng trả lại';
  r := public.bc_tien_do(jsonb_build_object('f_lsx', jsonb_build_array(l)));
  assert exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'stage' = 'Cắt Laser THCK'
                   and (x ->> 'auto')::numeric = 4 and (x ->> 'n_auto')::int = 1), format('báo cáo: Cắt Laser tự bù 4 theo Kho TBCD (1 lượt) %s', r -> 'rows');
  assert exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'stage' = 'Chấn THCK' and (x ->> 'auto')::numeric = 1), 'báo cáo: Chấn tự bù 1';
  assert exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'stage' = 'Kho THCK' and (x ->> 'req')::numeric = 15
                   and (x ->> 'done')::numeric = 11), 'báo cáo: Kho THCK 11/15';
  assert exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'stage' = 'Hàn Dân dụng' and (x ->> 'n_late')::int = 1), 'báo cáo: B trễ hạn';
  t := public.tq_nha_may();
  assert (t -> 'items' ->> 'late')::int >= 1, 'tổng quan: có chi tiết trễ';
  raise notice 'ĐẠT 7: lịch sử (%), báo cáo (% dòng), tổng quan (% nhà máy)', jsonb_array_length(g -> 'rows'), jsonb_array_length(r -> 'rows'), jsonb_array_length(t -> 'plants');
end $$;

rollback;
