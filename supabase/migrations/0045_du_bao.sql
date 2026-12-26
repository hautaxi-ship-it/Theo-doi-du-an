-- =====================================================================
-- 0045 · Danh mục sản phẩm (quy cách đóng kiện) và Dự báo / Hợp đồng khung (Mốc 5C, quy tắc mục 13).
-- Dự báo theo khách × nhà máy đầu mối; mỗi lần cập nhật là một phiên bản đầy đủ (sản phẩm × tháng).
-- Bảng mới chỉ đọc / ghi qua hàm (RLS không policy, không cấp quyền). Chạy lại an toàn.
-- =====================================================================
create table if not exists public.san_pham (
  code text primary key check (code = upper(btrim(code)) and code <> ''),
  name text not null,
  unit text not null default 'bộ',
  line text check (line ~ '^[A-Z0-9]{4}$'),            -- dòng sản phẩm dùng khi cấp mã LSX gom
  bo_kien numeric check (bo_kien > 0),                 -- bộ / kiện
  kien_20 numeric check (kien_20 > 0),                 -- kiện / cont 20ft
  kien_40 numeric check (kien_40 > 0),                 -- kiện / cont 40ft
  is_demo boolean not null default false
);
create table if not exists public.du_bao (
  id bigint generated always as identity primary key,
  customer_id bigint not null references public.customer(id) on delete cascade,
  plant text not null check (plant in ('THCK', 'NMK', 'TBCD')),
  hd_no text,
  is_demo boolean not null default false,
  unique (customer_id, plant)
);
create table if not exists public.du_bao_ban (
  id bigint generated always as identity primary key,
  du_bao_id bigint not null references public.du_bao(id) on delete cascade,
  ver int not null,
  reason text not null,
  created_by uuid,
  created_name text,
  created_at timestamptz not null default now(),
  unique (du_bao_id, ver)
);
create table if not exists public.du_bao_sl (
  ban_id bigint not null references public.du_bao_ban(id) on delete cascade,
  sp_code text not null references public.san_pham(code) on update cascade,
  thang date not null check (extract(day from thang) = 1),
  qty numeric not null check (qty > 0),
  primary key (ban_id, sp_code, thang)
);
create table if not exists public.du_bao_gia (          -- giá tham khảo, chỉ trả khi có quyền po.gia
  du_bao_id bigint not null references public.du_bao(id) on delete cascade,
  sp_code text not null references public.san_pham(code) on update cascade,
  price_usd numeric,
  price_vnd numeric,
  primary key (du_bao_id, sp_code)
);
alter table public.san_pham enable row level security;
alter table public.du_bao enable row level security;
alter table public.du_bao_ban enable row level security;
alter table public.du_bao_sl enable row level security;
alter table public.du_bao_gia enable row level security;
revoke all on public.san_pham, public.du_bao, public.du_bao_ban, public.du_bao_sl, public.du_bao_gia from anon, authenticated;
create index if not exists po_line_ma_idx on public.po_line (upper(btrim(code)));

-- ---------- Thiết lập ----------
create or replace function public.gom_cfg() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('nguong_pct', 70, 'con_ngay', 7, 'cua_so_ngay', 7, 'dong_kien_ngay', 2, 'tuan_dong_bang', 1, 'tuan_chac', 2)
         || coalesce((select value from public.app_settings where key = 'du_bao'), '{}'::jsonb)
$$;

