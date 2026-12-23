-- =====================================================================
-- 0025_ma_lsx_chung · Phần mềm kế hoạch khối 3 nhà máy · 23/12/2026. Chạy SAU 0024_nha_may_cong_doan. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0024. Quy tắc: docs/quy-tac-nghiep-vu.md mục 2.
--   · Mã LSX chung [ĐẦU MỐI]-[DÒNG SP]-[YYYYMM]-[STT]-[LOẠI], ví dụ TBCD-SMRM-202612-0005-L. Thay cú pháp cũ <Hạng mục>.<STT>/<Tháng>.
--   · Danh mục 12 dòng sản phẩm = app_settings 'lsx_cats' (dùng lại cho Tổng quan / Nesting theo mã hạng mục).
--   · Bảng lsx_cat_map: mã hạng mục cũ → dòng sản phẩm chuẩn (quản trị viên sửa). Nạp 7 cặp đã duyệt.
--   · STT: một dãy CHUNG cho cả khối mỗi tháng (giờ Việt Nam), từ 0001. Cấp ở máy chủ trong lsx_create: bảng đếm lsx_seq,
--     upsert khóa dòng trong cùng giao dịch → không trùng khi nhiều người tạo cùng lúc; lỗi thì hoàn tác nên không mất số;
--     LSX hủy / xóa vẫn giữ số (bảng đếm không bao giờ lùi). Form chỉ xem "số dự kiến" qua lsx_next_preview.
--   · Bảng lsx_plan: đầu LSX (mã UNIQUE, đầu mối, dòng SP, loại L/M/F, PO, LSX gốc của lệnh F). Mốc 5 bổ sung cột kế hoạch.
--   · Dựng lại lsx_norm, lsx_bad, items_lsx_chk (trigger chống sai cú pháp / LSX chưa tạo) theo mã mới. Chi tiết chỉ nhập được
--     vào LSX đã tạo bằng lsx_create. lsx_summary.cat = dòng sản phẩm trong mã mới.
--   · Cột items.lsx_old: mã LSX của hệ thống cũ, để nhãn QR cũ vẫn quét ra đúng LSX sau khi chuyển dữ liệu.
--   · cat_view(): dữ liệu màn hình Danh mục sản xuất (chỉ đọc, quyền cat.x).
-- =====================================================================
do $mig$
declare v text := '0025'; nm text := 'ma_lsx_chung'; old record; ck text;
  b text := $m0025$
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0024' and m.name = 'nha_may_cong_doan') then
    raise exception 'Thiếu 0024_nha_may_cong_doan: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 1. Danh mục 12 dòng sản phẩm (thay danh mục Hạng mục LSX cũ) và bảng đối chiếu mã cũ → mã chuẩn
-- ---------------------------------------------------------------------------------------------------------------------
insert into public.app_settings (key, value, updated_at)
values ('lsx_cats', jsonb_build_object('list', jsonb_build_array(
    jsonb_build_object('code', 'THUG', 'name', 'Thùng xe'),
    jsonb_build_object('code', 'CHAS', 'name', 'Chassis'),
    jsonb_build_object('code', 'SMRM', 'name', 'Sơ mi rơ moóc'),
    jsonb_build_object('code', 'DBUS', 'name', 'Xe bus'),
    jsonb_build_object('code', 'TBCN', 'name', 'Thiết bị công nghiệp'),
    jsonb_build_object('code', 'TBNN', 'name', 'Thiết bị nông nghiệp'),
    jsonb_build_object('code', 'CKXD', 'name', 'Cơ khí xây dựng'),
    jsonb_build_object('code', 'LKPT', 'name', 'Linh kiện phụ tùng'),
    jsonb_build_object('code', 'KDNG', 'name', 'Kinh doanh ngoài'),
    jsonb_build_object('code', 'TTRD', 'name', 'Đh TTRD'),
    jsonb_build_object('code', 'DHRO', 'name', 'Đơn hàng rời'),
    jsonb_build_object('code', 'MOLD', 'name', 'Gia công khuôn'))), now())
on conflict (key) do update set value = excluded.value, updated_at = now();

create table if not exists public.lsx_cat_map (
  old_code   text primary key check (old_code ~ '^[A-Z0-9]{1,20}$'),
  new_code   text not null check (new_code ~ '^[A-Z0-9]{4}$'),
  note       text,
  updated_at timestamptz not null default now(),
  updated_by text
);
comment on table public.lsx_cat_map is '0025: mã hạng mục LSX cũ (hệ thống Tiến độ SX) → dòng sản phẩm chuẩn. Mã cũ chưa có ở đây thì người dùng quyết định khi chuyển dữ liệu';
insert into public.lsx_cat_map (old_code, new_code) values
  ('CHAS', 'CHAS'), ('CKXD', 'CKXD'), ('TBCN', 'TBCN'), ('THUNG', 'THUG'), ('KDN', 'KDNG'), ('OXA', 'LKPT'), ('GHE', 'LKPT')
