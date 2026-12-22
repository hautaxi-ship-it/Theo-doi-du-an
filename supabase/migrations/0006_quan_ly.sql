-- =====================================================================
-- 0006_quan_ly · nguồn: sql/supabase_patch_quan_ly.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0006 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0006'; nm text := 'quan_ly'; old text;
  b text := $m0006$
-- =====================================================================
-- VÁ VAI TRÒ "QUẢN LÝ" (manager) · Baocaotiendo SG · 11/12/2026
-- Chạy SAU supabase_patch_sg_v8_1.sql (và các bản vá cn_may / bbgh_lo / loc_cot). Chạy lại nhiều lần an toàn.
--
-- Quản lý = chỉ xem toàn bộ chuỗi công đoạn của mọi công đoạn; KHÔNG sửa / xóa / xác nhận tiến độ / lập BBGH.
-- Các tab được vào do quản trị viên chọn ở Nhân sự → Phân quyền (hồ sơ profiles.perms.tabs).
--   1. profiles.role nhận thêm giá trị 'manager'.
--   2. is_manager(); my_stages() trả về TẤT CẢ công đoạn cho quản lý (mọi hàm đọc dùng my_stages đều thấy toàn chuỗi);
--      bản gốc giữ lại thành my_stages_base() cho người dùng khác.
--   3. Chặn ghi ở MỌI đường (RPC hiện có và sau này): trigger mức câu lệnh trên các bảng nghiệp vụ, báo lỗi nếu người gọi là quản lý.
--   4. admin_create_user nhận vai trò 'manager'. cn_can() cho phép quản lý xem/in công nghệ máy.
-- =====================================================================

-- 1. Ràng buộc vai trò (bỏ mọi CHECK cũ trên cột role rồi tạo lại)
do $$ declare c record;
begin
  for c in select con.conname from pg_constraint con
            where con.conrelid = 'public.profiles'::regclass and con.contype = 'c'
              and pg_get_constraintdef(con.oid) ilike '%role%'
  loop execute format('alter table public.profiles drop constraint %I', c.conname); end loop;
  alter table public.profiles add constraint profiles_role_check check (role in ('admin', 'user', 'manager'));
end $$;

-- 2. is_manager + my_stages
create or replace function public.is_manager() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists(select 1 from public.profiles where id = auth.uid() and role = 'manager' and not locked)
$$;
revoke all on function public.is_manager() from public, anon;
grant execute on function public.is_manager() to authenticated;

do $$ declare d text;
begin
  if to_regprocedure('public.my_stages_base()') is null then
    d := pg_get_functiondef('public.my_stages()'::regprocedure);
    if d !~* 'FUNCTION public\.my_stages\(\)' then raise exception 'Không đọc được định nghĩa my_stages()'; end if;
    d := regexp_replace(d, 'FUNCTION public\.my_stages\(\)', 'FUNCTION public.my_stages_base()', 'i');
    execute d;
    revoke all on function public.my_stages_base() from public, anon;
    grant execute on function public.my_stages_base() to authenticated;
  end if;
end $$;

create or replace function public.my_stages() returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select case when public.is_manager()
              then (select coalesce(array_agg(g.name order by g.seq, g.name), '{}') from public.stages g)
              else public.my_stages_base() end
$$;
revoke all on function public.my_stages() from public, anon;
grant execute on function public.my_stages() to authenticated;

-- cn_can: quản lý được xem / in công nghệ máy (cn_cfg_set vẫn chỉ quản trị)
create or replace function public.cn_can() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or public.is_manager() or public.has_perm('import')
$$;

-- 3. Chặn ghi cho quản lý
create or replace function public.mgr_block() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if public.is_manager() then
    raise exception 'Vai trò Quản lý chỉ được xem: không có quyền sửa, xóa, xác nhận tiến độ hay lập BBGH';
  end if;
  return null;
end $$;
revoke all on function public.mgr_block() from public, anon, authenticated;

do $$ declare t text; ev text;
begin
  foreach t in array array['items','progress','handover','stages','processes','app_settings','lsx_history','lsx_history_backup',
                           'scan_batches','bb_scan','bb_lot','bbgh_log','cn_config'] loop
    if to_regclass('public.' || t) is not null and (select c.relkind from pg_class c where c.oid = to_regclass('public.' || t)) = 'r' then
      foreach ev in array array['insert','update','delete'] loop
        execute format('drop trigger if exists %I on public.%I', 'trg_mgr_block_' || ev, t);
        execute format('create trigger %I before %s on public.%I for each statement execute function public.mgr_block()', 'trg_mgr_block_' || ev, ev, t);
      end loop;
    end if;
  end loop;
