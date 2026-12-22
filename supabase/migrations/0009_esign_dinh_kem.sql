-- =====================================================================
-- 0009_esign_dinh_kem · nguồn: sql/supabase_patch_esign_dinh_kem.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0009 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0009'; nm text := 'esign_dinh_kem'; old text;
  b text := $m0009$
-- =====================================================================
-- V14 · ĐÍNH KÈM HỒ SƠ TRÌNH KÝ (E-Sign) · Baocaotiendo SG · 11/12/2026
-- Chạy SAU supabase_patch_esign.sql. Một giao dịch, chạy lại nhiều lần an toàn. KHÔNG đổi dữ liệu hiện có.
--   1. Bucket 'esign': cho thêm ảnh JPG / WEBP (giữ PDF, PNG; ≤ 10 MB/tệp như cũ).
--   2. Bảng esign_att (RLS bật, không cấp quyền bảng). Tệp ở req/<id hồ sơ>/att/<uuid>.<pdf|png|jpg|webp>.
--   3. Quyền tệp đính kèm = như PDF hồ sơ: ĐỌC người tạo, người ký (sau khi gửi), quản trị viên (esign_obj_read không đổi).
--      GHI / XÓA: chỉ người tạo, chỉ khi hồ sơ còn Nháp; tối đa 10 tệp / hồ sơ (chặn ở cả Storage và RPC).
--   4. RPC esign_att_add(p_id, p) / esign_att_del(p_id, p_att) — ghi nhật ký 'dinh_kem' / 'xoa_dinh_kem'.
--      esign_get trả thêm 'att' [{id, name, mime, size, path, created_at}] và me.can_att.
-- =====================================================================

do $$ begin
  if to_regclass('public.esign_req') is null then
    raise exception 'Chưa chạy supabase_patch_esign.sql (Ký E-Sign). Chạy bản V12 trước rồi chạy lại file này.';
  end if;
end $$;

update storage.buckets set allowed_mime_types = array['application/pdf', 'image/png', 'image/jpeg', 'image/webp'], file_size_limit = 10485760
 where id = 'esign';

create table if not exists public.esign_att (
  id         bigint generated always as identity primary key,
  req_id     bigint not null references public.esign_req(id) on delete cascade,
  path       text not null unique,
  name       text not null check (length(name) between 1 and 200),
  mime       text not null check (mime in ('application/pdf', 'image/png', 'image/jpeg', 'image/webp')),
  size       integer not null check (size between 1 and 10485760),
  created_by uuid not null,
  created_at timestamptz not null default now()
);
create index if not exists esign_att_req on public.esign_att (req_id, id);
alter table public.esign_att enable row level security;
revoke all on public.esign_att from public, anon, authenticated;

-- Đường dẫn tệp đính kèm hợp lệ: req/<id>/att/<uuid>.<pdf|png|jpg|webp>
create or replace function public.esign_att_path_ok(p_name text) returns boolean
language sql immutable set search_path = public, pg_temp as $$
  select coalesce(p_name ~ '^req/\d{1,18}/att/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(pdf|png|jpg|webp)$', false)
$$;

-- Ghi Storage (thay bản V12): thêm nhánh req/<id>/att/<tệp>
create or replace function public.esign_obj_write(p_name text) returns boolean
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare a text := split_part(p_name, '/', 1); b text := split_part(p_name, '/', 2); c text := split_part(p_name, '/', 3);
        d text := split_part(p_name, '/', 4);