on conflict (old_code) do nothing;

-- ---------------------------------------------------------------------------------------------------------------------
-- 2. Bảng đếm STT theo tháng và bảng đầu LSX
-- ---------------------------------------------------------------------------------------------------------------------
create table if not exists public.lsx_seq (
  yyyymm     text primary key check (yyyymm ~ '^\d{4}(0[1-9]|1[0-2])$'),
  last       int not null check (last between 0 and 9999),
  updated_at timestamptz not null default now()
);
comment on table public.lsx_seq is '0025: số thứ tự LSX đã cấp lớn nhất trong tháng (chung cả khối). Không bao giờ giảm: LSX hủy / xóa vẫn giữ số';

create table if not exists public.lsx_plan (
  code         text primary key,
  yyyymm       text not null,
  seq          int not null check (seq between 1 and 9999),
  plant        text not null references public.plant(code) on update cascade,
  line         text not null check (line ~ '^[A-Z0-9]{4}$'),
  kind         text not null check (kind in ('L', 'M', 'F')),
  po           text not null default '',
  order_name   text not null default '',
  origin_code  text references public.lsx_plan(code) on update cascade,
  status       text not null default 'DANG_CHAY' check (status in ('DANG_CHAY', 'TAM_DUNG', 'HUY', 'HOAN_THANH')),
  note         text,
  created_at   timestamptz not null default now(),
  created_by   uuid,
  created_name text,
  constraint lsx_plan_seq_uq unique (yyyymm, seq),
  constraint lsx_plan_code_ok check (code = plant || '-' || line || '-' || yyyymm || '-' || lpad(seq::text, 4, '0') || '-' || kind),
  constraint lsx_plan_f_origin check ((kind = 'F') = (origin_code is not null))
);
comment on table public.lsx_plan is '0025: đầu LSX chung (mã do máy chủ cấp). Chi tiết ở items.lsx = code';
create index if not exists lsx_plan_po_idx on public.lsx_plan (po);
create index if not exists lsx_plan_origin_idx on public.lsx_plan (origin_code) where origin_code is not null;

