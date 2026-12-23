-- =====================================================================
-- 0026_tai_khoan_msnv · Phần mềm kế hoạch khối 3 nhà máy · 23/12/2026. Chạy SAU 0025_ma_lsx_chung. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0025. Quy tắc: docs/quy-tac-nghiep-vu.md mục 1a.
--   · Tên đăng nhập = MSNV (chỉ chữ số). Bên trong vẫn là <MSNV>@nhanvien.vn như hệ thống cũ; giao diện không bao giờ hiện đuôi này.
--   · profiles thêm: plant (THCK / NMK / TBCD / KHOI), io_title (chức danh duyệt IO), must_change_pw (phải đổi mật khẩu).
--     Tài khoản đang có: plant = KHOI, must_change_pw = false (tài khoản quản trị tạo trên trang Supabase không bị buộc đổi).
--   · Mật khẩu ban đầu = MSNV + "123". Tạo tài khoản / đặt lại mật khẩu thì bật must_change_pw.
--   · Chưa đổi mật khẩu thì máy chủ chặn: is_active(), is_admin(), can_do() trả false và perm_need() báo lỗi
--     (dựng lại, giữ nguyên phần cũ, chỉ thêm điều kiện).
--     Chỉ my_profile() và pw_change() vẫn dùng được để đổi mật khẩu.
--   · Hàm Nhân sự cơ bản (chỉ quản trị viên): nv_list, nv_create, nv_update, nv_set_lock, nv_reset_pw. Dùng lại admin_create_user,
--     admin_set_lock, admin_reset_password, perm_put của hệ thống cũ.
-- =====================================================================
do $mig$
declare v text := '0026'; nm text := 'tai_khoan_msnv'; old record; ck text;
  b text := $m0026$
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0025' and m.name = 'ma_lsx_chung') then
    raise exception 'Thiếu 0025_ma_lsx_chung: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
  if to_regprocedure('public.admin_create_user(text, text, text, text, jsonb, text[], text)') is null
     or to_regprocedure('public.admin_reset_password(uuid, text)') is null or to_regprocedure('public.admin_set_lock(uuid, boolean)') is null
     or to_regprocedure('public.perm_put(uuid, jsonb)') is null then
    raise exception 'Thiếu hàm quản lý tài khoản của hệ thống cũ (admin_create_user / admin_reset_password / admin_set_lock / perm_put)';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 1. Cột mới
-- ---------------------------------------------------------------------------------------------------------------------
alter table public.profiles add column if not exists plant text;
alter table public.profiles add column if not exists io_title text;
alter table public.profiles add column if not exists must_change_pw boolean not null default false;
update public.profiles set plant = 'KHOI' where plant is null;
alter table public.profiles alter column plant set default 'KHOI';
alter table public.profiles alter column plant set not null;
alter table public.profiles drop constraint if exists profiles_plant_check;
alter table public.profiles add constraint profiles_plant_check check (plant in ('THCK', 'NMK', 'TBCD', 'KHOI'));
alter table public.profiles drop constraint if exists profiles_io_title_check;
alter table public.profiles add constraint profiles_io_title_check check (io_title is null or io_title in ('CV_KH', 'TBP_KH', 'TP_KH', 'KE_TOAN', 'LANH_DAO'));
comment on column public.profiles.plant is '0026: nhà máy của người dùng; KHOI = Ban Kế hoạch Khối / lãnh đạo khối, xem cả 3 nhà máy';
comment on column public.profiles.io_title is '0026: chức danh duyệt IO (CV_KH, TBP_KH, TP_KH, KE_TOAN, LANH_DAO), tách khỏi chức vụ phân quyền';
comment on column public.profiles.must_change_pw is '0026: true = phải đổi mật khẩu trước khi dùng (mới tạo / vừa đặt lại mật khẩu)';

-- ---------------------------------------------------------------------------------------------------------------------
-- 2. Chặn khi chưa đổi mật khẩu (giữ nguyên định nghĩa cũ, chỉ thêm "and not must_change_pw")
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.is_active() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists(select 1 from public.profiles where id = auth.uid() and not locked and not must_change_pw)
$$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists(select 1 from public.profiles where id = auth.uid() and role = 'admin' and not locked and not must_change_pw)
$$;

create or replace function public.can_do(variadic k text[]) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.profiles p where p.id = auth.uid() and not coalesce(p.locked, false) and not p.must_change_pw
                  and (p.role = 'admin' or (jsonb_typeof(p.perms -> 'r') = 'array' and (p.perms -> 'r') ?| k)))
$$;

