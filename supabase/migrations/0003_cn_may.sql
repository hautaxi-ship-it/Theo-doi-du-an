-- =====================================================================
-- 0003_cn_may · nguồn: sql/supabase_patch_cn_may.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0003 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0003'; nm text := 'cn_may'; old text;
  b text := $m0003$
-- =====================================================================
-- VÁ BỔ SUNG · IN CÔNG NGHỆ MÁY (tab Lệnh & In QR) · Baocaotiendo SG · 09/12/2026 (v2: thêm chain)
-- Chạy SAU supabase_patch_sg_v8_1.sql. Chạy lại nhiều lần an toàn. Không đổi dữ liệu hiện có.
--
-- Thêm:
--   - bảng cn_config (1 dòng): cấu hình công nghệ máy dùng chung cho mọi người (vật liệu theo nhóm, bảng khả năng máy,
--     sai lệch độ dày, cột công đoạn cắt tấm). Không ai đọc/ghi trực tiếp; chỉ qua các hàm bên dưới.
--   - cn_cfg_get()          : đọc cấu hình (ai đã đăng nhập, chưa bị khóa) + cờ can_edit
--   - cn_cfg_set(jsonb)     : lưu cấu hình (chỉ quản trị)
--   - cn_lsx_list()         : danh sách LSX (quản trị hoặc có quyền 'import')
--   - cn_items(lsx[], cđ[]) : chi tiết của các LSX (vật liệu, dài, rộng, dày, công đoạn...) để tính máy ở trình duyệt
-- =====================================================================

create table if not exists public.cn_config (
  id         int primary key check (id = 1),
  data       jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid
);
alter table public.cn_config enable row level security;
revoke all on public.cn_config from public, anon, authenticated;

-- Quyền xem/in công nghệ máy: quản trị hoặc người có quyền nhập lệnh sản xuất
create or replace function public.cn_can() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or public.has_perm('import')
$$;

create or replace function public.cn_cfg_get() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  return jsonb_build_object(
    'cfg', coalesce((select c.data from public.cn_config c where c.id = 1), '{}'::jsonb),
    'can_edit', public.is_admin(),
    'can_print', public.cn_can());
end $$;

create or replace function public.cn_cfg_set(p_data jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_admin() then raise exception 'Chỉ quản trị viên được lưu cấu hình công nghệ máy'; end if;
  if jsonb_typeof(p_data) is distinct from 'object' then raise exception 'Cấu hình không hợp lệ (cần một đối tượng)'; end if;
  if pg_column_size(p_data) > 1000000 then raise exception 'Cấu hình quá lớn (tối đa khoảng 1 MB)'; end if;
  insert into public.cn_config as c (id, data, updated_at, updated_by)
  values (1, p_data, now(), auth.uid())
  on conflict (id) do update set data = excluded.data, updated_at = now(), updated_by = auth.uid();
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.cn_lsx_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.cn_can() then raise exception 'Bạn chưa được cấp quyền in công nghệ máy (cần quản trị hoặc quyền nhập lệnh sản xuất)'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('lsx', z.lsx, 'n', z.n) order by z.lsx desc)
                     from (select i.lsx, count(*) as n from public.items i group by i.lsx order by i.lsx desc limit 3000) z), '[]'::jsonb);
end $$;

-- Chi tiết của các LSX, kèm toàn bộ chuỗi công đoạn (steps = tên, chain = tên + lần đi qua). p_stages: chỉ lấy chi tiết có đi qua ít nhất
-- một công đoạn trong danh sách (rỗng/null = lấy hết; giao diện mới lọc công đoạn ở trình duyệt nên truyền null).
create or replace function public.cn_items(p_lsx text[], p_stages text[] default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare r jsonb; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.cn_can() then raise exception 'Bạn chưa được cấp quyền in công nghệ máy (cần quản trị hoặc quyền nhập lệnh sản xuất)'; end if;
  if p_lsx is null or cardinality(p_lsx) = 0 then return jsonb_build_object('rows', '[]'::jsonb); end if;
  if cardinality(p_lsx) > 100 then raise exception 'Mỗi lần chọn tối đa 100 LSX (đang chọn % LSX)', cardinality(p_lsx); end if;
  select count(*) into n from public.items i
   where i.lsx = any(p_lsx)
     and (p_stages is null or cardinality(p_stages) = 0
          or exists (select 1 from public.v8_steps(i.steps) x where x.stage = any(p_stages)));
  if n > 20000 then raise exception 'Quá nhiều chi tiết (% dòng, tối đa 20.000). Hãy chọn ít LSX hơn.', n; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', i.id, 'lsx', i.lsx, 'po', i.po, 'item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
           'qty', i.qty_required, 'material', i.material, 'dim_l', i.dim_l, 'dim_w', i.dim_w, 'dim_t', i.dim_t,
           'shape', i.shape, 'order_name', i.order_name, 'tech_note', i.tech_note,
           'steps', (select coalesce(jsonb_agg(x.stage order by x.k), '[]'::jsonb) from public.v8_steps(i.steps) x),
           -- toàn bộ chuỗi sản xuất của chi tiết (không phụ thuộc vai trò người xem); lần đi qua thứ 2 trở đi ghi rõ "(lần n)"
           'chain', (select coalesce(jsonb_agg(case when x.visit > 1 then x.stage || ' (lần ' || x.visit || ')' else x.stage end order by x.k), '[]'::jsonb)
                       from public.v8_steps(i.steps) x))
         order by i.lsx, public.v81_nat(i.item_no), i.part_code), '[]'::jsonb)
    into r
    from public.items i
   where i.lsx = any(p_lsx)
     and (p_stages is null or cardinality(p_stages) = 0
          or exists (select 1 from public.v8_steps(i.steps) x where x.stage = any(p_stages)));
  return jsonb_build_object('rows', r);
end $$;

-- Chỉ người đã đăng nhập gọi được (không anon)
revoke execute on function public.cn_can(), public.cn_cfg_get(), public.cn_cfg_set(jsonb), public.cn_lsx_list(),
                           public.cn_items(text[], text[]) from public, anon;
grant execute on function public.cn_can(), public.cn_cfg_get(), public.cn_cfg_set(jsonb), public.cn_lsx_list(),
                          public.cn_items(text[], text[]) to authenticated;


-- KIỂM TRA SAU KHI CHẠY (chỉ đọc):
--   select to_regclass('public.cn_config');                      -- cn_config
--   select count(*) from pg_proc where proname like 'cn\_%';     -- 5
$m0003$;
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
