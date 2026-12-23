-- =====================================================================
-- 0036 · Khối chung, số liệu tách theo nhà máy (docs/quy-tac-nghiep-vu.md mục 11)
--  - Phạm vi xem số liệu theo nhà máy: profiles.xem_nm (trống = suy từ nhà máy của người dùng); máy chủ kiểm ở mọi hàm đọc đơn hàng
--  - Không ghi được chứng từ đơn hàng của nhà máy ngoài phạm vi (trigger)
--  - dh_tong_quan(p): chỉ số theo từng nhà máy, so với kỳ trước, 12 tháng
--  - Tổng quan sản xuất: tq_nha_may, ovw_stats, bc_tien_do theo phạm vi; tq_san_luong(nhà máy)
-- =====================================================================
do $mig$
declare v text := '0036'; nm text := 'pham_vi_nha_may'; old record; ck text;
  b text := $m0036$
-- 1. Phạm vi ------------------------------------------------------------------------------------------------------------
alter table public.profiles add column if not exists xem_nm text[];
alter table public.profiles drop constraint if exists profiles_xem_nm_check;
alter table public.profiles add constraint profiles_xem_nm_check check (xem_nm is null or (cardinality(xem_nm) > 0 and xem_nm <@ array['THCK','NMK','TBCD']));
comment on column public.profiles.xem_nm is '0036: nhà máy được xem số liệu; null = theo nhà máy của người dùng (KHOI = cả 3)';

create or replace function public.nm_duoc(p_user uuid default null) returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select case
    -- không có phiên đăng nhập: lệnh chạy trực tiếp trên máy chủ (seed, bảo trì)
    when coalesce(p_user, auth.uid()) is null then array['THCK','NMK','TBCD']
    else coalesce((select case when p.role = 'admin' then array['THCK','NMK','TBCD']
                               when p.xem_nm is not null then array(select x from unnest(array['THCK','NMK','TBCD']) x where x = any(p.xem_nm))
                               when p.plant = 'KHOI' then array['THCK','NMK','TBCD']
                               else array[p.plant] end
                     from public.profiles p where p.id = coalesce(p_user, auth.uid())), '{}') end