-- perm_need (0020) đứng đầu gần như mọi hàm: thêm chặn "chưa đổi mật khẩu" (kể cả quản trị viên), phần kiểm quyền giữ nguyên từng chữ
create or replace function public.perm_need(variadic k text[]) returns void
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if exists (select 1 from public.profiles p where p.id = auth.uid() and p.must_change_pw) then
    raise exception 'Bạn phải đổi mật khẩu trước khi dùng phần mềm (đăng nhập lại để đổi).';
  end if;
  if public.perm_v2() and not public.can_do(variadic k) then
    raise exception 'Bạn chưa được cấp quyền “%”. Nhờ quản trị viên cấp ở Nhân sự › Phân quyền.', public.perm_label(k[1]);
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 3. Tiện ích MSNV
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.msnv_of(p_email text) returns text
language sql immutable parallel safe as $$
  select case when lower(coalesce(p_email, '')) like '%@nhanvien.vn' then split_part(p_email, '@', 1) else coalesce(p_email, '') end
$$;

create or replace function public.nv_title_ok(t text) returns text
language plpgsql immutable as $$
begin
  t := nullif(upper(btrim(coalesce(t, ''))), '');
  if t is not null and t not in ('CV_KH', 'TBP_KH', 'TP_KH', 'KE_TOAN', 'LANH_DAO') then raise exception 'Chức danh duyệt IO không hợp lệ: %', t; end if;
  return t;
end $$;

create or replace function public.nv_plant_ok(t text) returns text
language plpgsql immutable as $$
begin
  t := upper(btrim(coalesce(t, '')));
  if t not in ('THCK', 'NMK', 'TBCD', 'KHOI') then raise exception 'Nhà máy phải là THCK, NMK, TBCD hoặc Khối'; end if;
  return t;
end $$;

-- Hồ sơ của chính mình — dùng được cả khi chưa đổi mật khẩu (để hiện màn hình đổi mật khẩu)
create or replace function public.my_profile() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare p public.profiles;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into p from public.profiles x where x.id = auth.uid();
  if not found then raise exception 'Không tìm thấy hồ sơ tài khoản, liên hệ quản trị viên'; end if;
  return jsonb_build_object('id', p.id, 'msnv', public.msnv_of(p.email), 'full_name', coalesce(nullif(p.full_name, ''), public.msnv_of(p.email)),
    'role', p.role, 'cv', case when p.role = 'admin' then 'qt' else p.perms ->> 'cv' end, 'plant', p.plant, 'io_title', p.io_title,
    'locked', p.locked, 'must_change_pw', p.must_change_pw,
    'rights', case when p.role = 'admin' then (select to_jsonb(array_agg(c.code order by c.o)) from public.perm_codes() c)
                   when jsonb_typeof(p.perms -> 'r') = 'array' then p.perms -> 'r' else '[]'::jsonb end);
end $$;

-- Đổi mật khẩu của chính mình (kiểm mật khẩu cũ ở máy chủ). Mật khẩu mới không được là MSNV + "123".
create or replace function public.pw_change(p_old text, p_new text) returns jsonb
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare p public.profiles; ok boolean; ms text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into p from public.profiles x where x.id = auth.uid() for update;
  if not found then raise exception 'Không tìm thấy hồ sơ tài khoản'; end if;
  if p.locked then raise exception 'Tài khoản đã bị khóa'; end if;
  select u.encrypted_password = extensions.crypt(coalesce(p_old, ''), u.encrypted_password) into ok from auth.users u where u.id = auth.uid();
  if not coalesce(ok, false) then raise exception 'Mật khẩu hiện tại không đúng'; end if;
  ms := public.msnv_of(p.email);
  if length(coalesce(p_new, '')) < 6 then raise exception 'Mật khẩu mới tối thiểu 6 ký tự'; end if;
  if length(p_new) > 72 then raise exception 'Mật khẩu mới tối đa 72 ký tự'; end if;
  if p_new = ms || '123' then raise exception 'Mật khẩu mới không được trùng mật khẩu mặc định (MSNV + 123)'; end if;
  if p_new = p_old then raise exception 'Mật khẩu mới phải khác mật khẩu hiện tại'; end if;
  update auth.users set encrypted_password = extensions.crypt(p_new, extensions.gen_salt('bf')), updated_at = now() where id = auth.uid();
  update public.profiles set must_change_pw = false where id = auth.uid();
  return jsonb_build_object('ok', true);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 4. Nhân sự cơ bản (chỉ quản trị viên)
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.nv_row(p public.profiles) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', p.id, 'msnv', public.msnv_of(p.email), 'full_name', coalesce(p.full_name, ''),
    'plant', p.plant, 'cv', case when p.role = 'admin' then 'qt' else p.perms ->> 'cv' end,
    'cv_name', (select g.name from public.role_rights g where g.cv = case when p.role = 'admin' then 'qt' else p.perms ->> 'cv' end),
    'role', p.role, 'io_title', p.io_title, 'locked', p.locked, 'must_change_pw', p.must_change_pw,
    'msnv_ok', public.msnv_of(p.email) ~ '^[0-9]+$')
$$;

create or replace function public.nv_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_admin();
  return jsonb_build_object(
    'rows', coalesce((select jsonb_agg(public.nv_row(p) order by public.msnv_of(p.email)) from public.profiles p), '[]'::jsonb),
    'roles', coalesce((select jsonb_agg(jsonb_build_object('cv', g.cv, 'name', g.name) order by g.o) from public.role_rights g), '[]'::jsonb));
