-- =====================================================================
-- 0014_v20_quyen · nguồn: sql/supabase_patch_v20.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0014 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0014'; nm text := 'v20_quyen'; old text;
  b text := $m0014$
-- =====================================================================
-- V20 · Baocaotiendo SG · 15/12/2026 — migration 0014 (chạy SAU 0013_v19). Một giao dịch, chạy lại an toàn.
-- Rà soát phân quyền đồng bộ giao diện ↔ máy chủ (PERMS_MATRIX.md):
-- A. perm_at(k, công đoạn) = ĐÚNG actAt() của giao diện (app/perms.ts): quản trị → có; Quản lý / QC → rr_perm(k);
--    nhân viên: scan / ho luôn có (phạm vi do ho_can); import / delete / cn / cncfg = quyền toàn app (has_perm — perms.acts);
--    print / bbgh: theo NHÓM công đoạn nếu công đoạn thuộc nhóm được gán (perms.groups[id].acts), ngược lại theo vai trò
--    (perms.acts; khi có gán nhóm mà không gán công đoạn riêng → quyền vai trò không áp dụng).
-- B. Tạo BBGH: trước V20 make_bbgh / make_bbgh_scan chỉ kiểm ho_can → người bị BỎ quyền "Tạo BBGH" (giao diện ẩn tab) vẫn gọi
--    được RPC; make_bbgh (theo chuyển giao) không kiểm công đoạn Kho / Giao hàng. Nay: bb_can(công đoạn) = quản trị, hoặc
--    công đoạn Kho / Giao hàng + perm_at('bbgh'). bbgh_edit_block (sửa thông tin chung) dùng perm_at theo từng công đoạn
--    (trước: has_perm theo vai trò, lệch quyền theo nhóm).
-- Không đổi bảng / dữ liệu. Chỉ thêm 2 hàm + sửa 3 hàm theo đúng đoạn chữ (đã sửa → bỏ qua).
-- =====================================================================

do $$ begin
  if to_regprocedure('public.rr_perm(text)') is null or to_regprocedure('public.make_bbgh(jsonb,jsonb)') is null
     or to_regprocedure('public.make_bbgh_scan(jsonb,jsonb)') is null or to_regprocedure('public.bbgh_edit_block(public.bbgh_log)') is null then
    raise exception 'Chưa chạy các bản vá trước (0012 / 0013). Chạy SG_migrate_v20.sql đầy đủ.';
  end if;
end $$;

-- A. Quyền thao tác tại một công đoạn (giống actAt của giao diện) ---------------------------------------------------------
create or replace function public.perm_at(k text, st text) returns boolean
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare p record; g jsonb; sg jsonb; gid text;
begin
  select pr.role, pr.perms, pr.stage, pr.stages, pr.locked into p from public.profiles pr where pr.id = auth.uid();
  if not found or p.locked then return false; end if;
  if p.role = 'admin' then return true; end if;
  if p.role in ('manager', 'qc') then return public.rr_perm(k); end if;
  if k in ('scan', 'ho') then return true; end if;
  if k in ('import', 'delete', 'cn', 'cncfg') then return public.has_perm(k); end if;
  g := case when jsonb_typeof(p.perms -> 'groups') = 'object' then p.perms -> 'groups' else '{}'::jsonb end;
  if exists (select 1 from jsonb_each(g) e where jsonb_typeof(e.value) = 'object') then
    select s.value into sg from public.app_settings s where s.key = 'stage_groups';
    gid := sg -> 'smap' ->> st;
    if gid is not null and jsonb_typeof(g -> gid) = 'object'
       and exists (select 1 from jsonb_array_elements(case when jsonb_typeof(sg -> 'sub') = 'array' then sg -> 'sub' else '[]'::jsonb end) x
                    where jsonb_typeof(x) = 'object' and x ->> 'id' = gid and coalesce(x ->> 'n', '') <> '') then
      return case when jsonb_typeof(g -> gid -> 'acts' -> k) = 'boolean' then (g -> gid -> 'acts' ->> k)::boolean else false end;
    end if;
    -- có gán nhóm: quyền theo vai trò chỉ áp dụng khi có gán công đoạn riêng
    if coalesce(cardinality(p.stages), 0) = 0 and coalesce(p.stage, '') = '' then return false; end if;
  end if;
  return case when jsonb_typeof(p.perms -> 'acts' -> k) = 'boolean' then (p.perms -> 'acts' ->> k)::boolean else k = 'bbgh' end;
end $$;

-- Lập BBGH tại công đoạn: quản trị, hoặc công đoạn Kho / Giao hàng + quyền "Tạo BBGH" tại đó.
-- Quản lý / QC: chỉ kiểm Kho ở đây; quyền được tích hay không do mgr_block (rr_perm('bbgh')) báo đúng câu của vai trò.
create or replace function public.bb_can(st text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or (public.v81_is_kho(st) and (public.is_ro() or public.perm_at('bbgh', st)))
$$;
revoke all on function public.perm_at(text, text), public.bb_can(text) from public, anon;
grant execute on function public.perm_at(text, text), public.bb_can(text) to authenticated;

-- B. Sửa hàm theo đúng đoạn chữ của định nghĩa hiện hành ----------------------------------------------------------------
do $$ declare d text; d2 text; f text; pair text[];
begin
  foreach pair slice 1 in array array[
    ['public.make_bbgh(jsonb,jsonb)',
     'if not public.ho_can(h.to_stage) then raise exception ''Bạn không thuộc công đoạn % nên không lập BBGH được'', h.to_stage; end if;',
     'if not public.ho_can(h.to_stage) then raise exception ''Bạn không thuộc công đoạn % nên không lập BBGH được'', h.to_stage; end if;
    if not public.bb_can(h.to_stage) then raise exception ''Bạn chưa được cấp quyền “Tạo BBGH” ở công đoạn % (chỉ công đoạn Kho / Giao hàng). Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'', h.to_stage; end if;'],
    ['public.make_bbgh_scan(jsonb,jsonb)',
     'if not public.ho_can(pr.stage) then raise exception ''Bạn không thuộc công đoạn % nên không lập BBGH được'', pr.stage; end if;',
     'if not public.ho_can(pr.stage) then raise exception ''Bạn không thuộc công đoạn % nên không lập BBGH được'', pr.stage; end if;
    if not public.bb_can(pr.stage) then raise exception ''Bạn chưa được cấp quyền “Tạo BBGH” ở công đoạn %. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'', pr.stage; end if;'],
    ['public.bbgh_edit_block(public.bbgh_log)',
     '(public.has_perm(''bbgh'') and exists (select 1 from unnest(public.bbgh_stages(b)) s where public.ho_can(s)))',
     'exists (select 1 from unnest(public.bbgh_stages(b)) s where public.ho_can(s) and public.perm_at(''bbgh'', s))']
  ] loop
    f := pair[1];
    d := pg_get_functiondef(to_regprocedure(f));
    if strpos(d, 'public.bb_can(') > 0 or strpos(d, 'public.perm_at(') > 0 then continue; end if;     -- đã sửa
    if strpos(d, pair[2]) = 0 then raise exception 'Không tìm thấy đoạn cần sửa trong % (%)', f, left(pair[2], 80); end if;
    d2 := replace(d, pair[2], pair[3]);
    execute d2;
  end loop;
end $$;
$m0014$;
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