$$;
create or replace function public.nm_ok(p_plant text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$ select p_plant = any(public.nm_duoc()) $$;

create or replace function public.nv_xem_put(p_id uuid, p_nm jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare a text[]; r public.profiles;
begin
  perform public.perm_admin();
  if jsonb_typeof(p_nm) = 'array' then a := array(select distinct upper(btrim(x)) from jsonb_array_elements_text(p_nm) x); end if;
  if a is not null and (cardinality(a) = 0 or not a <@ array['THCK','NMK','TBCD']) then raise exception 'Phạm vi nhà máy không hợp lệ'; end if;
  update public.profiles x set xem_nm = a where x.id = p_id returning * into r;
  if not found then raise exception 'Không tìm thấy nhân sự'; end if;
  return public.nv_row(r);
end $$;

-- 2. Chặn ghi chứng từ của nhà máy ngoài phạm vi ------------------------------------------------------------------------
create or replace function public.dh_nm_cua(p_ent text, p_id bigint) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select case p_ent
    when 'po' then (select plant from public.po where id = p_id)
    when 'bg' then (select plant from public.quote where id = p_id)
    when 'bb' then (select p.plant from public.bb_note n join public.po p on p.id = n.po_id where n.id = p_id) end
$$;
create or replace function public.dh_nm_chan() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare r jsonb; pl text[] := '{}'; x text;
begin
  if tg_op <> 'INSERT' then
    r := to_jsonb(old);
    pl := pl || case tg_table_name when 'po' then r ->> 'plant' when 'quote' then r ->> 'plant'
                  when 'dh_file' then public.dh_nm_cua(r ->> 'ent', (r ->> 'ent_id')::bigint)
                  else public.dh_nm_cua('po', (r ->> 'po_id')::bigint) end;
  end if;
  if tg_op <> 'DELETE' then
    r := to_jsonb(new);
    pl := pl || case tg_table_name when 'po' then r ->> 'plant' when 'quote' then r ->> 'plant'
                  when 'dh_file' then public.dh_nm_cua(r ->> 'ent', (r ->> 'ent_id')::bigint)
                  else public.dh_nm_cua('po', (r ->> 'po_id')::bigint) end;
  end if;
  foreach x in array pl loop
    if x is not null and not public.nm_ok(x) then raise exception 'Bạn không có quyền với dữ liệu của nhà máy %', x; end if;
  end loop;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
do $$ declare t text; begin
  foreach t in array array['po', 'quote', 'po_risk', 'po_comm', 'bb_note', 'dh_file'] loop
    execute format('drop trigger if exists zz_nm_chan on public.%I', t);
    execute format('create trigger zz_nm_chan before insert or update or delete on public.%I for each row execute function public.dh_nm_chan()', t);
  end loop;
end $$;

-- 3. Tổng quan đơn hàng -------------------------------------------------------------------------------------------------
drop function if exists public.dh_tong_quan();
create or replace function public.dh_tong_quan(p jsonb default '{}') returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare g boolean; nm text[]; td date := public.v8_today(); ky text; tu date; den date; moc date; ptu date; pden date; pmoc date;
        lui interval; loai_ text; rows_ jsonb; cur_ jsonb; prev_ jsonb; months_ jsonb;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  nm := public.nm_duoc();
  ky := coalesce(nullif(p ->> 'ky', ''), 'thang');
  if ky not in ('thang', 'quy', 'nam', 'tuy') then raise exception 'Kỳ không hợp lệ'; end if;
  loai_ := coalesce(p ->> 'loai', '');
  if ky = 'tuy' then
    tu := public.dh_date(p ->> 'tu', 'Từ ngày'); den := public.dh_date(p ->> 'den', 'Đến ngày');
    if tu is null or den is null then raise exception 'Chưa chọn khoảng ngày'; end if;
    if den < tu then raise exception 'Đến ngày phải sau từ ngày'; end if;
    moc := least(den, td);
    pden := tu - 1; ptu := tu - (den - tu + 1); pmoc := pden;
  else
    lui := case ky when 'thang' then interval '1 month' when 'quy' then interval '3 months' else interval '1 year' end;
    tu := date_trunc(case ky when 'thang' then 'month' when 'quy' then 'quarter' else 'year' end, td)::date;
    den := (tu + lui)::date - 1;
    moc := td;
    -- kỳ trước: cùng khoảng đã trôi qua (đến cùng ngày của kỳ trước)
    ptu := (tu - lui)::date; pden := least((td - lui)::date, tu - 1); pmoc := pden;
  end if;

  -- mỗi PO (không tính hủy) một dòng, kèm nhà máy tham gia
  rows_ := coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'plant', x.plant, 'nhan', coalesce(x.received_date, x.po_date),
        'usd', (r.j ->> 'value_usd')::numeric, 'vnd', (r.j ->> 'value_vnd')::numeric, 'nguy', r.j ->> 'delay' = 'NGUY_CO',
        'dung', x.status_manual is not null,
        'dong_tay', case when x.stage_manual = 'HOAN_THANH' then (x.stage_at at time zone 'Asia/Ho_Chi_Minh')::date end,
        'loai', case when (r.j -> 'attrs' ->> 'thaco')::boolean then 'THACO' else 'NGOAI' end,
        'co', (select coalesce(jsonb_agg(distinct sp.plant), '[]'::jsonb) from public.lsx_plan y join public.items i on i.lsx = y.code
                 cross join lateral jsonb_array_elements_text(case when jsonb_typeof(i.steps) = 'array' then i.steps else '[]'::jsonb end) t(stage)
                 cross join lateral public.stage_plant(t.stage) sp
                where y.po_id = x.id and y.status <> 'HUY' and i.cancel_at is null and sp.plant in ('THCK', 'NMK', 'TBCD'))))
      from public.po x cross join lateral (select public.po_row(x, g) as j) r
     where x.status_manual is distinct from 'HUY'), '[]'::jsonb);

  with r as (
    select * from jsonb_to_recordset(rows_) as z(id bigint, plant text, nhan date, usd numeric, vnd numeric, nguy boolean, dung boolean, dong_tay date, loai text, co jsonb)
  ), dot as (
    select r.id, r.plant, r.loai, (b ->> 'done_date')::date as xong, (b ->> 'on_time')::boolean as dung_han
      from r cross join lateral jsonb_array_elements(public.po_batches(r.id)) b
  ), k as (
    select 'cur' as k, moc as moc, tu as a, moc as b union all select 'prev', pmoc, ptu, pden
  ), t as (  -- trạng thái từng PO tại ngày mốc
    select k.k, k.moc, r.*, q.con, q.tre,
           (q.mo and (r.dong_tay is null or r.dong_tay > k.moc)) as mo
      from k cross join r cross join lateral (
        select coalesce(sum(greatest(l.qty - coalesce(d.q, 0), 0)), 0) as con,
               count(l.id) = 0 or bool_or(coalesce(d.q, 0) < l.qty) as mo,
               exists (select 1 from public.po_delivery dv join public.po_delivery_line dl on dl.delivery_id = dv.id
                        where dv.po_id = r.id and dv.due < k.moc
                          and dl.qty > coalesce((select sum(bl.qty) from public.bb_note_line bl join public.bb_note n on n.id = bl.note_id
                                   where n.delivery_id = dv.id and bl.po_line_id = dl.line_id and n.status = 'DA_DUYET' and n.deliver_date <= k.moc), 0)) as tre
          from public.po_line l left join lateral (
                 select sum(bl.qty) as q from public.bb_note_line bl join public.bb_note n on n.id = bl.note_id
                  where bl.po_line_id = l.id and n.status = 'DA_DUYET' and n.deliver_date <= k.moc) d on true
         where l.po_id = r.id) q
     where r.nhan <= k.moc and (loai_ = '' or r.loai = loai_)
  ), pv as (  -- phạm vi: từng nhà máy được xem, và Toàn khối khi được xem đủ 3
    select x as pv, array[x] as ds from unnest(nm) x
    union all select 'TONG', nm where cardinality(nm) = 3
  ), m as (
    select k.k, pv.pv, jsonb_build_object(
      'open', a.open, 'usd', case when g then a.usd end, 'vnd', case when g then a.vnd end, 'remain', a.remain, 'late', a.late,
      'risk', case when k.moc = td then a.risk end,
      'join', case when pv.pv <> 'TONG' then (select count(*) from t where t.k = k.k and t.mo and t.co ? pv.pv) end,
      'dh_done', (select count(*) from dot where dot.plant = any(pv.ds) and (loai_ = '' or dot.loai = loai_) and dot.xong between k.a and k.b),
      'dh_ok', (select count(*) from dot where dot.plant = any(pv.ds) and (loai_ = '' or dot.loai = loai_) and dot.xong between k.a and k.b and dot.dung_han),
      'bb', (select count(*) from public.bb_note n join r on r.id = n.po_id
              where r.plant = any(pv.ds) and (loai_ = '' or r.loai = loai_) and n.kind = 'KHACH'
                and (n.created_at at time zone 'Asia/Ho_Chi_Minh')::date <= k.moc
                and (n.status in ('CHO_KT', 'CHO_DUYET') or (n.status = 'DA_DUYET' and (n.approved_at at time zone 'Asia/Ho_Chi_Minh')::date > k.moc))),
      'rr', (select count(*) from public.po_risk rk join r on r.id = rk.po_id
              where r.plant = any(pv.ds) and (loai_ = '' or r.loai = loai_) and (rk.created_at at time zone 'Asia/Ho_Chi_Minh')::date <= k.moc
                and (rk.status <> 'XONG' or (rk.updated_at at time zone 'Asia/Ho_Chi_Minh')::date > k.moc))) as j
      from k cross join pv cross join lateral (
        select count(*) as open, coalesce(sum(t.usd), 0) as usd, coalesce(sum(t.vnd), 0) as vnd, coalesce(sum(t.con), 0) as remain,
               count(*) filter (where t.tre and not t.dung) as late, count(*) filter (where t.nguy and not t.tre) as risk
          from t where t.k = k.k and t.mo and t.plant = any(pv.ds)) a
  )
  select (select coalesce(jsonb_object_agg(m.pv, m.j), '{}') from m where m.k = 'cur'),
         (select coalesce(jsonb_object_agg(m.pv, m.j), '{}') from m where m.k = 'prev'),
         -- 12 tháng đến tháng của ngày mốc: PO nhận và đợt giao đủ, theo nhà máy × loại khách
         (select coalesce(jsonb_agg(jsonb_build_object('ym', z.ym, 'plant', z.plant, 'loai', z.loai, 'n', z.n,
                    'usd', case when g then z.usd end, 'vnd', case when g then z.vnd end, 'done', z.done, 'ok', z.ok) order by z.ym, z.plant, z.loai), '[]')
            from (select u.ym, u.plant, u.loai, sum(u.n)::int as n, sum(u.usd) as usd, sum(u.vnd) as vnd, sum(u.done)::int as done, sum(u.ok)::int as ok
                    from (select to_char(r.nhan, 'YYYY-MM') as ym, r.plant, r.loai, 1 as n, coalesce(r.usd, 0) as usd, coalesce(r.vnd, 0) as vnd, 0 as done, 0 as ok
                            from r where r.plant = any(nm) and r.nhan > (date_trunc('month', moc) - interval '11 months')::date - 1 and r.nhan <= moc
                          union all
                          select to_char(dot.xong, 'YYYY-MM'), dot.plant, dot.loai, 0, 0, 0, 1, dot.dung_han::int
                            from dot where dot.plant = any(nm) and dot.xong >= (date_trunc('month', moc) - interval '11 months')::date and dot.xong <= moc) u
                   group by u.ym, u.plant, u.loai) z)
    into cur_, prev_, months_;

  return jsonb_build_object('can_gia', g, 'allowed', to_jsonb(nm), 'today', td, 'tu', tu, 'den', den, 'moc', moc,
    'ptu', ptu, 'pden', pden, 'pmoc', pmoc, 'cur', cur_, 'prev', prev_, 'months', months_);