create or replace function public.gom_cfg_put(p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare k text; v numeric; c jsonb := public.gom_cfg();
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Chỉ quản trị viên được đổi thiết lập này'; end if;
  foreach k in array array['nguong_pct', 'con_ngay', 'cua_so_ngay', 'dong_kien_ngay', 'tuan_dong_bang', 'tuan_chac'] loop
    continue when not p ? k;
    v := public.dh_num(p ->> k, k);
    if v is null or v < 0 or v > 365 or v <> trunc(v) then raise exception 'Giá trị thiết lập không hợp lệ'; end if;
    c := c || jsonb_build_object(k, v::int);
  end loop;
  insert into public.app_settings (key, value, updated_at) values ('du_bao', c, now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
end $$;

-- Thứ Hai của tuần; tháng của một tuần = tháng chứa ngày Thứ Năm; số tuần của một tháng = số ngày Thứ Năm
create or replace function public.tuan_dau(d date) returns date
language sql immutable as $$ select date_trunc('week', d)::date $$;
create or replace function public.tuan_thang(d date) returns date
language sql immutable as $$ select date_trunc('month', date_trunc('week', d)::date + 3)::date $$;
create or replace function public.thang_so_tuan(m date) returns int
language sql immutable as $$
  select count(*)::int from generate_series(m, (m + interval '1 month' - interval '1 day')::date, interval '1 day') g where extract(isodow from g) = 4
$$;

-- Vùng khóa kế hoạch của một tuần sản xuất
create or replace function public.lsx_vung(p_tuan date) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select case when p_tuan is null then null
              when k < (c ->> 'tuan_dong_bang')::int then 'DONG_BANG'
              when k < (c ->> 'tuan_dong_bang')::int + (c ->> 'tuan_chac')::int then 'CHAC_CHAN'
              else 'DU_KIEN' end
    from (select (public.tuan_dau(p_tuan) - public.tuan_dau(public.v8_today())) / 7 as k, public.gom_cfg() as c) z
$$;

-- Sản lượng dự báo của tháng (phiên bản mới nhất)
create or replace function public.du_bao_thang(p_cus bigint, p_plant text, p_sp text, p_thang date) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select s.qty from public.du_bao d
      join lateral (select b.id from public.du_bao_ban b where b.du_bao_id = d.id order by b.ver desc limit 1) b on true
      join public.du_bao_sl s on s.ban_id = b.id and s.sp_code = p_sp and s.thang = p_thang
     where d.customer_id = p_cus and d.plant = p_plant), 0)
$$;

-- ---------- Danh mục sản phẩm ----------
create or replace function public.sp_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not (public.can_do('po.x') or public.can_do('lsx.x')) then raise exception 'Bạn không có quyền'; end if;
  return jsonb_build_object(
    'can_sua', public.can_do('po.t', 'po.s'),
    'ds', coalesce((select jsonb_agg(to_jsonb(s) order by s.code) from public.san_pham s), '[]'::jsonb),
    'chua_co', coalesce((select jsonb_agg(z order by z.code) from (
        select upper(btrim(l.code)) as code, min(l.name) as name, min(l.unit) as unit from public.po_line l
         where btrim(coalesce(l.code, '')) <> '' and not exists (select 1 from public.san_pham s where s.code = upper(btrim(l.code)))
         group by 1 limit 200) z), '[]'::jsonb));
end $$;

