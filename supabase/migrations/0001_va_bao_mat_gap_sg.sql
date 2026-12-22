-- =====================================================================
-- 0001_va_bao_mat_gap_sg · nguồn: sql/va_bao_mat_gap_sg.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0001 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0001'; nm text := 'va_bao_mat_gap_sg'; old text;
  b text := $m0001$
-- =====================================================================
-- VÁ BẢO MẬT GẤP · Baocaotiendo SG · 05/12/2026
-- Lỗ hổng: tài khoản tự đăng ký với email "2208807@<đuôi bất kỳ>" được cấp quyền quản trị.
-- Bản vá:
--   1. Tài khoản mới luôn là nhân viên (role 'user'), không còn cấp quản trị theo mã email.
--   2. Tài khoản mới có email KHÁC đuôi @nhanvien.vn bị khóa ngay.
--   3. Quản trị viên bị khóa không còn quyền quản trị.
-- Không đổi dữ liệu hiện có, không ảnh hưởng 42 tài khoản đang dùng. Chạy lại nhiều lần an toàn.
-- =====================================================================

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id, email, full_name, role, locked)
  values (new.id, new.email, split_part(new.email, '@', 1), 'user',
          lower(coalesce(new.email, '')) not like '%@nhanvien.vn')
  on conflict (id) do nothing;
  return new;
end $$;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.profiles where id = auth.uid() and role = 'admin' and not coalesce(locked, false))
$$;


-- KIỂM TRA SAU KHI CHẠY (chỉ đọc):
--   select count(*) from public.profiles where role = 'admin';          -- vẫn 8
--   select count(*) from public.profiles where email not like '%@nhanvien.vn';  -- 0
$m0001$;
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