end $$;

-- 4. Sản lượng và công đoạn chậm của một nhà máy (Tổng quan sản xuất)
create or replace function public.tq_san_luong(p_nm text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare ss text[];
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nm_ok(p_nm) then raise exception 'Bạn không có quyền xem số liệu nhà máy %', p_nm; end if;
  ss := array(select s.name from public.stages s cross join lateral public.stage_plant(s.name) sp
               where sp.plant = p_nm and (public.is_admin() or s.name = any(coalesce(public.my_stages(), '{}'))));
  if cardinality(ss) = 0 then return jsonb_build_object('days', '[]'::jsonb, 'slow', '[]'::jsonb); end if;
  return public.ovw_stats(null, ss);
end $$;

-- 5. Hàm đọc đã có: thêm điều kiện phạm vi nhà máy -----------------------------------------------------------------------
create or replace function public.my_profile() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare p public.profiles;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into p from public.profiles x where x.id = auth.uid();
  if not found then raise exception 'Không tìm thấy hồ sơ tài khoản, liên hệ quản trị viên'; end if;
  return jsonb_build_object('id', p.id, 'msnv', public.msnv_of(p.email), 'full_name', coalesce(nullif(p.full_name, ''), public.msnv_of(p.email)),
    'role', p.role, 'cv', case when p.role = 'admin' then 'qt' else p.perms ->> 'cv' end, 'plant', p.plant, 'nm', to_jsonb(public.nm_duoc(p.id)), 'io_title', p.io_title,
    'locked', p.locked, 'must_change_pw', p.must_change_pw,
    'rights', case when p.role = 'admin' then (select to_jsonb(array_agg(c.code order by c.o)) from public.perm_codes() c)
                   when jsonb_typeof(p.perms -> 'r') = 'array' then p.perms -> 'r' else '[]'::jsonb end);
end $$;
create or replace function public.nv_row(p public.profiles) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', p.id, 'msnv', public.msnv_of(p.email), 'full_name', coalesce(p.full_name, ''),
    'plant', p.plant, 'xem_nm', to_jsonb(p.xem_nm), 'cv', case when p.role = 'admin' then 'qt' else p.perms ->> 'cv' end,
    'cv_name', (select g.name from public.role_rights g where g.cv = case when p.role = 'admin' then 'qt' else p.perms ->> 'cv' end),
    'role', p.role, 'io_title', p.io_title, 'locked', p.locked, 'must_change_pw', p.must_change_pw,
    'msnv_ok', public.msnv_of(p.email) ~ '^[0-9]+$')
