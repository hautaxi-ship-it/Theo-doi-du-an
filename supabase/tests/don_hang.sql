-- =====================================================================
-- Kiểm thử Quản trị đơn hàng (0032). CHỈ chạy trên Supabase thử nghiệm.
-- Cả file nằm trong MỘT giao dịch và kết thúc bằng ROLLBACK: không để lại dữ liệu.
-- Chạy: node scripts/chay-sql.mjs --chi supabase/tests/don_hang.sql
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

-- Tài khoản thử: 99990011 CV kế hoạch đơn hàng (có po.gia) · 12 NV cung ứng (lập) · 13 TB cung ứng (kiểm tra) · 14 TP KH TBCD · 15 nhân viên thường
do $$ declare x record; begin
  perform pg_temp.vai('QTV');
  for x in select * from (values ('99990011', 'khdh'), ('99990012', 'cu'), ('99990013', 'tbcu'), ('99990014', 'ql'), ('99990015', 'nv')) v(ms, cv) loop
    perform public.nv_create(jsonb_build_object('msnv', x.ms, 'full_name', 'Thử ' || x.ms, 'plant', 'TBCD', 'cv', x.cv));
  end loop;
  update public.profiles set must_change_pw = false where email like '999900%@nhanvien.vn';
  update public.profiles set io_title = 'TP_KH', plant = 'TBCD' where email = '99990014@nhanvien.vn';
  -- các nhóm 1–11 dùng cả NMK, THCK: cấp phạm vi đủ 3 nhà máy (giới hạn theo nhà máy kiểm ở nhóm 12)
  update public.profiles set xem_nm = array['THCK','NMK','TBCD'] where email like '999900%@nhanvien.vn';
end $$;

-- 0. Cây khách hàng khởi tạo + cây nhánh riêng để kiểm cộng theo cấp
do $$ declare g bigint; a bigint; b bigint; k bigint; begin
  perform pg_temp.vai('QTV');
  assert (select count(*) from public.customer_node where name in ('Thị trường Úc', 'Miền Trung', 'THACO AUTO', 'THACO ID')) = 4, 'cây khởi tạo đủ nhóm';
  assert not exists (select 1 from public.customer_node where name in ('Thaco Tải', 'THISO', 'Thaco Nhíp', 'THADICO')), 'khách không còn là nhánh';
  assert (select count(*) from public.customer where name in ('Thaco Tải', 'THISO', 'Thaco Nhíp', 'THADICO') and not is_demo and not is_node) = 4, 'đã thành khách, không trùng';
  g := (public.kh_node_save('{"name":"TEST-GỐC"}') ->> 'id')::bigint;
  a := (public.kh_node_save(jsonb_build_object('name', 'TEST-A', 'parent_id', g)) ->> 'id')::bigint;
  b := (public.kh_node_save(jsonb_build_object('name', 'TEST-B', 'parent_id', a)) ->> 'id')::bigint;
  perform set_config('test.g', g::text, true); perform set_config('test.a', a::text, true); perform set_config('test.b', b::text, true);
  perform pg_temp.phai_loi(format('select public.kh_node_save(%L)', jsonb_build_object('id', g, 'name', 'x', 'parent_id', b)), 'bên trong chính nó', 'vòng lặp cây');
  perform pg_temp.vai('99990011');
  perform pg_temp.phai_loi($q$select public.kh_node_save('{"name":"x"}')$q$, 'quản trị', 'chỉ quản trị viên sửa cây');
  k := (public.kh_save(jsonb_build_object('node_id', a, 'code', 'test-k1', 'name', 'Khách A')) ->> 'id')::bigint;
  perform set_config('test.k1', k::text, true);
  k := (public.kh_save(jsonb_build_object('node_id', b, 'code', 'TEST-K2', 'name', 'Khách B')) ->> 'id')::bigint;
  perform set_config('test.k2', k::text, true);
  perform pg_temp.phai_loi(format('select public.kh_save(%L)', jsonb_build_object('node_id', b, 'code', 'TEST-K1', 'name', 'x')), 'đã có', 'trùng mã khách');
  assert (public.kh_attrs((select id from public.customer_node where name = 'Thị trường Mỹ')) ->> 'xk')::boolean, 'xuất khẩu suy từ cây';
  assert public.kh_attrs((select node_id from public.customer where name = 'Thaco Bus')) ->> 'tap_doan' = 'THACO AUTO', 'tập đoàn suy từ cây';
  raise notice 'ĐẠT 0: cây khách hàng, mã khách, thuộc tính suy từ cây';
end $$;

-- 1. PO: nhập, số trùng trong cùng khách bị chặn
do $$ declare p1 bigint; p2 bigint; ln jsonb; begin
  perform pg_temp.vai('99990011');
  ln := jsonb_build_array(jsonb_build_object('name', 'Rơ moóc', 'qty', '10', 'unit', 'xe', 'price_usd', '987654', 'due', pg_temp.d(40)),
                          jsonb_build_object('name', 'Chốt kéo', 'qty', '20', 'unit', 'cái', 'price_vnd', '5555555', 'due', pg_temp.d(60)));
  p1 := (public.po_save(jsonb_build_object('customer_id', current_setting('test.k1'), 'po_no', 'TEST-PO-1', 'po_date', pg_temp.d(-10), 'plant', 'TBCD', 'lines', ln)) ->> 'id')::bigint;
  perform pg_temp.phai_loi(format('select public.po_save(%L)', jsonb_build_object('customer_id', current_setting('test.k1'), 'po_no', ' test-po-1 ',
     'po_date', pg_temp.d(0), 'plant', 'TBCD', 'lines', ln)), 'đã có của khách hàng này', 'trùng số PO cùng khách');
  p2 := (public.po_save(jsonb_build_object('customer_id', current_setting('test.k2'), 'po_no', 'TEST-PO-1', 'po_date', pg_temp.d(-30), 'plant', 'TBCD',
     'lines', jsonb_build_array(jsonb_build_object('name', 'Thùng', 'qty', '4', 'unit', 'cái', 'price_usd', '100', 'due', pg_temp.d(-2))))) ->> 'id')::bigint;
  perform set_config('test.p1', p1::text, true); perform set_config('test.p2', p2::text, true);
  assert public.po_get(p2) ->> 'delay' = 'TRE', 'PO quá hạn đợt giao → trễ';
  assert public.po_get(p1) ->> 'status' = 'TIEP_NHAN', 'PO mới → tiếp nhận';
  assert (public.po_get(p1) ->> 'value_usd')::numeric = 9876540 and (public.po_get(p1) ->> 'value_vnd')::numeric = 111111100, 'tổng tiền tách theo loại tiền';
  assert jsonb_array_length(public.po_get(p1) -> 'batches') = 2, 'không chia đợt → theo hạn hạng mục';
  -- chưa có LSX, chưa giao: tiến độ 0% và còn ít ngày thì phải cảnh báo nguy cơ
  assert (public.po_get(p1) ->> 'pct')::numeric = 0 and (public.po_get(p1) -> 'lines' -> 0 ->> 'prod')::numeric = 0, 'PO chưa có LSX → 0%';
  p2 := (public.po_save(jsonb_build_object('customer_id', current_setting('test.k2'), 'po_no', 'TEST-PO-GAP', 'po_date', pg_temp.d(-30), 'plant', 'TBCD',
     'lines', jsonb_build_array(jsonb_build_object('name', 'Gấp', 'qty', '1', 'unit', 'cái', 'due', pg_temp.d(3))))) ->> 'id')::bigint;
  assert public.po_get(p2) ->> 'delay' = 'NGUY_CO', 'còn 3 ngày, 0% → nguy cơ trễ';
  delete from public.po where id = p2;
  raise notice 'ĐẠT 1: PO, chặn số PO trùng trong cùng khách (khách khác được), cảnh báo trễ';
end $$;

-- 2. Không có po.gia: không thấy tiền ở bất kỳ hàm nào; không đọc thẳng được bảng / hàm nội bộ
do $$ declare t text; p1 bigint := current_setting('test.p1')::bigint; begin
  perform pg_temp.vai('99990012');
  t := public.po_get(p1)::text || public.po_list('{}')::text || public.kh_tree()::text || public.dh_tong_quan('{}')::text || public.bg_list()::text;
  assert t !~ '987654|5555555|9876540|111111100', 'không lộ số tiền';
  assert (public.po_get(p1) ->> 'value_usd') is null and (public.po_get(p1) -> 'lines' -> 0 ->> 'price_usd') is null and not (public.po_get(p1) ->> 'can_gia')::boolean, 'giá = null';
  perform pg_temp.phai_loi(format('select public.po_save(%L)', jsonb_build_object('id', p1)), 'quyền', 'NV cung ứng không sửa PO');
  perform pg_temp.vai('99990015');
  perform pg_temp.phai_loi('select public.po_list()', 'quyền', 'nhân viên thường không xem đơn hàng');
  perform pg_temp.phai_loi(format('select public.po_get(%s)', p1), 'quyền', 'nhân viên thường không mở PO');
  raise notice 'ĐẠT 2a: không có po.gia thì hàm SQL không trả số tiền';