create or replace function public.sp_save(p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare c text := upper(public.v8_trim(p ->> 'code')); ten text := public.v8_trim(p ->> 'name'); d text := nullif(upper(public.v8_trim(p ->> 'line')), '');
  a numeric; b numeric; e numeric;
begin
  perform public.dh_need('po.t', 'po.s');
  if c = '' then raise exception 'Chưa nhập mã sản phẩm'; end if;
  if ten = '' then raise exception 'Chưa nhập tên sản phẩm'; end if;
  if d is not null and d !~ '^[A-Z0-9]{4}$' then raise exception 'Dòng sản phẩm gồm đúng 4 ký tự'; end if;
  a := public.dh_num(p ->> 'bo_kien', 'Số bộ / kiện'); b := public.dh_num(p ->> 'kien_20', 'Kiện / cont 20ft'); e := public.dh_num(p ->> 'kien_40', 'Kiện / cont 40ft');
  if a <= 0 or b <= 0 or e <= 0 then raise exception 'Quy cách đóng kiện phải lớn hơn 0'; end if;
  insert into public.san_pham (code, name, unit, line, bo_kien, kien_20, kien_40)
  values (c, ten, coalesce(nullif(public.v8_trim(p ->> 'unit'), ''), 'bộ'), d, a, b, e)
  on conflict (code) do update set name = excluded.name, unit = excluded.unit, line = excluded.line,
    bo_kien = excluded.bo_kien, kien_20 = excluded.kien_20, kien_40 = excluded.kien_40;
end $$;

-- ---------- Dự báo ----------
create or replace function public.du_bao_bang(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare nm text[]; tu date; n int; den date; gia boolean; c jsonb := public.gom_cfg(); nay date := public.v8_today();
begin
  perform public.dh_need('po.x');
  nm := public.nm_duoc(); gia := public.can_do('po.gia');
  tu := coalesce(nullif(p ->> 'tu', '')::date, date_trunc('month', nay)::date);
  tu := date_trunc('month', tu)::date;
  n := least(greatest(coalesce((p ->> 'thang')::int, 3), 1), 12);
  den := (tu + make_interval(months => n))::date;
  return jsonb_build_object('tu', tu, 'thang', n, 'today', nay, 'cfg', c, 'can_sua', public.can_do('po.t', 'po.s'), 'can_gia', gia,
    'du_bao', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'customer_id', d.customer_id, 'customer', k.name, 'plant', d.plant, 'hd_no', d.hd_no,
          'ver', b.ver, 'at', b.created_at, 'by_name', b.created_name, 'reason', b.reason,
          'gia', case when gia then coalesce((select jsonb_object_agg(g.sp_code, jsonb_build_object('usd', g.price_usd, 'vnd', g.price_vnd))
                                              from public.du_bao_gia g where g.du_bao_id = d.id), '{}'::jsonb) end) order by k.name, d.plant)
        from public.du_bao d join public.customer k on k.id = d.customer_id
        join lateral (select * from public.du_bao_ban b where b.du_bao_id = d.id order by b.ver desc limit 1) b on true
       where d.plant = any(nm)), '[]'::jsonb),
    'rows', coalesce((
      with fc as (
        select d.customer_id as cus, d.plant, s.sp_code as sp, s.thang as m, s.qty
          from public.du_bao d
          join lateral (select b.id from public.du_bao_ban b where b.du_bao_id = d.id order by b.ver desc limit 1) b on true
          join public.du_bao_sl s on s.ban_id = b.id
         where d.plant = any(nm) and s.thang >= tu and s.thang < den),
      -- dòng PO của sản phẩm trong danh mục, tính theo tháng của hạn giao
      dong as (
        select l.id, o.customer_id as cus, o.plant, upper(btrim(l.code)) as sp, date_trunc('month', l.due)::date as m, l.qty
          from public.po_line l join public.po o on o.id = l.po_id
         where o.plant = any(nm) and o.status_manual is distinct from 'HUY' and l.due >= tu and l.due < den
           and exists (select 1 from public.san_pham s where s.code = upper(btrim(l.code)))),
      po as (select cus, plant, sp, m, sum(dong.qty) as po,
                    sum(coalesce((select sum(k.qty) from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code
                                   where k.line_id = dong.id and z.status <> 'HUY' and z.kind = 'L'), 0)) as lsx,
                    sum(least(dong.qty, public.po_line_co(dong.id))) as sx,
                    sum(least(dong.qty, public.bb_done(dong.id))) as giao
               from dong group by 1, 2, 3, 4),
      -- phần LSX tuần chưa phân bổ cho PO nào, tính theo tháng của tuần sản xuất
      du as (select z.customer_id as cus, z.plant, z.sp_code as sp, public.tuan_thang(z.tuan) as m,
                    sum(greatest(0, z.qty - coalesce((select sum(k.qty) from public.lsx_po_line k where k.lsx_code = z.code), 0))) as q
               from public.lsx_plan z
              where z.gom and z.status <> 'HUY' and z.plant = any(nm) and public.tuan_thang(z.tuan) >= tu and public.tuan_thang(z.tuan) < den
              group by 1, 2, 3, 4),
      khoa as (select cus, plant, sp, m from fc union select cus, plant, sp, m from po union select cus, plant, sp, m from du)
      select jsonb_agg(jsonb_build_object('customer_id', h.cus, 'customer', k.name, 'plant', h.plant, 'sp_code', h.sp, 'sp_name', s.name, 'unit', s.unit,
               'thang', h.m, 'du_bao', coalesce(fc.qty, 0), 'po', coalesce(po.po, 0), 'lsx', coalesce(po.lsx, 0) + coalesce(du.q, 0),
               'sx', coalesce(po.sx, 0), 'giao', coalesce(po.giao, 0),
               'canh_bao', case
                  when coalesce(fc.qty, 0) > 0 and coalesce(po.po, 0) > fc.qty then 'VUOT'
                  when coalesce(fc.qty, 0) > 0 and h.m = date_trunc('month', nay)::date
                       and ((h.m + interval '1 month' - interval '1 day')::date - nay) <= (c ->> 'con_ngay')::int
                       and coalesce(po.po, 0) < fc.qty * (c ->> 'nguong_pct')::numeric / 100 then 'THIEU' end)
             order by k.name, h.plant, h.sp, h.m)
        from khoa h
        join public.customer k on k.id = h.cus
        join public.san_pham s on s.code = h.sp
        left join fc using (cus, plant, sp, m)
        left join po using (cus, plant, sp, m)
        left join du using (cus, plant, sp, m)), '[]'::jsonb));