$$;
create or replace function public.po_list(p jsonb default '{}') returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare g boolean; q text := lower(public.v8_trim(p ->> 'q')); nd bigint := (p ->> 'node_id')::bigint;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  return jsonb_build_object('can_gia', g, 'rows', coalesce((
    select jsonb_agg(z.j order by z.po_date desc, z.id desc) from (
      select x.id, x.po_date, public.po_row(x, g) as j
        from public.po x join public.customer k on k.id = x.customer_id
       where public.nm_ok(x.plant)
         and (q = '' or position(q in lower(x.po_no || ' ' || k.name || ' ' || k.code || ' ' || x.project)) > 0)
         and (nd is null or k.node_id in (select public.kh_sub(nd)))
         and (coalesce(p ->> 'plant', '') = '' or x.plant = p ->> 'plant')) z
     where (coalesce(p ->> 'status', '') = '' or z.j ->> 'status' = p ->> 'status')
       and (coalesce(p ->> 'delay', '') = '' or z.j ->> 'delay' = p ->> 'delay')), '[]'::jsonb));
end $$;
create or replace function public.po_get(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare g boolean; x public.po; r jsonb; auto text; full_ boolean;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  select * into x from public.po where id = p_id;
  if not found then raise exception 'Không tìm thấy PO'; end if;
  if not public.nm_ok(x.plant) then raise exception 'Bạn không có quyền xem PO của nhà máy %', x.plant; end if;
  r := public.po_row(x, g);
  auto := r ->> 'stage_auto';
  full_ := r ->> 'done_date' is not null;
  return r || jsonb_build_object('can_gia', g, 'note', x.note, 'created_name', x.created_name, 'created_at', x.created_at,
    'input_usd', case when g then x.value_usd end, 'input_vnd', case when g then x.value_vnd end,
    'stage_reason', x.stage_reason, 'stage_at', x.stage_at, 'stage_by_name', x.stage_by_name,
    -- gợi ý quay về tự tính khi dữ liệu đã thay đổi so với lúc chỉnh tay
    'stage_suggest', x.stage_manual is not null and auto <> x.stage_manual and auto is distinct from x.stage_auto_at_set,
    'stage_dates', jsonb_strip_nulls(jsonb_build_object(
      'TIEP_NHAN', x.received_date,
      'CHUAN_BI', (select (min(z.created_at) at time zone 'Asia/Ho_Chi_Minh')::date from public.lsx_plan z where z.po_id = p_id and z.status <> 'HUY'),
      'SAN_XUAT', (select (min(pr.created_at) at time zone 'Asia/Ho_Chi_Minh')::date from public.progress pr join public.items i on i.id = pr.item_id
                     join public.lsx_plan z on z.code = i.lsx where z.po_id = p_id and z.status <> 'HUY'),
      'NGHIEM_THU', case when auto in ('NGHIEM_THU', 'GIAO_HANG', 'HOAN_THANH') and not exists (
                        select 1 from public.items i join public.lsx_plan z on z.code = i.lsx
                         where z.po_id = p_id and z.status <> 'HUY' and i.cancel_at is null and i.qty_required > 0
                           and jsonb_typeof(i.steps) = 'array' and jsonb_array_length(i.steps) > 0
                           and coalesce((select sum(s.qty) from public.item_stage_summary s where s.item_id = i.id and s.k = jsonb_array_length(i.steps) - 1), 0) < i.qty_required)
                      then (select (max(pr.created_at) at time zone 'Asia/Ho_Chi_Minh')::date from public.progress pr join public.items i on i.id = pr.item_id
                              join public.lsx_plan z on z.code = i.lsx where z.po_id = p_id and z.status <> 'HUY') end,
      'GIAO_HANG', (select min(n.deliver_date) from public.bb_note n where n.po_id = p_id and n.status = 'DA_DUYET'),
      'HOAN_THANH', case when full_ then r ->> 'done_date' end))
      || case when x.stage_manual is not null then jsonb_build_object(x.stage_manual, (x.stage_at at time zone 'Asia/Ho_Chi_Minh')::date) else '{}'::jsonb end,
    'co_plants', coalesce((select jsonb_agg(z.plant order by z.plant) from (
        select distinct sp.plant from public.lsx_plan y join public.items i on i.lsx = y.code
          cross join lateral jsonb_array_elements_text(case when jsonb_typeof(i.steps) = 'array' then i.steps else '[]'::jsonb end) t(stage)
          cross join lateral public.stage_plant(t.stage) sp
         where y.po_id = p_id and y.status <> 'HUY' and i.cancel_at is null and sp.plant is not null and sp.plant <> x.plant) z), '[]'::jsonb),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'seq', l.seq, 'name', l.name, 'code', l.code, 'qty', l.qty, 'unit', l.unit,
        'due', l.due, 'price_usd', case when g then l.price_usd end, 'price_vnd', case when g then l.price_vnd end,
        'delivered', public.bb_done(l.id), 'noted', public.bb_noted(l.id), 'prod', public.po_line_prod(l.id),
        'ready', public.po_line_ready(l.id),
        'qty_l', coalesce((select sum(k.qty) from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code
                    where k.line_id = l.id and z.kind = 'L' and z.status <> 'HUY'), 0)) order by l.seq)
      from public.po_line l where l.po_id = p_id), '[]'::jsonb),
    'batches', public.po_batches(p_id),
    'lsx', coalesce((select jsonb_agg(jsonb_build_object('code', z.code, 'kind', z.kind, 'src', z.src, 'status', z.status,
        'order_name', z.order_name, 'plant', z.plant, 'pct', coalesce(s.pct, 0), 'n_items', coalesce(s.n_items, 0),
        'late', coalesce(s.due_min_open < public.v8_today(), false) and z.status <> 'HUY',
        'lines', coalesce((select jsonb_agg(jsonb_build_object('line_id', k.line_id, 'qty', k.qty)) from public.lsx_po_line k where k.lsx_code = z.code), '[]'::jsonb))
        order by z.yyyymm, z.seq) from public.lsx_plan z left join public.lsx_summary s on s.lsx = z.code where z.po_id = p_id), '[]'::jsonb),
    'notes', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'doc_no', n.doc_no, 'status', n.status, 'deliver_date', n.deliver_date,
        'qty', (select sum(bl.qty) from public.bb_note_line bl where bl.note_id = n.id), 'created_name', n.created_name) order by n.id)
        from public.bb_note n where n.po_id = p_id), '[]'::jsonb),
    'risks', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'content', k.content, 'level', k.level,
        'owner', public.dh_nguoi(k.owner_user, k.owner_name), 'due', k.due, 'status', k.status, 'note', k.note, 'at', k.created_at, 'by_name', k.created_name)
        order by (k.status = 'XONG'), case k.level when 'CAO' then 0 when 'TB' then 1 else 2 end, k.due nulls last, k.id) from public.po_risk k where k.po_id = p_id), '[]'::jsonb),
    'comms', coalesce((select jsonb_agg(to_jsonb(c) order by c.id desc) from public.po_comm c where c.po_id = p_id), '[]'::jsonb),
    'files', public.dh_files('po', p_id),
    'logs', public.dh_logs('po', p_id, g));