end $$;
set local role authenticated;
do $$ begin
  perform pg_temp.phai_loi('select price_usd from public.po_line', 'permission denied', 'không đọc thẳng po_line');
  perform pg_temp.phai_loi('select value_usd from public.po', 'permission denied', 'không đọc thẳng po');
  perform pg_temp.phai_loi('select money from public.dh_log', 'permission denied', 'không đọc thẳng nhật ký');
  perform pg_temp.phai_loi('select price_usd from public.quote_line', 'permission denied', 'không đọc thẳng báo giá');
  perform pg_temp.phai_loi('select public.po_row(null::public.po, true)', 'permission denied', 'không gọi hàm nội bộ po_row');
  perform pg_temp.phai_loi('select public.po_write(''{}'', true)', 'permission denied', 'không gọi hàm nội bộ po_write');
  raise notice 'ĐẠT 2b: trình duyệt không đọc thẳng bảng, không gọi được hàm nội bộ';
end $$;
reset role;
-- Người sửa PO nhưng không có po.gia: giá cũ giữ nguyên, giá gửi lên bị bỏ qua
do $$ declare p1 bigint := current_setting('test.p1')::bigint; j jsonb; begin
  update public.profiles set perms = jsonb_set(perms, '{r}', (perms -> 'r') || '["po.s"]') where email = '99990012@nhanvien.vn';
  perform pg_temp.vai('99990012');
  j := public.po_get(p1);
  perform public.po_save(j || jsonb_build_object('project', 'Đã sửa', 'value_usd', '1', 'batches', null,
     'lines', (select jsonb_agg(l || '{"price_usd":"1","price_vnd":"1"}') from jsonb_array_elements(j -> 'lines') l)));
  perform pg_temp.vai('99990011');
  assert (public.po_get(p1) ->> 'value_usd')::numeric = 9876540 and (public.po_get(p1) ->> 'value_vnd')::numeric = 111111100, 'giá giữ nguyên';
  update public.profiles set perms = jsonb_set(perms, '{r}', (perms -> 'r') - 'po.s') where email = '99990012@nhanvien.vn';
  raise notice 'ĐẠT 2c: người không có po.gia sửa PO không làm mất / đổi giá';
end $$;