begin
  if auth.uid() is null or p_name is null or split_part(p_name, '/', 5) <> '' then return false; end if;
  if exists (select 1 from public.profiles p where p.id = auth.uid() and coalesce(p.locked, false)) then return false; end if;
  if a = 'sig' then return b = auth.uid()::text and c = 'chu-ky.png' and d = ''; end if;
  if a = 'req' and b ~ '^\d{1,18}$' then
    if c = 'goc.pdf' and d = '' then
      return exists (select 1 from public.esign_req r where r.id = b::bigint and r.created_by = auth.uid() and r.status = 'nhap');
    end if;
    if c = 'ky-' || auth.uid()::text || '.png' and d = '' then
      return exists (select 1 from public.esign_signer s join public.esign_req r on r.id = s.req_id
                      where s.req_id = b::bigint and s.user_id = auth.uid() and s.status = 'cho' and r.status = 'dang_ky');
    end if;
    if c = 'att' and public.esign_att_path_ok(p_name) then
      return exists (select 1 from public.esign_req r where r.id = b::bigint and r.created_by = auth.uid() and r.status = 'nhap')
         and (select count(*) from storage.objects o
               where o.bucket_id = 'esign' and o.name like 'req/' || b || '/att/%' and o.name <> p_name) < 10;
    end if;
  end if;
  return false;
end $$;

-- Xóa Storage: ảnh chữ ký của chính mình (như V12) + tệp đính kèm (người tạo, hồ sơ Nháp)
create or replace function public.esign_obj_del(p_name text) returns boolean
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or p_name is null then return false; end if;
  if split_part(p_name, '/', 1) = 'sig' then return split_part(p_name, '/', 2) = auth.uid()::text; end if;
  if public.esign_att_path_ok(p_name) then
    return not exists (select 1 from public.profiles p where p.id = auth.uid() and coalesce(p.locked, false))
       and exists (select 1 from public.esign_req r where r.id = split_part(p_name, '/', 2)::bigint and r.created_by = auth.uid() and r.status = 'nhap');
  end if;
  return false;
end $$;

drop policy if exists "esign xoa" on storage.objects;
create policy "esign xoa" on storage.objects for delete to authenticated
  using (bucket_id = 'esign' and public.esign_obj_del(name));

-- Danh sách đính kèm (nội bộ)
create or replace function public.esign_att_json(p_id bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'mime', a.mime, 'size', a.size, 'path', a.path,
                                               'created_at', a.created_at) order by a.id), '[]'::jsonb)
    from public.esign_att a where a.req_id = p_id
$$;

-- Chi tiết hồ sơ (thay bản V12): thêm att, me.can_att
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
    'att', public.esign_att_json(p_id),
    'log', coalesce((select jsonb_agg(jsonb_build_object('at', l.at, 'at_vn', public.esign_vn(l.at), 'by', l.user_name, 'action', l.action, 'detail', l.detail) order by l.id)
         from public.esign_log l where l.req_id = p_id), '[]'::jsonb),
    'me', jsonb_build_object(
           'creator', r.created_by = me,
           'signer', mine.user_id is not null,
           'my_status', mine.status,
           'can_sign', mine.user_id is not null and public.esign_turn(r.id, me),
           'can_cancel', r.status in ('nhap', 'dang_ky') and (r.created_by = me or public.is_admin()) and not public.is_manager(),
           'can_send', r.status = 'nhap' and r.created_by = me,
           'can_att', r.status = 'nhap' and r.created_by = me));
end $$;

