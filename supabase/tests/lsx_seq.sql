-- =====================================================================
-- Kiểm thử cấp số thứ tự LSX và kiểm tra mã LSX (0025). CHỈ chạy trên Supabase thử nghiệm.
-- Cả file nằm trong MỘT giao dịch và kết thúc bằng ROLLBACK: không để lại dữ liệu, bảng đếm lsx_seq trở về như cũ.
-- Đóng vai quản trị viên đầu tiên (request.jwt.claims) để gọi đúng hàm lsx_create như giao diện.
-- Chạy: node scripts/chay-sql.mjs --chi supabase/tests/lsx_seq.sql
-- Mỗi kiểm tra đạt in NOTICE "ĐẠT ...", sai thì dừng bằng lỗi "KHÔNG ĐẠT ...".
-- =====================================================================
begin;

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
  raise notice 'Đóng vai quản trị viên %', (select public.msnv_of(email) from public.profiles where id = a);
end $$;

-- 1. Cú pháp
do $$ begin
  assert public.lsx_norm(' tbcd - smrm - 202612 - 5 - l ') = 'TBCD-SMRM-202612-0005-L', 'chuẩn hóa mã mới';
  assert public.lsx_norm('TBCD-SMRM-202613-0005-L') is null, 'tháng 13 phải sai';
  assert public.lsx_norm('TBCD-SMRM-202612-0000-L') is null, 'STT 0 phải sai';
  assert public.lsx_norm('TBCD-SMRM-202612-0005-X') is null, 'loại X phải sai';
  assert public.lsx_norm('THUNG.12/12') = 'THUNG.12/12', 'vẫn đọc được dạng cũ (lịch sử)';
  assert public.lsx_is_new('TBCD-SMRM-202612-0005-L') and not public.lsx_is_new('THUNG.12/12'), 'phân biệt mã mới / cũ';
  assert public.lsx_bad('THUNG.12/12') like '%sai định dạng%', 'dạng cũ không nhập được chi tiết mới';
  assert public.lsx_bad('TBCD-SMRM-209912-0001-L') like '%chưa được tạo%', 'LSX chưa tạo bị chặn';
  raise notice 'ĐẠT 1: cú pháp mã LSX';
end $$;

-- 2. Cấp số tuần tự, số dự kiến
do $$ declare ym text := public.lsx_ym(); n0 int; p jsonb; r1 jsonb; r2 jsonb; r3 jsonb; begin
  n0 := coalesce((select last from public.lsx_seq where yyyymm = ym), 0);
  p := public.lsx_next_preview('{"plant":"TBCD","line":"SMRM","kind":"M","po":"TEST-PO"}');
  assert (p ->> 'seq')::int = n0 + 1, 'số dự kiến = số đã cấp + 1';
  assert coalesce((select last from public.lsx_seq where yyyymm = ym), 0) = n0, 'xem số dự kiến không được cấp số';
  r1 := pg_temp.lsx('{"plant":"TBCD","line":"SMRM","kind":"M","po":"TEST-PO"}');
  r2 := pg_temp.lsx('{"plant":"thck","line":"ckxd","kind":"L","po":"TEST-PO"}');
  r3 := pg_temp.lsx('{"plant":"TBCD","line":"SMRM","kind":"L","po":"TEST-PO"}');
  assert (r1 ->> 'seq')::int = n0 + 1 and (r2 ->> 'seq')::int = n0 + 2 and (r3 ->> 'seq')::int = n0 + 3, 'STT nối tiếp chung cho mọi nhà máy / dòng / loại';
  assert r1 ->> 'code' = 'TBCD-SMRM-' || ym || '-' || lpad((n0 + 1)::text, 4, '0') || '-M', 'mã đúng định dạng';
  assert r2 ->> 'code' like 'THCK-CKXD-%-L', 'chữ thường được đưa về chữ hoa';
  assert r1 ->> 'code' = p ->> 'code', 'số dự kiến khớp số được cấp khi không ai chen';
  raise notice 'ĐẠT 2: cấp số tuần tự % → %', r1 ->> 'code', r3 ->> 'code';
end $$;

-- 3. Lỗi thì hoàn tác, không mất số
do $$ declare ym text := public.lsx_ym(); n0 int; r jsonb; begin
  n0 := (select last from public.lsx_seq where yyyymm = ym);
  begin
    r := pg_temp.lsx('{"plant":"TBCD","line":"SMRM","kind":"L","po":"TEST-PO"}');
    raise exception 'giả lập lỗi sau khi cấp số';
  exception when raise_exception then null;   -- khối con hoàn tác như một giao dịch lỗi
  end;
  assert (select last from public.lsx_seq where yyyymm = ym) = n0, 'lỗi sau khi cấp số → số được hoàn tác';
  begin
    r := pg_temp.lsx('{"plant":"KTV","line":"SMRM","kind":"L","po":"TEST-PO"}');
    raise exception 'KHÔNG ĐẠT: KTV không được làm đầu mối';
  exception when raise_exception then
    if sqlerrm like 'KHÔNG ĐẠT%' then raise; end if;
  end;
  begin
    r := pg_temp.lsx('{"plant":"TBCD","line":"XXXX","kind":"L","po":"TEST-PO"}');
    raise exception 'KHÔNG ĐẠT: dòng SP lạ phải bị chặn';
  exception when raise_exception then
    if sqlerrm like 'KHÔNG ĐẠT%' then raise; end if;
  end;
  begin
    r := pg_temp.lsx('{"plant":"TBCD","line":"SMRM","kind":"L","po":""}');
    raise exception 'KHÔNG ĐẠT: thiếu PO phải bị chặn';
  exception when raise_exception then
    if sqlerrm like 'KHÔNG ĐẠT%' then raise; end if;
  end;
  assert (select last from public.lsx_seq where yyyymm = ym) = n0, 'tham số sai không làm tăng số';
  r := pg_temp.lsx('{"plant":"NMK","line":"MOLD","kind":"L","po":"TEST-PO"}');
  assert (r ->> 'seq')::int = n0 + 1, 'số tiếp theo không bị lỗ hổng';
  raise notice 'ĐẠT 3: lỗi hoàn tác, không mất số (% )', r ->> 'code';
