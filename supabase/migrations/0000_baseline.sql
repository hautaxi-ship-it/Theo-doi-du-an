-- =====================================================================
-- 0000_baseline · Baocaotiendo SG · V14 (11/12/2026)
-- Tạo bảng public.app_migrations và GHI NHẬN các bản vá đã chạy bằng tay trước V14 (0001–0007) —
-- chỉ ghi version khi phát hiện đối tượng đặc trưng của bản vá đó đã có trong DB. Không đổi dữ liệu nghiệp vụ.
-- Chạy lại an toàn: version 0000 đã có -> bỏ qua.
-- =====================================================================
create table if not exists public.app_migrations (
  version    text primary key,
  name       text not null,
  applied_at timestamptz not null default now(),
  checksum   text
);
comment on table public.app_migrations is 'Bản vá SQL đã chạy (sql/migrations). checksum = md5 thân bản vá; ''baseline'' = ghi nhận lúc chuyển sang V14 (đã chạy bằng tay trước đó).';
alter table public.app_migrations enable row level security;
revoke all on public.app_migrations from public, anon, authenticated;

do $mig$
declare n int := 0;
begin
  perform pg_advisory_xact_lock(hashtext('public.app_migrations'));
  if exists (select 1 from public.app_migrations where version = '0000') then
    raise notice 'Bỏ qua 0000 (baseline): đã chạy';
    return;
  end if;
  -- 0001 va_bao_mat_gap_sg: handle_new_user khóa tài khoản không có đuôi @nhanvien.vn
  if coalesce((select pg_get_functiondef(p.oid) from pg_proc p where p.oid = to_regprocedure('public.handle_new_user()')), '') like '%nhanvien.vn%' then
    insert into public.app_migrations (version, name, checksum) values ('0001', 'va_bao_mat_gap_sg', 'baseline') on conflict do nothing; n := n + 1;
  end if;
  -- 0002 v8_1: admin_create_user, make_bbgh_scan (giao dịch C), bảng tóm tắt item_sum v2
  if to_regprocedure('public.admin_create_user(text, text, text, text, jsonb, text[], text)') is not null
     and to_regprocedure('public.make_bbgh_scan(jsonb, jsonb)') is not null
     and coalesce(obj_description(to_regclass('public.item_sum'), 'pg_class'), '') = 'item_sum v2' then
    insert into public.app_migrations (version, name, checksum) values ('0002', 'v8_1', 'baseline') on conflict do nothing; n := n + 1;
  end if;
  -- 0003 cn_may
  if to_regclass('public.cn_config') is not null and to_regprocedure('public.cn_items(text[], text[])') is not null then
    insert into public.app_migrations (version, name, checksum) values ('0003', 'cn_may', 'baseline') on conflict do nothing; n := n + 1;
  end if;
  -- 0004 bbgh_lo
  if to_regclass('public.bb_lot') is not null and to_regprocedure('public.bb_pending(text, text, integer)') is not null then
    insert into public.app_migrations (version, name, checksum) values ('0004', 'bbgh_lo', 'baseline') on conflict do nothing; n := n + 1;
  end if;
  -- 0005 loc_cot
  if to_regprocedure('public.ord_col_opts(text, text, integer)') is not null
     and to_regprocedure('public.v81_colf(uuid, text, text[], text[], text[])') is not null then
    insert into public.app_migrations (version, name, checksum) values ('0005', 'loc_cot', 'baseline') on conflict do nothing; n := n + 1;
  end if;
  -- 0006 quan_ly
  if to_regprocedure('public.is_manager()') is not null and to_regprocedure('public.my_stages_base()') is not null then
    insert into public.app_migrations (version, name, checksum) values ('0006', 'quan_ly', 'baseline') on conflict do nothing; n := n + 1;
  end if;
  -- 0007 esign
  if to_regclass('public.esign_log') is not null and to_regprocedure('public.esign_sig_set(jsonb)') is not null then
    insert into public.app_migrations (version, name, checksum) values ('0007', 'esign', 'baseline') on conflict do nothing; n := n + 1;
  end if;
  insert into public.app_migrations (version, name, checksum) values ('0000', 'baseline', 'baseline');
  raise notice 'Đã chạy 0000 (baseline): ghi nhận % bản vá đã có sẵn', n;
end $mig$;