end $$;

-- 4. Tạo tài khoản: nhận vai trò manager
create or replace function public.admin_create_user(p_code text, p_pass text, p_full_name text default null, p_role text default 'user',
  p_perms jsonb default null, p_stages text[] default null, p_stage text default null) returns uuid
language plpgsql security definer set search_path = public, extensions, pg_temp set jit = off as $$
declare c text; em text; uid uuid := gen_random_uuid(); st text[]; s1 text; idd jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_admin() then raise exception 'Chỉ quản trị viên mới có quyền này'; end if;
  c := lower(public.v8_trim(p_code));
  if c = '' then raise exception 'Chưa nhập mã nhân viên'; end if;
  if c !~ '^[a-z0-9][a-z0-9._-]{0,63}$' then
    raise exception 'Mã nhân viên “%” không hợp lệ: chỉ dùng chữ cái không dấu, chữ số, dấu chấm, gạch ngang, gạch dưới (không có @ hay khoảng trắng)', left(p_code, 40);
  end if;
  if length(coalesce(p_pass, '')) < 6 then raise exception 'Mật khẩu tối thiểu 6 ký tự'; end if;
  if length(p_pass) > 72 then raise exception 'Mật khẩu tối đa 72 ký tự'; end if;
  if p_role is null or p_role not in ('admin', 'user', 'manager') then raise exception 'Vai trò không hợp lệ (chỉ admin, manager hoặc user)'; end if;
  if p_perms is not null and jsonb_typeof(p_perms) not in ('object', 'null') then raise exception 'Phân quyền không hợp lệ (cần đối tượng JSON)'; end if;
  em := c || '@nhanvien.vn';
  perform pg_advisory_xact_lock(hashtextextended(em, 780090));      -- hai quản trị viên tạo cùng mã cùng lúc
  if exists (select 1 from auth.users u where lower(u.email) = em) then
    raise exception 'Mã nhân viên % đã có tài khoản', c;
  end if;
  st := array(select x from (select distinct on (x) x, o from unnest(coalesce(p_stages, '{}')) with ordinality u(x, o)
                              where exists (select 1 from public.stages g where g.name = u.x) order by x, o) z order by o);
  s1 := case when p_stage is not null and exists (select 1 from public.stages g where g.name = p_stage) then p_stage else st[1] end;
  idd := jsonb_build_object('sub', uid::text, 'email', em, 'email_verified', true, 'phone_verified', false);

  perform set_config('app.admin_create', '1', true);
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                          confirmation_token, recovery_token, email_change_token_new, email_change, is_sso_user, is_anonymous)
  values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', em,
          extensions.crypt(p_pass, extensions.gen_salt('bf')), now(),
          '{"provider":"email","providers":["email"]}'::jsonb, idd, now(), now(),
          '', '', '', '', false, false);
  perform set_config('app.admin_create', '', true);
  insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (uid::text, uid, idd, 'email', now(), now(), now());

  insert into public.profiles (id, email, full_name, role, perms, stages, stage, locked)
  values (uid, em, coalesce(nullif(public.v8_trim(p_full_name), ''), c), p_role, nullif(p_perms, 'null'::jsonb), st, s1, false)
  on conflict (id) do update set full_name = excluded.full_name, role = excluded.role, perms = excluded.perms,
                                 stages = excluded.stages, stage = excluded.stage, locked = false;
  return uid;
end $$;
revoke all on function public.admin_create_user(text, text, text, text, jsonb, text[], text) from public, anon;
grant execute on function public.admin_create_user(text, text, text, text, jsonb, text[], text) to authenticated;


-- KIỂM TRA SAU KHI CHẠY (chỉ đọc):
--   select pg_get_constraintdef(oid) from pg_constraint where conname = 'profiles_role_check';
--   select proname from pg_proc where proname in ('is_manager','my_stages','my_stages_base','mgr_block');
--   select tgrelid::regclass, tgname from pg_trigger where tgname like 'trg_mgr_block_%' order by 1, 2;
$m0006$;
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
