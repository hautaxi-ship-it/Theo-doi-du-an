-- =====================================================================
-- 0007_esign · nguồn: sql/supabase_patch_esign.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0007 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0007'; nm text := 'esign'; old text;
  b text := $m0007$
-- =====================================================================
-- KÝ E-SIGN CHO BBGH · Baocaotiendo SG · 11/12/2026
-- Chạy SAU supabase_patch_quan_ly.sql (V11). Một giao dịch, chạy lại nhiều lần an toàn. KHÔNG đổi dữ liệu hiện có.
--
-- Ký = đóng dấu ẢNH CHỮ KÝ; xác thực bằng phiên đăng nhập. PDF đã ký được dựng ở máy (PDF gốc + ảnh chữ ký).
--   1. Bucket Storage riêng tư 'esign':  sig/<user id>/chu-ky.png  (ảnh chữ ký gốc: chỉ chủ tài khoản đọc/ghi)
--                                       req/<id hồ sơ>/goc.pdf      (PDF trình ký: người tạo ghi khi hồ sơ còn Nháp)
--                                       req/<id hồ sơ>/ky-<user id>.png (bản chép chữ ký khi ký: chính người ký, lúc đang chờ ký)
--      Đọc req/<id>/*: người tạo, người ký (sau khi gửi), quản trị viên.
--   2. Bảng esign_profile / esign_req / esign_signer / esign_box / esign_log (RLS bật, KHÔNG cấp quyền bảng: chỉ qua RPC).
--   3. RPC (security definer, search_path cố định, chỉ authenticated): esign_users, esign_bbgh_list, esign_bbgh, esign_create,
--      esign_send, esign_list, esign_get, esign_sign, esign_refuse, esign_cancel, esign_my_sig, esign_sig_set.
--   Quyền: tạo hồ sơ = có tab "Ký E-Sign" (profiles.perms.tabs chứa 'esign', hoặc nhóm công đoạn có tab đó; quản trị luôn có);
--   người ký phải có tab đó. Vai trò Quản lý: KHÔNG tạo / hủy hồ sơ; chỉ ký / từ chối hồ sơ được giao cho chính mình
--   (bảng esign_* không nằm trong danh sách chặn ghi của bản vá quan_ly; RPC tự chặn phần còn lại).
--   Trạng thái: nhap (Nháp) → dang_ky (Đang ký) → hoan_tat (Hoàn tất) | tu_choi (Bị từ chối) | da_huy (Đã hủy).
-- =====================================================================

do $$ begin
  if to_regclass('storage.objects') is null or to_regclass('storage.buckets') is null then
    raise exception 'Chưa có Supabase Storage (bảng storage.objects / storage.buckets). Bật Storage cho project rồi chạy lại file này.';
  end if;
  if to_regprocedure('public.is_manager()') is null then
    raise exception 'Chưa chạy supabase_patch_quan_ly.sql. Chạy các bản vá V11 trước rồi chạy lại file này.';
  end if;
end $$;

-- 1. Bucket riêng tư (≤ 10 MB/tệp, chỉ PDF và PNG)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('esign', 'esign', false, 10485760, array['application/pdf', 'image/png'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- 2. Bảng
create table if not exists public.esign_profile (
  user_id    uuid primary key references public.profiles(id) on delete cascade,
  sig_path   text,
  sig_type   text,
  sig_size   integer,
  sig_w      integer,
  sig_h      integer,
  show_info  boolean not null default true,
  updated_at timestamptz not null default now()
);
create table if not exists public.esign_req (
  id           bigint generated always as identity primary key,
  client_id    uuid unique,
  title        text not null check (length(title) between 1 and 200),
  note         text check (length(note) <= 2000),
  bbgh_id      bigint references public.bbgh_log(id) on delete set null,
  bbgh_no      text,
  mode         text not null default 'seq' check (mode in ('seq', 'par')),
  status       text not null default 'nhap' check (status in ('nhap', 'dang_ky', 'hoan_tat', 'tu_choi', 'da_huy')),
  due_date     date,
  pdf_path     text,
  pdf_pages    integer not null default 1 check (pdf_pages between 1 and 200),
  created_by   uuid not null,
  created_name text,
  created_at   timestamptz not null default now(),
  sent_at      timestamptz,
  done_at      timestamptz,
  reason       text
);
create index if not exists esign_req_by on public.esign_req (created_by, id desc);
create table if not exists public.esign_signer (
  req_id    bigint not null references public.esign_req(id) on delete cascade,
  user_id   uuid not null,
  ord       integer not null,
  full_name text,
  color     text,
  status    text not null default 'cho' check (status in ('cho', 'da_ky', 'tu_choi')),
  signed_at timestamptz,
  show_info boolean,
  sig_path  text,
  reason    text,
  primary key (req_id, user_id)
);
create index if not exists esign_signer_user on public.esign_signer (user_id, req_id desc);
create table if not exists public.esign_box (
  id      bigint generated always as identity primary key,
  req_id  bigint not null references public.esign_req(id) on delete cascade,
  user_id uuid not null,
  page    integer not null check (page >= 1),
  x numeric not null, y numeric not null, w numeric not null, h numeric not null,
  check (x >= 0 and y >= 0 and w >= 0.02 and h >= 0.02 and x + w <= 1.0001 and y + h <= 1.0001)
);
create index if not exists esign_box_req on public.esign_box (req_id);
create table if not exists public.esign_log (
  id        bigint generated always as identity primary key,
  req_id    bigint not null references public.esign_req(id) on delete cascade,
  at        timestamptz not null default now(),
  user_id   uuid,
  user_name text,
  action    text not null,
  detail    text
);
create index if not exists esign_log_req on public.esign_log (req_id, id);

do $$ declare t text;
begin
  foreach t in array array['esign_profile', 'esign_req', 'esign_signer', 'esign_box', 'esign_log'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
  end loop;
end $$;

-- 3. Hàm nội bộ
create or replace function public.esign_name(p_uid uuid) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(nullif(public.v8_trim(p.full_name), ''), split_part(p.email, '@', 1), 'Không rõ') from public.profiles p where p.id = p_uid
$$;

-- Tài khoản có tab "Ký E-Sign" (giống permsOf của giao diện: quản trị luôn có; quản lý không ghi perms.tabs = mọi tab;
-- nhân viên: perms.tabs (khi còn quyền theo vai trò) hoặc tab của nhóm công đoạn được gán).
create or replace function public.esign_tab(p_uid uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((
    select case
      when coalesce(p.locked, false) then false
      when p.role = 'admin' then true
      else (
        case when jsonb_typeof(p.perms -> 'tabs') = 'array' then (p.perms -> 'tabs') ? 'esign' else p.role = 'manager' end
        and (p.role = 'manager' or jsonb_typeof(p.perms -> 'groups') is distinct from 'object'
             or not exists (select 1 from jsonb_each(p.perms -> 'groups'))
             or cardinality(coalesce(p.stages, '{}')) > 0 or nullif(p.stage, '') is not null)
      ) or (p.role <> 'manager' and jsonb_typeof(p.perms -> 'groups') = 'object'
            and exists (select 1 from jsonb_each(p.perms -> 'groups') g where jsonb_typeof(g.value -> 'tabs') = 'array' and (g.value -> 'tabs') ? 'esign'))
    end
    from public.profiles p where p.id = p_uid), false)
$$;

create or replace function public.esign_can_create() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select auth.uid() is not null and not public.is_manager() and public.esign_tab(auth.uid())
$$;

-- Xem được hồ sơ: quản trị, người tạo, người ký (sau khi đã gửi)
create or replace function public.esign_can_read(p_id bigint) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select auth.uid() is not null and (
    public.is_admin()
    or exists (select 1 from public.esign_req r where r.id = p_id and r.created_by = auth.uid())
    or exists (select 1 from public.esign_signer s join public.esign_req r on r.id = s.req_id
                where s.req_id = p_id and s.user_id = auth.uid() and r.status <> 'nhap'))
$$;

-- Đến lượt ký: hồ sơ đang ký, người ký đang chờ; tuần tự thì phải là người chờ có thứ tự nhỏ nhất
create or replace function public.esign_turn(p_id bigint, p_uid uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from public.esign_req r join public.esign_signer s on s.req_id = r.id and s.user_id = p_uid
     where r.id = p_id and r.status = 'dang_ky' and s.status = 'cho'
       and (r.mode = 'par' or s.ord = (select min(s2.ord) from public.esign_signer s2 where s2.req_id = r.id and s2.status = 'cho')))
$$;

create or replace function public.esign_obj_exists(p_name text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from storage.objects o where o.bucket_id = 'esign' and o.name = p_name)
$$;

-- Chính sách Storage: đọc / ghi theo đường dẫn
create or replace function public.esign_obj_read(p_name text) returns boolean
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare a text := split_part(p_name, '/', 1); b text := split_part(p_name, '/', 2);
begin
  if auth.uid() is null or p_name is null then return false; end if;
  if a = 'sig' then return b = auth.uid()::text; end if;
  if a = 'req' and b ~ '^\d{1,18}$' then return public.esign_can_read(b::bigint); end if;
  return false;
end $$;

create or replace function public.esign_obj_write(p_name text) returns boolean
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare a text := split_part(p_name, '/', 1); b text := split_part(p_name, '/', 2); c text := split_part(p_name, '/', 3);
begin
  if auth.uid() is null or p_name is null or split_part(p_name, '/', 4) <> '' then return false; end if;
  if exists (select 1 from public.profiles p where p.id = auth.uid() and coalesce(p.locked, false)) then return false; end if;
  if a = 'sig' then return b = auth.uid()::text and c = 'chu-ky.png'; end if;
  if a = 'req' and b ~ '^\d{1,18}$' then
    if c = 'goc.pdf' then
      return exists (select 1 from public.esign_req r where r.id = b::bigint and r.created_by = auth.uid() and r.status = 'nhap');
    end if;
    if c = 'ky-' || auth.uid()::text || '.png' then
      return exists (select 1 from public.esign_signer s join public.esign_req r on r.id = s.req_id
                      where s.req_id = b::bigint and s.user_id = auth.uid() and s.status = 'cho' and r.status = 'dang_ky');
    end if;
  end if;
  return false;
end $$;

drop policy if exists "esign doc" on storage.objects;
drop policy if exists "esign them" on storage.objects;
drop policy if exists "esign sua" on storage.objects;
drop policy if exists "esign xoa" on storage.objects;
create policy "esign doc" on storage.objects for select to authenticated
  using (bucket_id = 'esign' and public.esign_obj_read(name));
create policy "esign them" on storage.objects for insert to authenticated
  with check (bucket_id = 'esign' and public.esign_obj_write(name));
create policy "esign sua" on storage.objects for update to authenticated
  using (bucket_id = 'esign' and public.esign_obj_write(name)) with check (bucket_id = 'esign' and public.esign_obj_write(name));
create policy "esign xoa" on storage.objects for delete to authenticated
  using (bucket_id = 'esign' and split_part(name, '/', 1) = 'sig' and split_part(name, '/', 2) = auth.uid()::text);

create or replace function public.esign_log_add(p_id bigint, p_action text, p_detail text default null) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.esign_log (req_id, user_id, user_name, action, detail) values (p_id, auth.uid(), public.esign_name(auth.uid()), p_action, p_detail)
$$;

create or replace function public.esign_vn(t timestamptz) returns text
language sql stable set search_path = public, pg_temp as $$ select to_char(t at time zone 'Asia/Ho_Chi_Minh', 'DD/MM/YYYY HH24:MI') $$;

create or replace function public.esign_status_text(s text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select case s when 'nhap' then 'Nháp' when 'dang_ky' then 'Đang ký' when 'hoan_tat' then 'Hoàn tất'
                when 'tu_choi' then 'Bị từ chối' when 'da_huy' then 'Đã hủy' else s end
$$;

-- Kiểm hồ sơ còn ký được (đã khóa dòng) — báo đúng tình trạng
create or replace function public.esign_need_open(r public.esign_req) returns void
language plpgsql stable set search_path = public, pg_temp as $$
begin
  if r.status = 'nhap' then raise exception 'Hồ sơ chưa được gửi trình ký'; end if;
  if r.status = 'hoan_tat' then raise exception 'Hồ sơ đã hoàn tất ký, không cần thao tác thêm'; end if;
  if r.status = 'tu_choi' then raise exception 'Hồ sơ đã bị từ chối, không ký tiếp được. Liên hệ người tạo để lập hồ sơ mới'; end if;
  if r.status = 'da_huy' then raise exception 'Hồ sơ đã bị hủy, không ký tiếp được'; end if;
end $$;

create or replace function public.esign_need_turn(r public.esign_req, s public.esign_signer) returns void
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare w record;
begin
  if s.status = 'da_ky' then raise exception 'Bạn đã ký hồ sơ này lúc %', public.esign_vn(s.signed_at); end if;
  if s.status = 'tu_choi' then raise exception 'Bạn đã từ chối hồ sơ này'; end if;
  if r.mode = 'seq' and not public.esign_turn(r.id, s.user_id) then
    select x.full_name, x.ord into w from public.esign_signer x where x.req_id = r.id and x.status = 'cho' order by x.ord limit 1;
    raise exception 'Chưa đến lượt bạn ký: hồ sơ ký tuần tự, đang chờ % (thứ tự %) ký trước', coalesce(w.full_name, '?'), w.ord;
  end if;
end $$;

-- 4. RPC
-- Người ký có thể chọn (có tab Ký E-Sign, không bị khóa)
create or replace function public.esign_users(p_q text default null, p_limit int default 50) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare q text := public.v8_norm(public.v8_trim(p_q)); lim int := least(greatest(coalesce(p_limit, 50), 1), 200);
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.esign_can_create() then raise exception 'Bạn chưa được cấp quyền tạo hồ sơ trình ký (tab Ký E-Sign)'; end if;
  return coalesce((select jsonb_agg(x order by x ->> 'name') from (
    select jsonb_build_object('id', p.id, 'name', public.esign_name(p.id), 'code', split_part(p.email, '@', 1), 'role', p.role) x
      from public.profiles p
     where not coalesce(p.locked, false) and public.esign_tab(p.id)
       and (q = '' or public.v8_norm(coalesce(p.full_name, '') || ' ' || coalesce(p.email, '')) like '%' || replace(replace(q, '%', '\%'), '_', '\_') || '%')
     order by public.esign_name(p.id) limit lim) z), '[]'::jsonb);
end $$;

-- BBGH đã lập (mới nhất trước) để chọn trình ký
create or replace function public.esign_bbgh_list(p_q text default null, p_limit int default 30) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare q text := public.v8_norm(public.v8_trim(p_q)); lim int := least(greatest(coalesce(p_limit, 30), 1), 100);
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.esign_can_create() then raise exception 'Bạn chưa được cấp quyền tạo hồ sơ trình ký (tab Ký E-Sign)'; end if;
  return coalesce((select jsonb_agg(x order by (x ->> 'id')::bigint desc) from (
    select jsonb_build_object('id', b.id, 'no', b.no, 'bb_date', b.bb_date, 'rcv_name', b.rcv_name, 'n', b.n, 'total', b.total,
                              'created_at', b.created_at, 'by_name', public.esign_name(b.created_by),
                              'n_req', (select count(*) from public.esign_req r where r.bbgh_id = b.id and r.status <> 'da_huy')) x
      from public.bbgh_log b
     where q = '' or public.v8_norm(coalesce(b.no, '') || ' ' || coalesce(b.rcv_name, '')) like '%' || replace(replace(q, '%', '\%'), '_', '\_') || '%'
     order by b.id desc limit lim) z), '[]'::jsonb);
end $$;

-- Một BBGH + dòng hàng (đủ dựng lại PDF): tên / PO / mục lấy từ items (chi tiết đã xóa thì chỉ còn mã)
create or replace function public.esign_bbgh(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare b public.bbgh_log; ok boolean;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  ok := public.esign_can_create() or exists (select 1 from public.esign_req r where r.bbgh_id = p_id and public.esign_can_read(r.id));
  if not ok then raise exception 'Bạn không có quyền xem biên bản này'; end if;
  select * into b from public.bbgh_log where id = p_id;
  if not found then raise exception 'Không tìm thấy BBGH (có thể đã bị xóa)'; end if;
  return jsonb_build_object('id', b.id, 'no', b.no, 'bb_date', b.bb_date, 'rcv_name', b.rcv_name, 'n', b.n, 'total', b.total,
    'created_at', b.created_at, 'by_name', public.esign_name(b.created_by),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'lsx', coalesce(i.lsx, e ->> 'lsx', ''), 'po', coalesce(i.po, ''), 'code', coalesce(i.part_code, e ->> 'code', ''),
        'name', coalesce(i.part_name, ''), 'item', coalesce(i.item_no::text, ''), 'qty', (e ->> 'qty')::numeric) order by o)
      from jsonb_array_elements(case when jsonb_typeof(b.rows) = 'array' then b.rows else '[]'::jsonb end) with ordinality t(e, o)
      left join public.items i on i.id::text = e ->> 'item_id'), '[]'::jsonb));
end $$;

-- Tạo hồ sơ (Nháp). p = {client_id, title, note, due_date, mode:'seq'|'par', bbgh_id, pages,
--                        signers:[{user_id, color, boxes:[{page,x,y,w,h}]}]} → {id, pdf_path}
create or replace function public.esign_create(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare cid uuid; rid bigint; t text; nt text; md text; dd date; bid bigint; bno text; pg int; sg jsonb; bx jsonb;
        u uuid; o int := 0; nb int; seen uuid[] := '{}'; x numeric; y numeric; w numeric; h numeric; bp int; col text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if public.is_manager() then raise exception 'Vai trò Quản lý chỉ ký hồ sơ được giao, không tạo hồ sơ trình ký'; end if;
  if not public.esign_tab(auth.uid()) then raise exception 'Bạn chưa được cấp quyền tạo hồ sơ trình ký (tab Ký E-Sign). Liên hệ quản trị viên'; end if;
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Dữ liệu hồ sơ không hợp lệ'; end if;
  if coalesce(p ->> 'client_id', '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    cid := (p ->> 'client_id')::uuid;
    select r.id into rid from public.esign_req r where r.client_id = cid and r.created_by = auth.uid();
    if found then return jsonb_build_object('id', rid, 'pdf_path', 'req/' || rid || '/goc.pdf', 'dup', true); end if;
  end if;
  t := public.v8_trim(p ->> 'title');
  if t = '' then raise exception 'Nhập tiêu đề hồ sơ trình ký'; end if;
  if length(t) > 200 then raise exception 'Tiêu đề tối đa 200 ký tự'; end if;
  nt := nullif(public.v8_trim(p ->> 'note'), '');
  if length(nt) > 2000 then raise exception 'Ghi chú tối đa 2.000 ký tự'; end if;
  md := coalesce(p ->> 'mode', 'seq');
  if md not in ('seq', 'par') then raise exception 'Kiểu ký không hợp lệ (chỉ tuần tự hoặc song song)'; end if;
  if coalesce(p ->> 'due_date', '') <> '' then
    if p ->> 'due_date' !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'Hạn ký không hợp lệ (định dạng ngày)'; end if;
    dd := (p ->> 'due_date')::date;
    if dd < (now() at time zone 'Asia/Ho_Chi_Minh')::date then raise exception 'Hạn ký phải từ hôm nay trở đi'; end if;
  end if;
  if coalesce(p ->> 'bbgh_id', '') !~ '^\d{1,18}$' then raise exception 'Chọn biên bản giao nhận hàng cần trình ký'; end if;
  bid := (p ->> 'bbgh_id')::bigint;
  select b.no into bno from public.bbgh_log b where b.id = bid;
  if not found then raise exception 'Không tìm thấy BBGH đã chọn (có thể đã bị xóa). Chọn lại biên bản'; end if;
  if coalesce(p ->> 'pages', '') !~ '^\d{1,3}$' or (p ->> 'pages')::int not between 1 and 200 then raise exception 'Số trang PDF không hợp lệ'; end if;
  pg := (p ->> 'pages')::int;
  if jsonb_typeof(p -> 'signers') is distinct from 'array' or jsonb_array_length(p -> 'signers') = 0 then
    raise exception 'Chọn ít nhất một người ký';
  end if;
  if jsonb_array_length(p -> 'signers') > 20 then raise exception 'Mỗi hồ sơ tối đa 20 người ký'; end if;

  insert into public.esign_req (client_id, title, note, bbgh_id, bbgh_no, mode, due_date, pdf_pages, created_by, created_name)
  values (cid, t, nt, bid, bno, md, dd, pg, auth.uid(), public.esign_name(auth.uid())) returning id into rid;
  update public.esign_req set pdf_path = 'req/' || rid || '/goc.pdf' where id = rid;

  for sg in select e from jsonb_array_elements(p -> 'signers') e loop
    o := o + 1;
    if coalesce(sg ->> 'user_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Người ký thứ % không hợp lệ', o;
    end if;
    u := (sg ->> 'user_id')::uuid;
    if u = any(seen) then raise exception 'Người ký % bị chọn trùng', public.esign_name(u); end if;
    seen := seen || u;
    if not exists (select 1 from public.profiles z where z.id = u and not coalesce(z.locked, false)) then
      raise exception 'Người ký thứ % không tồn tại hoặc đã bị khóa', o;
    end if;
    if not public.esign_tab(u) then
      raise exception '% chưa được cấp tab Ký E-Sign nên không ký được. Nhờ quản trị viên cấp quyền hoặc chọn người khác', public.esign_name(u);
    end if;
    col := case when coalesce(sg ->> 'color', '') ~ '^#[0-9a-fA-F]{6}$' then sg ->> 'color' end;
    insert into public.esign_signer (req_id, user_id, ord, full_name, color) values (rid, u, o, public.esign_name(u), col);
    if jsonb_typeof(sg -> 'boxes') is distinct from 'array' or jsonb_array_length(sg -> 'boxes') = 0 then
      raise exception 'Chưa đặt ô ký cho %', public.esign_name(u);
    end if;
    if jsonb_array_length(sg -> 'boxes') > 20 then raise exception 'Mỗi người ký tối đa 20 ô ký'; end if;
    nb := 0;
    for bx in select e from jsonb_array_elements(sg -> 'boxes') e loop
      nb := nb + 1;
      begin
        bp := (bx ->> 'page')::int; x := (bx ->> 'x')::numeric; y := (bx ->> 'y')::numeric; w := (bx ->> 'w')::numeric; h := (bx ->> 'h')::numeric;
      exception when others then raise exception 'Ô ký % của % không hợp lệ', nb, public.esign_name(u);
      end;
      if bp is null or bp < 1 or bp > pg then raise exception 'Ô ký % của % nằm ngoài số trang PDF', nb, public.esign_name(u); end if;
      if x is null or y is null or w is null or h is null or x < 0 or y < 0 or w < 0.02 or h < 0.02 or x + w > 1.0001 or y + h > 1.0001 then
        raise exception 'Ô ký % của % nằm ngoài trang hoặc quá nhỏ', nb, public.esign_name(u);
      end if;
      insert into public.esign_box (req_id, user_id, page, x, y, w, h) values (rid, u, bp, round(x, 5), round(y, 5), round(w, 5), round(h, 5));
    end loop;
  end loop;
  perform public.esign_log_add(rid, 'tao', 'Tạo hồ sơ từ ' || coalesce(bno, 'BBGH') || ' · ' || o || ' người ký ' || case md when 'seq' then 'tuần tự' else 'song song' end);
  return jsonb_build_object('id', rid, 'pdf_path', 'req/' || rid || '/goc.pdf', 'dup', false);
end $$;

-- Chi tiết hồ sơ
create or replace function public.esign_get(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare r public.esign_req; me uuid := auth.uid(); mine public.esign_signer;
begin
  if me is null then raise exception 'Chưa đăng nhập'; end if;
  select * into r from public.esign_req where id = p_id;
  if not found or not public.esign_can_read(p_id) then raise exception 'Không tìm thấy hồ sơ trình ký hoặc bạn không được giao hồ sơ này'; end if;
  select * into mine from public.esign_signer where req_id = p_id and user_id = me;
  return jsonb_build_object(
    'req', jsonb_build_object('id', r.id, 'title', r.title, 'note', r.note, 'bbgh_id', r.bbgh_id, 'bbgh_no', r.bbgh_no, 'mode', r.mode,
           'status', r.status, 'status_text', public.esign_status_text(r.status), 'due_date', r.due_date, 'pdf_path', r.pdf_path,
           'pdf_pages', r.pdf_pages, 'created_by', r.created_by, 'created_name', r.created_name, 'created_at', r.created_at,
           'sent_at', r.sent_at, 'done_at', r.done_at, 'reason', r.reason),
    'signers', coalesce((select jsonb_agg(jsonb_build_object('user_id', s.user_id, 'name', s.full_name, 'ord', s.ord, 'color', s.color,
           'status', s.status, 'signed_at', s.signed_at, 'signed_vn', public.esign_vn(s.signed_at), 'show_info', s.show_info,
           'sig_path', s.sig_path, 'reason', s.reason, 'turn', public.esign_turn(r.id, s.user_id)) order by s.ord)
         from public.esign_signer s where s.req_id = p_id), '[]'::jsonb),
    'boxes', coalesce((select jsonb_agg(jsonb_build_object('user_id', b.user_id, 'page', b.page, 'x', b.x, 'y', b.y, 'w', b.w, 'h', b.h) order by b.id)
         from public.esign_box b where b.req_id = p_id), '[]'::jsonb),
    'log', coalesce((select jsonb_agg(jsonb_build_object('at', l.at, 'at_vn', public.esign_vn(l.at), 'by', l.user_name, 'action', l.action, 'detail', l.detail) order by l.id)
         from public.esign_log l where l.req_id = p_id), '[]'::jsonb),
    'me', jsonb_build_object(
           'creator', r.created_by = me,
           'signer', mine.user_id is not null,
           'my_status', mine.status,
           'can_sign', mine.user_id is not null and public.esign_turn(r.id, me),
           'can_cancel', r.status in ('nhap', 'dang_ky') and (r.created_by = me or public.is_admin()) and not public.is_manager(),
           'can_send', r.status = 'nhap' and r.created_by = me));
end $$;

-- Gửi trình ký (sau khi đã tải PDF gốc lên req/<id>/goc.pdf)
create or replace function public.esign_send(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare r public.esign_req; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into r from public.esign_req where id = p_id for update;
  if not found or r.created_by <> auth.uid() then raise exception 'Chỉ người tạo hồ sơ mới gửi trình ký được'; end if;
  if r.status <> 'nhap' then return public.esign_get(p_id); end if;   -- gửi lặp (rớt mạng): coi như đã gửi
  if not public.esign_obj_exists(r.pdf_path) then raise exception 'Chưa tải được PDF lên máy chủ. Bấm "Tải PDF lên & gửi" để thử lại'; end if;
  select count(*) into n from public.esign_signer where req_id = p_id;
  update public.esign_req set status = 'dang_ky', sent_at = now() where id = p_id;
  perform public.esign_log_add(p_id, 'gui', 'Gửi trình ký tới ' || n || ' người');
  return public.esign_get(p_id);
end $$;

-- Danh sách theo người: p_view 'cho' (chờ tôi ký) | 'da' (đã ký / đã xử lý) | 'tao' (tôi đã tạo) | 'tat_ca' (quản trị)
create or replace function public.esign_list(p_view text, p_q text default null, p_after text default null, p_limit int default 20) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare me uuid := auth.uid(); q text := public.v8_norm(public.v8_trim(p_q)); lim int := least(greatest(coalesce(p_limit, 20), 1), 100);
        aft bigint; rws jsonb; more boolean; cnt jsonb := null;
begin
  if me is null then raise exception 'Chưa đăng nhập'; end if;
  if p_view is null or p_view not in ('cho', 'da', 'tao', 'tat_ca') then raise exception 'Tham số không hợp lệ: p_view (chỉ nhận cho, da, tao, tat_ca)'; end if;
  if p_view = 'tat_ca' and not public.is_admin() then raise exception 'Chỉ quản trị viên xem được mọi hồ sơ'; end if;
  if p_after is not null and p_after !~ '^\d{1,18}$' then raise exception 'Con trỏ trang không hợp lệ'; end if;
  aft := p_after::bigint;
  with base as (
    select r.*, s.status as my_status
      from public.esign_req r
      left join public.esign_signer s on s.req_id = r.id and s.user_id = me
     where (aft is null or r.id < aft)
       and case p_view
             when 'cho' then s.status = 'cho' and r.status = 'dang_ky'
             when 'da' then s.user_id is not null and r.status <> 'nhap' and not (s.status = 'cho' and r.status = 'dang_ky')
             when 'tao' then r.created_by = me
             else true end
       and (q = '' or public.v8_norm(r.title || ' ' || coalesce(r.bbgh_no, '') || ' ' || coalesce(r.created_name, '')) like '%' || replace(replace(q, '%', '\%'), '_', '\_') || '%')
     order by r.id desc limit lim + 1),
  num as (select base.*, row_number() over (order by id desc) rn from base)
  select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'title', b.title, 'bbgh_no', b.bbgh_no, 'mode', b.mode, 'status', b.status,
           'status_text', public.esign_status_text(b.status), 'due_date', b.due_date, 'created_at', b.created_at, 'created_name', b.created_name,
           'n_signers', (select count(*) from public.esign_signer x where x.req_id = b.id),
           'n_signed', (select count(*) from public.esign_signer x where x.req_id = b.id and x.status = 'da_ky'),
           'waiting', (select x.full_name from public.esign_signer x where x.req_id = b.id and x.status = 'cho' and b.status = 'dang_ky' order by x.ord limit 1),
           'my_status', b.my_status, 'my_turn', b.my_status = 'cho' and public.esign_turn(b.id, me)) order by b.id desc) filter (where b.rn <= lim), '[]'::jsonb),
         count(*) > lim
    into rws, more from num b;
  if p_after is null then
    cnt := jsonb_build_object(
      'cho', (select count(*) from public.esign_signer s join public.esign_req r on r.id = s.req_id where s.user_id = me and s.status = 'cho' and r.status = 'dang_ky'),
      'turn', (select count(*) from public.esign_signer s where s.user_id = me and s.status = 'cho' and public.esign_turn(s.req_id, me)),
      'tao', (select count(*) from public.esign_req r where r.created_by = me and r.status in ('nhap', 'dang_ky')));
  end if;
  return jsonb_build_object('rows', rws, 'next', case when more then rws -> (lim - 1) ->> 'id' end, 'counts', cnt);
end $$;

-- Ký: ảnh chữ ký đã được chép lên req/<id>/ky-<user id>.png trước khi gọi
create or replace function public.esign_sign(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare r public.esign_req; s public.esign_signer; pf public.esign_profile; me uuid := auth.uid(); path text; left_n int;
begin
  if me is null then raise exception 'Chưa đăng nhập'; end if;
  select * into r from public.esign_req where id = p_id for update;
  if not found then raise exception 'Không tìm thấy hồ sơ trình ký'; end if;
  select * into s from public.esign_signer where req_id = p_id and user_id = me for update;
  if not found or r.status = 'nhap' then raise exception 'Bạn không có trong danh sách người ký của hồ sơ này'; end if;
  perform public.esign_need_open(r);
  perform public.esign_need_turn(r, s);
  select * into pf from public.esign_profile where user_id = me;
  if pf.sig_path is null then raise exception 'Bạn chưa có chữ ký: mở thẻ "Chữ ký của tôi", tải ảnh hoặc vẽ chữ ký rồi ký lại'; end if;
  path := 'req/' || p_id || '/ky-' || me || '.png';
  if not public.esign_obj_exists(path) then raise exception 'Chưa chép được ảnh chữ ký vào hồ sơ. Kiểm tra mạng rồi bấm Ký lại'; end if;
  update public.esign_signer set status = 'da_ky', signed_at = now(), show_info = pf.show_info, sig_path = path where req_id = p_id and user_id = me;
  select count(*) into left_n from public.esign_signer where req_id = p_id and status <> 'da_ky';
  perform public.esign_log_add(p_id, 'ky', 'Đã ký' || case when r.mode = 'seq' then ' (thứ tự ' || s.ord || ')' else '' end);
  if left_n = 0 then
    update public.esign_req set status = 'hoan_tat', done_at = now() where id = p_id;
    perform public.esign_log_add(p_id, 'hoan_tat', 'Đủ chữ ký, hồ sơ hoàn tất');
  end if;
  return public.esign_get(p_id);
end $$;

create or replace function public.esign_refuse(p_id bigint, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare r public.esign_req; s public.esign_signer; me uuid := auth.uid(); why text := public.v8_trim(p_reason);
begin
  if me is null then raise exception 'Chưa đăng nhập'; end if;
  if length(why) < 3 then raise exception 'Nhập lý do từ chối (ít nhất 3 ký tự) để người tạo biết cách xử lý'; end if;
  if length(why) > 500 then raise exception 'Lý do tối đa 500 ký tự'; end if;
  select * into r from public.esign_req where id = p_id for update;
  if not found then raise exception 'Không tìm thấy hồ sơ trình ký'; end if;
  select * into s from public.esign_signer where req_id = p_id and user_id = me for update;
  if not found or r.status = 'nhap' then raise exception 'Bạn không có trong danh sách người ký của hồ sơ này'; end if;
  perform public.esign_need_open(r);
  perform public.esign_need_turn(r, s);
  update public.esign_signer set status = 'tu_choi', signed_at = now(), reason = why where req_id = p_id and user_id = me;
  update public.esign_req set status = 'tu_choi', done_at = now(), reason = why where id = p_id;
  perform public.esign_log_add(p_id, 'tu_choi', why);
  return public.esign_get(p_id);
end $$;

create or replace function public.esign_cancel(p_id bigint, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare r public.esign_req; why text := nullif(public.v8_trim(p_reason), '');
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if public.is_manager() then raise exception 'Vai trò Quản lý không hủy được hồ sơ trình ký'; end if;
  select * into r from public.esign_req where id = p_id for update;
  if not found then raise exception 'Không tìm thấy hồ sơ trình ký'; end if;
  if r.created_by <> auth.uid() and not public.is_admin() then raise exception 'Chỉ người tạo hồ sơ hoặc quản trị viên mới hủy được'; end if;
  if r.status not in ('nhap', 'dang_ky') then raise exception 'Hồ sơ đã kết thúc (%), không hủy được', public.esign_status_text(r.status); end if;
  if length(why) > 500 then raise exception 'Lý do tối đa 500 ký tự'; end if;
  update public.esign_req set status = 'da_huy', done_at = now(), reason = why where id = p_id;
  perform public.esign_log_add(p_id, 'huy', why);
  return public.esign_get(p_id);
end $$;

-- Chữ ký của tôi
create or replace function public.esign_my_sig() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare pf public.esign_profile;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into pf from public.esign_profile where user_id = auth.uid();
  return jsonb_build_object('sig_path', pf.sig_path, 'sig_type', pf.sig_type, 'sig_size', pf.sig_size, 'sig_w', pf.sig_w, 'sig_h', pf.sig_h,
    'show_info', coalesce(pf.show_info, true), 'updated_at', pf.updated_at, 'name', public.esign_name(auth.uid()));
end $$;

-- p = {sig:{type,size,w,h}} (sau khi tải ảnh lên sig/<user id>/chu-ky.png) và/hoặc {show_info: true|false}
create or replace function public.esign_sig_set(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare me uuid := auth.uid(); path text; sz int; w int; h int;
begin
  if me is null then raise exception 'Chưa đăng nhập'; end if;
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Dữ liệu không hợp lệ'; end if;
  insert into public.esign_profile (user_id) values (me) on conflict (user_id) do nothing;
  if p ? 'sig' then
    path := 'sig/' || me || '/chu-ky.png';
    if not public.esign_obj_exists(path) then raise exception 'Chưa tải được ảnh chữ ký lên máy chủ. Kiểm tra mạng rồi lưu lại'; end if;
    begin
      sz := (p -> 'sig' ->> 'size')::int; w := (p -> 'sig' ->> 'w')::int; h := (p -> 'sig' ->> 'h')::int;
    exception when others then raise exception 'Thông tin ảnh chữ ký không hợp lệ';
    end;
    if sz is null or sz <= 0 or sz > 2097152 then raise exception 'Ảnh chữ ký sau xử lý vượt 2 MB, hãy dùng ảnh nhỏ hơn'; end if;
    update public.esign_profile set sig_path = path, sig_type = 'image/png', sig_size = sz, sig_w = w, sig_h = h, updated_at = now() where user_id = me;
  end if;
  if p ? 'show_info' then
    if jsonb_typeof(p -> 'show_info') <> 'boolean' then raise exception 'Giá trị "Hiển thị thông tin khi ký" không hợp lệ'; end if;
    update public.esign_profile set show_info = (p ->> 'show_info')::boolean, updated_at = now() where user_id = me;
  end if;
  return public.esign_my_sig();
end $$;

-- 5. Quyền thực thi
do $$ declare f text;
begin
  foreach f in array array[
    'esign_name(uuid)', 'esign_tab(uuid)', 'esign_can_create()', 'esign_can_read(bigint)', 'esign_turn(bigint, uuid)', 'esign_obj_exists(text)',
    'esign_obj_read(text)', 'esign_obj_write(text)', 'esign_log_add(bigint, text, text)', 'esign_need_open(public.esign_req)',
    'esign_need_turn(public.esign_req, public.esign_signer)', 'esign_users(text, int)', 'esign_bbgh_list(text, int)', 'esign_bbgh(bigint)',
    'esign_create(jsonb)', 'esign_get(bigint)', 'esign_send(bigint)', 'esign_list(text, text, text, int)', 'esign_sign(bigint)',
    'esign_refuse(bigint, text)', 'esign_cancel(bigint, text)', 'esign_my_sig()', 'esign_sig_set(jsonb)', 'esign_vn(timestamptz)', 'esign_status_text(text)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
  end loop;
  -- hàm nội bộ: không cấp cho ai (gọi qua hàm security definer)
  foreach f in array array['esign_name(uuid)', 'esign_tab(uuid)', 'esign_turn(bigint, uuid)', 'esign_obj_exists(text)', 'esign_log_add(bigint, text, text)',
                           'esign_need_open(public.esign_req)', 'esign_need_turn(public.esign_req, public.esign_signer)'] loop
    execute 'revoke all on function public.' || f || ' from authenticated';
  end loop;
  -- chính sách Storage + RPC của app
  foreach f in array array['esign_can_create()', 'esign_can_read(bigint)', 'esign_obj_read(text)', 'esign_obj_write(text)', 'esign_users(text, int)',
                           'esign_bbgh_list(text, int)', 'esign_bbgh(bigint)', 'esign_create(jsonb)', 'esign_get(bigint)', 'esign_send(bigint)',
                           'esign_list(text, text, text, int)', 'esign_sign(bigint)', 'esign_refuse(bigint, text)', 'esign_cancel(bigint, text)',
                           'esign_my_sig()', 'esign_sig_set(jsonb)'] loop
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;
grant execute on function public.esign_vn(timestamptz) to authenticated;
grant execute on function public.esign_status_text(text) to authenticated;


-- KIỂM TRA SAU KHI CHẠY (chỉ đọc):
--   select id, public, file_size_limit, allowed_mime_types from storage.buckets where id = 'esign';
--   select policyname, cmd from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'esign%';
--   select proname from pg_proc where proname like 'esign\_%' order by 1;
$m0007$;
begin
  if to_regclass('public.app_migrations') is null then
    raise exception 'Chưa có bảng app_migrations: chạy 0000_baseline.sql (hoặc cả SG_migrate_v14.sql) trước';
  end if;
  perform pg_advisory_xact_lock(hashtext('public.app_migrations'));
  select m.checksum into old from public.app_migrations m where m.version = v;
  if found then
    raise notice 'Bỏ qua % (%): đã chạy%', v, nm,
      case when old is distinct from md5(b) and old <> 'baseline' then ' — LƯU Ý: nội dung khác bản đã chạy' else '' end;
    return;
  end if;
  execute b;
  insert into public.app_migrations (version, name, checksum) values (v, nm, md5(b));
  raise notice 'Đã chạy % (%)', v, nm;
end $mig$;
