-- =====================================================================
-- Kiểm thử nguồn phát sinh LSX và Đề xuất LSX (0027). CHỈ chạy trên Supabase thử nghiệm.
-- Cả file nằm trong MỘT giao dịch và kết thúc bằng ROLLBACK: không để lại dữ liệu, bảng đếm lsx_seq trở về như cũ.
-- Đóng vai quản trị viên đầu tiên; để thử vai "TP kế hoạch NMK" thì tạm đổi chức danh / nhà máy của chính tài khoản đó
-- trong giao dịch (ROLLBACK trả lại như cũ).
-- Chạy: node scripts/chay-sql.mjs --chi supabase/tests/lsx_nguon.sql
-- Mỗi kiểm tra đạt in NOTICE "ĐẠT ...", sai thì dừng bằng lỗi "KHÔNG ĐẠT ...".
-- =====================================================================
begin;

-- quy tắc gốc (chỉ TP kế hoạch duyệt): tắt "Quản trị viên được duyệt thay" trong giao dịch thử
update public.app_settings set value = '{"on": false}' where key = 'qtv_duyet';

-- LSX nguồn PO (từ 0032) phải chọn hạng mục của PO đã nhập: tạo PO thử cho số PO rồi gọi lsx_create
create function pg_temp.lsx(p jsonb) returns jsonb language plpgsql as $$
declare no_ text := btrim(coalesce(p ->> 'po', '')); pid bigint; lid bigint; cus bigint;
begin
  if upper(coalesce(p ->> 'src', 'PO')) <> 'PO' or upper(coalesce(p ->> 'kind', '')) = 'F' or no_ = '' then return public.lsx_create(p); end if;
  select l.id into lid from public.po x join public.po_line l on l.po_id = x.id where x.po_no = no_ limit 1;
  if lid is null then
    insert into public.customer (node_id, code, name) select min(id), 'TEST-KH-LSX', 'Khách thử LSX' from public.customer_node on conflict do nothing;
    select id into cus from public.customer where code = 'TEST-KH-LSX';
    insert into public.po (customer_id, po_no, po_date, plant) values (cus, no_, current_date, 'TBCD') returning id into pid;
    insert into public.po_line (po_id, seq, name, qty, unit, due) values (pid, 1, 'Hạng mục thử', 1000000, 'cái', current_date + 90) returning id into lid;
  end if;
  return public.lsx_create(p || jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line_id', lid, 'qty', 1))));
end $$;


do $$ declare a uuid; begin
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  if a is null then raise exception 'KHÔNG ĐẠT: cần một quản trị viên đang hoạt động để chạy kiểm thử'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  update public.profiles set io_title = null, plant = 'KHOI' where id = a;     -- bắt đầu: KHÔNG phải TP KH
end $$;

-- Gọi câu lệnh, yêu cầu phải lỗi và thông báo chứa p_expect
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
  raise exception 'KHÔNG ĐẠT (%): lẽ ra phải bị từ chối', p_label;
end $$;

create function pg_temp.so_da_cap() returns int language sql as $$
  select coalesce((select last from public.lsx_seq where yyyymm = public.lsx_ym()), 0)
$$;

-- 1. Thiếu trường bắt buộc của từng nguồn → bị từ chối, không tốn số
do $$ declare n0 int := pg_temp.so_da_cap(); begin
  perform pg_temp.phai_loi($q$select public.lsx_create('{"plant":"TBCD","line":"SMRM","kind":"L"}')$q$, 'bắt buộc nhập số PO', 'PO: thiếu số PO (mặc định nguồn PO)');
  perform pg_temp.phai_loi($q$select public.lsx_create('{"plant":"TBCD","line":"SMRM","kind":"M","src":"PO","po":"  "}')$q$, 'bắt buộc nhập số PO', 'PO mẫu: thiếu số PO');
  perform pg_temp.phai_loi($q$select public.lsx_create('{"plant":"TBCD","line":"SMRM","kind":"L","src":"XYZ","po":"A"}')$q$, 'Nguồn phát sinh phải là', 'nguồn lạ');
  perform pg_temp.phai_loi($q$select public.lsx_create('{"plant":"TBCD","line":"SMRM","kind":"L","src":"PHIEU","req_approver":"Ông A","req_date":"2026-12-01"}')$q$,
                           'bắt buộc nhập số phiếu', 'PHIẾU: thiếu số phiếu');
  perform pg_temp.phai_loi($q$select public.lsx_create('{"plant":"TBCD","line":"SMRM","kind":"L","src":"PHIEU","req_no":"PYC-1","req_date":"2026-12-01"}')$q$,
                           'người duyệt bên BLĐ', 'PHIẾU: thiếu người duyệt');
  perform pg_temp.phai_loi($q$select public.lsx_create('{"plant":"TBCD","line":"SMRM","kind":"L","src":"PHIEU","req_no":"PYC-1","req_approver":"Ông A"}')$q$,
                           'ngày BLĐ duyệt', 'PHIẾU: thiếu ngày duyệt');
  perform pg_temp.phai_loi($q$select public.lsx_create('{"plant":"TBCD","line":"SMRM","kind":"L","src":"PHIEU","req_no":"PYC-1","req_approver":"Ông A","req_date":"2026-02-30"}')$q$,
                           'không hợp lệ', 'PHIẾU: ngày sai');
  perform pg_temp.phai_loi(format($q$select public.lsx_create('{"plant":"TBCD","line":"SMRM","kind":"L","src":"PHIEU","req_no":"PYC-1","req_approver":"Ông A","req_date":"%s"}')$q$,
                                  public.v8_today() + 1), 'không được sau hôm nay', 'PHIẾU: ngày duyệt ở tương lai');
  perform pg_temp.phai_loi($q$select public.lsx_create('{"plant":"TBCD","line":"SMRM","kind":"L","src":"BLD","purpose":"Phục vụ triển lãm"}')$q$,
                           'không tạo trực tiếp', 'BLĐ: không được tạo thẳng bằng lsx_create');
  perform pg_temp.phai_loi($q$select public.lsx_proposal_create('{"plant":"TBCD","line":"SMRM","kind":"L"}')$q$, 'Mục đích / phục vụ hạng mục', 'BLĐ: thiếu mục đích');
  perform pg_temp.phai_loi($q$select public.lsx_proposal_create('{"plant":"TBCD","line":"SMRM","kind":"L","purpose":"   "}')$q$, 'Mục đích / phục vụ hạng mục', 'BLĐ: mục đích chỉ có khoảng trắng');
  perform pg_temp.phai_loi($q$select public.lsx_proposal_create('{"plant":"TBCD","line":"SMRM","kind":"F","purpose":"x"}')$q$, 'Lệnh F không lập đề xuất', 'BLĐ: không lập đề xuất lệnh F');
  assert pg_temp.so_da_cap() = n0, 'các lần bị từ chối không tốn số';
  raise notice 'ĐẠT 1: thiếu trường bắt buộc của từng nguồn bị từ chối, không tốn số (vẫn %)', n0;
end $$;

-- 2. Nguồn PO và PHIẾU hợp lệ: cấp số ngay, lưu đủ trường, ghi lịch sử
do $$ declare n0 int := pg_temp.so_da_cap(); r1 jsonb; r2 jsonb; x public.lsx_plan; begin
  r1 := pg_temp.lsx('{"plant":"TBCD","line":"SMRM","kind":"M","src":"PO","po":"TEST-PO-MAU","req_no":"bỏ qua"}');
  r2 := pg_temp.lsx(jsonb_build_object('plant', 'THCK', 'line', 'CKXD', 'kind', 'L', 'src', 'phieu', 'req_no', ' TEST-PYC-01 ',
                          'req_approver', 'TEST Phó TGĐ', 'req_date', (public.v8_today() - 2)::text, 'req_file', 'phieu/test.pdf'));
  assert (r1 ->> 'seq')::int = n0 + 1 and (r2 ->> 'seq')::int = n0 + 2, 'cấp số ngay, nối tiếp';
  select * into x from public.lsx_plan where code = r1 ->> 'code';
  assert x.src = 'PO' and x.po = 'TEST-PO-MAU' and x.req_no is null, 'nguồn PO: trường không thuộc nguồn bị bỏ';
  select * into x from public.lsx_plan where code = r2 ->> 'code';
  assert x.src = 'PHIEU' and x.req_no = 'TEST-PYC-01' and x.req_approver = 'TEST Phó TGĐ' and x.req_date = public.v8_today() - 2
     and x.req_file = 'phieu/test.pdf' and x.po = '', 'nguồn PHIẾU: đủ số phiếu, người duyệt, ngày, file; chưa có PO';
  assert exists (select 1 from public.lsx_src_log where lsx_code = x.code and action = 'TAO' and new_val ->> 'req_no' = 'TEST-PYC-01'), 'lịch sử TAO';
  raise notice 'ĐẠT 2: PO % và PHIẾU % cấp số ngay', r1 ->> 'code', r2 ->> 'code';
end $$;

-- 3. Đề xuất LSX: không cấp số; người không phải TP KH đầu mối không duyệt / từ chối được; từ chối không tốn số
do $$ declare n0 int := pg_temp.so_da_cap(); p1 jsonb; p2 jsonb; r jsonb; me uuid := auth.uid(); begin
  p1 := public.lsx_proposal_create('{"plant":"NMK","line":"MOLD","kind":"L","order_name":"TEST đồ gá","purpose":"TEST phục vụ hạng mục A","note":"ghi chú"}');
  p2 := public.lsx_proposal_create('{"plant":"NMK","line":"MOLD","kind":"M","purpose":"TEST phục vụ hạng mục B"}');
  assert p1 ->> 'status' = 'CHO_DUYET' and p1 ->> 'auto_note' = 'Theo yêu cầu BLĐ', 'đề xuất ở trạng thái chờ duyệt';
  assert pg_temp.so_da_cap() = n0, 'lập đề xuất không cấp số';

  -- Quản trị viên (không có chức danh TP KH) không duyệt được — không được miễn
  perform pg_temp.phai_loi(format('select public.lsx_proposal_approve(%L)', p1 ->> 'id'), 'Chỉ TP kế hoạch', 'quản trị viên không phải TP KH');
  -- TBP KH của đúng nhà máy: không duyệt được
  update public.profiles set io_title = 'TBP_KH', plant = 'NMK' where id = me;
  perform pg_temp.phai_loi(format('select public.lsx_proposal_approve(%L)', p1 ->> 'id'), 'Chỉ TP kế hoạch', 'TBP KH NMK');
  -- TP KH của nhà máy khác: không duyệt / từ chối được
  update public.profiles set io_title = 'TP_KH', plant = 'TBCD' where id = me;
  perform pg_temp.phai_loi(format('select public.lsx_proposal_approve(%L)', p1 ->> 'id'), 'Chỉ TP kế hoạch', 'TP KH TBCD duyệt đề xuất NMK');
  perform pg_temp.phai_loi(format('select public.lsx_proposal_reject(%L, %L)', p1 ->> 'id', 'x'), 'Chỉ TP kế hoạch', 'TP KH TBCD từ chối đề xuất NMK');
  -- Người KHÔNG phải TP KH thấy can_decide = false
  assert not (select (e ->> 'can_decide')::boolean from jsonb_array_elements(public.lsx_proposal_list('CHO_DUYET')) e where e ->> 'id' = p1 ->> 'id'), 'can_decide = false';

  -- TP KH NMK: từ chối phải có lý do; từ chối xong không tốn số
  update public.profiles set io_title = 'TP_KH', plant = 'NMK' where id = me;
  perform pg_temp.phai_loi(format('select public.lsx_proposal_reject(%L, %L)', p2 ->> 'id', '  '), 'phải ghi lý do', 'từ chối không lý do');
  r := public.lsx_proposal_reject((p2 ->> 'id')::uuid, 'TEST chưa đủ thông tin');
  assert r ->> 'status' = 'TU_CHOI' and r ->> 'reject_reason' = 'TEST chưa đủ thông tin' and r ->> 'decided_at' is not null, 'từ chối: lưu lý do, người, thời điểm';
  assert pg_temp.so_da_cap() = n0, 'từ chối không tốn số';
  perform pg_temp.phai_loi(format('select public.lsx_proposal_approve(%L)', p2 ->> 'id'), 'bị từ chối', 'không duyệt đề xuất đã từ chối');
  -- TP KH bị buộc đổi mật khẩu thì không duyệt được
  update public.profiles set must_change_pw = true where id = me;
  perform pg_temp.phai_loi(format('select public.lsx_proposal_approve(%L)', p1 ->> 'id'), 'đổi mật khẩu', 'TP KH chưa đổi mật khẩu');
  update public.profiles set must_change_pw = false where id = me;
  -- 0028: người lập đề xuất không tự duyệt được, kể cả khi đang là TP KH đúng nhà máy đầu mối
  perform pg_temp.phai_loi(format('select public.lsx_proposal_approve(%L)', p1 ->> 'id'), 'tự duyệt', 'TP KH tự duyệt đề xuất của mình');
  assert not (select (e ->> 'can_approve')::boolean from jsonb_array_elements(public.lsx_proposal_list('CHO_DUYET')) e where e ->> 'id' = p1 ->> 'id'),
         'can_approve = false với đề xuất của mình';
  assert pg_temp.so_da_cap() = n0, 'tự duyệt bị chặn không tốn số';
  assert (select status from public.lsx_proposal where id = (p1 ->> 'id')::uuid) = 'CHO_DUYET', 'đề xuất vẫn chờ duyệt';
  -- Giả lập đề xuất do một CV KH khác lập (để bước 4 duyệt hợp lệ)
  update public.lsx_proposal set created_by = gen_random_uuid(), created_name = 'TEST · CV KH khác' where id = (p1 ->> 'id')::uuid;
  assert (select (e ->> 'can_approve')::boolean from jsonb_array_elements(public.lsx_proposal_list('CHO_DUYET')) e where e ->> 'id' = p1 ->> 'id'),
         'can_approve = true với đề xuất của người khác';
  perform set_config('test.p1', p1 ->> 'id', true);
  raise notice 'ĐẠT 3: đề xuất không cấp số; QTV / TBP KH / TP KH nhà máy khác / người lập (tự duyệt) không duyệt được; từ chối có lý do, không tốn số (vẫn %)', n0;
end $$;

-- 4. TP KH nhà máy đầu mối duyệt → phát hành, cấp đúng số tiếp theo
do $$ declare n0 int := pg_temp.so_da_cap(); pid uuid := current_setting('test.p1')::uuid; r jsonb; x public.lsx_plan; pr public.lsx_proposal; begin
  r := public.lsx_proposal_approve(pid, 'TEST đồng ý');
  assert (r ->> 'seq')::int = n0 + 1, format('duyệt cấp đúng số tiếp theo (mong %s, được %s)', n0 + 1, r ->> 'seq');
  assert r ->> 'code' = 'NMK-MOLD-' || public.lsx_ym() || '-' || lpad((n0 + 1)::text, 4, '0') || '-L', 'mã đúng';
  select * into x from public.lsx_plan where code = r ->> 'code';
  select * into pr from public.lsx_proposal where id = pid;
  assert x.src = 'BLD' and x.purpose = 'TEST phục vụ hạng mục A' and x.note = 'Theo yêu cầu BLĐ · ghi chú' and x.po = ''
     and x.proposal_id = pid and x.order_name = 'TEST đồ gá', 'LSX nguồn BLĐ: mục đích, ghi chú tự động, liên kết đề xuất';
  assert x.created_by = pr.created_by and pr.status = 'DA_DUYET' and pr.lsx_code = x.code and pr.decided_by = auth.uid()
     and pr.decided_at is not null and pr.decide_note = 'TEST đồng ý', 'lưu người tạo, người duyệt, thời điểm';
  perform pg_temp.phai_loi(format('select public.lsx_proposal_approve(%L)', pid), 'được duyệt', 'không duyệt lại lần hai');
  assert pg_temp.so_da_cap() = n0 + 1, 'chỉ tốn đúng 1 số';
  perform set_config('test.bld', x.code, true);
  raise notice 'ĐẠT 4: TP KH NMK duyệt → phát hành %', x.code;
end $$;

-- 5. Gắn PO bổ sung (nguồn PHIẾU / BLĐ), lịch sử; lệnh F lấy nguồn của LSX gốc
do $$ declare c text := current_setting('test.bld'); r jsonb; f jsonb; x public.lsx_plan; h jsonb; pc text; begin
  r := public.lsx_attach_po(c, 'TEST-PO-CHINH-THUC', 'khách gửi PO');
  assert r ->> 'po' = 'TEST-PO-CHINH-THUC' and r ->> 'src' = 'BLD', 'gắn PO bổ sung, nguồn giữ nguyên';
  assert (select src from public.lsx_plan where code = c) = 'BLD', 'nguồn gốc vẫn là BLĐ';
  h := public.lsx_src_history(c);
  assert jsonb_array_length(h) = 2 and h -> 1 ->> 'action' = 'GAN_PO' and h -> 1 -> 'new_val' ->> 'po' = 'TEST-PO-CHINH-THUC'
     and h -> 1 ->> 'by_id' = auth.uid()::text, 'lịch sử: TAO rồi GAN_PO, có người sửa';
  perform pg_temp.phai_loi(format('select public.lsx_attach_po(%L, %L)', c, 'TEST-PO-CHINH-THUC'), 'đã gắn PO', 'gắn trùng PO');
  select code into pc from public.lsx_plan where po = 'TEST-PO-MAU';
  perform pg_temp.phai_loi(format('select public.lsx_attach_po(%L, %L)', pc, 'PO-KHAC'), 'nguồn là PO khách hàng', 'LSX nguồn PO không gắn PO bổ sung');
  f := pg_temp.lsx(jsonb_build_object('kind', 'F', 'origin', c, 'src', 'PO'));
  select * into x from public.lsx_plan where code = f ->> 'code';
  assert x.src = 'BLD' and x.purpose = 'TEST phục vụ hạng mục A' and x.po = 'TEST-PO-CHINH-THUC' and x.origin_code = c
     and x.note like 'Theo yêu cầu BLĐ%' and x.proposal_id is null, 'lệnh F lấy nguồn của LSX gốc (bỏ qua nguồn truyền vào)';
  select code into pc from public.lsx_plan where req_no = 'TEST-PYC-01';
  f := pg_temp.lsx(jsonb_build_object('kind', 'F', 'origin', pc));
  select * into x from public.lsx_plan where code = f ->> 'code';
  assert x.src = 'PHIEU' and x.req_no = 'TEST-PYC-01' and x.req_approver = 'TEST Phó TGĐ', 'lệnh F từ LSX nguồn PHIẾU';
  assert exists (select 1 from jsonb_array_elements(public.lsx_plan_list(c, 10)) e where e ->> 'src' = 'BLD' and e ->> 'approved_name' is not null),
         'lsx_plan_list trả nguồn và người duyệt';
  raise notice 'ĐẠT 5: gắn PO bổ sung có lịch sử; lệnh F lấy nguồn của LSX gốc';
end $$;

-- 6. Ràng buộc ở bảng: không lưu được LSX thiếu trường của nguồn dù ghi thẳng
do $$ begin
  begin
    update public.lsx_plan set src = 'PHIEU' where code = current_setting('test.bld');
    raise exception 'KHÔNG ĐẠT: đổi sang PHIẾU mà thiếu số phiếu phải bị ràng buộc chặn';
  exception when check_violation then null;
  end;
  begin
    update public.lsx_plan set purpose = ' ' where code = current_setting('test.bld');
    raise exception 'KHÔNG ĐẠT: nguồn BLĐ để trống mục đích phải bị chặn';
  exception when check_violation then null;
  end;
  raise notice 'ĐẠT 6: ràng buộc lsx_plan_src_ok chặn dữ liệu thiếu';
end $$;

rollback;
