-- =====================================================================
-- 0024_nha_may_cong_doan · Phần mềm kế hoạch khối 3 nhà máy · 23/12/2026. Chạy SAU 0023_sl_sp_le. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0023. Quy tắc: docs/quy-tac-nghiep-vu.md mục 1 và 3.
--   · Bảng plant: 7 nhà máy chuẩn. Nội bộ (theo dõi chi tiết): THCK, NMK, TBCD. Bước bên ngoài: KTV, SMRM, NMKHAC, NCC.
--   · Bảng plant_alias: tên nhà máy trong Danh mục sản xuất (app_settings 'stage_groups'.list / .map) → mã chuẩn + xưởng.
--     8 tên cũ gộp thành 7 mã: "TỔNG CÔNG TY THIẾT BỊ CƠ KHÍ DÂN DỤNG" là Xưởng Dân dụng (DD) của THCK. "TCT THCK" (cột Nguồn gốc BOM) = THCK.
--   · Bảng stage_meta: loại công đoạn do ADMIN đặt (Sản xuất / Kho / Giao hàng / Bên ngoài); không có dòng = tự suy từ tên.
--   · Hàm stage_plant(công đoạn): mã nhà máy, xưởng, loại công đoạn. So MÃ nhà máy nên đổi xưởng trong cùng nhà máy
--     (THCK ↔ Xưởng Dân dụng) không phải chuyển nhà máy, không sinh IO.
--   · Hàm sửa (chỉ quản trị viên): plant_alias_put, stage_kind_put. Bảng chỉ đọc qua RLS, ghi qua hàm.
-- =====================================================================
do $mig$
declare v text := '0024'; nm text := 'nha_may_cong_doan'; old record; ck text;
  b text := $m0024$
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0023' and m.name = 'sl_sp_le') then
    raise exception 'Thiếu 0023_sl_sp_le: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 1. Bảng
-- ---------------------------------------------------------------------------------------------------------------------
create table if not exists public.plant (
  code       text primary key check (code ~ '^[A-Z0-9]{2,10}$'),
  name       text not null,
  internal   boolean not null default false,
  seq        int not null default 0,
  active     boolean not null default true,
  note       text,
  updated_at timestamptz not null default now(),
  updated_by text
);
comment on table public.plant is '0024: nhà máy chuẩn. internal = theo dõi chi tiết (THCK, NMK, TBCD); còn lại là bước bên ngoài';

-- Khóa so khớp tên: bỏ khoảng trắng thừa, chữ thường (giữ dấu tiếng Việt)
create or replace function public.plant_akey(t text) returns text
language sql immutable parallel safe as $$
  select lower(regexp_replace(btrim(coalesce(t, '')), '\s+', ' ', 'g'))
$$;

create table if not exists public.plant_alias (
  akey          text primary key,
  alias         text not null,
  plant         text not null references public.plant(code) on update cascade,
  workshop      text check (workshop is null or workshop ~ '^[A-Z0-9]{1,10}$'),
  workshop_name text,
  note          text,
  updated_at    timestamptz not null default now(),
  updated_by    text,
  constraint plant_alias_akey_ok check (akey = public.plant_akey(alias))
);
comment on table public.plant_alias is '0024: tên nhà máy (Danh mục sản xuất cũ, cột Nguồn gốc BOM) → mã chuẩn + xưởng';

create table if not exists public.stage_meta (
  stage      text primary key references public.stages(name) on update cascade on delete cascade,
  kind       text not null check (kind in ('SAN_XUAT', 'KHO', 'GIAO_HANG', 'BEN_NGOAI')),
  updated_at timestamptz not null default now(),
  updated_by text
);
comment on table public.stage_meta is '0024: loại công đoạn do quản trị viên đặt; không có dòng = tự suy từ tên (stage_kind_auto)';