end $$;

-- Mọi phiên bản của một dự báo, để so sánh
create or replace function public.du_bao_lich_su(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare d public.du_bao;
begin
  perform public.dh_need('po.x');
  select * into d from public.du_bao where id = p_id;
  if not found or not public.nm_ok(d.plant) then raise exception 'Không tìm thấy dự báo'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('ver', b.ver, 'reason', b.reason, 'by_name', b.created_name, 'at', b.created_at,
      'rows', coalesce((select jsonb_agg(jsonb_build_object('sp_code', s.sp_code, 'thang', s.thang, 'qty', s.qty) order by s.sp_code, s.thang)
                          from public.du_bao_sl s where s.ban_id = b.id), '[]'::jsonb)) order by b.ver desc)
    from public.du_bao_ban b where b.du_bao_id = d.id), '[]'::jsonb);
end $$;

-- p {customer_id, plant, hd_no, reason, rows:[{sp_code, thang, qty}], gia:[{sp_code, price_usd, price_vnd}]}
-- rows ghi đè lên phiên bản trước; qty = 0 là bỏ dòng.
create or replace function public.du_bao_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare d public.du_bao; cus bigint := (p ->> 'customer_id')::bigint; pl text := upper(public.v8_trim(p ->> 'plant'));
  ly text := public.v8_trim(p ->> 'reason'); e jsonb; m date; q numeric; sp text; cu bigint; moi bigint; v int; de_nghi jsonb := '[]'::jsonb;
