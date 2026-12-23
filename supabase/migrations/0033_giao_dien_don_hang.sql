-- =====================================================================
-- 0033_giao_dien_don_hang · Chạy SAU 0032. Một giao dịch, chạy lại an toàn. Không sửa file 0000–0032.
--   · Bật / tắt phân hệ con "Báo giá" (app_settings 'sub_modules', mặc định tắt; chỉ quản trị viên đổi). Dữ liệu và hàm giữ nguyên.
--   · Nhiều người liên hệ của khách hàng; hồ sơ khách hàng 360°.
--   · BBGH giao khách: lưu nháp, thông tin vận chuyển. Dựng lại bbgh_save, bbgh_list, bbgh_get, bb_row.
-- =====================================================================
do $mig$
declare v text := '0033'; nm text := 'giao_dien_don_hang'; old record; ck text;
  b text := $m0033$
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0032') then
    raise exception 'Thiếu 0032_don_hang: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- 1. Phân hệ con
insert into public.app_settings (key, value, updated_at) values ('sub_modules', '{"bao_gia": false}', now()) on conflict (key) do nothing;

create or replace function public.sub_modules() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return coalesce((select value from public.app_settings where key = 'sub_modules'), '{}'::jsonb);
end $$;
create or replace function public.sub_module_put(p_key text, p_on boolean) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_admin();
  if p_key <> 'bao_gia' then raise exception 'Phân hệ con không hợp lệ'; end if;
  update public.app_settings set value = value || jsonb_build_object(p_key, coalesce(p_on, false)), updated_at = now() where key = 'sub_modules';
  perform public.dh_log_add('cfg', 0, case when p_on then 'Bật phân hệ Báo giá' else 'Tắt phân hệ Báo giá' end);
end $$;
create or replace function public.quote_locked_chk() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not coalesce((select (value ->> 'bao_gia')::boolean from public.app_settings where key = 'sub_modules'), false) then
    raise exception 'Phân hệ Báo giá đang tạm chưa dùng (quản trị viên bật lại trong Thiết lập đơn hàng)';
  end if;
  return new;
end $$;
drop trigger if exists quote_locked_chk on public.quote;
create trigger quote_locked_chk before insert or update on public.quote for each row execute function public.quote_locked_chk();

-- 2. Người liên hệ của khách hàng
create table if not exists public.customer_contact (
  id          bigint generated always as identity primary key,
  customer_id bigint not null references public.customer(id) on delete cascade,
  seq         int not null default 1,
  name        text not null check (btrim(name) <> ''),
  title       text, phone text, email text
);
create index if not exists customer_contact_idx on public.customer_contact (customer_id, seq);
alter table public.customer_contact enable row level security;
revoke all on public.customer_contact from public, anon, authenticated;
insert into public.customer_contact (customer_id, name, phone, email)
select k.id, k.contact, k.phone, k.email from public.customer k
 where btrim(coalesce(k.contact, '')) <> '' and not exists (select 1 from public.customer_contact c where c.customer_id = k.id);

create or replace function public.kh_contacts() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('po.x');
  return coalesce((select jsonb_agg(to_jsonb(c) order by c.customer_id, c.seq, c.id) from public.customer_contact c), '[]'::jsonb);
