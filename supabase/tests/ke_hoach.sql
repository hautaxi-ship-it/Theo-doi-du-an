-- =====================================================================
-- Kiểm thử Kế hoạch & LSX (0039). CHỈ chạy trên Supabase thử nghiệm.
-- Cả file nằm trong MỘT giao dịch và kết thúc bằng ROLLBACK: không để lại dữ liệu.
-- Chạy: node scripts/chay-sql.mjs --chi supabase/tests/ke_hoach.sql
-- =====================================================================
begin;

-- quy tắc gốc (chỉ TP kế hoạch duyệt): tắt "Quản trị viên được duyệt thay" trong giao dịch thử
update public.app_settings set value = '{"on": false}' where key = 'qtv_duyet';

create function pg_temp.vai(p_msnv text) returns void language plpgsql as $$
declare u uuid;
begin
  if p_msnv = 'QTV' then
    select id into u from public.profiles where role = 'admin' and not locked and not must_change_pw and email not like '9999%' order by email limit 1;
  else
    select id into u from public.profiles where email = p_msnv || '@nhanvien.vn';
  end if;
  if u is null then raise exception 'KHÔNG ĐẠT: không có tài khoản %', p_msnv; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.phai_loi(p_sql text, p_expect text, p_label text) returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm not ilike '%' || p_expect || '%' then raise exception 'KHÔNG ĐẠT (%): lỗi khác mong đợi — "%"', p_label, sqlerrm; end if;
    return;
  end;
  raise exception 'KHÔNG ĐẠT (%): lẽ ra phải bị chặn', p_label;
end $$;
create function pg_temp.d(n int) returns text language sql as $$ select (public.v8_today() + n)::text $$;
create function pg_temp.row(c text) returns jsonb language sql as $$ select public.lsx_chi_tiet(c) -> 'lsx' $$;

-- 99990041 CV KH THCK · 42 TP KH THCK · 43 CV KH NMK · 44 nhân viên thường
do $$ declare x record; cus bigint; p1 bigint; p2 bigint; p3 bigint; begin
  perform pg_temp.vai('QTV');
  for x in select * from (values ('99990041', 'kh', 'THCK'), ('99990042', 'kh', 'THCK'), ('99990043', 'kh', 'NMK'), ('99990044', 'nv', 'THCK')) v(ms, cv, nm) loop
    perform public.nv_create(jsonb_build_object('msnv', x.ms, 'full_name', 'Thử ' || x.ms, 'plant', x.nm, 'cv', x.cv));
  end loop;
  update public.profiles set must_change_pw = false where email like '999900%@nhanvien.vn';
  update public.profiles set io_title = 'TP_KH' where email = '99990042@nhanvien.vn';
  insert into public.customer (node_id, code, name) select min(id), 'TEST-KH-M5', 'Khách thử M5' from public.customer_node;
  select id into cus from public.customer where code = 'TEST-KH-M5';
  insert into public.po (customer_id, po_no, po_date, plant, value_usd) values (cus, 'TEST-M5-THCK', current_date, 'THCK', 5000) returning id into p1;
  insert into public.po (customer_id, po_no, po_date, plant, value_usd) values (cus, 'TEST-M5-TBCD', current_date, 'TBCD', 5000) returning id into p2;
  insert into public.po (customer_id, po_no, po_date, plant, chi_phap_nhan, value_usd) values (cus, 'TEST-M5-PN', current_date, 'TBCD', true, 7000) returning id into p3;
  insert into public.po_line (po_id, seq, name, qty, unit, due, price_usd) values
    (p1, 1, 'HM THCK', 10, 'cái', current_date + 60, 100), (p2, 1, 'HM TBCD', 10, 'cái', current_date + 60, 100),
    (p3, 1, 'HM pháp nhân', 10, 'cái', current_date + 60, 100);
  perform public.std_put(jsonb_build_object('std', jsonb_build_array(
      jsonb_build_object('stage', 'Hàn THCK', 'line', 'SMRM', 'hours_unit', 8, 'wait_days', 1),
      jsonb_build_object('stage', 'Sơn THCK', 'line', 'SMRM', 'hours_unit', 4, 'wait_days', 0)),
    'cap', jsonb_build_array(jsonb_build_object('stage', 'Hàn THCK', 'hours_week', 48), jsonb_build_object('stage', 'Sơn THCK', 'hours_week', 48))));
end $$;

-- 1. Quyền xem PO "chỉ đứng pháp nhân", không lộ giá
do $$ declare r jsonb; p1 bigint; begin
  perform pg_temp.vai('99990041');
  r := public.lsx_po_chon('THCK');
  assert exists (select 1 from jsonb_array_elements(r) e where e ->> 'po_no' = 'TEST-M5-THCK'), 'thấy PO nhà mình';
  assert exists (select 1 from jsonb_array_elements(r) e where e ->> 'po_no' = 'TEST-M5-PN'), 'thấy PO pháp nhân';
  assert not exists (select 1 from jsonb_array_elements(r) e where e ->> 'po_no' = 'TEST-M5-TBCD'), 'không thấy PO TBCD thường';
  assert r::text !~* 'price|value|usd|vnd', 'không có giá tiền';
  perform pg_temp.phai_loi($q$select public.lsx_po_chon('NMK')$q$, 'không lập được LSX', 'nhà máy ngoài phạm vi');
  perform pg_temp.vai('99990044');
  perform pg_temp.phai_loi($q$select public.lsx_po_chon('THCK')$q$, 'chưa được cấp quyền', 'nhân viên thường');
  select id into p1 from public.po where po_no = 'TEST-M5-THCK';
  perform set_config('test.p1', p1::text, true);
  raise notice 'ĐẠT 1: CV KH nhà máy sản xuất thấy PO pháp nhân để chọn, không có giá; PO khác nhà máy bị ẩn';