end $$;
create or replace function public.giao_hang_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('po.x');
  return coalesce((select jsonb_agg(b.j || jsonb_build_object('po_id', p.id, 'po_no', p.po_no, 'customer_name', k.name, 'plant', p.plant,
      'status_manual', p.status_manual) order by b.j ->> 'due', p.po_no)
    from public.po p join public.customer k on k.id = p.customer_id cross join lateral jsonb_array_elements(public.po_batches(p.id)) b(j)
   where p.status_manual is distinct from 'HUY' and public.nm_ok(p.plant)), '[]'::jsonb);
end $$;
create or replace function public.kh_tree() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare g boolean;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  return (
    with r as (select public.po_row(p, g) as j from public.po p where p.status_manual is distinct from 'HUY' and public.nm_ok(p.plant)),
    m as (select (j ->> 'node_id')::bigint as node, (j ->> 'customer_id')::bigint as cus,
                 (j ->> 'value_usd')::numeric as usd, (j ->> 'value_vnd')::numeric as vnd, j ->> 'delay' as delay from r)
    select jsonb_build_object('can_gia', g,
      'nodes', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'parent_id', n.parent_id, 'name', n.name, 'tag', n.tag, 'sort', n.sort,
                   'n_po', a.n, 'n_late', a.late, 'usd', a.usd, 'vnd', a.vnd) order by n.sort, n.id)
                 from public.customer_node n cross join lateral (
                   select count(*) as n, count(*) filter (where m.delay = 'TRE') as late, sum(m.usd) as usd, sum(m.vnd) as vnd
                     from m where m.node in (select public.kh_sub(n.id))) a), '[]'::jsonb),
      'customers', coalesce((select jsonb_agg(to_jsonb(k) || jsonb_build_object('attrs', public.kh_attrs(k.node_id),
                   'n_po', (select count(*) from m where m.cus = k.id)) order by k.name) from public.customer k), '[]'::jsonb)));
