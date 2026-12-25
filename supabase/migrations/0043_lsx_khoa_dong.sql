-- 0043: hai người cùng lập / sửa / trình / duyệt LSX trên một hạng mục PO phải chờ nhau (quy tắc 12.11). Chạy lại được.
-- Thứ tự khóa thống nhất để không khóa chéo: dòng po_line (theo id) → dòng LSX → bộ đếm STT (lsx_seq).

-- khóa các dòng hạng mục PO liên quan tới hết giao dịch; sau đó mới đọc "đã lập"
create or replace function public.lsx_khoa_dong(p_ids bigint[]) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform 1 from public.po_line where id = any(p_ids) order by id for update;
end $$;

-- hạng mục đang nối với một LSX, cộng các hạng mục sắp nối (mảng [{line_id,…}])
create or replace function public.lsx_khoa_lsx(p_code text, p_lines jsonb default null) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_khoa_dong(array(
    select line_id from public.lsx_po_line where lsx_code = public.lsx_norm(p_code)
    union
    select (e ->> 'line_id')::bigint from jsonb_array_elements(case when jsonb_typeof(p_lines) = 'array' then p_lines else '[]'::jsonb end) e));
end $$;
revoke all on function public.lsx_khoa_dong(bigint[]), public.lsx_khoa_lsx(text, jsonb) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.lsx_create(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare r jsonb; pon text; n int; w jsonb; src_ text; kd text; x_ public.po;
begin
  perform public.perm_need('data.t');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if not public.has_perm('import') then raise exception 'Bạn chưa được cấp quyền tạo / nhập lệnh sản xuất'; end if;
  src_ := coalesce(nullif(upper(public.v8_trim(p ->> 'src')), ''), 'PO');
  kd := upper(public.v8_trim(p ->> 'kind'));
  if src_ = 'PO' and kd <> 'F' then
    if jsonb_typeof(p -> 'lines') is distinct from 'array' or jsonb_array_length(p -> 'lines') = 0 then
      raise exception 'Nguồn PO khách hàng: bắt buộc nhập số PO bằng cách chọn PO đã nhập và các hạng mục của PO đó';
    end if;
    select count(distinct l.po_id), max(x.po_no) into n, pon
      from jsonb_array_elements(p -> 'lines') e join public.po_line l on l.id = (e ->> 'line_id')::bigint join public.po x on x.id = l.po_id;
    if n <> 1 then raise exception 'Chọn hạng mục của đúng một PO'; end if;
    if public.v8_trim(p ->> 'po') <> '' and lower(public.v8_trim(p ->> 'po')) <> lower(btrim(pon)) then
      raise exception 'Số PO nhập vào không khớp với hạng mục đã chọn (PO %)', pon;
    end if;
    select x.* into x_ from public.po_line l join public.po x on x.id = l.po_id where l.id = (p -> 'lines' -> 0 ->> 'line_id')::bigint;
    if public.v8_trim(p ->> 'plant') = '' then                            -- mặc định mang mã nhà máy chủ trì PO
      if x_.chi_phap_nhan then
        raise exception 'PO %: % chỉ đứng pháp nhân, hãy chọn nhà máy sản xuất cho LSX', x_.po_no, x_.plant;
      end if;
      p := p || jsonb_build_object('plant', x_.plant);
    end if;
    perform public.lsx_khoa_dong(array(select (e ->> 'line_id')::bigint from jsonb_array_elements(p -> 'lines') e));
    r := public.lsx_issue(p || jsonb_build_object('po', pon), null, auth.uid(), public.cfg_me());
    update public.lsx_plan set po_id = (select po_id from public.po_line where id = (p -> 'lines' -> 0 ->> 'line_id')::bigint) where code = r ->> 'code';
    w := public.lsx_lines_write(r ->> 'code', p -> 'lines');
    return r || jsonb_build_object('warnings', w -> 'warnings');
  end if;
  return public.lsx_issue(p, null, auth.uid(), public.cfg_me());
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_lines_write(p_code text, p_lines jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; e jsonb; l public.po_line; q numeric; poid bigint; pon text; warn jsonb; cu jsonb; r record; han date;
begin
  perform public.lsx_khoa_lsx(p_code, p_lines);
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code) for update;
  if not found then raise exception 'Không tìm thấy LSX %', p_code; end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
  if jsonb_typeof(p_lines) is distinct from 'array' then raise exception 'Tham số hạng mục không hợp lệ'; end if;
  select coalesce(jsonb_object_agg(line_id, jsonb_build_object('qty', qty, 'due', due, 'xep_at', xep_at)), '{}'::jsonb) into cu from public.lsx_po_line where lsx_code = x.code;
  -- bỏ một hạng mục đã có BOM: còn đúng một hạng mục thì chuyển BOM sang, chưa làm gì thì gỡ, đã làm thì chặn
  for r in select k.line_id, pl.name from public.lsx_po_line k join public.po_line pl on pl.id = k.line_id
            where k.lsx_code = x.code and not exists (select 1 from jsonb_array_elements(p_lines) z where (z ->> 'line_id')::bigint = k.line_id) loop
    if exists (select 1 from public.items i join public.item_stage_summary s on s.item_id = i.id
                where i.lsx = x.code and i.po_line_id = r.line_id and s.qty > 0) and jsonb_array_length(p_lines) <> 1 then
      raise exception 'Hạng mục “%” đã có tiến độ trên chi tiết, không bỏ khỏi LSX được', r.name;
    end if;
    update public.items set po_line_id = null where lsx = x.code and po_line_id = r.line_id;
  end loop;
  delete from public.lsx_po_line where lsx_code = x.code;
  for e in select z from jsonb_array_elements(p_lines) z loop
    select * into l from public.po_line where id = (e ->> 'line_id')::bigint;
    if not found then raise exception 'Không tìm thấy hạng mục PO'; end if;
    q := public.dh_num(e ->> 'qty', 'Số lượng cho hạng mục ' || l.name);
    if q is null or q <= 0 then raise exception 'Số lượng của hạng mục “%” phải lớn hơn 0', l.name; end if;
    if poid is not null and poid <> l.po_id then raise exception 'Một LSX chỉ gồm hạng mục của cùng một PO'; end if;
    poid := l.po_id;
    han := coalesce(public.dh_date(e ->> 'due', 'Hạn của hạng mục ' || l.name), (cu -> l.id::text ->> 'due')::date, l.due);
    insert into public.lsx_po_line (lsx_code, line_id, qty, due, xep_at) values (x.code, l.id, q, han,
      case when q > coalesce((cu -> l.id::text ->> 'qty')::numeric, 0) then clock_timestamp() else (cu -> l.id::text ->> 'xep_at')::timestamptz end);
    if cu ? l.id::text and (cu -> l.id::text ->> 'qty')::numeric <> q then perform public.lsx_hm_bom(x.code, l.id, q); end if;
  end loop;
  if poid is not null then
    select po_no into pon from public.po where id = poid;
    if (select status_manual from public.po where id = poid) = 'HUY' then raise exception 'PO % đã hủy', pon; end if;
    if x.po_id is not null and x.po_id <> poid then raise exception 'LSX % thuộc PO khác', x.code; end if;
    if btrim(x.po) = '' then
      update public.lsx_plan set po = pon, po_id = poid where code = x.code;
      insert into public.lsx_src_log (lsx_code, action, old_val, new_val, note, by_id, by_name)
      values (x.code, 'GAN_PO', jsonb_build_object('src', x.src, 'po', null), jsonb_build_object('src', x.src, 'po', pon), 'Nối hạng mục PO', auth.uid(), public.cfg_me());
    elsif lower(btrim(x.po)) <> lower(btrim(pon)) then
      raise exception 'LSX % đang ghi PO %, không nối được hạng mục của PO %', x.code, x.po, pon;
    else
      update public.lsx_plan set po_id = poid where code = x.code;
    end if;
    perform public.dh_log_add('po', poid, 'Nối LSX', x.code);
  end if;
  perform public.lsx_hm_dong_bo(x.code);
  select coalesce(jsonb_agg(format('%s: tổng LSX %s > SL ĐH %s (vượt %s), cần lý do và TP kế hoạch duyệt', z.name, trim_scale(z.tong), trim_scale(z.qty), trim_scale(z.tong - z.qty))), '[]'::jsonb) into warn from (
    select l2.name, l2.qty, sum(k.qty) as tong
      from public.po_line l2 join public.lsx_po_line k on k.line_id = l2.id join public.lsx_plan y on y.code = k.lsx_code
     where y.kind = 'L' and y.status <> 'HUY' and l2.po_id = poid
     group by l2.id, l2.name, l2.qty having sum(k.qty) > l2.qty) z;
  return jsonb_build_object('code', x.code, 'warnings', warn);
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_ke_hoach_put(p_code text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; cu jsonb; r record; chup jsonb; tang_vuot boolean := false;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  perform public.lsx_khoa_lsx(p_code);
  x := public.lsx_lay(p_code);
  if x.status in ('HUY', 'HOAN_THANH') then raise exception 'LSX % đã đóng', x.code; end if;
  if x.duyet = 'CHO_DUYET' then raise exception 'LSX % đang chờ duyệt, không sửa được', x.code; end if;
  select coalesce(jsonb_object_agg(line_id, jsonb_build_object('qty', qty, 'due', due)), '{}'::jsonb) into cu from public.lsx_po_line where lsx_code = x.code;
  if x.duyet = 'NHAP' then
    perform public.lsx_need('lsx.tao');
  else
    perform public.lsx_need('lsx.dieu_do');
    if p ? 'qty' and x.qty is not null and not exists (select 1 from public.lsx_po_line where lsx_code = x.code)
       and public.dh_num(p ->> 'qty', 'Số lượng') is distinct from x.qty then
      raise exception 'LSX đã phát hành: không đổi số lượng ở đây';
    end if;
  end if;
  chup := public.lsx_sl_chup(x.code);
  perform public.lsx_ke_hoach_ghi(x.code, p);
  if x.duyet <> 'NHAP' then
    for r in select k.line_id, k.qty, k.due, l.due as po_due, l.name from public.lsx_po_line k join public.po_line l on l.id = k.line_id where k.lsx_code = x.code loop
      if r.qty < (cu -> r.line_id::text ->> 'qty')::numeric then raise exception 'LSX đã phát hành: giảm số lượng phải đi qua Dừng / hủy LSX'; end if;
      if r.qty > (cu -> r.line_id::text ->> 'qty')::numeric and exists (select 1 from public.lsx_vuot(x.code) v where v.line_id = r.line_id and v.vuot > 0) then tang_vuot := true; end if;
      if r.due > r.po_due and r.due > (cu -> r.line_id::text ->> 'due')::date then
        raise exception 'Hạn mới trễ hạn giao PO (%): hãy lập đề nghị đổi hạn để TP kế hoạch duyệt', to_char(r.po_due, 'DD/MM/YYYY');
      end if;
    end loop;
  end if;
  if x.duyet = 'NHAP' or tang_vuot then perform public.lsx_vuot_ghi(x.code, p); end if;
  if tang_vuot then   -- tăng SL làm vượt đơn hàng: quay về chờ duyệt
    update public.lsx_plan set duyet = 'CHO_DUYET', vuot_truoc = chup, approved_by = null, approved_name = null, approved_at = null,
      submitted_by = auth.uid(), submitted_name = public.cfg_me(), submitted_at = now(), reject_reason = null where code = x.code;
    perform public.lsx_log_add(x.code, 'TRINH', 'Tăng SL vượt đơn hàng: chờ TP kế hoạch duyệt lại');
  end if;
  perform public.lsx_log_add(x.code, 'SUA_KE_HOACH', 'Sửa kế hoạch (số lượng, ngày, đợt)');
  return jsonb_build_object('code', x.code, 'cho_duyet', tang_vuot);
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_trinh(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan;
begin
  perform public.lsx_need('lsx.tao');
  perform public.lsx_khoa_lsx(p_code);
  x := public.lsx_lay(p_code);
  if x.duyet <> 'NHAP' or x.status <> 'DANG_CHAY' then raise exception 'Chỉ trình duyệt được LSX đang ở Nháp'; end if;
  if x.due_date is null or (x.qty is null and not exists (select 1 from public.lsx_po_line where lsx_code = x.code)) then
    raise exception 'LSX % chưa có số lượng hoặc hạn hoàn thành', x.code;
  end if;
  update public.lsx_plan set duyet = 'CHO_DUYET', submitted_by = auth.uid(), submitted_name = public.cfg_me(), submitted_at = now(), reject_reason = null
   where code = x.code;
  perform public.lsx_log_add(x.code, 'TRINH', 'Trình TP kế hoạch duyệt');
  return jsonb_build_object('code', x.code);
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_duyet(p_code text, p_ok boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; why text := public.v8_trim(p_reason);
begin
  perform public.lsx_need('lsx.duyet');
  perform public.lsx_khoa_lsx(p_code);
  x := public.lsx_lay(p_code);
  if x.duyet <> 'CHO_DUYET' or x.status <> 'DANG_CHAY' then raise exception 'LSX % không ở trạng thái chờ duyệt', x.code; end if;
  if not public.lsx_is_tpkh(x.plant) then raise exception 'Chỉ TP kế hoạch của nhà máy đầu mối % được duyệt LSX này', x.plant; end if;
  if (auth.uid() is not distinct from x.submitted_by or auth.uid() is not distinct from x.created_by) and not public.qtv_duyet() then
    raise exception 'Không được tự duyệt LSX do chính mình lập hoặc trình';
  end if;
  if p_ok then
    update public.lsx_plan set duyet = 'PHAT_HANH', vuot_truoc = null, approved_by = auth.uid(), approved_name = public.duyet_ten(), approved_at = now() where code = x.code;
    perform public.lsx_log_add(x.code, 'DUYET', 'Duyệt phát hành' || public.duyet_ghi() || coalesce(': ' || nullif(why, ''), ''));
  else
    if why = '' then raise exception 'Từ chối thì bắt buộc ghi lý do'; end if;
    if x.vuot_truoc is not null then   -- không duyệt phần tăng: trả về SL cũ, LSX chạy tiếp
      perform public.lsx_sl_khoi_phuc(x.code);
      update public.lsx_plan set duyet = 'PHAT_HANH', reject_reason = why, approved_by = auth.uid(), approved_name = public.duyet_ten(), approved_at = now() where code = x.code;
    else
      update public.lsx_plan set duyet = 'NHAP', reject_reason = why where code = x.code;
    end if;
    perform public.lsx_log_add(x.code, 'TU_CHOI', why || public.duyet_ghi());
  end if;
  return jsonb_build_object('code', x.code);
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_chuyen_l(p_code text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; r jsonb; c text; q numeric; d date; cd text[]; co boolean; dong jsonb;
begin
  perform public.lsx_need('lsx.tao');
  perform public.lsx_khoa_lsx(p_code, p -> 'lines');
  x := public.lsx_lay(p_code);
  if x.kind <> 'M' then raise exception 'Chỉ chuyển được lệnh mẫu (M)'; end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
  if exists (select 1 from public.lsx_plan where origin_code = x.code and kind = 'L' and status <> 'HUY') then
    raise exception 'Lệnh mẫu % đã được chuyển thành lệnh L', x.code;
  end if;
  co := exists (select 1 from public.lsx_po_line where lsx_code = x.code);
  q := public.dh_num(p ->> 'qty', 'Số lượng lệnh L');
  d := public.dh_date(p ->> 'due_date', 'Hạn hoàn thành');
  dong := case when jsonb_typeof(p -> 'lines') = 'array' then p -> 'lines' else '[]'::jsonb end;
  if co then
    if jsonb_array_length(dong) = 0 then raise exception 'Nhập số lượng của ít nhất một hạng mục cho lệnh L'; end if;
    if d is not null then
      dong := (select jsonb_agg(case when public.v8_trim(e ->> 'due') = '' then e || jsonb_build_object('due', d) else e end) from jsonb_array_elements(dong) e);
    end if;
  elsif q is null or q <= 0 or d is null then raise exception 'Nhập số lượng và hạn hoàn thành của lệnh L';
  end if;
  r := public.lsx_issue(jsonb_build_object('plant', x.plant, 'line', x.line, 'kind', 'L', 'src', x.src, 'po', x.po, 'order_name', x.order_name,
         'req_no', x.req_no, 'req_approver', x.req_approver, 'req_date', x.req_date, 'req_file', x.req_file, 'purpose', x.purpose),
         x.proposal_id, auth.uid(), public.cfg_me());
  c := r ->> 'code';
  -- lệnh L vẫn phải qua duyệt
  update public.lsx_plan set origin_code = x.code, po_id = x.po_id, duyet = 'NHAP', approved_by = null, approved_name = null, approved_at = null where code = c;
  if jsonb_array_length(dong) > 0 then perform public.lsx_lines_write(c, dong); end if;
  if not co then perform public.lsx_ke_hoach_ghi(c, jsonb_build_object('qty', q, 'due_date', d)); end if;
  -- chép chi tiết + công đoạn (BOM): mỗi LSX khóa một bản riêng
  insert into public.items (lsx, po, po_line_id, receiver, item_no, part_code, qty_required, due_dates, part_name, process_id, qty_per_product, steps, delivery_date,
                            material, dim_l, dim_w, dim_t, shape, dn, dt, order_name, tech_note, imp_by, imp_name, imp_at, mat_desc, kl_dh, lvl, bom_origin)
  select c, i.po, i.po_line_id, i.receiver, i.item_no, i.part_code,
         case when coalesce(i.qty_per_product, 0) > 0 and q > 0 then i.qty_per_product * q else i.qty_required end, i.due_dates, i.part_name, i.process_id,
         i.qty_per_product, i.steps, coalesce((select k.due from public.lsx_po_line k where k.lsx_code = c and k.line_id = i.po_line_id), d), i.material, i.dim_l, i.dim_w, i.dim_t, i.shape, i.dn, i.dt, i.order_name, i.tech_note,
         auth.uid(), public.cfg_me(), now(), i.mat_desc, i.kl_dh, i.lvl, i.bom_origin
    from public.items i where i.lsx = x.code and i.cancel_at is null
     and (i.po_line_id is null or exists (select 1 from public.lsx_po_line k where k.lsx_code = c and k.line_id = i.po_line_id));
  update public.items n set parent_id = pn.id
    from public.items o join public.items po_ on po_.id = o.parent_id
    join public.items pn on pn.lsx = c and pn.po = po_.po and pn.item_no = po_.item_no and pn.part_code = po_.part_code
   where n.lsx = c and o.lsx = x.code and n.po = o.po and n.item_no = o.item_no and n.part_code = o.part_code;
  cd := array(select s.stage from public.lsx_lich s where s.lsx_code = x.code group by s.stage order by min(s.seq), s.stage);
  if cardinality(cd) > 0 then perform public.lsx_xep_ghi(c, cd); end if;
  perform public.lsx_vuot_ghi(c, p);
  perform public.lsx_log_add(c, 'TAO', 'Chuyển từ lệnh mẫu ' || x.code);
  perform public.lsx_log_add(x.code, 'CHUYEN_L', 'Đã tạo lệnh ' || c);
  return r;
end $function$;

insert into public.app_migrations (version, name) values ('0043', 'lsx_khoa_dong') on conflict (version) do nothing;
notify pgrst, 'reload schema';