-- 3. LSX ↔ hạng mục PO
do $$ declare p1 bigint := current_setting('test.p1')::bigint; l1 bigint; l2 bigint; other bigint; r jsonb; r2 jsonb; c text; j jsonb; begin
  select id into l1 from public.po_line where po_id = p1 and seq = 1;
  select id into l2 from public.po_line where po_id = p1 and seq = 2;
  select id into other from public.po_line where po_id = current_setting('test.p2')::bigint;
  perform pg_temp.vai('QTV');
  perform pg_temp.phai_loi($q$select public.lsx_create('{"plant":"TBCD","line":"SMRM","kind":"L","po":"TEST-PO-1"}')$q$, 'chọn PO đã nhập', 'LSX nguồn PO phải chọn hạng mục');
  perform pg_temp.phai_loi(format('select public.lsx_create(%L)', jsonb_build_object('plant', 'TBCD', 'line', 'SMRM', 'kind', 'L',
     'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 1), jsonb_build_object('line_id', other, 'qty', 1)))), 'đúng một PO', 'hạng mục 2 PO');
  r := public.lsx_create(jsonb_build_object('plant', 'TBCD', 'line', 'SMRM', 'kind', 'L',
     'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 6), jsonb_build_object('line_id', l2, 'qty', 20))));
  c := r ->> 'code';
  assert jsonb_array_length(r -> 'warnings') = 0 and (select po_id from public.lsx_plan where code = c) = p1, 'LSX nối PO';
  perform pg_temp.phai_loi(format('select public.lsx_lines_set(%L, %L)', c, jsonb_build_array(jsonb_build_object('line_id', other, 'qty', 1))), 'thuộc PO khác', 'LSX không nhận hạng mục PO khác');
  perform pg_temp.phai_loi(format('insert into public.lsx_po_line values (%L, %s, 1)', c, other), 'cùng một PO', 'trigger chặn ghi thẳng');
  perform pg_temp.phai_loi(format('select public.lsx_create(%L)', jsonb_build_object('plant', 'TBCD', 'line', 'SMRM', 'kind', 'L', 'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 5)))), 'vượt số lượng còn lại', 'chặn phân bổ vượt (0039)');
  r2 := public.lsx_create(jsonb_build_object('plant', 'TBCD', 'line', 'SMRM', 'kind', 'L', 'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 4))));
  assert public.po_get(p1) ->> 'status' = 'CHUAN_BI', 'có LSX chưa quét → chuẩn bị';
  j := public.po_get(p1);
  perform pg_temp.phai_loi(format('select public.po_save(%L)', j || jsonb_build_object('batches', null,
     'lines', (select jsonb_agg(case when l ->> 'seq' = '1' then l || '{"qty":"3"}' else l end) from jsonb_array_elements(j -> 'lines') l))), 'Dừng / hủy LSX', 'giảm SL khi đã có LSX');
  perform pg_temp.phai_loi(format($q$select public.po_set_status(%s, 'HUY', 'thử')$q$, p1), 'Dừng / hủy LSX', 'hủy PO khi đã có LSX');
  -- đổi hạn: báo người phụ trách LSX, ghi nhật ký
  perform public.po_save(j || jsonb_build_object('batches', null,
     'lines', (select jsonb_agg(case when l ->> 'seq' = '1' then l || jsonb_build_object('due', pg_temp.d(45)) else l end) from jsonb_array_elements(j -> 'lines') l)));
  assert jsonb_array_length(public.dh_notices()) >= 1, 'người phụ trách LSX nhận thông báo đổi hạn';
  assert exists (select 1 from public.dh_log where ent = 'po' and ent_id = p1 and action = 'Sửa PO' and detail like '%Hạn %'), 'nhật ký đổi hạn';
  raise notice 'ĐẠT 3: LSX chỉ nối hạng mục của một PO; chặn phân bổ vượt; giảm SL / hủy phải qua LSX; đổi hạn có thông báo';
end $$;

-- 4. BBGH giao khách
do $$ declare p1 bigint := current_setting('test.p1')::bigint; l1 bigint; d1 bigint; n bigint; base jsonb; begin
  select id into l1 from public.po_line where po_id = p1 and seq = 1;
  select dl.delivery_id into d1 from public.po_delivery_line dl where dl.line_id = l1;
  base := jsonb_build_object('delivery_id', d1, 'doc_no', 'TEST-BB-1', 'deliver_date', pg_temp.d(0));
  -- người lập được cấp thêm quyền kiểm tra / duyệt + là TP KH: vẫn không tự kiểm tra / duyệt
  update public.profiles set perms = jsonb_set(perms, '{r}', (perms -> 'r') || '["bbgh.kt","bbgh.duyet"]') where email = '99990012@nhanvien.vn';
  perform pg_temp.vai('99990012');
  perform pg_temp.phai_loi(format('select public.bbgh_save(%L)', base || jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 11)))), 'vượt số còn lại', 'giao vượt PO');
  n := (public.bbgh_save(base || jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 7)))) ->> 'id')::bigint;
  perform pg_temp.phai_loi(format('select public.bbgh_save(%L)', base || jsonb_build_object('doc_no', 'TEST-BB-2',
     'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 4)))), 'vượt số còn lại', 'BBGH chờ duyệt vẫn giữ chỗ');
  assert (public.po_get(p1) -> 'lines' -> 0 ->> 'delivered')::numeric = 0 and public.po_get(p1) ->> 'status' = 'CHUAN_BI', 'chưa duyệt không tính đã giao';
  perform pg_temp.phai_loi(format($q$select public.bbgh_step(%s, 'KT', true)$q$, n), 'tự kiểm tra', 'người lập tự kiểm tra');
  perform pg_temp.vai('99990014');
  perform pg_temp.phai_loi(format($q$select public.bbgh_step(%s, 'DUYET', true)$q$, n), 'phải kiểm tra trước', 'duyệt trước khi kiểm tra');
  perform pg_temp.phai_loi(format($q$select public.bbgh_step(%s, 'KT', true)$q$, n), 'không được kiểm tra', 'TP KH không kiểm tra');
  perform pg_temp.vai('99990013');
  perform pg_temp.phai_loi(format($q$select public.bbgh_step(%s, 'KT', false, '')$q$, n), 'lý do', 'từ chối phải có lý do');
  perform public.bbgh_step(n, 'KT', false, 'Sai số lượng');
  assert (select status from public.bb_note where id = n) = 'TRA_LAI', 'trả về người lập';
  perform pg_temp.vai('99990012');
  perform public.bbgh_save(base || jsonb_build_object('id', n, 'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 6))));
  perform pg_temp.vai('99990013');
  perform public.bbgh_step(n, 'KT', true);
  perform pg_temp.phai_loi(format($q$select public.bbgh_step(%s, 'DUYET', true)$q$, n), 'được duyệt', 'TB cung ứng không duyệt');
  update public.profiles set io_title = 'TP_KH' where email = '99990012@nhanvien.vn';
  perform pg_temp.vai('99990012');
  perform pg_temp.phai_loi(format($q$select public.bbgh_step(%s, 'DUYET', true)$q$, n), 'tự kiểm tra', 'người lập tự duyệt');
  perform pg_temp.vai('QTV');
  perform pg_temp.phai_loi(format($q$select public.bbgh_step(%s, 'DUYET', true)$q$, n), 'được duyệt', 'quản trị viên không được miễn');
  assert (select sum(public.bb_done(id)) from public.po_line where po_id = p1) = 0, 'đã kiểm tra vẫn chưa tính';
  perform pg_temp.vai('99990014');
  perform public.bbgh_step(n, 'DUYET', true);
  assert (public.po_get(p1) -> 'lines' -> 0 ->> 'delivered')::numeric = 6 and public.po_get(p1) ->> 'status' = 'GIAO_HANG', 'duyệt xong mới tính đã giao';
  perform pg_temp.vai('99990012');
  perform pg_temp.phai_loi(format('select public.bbgh_save(%L)', base || jsonb_build_object('id', n, 'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 1)))), 'không sửa được', 'duyệt xong khóa');
  perform pg_temp.phai_loi(format('select public.bbgh_cancel(%s)', n), 'khóa', 'duyệt xong không hủy');
  update public.profiles set io_title = null, perms = jsonb_set(perms, '{r}', (perms -> 'r') - 'bbgh.kt' - 'bbgh.duyet') where email = '99990012@nhanvien.vn';
  perform set_config('test.n', n::text, true);
  raise notice 'ĐẠT 4: BBGH 3 bước; chưa duyệt không tính đã giao; không vượt; người lập không tự kiểm tra / duyệt; duyệt xong khóa';
end $$;

-- 5. Hồ sơ đính kèm: quyền theo quyền xem PO (RLS của Storage)
insert into storage.objects (bucket_id, name) values ('dh', 'po/' || current_setting('test.p1') || '/test-0000-0001.pdf');
do $$ begin perform pg_temp.vai('99990015'); end $$;
set local role authenticated;
do $$ begin assert (select count(*) from storage.objects where bucket_id = 'dh') = 0, 'không có quyền xem PO thì không thấy tệp'; end $$;
reset role;
do $$ begin perform pg_temp.vai('99990012'); end $$;
set local role authenticated;
do $$ begin assert (select count(*) from storage.objects where bucket_id = 'dh' and name like '%test-0000-0001.pdf') = 1, 'có quyền xem PO thì thấy tệp'; end $$;
reset role;
do $$ declare p1 bigint := current_setting('test.p1')::bigint; begin
  assert not (select public from storage.buckets where id = 'dh') and (select file_size_limit from storage.buckets where id = 'dh') = 10485760, 'bucket riêng tư, 10 MB';
  assert not public.dh_obj_write(format('po/%s/abcdefgh12.pdf', p1)), 'NV cung ứng không tải lên PO';
  perform pg_temp.vai('99990011');
  assert public.dh_obj_write(format('po/%s/abcdefgh12.pdf', p1)) and not public.dh_obj_write(format('po/%s/abcdefgh12.exe', p1))
     and not public.dh_obj_write('po/999999999/abcdefgh12.pdf') and not public.dh_obj_write(format('bb/%s/abcdefgh12.pdf', current_setting('test.n'))), 'kiểu tệp, PO thật, BBGH đã khóa';
  perform public.dh_file_add(jsonb_build_object('ent', 'po', 'ent_id', p1, 'kind', 'LINK', 'url', 'https://example.com/a', 'name', 'Link'));
  perform pg_temp.phai_loi(format('select public.dh_file_add(%L)', jsonb_build_object('ent', 'po', 'ent_id', p1, 'kind', 'LINK', 'url', 'javascript:alert(1)')), 'http', 'chặn link lạ');
  raise notice 'ĐẠT 5: hồ sơ đính kèm riêng tư theo quyền xem PO; link chỉ http/https';
end $$;

-- 6. Cộng theo từng cấp cây khách hàng
do $$ declare t jsonb; g jsonb; a jsonb; b jsonb; begin
  perform pg_temp.vai('99990011');
  t := public.kh_tree() -> 'nodes';
  select x into g from jsonb_array_elements(t) x where x ->> 'id' = current_setting('test.g');
  select x into a from jsonb_array_elements(t) x where x ->> 'id' = current_setting('test.a');
  select x into b from jsonb_array_elements(t) x where x ->> 'id' = current_setting('test.b');
  assert (b ->> 'n_po')::int = 1 and (b ->> 'usd')::numeric = 400 and (b ->> 'n_late')::int = 1, 'cấp lá';
  assert (a ->> 'n_po')::int = 2 and (a ->> 'usd')::numeric = 9876940 and (a ->> 'vnd')::numeric = 111111100, 'cấp giữa = của nó + con';
  assert (g ->> 'n_po')::int = 2 and g ->> 'usd' = a ->> 'usd', 'cấp gốc';
  assert jsonb_array_length(public.po_list(jsonb_build_object('node_id', current_setting('test.g'))) -> 'rows') = 2
     and jsonb_array_length(public.po_list(jsonb_build_object('node_id', current_setting('test.b'))) -> 'rows') = 1, 'lọc theo nhánh';
  raise notice 'ĐẠT 6: báo cáo cộng đúng theo từng cấp cây, tách USD / VNĐ';
end $$;

-- 7. Nhập Excel: dòng đúng và dòng sai
do $$ declare rows_ jsonb; r jsonb; n0 int; base jsonb; begin
  perform pg_temp.vai('99990011');
  base := jsonb_build_object('customer_code', 'TEST-K1', 'po_date', '01/12/2026', 'plant', 'tbcd', 'unit', 'cái');
  rows_ := jsonb_build_array(
    base || '{"r":2,"po_no":"TEST-X1","line_no":"1","name":"A","qty":"10","price_usd":"5","batch_no":"1","due":"15/02/2027","batch_qty":"4"}',
    base || '{"r":3,"po_no":"TEST-X1","line_no":"1","name":"A","qty":"10","price_usd":"5","batch_no":"2","due":"15/03/2027","batch_qty":"6"}',
    base || '{"r":4,"po_no":"TEST-X1","line_no":"2","name":"B","qty":"3","due":"2027-03-15"}',
    base || '{"r":5,"po_no":"TEST-PO-1","line_no":"1","name":"Trùng","qty":"1","due":"15/02/2027"}',
    base || '{"r":6,"po_no":"TEST-X2","customer_code":"KHONG-CO","line_no":"1","name":"C","qty":"1","due":"15/02/2027"}',
    base || '{"r":7,"po_no":"TEST-X3","line_no":"1","name":"D","qty":"abc","due":"15/02/2027"}',
    base || '{"r":8,"po_no":"TEST-X4","line_no":"1","name":"E","qty":"1","due":"31/02/2027"}',
    base || '{"r":9,"po_no":"TEST-X5","line_no":"1","name":"","qty":"1","due":"15/02/2027"}');
  n0 := (select count(*) from public.po);
  r := public.po_import(rows_, true, false);
  assert (r ->> 'ok')::int = 3 and (select count(*) from jsonb_object_keys(r -> 'errors')) = 5 and (select count(*) from public.po) = n0, 'xem trước: 3 đúng, 5 sai, chưa lưu';
  r := public.po_import(rows_, false, false);
  assert (r ->> 'saved_rows')::int = 0 and (select count(*) from public.po) = n0, 'còn lỗi mà không bỏ qua thì không lưu';
  r := public.po_import(rows_, false, true);
  assert (r ->> 'saved_rows')::int = 3 and (r ->> 'saved_po')::int = 1 and (select count(*) from public.po) = n0 + 1, 'lưu đúng 3 dòng = 1 PO';
  assert (select count(*) from public.po_line l join public.po p on p.id = l.po_id where p.po_no = 'TEST-X1') = 2
     and (select count(*) from public.po_delivery d join public.po p on p.id = d.po_id where p.po_no = 'TEST-X1') = 3, '2 hạng mục, 3 đợt';
  assert exists (select 1 from public.dh_log where action = 'Nhập từ Excel' and by_id = auth.uid()), 'nhật ký người nhập';
  r := public.po_import(jsonb_build_array(rows_ -> 0, (rows_ -> 1) || '{"po_no":"TEST-X1","batch_qty":"5"}'), true, false);
  assert (r ->> 'ok')::int = 0, 'số PO đã lưu thì báo trùng';
  raise notice 'ĐẠT 7: nhập Excel lưu đúng số dòng, báo lỗi từng dòng';
end $$;

-- 8. Báo giá → PO
do $$ declare q bigint; p bigint; begin
  perform pg_temp.vai('99990011');
  update public.app_settings set value = value || '{"bao_gia": false}' where key = 'sub_modules';
  perform pg_temp.phai_loi(format('select public.bg_save(%L)', jsonb_build_object('quote_no', 'TEST-BG-0', 'customer_id', current_setting('test.k2'), 'quote_date', pg_temp.d(0), 'plant', 'NMK',
        'lines', jsonb_build_array(jsonb_build_object('name', 'x', 'qty', '1', 'unit', 'bộ')))), 'tạm chưa dùng', 'báo giá tắt thì không ghi được');
  perform pg_temp.phai_loi($q$select public.sub_module_put('bao_gia', true)$q$, 'quản trị', 'chỉ quản trị viên bật báo giá');
  perform pg_temp.vai('QTV');
  perform public.sub_module_put('bao_gia', true);
  perform pg_temp.vai('99990011');
  q := (public.bg_save(jsonb_build_object('quote_no', 'TEST-BG-1', 'customer_id', current_setting('test.k2'), 'quote_date', pg_temp.d(0), 'plant', 'NMK',
        'lines', jsonb_build_array(jsonb_build_object('name', 'Khuôn', 'qty', '2', 'unit', 'bộ', 'price_vnd', '1000')))) ->> 'id')::bigint;
  perform pg_temp.phai_loi(format('select public.bg_convert(%s, %L)', q, '{"po_no":"TEST-BG-PO"}'), 'chấp nhận', 'chưa chấp nhận');
  perform public.bg_status(q, 'DA_GUI');
  perform public.bg_status(q, 'CHAP_NHAN');
  p := (public.bg_convert(q, jsonb_build_object('po_no', 'TEST-BG-PO', 'po_date', pg_temp.d(0), 'due', pg_temp.d(30))) ->> 'id')::bigint;
  assert (public.po_get(p) ->> 'value_vnd')::numeric = 2000, 'chép giá sang PO';
  perform pg_temp.phai_loi(format('select public.bg_convert(%s, %L)', q, '{}'), 'đã chuyển', 'không chuyển 2 lần');
  raise notice 'ĐẠT 8: báo giá → PO';
end $$;

-- 9. BBGH nháp + vận chuyển; người liên hệ; hồ sơ khách
do $$ declare p1 bigint := current_setting('test.p1')::bigint; l1 bigint; d1 bigint; n bigint; base jsonb; h jsonb; begin
  select id into l1 from public.po_line where po_id = p1 and seq = 1;
  select dl.delivery_id into d1 from public.po_delivery_line dl where dl.line_id = l1;
  perform pg_temp.vai('99990012');
  base := jsonb_build_object('delivery_id', d1, 'doc_no', 'TEST-BB-NHAP', 'deliver_date', pg_temp.d(0), 'truck_no', '51C-123.45',
          'driver', 'Tài xế', 'receiver', 'Người nhận', 'place', 'Kho khách', 'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 4)));
  n := (public.bbgh_save(base || '{"draft": true}') ->> 'id')::bigint;
  assert (select status from public.bb_note where id = n) = 'NHAP' and public.bb_noted(l1) = 6, 'nháp không giữ chỗ số lượng';
  assert public.bbgh_get(n) ->> 'truck_no' = '51C-123.45' and (public.bbgh_get(n) -> 'lines' -> 0 ->> 'before')::numeric = 6, 'vận chuyển, đã giao trước';
  perform pg_temp.vai('99990013');
  assert not exists (select 1 from jsonb_array_elements(public.bbgh_list()) x where (x ->> 'id')::bigint = n), 'người khác không thấy nháp';
  perform pg_temp.phai_loi(format($q$select public.bbgh_step(%s, 'KT', true)$q$, n), 'chờ kiểm tra', 'nháp chưa kiểm tra được');
  perform pg_temp.vai('99990012');
  perform public.bbgh_save(base || jsonb_build_object('id', n));
  assert (select status from public.bb_note where id = n) = 'CHO_KT' and public.bb_noted(l1) = 10, 'gửi kiểm tra thì giữ chỗ';
  perform public.bbgh_save(base || jsonb_build_object('id', n, 'draft', true));
  assert (select status from public.bb_note where id = n) = 'CHO_KT', 'đang chờ kiểm tra không quay về nháp';
  perform pg_temp.phai_loi(format('select public.kh_contacts_put(%s, %L)', current_setting('test.k1'), '[{"name":"A"}]'), 'quyền', 'NV cung ứng không sửa liên hệ');
  perform pg_temp.vai('99990011');
  perform public.kh_contacts_put(current_setting('test.k1')::bigint, '[{"name":"Chị Một","title":"Mua hàng","phone":"090"},{"name":"Anh Hai"}]');
  assert (select contact from public.customer where id = current_setting('test.k1')::bigint) = 'Chị Một'
     and (select count(*) from public.customer_contact where customer_id = current_setting('test.k1')::bigint) = 2, 'nhiều người liên hệ';
  h := public.kh_ho_so(current_setting('test.k1')::bigint);
  assert jsonb_array_length(h -> 'notes') >= 1 and h::text !~ '987654|9876540', 'hồ sơ khách không lộ tiền';
  perform pg_temp.vai('99990015');
  perform pg_temp.phai_loi(format('select public.kh_ho_so(%s)', current_setting('test.k1')), 'quyền', 'không có po.x không xem hồ sơ khách');
  raise notice 'ĐẠT 9: BBGH nháp + vận chuyển; người liên hệ; hồ sơ khách 360°';
end $$;

-- 11. Vòng đời 6 giai đoạn, chỉnh tay, NM phối hợp, quyền xem tiền, bất cập, trường mới (0035)
do $$ declare p bigint; l bigint; c text; it uuid; st text; j jsonb; n bigint; d bigint; me uuid; r jsonb; base jsonb;
  steps jsonb := '["Cắt Laser THCK","Kho NMK","Hàn KCT TBCD"]';
begin
  perform pg_temp.vai('99990011');
  me := auth.uid();
  p := (public.po_save(jsonb_build_object('customer_id', current_setting('test.k1'), 'po_no', 'TEST-VD', 'po_date', pg_temp.d(-5), 'plant', 'TBCD',
        'value_vnd', '987654321', 'sales_name', 'Người Chưa Có TK', 'directive', 'Làm gấp',
        'lines', jsonb_build_array(jsonb_build_object('name', 'SP', 'qty', '4', 'unit', 'cái', 'price_vnd', '1000', 'due', pg_temp.d(20))))) ->> 'id')::bigint;
  j := public.po_get(p);
  assert j ->> 'status' = 'TIEP_NHAN', 'chưa có LSX → tiếp nhận';
  assert j ->> 'received_date' = pg_temp.d(0) and j -> 'planner' ->> 'id' = me::text and j -> 'sales' ->> 'name' = 'Người Chưa Có TK'
     and j -> 'sales' ->> 'id' is null and j ->> 'due' = pg_temp.d(20) and j ->> 'contract_due' is null, 'mặc định: ngày nhận, CV kế hoạch là người nhập, hạn lấy theo hạng mục';
  perform pg_temp.phai_loi(format('select public.po_save(%L)', j || jsonb_build_object('batches', null, 'planner_user', (select id from public.profiles where email = '99990015@nhanvien.vn'))),
    'chức danh', 'CV kế hoạch sai chức danh');
  -- gắn lại tài khoản cho NV kinh doanh; không gửi trường thì giữ nguyên
  perform public.po_save((j - 'directive') || jsonb_build_object('batches', null, 'sales_user', (select id from public.profiles where email = '99990015@nhanvien.vn'), 'sales_name', ''));
  j := public.po_get(p);
  assert j -> 'sales' ->> 'msnv' = '99990015' and j ->> 'directive' = 'Làm gấp', 'gắn lại tài khoản, giữ trường không gửi';
  assert exists (select 1 from public.dh_log where ent = 'po' and ent_id = p and detail like '%NV kinh doanh:%'), 'nhật ký đổi người phụ trách';

  select id into l from public.po_line where po_id = p;
  perform pg_temp.vai('QTV');
  c := public.lsx_create(jsonb_build_object('plant', 'TBCD', 'line', 'SMRM', 'kind', 'L', 'lines', jsonb_build_array(jsonb_build_object('line_id', l, 'qty', 4)))) ->> 'code';
  update public.lsx_plan set duyet = 'PHAT_HANH' where code = c; -- từ 0040 LSX nháp không quét được
  assert public.po_get(p) ->> 'status' = 'CHUAN_BI', 'LSX chưa có chi tiết → chuẩn bị';
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, qty_per_product, steps, order_name)
  values (c, 'TEST-VD', '1', 'TEST-CT', 'Chi tiết thử', 4, 1, steps, 'thử') returning id into it;
  j := public.po_get(p);
  assert j ->> 'status' = 'CHUAN_BI' and j -> 'co_plants' = '["NMK","THCK"]'::jsonb, 'NM phối hợp suy từ công đoạn, không gồm đầu mối: ' || (j ->> 'co_plants');
  perform set_config('app.ho_skip', '', true);
  perform public.save_scans(jsonb_build_array(jsonb_build_object('item_id', it, 'stage', 'Cắt Laser THCK', 'visit', 1, 'qty', 2)));
  assert public.po_get(p) ->> 'status' = 'SAN_XUAT', 'đã quét → sản xuất';
  raise notice 'ĐẠT 11a: tiếp nhận → chuẩn bị → sản xuất; NM phối hợp; người phụ trách';

  -- chỉnh tay
  perform pg_temp.vai('99990015');
  perform pg_temp.phai_loi(format($q$select public.po_stage_set(%s, 'CHUAN_BI', 'x')$q$, p), 'quyền', 'không có po.s không chỉnh giai đoạn');
  perform pg_temp.vai('99990011');
  perform pg_temp.phai_loi(format($q$select public.po_stage_set(%s, 'CHUAN_BI', '  ')$q$, p), 'lý do', 'chỉnh tay phải có lý do');
  perform public.po_stage_set(p, 'CHUAN_BI', 'Chờ vật tư bổ sung');
  j := public.po_get(p);
  assert j ->> 'status' = 'CHUAN_BI' and j ->> 'stage_auto' = 'SAN_XUAT' and not (j ->> 'stage_suggest')::boolean, 'chỉnh tay, dữ liệu chưa đổi thì chưa gợi ý';
  assert exists (select 1 from public.dh_log where ent = 'po' and ent_id = p and action = 'Chỉnh tay giai đoạn' and detail like '%Chờ vật tư%' and by_id = me), 'nhật ký chỉnh tay';
  perform pg_temp.vai('QTV');
  foreach st in array array['Cắt Laser THCK', 'Kho NMK', 'Hàn KCT TBCD'] loop
    perform set_config('app.ho_skip', '', true);
    perform public.save_scans(jsonb_build_array(jsonb_build_object('item_id', it, 'stage', st, 'visit', 1,
      'qty', case when st = 'Cắt Laser THCK' then 2 else 4 end)));
  end loop;
  perform pg_temp.vai('99990011');
  j := public.po_get(p);
  assert j ->> 'status' = 'CHUAN_BI' and j ->> 'stage_auto' = 'NGHIEM_THU' and (j ->> 'stage_suggest')::boolean, 'dữ liệu đổi → gợi ý quay về tự tính: ' || (j ->> 'stage_auto');
  perform public.po_stage_set(p, null);
  assert public.po_get(p) ->> 'status' = 'NGHIEM_THU', 'xong công đoạn cuối, chưa có BBGH → nghiệm thu';
  raise notice 'ĐẠT 11b: chỉnh tay cần lý do, có nhật ký, gợi ý quay về; nghiệm thu';

  select id into d from public.po_delivery where po_id = p limit 1;
  insert into public.bb_note (doc_no, po_id, delivery_id, deliver_date, status, created_name) values ('TEST-VD-1', p, d, public.v8_today() - 1, 'DA_DUYET', 'thử') returning id into n;
  insert into public.bb_note_line (note_id, po_line_id, qty) values (n, l, 1);
  j := public.po_get(p);
  assert j ->> 'status' = 'GIAO_HANG' and j ->> 'done_date' is null, 'giao một phần → đang giao';
  insert into public.bb_note (doc_no, po_id, delivery_id, deliver_date, status, created_name) values ('TEST-VD-2', p, d, public.v8_today(), 'DA_DUYET', 'thử') returning id into n;
  insert into public.bb_note_line (note_id, po_line_id, qty) values (n, l, 3);
  j := public.po_get(p);
  assert j ->> 'status' = 'HOAN_THANH' and j ->> 'done_date' = pg_temp.d(0) and j -> 'stage_dates' ->> 'GIAO_HANG' = pg_temp.d(-1)
     and j -> 'stage_dates' ->> 'HOAN_THANH' = pg_temp.d(0) and j -> 'stage_dates' ? 'SAN_XUAT', 'giao đủ → hoàn thành, ngày giao thực tế, ngày vào giai đoạn';
  raise notice 'ĐẠT 11c: đang giao → hoàn thành, ngày giao thực tế';

  -- bất cập
  n := (public.po_risk_save(jsonb_build_object('po_id', p, 'content', 'Thiếu vật tư', 'level', 'CAO', 'owner_name', 'Anh Ba', 'due', pg_temp.d(3))) ->> 'id')::bigint;
  assert (public.po_get(p) ->> 'n_risk_open')::int = 1, 'đếm bất cập mở';
  perform public.po_risk_save(jsonb_build_object('id', n, 'content', 'Thiếu vật tư', 'status', 'XONG'));
  assert (public.po_get(p) ->> 'n_risk_open')::int = 0 and jsonb_array_length(public.po_get(p) -> 'risks') = 1, 'đã xong không tính là mở';
  -- quyền xem tiền: danh sách và chi tiết
  perform pg_temp.vai('99990012');
  j := public.po_get(p);
  r := public.po_list('{}');
  assert not (j ->> 'can_gia')::boolean and j ->> 'value_vnd' is null and j ->> 'input_vnd' is null and j -> 'lines' -> 0 ->> 'price_vnd' is null
     and not (r ->> 'can_gia')::boolean and j::text !~ '987654321' and r::text !~ '987654321', 'không có po.gia không thấy giá trị';
  perform pg_temp.phai_loi(format('select public.po_risk_save(%L)', jsonb_build_object('po_id', p, 'content', 'x')), 'quyền', 'không có po.t / po.s không ghi bất cập');
  raise notice 'ĐẠT 11d: bất cập; ẩn giá trị ở danh sách và chi tiết';

  -- nhập Excel trường mới
  perform pg_temp.vai('99990011');
  base := jsonb_build_object('customer_code', 'TEST-K1', 'po_date', '01/12/2026', 'plant', 'TBCD', 'unit', 'cái', 'line_no', '1', 'name', 'A', 'qty', '1', 'due', '15/02/2027');
  r := public.po_import(jsonb_build_array(base || '{"r":2,"po_no":"TEST-N1","received_date":"03/12/2026","contract_due":"28/02/2027","sales":"99990015","planner":"99990011","directive":"Chỉ đạo thử"}',
        base || '{"r":3,"po_no":"TEST-N2","sales":"Chị Tư"}', base || '{"r":4,"po_no":"TEST-N3","sales":"88887777"}', base || '{"r":5,"po_no":"TEST-N4","planner":"99990015"}'), false, true);
  assert (r ->> 'saved_po')::int = 2 and r -> 'errors' ? '4' and r -> 'errors' ? '5', 'nhập trường mới: ' || r::text;
  assert exists (select 1 from public.po where po_no = 'TEST-N1' and received_date = '2026-12-03' and contract_due = '2027-02-28' and directive = 'Chỉ đạo thử'
      and sales_user is not null and planner_user = auth.uid()) and exists (select 1 from public.po where po_no = 'TEST-N2' and sales_name = 'Chị Tư' and planner_user = auth.uid()), 'lưu đúng';
  raise notice 'ĐẠT 11e: nhập Excel các trường mới';
end $$;

-- 12. Số liệu tách theo nhà máy: phạm vi xem (máy chủ kiểm), cộng 3 nhà máy = Toàn khối, so với kỳ trước (0036)
do $$
declare ca bigint := current_setting('test.k1')::bigint; a bigint; b bigint; c bigint; la bigint; r jsonb; t jsonb; x text; n bigint; dv bigint;
begin
  perform pg_temp.vai('QTV');
  perform public.nv_create(jsonb_build_object('msnv', '99990016', 'full_name', 'Thử NMK', 'plant', 'NMK', 'cv', 'khdh'));
  perform public.nv_create(jsonb_build_object('msnv', '99990017', 'full_name', 'Thử Khối', 'plant', 'KHOI', 'cv', 'khdh'));
  update public.profiles set must_change_pw = false where email in ('99990016@nhanvien.vn', '99990017@nhanvien.vn');
  update public.profiles set perms = jsonb_set(perms, '{r}', (perms -> 'r') || '["rep.x","ovw.x"]') where email = '99990016@nhanvien.vn';

  -- ba PO trong quá khứ để không lẫn dữ liệu khác: A (NMK) nhận 10/02/2020, B (THCK) 05/03/2020, C (TBCD) 06/03/2020
  a := (public.po_save(jsonb_build_object('customer_id', ca, 'po_no', 'TEST-NM-A', 'po_date', '2020-02-10', 'received_date', '2020-02-10', 'plant', 'NMK',
         'lines', jsonb_build_array(jsonb_build_object('name', 'A', 'qty', 10, 'unit', 'cái', 'price_usd', 10, 'due', '2020-03-15')))) ->> 'id')::bigint;
  b := (public.po_save(jsonb_build_object('customer_id', ca, 'po_no', 'TEST-NM-B', 'po_date', '2020-03-05', 'received_date', '2020-03-05', 'plant', 'THCK',
         'lines', jsonb_build_array(jsonb_build_object('name', 'B', 'qty', 5, 'unit', 'cái', 'price_usd', 10, 'due', '2030-01-01')))) ->> 'id')::bigint;
  c := (public.po_save(jsonb_build_object('customer_id', ca, 'po_no', 'TEST-NM-C', 'po_date', '2020-03-06', 'received_date', '2020-03-06', 'plant', 'TBCD',
         'lines', jsonb_build_array(jsonb_build_object('name', 'C', 'qty', 2, 'unit', 'cái', 'price_vnd', 1000, 'due', '2030-01-01')))) ->> 'id')::bigint;
  -- BBGH đã duyệt 10/03/2020 giao đủ PO A; BBGH của B còn chờ kiểm tra từ 20/03/2020
  select id into la from public.po_line where po_id = a;
  select id into dv from public.po_delivery where po_id = a;
  insert into public.bb_note (doc_no, po_id, delivery_id, deliver_date, status, approved_at, created_at)
    values ('TEST-NM-BB1', a, dv, '2020-03-10', 'DA_DUYET', '2020-03-11', '2020-03-09') returning id into n;
  insert into public.bb_note_line (note_id, po_line_id, qty) values (n, la, 10);
  insert into public.bb_note (doc_no, po_id, delivery_id, deliver_date, status, created_at)
    values ('TEST-NM-BB2', b, (select id from public.po_delivery where po_id = b), '2020-03-21', 'CHO_KT', '2020-03-20') returning id into n;
  insert into public.bb_note_line (note_id, po_line_id, qty) select n, id, 1 from public.po_line where po_id = b;

  perform pg_temp.vai('99990017');
  r := public.dh_tong_quan('{"ky":"tuy","tu":"2020-03-01","den":"2020-03-31"}');
  assert r -> 'allowed' = '["THCK","NMK","TBCD"]'::jsonb, 'người Khối xem đủ 3';
  foreach x in array array['open', 'usd', 'vnd', 'remain', 'late', 'dh_done', 'dh_ok', 'bb', 'rr'] loop
    assert (r #>> array['cur', 'TONG', x])::numeric = (r #>> array['cur', 'THCK', x])::numeric + (r #>> array['cur', 'NMK', x])::numeric + (r #>> array['cur', 'TBCD', x])::numeric,
      'tổng 3 nhà máy = Toàn khối: ' || x;
  end loop;
  assert r #>> '{cur,TONG,join}' is null, '"PO có tham gia" không có số Toàn khối';
  -- cuối kỳ 31/03: A đã giao đủ, còn B và C mở; kỳ trước 30/01–29/02: chỉ A mở, chưa trễ
  assert (r ->> 'ptu') = '2020-01-30' and (r ->> 'pden') = '2020-02-29', 'kỳ trước dài bằng kỳ chọn: ' || (r ->> 'ptu') || ' ' || (r ->> 'pden');
  assert (r #>> '{cur,TONG,open}')::int = 2 and (r #>> '{prev,TONG,open}')::int = 1, 'PO mở: ' || (r -> 'cur' -> 'TONG')::text || (r -> 'prev' -> 'TONG')::text;
  assert (r #>> '{cur,TONG,usd}')::numeric = 50 and (r #>> '{prev,TONG,usd}')::numeric = 100 and (r #>> '{cur,TONG,vnd}')::numeric = 2000, 'giá trị PO mở';
  assert (r #>> '{cur,TONG,remain}')::numeric = 7 and (r #>> '{prev,TONG,remain}')::numeric = 10, 'còn phải giao';
  assert (r #>> '{cur,NMK,dh_done}')::int = 1 and (r #>> '{cur,NMK,dh_ok}')::int = 1 and (r #>> '{prev,NMK,dh_done}')::int = 0, 'giao đúng hạn theo kỳ';
  assert (r #>> '{cur,THCK,bb}')::int = 1 and (r #>> '{prev,THCK,bb}')::int = 0, 'BBGH chờ tại mốc';
  assert r #>> '{cur,TONG,risk}' is null, 'nguy cơ không dựng lại cho quá khứ';
  t := public.dh_tong_quan('{"ky":"tuy","tu":"2020-03-01","den":"2020-03-09"}');
  assert (t #>> '{cur,NMK,open}')::int = 1 and (t #>> '{cur,NMK,late}')::int = 0, 'trước ngày giao thì A còn mở';
  t := public.dh_tong_quan('{}');
  assert (t ->> 'tu')::date = date_trunc('month', public.v8_today())::date and (t ->> 'ptu')::date = ((t ->> 'tu')::date - interval '1 month')::date
     and (t ->> 'pden')::date = least((public.v8_today() - interval '1 month')::date, (t ->> 'tu')::date - 1), 'tháng này so với cùng khoảng của tháng trước';
  -- PO có tham gia: PO TEST-VD do TBCD chủ trì có công đoạn THCK, NMK
  assert (t #>> '{cur,NMK,join}')::int >= 1 and (t #>> '{cur,THCK,join}')::int >= 1, 'đếm PO tham gia';
  raise notice 'ĐẠT 12a: 3 nhà máy cộng đúng bằng Toàn khối; PO có tham gia không cộng; so với kỳ trước đúng';

  perform pg_temp.vai('99990016');
  assert public.my_profile() -> 'nm' = '["NMK"]'::jsonb, 'người NMK mặc định chỉ thấy NMK';
  r := public.dh_tong_quan('{"ky":"tuy","tu":"2020-03-01","den":"2020-03-31"}');
  assert (select jsonb_agg(k) from jsonb_object_keys(r -> 'cur') k) = '["NMK"]'::jsonb and (select jsonb_agg(k) from jsonb_object_keys(r -> 'prev') k) = '["NMK"]'::jsonb, 'không có số nhà máy khác, không có Toàn khối';
  assert not exists (select 1 from jsonb_array_elements(r -> 'months') m where m ->> 'plant' <> 'NMK'), 'biểu đồ chỉ NMK';
  assert not exists (select 1 from jsonb_array_elements(public.po_list('{}') -> 'rows') z where z ->> 'plant' <> 'NMK'), 'danh sách PO';
  assert jsonb_array_length(public.po_list('{"plant":"THCK"}') -> 'rows') = 0, 'lọc THCK không ra gì';
  assert not exists (select 1 from jsonb_array_elements(public.giao_hang_list()) z where z ->> 'plant' <> 'NMK'), 'theo dõi giao hàng';
  assert not exists (select 1 from jsonb_array_elements(public.bbgh_list()) z where z ->> 'plant' <> 'NMK'), 'danh sách BBGH';
  assert not exists (select 1 from jsonb_array_elements(public.kh_ho_so(ca) -> 'notes') z where z ->> 'plant' <> 'NMK'), 'hồ sơ khách';
  perform pg_temp.phai_loi(format('select public.po_get(%s)', b), 'không có quyền xem PO', 'mở PO nhà máy khác');
  perform pg_temp.phai_loi(format('select public.bbgh_get(%s)', (select id from public.bb_note where doc_no = 'TEST-NM-BB2')), 'Không tìm thấy', 'mở BBGH nhà máy khác');
  perform pg_temp.phai_loi(format('select public.po_risk_save(%L)', jsonb_build_object('po_id', b, 'content', 'x')), 'nhà máy THCK', 'ghi bất cập PO nhà máy khác');
  perform pg_temp.phai_loi($q$select public.tq_san_luong('THCK')$q$, 'không có quyền', 'sản lượng nhà máy khác');
  perform public.tq_san_luong('NMK');
  assert not exists (select 1 from jsonb_array_elements(public.tq_nha_may() -> 'plants') z where z ->> 'plant' <> 'NMK'), 'tổng quan sản xuất';
  assert not exists (select 1 from jsonb_array_elements(public.bc_tien_do('{"plant":"THCK"}') -> 'rows') z), 'báo cáo tiến độ nhà máy khác';

  perform pg_temp.vai('QTV');
  perform public.nv_xem_put((select id from public.profiles where email = '99990016@nhanvien.vn'), '["NMK","THCK"]');
  perform pg_temp.vai('99990016');
  r := public.dh_tong_quan('{}');
  assert r -> 'allowed' = '["THCK","NMK"]'::jsonb and r #> '{cur,TONG}' is null and r #> '{cur,TBCD}' is null, 'được cấp 2 nhà máy: chưa có Toàn khối';
  perform public.po_get(b);
  perform pg_temp.phai_loi(format('select public.nv_xem_put(%L, null)', (select id from public.profiles where email = '99990016@nhanvien.vn')), 'quản trị', 'không tự cấp phạm vi');
  raise notice 'ĐẠT 12b: phạm vi nhà máy do máy chủ kiểm (xem, ghi, gọi thẳng hàm SQL); quản trị cấp thêm được';
end $$;

-- 12c. "PO có tham gia": chủ trì (kể cả chưa có LSX) trừ PO "chỉ đứng pháp nhân", cộng PO có công đoạn của nhà máy (0037)
do $$
declare ca bigint := current_setting('test.k1')::bigint; e uuid; q jsonb := '{"ky":"tuy","tu":"2020-03-01","den":"2020-03-31"}';
        r0 jsonb; r jsonb; pid bigint; l bigint; c text; p text; j jsonb; n int; row_ jsonb;
begin
  perform pg_temp.vai('99990017');
  r0 := public.dh_tong_quan(q) -> 'cur';
  -- chủ trì, chưa có LSX vẫn tính tham gia (PO B của THCK, C của TBCD ở nhóm 12a chưa có LSX)
  assert (r0 #>> '{THCK,join}')::int >= (r0 #>> '{THCK,open}')::int and (r0 #>> '{THCK,open}')::int >= 1 and (r0 #>> '{TBCD,join}')::int >= (r0 #>> '{TBCD,open}')::int,
    'PO chủ trì chưa có LSX vẫn tính tham gia: ' || r0::text;

  perform pg_temp.vai('QTV');
  pid := (public.po_save(jsonb_build_object('customer_id', ca, 'po_no', 'TEST-PN', 'po_date', '2020-03-07', 'received_date', '2020-03-07', 'plant', 'TBCD', 'chi_phap_nhan', true,
           'lines', jsonb_build_array(jsonb_build_object('name', 'PN', 'qty', 3, 'unit', 'cái', 'price_usd', 10, 'due', '2030-01-01')))) ->> 'id')::bigint;
  perform pg_temp.vai('99990017');
  r := public.dh_tong_quan(q) -> 'cur';
  assert (r #>> '{TBCD,open}')::int = (r0 #>> '{TBCD,open}')::int + 1 and (r #>> '{TBCD,join}')::int = (r0 #>> '{TBCD,join}')::int,
    'chỉ đứng pháp nhân: vẫn tính số PO cho đầu mối, không tính tham gia';
  assert (r #>> '{TBCD,usd}')::numeric = (r0 #>> '{TBCD,usd}')::numeric + 30, 'giá trị vẫn tính cho đầu mối';

  perform pg_temp.vai('QTV');
  select id into l from public.po_line where po_id = pid;
  c := public.lsx_create(jsonb_build_object('plant', 'THCK', 'line', 'SMRM', 'kind', 'L', 'lines', jsonb_build_array(jsonb_build_object('line_id', l, 'qty', 3)))) ->> 'code';
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, qty_per_product, steps, order_name)
    values (c, 'TEST-PN', '1', 'TEST-PN-CT', 'Chi tiết', 3, 1, '["Cắt Laser THCK","Kho NMK"]', 'thử');
  perform pg_temp.vai('99990017');
  r := public.dh_tong_quan(q) -> 'cur';
  assert (r #>> '{TBCD,join}')::int = (r0 #>> '{TBCD,join}')::int
     and (r #>> '{THCK,join}')::int = (r0 #>> '{THCK,join}')::int + 1 and (r #>> '{NMK,join}')::int = (r0 #>> '{NMK,join}')::int + 1,
    'tính tham gia cho nhà máy có công đoạn, không cho đầu mối đứng pháp nhân: ' || r::text;
  assert r #>> '{TONG,join}' is null, 'không cộng thành tổng khối';
  -- tham gia >= PO chủ trì trừ số PO chỉ đứng pháp nhân (đang mở tại ngày mốc)
  foreach p in array array['THCK', 'NMK', 'TBCD'] loop
    select count(*) into n from jsonb_array_elements(public.po_list(jsonb_build_object('plant', p)) -> 'rows') z
      where (z ->> 'chi_phap_nhan')::boolean and z ->> 'status' not in ('HOAN_THANH', 'HUY') and (z ->> 'received_date')::date <= '2020-03-31';
    assert (r #>> array[p, 'join'])::int >= (r #>> array[p, 'open'])::int - n, 'tham gia ≥ chủ trì − chỉ đứng pháp nhân: ' || p;
  end loop;
  j := public.dh_tong_quan('{}') -> 'cur';
  foreach p in array array['THCK', 'NMK', 'TBCD'] loop
    select count(*) into n from jsonb_array_elements(public.po_list(jsonb_build_object('plant', p)) -> 'rows') z
      where (z ->> 'chi_phap_nhan')::boolean and z ->> 'status' not in ('HOAN_THANH', 'HUY');
    assert (j #>> array[p, 'join'])::int >= (j #>> array[p, 'open'])::int - n, 'tháng này: ' || p;
  end loop;

  -- sửa PO không gửi trường thì giữ nguyên; bỏ đánh dấu có nhật ký và tính lại
  row_ := public.po_get(pid);
  assert (row_ ->> 'chi_phap_nhan')::boolean and row_ -> 'co_plants' = '["NMK","THCK"]'::jsonb, 'chi tiết PO có cờ, NM phối hợp';
  perform pg_temp.vai('QTV');
  j := jsonb_build_object('id', pid, 'customer_id', ca, 'po_no', 'TEST-PN', 'po_date', '2020-03-07', 'plant', 'TBCD', 'value_usd', '',
         'lines', jsonb_build_array(jsonb_build_object('id', l, 'name', 'PN', 'qty', 3, 'unit', 'cái', 'price_usd', 10, 'due', '2030-01-01')));
  perform public.po_save(j);
  assert (public.po_get(pid) ->> 'chi_phap_nhan')::boolean, 'không gửi trường thì giữ nguyên';
  perform public.po_save(j || '{"chi_phap_nhan": false}');
  assert not (public.po_get(pid) ->> 'chi_phap_nhan')::boolean
     and exists (select 1 from public.dh_log where ent = 'po' and ent_id = pid and detail like '%đứng pháp nhân%'), 'bỏ đánh dấu, có nhật ký';
  perform pg_temp.vai('99990017');
  assert (public.dh_tong_quan(q) #>> '{cur,TBCD,join}')::int = (r0 #>> '{TBCD,join}')::int + 1, 'bỏ đánh dấu thì đầu mối được tính tham gia';

  -- nhập Excel: x = đánh dấu, trống = không, chữ khác báo lỗi
  perform pg_temp.vai('99990011');
  j := jsonb_build_object('customer_code', 'TEST-K1', 'po_date', '01/12/2026', 'plant', 'TBCD', 'unit', 'cái', 'line_no', '1', 'name', 'A', 'qty', '1', 'due', '15/02/2027');
  r := public.po_import(jsonb_build_array(j || '{"r":2,"po_no":"TEST-PN-X","legal_only":"x"}', j || '{"r":3,"po_no":"TEST-PN-0","legal_only":""}',
                                          j || '{"r":4,"po_no":"TEST-PN-L","legal_only":"abc"}'), false, true);
  assert (r ->> 'saved_po')::int = 2 and r -> 'errors' ? '4', 'nhập Excel: ' || r::text;
  assert (select chi_phap_nhan from public.po where po_no = 'TEST-PN-X') and not (select chi_phap_nhan from public.po where po_no = 'TEST-PN-0'), 'cờ theo file';
  raise notice 'ĐẠT 12c: PO có tham gia = chủ trì (kể cả chưa LSX) trừ chỉ đứng pháp nhân, cộng PO có công đoạn; trường mới ở sửa PO và Excel';
end $$;

-- 12d. LSX của PO "chỉ đứng pháp nhân" và mã nhà máy mặc định (0038)
do $$
declare ca bigint := current_setting('test.k1')::bigint; pid bigint; p2 bigint; l1 bigint; l2 bigint; c text; c2 text; j jsonb; k text := 'TEST-PN2';
begin
  perform pg_temp.vai('QTV');
  pid := (public.po_save(jsonb_build_object('customer_id', ca, 'po_no', k, 'po_date', '2020-04-01', 'plant', 'TBCD', 'chi_phap_nhan', true,
           'lines', jsonb_build_array(jsonb_build_object('name', 'HM1', 'qty', 5, 'unit', 'cái', 'due', '2030-01-01'),
                                      jsonb_build_object('name', 'HM2', 'qty', 5, 'unit', 'cái', 'due', '2030-01-01')))) ->> 'id')::bigint;
  select id into l1 from public.po_line where po_id = pid and name = 'HM1';
  select id into l2 from public.po_line where po_id = pid and name = 'HM2';
  j := jsonb_build_object('line', 'SMRM', 'kind', 'L', 'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 5)));
  perform pg_temp.phai_loi(format('select public.lsx_create(%L::jsonb)', j), 'chọn nhà máy sản xuất', 'bắt buộc chọn nhà máy sản xuất');
  perform pg_temp.phai_loi(format('select public.lsx_create(%L::jsonb)', j || '{"plant":"TBCD"}'), 'chỉ đứng pháp nhân', 'không mở LSX ở nhà máy pháp nhân');
  c := public.lsx_create(j || '{"plant":"THCK"}') ->> 'code';
  assert c like 'THCK-%', 'LSX mang mã nhà máy sản xuất: ' || c;
  perform pg_temp.phai_loi(format('select public.lsx_create(%L::jsonb)', j || '{"plant":"NMK"}'), 'một nhà máy sản xuất chính', 'một hạng mục không chia 2 nhà máy');
  -- ngoại lệ: hạng mục tách bạch thì nhà máy khác mở LSX riêng
  c2 := public.lsx_create(jsonb_build_object('plant', 'NMK', 'line', 'SMRM', 'kind', 'L', 'lines', jsonb_build_array(jsonb_build_object('line_id', l2, 'qty', 5)))) ->> 'code';
  assert c2 like 'NMK-%', 'hạng mục riêng, LSX riêng';
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, qty_per_product, steps, order_name)
    values (c, k, '1', 'TEST-PN2-CT', 'Chi tiết', 5, 1, '["Cắt Laser THCK","Kho NMK"]', 'thử');
  j := public.po_chuoi(pid);
  assert jsonb_array_length(j) = 2 and j -> 0 -> 'co' = '["NMK"]'::jsonb and j -> 1 -> 'co' = '[]'::jsonb, 'chuỗi IO theo LSX: ' || j::text;
  assert (select z ->> 'cho_io' from jsonb_array_elements(public.lsx_plan_list(c)) z limit 1) = 'TBCD', 'LSX chờ IO từ TBCD';

  -- PO thường: không chọn nhà máy thì LSX mang mã nhà máy chủ trì; không đánh dấu được khi đã có LSX mang mã đó
  p2 := (public.po_save(jsonb_build_object('customer_id', ca, 'po_no', 'TEST-PN3', 'po_date', '2020-04-01', 'plant', 'NMK',
           'lines', jsonb_build_array(jsonb_build_object('name', 'A', 'qty', 1, 'unit', 'cái', 'due', '2030-01-01')))) ->> 'id')::bigint;
  select id into l1 from public.po_line where po_id = p2;
  c := public.lsx_create(jsonb_build_object('line', 'SMRM', 'kind', 'L', 'lines', jsonb_build_array(jsonb_build_object('line_id', l1, 'qty', 1)))) ->> 'code';
  assert c like 'NMK-%', 'mặc định mã nhà máy chủ trì: ' || c;
  assert (select z ->> 'cho_io' from jsonb_array_elements(public.lsx_plan_list(c)) z limit 1) is null, 'PO thường không chờ IO';
  perform pg_temp.phai_loi(format('update public.po set chi_phap_nhan = true where id = %s', p2), 'đã có LSX', 'không đánh dấu khi LSX mang mã đầu mối');
  raise notice 'ĐẠT 12d: PO chỉ đứng pháp nhân: LSX ở nhà máy sản xuất, mỗi hạng mục một nhà máy, chuỗi IO, mã mặc định';
end $$;

-- 10. Mã tự đặt, nhiều người liên hệ khi thêm khách, cờ demo, xóa dữ liệu demo
do $$ declare a bigint := current_setting('test.a')::bigint; k jsonb; k2 jsonb; pid bigint; r jsonb; real_po int; begin
  perform pg_temp.vai('99990011');
  k := public.kh_save(jsonb_build_object('node_id', a, 'code', '', 'name', 'Đại Phát Ơi', 'contacts', '[{"name":"Một","phone":"1"},{"name":"Hai"}]'::jsonb));
  k2 := public.kh_save(jsonb_build_object('node_id', a, 'name', 'Đại Phát Ơi', 'is_demo', true));
  assert k ->> 'code' = 'DAIPHATOI' and k2 ->> 'code' = 'DAIPHATOI2' and k ->> 'contact' = 'Một' and not (k2 ->> 'is_demo')::boolean, 'mã tự đặt; không phải quản trị không đặt cờ demo';
  perform pg_temp.phai_loi(format('select public.kh_delete(%s)', k ->> 'id'), 'quản trị', 'chỉ quản trị viên xóa khách');
  perform pg_temp.phai_loi($q$select public.demo_preview()$q$, 'quản trị', 'chỉ quản trị viên xem dữ liệu demo');
  perform pg_temp.phai_loi($q$select public.demo_delete('XOA DEMO')$q$, 'quản trị', 'chỉ quản trị viên xóa demo');
  perform pg_temp.vai('QTV');
  perform public.kh_delete((k ->> 'id')::bigint);
  perform pg_temp.phai_loi(format('select public.kh_delete(%s)', current_setting('test.k1')), 'không xóa được', 'khách có PO không xóa');
  perform public.kh_save(k2 || '{"is_demo": true}');
  perform pg_temp.phai_loi($q$select public.demo_delete('xoa')$q$, 'XOA DEMO', 'phải gõ xác nhận');
  assert public.demo_preview() -> 'customers' @> jsonb_build_array('DAIPHATOI2 · Đại Phát Ơi'), 'xem trước';
  select count(*) into real_po from public.po p join public.customer c on c.id = p.customer_id where not p.is_demo and not c.is_demo;
  r := public.demo_delete('xoa demo');
  assert not exists (select 1 from public.customer where is_demo) and not exists (select 1 from public.po where is_demo)
     and not exists (select 1 from public.customer_contact where is_demo), 'hết dữ liệu demo';
  assert (select count(*) from public.po) = real_po, 'PO thật còn nguyên';
  assert (select count(*) from public.customer where name in ('Thaco Tải', 'THISO', 'Thaco Bus') and not is_demo) = 3, 'khách thật còn';
  raise notice 'ĐẠT 10: mã tự đặt, người liên hệ, cờ demo, xóa dữ liệu demo giữ nguyên dữ liệu thật';
end $$;

rollback;
