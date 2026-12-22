-- =====================================================================
-- 0011_cn_v16 · nguồn: sql/supabase_patch_cn_v16.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0011 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0011'; nm text := 'cn_v16'; old text;
  b text := $m0011$
-- =====================================================================
-- V16 · IN CÔNG NGHỆ MÁY: TÁCH QUYỀN + CÔNG ĐOẠN TRONG FILE THÔNG SỐ · Baocaotiendo SG · 14/12/2026
-- Chạy SAU supabase_patch_cn_may.sql + supabase_patch_quan_ly.sql (migration 0011, sau 0010). Chạy lại nhiều lần an toàn.
--
-- 1. Hai quyền thao tác mới trong profiles.perms.acts (phân quyền ở Nhân sự, đúng cơ chế has_perm hiện có):
--      cn    = "In công nghệ máy"        (xem / in / xuất Word-Excel-PDF) — tách khỏi "In QR" (print) và "Nhập lệnh" (import)
--      cncfg = "Cấu hình công nghệ máy"  (nạp / tải file thông số, sửa nhóm vật liệu, lưu cấu hình) — quản trị luôn có
--    Quản lý: xem / in được nếu được cấp 'cn'; KHÔNG BAO GIỜ cấu hình.
--    cn_can()      = quản trị hoặc has_perm('cn')               (cn_lsx_list, cn_items, cờ can_print)
--    cn_cfg_can()  = quản trị hoặc (không phải quản lý và has_perm('cncfg'))   (cn_cfg_set, cờ can_edit)
-- 2. CHUYỂN TIẾP (một lần): tài khoản đang có quyền "In QR" (acts.print = true; quản lý: print chưa bị tắt; hoặc print ở
--    một nhóm công đoạn) được cấp sẵn acts.cn = true. Chỉ cấp khi acts CHƯA có khóa 'cn' (quản trị đã tắt thì không cấp lại).
-- 3. cn_cfg_set chỉ nhận cấu hình dạng mới: ver = 2 và mỗi dòng bảng máy (tbl[]) có công đoạn 's' đúng tên trong bảng stages.
--    Cấu hình dạng cũ đang lưu KHÔNG bị sửa/xóa: giao diện coi là "chưa cấu hình công đoạn nào" và nhắc quản trị nạp lại file.
-- =====================================================================

create or replace function public.cn_can() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or public.has_perm('cn')
$$;

create or replace function public.cn_cfg_can() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or (not public.is_manager() and public.has_perm('cncfg'))
$$;

create or replace function public.cn_cfg_get() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  return jsonb_build_object(
    'cfg', coalesce((select c.data from public.cn_config c where c.id = 1), '{}'::jsonb),
    'can_edit', public.cn_cfg_can(),
    'can_print', public.cn_can());
end $$;

create or replace function public.cn_cfg_set(p_data jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare bad text; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  if not public.cn_cfg_can() then
    raise exception 'Bạn chưa được cấp quyền "Cấu hình công nghệ máy". Nhờ quản trị cấp ở Nhân sự › Phân quyền.';
  end if;
  if jsonb_typeof(p_data) is distinct from 'object' then raise exception 'Cấu hình không hợp lệ (cần một đối tượng)'; end if;
  if pg_column_size(p_data) > 1000000 then raise exception 'Cấu hình quá lớn (tối đa khoảng 1 MB)'; end if;
  if jsonb_typeof(p_data -> 'tbl') is distinct from 'array' then raise exception 'Cấu hình không hợp lệ (thiếu bảng khả năng máy)'; end if;
  select count(*) into n from jsonb_array_elements(p_data -> 'tbl') r
   where jsonb_typeof(r) is distinct from 'object' or coalesce(btrim(r ->> 's'), '') = '';
  if (p_data ->> 'ver') is distinct from '2' or n > 0 then
    raise exception 'File thông số dạng cũ: bảng khả năng máy chưa có cột "Công đoạn". Thêm cột "Công đoạn" ngay trước cột "Máy" ở sheet KHANANG_CONGNGHE (hoặc tải file mẫu mới) rồi nạp lại.';
  end if;
  select string_agg(distinct r ->> 's', ', ') into bad from jsonb_array_elements(p_data -> 'tbl') r
   where not exists (select 1 from public.stages s where s.name = r ->> 's');
  if bad is not null then
    raise exception 'Công đoạn không có trong danh mục công đoạn: %. Sửa tên cho khớp Thiết lập › Công đoạn rồi nạp lại.', bad;
  end if;
  insert into public.cn_config as c (id, data, updated_at, updated_by)
  values (1, p_data, now(), auth.uid())
  on conflict (id) do update set data = excluded.data, updated_at = now(), updated_by = auth.uid();
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.cn_lsx_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.cn_can() then raise exception 'Bạn chưa được cấp quyền "In công nghệ máy". Nhờ quản trị cấp ở Nhân sự › Phân quyền.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('lsx', z.lsx, 'n', z.n) order by z.lsx desc)
                     from (select i.lsx, count(*) as n from public.items i group by i.lsx order by i.lsx desc limit 3000) z), '[]'::jsonb);
end $$;

create or replace function public.cn_items(p_lsx text[], p_stages text[] default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare r jsonb; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.cn_can() then raise exception 'Bạn chưa được cấp quyền "In công nghệ máy". Nhờ quản trị cấp ở Nhân sự › Phân quyền.'; end if;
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

revoke execute on function public.cn_cfg_can() from public, anon;
grant execute on function public.cn_cfg_can() to authenticated;

-- Chuyển tiếp quyền (một lần): ai đang có "In QR" được cấp "In công nghệ máy".
do $tr$
declare n int;
begin
  with t as (
    select p.id from public.profiles p
     where p.role is distinct from 'admin'
       and not coalesce(jsonb_typeof(p.perms -> 'acts') = 'object' and (p.perms -> 'acts') ? 'cn', false)
       and (
         coalesce(jsonb_typeof(p.perms -> 'acts') = 'object' and (p.perms -> 'acts' ->> 'print') = 'true', false)
         or (p.role = 'manager' and not coalesce(jsonb_typeof(p.perms -> 'acts') = 'object' and (p.perms -> 'acts') ? 'print', false))
         or exists (
               select 1 from jsonb_each(case when jsonb_typeof(p.perms -> 'groups') = 'object' then p.perms -> 'groups' else '{}'::jsonb end) g
                where jsonb_typeof(g.value) = 'object' and jsonb_typeof(g.value -> 'acts') = 'object'
                  and (g.value -> 'acts' ->> 'print') = 'true')
       ))
  update public.profiles p
     set perms = case when jsonb_typeof(p.perms) = 'object' then p.perms else '{}'::jsonb end
                 || jsonb_build_object('acts', case when jsonb_typeof(p.perms -> 'acts') = 'object' then p.perms -> 'acts' else '{}'::jsonb end
                                               || '{"cn": true}'::jsonb)
    from t where p.id = t.id;
  get diagnostics n = row_count;
  raise notice 'Chuyển tiếp quyền: cấp "In công nghệ máy" cho % tài khoản đang có quyền In QR', n;
end $tr$;


-- KIỂM TRA SAU KHI CHẠY (chỉ đọc):
--   select to_regprocedure('public.cn_cfg_can()');                                   -- có
--   select email, perms -> 'acts' from public.profiles where (perms -> 'acts') ? 'cn';  -- tài khoản đã được cấp
$m0011$;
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