end $$;
-- p_list = [{name, title, phone, email}] theo thứ tự; thay toàn bộ
create or replace function public.kh_contacts_put(p_customer bigint, p_list jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare e jsonb; i int := 0;
begin
  perform public.dh_need('po.t', 'po.s');
  if not exists (select 1 from public.customer where id = p_customer) then raise exception 'Không tìm thấy khách hàng'; end if;
  if jsonb_typeof(p_list) is distinct from 'array' or jsonb_array_length(p_list) > 50 then raise exception 'Danh sách người liên hệ không hợp lệ'; end if;
  delete from public.customer_contact where customer_id = p_customer;
  for e in select x from jsonb_array_elements(p_list) x loop
    i := i + 1;
    if public.v8_trim(e ->> 'name') = '' then raise exception 'Người liên hệ %: chưa nhập tên', i; end if;
    insert into public.customer_contact (customer_id, seq, name, title, phone, email)
    values (p_customer, i, public.v8_trim(e ->> 'name'), nullif(public.v8_trim(e ->> 'title'), ''),
            nullif(public.v8_trim(e ->> 'phone'), ''), nullif(public.v8_trim(e ->> 'email'), ''));
  end loop;
  -- người đầu danh sách cũng là "người liên hệ" trên hồ sơ khách (dùng cho in BBGH)
  update public.customer k set (contact, phone, email) = (select c.name, c.phone, c.email from public.customer_contact c
    where c.customer_id = p_customer order by c.seq limit 1) where k.id = p_customer;
  perform public.dh_log_add('kh_cus', p_customer, 'Sửa người liên hệ', i || ' người');
end $$;

-- Hồ sơ khách 360°: trao đổi, hồ sơ đính kèm, BBGH của mọi PO (PO, đợt giao đã có ở po_list / giao_hang_list)
create or replace function public.kh_ho_so(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare bb boolean;
begin
  perform public.dh_need('po.x');
  bb := public.can_do('bbgh.x');
  return jsonb_build_object(
    'comms', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'content', c.content, 'at', c.at, 'by_name', c.by_name, 'po_id', p.id, 'po_no', p.po_no) order by c.id desc)
        from public.po_comm c join public.po p on p.id = c.po_id where p.customer_id = p_id), '[]'::jsonb),
    'files', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'path', f.path, 'url', f.url, 'name', f.name, 'size', f.size,
          'at', f.created_at, 'by_name', f.created_name, 'mine', false, 'po_id', p.id, 'po_no', p.po_no) order by f.id desc)
        from public.dh_file f
        join public.po p on (f.ent = 'po' and f.ent_id = p.id)
          or (f.ent = 'bb' and f.ent_id in (select n.id from public.bb_note n where n.po_id = p.id and n.status <> 'NHAP'))
       where p.customer_id = p_id), '[]'::jsonb),
    'notes', case when bb then coalesce((select jsonb_agg(public.bb_row(n) order by n.id desc) from public.bb_note n join public.po p on p.id = n.po_id
        where p.customer_id = p_id and n.status <> 'NHAP'), '[]'::jsonb) else '[]'::jsonb end);
end $$;

-- 3. BBGH: nháp + vận chuyển
alter table public.bb_note add column if not exists truck_no text;
alter table public.bb_note add column if not exists driver text;
alter table public.bb_note add column if not exists receiver text;
alter table public.bb_note add column if not exists place text;
alter table public.bb_note drop constraint if exists bb_note_status_check;
alter table public.bb_note add constraint bb_note_status_check check (status in ('NHAP', 'CHO_KT', 'CHO_DUYET', 'DA_DUYET', 'TRA_LAI', 'HUY'));

create or replace function public.bb_row(n public.bb_note) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', n.id, 'doc_no', n.doc_no, 'status', n.status, 'deliver_date', n.deliver_date, 'note', n.note,
    'po_id', n.po_id, 'po_no', p.po_no, 'plant', p.plant, 'customer_name', k.name, 'customer_id', k.id, 'node_id', k.node_id,
    'truck_no', n.truck_no, 'driver', n.driver, 'receiver', n.receiver, 'place', n.place,
    'n_files', (select count(*) from public.dh_file f where f.ent = 'bb' and f.ent_id = n.id),
    'items', coalesce((select jsonb_agg(jsonb_build_object('name', l.name, 'unit', l.unit, 'qty', bl.qty) order by l.seq)
        from public.bb_note_line bl join public.po_line l on l.id = bl.po_line_id where bl.note_id = n.id), '[]'::jsonb), 'delivery_id', n.delivery_id, 'batch_no', d.no, 'batch_due', d.due,
    'reject_reason', n.reject_reason, 'created_name', n.created_name, 'created_at', n.created_at, 'checked_name', n.checked_name,
    'checked_at', n.checked_at, 'approved_name', n.approved_name, 'approved_at', n.approved_at,
    'qty', (select sum(qty) from public.bb_note_line where note_id = n.id),
    'mine', n.created_by is not distinct from auth.uid(),
    'can_check', n.status = 'CHO_KT' and public.bb_can_kt() and n.created_by is distinct from auth.uid(),
    'can_approve', n.status = 'CHO_DUYET' and public.bb_can_duyet(p.plant) and n.created_by is distinct from auth.uid(),
    'can_edit', n.status in ('NHAP', 'CHO_KT', 'TRA_LAI') and public.can_do('bbgh.lap') and n.created_by is not distinct from auth.uid())
    from public.po p join public.customer k on k.id = p.customer_id join public.po_delivery d on d.id = n.delivery_id
   where p.id = n.po_id