begin
  perform public.dh_need('po.t', 'po.s');
  if not exists (select 1 from public.customer where id = cus) then raise exception 'Chưa chọn khách hàng'; end if;
  if pl not in ('THCK', 'NMK', 'TBCD') or not public.nm_ok(pl) then raise exception 'Chọn nhà máy đầu mối trong phạm vi của bạn'; end if;
  insert into public.du_bao (customer_id, plant) values (cus, pl) on conflict (customer_id, plant) do nothing;
  select * into d from public.du_bao where customer_id = cus and plant = pl for update;   -- hai người cùng cập nhật: lần lượt
  if p ? 'hd_no' then update public.du_bao set hd_no = nullif(public.v8_trim(p ->> 'hd_no'), '') where id = d.id; end if;
  select id, ver into cu, v from public.du_bao_ban where du_bao_id = d.id order by ver desc limit 1;
  if cu is not null and ly = '' then raise exception 'Cập nhật dự báo phải ghi lý do'; end if;
  if jsonb_typeof(p -> 'rows') is distinct from 'array' or jsonb_array_length(p -> 'rows') = 0 then raise exception 'Chưa nhập sản lượng nào'; end if;
  insert into public.du_bao_ban (du_bao_id, ver, reason, created_by, created_name)
  values (d.id, coalesce(v, 0) + 1, coalesce(nullif(ly, ''), 'Dự báo đầu tiên'), auth.uid(), public.cfg_me()) returning id into moi;
  insert into public.du_bao_sl (ban_id, sp_code, thang, qty) select moi, sp_code, thang, qty from public.du_bao_sl where ban_id = cu;
  for e in select z from jsonb_array_elements(p -> 'rows') z loop
    sp := upper(public.v8_trim(e ->> 'sp_code'));
    if not exists (select 1 from public.san_pham where code = sp) then raise exception 'Mã sản phẩm “%” chưa có trong danh mục', sp; end if;
    m := date_trunc('month', (e ->> 'thang')::date)::date;
    q := coalesce(public.dh_num(e ->> 'qty', 'Sản lượng ' || sp), 0);
    if q < 0 then raise exception 'Sản lượng không được âm'; end if;
    if q = 0 then delete from public.du_bao_sl where ban_id = moi and sp_code = sp and thang = m;
    else insert into public.du_bao_sl (ban_id, sp_code, thang, qty) values (moi, sp, m, q)
         on conflict (ban_id, sp_code, thang) do update set qty = excluded.qty;
    end if;
  end loop;
  if cu is not null and not exists (
       (select sp_code, thang, qty from public.du_bao_sl where ban_id = cu except select sp_code, thang, qty from public.du_bao_sl where ban_id = moi)
       union all (select sp_code, thang, qty from public.du_bao_sl where ban_id = moi except select sp_code, thang, qty from public.du_bao_sl where ban_id = cu)) then
    raise exception 'Sản lượng không đổi so với phiên bản v%', v;
  end if;
  if public.can_do('po.gia') and jsonb_typeof(p -> 'gia') = 'array' then
    for e in select z from jsonb_array_elements(p -> 'gia') z loop
      insert into public.du_bao_gia (du_bao_id, sp_code, price_usd, price_vnd)
      values (d.id, upper(public.v8_trim(e ->> 'sp_code')), public.dh_num(e ->> 'price_usd', 'Giá USD'), public.dh_num(e ->> 'price_vnd', 'Giá VNĐ'))
      on conflict (du_bao_id, sp_code) do update set price_usd = excluded.price_usd, price_vnd = excluded.price_vnd;
    end loop;
  end if;
  if cu is not null then de_nghi := public.lsx_du_bao_doi(d.id, cu, moi); end if;   -- 0046
  return jsonb_build_object('id', d.id, 'ver', coalesce(v, 0) + 1, 'de_nghi', de_nghi);
end $$;

revoke all on function public.du_bao_thang(bigint, text, text, date) from public, anon, authenticated;
revoke all on function public.gom_cfg_put(jsonb), public.sp_list(), public.sp_save(jsonb), public.du_bao_bang(jsonb), public.du_bao_lich_su(bigint), public.du_bao_save(jsonb) from public, anon;
grant execute on function public.gom_cfg(), public.gom_cfg_put(jsonb), public.sp_list(), public.sp_save(jsonb), public.du_bao_bang(jsonb), public.du_bao_lich_su(bigint), public.du_bao_save(jsonb) to authenticated;

insert into public.app_migrations (version, name) values ('0045', 'du_bao') on conflict (version) do nothing;
notify pgrst, 'reload schema';