-- Ghi nhận tệp đính kèm SAU KHI đã tải lên Storage. p = {path, name, mime, size}. Gửi lặp cùng path → trả danh sách, không ghi trùng.
create or replace function public.esign_att_add(p_id bigint, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare r public.esign_req; pth text; nm text; mt text; sz bigint; osz bigint; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into r from public.esign_req where id = p_id for update;
  if not found or r.created_by <> auth.uid() then raise exception 'Chỉ người tạo hồ sơ mới thêm được tệp đính kèm'; end if;
  if r.status <> 'nhap' then raise exception 'Hồ sơ đã gửi trình ký (%), không thêm tệp đính kèm được nữa', public.esign_status_text(r.status); end if;
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Thông tin tệp đính kèm không hợp lệ'; end if;
  pth := p ->> 'path';
  if not public.esign_att_path_ok(pth) or split_part(pth, '/', 2) <> p_id::text then raise exception 'Đường dẫn tệp đính kèm không hợp lệ'; end if;
  if exists (select 1 from public.esign_att a where a.path = pth and a.req_id = p_id) then
    return jsonb_build_object('att', public.esign_att_json(p_id), 'dup', true);
  end if;
  nm := left(public.v8_trim(p ->> 'name'), 200);
  if coalesce(nm, '') = '' then raise exception 'Tên tệp đính kèm trống'; end if;
  mt := lower(coalesce(p ->> 'mime', ''));
  if mt not in ('application/pdf', 'image/png', 'image/jpeg', 'image/webp') then
    raise exception 'Tệp “%” không đúng loại cho phép (chỉ ảnh JPG, PNG, WEBP hoặc PDF)', nm;
  end if;
  begin sz := (p ->> 'size')::bigint; exception when others then sz := null; end;
  select (o.metadata ->> 'size')::bigint into osz from storage.objects o where o.bucket_id = 'esign' and o.name = pth;
  if not found then raise exception 'Chưa tải được tệp “%” lên máy chủ. Kiểm tra mạng rồi thử lại', nm; end if;
  sz := coalesce(osz, sz);
  if sz is null or sz <= 0 then raise exception 'Dung lượng tệp “%” không hợp lệ', nm; end if;
  if sz > 10485760 then raise exception 'Tệp “%” vượt 10 MB, hãy nén hoặc chọn tệp nhỏ hơn', nm; end if;
  select count(*) into n from public.esign_att where req_id = p_id;
  if n >= 10 then raise exception 'Mỗi hồ sơ tối đa 10 tệp đính kèm'; end if;
  insert into public.esign_att (req_id, path, name, mime, size, created_by) values (p_id, pth, nm, mt, sz, auth.uid());
  perform public.esign_log_add(p_id, 'dinh_kem', nm || ' (' || round(sz / 1024.0)::text || ' KB)');
  return jsonb_build_object('att', public.esign_att_json(p_id), 'dup', false);
end $$;

-- Gỡ tệp đính kèm (giao diện xóa tệp trên Storage trước, rồi gọi hàm này). Đã gỡ rồi → trả danh sách hiện tại.
create or replace function public.esign_att_del(p_id bigint, p_att bigint) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare r public.esign_req; a public.esign_att;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into r from public.esign_req where id = p_id for update;
  if not found or r.created_by <> auth.uid() then raise exception 'Chỉ người tạo hồ sơ mới xóa được tệp đính kèm'; end if;
  if r.status <> 'nhap' then raise exception 'Hồ sơ đã gửi trình ký (%), không xóa tệp đính kèm được nữa', public.esign_status_text(r.status); end if;
  delete from public.esign_att where id = p_att and req_id = p_id returning * into a;
  if found then perform public.esign_log_add(p_id, 'xoa_dinh_kem', a.name); end if;
  return jsonb_build_object('att', public.esign_att_json(p_id));
end $$;

do $$ declare f text;
begin
  foreach f in array array['esign_att_path_ok(text)', 'esign_obj_write(text)', 'esign_obj_del(text)', 'esign_att_json(bigint)',
                           'esign_get(bigint)', 'esign_att_add(bigint, jsonb)', 'esign_att_del(bigint, bigint)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
  end loop;
  revoke all on function public.esign_att_json(bigint) from authenticated;
  foreach f in array array['esign_att_path_ok(text)', 'esign_obj_write(text)', 'esign_obj_del(text)', 'esign_get(bigint)',
                           'esign_att_add(bigint, jsonb)', 'esign_att_del(bigint, bigint)'] loop
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

notify pgrst, 'reload schema';

-- KIỂM TRA (chỉ đọc):
--   select allowed_mime_types from storage.buckets where id = 'esign';   -- có image/jpeg, image/webp
--   select proname from pg_proc where proname like 'esign\_att%';        -- esign_att_add, esign_att_del, esign_att_json, esign_att_path_ok
$m0009$;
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