end $$;

-- Tạo tài khoản: MSNV (chỉ chữ số), họ tên, nhà máy, chức vụ (role_rights.cv), chức danh duyệt IO. Mật khẩu = MSNV + "123".
create or replace function public.nv_create(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare ms text := public.v8_trim(p ->> 'msnv'); nmx text := public.v8_trim(p ->> 'full_name'); v_cv text := public.v8_trim(p ->> 'cv');
        pl text; tt text; uid uuid; r public.profiles;
begin
  perform public.perm_admin();
  if ms !~ '^[0-9]{3,20}$' then raise exception 'MSNV chỉ gồm chữ số (từ 3 đến 20 chữ số), ví dụ 205316'; end if;
  if nmx = '' then raise exception 'Chưa nhập họ tên'; end if;
  if length(nmx) > 120 then raise exception 'Họ tên tối đa 120 ký tự'; end if;
  if not exists (select 1 from public.role_rights g where g.cv = v_cv) then raise exception 'Chưa chọn chức vụ phân quyền'; end if;
  pl := public.nv_plant_ok(p ->> 'plant');
  tt := public.nv_title_ok(p ->> 'io_title');
  uid := public.admin_create_user(ms, ms || '123', nmx, 'user', null, null, null);
  perform public.perm_put(uid, jsonb_build_object('cv', v_cv, 'new', true));
  update public.profiles x set plant = pl, io_title = tt, must_change_pw = true where x.id = uid returning * into r;
  return public.nv_row(r);
end $$;

-- Sửa họ tên, nhà máy, chức vụ, chức danh duyệt IO
create or replace function public.nv_update(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_cv text := public.v8_trim(p ->> 'cv'); nmx text := public.v8_trim(p ->> 'full_name'); r public.profiles; cur text;
begin
  perform public.perm_admin();
  select * into r from public.profiles x where x.id = p_id for update;
  if not found then raise exception 'Không tìm thấy nhân sự (có thể đã bị xóa)'; end if;
  if nmx = '' then raise exception 'Chưa nhập họ tên'; end if;
  cur := case when r.role = 'admin' then 'qt' else r.perms ->> 'cv' end;
  if v_cv <> '' and v_cv is distinct from cur then
    if not exists (select 1 from public.role_rights g where g.cv = v_cv) then raise exception 'Chức vụ không hợp lệ: %', v_cv; end if;
    perform public.perm_put(p_id, jsonb_build_object('cv', v_cv));
  end if;
  update public.profiles x set full_name = nmx, plant = public.nv_plant_ok(p ->> 'plant'), io_title = public.nv_title_ok(p ->> 'io_title')
   where x.id = p_id returning * into r;
  return public.nv_row(r);
end $$;

create or replace function public.nv_set_lock(p_id uuid, p_lock boolean) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r public.profiles;
begin
  perform public.perm_admin();
  if p_lock and exists (select 1 from public.profiles x where x.id = p_id and x.role = 'admin')
     and not exists (select 1 from public.profiles x where x.role = 'admin' and not x.locked and x.id <> p_id) then
    raise exception 'Phải còn ít nhất một quản trị viên đang hoạt động';
  end if;
  perform public.admin_set_lock(p_id, coalesce(p_lock, false));
  select * into r from public.profiles x where x.id = p_id;
  return public.nv_row(r);
end $$;

-- Đặt lại mật khẩu về MSNV + "123" và buộc đổi ở lần đăng nhập kế tiếp
create or replace function public.nv_reset_pw(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r public.profiles; ms text;
begin
  perform public.perm_admin();
  if p_id = auth.uid() then raise exception 'Không tự đặt lại mật khẩu của chính mình — dùng Đổi mật khẩu'; end if;
  select * into r from public.profiles x where x.id = p_id for update;
  if not found then raise exception 'Không tìm thấy nhân sự (có thể đã bị xóa)'; end if;
  ms := public.msnv_of(r.email);
  if ms !~ '^[0-9]+$' then raise exception 'Tài khoản % không đăng nhập bằng MSNV nên không đặt lại theo MSNV + 123 được', ms; end if;
  perform public.admin_reset_password(p_id, ms || '123');
  update public.profiles x set must_change_pw = true where x.id = p_id returning * into r;
  return public.nv_row(r);
end $$;

do $$ declare f text; begin
  foreach f in array array['msnv_of(text)', 'my_profile()', 'pw_change(text, text)', 'nv_list()', 'nv_create(jsonb)',
                           'nv_update(uuid, jsonb)', 'nv_set_lock(uuid, boolean)', 'nv_reset_pw(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  revoke all on function public.nv_row(public.profiles) from public, anon, authenticated;
  revoke all on function public.nv_title_ok(text) from public, anon, authenticated;
  revoke all on function public.nv_plant_ok(text) from public, anon, authenticated;
end $$;

notify pgrst, 'reload schema';
$m0026$;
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