end $$;
create or replace function public.kh_ho_so(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare bb boolean;
begin
  perform public.dh_need('po.x');
  bb := public.can_do('bbgh.x');
  return jsonb_build_object(
    'comms', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'content', c.content, 'at', c.at, 'by_name', c.by_name, 'po_id', p.id, 'po_no', p.po_no) order by c.id desc)
        from public.po_comm c join public.po p on p.id = c.po_id where p.customer_id = p_id and public.nm_ok(p.plant)), '[]'::jsonb),
    'files', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'path', f.path, 'url', f.url, 'name', f.name, 'size', f.size,
          'at', f.created_at, 'by_name', f.created_name, 'mine', false, 'po_id', p.id, 'po_no', p.po_no) order by f.id desc)
        from public.dh_file f
        join public.po p on (f.ent = 'po' and f.ent_id = p.id)
          or (f.ent = 'bb' and f.ent_id in (select n.id from public.bb_note n where n.po_id = p.id and n.status <> 'NHAP'))
       where p.customer_id = p_id and public.nm_ok(p.plant)), '[]'::jsonb),
    'notes', case when bb then coalesce((select jsonb_agg(public.bb_row(n) order by n.id desc) from public.bb_note n join public.po p on p.id = n.po_id
        where p.customer_id = p_id and n.status <> 'NHAP' and public.nm_ok(p.plant)), '[]'::jsonb) else '[]'::jsonb end);
end $$;
create or replace function public.bbgh_list(p_status text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('bbgh.x');
  return coalesce((select jsonb_agg(public.bb_row(n) order by n.id desc) from public.bb_note n
                    where n.kind = 'KHACH' and public.nm_ok(public.dh_nm_cua('po', n.po_id)) and (n.status <> 'NHAP' or n.created_by is not distinct from auth.uid()) and (coalesce(p_status, '') = '' or n.status = p_status)), '[]'::jsonb);
end $$;
create or replace function public.bbgh_get(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare n public.bb_note;
begin
  perform public.dh_need('bbgh.x');
  select * into n from public.bb_note where id = p_id and kind = 'KHACH';
  if not found or not public.nm_ok(public.dh_nm_cua('po', n.po_id)) then raise exception 'Không tìm thấy BBGH'; end if;
  return public.bb_row(n) || jsonb_build_object(
    'lines', coalesce((select jsonb_agg(jsonb_build_object('line_id', l.id, 'seq', l.seq, 'name', l.name, 'code', l.code, 'unit', l.unit, 'qty', bl.qty, 'po_qty', l.qty,
        'before', (select coalesce(sum(b2.qty), 0) from public.bb_note_line b2 join public.bb_note n2 on n2.id = b2.note_id
                    where b2.po_line_id = l.id and n2.status = 'DA_DUYET' and n2.id <> p_id and (n.approved_at is null or n2.approved_at < n.approved_at))) order by l.seq)
                 from public.bb_note_line bl join public.po_line l on l.id = bl.po_line_id where bl.note_id = p_id), '[]'::jsonb),
    'customer', (select jsonb_build_object('name', k.name, 'code', k.code, 'tax_code', k.tax_code, 'address', k.address, 'contact', k.contact, 'phone', k.phone)
                   from public.po x join public.customer k on k.id = x.customer_id where x.id = n.po_id),
    'files', public.dh_files('bb', p_id), 'logs', public.dh_logs('bb', p_id, false));
end $$;
create or replace function public.bbgh_po_open() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('bbgh.lap');
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'po_no', p.po_no, 'customer_name', k.name, 'batches', public.po_batches(p.id)) order by p.id desc)
    from public.po p join public.customer k on k.id = p.customer_id
   where p.status_manual is null and public.nm_ok(p.plant)
     and exists (select 1 from public.po_line l where l.po_id = p.id and l.qty > public.bb_noted(l.id))), '[]'::jsonb);
end $$;
create or replace function public.bg_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare g boolean;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  return jsonb_build_object('can_gia', g, 'rows', coalesce((select jsonb_agg(public.bg_row(q, g) order by q.id desc) from public.quote q where public.nm_ok(q.plant)), '[]'::jsonb));
end $$;
create or replace function public.bg_get(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare g boolean; q public.quote;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  select * into q from public.quote where id = p_id;
  if not found or not public.nm_ok(q.plant) then raise exception 'Không tìm thấy báo giá'; end if;
  return public.bg_row(q, g) || jsonb_build_object('can_gia', g,
    'input_usd', case when g then q.value_usd end, 'input_vnd', case when g then q.value_vnd end,
    'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name, 'code', l.code, 'qty', l.qty, 'unit', l.unit, 'due', l.due,
        'price_usd', case when g then l.price_usd end, 'price_vnd', case when g then l.price_vnd end) order by l.seq)
        from public.quote_line l where l.quote_id = p_id), '[]'::jsonb),
    'files', public.dh_files('bg', p_id), 'logs', public.dh_logs('bg', p_id, g));