end $$;

-- 4. Hủy / xóa vẫn giữ số; lệnh F lấy tiền tố đầu mối của LSX gốc
do $$ declare ym text := public.lsx_ym(); c text; n0 int; r jsonb; f jsonb; begin
  r := pg_temp.lsx('{"plant":"TBCD","line":"SMRM","kind":"L","po":"TEST-PO"}');
  c := r ->> 'code'; n0 := (r ->> 'seq')::int;
  update public.lsx_plan set status = 'HUY' where code = c;
  assert public.lsx_bad(c) like '%đã hủy%', 'LSX hủy không nhập thêm chi tiết';
  r := pg_temp.lsx('{"plant":"TBCD","line":"SMRM","kind":"L","po":"TEST-PO"}');
  assert (r ->> 'seq')::int = n0 + 1, 'hủy không cấp lại số';
  delete from public.lsx_plan where code = r ->> 'code';
  r := pg_temp.lsx('{"plant":"TBCD","line":"SMRM","kind":"L","po":"TEST-PO"}');
  assert (r ->> 'seq')::int = n0 + 2, 'xóa không cấp lại số';
  begin
    f := pg_temp.lsx(jsonb_build_object('kind', 'F', 'origin', c));
    raise exception 'KHÔNG ĐẠT: LSX gốc đã hủy phải bị chặn';
  exception when raise_exception then
    if sqlerrm like 'KHÔNG ĐẠT%' then raise; end if;
  end;
  update public.lsx_plan set status = 'DANG_CHAY' where code = c;
  f := pg_temp.lsx(jsonb_build_object('kind', 'F', 'origin', c, 'plant', 'NMK'));
  assert f ->> 'code' like 'TBCD-SMRM-%-F' and f ->> 'origin' = c and f ->> 'po' = 'TEST-PO', 'F: tiền tố + dòng SP + PO theo LSX gốc';
  raise notice 'ĐẠT 4: hủy / xóa giữ số; lệnh F %', f ->> 'code';
end $$;

-- 5. Chi tiết chỉ vào LSX đã tạo; mã hạng mục Tổng quan = dòng SP
do $$ declare r jsonb; c text; begin
  r := pg_temp.lsx('{"plant":"THCK","line":"CKXD","kind":"L","po":"TEST-PO"}');
  c := r ->> 'code';
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, steps)
  values (lower(c), 'TEST-PO', '1', 'TEST-01', 'Chi tiết thử', 5, '[]'::jsonb);
  assert exists (select 1 from public.items where lsx = c and part_code = 'TEST-01'), 'chi tiết vào LSX đã tạo, mã được chuẩn hóa';
  begin
    insert into public.items (lsx, po, item_no, part_code, qty_required, steps) values ('THCK-CKXD-209901-0001-L', 'TEST-PO', '1', 'TEST-02', 1, '[]'::jsonb);
    raise exception 'KHÔNG ĐẠT: LSX chưa tạo phải bị chặn khi nhập chi tiết';
  exception when raise_exception then
    if sqlerrm like 'KHÔNG ĐẠT%' then raise; end if;
  end;
  insert into public.lsx_summary (lsx) values (c) on conflict (lsx) do nothing;
  assert (select cat from public.lsx_summary where lsx = c) = 'CKXD', 'lsx_summary.cat = dòng SP';
  raise notice 'ĐẠT 5: chi tiết chỉ vào LSX đã tạo; mã hạng mục = %', (select cat from public.lsx_summary where lsx = c);
end $$;

-- 6. Chặn khi chưa đổi mật khẩu
do $$ declare a uuid := auth.uid(); begin
  update public.profiles set must_change_pw = true where id = a;
  assert not public.is_active() and not public.is_admin() and not public.can_do('data.x'), 'chưa đổi mật khẩu → bị chặn';
  assert (public.my_profile() ->> 'must_change_pw')::boolean, 'my_profile vẫn đọc được';
  begin
    perform public.data_page('{}'::jsonb, null, 10);
    perform public.cat_view();
    raise exception 'KHÔNG ĐẠT: chưa đổi mật khẩu vẫn đọc được dữ liệu';
  exception when raise_exception then
    if sqlerrm like 'KHÔNG ĐẠT%' then raise; end if;
  end;
  update public.profiles set must_change_pw = false where id = a;
  assert public.is_active() and public.is_admin(), 'đổi xong thì dùng lại được';
  raise notice 'ĐẠT 6: chưa đổi mật khẩu thì máy chủ chặn';
end $$;

rollback;