$$;

create or replace function public.bbgh_list(p_status text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('bbgh.x');
  return coalesce((select jsonb_agg(public.bb_row(n) order by n.id desc) from public.bb_note n
                    where n.kind = 'KHACH' and (n.status <> 'NHAP' or n.created_by is not distinct from auth.uid()) and (coalesce(p_status, '') = '' or n.status = p_status)), '[]'::jsonb);
end $$;
create or replace function public.bbgh_get(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare n public.bb_note;
begin
  perform public.dh_need('bbgh.x');
  select * into n from public.bb_note where id = p_id and kind = 'KHACH';
  if not found then raise exception 'Không tìm thấy BBGH'; end if;
  return public.bb_row(n) || jsonb_build_object(
    'lines', coalesce((select jsonb_agg(jsonb_build_object('line_id', l.id, 'seq', l.seq, 'name', l.name, 'code', l.code, 'unit', l.unit, 'qty', bl.qty, 'po_qty', l.qty,
        'before', (select coalesce(sum(b2.qty), 0) from public.bb_note_line b2 join public.bb_note n2 on n2.id = b2.note_id
                    where b2.po_line_id = l.id and n2.status = 'DA_DUYET' and n2.id <> p_id and (n.approved_at is null or n2.approved_at < n.approved_at))) order by l.seq)
                 from public.bb_note_line bl join public.po_line l on l.id = bl.po_line_id where bl.note_id = p_id), '[]'::jsonb),
    'customer', (select jsonb_build_object('name', k.name, 'code', k.code, 'tax_code', k.tax_code, 'address', k.address, 'contact', k.contact, 'phone', k.phone)
                   from public.po x join public.customer k on k.id = x.customer_id where x.id = n.po_id),
    'files', public.dh_files('bb', p_id), 'logs', public.dh_logs('bb', p_id, false));
end $$;

-- p.draft = true: lưu nháp (không giữ chỗ số lượng)
create or replace function public.bbgh_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := (p ->> 'id')::bigint; old public.bb_note; d public.po_delivery; x public.po; e jsonb; l public.po_line;
        q numeric; conlai numeric; plan_ numeric; no_ text := public.v8_trim(p ->> 'doc_no'); dd date;
        nhap boolean := coalesce((p ->> 'draft')::boolean, false); st text;
begin
  perform public.dh_need('bbgh.lap');
  select * into d from public.po_delivery where id = (p ->> 'delivery_id')::bigint;
  if not found then raise exception 'Chưa chọn đợt giao'; end if;
  select * into x from public.po where id = d.po_id for update;           -- khóa PO: hai người lập cùng lúc không vượt
  if x.status_manual is not null then raise exception 'PO đang tạm dừng hoặc đã hủy, không lập BBGH'; end if;
  if no_ = '' then raise exception 'Chưa nhập số chứng từ'; end if;
  dd := public.dh_date(p ->> 'deliver_date', 'Ngày giao');
  if dd is null then raise exception 'Chưa nhập ngày giao'; end if;
  if dd > public.v8_today() then raise exception 'Ngày giao không được sau hôm nay'; end if;
  if v_id is not null then
    select * into old from public.bb_note where id = v_id and kind = 'KHACH' for update;
    if not found then raise exception 'Không tìm thấy BBGH'; end if;
    if old.status not in ('NHAP', 'CHO_KT', 'TRA_LAI') then raise exception 'BBGH đã qua kiểm tra / đã duyệt, không sửa được'; end if;
    if old.created_by is distinct from auth.uid() then raise exception 'Chỉ người lập được sửa BBGH'; end if;
    if old.po_id <> x.id then raise exception 'Không đổi PO của BBGH đã lập'; end if;
  end if;
  if exists (select 1 from public.bb_note n where n.kind = 'KHACH' and n.status <> 'HUY' and lower(btrim(n.doc_no)) = lower(no_) and n.id is distinct from v_id) then
    raise exception 'Số chứng từ “%” đã có', no_;
  end if;
  -- biên bản đang chờ kiểm tra không quay về nháp
  st := case when nhap and coalesce(old.status, 'NHAP') in ('NHAP', 'TRA_LAI') then 'NHAP' else 'CHO_KT' end;
  if v_id is null then
    insert into public.bb_note (status, doc_no, po_id, delivery_id, deliver_date, note, created_by, created_name)
    values (st, no_, x.id, d.id, dd, nullif(public.v8_trim(p ->> 'note'), ''), auth.uid(), public.cfg_me()) returning id into v_id;
    perform public.dh_log_add('bb', v_id, case st when 'NHAP' then 'Lưu nháp' else 'Lập BBGH, gửi kiểm tra' end, no_);
  else
    update public.bb_note set doc_no = no_, delivery_id = d.id, deliver_date = dd, note = nullif(public.v8_trim(p ->> 'note'), ''),
           status = st, reject_reason = null, checked_at = null, checked_by = null, checked_name = null where id = v_id;
    delete from public.bb_note_line where note_id = v_id;
    perform public.dh_log_add('bb', v_id, case when st = 'NHAP' then 'Lưu nháp' when old.status = 'CHO_KT' then 'Sửa' else 'Gửi kiểm tra' end, no_);
  end if;
  update public.bb_note set truck_no = nullif(public.v8_trim(p ->> 'truck_no'), ''), driver = nullif(public.v8_trim(p ->> 'driver'), ''),
         receiver = nullif(public.v8_trim(p ->> 'receiver'), ''), place = nullif(public.v8_trim(p ->> 'place'), '') where id = v_id;
  for e in select z from jsonb_array_elements(case when jsonb_typeof(p -> 'lines') = 'array' then p -> 'lines' else '[]'::jsonb end) z loop
    q := public.dh_num(e ->> 'qty', 'Số lượng giao');
    continue when q is null or q = 0;
    select * into l from public.po_line where id = (e ->> 'line_id')::bigint and po_id = x.id;
    if not found then raise exception 'Hạng mục không thuộc PO này'; end if;
    select qty into plan_ from public.po_delivery_line where delivery_id = d.id and line_id = l.id;
    if not found then raise exception 'Hạng mục “%” không có trong đợt giao này', l.name; end if;
    conlai := l.qty - public.bb_noted(l.id, null, v_id);
    if q > conlai then raise exception 'Hạng mục “%”: giao % vượt số còn lại của PO (%)', l.name, q, conlai; end if;
    conlai := plan_ - public.bb_noted(l.id, d.id, v_id);
    if q > conlai then raise exception 'Hạng mục “%”: giao % vượt số còn lại của đợt % (%)', l.name, q, d.no, conlai; end if;
    insert into public.bb_note_line (note_id, po_line_id, qty) values (v_id, l.id, q);
  end loop;
  if st <> 'NHAP' and not exists (select 1 from public.bb_note_line where note_id = v_id) then raise exception 'BBGH chưa có số lượng giao'; end if;
  if (select count(*) <> count(distinct po_line_id) from public.bb_note_line where note_id = v_id) then raise exception 'Hạng mục bị lặp'; end if;
  return jsonb_build_object('id', v_id);
end $$;

do $$ declare f regprocedure; names text[] := array['sub_modules', 'sub_module_put', 'kh_contacts', 'kh_contacts_put', 'kh_ho_so', 'bbgh_save', 'bbgh_list', 'bbgh_get'];
  internal text[] := array['bb_row', 'quote_locked_chk'];
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(names || internal) loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(names) loop
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0033$;
begin
  if to_regclass('public.app_migrations') is null then raise exception 'Chưa có bảng app_migrations: chạy 0000_baseline.sql trước'; end if;
  perform pg_advisory_xact_lock(hashtext('public.app_migrations'));
  ck := md5(replace(b, chr(13), ''));
  select m.name, m.checksum into old from public.app_migrations m where m.version = v;
  if found then
    if old.name is distinct from nm then
      raise exception 'Số % trên máy chủ này đã dùng cho bản “%” nên “%” chưa được chạy. Không có gì thay đổi — báo người lập trình cấp số mới.', v, old.name, nm; end if;
    if old.checksum is distinct from ck then
      raise exception 'Bản % (%) đã chạy có nội dung khác file này. Không có gì thay đổi — báo người lập trình trước khi chạy tiếp.', v, nm; end if;
    raise notice 'Bỏ qua % (%): đã chạy', v, nm;
    return;
  end if;
  execute b;
  insert into public.app_migrations (version, name, checksum) values (v, nm, ck);
  raise notice 'Đã chạy % (%)', v, nm;
end $mig$;