do $$ declare t text; begin
  foreach t in array array['lsx_cat_map', 'lsx_seq', 'lsx_plan'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('drop policy if exists "read %s" on public.%I', t, t);
    execute format('create policy "read %s" on public.%I for select to authenticated using ((select public.is_active()))', t, t);
  end loop;
end $$;

alter table public.items add column if not exists lsx_old text;
comment on column public.items.lsx_old is '0025: mã LSX của hệ thống Tiến độ SX cũ (chuyển dữ liệu), để nhãn QR cũ quét ra đúng LSX';
create index if not exists items_lsx_old_idx on public.items (lsx_old) where lsx_old is not null;

-- ---------------------------------------------------------------------------------------------------------------------
-- 3. Cú pháp mã LSX
-- ---------------------------------------------------------------------------------------------------------------------
-- Dạng chuẩn. Nhận mã mới (ưu tiên) và vẫn nhận dạng cũ <Hạng mục>.<STT>/<Tháng> cho dữ liệu lịch sử. null = sai cú pháp.
create or replace function public.lsx_norm(p text) returns text
language sql immutable parallel safe as $$
  select case
    when n is not null and n[4]::int between 1 and 9999 and substr(n[3], 5, 2)::int between 1 and 12
      then upper(n[1]) || '-' || upper(n[2]) || '-' || n[3] || '-' || lpad(n[4]::int::text, 4, '0') || '-' || upper(n[5])
    when n is null and m is not null and m[2]::numeric >= 1 and m[3]::int between 1 and 12
      then upper(m[1]) || '.' || (m[2]::numeric)::text || '/' || lpad(m[3]::int::text, 2, '0')
    end
    from (select pg_catalog.regexp_match(coalesce(p, ''), '^\s*([A-Za-z0-9]{2,10})\s*-\s*([A-Za-z0-9]{4})\s*-\s*(\d{6})\s*-\s*(\d{1,4})\s*-\s*([LMFlmf])\s*$') as n,
                 pg_catalog.regexp_match(coalesce(p, ''), '^\s*([A-Za-z][A-Za-z0-9]{0,19})\s*\.\s*(\d{1,9})\s*/\s*(\d{1,2})\s*$') as m) x
$$;
comment on function public.lsx_norm(text) is '0025: dạng chuẩn LSX. Mới: NM-DÒNG-YYYYMM-STT-LOẠI; vẫn nhận dạng cũ HẠNG_MỤC.STT/TT cho lịch sử; null = sai cú pháp';

create or replace function public.lsx_is_new(p text) returns boolean
language sql immutable parallel safe as $$ select coalesce(public.lsx_norm(p) ~ '^[A-Z0-9]{2,10}-[A-Z0-9]{4}-\d{6}-\d{4}-[LMF]$', false) $$;

-- Chỉ mục trên lsx_norm phải dựng lại vì định nghĩa hàm đổi
do $$ begin
  if to_regclass('public.items_lsx_norm_idx') is not null then reindex index public.items_lsx_norm_idx; end if;
  if to_regclass('public.lsx_history_lsx_norm_idx') is not null then reindex index public.lsx_history_lsx_norm_idx; end if;
end $$;

-- Lỗi LSX (null = hợp lệ). p_strict: bỏ ngoại lệ "LSX đã có chi tiết" (Import theo BOM). Chi tiết chỉ vào LSX đã tạo bằng lsx_create.
create or replace function public.lsx_bad(p text, p_strict boolean default false) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare l text := public.v8_trim(p); c text; st text;
begin
  if l = '' then return 'thiếu LSX'; end if;
  if not p_strict and exists (select 1 from public.items i where i.lsx = l) then return null; end if;   -- LSX đang có chi tiết
  c := public.lsx_norm(l);
  if c is null or not public.lsx_is_new(c) then
    return format('LSX “%s” sai định dạng — đúng dạng <Đầu mối>-<Dòng SP>-<YYYYMM>-<STT>-<Loại>, ví dụ TBCD-SMRM-202612-0005-L', l);
  end if;
  select x.status into st from public.lsx_plan x where x.code = c;
  if not found then
    return format('LSX %s chưa được tạo trong phần mềm — tạo LSX trước (máy chủ cấp số thứ tự) rồi mới nhập chi tiết', c);
  end if;
  if st = 'HUY' then return format('LSX %s đã hủy sản xuất, không nhập thêm chi tiết', c); end if;
  return null;
end $$;

-- Trigger trên items: chặn LSX sai cú pháp / chưa tạo, đưa về dạng chuẩn
create or replace function public.items_lsx_chk() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare m text;
begin
  if tg_op = 'UPDATE' and new.lsx is not distinct from old.lsx then return new; end if;
  new.lsx := public.v8_trim(new.lsx);
  if exists (select 1 from public.items i where i.lsx = new.lsx) then return new; end if;
  m := public.lsx_bad(new.lsx);
  if m is not null then raise exception '%', m using errcode = 'P0001'; end if;
  new.lsx := public.lsx_norm(new.lsx);
  return new;
end $$;

-- Mã hạng mục trên Tổng quan / Nesting: dòng sản phẩm của mã mới (dạng cũ: phần trước dấu chấm như trước)
alter table public.lsx_summary alter column cat set expression as (
  case when lsx ~ '^[A-Z0-9]{2,10}-[A-Z0-9]{4}-\d{6}-\d{4}-[LMF]$' then split_part(lsx, '-', 2)
       when position('.' in lsx) > 1 then upper(btrim(split_part(lsx, '.', 1)))
       else '' end);

-- ---------------------------------------------------------------------------------------------------------------------
-- 4. Tạo LSX (cấp số ở máy chủ) và số dự kiến
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.lsx_ym() returns text
language sql stable as $$ select to_char(now() at time zone 'Asia/Ho_Chi_Minh', 'YYYYMM') $$;

-- Kiểm tham số tạo LSX; trả đầu mối, dòng SP, loại, PO, LSX gốc đã chuẩn hóa
create or replace function public.lsx_args(p jsonb, out plant text, out line text, out kind text, out po text, out origin text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare o public.lsx_plan;
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Tham số không hợp lệ (cần đối tượng JSON)'; end if;
  kind := upper(public.v8_trim(p ->> 'kind'));
  if kind not in ('L', 'M', 'F') then raise exception 'Loại LSX phải là L (hàng loạt), M (mẫu) hoặc F (lỗi)'; end if;
  po := public.v8_trim(p ->> 'po');
  if kind = 'F' then
    select * into o from public.lsx_plan x where x.code = public.lsx_norm(p ->> 'origin');
    if not found then raise exception 'Lệnh F phải chọn LSX gốc đã có trong phần mềm'; end if;
    if o.status = 'HUY' then raise exception 'LSX gốc % đã hủy', o.code; end if;
    plant := o.plant; line := o.line; origin := o.code;          -- lệnh F dùng tiền tố đầu mối của LSX gốc
    if po = '' then po := o.po; end if;
  else
    plant := upper(public.v8_trim(p ->> 'plant'));
    line := upper(public.v8_trim(p ->> 'line'));
    if not exists (select 1 from public.plant x where x.code = plant and x.internal and x.active) then
      raise exception 'Nhà máy đầu mối “%” không hợp lệ (chỉ THCK, NMK, TBCD)', plant;
    end if;
    if not (line = any(public.lsx_cats())) then raise exception 'Dòng sản phẩm “%” không có trong danh mục 12 dòng sản phẩm', line; end if;
  end if;
  if po = '' then raise exception 'Thiếu PO: LSX luôn gắn với một PO khách hàng'; end if;
  if length(po) > 100 then raise exception 'PO tối đa 100 ký tự'; end if;
end $$;

create or replace function public.lsx_create(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare a record; ym text := public.lsx_ym(); n int; c text;
begin
  perform public.perm_need('data.t');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if not public.has_perm('import') then raise exception 'Bạn chưa được cấp quyền tạo / nhập lệnh sản xuất'; end if;
  select * into a from public.lsx_args(p);
  -- Cấp số: khóa dòng đếm của tháng tới hết giao dịch → hai người tạo cùng lúc phải chờ nhau, không trùng số
  insert into public.lsx_seq as s (yyyymm, last, updated_at) values (ym, 1, now())
  on conflict (yyyymm) do update set last = s.last + 1, updated_at = now()
  returning s.last into n;
  if n > 9999 then raise exception 'Tháng % đã dùng hết 9.999 số LSX', ym; end if;
  c := a.plant || '-' || a.line || '-' || ym || '-' || lpad(n::text, 4, '0') || '-' || a.kind;
  insert into public.lsx_plan (code, yyyymm, seq, plant, line, kind, po, order_name, origin_code, note, created_by, created_name)
  values (c, ym, n, a.plant, a.line, a.kind, a.po, coalesce(public.v8_trim(p ->> 'order_name'), ''), a.origin,
          nullif(public.v8_trim(p ->> 'note'), ''), auth.uid(), public.cfg_me());
  return jsonb_build_object('code', c, 'seq', n, 'yyyymm', ym, 'plant', a.plant, 'line', a.line, 'kind', a.kind, 'po', a.po, 'origin', a.origin);
end $$;

-- Số dự kiến (KHÔNG cấp số): mã LSX nếu lưu ngay bây giờ. Người khác lưu trước thì số chính thức sẽ lớn hơn.
create or replace function public.lsx_next_preview(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare a record; ym text := public.lsx_ym(); n int;
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into a from public.lsx_args(p);
  n := coalesce((select s.last from public.lsx_seq s where s.yyyymm = ym), 0) + 1;
  return jsonb_build_object('code', a.plant || '-' || a.line || '-' || ym || '-' || lpad(n::text, 4, '0') || '-' || a.kind, 'seq', n, 'yyyymm', ym,
                            'note', 'Số dự kiến — máy chủ cấp số chính thức khi lưu');
end $$;

-- Danh sách đầu LSX (lọc nhanh, tối đa 500)
create or replace function public.lsx_plan_list(p_q text default null, p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare q text := '%' || lower(public.v8_trim(p_q)) || '%';
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.yyyymm desc, z.seq desc) from (
    select x.code, x.yyyymm, x.seq, x.plant, x.line, x.kind, x.po, x.order_name, x.origin_code, x.status, x.created_at, x.created_name,
           (select count(*) from public.items i where i.lsx = x.code and i.cancel_at is null) as n_items,
           (select s.pct from public.lsx_summary s where s.lsx = x.code) as pct
      from public.lsx_plan x
     where p_q is null or public.v8_trim(p_q) = '' or lower(x.code || ' ' || x.po || ' ' || x.order_name) like q
     order by x.yyyymm desc, x.seq desc
     limit least(greatest(coalesce(p_limit, 200), 1), 500)) z), '[]'::jsonb);
end $$;

-- Quản trị viên sửa bảng đối chiếu mã cũ. p: {old_code, new_code, note?, delete?}
create or replace function public.lsx_cat_map_put(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare o text := upper(public.v8_trim(p ->> 'old_code')); n text := upper(public.v8_trim(p ->> 'new_code')); r public.lsx_cat_map;
begin
  perform public.perm_admin();
  perform public.perm_need('cat.s');
  if o !~ '^[A-Z0-9]{1,20}$' then raise exception 'Mã cũ chỉ gồm chữ không dấu và số, tối đa 20 ký tự'; end if;
  if coalesce((p ->> 'delete')::boolean, false) then
    delete from public.lsx_cat_map x where x.old_code = o;
    return jsonb_build_object('deleted', found);
  end if;
  if not (n = any(public.lsx_cats())) then raise exception 'Dòng sản phẩm “%” không có trong danh mục 12 dòng sản phẩm', n; end if;
  insert into public.lsx_cat_map as x (old_code, new_code, note, updated_at, updated_by)
  values (o, n, nullif(public.v8_trim(p ->> 'note'), ''), now(), public.cfg_me())
  on conflict (old_code) do update set new_code = excluded.new_code, note = excluded.note, updated_at = now(), updated_by = excluded.updated_by
  returning * into r;
  return to_jsonb(r);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 5. Dữ liệu màn hình Danh mục sản xuất (chỉ đọc)
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.cat_view() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare sg jsonb;
begin
  perform public.perm_need('cat.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm'; end if;
  select s.value into sg from public.app_settings s where s.key = 'stage_groups';
  return jsonb_build_object(
    'plants', coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'name', p.name, 'internal', p.internal, 'active', p.active, 'seq', p.seq,
                 'aliases', coalesce((select jsonb_agg(jsonb_build_object('alias', a.alias, 'workshop', a.workshop, 'workshop_name', a.workshop_name, 'note', a.note)
                                       order by a.alias) from public.plant_alias a where a.plant = p.code), '[]'::jsonb)) order by p.seq, p.code)
               from public.plant p), '[]'::jsonb),
    'fac_names', coalesce((select jsonb_agg(jsonb_build_object('name', f, 'plant', (select z.plant from public.plant_of(f) z),
                 'workshop', (select z.workshop from public.plant_of(f) z)) order by o)
               from jsonb_array_elements_text(case when jsonb_typeof(sg -> 'list') = 'array' then sg -> 'list' else '[]'::jsonb end) with ordinality u(f, o)), '[]'::jsonb),
    'groups', coalesce((select jsonb_agg(jsonb_build_object('id', g ->> 'id', 'name', g ->> 'n',
                 'n_stages', (select count(*) from jsonb_each_text(case when jsonb_typeof(sg -> 'smap') = 'object' then sg -> 'smap' else '{}'::jsonb end) m where m.value = g ->> 'id'))
                 order by o)
               from jsonb_array_elements(case when jsonb_typeof(sg -> 'sub') = 'array' then sg -> 'sub' else '[]'::jsonb end) with ordinality u(g, o)
              where jsonb_typeof(g) = 'object'), '[]'::jsonb),
    'stages', coalesce((select jsonb_agg(jsonb_build_object('name', s.name, 'seq', s.seq, 'fac', x.fac, 'plant', x.plant, 'internal', x.internal,
                 'workshop', x.workshop, 'workshop_name', x.workshop_name, 'kind', x.kind, 'kind_auto', x.kind_auto,
                 'group', case when jsonb_typeof(sg -> 'smap') = 'object' then sg -> 'smap' ->> s.name end) order by s.seq, s.name)
               from public.stages s cross join lateral public.stage_plant(s.name) x), '[]'::jsonb),
    'units', coalesce((select a.value -> 'list' from public.app_settings a where a.key = 'units' and jsonb_typeof(a.value -> 'list') = 'array'), '[]'::jsonb),
    'lines', coalesce((select a.value -> 'list' from public.app_settings a where a.key = 'lsx_cats' and jsonb_typeof(a.value -> 'list') = 'array'), '[]'::jsonb),
    'cat_map', coalesce((select jsonb_agg(to_jsonb(m) order by m.old_code) from public.lsx_cat_map m), '[]'::jsonb),
    'processes', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name, 'stages', to_jsonb(r.stages), 'seq', r.seq) order by r.seq, r.name)
               from public.processes r), '[]'::jsonb));
end $$;

do $$ declare f text; begin
  foreach f in array array['lsx_norm(text)', 'lsx_is_new(text)', 'lsx_bad(text, boolean)', 'lsx_ym()', 'lsx_args(jsonb)', 'lsx_create(jsonb)',
                           'lsx_next_preview(jsonb)', 'lsx_plan_list(text, int)', 'lsx_cat_map_put(jsonb)', 'cat_view()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  revoke all on function public.items_lsx_chk() from public, anon, authenticated;
end $$;

notify pgrst, 'reload schema';
$m0025$;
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