end $$;
create or replace function public.lsx_for_po(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('po.x');
  return coalesce((select jsonb_agg(jsonb_build_object('code', x.code, 'kind', x.kind, 'order_name', x.order_name) order by x.yyyymm desc, x.seq desc)
    from public.lsx_plan x join public.po p on p.id = p_id
   where x.status <> 'HUY' and public.nm_ok(p.plant) and (x.po_id = p_id or (x.po_id is null and (btrim(x.po) = '' or lower(btrim(x.po)) = lower(btrim(p.po_no)))))), '[]'::jsonb);
end $$;
create or replace function public.dh_obj_read(p_name text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_active() and public.can_do('po.x')
    and coalesce(public.nm_ok(public.dh_nm_cua(split_part(p_name, '/', 1), nullif(substring(p_name from '^[a-z]+/([0-9]{1,18})/'), '')::bigint)), true)
$$;
create or replace function public.tq_nha_may() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; sc text[]; td date := public.v8_today(); tp text[] := public.track_plants(); res jsonb; nm text[] := public.nm_duoc();
begin
  perform public.perm_need('ovw.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  adm := public.is_admin(); sc := coalesce(public.my_stages(), '{}');
  with s as (
    select i.id, i.qty_required as req, e.cum, e.tq as plant,
           coalesce(case when i.due_dates ? e.stage then public.v8_date(i.due_dates ->> e.stage) end, i.delivery_date) as due
      from public.items i cross join lateral public.tdq_esteps(i.id, i.steps) e
     where i.cancel_at is null and (adm or e.stage = any(sc)) and (e.tq = any(nm) or e.tq is null or not e.tq = any(array['THCK','NMK','TBCD']))
  ), ip as (
    select s.plant, s.id, bool_and(s.cum >= s.req) as done, bool_or(s.cum > 0) as started, bool_or(s.cum < s.req and s.due < td) as late
      from s where s.plant = any(tp) group by s.plant, s.id
  ), it as (
    select s.id, bool_and(s.cum >= s.req) as done, bool_or(s.cum > 0) as started, bool_or(s.cum < s.req and s.due < td) as late
      from s group by s.id
  ), ho as (
    select public.tdq_plant_of(h.to_stage) as plant, public.cg_kind(h.from_stage, h.to_stage) as kind, count(*) as n, sum(h.pend) as qty
      from public.handover h join public.items i on i.id = h.item_id and i.cancel_at is null
     where h.pend > 0 and public.ecum_step(h.item_id, h.to_stage, h.to_visit) < i.qty_required
       and (adm or h.to_stage = any(sc)) and (public.tdq_plant_of(h.to_stage) = any(nm) or not coalesce(public.tdq_plant_of(h.to_stage), '') = any(array['THCK','NMK','TBCD']))
     group by 1, 2
  )
  select jsonb_build_object(
    'plants', coalesce((select jsonb_agg(jsonb_build_object('plant', c, 'name', p.name, 'internal', p.internal,
                 'total', coalesce(z.total, 0), 'done', coalesce(z.done, 0), 'doing', coalesce(z.doing, 0), 'late', coalesce(z.late, 0),
                 'todo', coalesce(z.todo, 0),
                 'ho_wait', coalesce((select sum(ho.n) from ho where ho.plant = c and ho.kind in ('NHA_MAY', 'BEN_NGOAI', 'XUONG')), 0))
                 order by coalesce(p.seq, 999), c)
               from (select u from unnest(tp) u where u = any(nm)) t(c) left join public.plant p on p.code = c
               left join (select ip.plant, count(*) as total, count(*) filter (where ip.done) as done,
                                 count(*) filter (where not ip.done and ip.started) as doing, count(*) filter (where ip.late) as late,
                                 count(*) filter (where not ip.started) as todo
                            from ip group by ip.plant) z on z.plant = c), '[]'::jsonb),
    'items', (select jsonb_build_object('total', count(*), 'done', count(*) filter (where it.done),
                     'doing', count(*) filter (where not it.done and it.started), 'late', count(*) filter (where it.late),
                     'todo', count(*) filter (where not it.started)) from it),
    'handover', coalesce((select jsonb_agg(jsonb_build_object('plant', ho.plant, 'kind', ho.kind, 'n', ho.n, 'qty', ho.qty)
                 order by ho.plant = 'NGOAI', ho.plant, ho.kind) from ho), '[]'::jsonb),
    'tracked', to_jsonb(tp), 'allowed', to_jsonb(nm),
    'today', td)
  into res;
  return res;
end $$;
create or replace function public.bc_tien_do(p_f jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; sc text[]; td date := public.v8_today(); fl text[]; pl text; stg text; q text; res jsonb; nm text[] := public.nm_duoc();
begin
  perform public.perm_need('rep.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_f is null then p_f := '{}'::jsonb; end if;
  if jsonb_typeof(p_f) <> 'object' then raise exception 'Tham số không hợp lệ: p_f (cần đối tượng bộ lọc)'; end if;
  adm := public.is_admin(); sc := coalesce(public.my_stages(), '{}');
  if jsonb_typeof(p_f -> 'f_lsx') = 'array' and jsonb_array_length(p_f -> 'f_lsx') > 0 then
    fl := array(select public.lsx_norm(x) from jsonb_array_elements_text(p_f -> 'f_lsx') x);
  end if;
  pl := nullif(upper(public.v8_trim(p_f ->> 'plant')), '');
  stg := nullif(public.v8_trim(p_f ->> 'stage'), '');
  q := nullif(lower(public.v8_trim(p_f ->> 'q')), '');
  with s as (
    select i.id, i.lsx, i.qty_required as req, e.stage, e.raw, e.cum, g.seq, e.tq as plant, coalesce(e.plant, '?') as plant_real,
           e.plant is distinct from e.tq as ext, e.workshop_name, e.skind as kind,
           coalesce(case when i.due_dates ? e.stage then public.v8_date(i.due_dates ->> e.stage) end, i.delivery_date) as due
      from public.items i
      cross join lateral public.tdq_esteps(i.id, i.steps) e
      join public.stages g on g.name = e.stage
     where i.cancel_at is null
       and (fl is null or i.lsx = any(fl))
       and (q is null or lower(concat_ws(' ', i.lsx, i.lsx_old, i.po, i.order_name, i.part_code, i.part_name)) like '%' || q || '%')
       and (adm or e.stage = any(sc)) and (e.tq = any(nm) or e.tq is null or not e.tq = any(array['THCK','NMK','TBCD']))
       and (stg is null or e.stage = stg)
  ), f as (
    select * from s where pl is null or (pl = 'NGOAI' and s.ext) or (pl <> 'NGOAI' and s.plant = pl)
  )
  select jsonb_build_object(
    'rows', coalesce((select jsonb_agg(to_jsonb(z) order by z.lsx desc, z.seq, z.stage) from (
        select f.lsx, f.plant, f.plant_real, f.ext, f.workshop_name, f.stage, f.kind, min(f.seq) as seq,
               count(distinct f.id) as n_items, sum(f.req) as req, sum(least(f.cum, f.req)) as done,
               coalesce(round(100 * sum(least(f.cum, f.req)) / nullif(sum(f.req), 0))::int, 0) as pct,
               sum(least(f.cum, f.req) - least(f.raw, f.req)) as auto,
               count(*) filter (where f.cum > f.raw) as n_auto,
               count(*) filter (where f.cum >= f.req) as n_done,
               count(*) filter (where f.cum > 0 and f.cum < f.req) as n_doing,
               count(*) filter (where f.cum <= 0) as n_todo,
               count(*) filter (where f.cum < f.req and f.due < td) as n_late
          from f group by f.lsx, f.plant, f.plant_real, f.ext, f.workshop_name, f.stage, f.kind) z), '[]'::jsonb),
    'lsx', coalesce((select jsonb_agg(jsonb_build_object('code', x.code, 'plant', x.plant, 'kind', x.kind, 'order_name', x.order_name, 'po', x.po) order by x.code desc)
             from public.lsx_plan x where x.code in (select distinct f.lsx from f)), '[]'::jsonb),
    'tracked', to_jsonb(public.track_plants()),
    'today', td)
  into res;
  return res;
end $$;
create or replace function public.ovw_stats(p_stage text default null, p_stages text[] default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; ss text[]; sel text[]; td date := public.v8_today();
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  adm := public.is_admin();
  sel := public.ovw_sel(p_stage, p_stages);
  ss := coalesce(sel, case when adm then array(select name from public.stages) else coalesce(public.my_stages(), '{}') end);
  -- 0036: bỏ công đoạn của nhà máy ngoài phạm vi
  if cardinality(public.nm_duoc()) < 3 then
    ss := array(select u from unnest(ss) u cross join lateral public.stage_plant(u) sp
                 where sp.plant is null or not sp.plant = any(array['THCK','NMK','TBCD']) or public.nm_ok(sp.plant));
  end if;
  return jsonb_build_object(
    'days', (select jsonb_agg(jsonb_build_object('d', g::date, 'q', greatest(coalesce((select sum(p.q) from public.prog_day p where p.d = g::date and p.stage = any(ss)), 0), 0)) order by g)
               from generate_series((td - 13)::timestamp, td::timestamp, interval '1 day') g),
    'slow', coalesce((select jsonb_agg(jsonb_build_object('stage', z.k, 'pct', z.pct, 'q', z.q, 'r', z.r, 'late', z.late) order by z.pct, z.r desc, z.k)
               from (select k, floor(100 * sum((s.per_stage -> k ->> 'q')::numeric) / nullif(sum((s.per_stage -> k ->> 'r')::numeric), 0))::int as pct,
                            sum((s.per_stage -> k ->> 'q')::numeric) as q, sum((s.per_stage -> k ->> 'r')::numeric) as r,
                            count(*) filter (where (s.per_stage -> k ->> 'm')::date < td) as late
                       from public.lsx_summary s cross join unnest(ss) k where s.per_stage ? k
                      group by k having sum((s.per_stage -> k ->> 'q')::numeric) < sum((s.per_stage -> k ->> 'r')::numeric)
                      order by 2, 4 desc, 1 limit 5) z), '[]'::jsonb));
end $$;

do $$ declare f regprocedure;
  names text[] := array['nv_xem_put', 'my_profile', 'po_list', 'po_get', 'giao_hang_list', 'kh_tree', 'kh_ho_so', 'bbgh_list', 'bbgh_get', 'bbgh_po_open',
                        'bg_list', 'bg_get', 'lsx_for_po', 'dh_obj_read', 'dh_tong_quan', 'tq_nha_may', 'ovw_stats', 'bc_tien_do', 'tq_san_luong'];
  internal text[] := array['nm_duoc', 'nm_ok', 'nv_row', 'dh_nm_cua', 'dh_nm_chan'];
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(names || internal) loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(names) loop
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0036$;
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