do $$ declare t text; begin
  foreach t in array array['plant', 'plant_alias', 'stage_meta'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('drop policy if exists "read %s" on public.%I', t, t);
    execute format('create policy "read %s" on public.%I for select to authenticated using ((select public.is_active()))', t, t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 2. Dữ liệu chuẩn (chỉ thêm khi chưa có — chạy lại không ghi đè chỉnh sửa của quản trị viên)
-- ---------------------------------------------------------------------------------------------------------------------
insert into public.plant (code, name, internal, seq) values
  ('THCK',   'THCK', true, 10),
  ('NMK',    'NMK', true, 20),
  ('TBCD',   'Thiết Bị Chuyên Dụng', true, 30),
  ('KTV',    'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO', false, 40),
  ('SMRM',   'SMRM', false, 50),
  ('NMKHAC', 'NM KHÁC', false, 60),
  ('NCC',    'NCC Ngoài', false, 70)
on conflict (code) do nothing;

insert into public.plant_alias (akey, alias, plant, workshop, workshop_name, note)
select public.plant_akey(a), a, p, w, wn, n from (values
  ('THCK', 'THCK', null, null, null),
  ('NMK', 'NMK', null, null, null),
  ('Thiết Bị Chuyên Dụng', 'TBCD', null, null, null),
  ('TBCD', 'TBCD', null, null, null),
  ('TỔNG CÔNG TY THIẾT BỊ CƠ KHÍ DÂN DỤNG', 'THCK', 'DD', 'Xưởng Dân dụng', 'Trước là công ty riêng, nay là xưởng của THCK ở khu riêng'),
  ('Xưởng Dân dụng', 'THCK', 'DD', 'Xưởng Dân dụng', null),
  ('TCT THCK', 'THCK', null, null, 'Cột Nguồn gốc của BOM'),
  ('NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO', 'KTV', null, null, null),
  ('SMRM', 'SMRM', null, null, null),
  ('NM KHÁC', 'NMKHAC', null, null, null),
  ('NCC Ngoài', 'NCC', null, null, null)
) x(a, p, w, wn, n)
on conflict (akey) do nothing;

-- ---------------------------------------------------------------------------------------------------------------------
-- 3. Tra cứu
-- ---------------------------------------------------------------------------------------------------------------------
-- Tên nhà máy (tự do) → mã chuẩn, xưởng
create or replace function public.plant_of(p_name text, out plant text, out workshop text, out workshop_name text)
language sql stable security definer set search_path = public, pg_temp as $$
  select z.plant, z.workshop, z.workshop_name from (
    select a.plant, a.workshop, a.workshop_name, 1 as o from public.plant_alias a where a.akey = public.plant_akey(p_name)
    union all
    select p.code, null, null, 2 from public.plant p where upper(btrim(coalesce(p_name, ''))) = p.code) z
  order by z.o limit 1
$$;

-- Loại công đoạn tự suy từ tên. Công đoạn của nhà máy bên ngoài luôn là BEN_NGOAI.
create or replace function public.stage_kind_auto(p_stage text, p_internal boolean) returns text
language sql immutable parallel safe as $$
  select case
    when p_internal is false then 'BEN_NGOAI'
    when lower(btrim(coalesce(p_stage, ''))) like 'kho%' then 'KHO'
    when lower(btrim(coalesce(p_stage, ''))) like 'giao hàng%' or lower(btrim(coalesce(p_stage, ''))) like 'giao hang%' then 'GIAO_HANG'
    else 'SAN_XUAT' end
$$;

-- Nhà máy, xưởng, loại của một công đoạn. fac = tên nhà máy ghi ở Danh mục sản xuất (stage_groups.map).
-- workshop_name: xưởng theo plant_alias (ví dụ Xưởng Dân dụng), không có thì nhóm công đoạn (stage_groups.sub/smap).
create or replace function public.stage_plant(p_stage text, out fac text, out plant text, out internal boolean, out workshop text,
                                              out workshop_name text, out kind text, out kind_auto boolean)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare sg jsonb; a record; k text;
begin
  select s.value into sg from public.app_settings s where s.key = 'stage_groups';
  fac := nullif(btrim(case when jsonb_typeof(sg -> 'map') = 'object' then sg -> 'map' ->> p_stage end), '');
  select * into a from public.plant_of(fac);
  plant := a.plant; workshop := a.workshop;
  internal := (select p.internal from public.plant p where p.code = a.plant);
  workshop_name := coalesce(a.workshop_name, nullif(nullif(public.nest_grp(coalesce(sg, '{}'::jsonb), p_stage), ''), fac));
  select m.kind into k from public.stage_meta m where m.stage = p_stage;
  kind_auto := k is null;
  kind := coalesce(k, public.stage_kind_auto(p_stage, internal));
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 4. Sửa (chỉ quản trị viên)
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.cfg_me() returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(nullif(x.full_name, ''), split_part(x.email, '@', 1)) from public.profiles x where x.id = auth.uid()
$$;

-- Thêm / sửa / xóa tên tương đương nhà máy. p: {alias, plant, workshop?, workshop_name?, note?, delete?}
create or replace function public.plant_alias_put(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare al text := public.v8_trim(p ->> 'alias'); pl text := upper(public.v8_trim(p ->> 'plant'));
        ws text := nullif(upper(public.v8_trim(p ->> 'workshop')), ''); r public.plant_alias;
begin
  perform public.perm_admin();
  perform public.perm_need('cat.s');
  if al = '' then raise exception 'Chưa nhập tên nhà máy'; end if;
  if coalesce((p ->> 'delete')::boolean, false) then
    delete from public.plant_alias x where x.akey = public.plant_akey(al);
    return jsonb_build_object('deleted', found);
  end if;
  if not exists (select 1 from public.plant x where x.code = pl) then raise exception 'Mã nhà máy “%” không có trong danh mục', pl; end if;
  if ws is not null and ws !~ '^[A-Z0-9]{1,10}$' then raise exception 'Mã xưởng chỉ gồm chữ không dấu và số, tối đa 10 ký tự'; end if;
  insert into public.plant_alias as x (akey, alias, plant, workshop, workshop_name, note, updated_at, updated_by)
  values (public.plant_akey(al), al, pl, ws, nullif(public.v8_trim(p ->> 'workshop_name'), ''), nullif(public.v8_trim(p ->> 'note'), ''), now(), public.cfg_me())
  on conflict (akey) do update set alias = excluded.alias, plant = excluded.plant, workshop = excluded.workshop,
        workshop_name = excluded.workshop_name, note = excluded.note, updated_at = now(), updated_by = excluded.updated_by
  returning * into r;
  return to_jsonb(r);
end $$;

-- Đặt loại công đoạn; p_kind null / rỗng = quay về tự suy từ tên
create or replace function public.stage_kind_put(p_stage text, p_kind text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare k text := nullif(upper(public.v8_trim(p_kind)), ''); r record;
begin
  perform public.perm_admin();
  perform public.perm_need('cat.s');
  if not exists (select 1 from public.stages s where s.name = p_stage) then raise exception 'Công đoạn “%” không có trong danh mục', coalesce(p_stage, ''); end if;
  if k is null then
    delete from public.stage_meta m where m.stage = p_stage;
  else
    if k not in ('SAN_XUAT', 'KHO', 'GIAO_HANG', 'BEN_NGOAI') then raise exception 'Loại công đoạn không hợp lệ: %', k; end if;
    insert into public.stage_meta as m (stage, kind, updated_at, updated_by) values (p_stage, k, now(), public.cfg_me())
    on conflict (stage) do update set kind = excluded.kind, updated_at = now(), updated_by = excluded.updated_by;
  end if;
  select * into r from public.stage_plant(p_stage);
  return to_jsonb(r);
end $$;

do $$ declare f text; begin
  foreach f in array array['plant_akey(text)', 'plant_of(text)', 'stage_kind_auto(text, boolean)', 'stage_plant(text)', 'cfg_me()',
                           'plant_alias_put(jsonb)', 'stage_kind_put(text, text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0024$;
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