end $$;
set local role authenticated;
do $$ begin
  perform pg_temp.phai_loi('select price_usd from public.po_line', 'permission denied', 'đọc thẳng giá');
  perform pg_temp.phai_loi('select * from public.lsx_request', 'permission denied', 'đọc thẳng đề nghị');
end $$;
reset role;

-- 2. Tạo LSX: mã nối tiếp, kế hoạch, đợt, lịch lùi; vượt phải có lý do
do $$ declare a jsonb; b jsonb; l1 bigint; l3 bigint; l2 bigint; base jsonb; r jsonb; s jsonb; begin
  select l.id into l1 from public.po_line l join public.po o on o.id = l.po_id where o.po_no = 'TEST-M5-THCK';
  select l.id into l2 from public.po_line l join public.po o on o.id = l.po_id where o.po_no = 'TEST-M5-TBCD';
  select l.id into l3 from public.po_line l join public.po o on o.id = l.po_id where o.po_no = 'TEST-M5-PN';
  perform pg_temp.vai('99990041');
  base := jsonb_build_object('plant', 'THCK', 'line', 'SMRM', 'kind', 'L', 'src', 'PO', 'start_date', pg_temp.d(1), 'due_date', pg_temp.d(40));
  perform pg_temp.phai_loi(format('select public.lsx_tao(%L)', base || jsonb_build_object('qty', 6, 'lines', jsonb_build_array(jsonb_build_object('line_id', l2, 'qty', 1)))),
    'không có quyền', 'PO thường của nhà máy khác');
  perform pg_temp.phai_loi(format('select public.lsx_tao(%L)', base || jsonb_build_object('qty', 6, 'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 6)),
    'dots', jsonb_build_array(jsonb_build_object('qty', 2, 'start_date', pg_temp.d(1), 'due_date', pg_temp.d(20))))), 'phải bằng SL hạng mục', 'tổng đợt');
  a := public.lsx_tao(base || jsonb_build_object('qty', 6, 'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 6)),
    'dots', jsonb_build_array(jsonb_build_object('qty', 3, 'start_date', pg_temp.d(1), 'due_date', pg_temp.d(20)),
                              jsonb_build_object('qty', 3, 'start_date', pg_temp.d(21), 'due_date', pg_temp.d(40))),
    'stages', '["Hàn THCK","Sơn THCK"]'::jsonb));
  perform pg_temp.phai_loi(format('select public.lsx_tao(%L)', base || jsonb_build_object('qty', 5, 'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 5)))),
    'lý do và ghi chú', 'vượt SL ĐH mà không có lý do');
  b := public.lsx_tao(base || jsonb_build_object('qty', 4, 'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 4))));
  assert (b ->> 'seq')::int = (a ->> 'seq')::int + 1, 'số nối tiếp';
  assert a ->> 'code' ~ '^THCK-SMRM-\d{6}-\d{4}-L$', 'định dạng mã';
  r := public.lsx_chi_tiet(a ->> 'code');
  assert r -> 'lsx' ->> 'tt' = 'NHAP' and jsonb_array_length(r -> 'dots') = 2 and jsonb_array_length(r -> 'stages') = 2, 'nháp, 2 đợt, 2 công đoạn';
  s := r -> 'stages';
  assert s -> 0 ->> 'stage' = 'Hàn THCK' and (s -> 0 ->> 'end_date') < (s -> 1 ->> 'start_date') and s -> 1 ->> 'end_date' <= pg_temp.d(40), 'lùi lịch đúng thứ tự';
  perform set_config('test.a', a ->> 'code', true);
  -- pháp nhân: LSX tại THCK, có nhãn chờ IO
  b := public.lsx_tao(base || jsonb_build_object('qty', 2, 'lines', jsonb_build_array(jsonb_build_object('line_id', l3, 'qty', 2))));
  assert pg_temp.row(b ->> 'code') ->> 'cho_io' = 'TBCD', 'chờ IO từ TBCD';
  raise notice 'ĐẠT 2: cấp mã nối tiếp; đợt khớp số lượng; lịch lùi từ hạn; chặn vượt hạng mục; PO pháp nhân chờ IO';
end $$;

-- 3. Duyệt / từ chối
do $$ declare c text := current_setting('test.a'); begin
  perform pg_temp.vai('99990041');
  perform public.lsx_trinh(c);
  perform pg_temp.phai_loi(format('select public.lsx_duyet(%L, true)', c), 'Chỉ TP kế hoạch', 'người lập không duyệt');
  perform pg_temp.phai_loi(format($q$select public.lsx_ke_hoach_put(%L, '{"qty":5}')$q$, c), 'đang chờ duyệt', 'không sửa khi chờ duyệt');
  perform pg_temp.vai('99990042');
  perform pg_temp.phai_loi(format('select public.lsx_duyet(%L, false, %L)', c, ' '), 'lý do', 'từ chối cần lý do');
  perform public.lsx_duyet(c, false, 'Thiếu đợt');
  assert pg_temp.row(c) ->> 'tt' = 'NHAP' and pg_temp.row(c) ->> 'reject_reason' = 'Thiếu đợt', 'trả về nháp';
  perform pg_temp.vai('99990041');
  perform public.lsx_trinh(c);
  perform pg_temp.vai('99990042');
  perform public.lsx_duyet(c, true);
  assert pg_temp.row(c) ->> 'tt' = 'PHAT_HANH', 'phát hành';
  raise notice 'ĐẠT 3: trình → từ chối (bắt buộc lý do) → trình lại → phát hành; không tự duyệt';
end $$;

-- 4. Dừng chặn quét, tiếp tục quét lại được; hủy
do $$ declare c text := current_setting('test.a'); it uuid; rid bigint; begin
  perform pg_temp.vai('QTV');
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, qty_per_product, steps)
  values (c, 'TEST-M5-THCK', '1', 'CT-1', 'Chi tiết thử', 6, 1, '["Hàn THCK","Sơn THCK"]') returning id into it;
  perform public.save_scans(jsonb_build_array(jsonb_build_object('item_id', it, 'stage', 'Hàn THCK', 'visit', 1, 'qty', 1)));
  perform pg_temp.vai('99990041');
  perform pg_temp.phai_loi(format($q$select public.lsx_de_nghi(%L, 'DUNG', ' ')$q$, c), 'lý do', 'dừng cần lý do');
  rid := (public.lsx_de_nghi(c, 'DUNG', 'Khách đổi bản vẽ') ->> 'id')::bigint;
  perform pg_temp.phai_loi(format('select public.lsx_de_nghi_duyet(%s, true)', rid), 'Chỉ TP kế hoạch', 'người đề nghị không duyệt');
  perform pg_temp.vai('99990042');
  perform public.lsx_de_nghi_duyet(rid, true);
  assert pg_temp.row(c) ->> 'tt' = 'DUNG', 'đã dừng';
  perform pg_temp.vai('QTV');
  perform pg_temp.phai_loi(format($q$select public.save_scans('[{"item_id":"%s","stage":"Hàn THCK","visit":1,"qty":1}]')$q$, it), 'đang dừng, không ghi được tiến độ', 'quét khi dừng');
  perform pg_temp.phai_loi(format($q$select public.confirm_handovers((select jsonb_build_array(jsonb_build_object('id', id, 'qty', 1)) from public.handover where item_id = '%s' limit 1))$q$, it),
    'đang dừng', 'nhận chuyển giao khi dừng');
  perform pg_temp.vai('99990041');
  rid := (public.lsx_de_nghi(c, 'TIEP_TUC', 'Đã có bản vẽ') ->> 'id')::bigint;
  perform pg_temp.vai('99990042');
  perform public.lsx_de_nghi_duyet(rid, true);
  perform pg_temp.vai('QTV');
  perform public.save_scans(jsonb_build_array(jsonb_build_object('item_id', it, 'stage', 'Hàn THCK', 'visit', 1, 'qty', 1)));
  assert pg_temp.row(c) ->> 'tt' = 'DANG_SX' and (public.lsx_chi_tiet(c) -> 'stages' -> 0 ->> 'pct')::numeric > 0, 'đang sản xuất, có tiến độ công đoạn';
  raise notice 'ĐẠT 4: dừng (TP KH duyệt) thì quét và nhận chuyển giao bị chặn; tiếp tục thì quét được';
end $$;

-- 5. Kéo Gantt
do $$ declare c text := current_setting('test.a'); r jsonb; han int := 60; begin
  perform pg_temp.vai('99990041');
  r := public.lsx_keo(c, 'LSX', current_date + 1, current_date + 50);
  assert not (r ->> 'cho_duyet')::boolean and pg_temp.row(c) ->> 'due_date' = pg_temp.d(50), 'trong hạn PO: lưu luôn';
  r := public.lsx_keo(c, 'CD:Sơn THCK', current_date + 55, current_date + 75);
  assert (r ->> 'cho_duyet')::boolean and pg_temp.row(c) ->> 'due_date' = pg_temp.d(50), 'trễ hạn PO: chờ duyệt, chưa đổi';
  assert jsonb_array_length((select e -> 'cho' from jsonb_array_elements(public.lsx_gantt() -> 'lsx') e where e ->> 'code' = c)) = 1, 'thanh nét đứt';
  perform pg_temp.phai_loi(format('select public.lsx_ke_hoach_put(%L, %L)', c, jsonb_build_object('due_date', pg_temp.d(80))), 'đề nghị đổi hạn', 'sửa tay trễ hạn PO');
  perform pg_temp.vai('99990042');
  perform public.lsx_de_nghi_duyet((r ->> 'id')::bigint, true);
  assert pg_temp.row(c) ->> 'due_date' = pg_temp.d(75), 'duyệt thì đổi hạn';
  raise notice 'ĐẠT 5: kéo trong hạn lưu luôn; trễ hạn giao PO tạo đề nghị, TP KH duyệt mới đổi';
end $$;

-- 6. Lệnh mẫu M → L; đề xuất BLĐ
do $$ declare m jsonb; l jsonb; r jsonb; d jsonb; begin
  perform pg_temp.vai('99990041');
  m := public.lsx_tao(jsonb_build_object('plant', 'THCK', 'line', 'SMRM', 'kind', 'M', 'src', 'PHIEU', 'req_no', 'PYC-1', 'req_approver', 'BLĐ',
        'req_date', pg_temp.d(0), 'qty', 1, 'due_date', pg_temp.d(20), 'stages', '["Hàn THCK"]'::jsonb));
  perform pg_temp.vai('QTV');
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, qty_per_product, steps)
  values (m ->> 'code', '', '1', 'M-1', 'Cụm', 2, 2, '["Hàn THCK"]');
  perform pg_temp.vai('99990041');
  l := public.lsx_chuyen_l(m ->> 'code', jsonb_build_object('qty', 5, 'due_date', pg_temp.d(45)));
  r := public.lsx_chi_tiet(l ->> 'code');
  assert l ->> 'code' like '%-L' and r -> 'lsx' ->> 'origin_code' = m ->> 'code' and r -> 'lsx' ->> 'tt' = 'NHAP', 'lệnh L nháp, ghi gốc M';
  assert (r -> 'items' -> 0 ->> 'qty_required')::numeric = 10 and jsonb_array_length(r -> 'stages') = 1, 'chép chi tiết + công đoạn';
  perform pg_temp.phai_loi(format('select public.lsx_chuyen_l(%L, %L)', m ->> 'code', jsonb_build_object('qty', 1, 'due_date', pg_temp.d(45))), 'đã được chuyển', 'chuyển lần 2');
  d := public.lsx_tao(jsonb_build_object('plant', 'THCK', 'line', 'SMRM', 'kind', 'L', 'src', 'BLD', 'purpose', 'Phục vụ hạng mục X'));
  assert (d ->> 'de_xuat')::boolean and d ->> 'auto_note' = 'Theo yêu cầu BLĐ', 'đề xuất chưa cấp số';
  perform pg_temp.vai('99990042');
  r := public.lsx_proposal_approve((d ->> 'id')::uuid);
  assert pg_temp.row(r ->> 'code') ->> 'tt' = 'PHAT_HANH' and pg_temp.row(r ->> 'code') ->> 'note' like 'Theo yêu cầu BLĐ%', 'duyệt đề xuất là phát hành';
  raise notice 'ĐẠT 6: M → L (vẫn phải duyệt, chép chi tiết); đề xuất BLĐ duyệt thì cấp số và phát hành';
end $$;

-- 7. Phạm vi nhà máy, cân tải, số việc chờ
do $$ declare r jsonb; n int; h numeric; begin
  perform pg_temp.vai('99990043');
  r := public.lsx_bang();
  assert not exists (select 1 from jsonb_array_elements(r -> 'lsx') e where e ->> 'plant' <> 'NMK'), 'NMK chỉ thấy NMK';
  perform pg_temp.phai_loi(format('select public.lsx_chi_tiet(%L)', current_setting('test.a')), 'Không tìm thấy', 'xem LSX nhà máy khác');
  perform pg_temp.phai_loi($q$select public.lsx_tao('{"plant":"THCK","line":"SMRM","kind":"M","src":"PHIEU","req_no":"1","req_approver":"a","req_date":"2026-01-01","qty":1,"due_date":"2027-01-01"}')$q$,
    'không lập được LSX của nhà máy THCK', 'lập cho nhà máy khác');
  perform pg_temp.vai('QTV');
  r := public.lsx_bang();
  select count(*) into n from jsonb_array_elements(r -> 'lsx');
  assert n = (select count(*) from jsonb_array_elements(r -> 'lsx') e where e ->> 'plant' in ('THCK', 'NMK', 'TBCD')), '3 nhà máy cộng đúng Toàn khối';
  r := public.lsx_can_tai(null, 26);
  select sum((c ->> 'h')::numeric) into h from jsonb_array_elements(r -> 'rows') w cross join lateral jsonb_array_elements(w -> 'cells') c
   where w ->> 'stage' = 'Hàn THCK' and c ->> 'lsx' = current_setting('test.a');
  assert h between 46 and 49, 'giờ công Hàn = 6 × 8 (được ' || coalesce(h, 0) || ')';
  perform pg_temp.vai('99990042');
  assert (public.lsx_cho() ->> 'de_xuat')::int >= 0 and (public.lsx_cho() ->> 'dung_huy')::int >= 0, 'số việc chờ';
  raise notice 'ĐẠT 7: phạm vi nhà máy ở máy chủ; cân tải đúng giờ công';
end $$;

-- 8. (0040) Chặn quét Nháp / Chờ duyệt, cho phép sản xuất trước, Quản trị viên duyệt thay, tệp phiếu
do $$ declare c text; it uuid; r jsonb; qt text; pth text; rid bigint; begin
  perform pg_temp.vai('99990041');
  c := public.lsx_tao(jsonb_build_object('plant', 'THCK', 'line', 'SMRM', 'kind', 'M', 'src', 'PHIEU', 'req_no', 'PYC-8', 'req_approver', 'BLĐ',
        'req_date', pg_temp.d(0), 'qty', 2, 'due_date', pg_temp.d(20))) ->> 'code';
  pth := 'lsx/' || c || '/thu-tep-0001.pdf';
  assert public.lsx_obj_ok(pth, true) and public.dh_obj_read(pth), 'người lập tải / đọc được';
  insert into storage.objects (bucket_id, name, metadata) values ('dh', pth, '{"size": 1000, "mimetype": "application/pdf"}');
  perform public.lsx_file_add(jsonb_build_object('code', c, 'path', pth, 'name', 'phieu.pdf'));
  assert jsonb_array_length(public.lsx_chi_tiet(c) -> 'files') = 1 and not public.dh_obj_del(pth), 'tệp đã ghi nhận, không xóa thẳng';
  perform pg_temp.vai('99990043');
  assert not public.lsx_obj_ok(pth, false) and not public.dh_obj_read(pth), 'nhà máy khác không đọc được';
  perform pg_temp.vai('99990044');
  assert not public.lsx_obj_ok(pth, true) and not public.dh_obj_read(pth), 'không quyền thì không';
  perform pg_temp.vai('QTV');
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, qty_per_product, steps)
  values (c, '', '1', 'CT-8', 'Chi tiết', 5, 1, '["Hàn THCK"]') returning id into it;
  perform set_config('test.q', format('select public.save_scans(''[{"item_id":"%s","stage":"Hàn THCK","visit":1,"qty":1}]'')', it), true);
  perform pg_temp.phai_loi(current_setting('test.q'), 'đang ở Nháp', 'quét khi nháp');
  perform pg_temp.vai('99990041');
  perform public.lsx_trinh(c);
  perform pg_temp.phai_loi(format('select public.lsx_sx_truoc(%L, true)', c), 'Chỉ TP kế hoạch', 'người lập không tự cho phép');
  perform pg_temp.vai('QTV');
  perform pg_temp.phai_loi(current_setting('test.q'), 'chờ duyệt', 'quét khi chờ duyệt');
  perform pg_temp.phai_loi(format('select public.lsx_duyet(%L, true)', c), 'Chỉ TP kế hoạch', 'công tắc tắt: quản trị viên không duyệt');
  perform pg_temp.vai('99990042');
  perform public.lsx_sx_truoc(c, true, 'Gấp');
  perform pg_temp.vai('QTV');
  execute current_setting('test.q');
  perform pg_temp.vai('99990042');
  perform public.lsx_sx_truoc(c, false);
  perform pg_temp.vai('QTV');
  perform pg_temp.phai_loi(current_setting('test.q'), 'chưa phát hành', 'bỏ cho phép thì chặn lại');
  assert (select count(*) from public.lsx_log where lsx_code = c and action in ('SX_TRUOC', 'BO_SX_TRUOC')) = 2, 'ghi nhật ký';

  perform public.qtv_duyet_put(true);
  qt := 'Quản trị viên – ' || public.cfg_me();
  perform public.lsx_duyet(c, true);
  assert pg_temp.row(c) ->> 'approved_name' = qt, 'thanh duyệt ghi Quản trị viên';
  assert exists (select 1 from public.lsx_log where lsx_code = c and action = 'DUYET' and detail like '%Duyệt bởi ' || qt || '%'), 'nhật ký ghi Quản trị viên';
  -- tự lập rồi tự duyệt
  rid := (public.lsx_de_nghi(c, 'DUNG', 'Thử') ->> 'id')::bigint;
  perform public.lsx_de_nghi_duyet(rid, true);
  assert (select decided_name from public.lsx_request where id = rid) = qt and pg_temp.row(c) ->> 'tt' = 'DUNG', 'tự duyệt đề nghị của mình';
  c := public.lsx_tao(jsonb_build_object('plant', 'NMK', 'line', 'SMRM', 'kind', 'M', 'src', 'PHIEU', 'req_no', 'PYC-9', 'req_approver', 'BLĐ',
        'req_date', pg_temp.d(0), 'qty', 1, 'due_date', pg_temp.d(20))) ->> 'code';
  perform public.lsx_trinh(c);
  assert (pg_temp.row(c) ->> 'can_duyet')::boolean, 'quản trị viên có nút duyệt mục của mình';
  perform public.lsx_duyet(c, false, 'Thử từ chối');
  r := public.lsx_tao(jsonb_build_object('plant', 'NMK', 'line', 'SMRM', 'kind', 'L', 'src', 'BLD', 'purpose', 'Thử'));
  r := public.lsx_proposal_approve((r ->> 'id')::uuid);
  assert pg_temp.row(r ->> 'code') ->> 'approved_name' = qt, 'duyệt đề xuất của chính mình';
  perform public.qtv_duyet_put(false);
  perform pg_temp.vai('99990042');
  perform pg_temp.phai_loi('select public.qtv_duyet_put(true)', 'quản trị', 'người thường không bật công tắc');
  raise notice 'ĐẠT 8: chặn quét nháp / chờ duyệt; cho phép sản xuất trước; quản trị viên duyệt thay (công tắc) và ghi tên; tệp phiếu theo quyền';
end $$;

-- 9. (0041) Nhiều hạng mục của một PO: SL / hạn / BOM riêng, % theo giờ chuẩn, trễ theo hạng mục, đợt, Gantt, M → L
do $$ declare c text; r jsonb; x jsonb; cus bigint; po_ bigint; a bigint; b bigint; ia uuid; ib uuid; d jsonb; rid jsonb; l jsonb; begin
  perform pg_temp.vai('QTV');
  select id into cus from public.customer where code = 'TEST-KH-M5';
  insert into public.po (customer_id, po_no, po_date, plant, value_usd) values (cus, 'TEST-M5-HM', current_date, 'THCK', 1) returning id into po_;
  insert into public.po_line (po_id, seq, name, qty, unit, due, price_usd) values (po_, 1, 'HM A', 10, 'cái', current_date + 60, 1) returning id into a;
  insert into public.po_line (po_id, seq, name, qty, unit, due, price_usd) values (po_, 2, 'HM B', 4, 'bộ', current_date + 100, 1) returning id into b;
  perform pg_temp.vai('99990041');
  c := public.lsx_tao(jsonb_build_object('src', 'PO', 'plant', 'THCK', 'line', 'SMRM', 'kind', 'M', 'start_date', pg_temp.d(1), 'stages', '["Hàn THCK","Sơn THCK"]'::jsonb,
         'lines', jsonb_build_array(jsonb_build_object('line_id', a, 'qty', 10), jsonb_build_object('line_id', b, 'qty', 4, 'due', pg_temp.d(90))),
         'dots', jsonb_build_array(
            jsonb_build_object('start_date', pg_temp.d(1), 'due_date', pg_temp.d(40), 'lines', jsonb_build_array(jsonb_build_object('line_id', a, 'qty', 6))),
            jsonb_build_object('start_date', pg_temp.d(41), 'due_date', pg_temp.d(60), 'lines', jsonb_build_array(jsonb_build_object('line_id', a, 'qty', 4), jsonb_build_object('line_id', b, 'qty', 4)))))) ->> 'code';
  r := public.lsx_chi_tiet(c);
  x := r -> 'lsx';
  assert x -> 'qty' = 'null'::jsonb and jsonb_array_length(x -> 'hm') = 2, 'không cộng SL hai hạng mục';
  assert x ->> 'due_date' = pg_temp.d(60), 'hạn LSX = hạn sớm nhất (được ' || (x ->> 'due_date') || ')';
  assert jsonb_array_length(r -> 'stages') = 4 and jsonb_array_length(r -> 'dots' -> 1 -> 'lines') = 2, 'lịch và đợt theo hạng mục';
  perform pg_temp.phai_loi(format('select public.lsx_ke_hoach_put(%L, %L)', c, jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line_id', b, 'qty', 3)))),
    'phải bằng SL hạng mục', 'đổi SL làm lệch đợt');
  perform pg_temp.phai_loi(format('select public.lsx_ke_hoach_put(%L, %L)', c, jsonb_build_object('dots', jsonb_build_array(
    jsonb_build_object('start_date', pg_temp.d(1), 'due_date', pg_temp.d(70), 'lines', jsonb_build_array(jsonb_build_object('line_id', a, 'qty', 10)))))),
    'vượt hạn của hạng mục', 'đợt trễ hơn hạn hạng mục');

  -- BOM riêng: SL cần = SL hạng mục × định mức; Mục không trùng giữa hạng mục
  perform pg_temp.vai('QTV');
  insert into public.items (lsx, po, po_line_id, item_no, part_code, part_name, qty_required, qty_per_product, steps)
  values (c, 'TEST-M5-HM', a, '1.1', 'A-1', 'Chi tiết A', 1, 3, '["Hàn THCK","Sơn THCK"]') returning id into ia;
  insert into public.items (lsx, po, po_line_id, item_no, part_code, part_name, qty_required, qty_per_product, steps)
  values (c, 'TEST-M5-HM', b, '2.1', 'B-1', 'Chi tiết B', 1, 5, '["Hàn THCK"]') returning id into ib;
  assert (select qty_required from public.items where id = ia) = 30 and (select qty_required from public.items where id = ib) = 20, 'SL chi tiết theo định mức';
  perform pg_temp.phai_loi(format($q$insert into public.items (lsx, po, po_line_id, item_no, part_code, part_name, qty_required, qty_per_product, steps)
    values (%L, 'TEST-M5-HM', %s, '1.1', 'B-2', 'x', 1, 1, '["Hàn THCK"]')$q$, c, b), 'đã dùng cho hạng mục khác', 'trùng Mục');
  perform public.lsx_ke_hoach_put(c, jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line_id', b, 'qty', 2)),
    'dots', '[]'::jsonb));
  assert (select qty_required from public.items where id = ib) = 10, 'đổi SL hạng mục thì tính lại chi tiết';

  -- % theo giờ chuẩn: Hàn 8 giờ, Sơn 4 giờ. A: Hàn xong 30/30, Sơn 0 → 66.7; B: 0
  perform public.lsx_trinh(c);
  perform public.qtv_duyet_put(true);
  perform public.lsx_duyet(c, true);
  perform public.save_scans(jsonb_build_array(jsonb_build_object('item_id', ia, 'stage', 'Hàn THCK', 'visit', 1, 'qty', 30)));
  x := pg_temp.row(c);
  assert (x -> 'hm' -> 0 ->> 'pct')::numeric = 66.7 and (x -> 'hm' -> 1 ->> 'pct')::numeric = 0, '% hạng mục: ' || (x -> 'hm')::text;
  -- trọng số giờ công: A = 10×12 = 120, B = 2×8 = 16 → 66.7×120/136 = 58.9
  assert (x ->> 'pct')::numeric = 58.9, '% LSX theo giờ công (được ' || (x ->> 'pct') || ')';
  assert public.po_line_prod(a) = 66.7 and public.po_line_prod(b) = 0, 'PO hiện đúng % từng hạng mục';

  -- trễ theo từng hạng mục
  perform public.lsx_keo(c, 'HM:' || b, (current_date - 20), (current_date - 2));
  x := pg_temp.row(c);
  assert (x ->> 'n_tre')::int = 1 and x ->> 'delay' = 'TRE' and x -> 'hm' -> 1 ->> 'delay' = 'TRE' and x -> 'hm' -> 0 ->> 'delay' <> 'TRE', 'trễ 1/2 hạng mục';
  assert x ->> 'due_date' = pg_temp.d(-2), 'hạn LSX theo hạng mục sớm nhất';
  -- kéo hạng mục quá hạn giao PO: thành đề nghị
  rid := public.lsx_keo(c, 'HM:' || a, current_date, current_date + 70);
  assert (rid ->> 'cho_duyet')::boolean, 'trễ hạn PO của hạng mục thì chờ duyệt';
  perform public.lsx_de_nghi_duyet((rid ->> 'id')::bigint, true);
  assert pg_temp.row(c) -> 'hm' -> 0 ->> 'due' = pg_temp.d(70) and pg_temp.row(c) -> 'hm' -> 1 ->> 'due' = pg_temp.d(-2), 'chỉ đổi hạng mục được kéo';

  assert not exists (select 1 from pg_trigger where not tgisinternal and tgenabled = 'D' and tgrelid = 'public.lsx_po_line'::regclass), 'kéo Gantt không được tắt chốt chặn';
  -- M → L: chọn SL theo hạng mục, BOM chép theo hạng mục
  perform pg_temp.phai_loi(format('select public.lsx_chuyen_l(%L, %L)', c, jsonb_build_object('qty', 1, 'due_date', pg_temp.d(45))), 'ít nhất một hạng mục', 'M → L thiếu hạng mục');
  perform pg_temp.vai('QTV');
  update public.po_line set qty = 30 where id = a;
  perform pg_temp.vai('99990041');
  l := public.lsx_chuyen_l(c, jsonb_build_object('due_date', pg_temp.d(45), 'lines', jsonb_build_array(jsonb_build_object('line_id', a, 'qty', 7))));
  r := public.lsx_chi_tiet(l ->> 'code');
  assert jsonb_array_length(r -> 'items') = 1 and (r -> 'items' -> 0 ->> 'qty_required')::numeric = 21 and (r -> 'lsx' ->> 'qty')::numeric = 7, 'L chép đúng BOM: ' || (r -> 'items')::text;
  raise notice 'ĐẠT 9: hạng mục có SL / hạn / BOM / đợt riêng; %% theo giờ công; trễ theo hạng mục; kéo Gantt theo hạng mục; M → L';
end $$;

-- 10. (0042) Vượt SL đơn hàng: không chặn, bắt lý do, TP kế hoạch duyệt; chỉ lệnh L trừ
do $$ declare c1 text; c2 text; cm text; cus bigint; po_ bigint; a bigint; b bigint; base jsonb; x jsonb; r jsonb; ch jsonb; l jsonb; begin
  perform pg_temp.vai('QTV');
  perform public.qtv_duyet_put(false);
  select id into cus from public.customer where code = 'TEST-KH-M5';
  insert into public.po (customer_id, po_no, po_date, plant, value_usd) values (cus, 'TEST-M5-VUOT', current_date, 'THCK', 1) returning id into po_;
  insert into public.po_line (po_id, seq, name, qty, unit, due, price_usd) values (po_, 1, 'HM A', 10, 'cái', current_date + 60, 1) returning id into a;
  insert into public.po_line (po_id, seq, name, qty, unit, due, price_usd) values (po_, 2, 'HM B', 10, 'cái', current_date + 60, 1) returning id into b;
  perform pg_temp.vai('99990041');
  base := jsonb_build_object('src', 'PO', 'plant', 'THCK', 'line', 'SMRM', 'kind', 'L', 'start_date', pg_temp.d(1));
  c1 := public.lsx_tao(base || jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line_id', a, 'qty', 5), jsonb_build_object('line_id', b, 'qty', 8)))) ->> 'code';
  -- lệnh mẫu không trừ vào đơn hàng
  cm := public.lsx_tao(base || jsonb_build_object('kind', 'M', 'lines', jsonb_build_array(jsonb_build_object('line_id', b, 'qty', 9)))) ->> 'code';
  l := jsonb_build_array(jsonb_build_object('line_id', a, 'qty', 5), jsonb_build_object('line_id', b, 'qty', 4));
  perform pg_temp.phai_loi(format('select public.lsx_tao(%L)', base || jsonb_build_object('lines', l)), 'lý do và ghi chú', 'thiếu lý do');
  perform pg_temp.phai_loi(format('select public.lsx_tao(%L)', base || jsonb_build_object('lines', l, 'vuot_ly_do', 'DU_PHONG')), 'lý do và ghi chú', 'thiếu ghi chú');
  c2 := public.lsx_tao(base || jsonb_build_object('lines', l, 'vuot_ly_do', 'HAO_HUT', 'vuot_ghi_chu', 'bù phế phẩm')) ->> 'code';
  x := pg_temp.row(c2);
  assert (x -> 'hm' -> 0 ->> 'vuot')::numeric = 0 and (x -> 'hm' -> 1 ->> 'vuot')::numeric = 2 and (x -> 'hm' -> 1 ->> 'tong_l')::numeric = 12, 'LSX sau vượt 2: ' || (x -> 'hm')::text;
  assert (pg_temp.row(c1) -> 'hm' -> 1 ->> 'vuot')::numeric = 0, 'LSX trước không bị gắn cờ';
  ch := (select e -> 'lines' -> 1 -> 'sl' from jsonb_array_elements(public.lsx_po_chon('THCK')) e where e ->> 'po_no' = 'TEST-M5-VUOT');
  assert (ch ->> 'da')::numeric = 12 and (ch ->> 'mau')::numeric = 9 and jsonb_array_length(ch -> 'ds') = 3, 'đã lập / mẫu: ' || ch::text;
  perform public.lsx_trinh(c1);
  perform public.lsx_trinh(c2);
  perform pg_temp.phai_loi(format('select public.lsx_duyet(%L, true)', c2), 'Chỉ TP kế hoạch', 'người lập không tự duyệt phần vượt');
  perform pg_temp.vai('99990042');
  perform public.lsx_duyet(c1, true);
  perform public.lsx_duyet(c2, true);
  assert pg_temp.row(c2) ->> 'duyet' = 'PHAT_HANH', 'TP kế hoạch duyệt thì phát hành';

  -- LSX đã phát hành: tăng làm vượt → chờ duyệt lại; không duyệt → trả SL cũ
  perform pg_temp.vai('QTV');
  perform pg_temp.phai_loi(format('select public.lsx_lines_set(%L, %L)', c1, jsonb_build_array(jsonb_build_object('line_id', a, 'qty', 9), jsonb_build_object('line_id', b, 'qty', 8))),
    'phải làm ở trang LSX', 'trang PO không tăng vượt LSX đã phát hành');
  perform pg_temp.phai_loi(format('select public.lsx_ke_hoach_put(%L, %L)', c1, jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line_id', a, 'qty', 4)))),
    'giảm số lượng', 'giảm SL LSX đã phát hành');
  perform pg_temp.phai_loi(format('select public.lsx_ke_hoach_put(%L, %L)', c1, jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line_id', a, 'qty', 9)))),
    'lý do và ghi chú', 'tăng vượt thiếu lý do');
  r := public.lsx_ke_hoach_put(c1, jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line_id', a, 'qty', 9)), 'vuot_ly_do', 'CHO_PO', 'vuot_ghi_chu', 'khách báo tăng'));
  x := pg_temp.row(c1);
  assert (r ->> 'cho_duyet')::boolean and x ->> 'duyet' = 'CHO_DUYET' and (x -> 'hm' -> 0 ->> 'vuot')::numeric = 4 and (x ->> 'duyet_lai')::boolean, 'về chờ duyệt: ' || x::text;
  assert (x -> 'hm' -> 1 ->> 'vuot')::numeric = 0 and (pg_temp.row(c2) -> 'hm' -> 1 ->> 'vuot')::numeric = 2, 'tăng hạng mục 1 không chuyển cờ vượt của hạng mục 2';
  perform public.qtv_duyet_put(true);
  perform public.lsx_duyet(c1, false, 'chưa có PO bổ sung');
  x := pg_temp.row(c1);
  assert x ->> 'duyet' = 'PHAT_HANH' and (x -> 'hm' -> 0 ->> 'qty')::numeric = 5 and (x -> 'hm' -> 0 ->> 'vuot')::numeric = 0 and x -> 'vuot_ly_do' = 'null'::jsonb, 'khôi phục SL cũ: ' || x::text;
  -- tăng trong phạm vi đơn hàng thì vẫn phát hành
  r := public.lsx_ke_hoach_put(c1, jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line_id', a, 'qty', 5))));
  assert not (r ->> 'cho_duyet')::boolean, 'không vượt thì không phải duyệt lại';
  -- chốt ở máy chủ: không phát hành LSX vượt khi thiếu lý do
  update public.lsx_plan set duyet = 'NHAP', vuot_ly_do = null where code = c2;
  perform pg_temp.phai_loi(format($q$update public.lsx_plan set duyet = 'PHAT_HANH' where code = %L$q$, c2), 'lý do và ghi chú', 'trigger chặn phát hành');
  -- LSX dừng vẫn tính, LSX hủy trả lại SL
  update public.lsx_plan set status = 'TAM_DUNG' where code = c1;
  assert (public.lsx_line_sl(b) ->> 'da')::numeric = 12, 'đang dừng vẫn tính';
  update public.lsx_plan set status = 'HUY' where code = c1;
  assert (public.lsx_line_sl(b) ->> 'da')::numeric = 4 and (pg_temp.row(c2) -> 'hm' -> 1 ->> 'vuot')::numeric = 0, 'hủy thì trả lại SL';
  raise notice 'ĐẠT 10: vượt SL ĐH phải có lý do và TP kế hoạch duyệt; chỉ L trừ; dừng vẫn tính, hủy trả lại; không duyệt thì khôi phục';
end $$;

-- 11. Danh sách theo trang, tổng quan, Gantt (0044) và bảng tính sẵn tiến độ
do $$ declare ds jsonb; tq jsonb; g jsonb; x record; c text; it uuid; n int; t1 numeric; t2 numeric; t3 numeric; begin
  perform pg_temp.vai('QTV');
  ds := public.lsx_ds('{"co": 2}');
  select count(*) into n from public.lsx_plan where plant = any(public.nm_duoc());
  assert (ds ->> 'tong')::int = n and jsonb_array_length(ds -> 'lsx') = 2, 'trang 2 dòng, tổng đủ: ' || (ds ->> 'tong');
  assert public.lsx_ds('{"co": 2, "trang": 1}') -> 'lsx' -> 0 ->> 'code' <> ds -> 'lsx' -> 0 ->> 'code', 'trang 2 khác trang 1';
  -- dòng của lsx_ds đúng bằng lsx_row; thẻ đếm khớp lọc
  c := ds -> 'lsx' -> 0 ->> 'code';
  assert ds -> 'lsx' -> 0 = (select public.lsx_row(z) from public.lsx_plan z where z.code = c), 'dòng danh sách = lsx_row';
  tq := public.lsx_tq();
  for x in select key, value from jsonb_each(ds -> 'dem') loop
    assert (x.value ->> 'chay')::int = (public.lsx_ds(jsonb_build_object('nm', x.key, 'tt', 'CHAY')) ->> 'tong')::int, 'thẻ đang chạy ' || x.key;
    assert (x.value ->> 'tre')::int = (public.lsx_ds(jsonb_build_object('nm', x.key, 'cb', '1')) ->> 'tong')::int, 'thẻ trễ ' || x.key;
    assert (tq -> 'plants' -> x.key ->> 'chay') = (x.value ->> 'chay') and (tq -> 'plants' -> x.key ->> 'tre') = (x.value ->> 'tre'), 'tổng quan khớp danh sách ' || x.key;
  end loop;
  assert (public.lsx_ds(jsonb_build_object('q', lower(c))) ->> 'tong')::int >= 1 and (public.lsx_ds('{"q": "khongcogi_%"}') ->> 'tong')::int = 0, 'tìm kiếm';
  g := public.lsx_gantt('{"co": 1}');
  assert jsonb_array_length(g -> 'lsx') = 1 and (g ->> 'tong')::int > 1, 'Gantt theo trang';

  -- bảng tính sẵn: đổi tiến độ thì % đổi ngay cả trước khi làm mới, làm mới xong vẫn thế
  select k.lsx_code into c from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code where z.duyet = 'PHAT_HANH' and z.status = 'DANG_CHAY' limit 1;
  insert into public.items (lsx, po_line_id, item_no, part_code, part_name, qty_required, qty_per_product, steps)
  select c, k.line_id, '99.1', 'THU-TINH-SAN', 'Chi tiết thử', 5, 1, '["Cắt Laser THCK","Chấn THCK"]'::jsonb
    from public.lsx_po_line k where k.lsx_code = c limit 1 returning id into it;
  perform public.lsx_cd_lam_moi();
  select coalesce(sum(q), 0) into t1 from public.lsx_cd_nhieu(array[c]);
  insert into public.item_stage_summary (item_id, stage, visit, k, qty)
  select it, s.stage, s.visit, s.k, 1 from public.items i cross join lateral public.v8_steps(i.steps) s where i.id = it and s.k = 0
  on conflict (item_id, stage, visit) do update set qty = item_stage_summary.qty + 1;
  assert exists (select 1 from public.lsx_cd_ban where lsx = c), 'đổi tiến độ phải đánh dấu LSX';
  select coalesce(sum(q), 0) into t2 from public.lsx_cd_nhieu(array[c]);
  perform public.lsx_cd_lam_moi();
  select coalesce(sum(q), 0) into t3 from public.lsx_cd_dem where lsx_code = c;
  assert t2 = t3 and t2 = (select coalesce(sum(q), 0) from public.lsx_cd_song(array[c]))
     and not exists (select 1 from public.lsx_cd_ban where lsx = c), format('tính sẵn khớp tính trực tiếp: %s / %s', t2, t3);
  assert t2 = t1 + 1, format('SL đã làm phải tăng 1: %s → %s', t1, t2);
  raise notice 'ĐẠT 11: danh sách / tổng quan / Gantt theo trang khớp nhau; bảng tính sẵn không hiện số cũ';
end $$;

rollback;
