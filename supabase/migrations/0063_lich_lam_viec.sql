-- =====================================================================
-- 0063 · Lịch làm việc, tốc độ thực tế, ẩn giai đoạn không áp dụng
--  - ngay_nghi thành lịch ngày: theo nhà máy (“*” = dùng chung), nghỉ / làm bù, lễ / Tết; điền sẵn lễ 2026–2027 (Tết để công ty nhập)
--  - Mọi phép tính ngày làm việc (kế hoạch sơ bộ, lịch công đoạn, cân tải, cảnh báo trễ) dùng lịch này
--  - Giai đoạn đang làm: ngày xong theo tốc độ thực tế; chưa đủ 2 ngày thì theo số ngày mẫu
-- =====================================================================
do $mig$
declare v text := '0063'; nm_ text := 'lich_lam_viec'; d text;
  b text := $m0063$
alter table public.ngay_nghi add column if not exists nm text not null default '*';
alter table public.ngay_nghi add column if not exists loai text not null default 'NGHI' check (loai in ('NGHI', 'LAM'));
alter table public.ngay_nghi add column if not exists nhom text not null default 'KHAC' check (nhom in ('LE', 'TET', 'KHAC'));
alter table public.ngay_nghi drop constraint if exists ngay_nghi_pkey;
alter table public.ngay_nghi add primary key (d, nm);

-- mùng 1 Tết âm lịch
create or replace function public.lich_tet() returns table (nam int, d date)
language sql immutable as $$
  values (2026, date '2026-02-17'), (2027, date '2027-02-06'), (2028, date '2028-01-26'), (2029, date '2029-02-13'), (2030, date '2030-02-03')
$$;

-- lịch của một nhà máy: dòng riêng của nhà máy > dòng dùng chung > mặc định (nghỉ Chủ nhật)
create or replace function public.lich_nghi(p date, p_nm text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select n.loai = 'NGHI' from public.ngay_nghi n where n.d = p and n.nm in (coalesce(p_nm, '*'), '*') order by (n.nm = '*') limit 1),
                  extract(isodow from p) = 7)
$$;
-- số ngày làm việc trong (a, b], âm khi b trước a
create or replace function public.lich_so_ngay(a date, b date, p_nm text) returns int
language sql stable security definer set search_path = public, pg_temp as $$
  select case when a is null or b is null then null else (case when b >= a then 1 else -1 end) * (
    (greatest(a, b) - least(a, b)) - (extract(dow from least(a, b))::int + (greatest(a, b) - least(a, b))) / 7
    + coalesce((select sum(case when r.loai = 'NGHI' and extract(isodow from r.d) <> 7 then -1 when r.loai = 'LAM' and extract(isodow from r.d) = 7 then 1 else 0 end)
        from (select distinct on (n.d) n.d, n.loai from public.ngay_nghi n
               where n.d > least(a, b) and n.d <= greatest(a, b) and n.nm in (coalesce(p_nm, '*'), '*') order by n.d, (n.nm = '*')) r), 0))::int end
$$;
create or replace function public.kh_dat_nm(p_nm text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin perform set_config('kh.nm', coalesce(p_nm, ''), true); end $$;
create or replace function public.kh_nghi(p date) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.lich_nghi(p, nullif(current_setting('kh.nm', true), ''))
$$;
create or replace function public.kh_so_ngay(a date, b date) returns int
language sql stable security definer set search_path = public, pg_temp as $$
  select public.lich_so_ngay(a, b, nullif(current_setting('kh.nm', true), ''))
$$;
create or replace function public.lsx_ngay(p_d date, p_n int) returns date
language plpgsql stable set search_path = public, pg_temp as $$
declare d date := p_d; n int := abs(p_n); b int := case when p_n < 0 then -1 else 1 end;
begin
  while n > 0 loop d := d + b; if not public.kh_nghi(d) then n := n - 1; end if; end loop;
  return d;
end $$;

-- cảnh báo trễ: “còn ít ngày” và “tiến độ tụt so với thời gian” tính theo ngày làm việc
drop function if exists public.dh_delay(date, date, boolean, numeric);
create or replace function public.dh_delay(p_due date, p_start date, p_done boolean, p_pct numeric, p_nm text default null) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  with r as (select coalesce((value ->> 'risk_days')::int, 7) as d, coalesce((value ->> 'risk_pct')::numeric, 80) as p,
                    coalesce((value ->> 'gap_pct')::numeric, 15) as g
               from (select (select value from public.app_settings where key = 'delay_rules') as value) z),
       t as (select public.v8_today() as today)
  select case
    when p_done then 'HOAN_THANH'
    when p_due < t.today then 'TRE'
    when public.lich_so_ngay(t.today, p_due, p_nm) <= r.d and p_pct < r.p then 'NGUY_CO'
    when p_due > p_start and least(1, greatest(0, public.lich_so_ngay(p_start, t.today, p_nm)::numeric
           / nullif(public.lich_so_ngay(p_start, p_due, p_nm), 0))) * 100 - p_pct > r.g then 'NGUY_CO'
    else 'DUNG' end
  from r, t
$$;

-- tiến độ thực tế theo giai đoạn: lam / tong theo kg (đủ khối lượng) hoặc theo lượt
create or replace function public.kh_tien_do(p_code text) returns jsonb
language sql stable security definer set search_path = public, pg_temp set jit = off as $$
  with s as materialized (select * from public.sx_buoc(array[p_code]) z where z.gd is not null and z.req > 0),
  t as (
    select s.gd, bool_and(s.cum >= s.req) as xong,
           case when bool_and(s.kl is not null) then sum(s.kl * least(s.cum, s.req) / s.req) else sum(least(s.cum, s.req)) end as lam,
           case when bool_and(s.kl is not null) then sum(s.kl) else sum(s.req) end as tong
      from s group by s.gd having sum(s.cum) > 0),
  q as (
    select public.sx_gd(p.stage) as gd, min((p.created_at at time zone 'Asia/Ho_Chi_Minh')::date) as a,
           max((p.created_at at time zone 'Asia/Ho_Chi_Minh')::date) as b
      from public.progress p join public.items i on i.id = p.item_id
     where i.lsx = p_code and p.qty > 0 group by 1)
  select coalesce(jsonb_object_agg(t.gd::text, jsonb_build_object('xong', t.xong, 'pct', round(100 * t.lam / t.tong, 1),
           'lam', t.lam, 'tong', t.tong, 'a', q.a, 'b', q.b)), '{}'::jsonb)
    from t left join q on q.gd = t.gd
$$;

-- số ngày đề xuất theo mẫu, ẩn giai đoạn không có chi tiết; lệnh F chỉ các giai đoạn của bước làm lại
create or replace function public.kh_mau_cua(x public.lsx_plan) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with m as (select ngay from public.kh_mau where line in (x.line, '*') order by (line = '*') limit 1),
  co as (select distinct public.sx_gd(t.stage) as gd from public.items i cross join lateral public.v8_steps(i.steps) t
          where i.lsx = x.code and i.cancel_at is null)
  select jsonb_object_agg(g::text, case
      when x.kind = 'F' then case when g in (select co.gd from co) then coalesce((m.ngay ->> g::text)::int, 1) else 0 end
      when g between 5 and 11 and exists (select 1 from co where co.gd is not null) and g not in (select co.gd from co where co.gd is not null) then 0
      else coalesce((m.ngay ->> g::text)::int, 0) end)
    from m cross join generate_series(1, 13) g
$$;

-- đọc / tính thử kế hoạch sơ bộ. p null = kế hoạch đã lưu (chưa có thì theo mẫu)
create or replace function public.kh_so_bo(p_code text, p jsonb default null) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp set jit = off as $$
declare x public.lsx_plan; k public.kh_lsx; td date := public.v8_today(); m record; h record;
        sn jsonb; kc jsonb; han date; han_tu text; gap int; dp int; tu text; rows_ jsonb; bd_min date; kt_max date; du int; du_som int;
        cach text; tdn date; tdo jsonb; khoa jsonb := '{}'; tay jsonb; co_sx boolean;
        mc jsonb; thieu_tet jsonb := '[]';
        che text; g_ record; xong boolean;
begin
  perform public.lsx_need('kh.xem');
  x := public.kh_lsx_nap(p_code);
  perform public.kh_dat_nm(x.plant);   -- mọi phép tính ngày bên dưới theo lịch của nhà máy này
  mc := public.kh_mau_cua(x);
  select * into k from public.kh_lsx where lsx_code = x.code;
  select g.tt, g.pct into g_ from public.lsx_gon(array[x.code]) g;
  xong := coalesce(g_.tt, '') in ('HOAN_THANH', 'HUY');
  select * into m from public.kh_mau where line in (x.line, '*') order by (line = '*') limit 1;
  select * into h from public.kh_han(x);
  han := coalesce(public.dh_date(p ->> 'han_giao', 'Hạn giao'), k.han_giao, h.han);
  han_tu := case when han = h.han then h.tu when han = k.han_giao then k.han_tu else 'Người lập nhập' end;
  gap := coalesce((p ->> 'gap')::int, k.gap, m.gap);
  dp := coalesce((p ->> 'du_phong')::int, k.du_phong, m.du_phong);
  if gap not between 0 and 90 then raise exception 'Gối đầu phải từ 0 đến 90%%'; end if;
  if dp not between 0 and 30 then raise exception 'Ngày dự phòng phải từ 0 đến 30'; end if;

  cach := coalesce(p ->> 'cach', k.cach, 'SOM');
  if cach not in ('SOM', 'MUON') then raise exception 'Cách xếp lịch không hợp lệ'; end if;
  tdn := td; while public.kh_nghi(tdn) loop tdn := tdn + 1; end loop;

  che := p ->> 'chep';  -- 'MAU' = lấy lại theo mẫu; mã LSX = chép thời gian thực tế
  if che is not null and che <> 'MAU' then
    if not exists (select 1 from public.lsx_plan y where y.code = che and public.nm_ok(y.plant)) then raise exception 'Không tìm thấy LSX %', che; end if;
    -- giai đoạn chuẩn bị và giai đoạn không có số quét giữ theo mẫu
    sn := public.kh_mau_cua(x);
    sn := sn || (select coalesce(jsonb_object_agg(z.key, z.value), '{}') from jsonb_each(public.kh_thuc_te(che)) z where coalesce((sn ->> z.key)::int, 0) > 0);
    tu := 'Chép từ ' || che;
  elsif che = 'MAU' or (p -> 'gd' is null and k.lsx_code is null) then
    sn := public.kh_mau_cua(x);
    tu := 'Mẫu ' || case when m.line = '*' then 'mặc định' else m.line end;
  elsif p -> 'gd' is not null then
    select jsonb_object_agg(z ->> 'gd', case when coalesce((z ->> 'khong_can')::boolean, false) then 0 else coalesce((z ->> 'ngay')::int, 0) end)
      into sn from jsonb_array_elements(p -> 'gd') z;
    tu := coalesce(p ->> 'tu', k.tu, '');
  else
    select jsonb_object_agg(d.gd::text, d.ngay) into sn from public.kh_lsx_gd d where d.lsx_code = x.code;
    tu := k.tu;
  end if;
  if exists (select 1 from jsonb_each_text(sn) z where z.value::int not between 0 and 365) then raise exception 'Số ngày phải từ 0 đến 365'; end if;
  -- đánh dấu “Không cần” (từ yêu cầu hoặc bản đã lưu)
  kc := case when p -> 'gd' is not null then
          (select coalesce(jsonb_object_agg(z ->> 'gd', coalesce(z ->> 'ly_do', '')), '{}') from jsonb_array_elements(p -> 'gd') z
            where coalesce((z ->> 'khong_can')::boolean, false))
        else (select coalesce(jsonb_object_agg(d.gd::text, d.ly_do), '{}') from public.kh_lsx_gd d where d.lsx_code = x.code and d.khong_can) end;
  sn := sn || (select coalesce(jsonb_object_agg(z.key, 0), '{}') from jsonb_each_text(kc) z);


  -- ngày nhập tay cho giai đoạn “Đã qua”
  tay := case when p -> 'gd' is not null then
           (select coalesce(jsonb_object_agg(z ->> 'gd', jsonb_build_object('bd', public.dh_date(z ->> 'bd_tay', 'Ngày bắt đầu'), 'kt', public.dh_date(z ->> 'kt_tay', 'Ngày kết thúc'))), '{}')
              from jsonb_array_elements(p -> 'gd') z)
         else (select coalesce(jsonb_object_agg(d.gd::text, jsonb_build_object('bd', d.bd_tay, 'kt', d.kt_tay)), '{}') from public.kh_lsx_gd d where d.lsx_code = x.code) end;
  if exists (select 1 from jsonb_each(tay) z where (z.value ->> 'bd')::date > td or (z.value ->> 'kt')::date > td
                or (z.value ->> 'bd')::date > (z.value ->> 'kt')::date)
    then raise exception 'Ngày thực tế nhập tay không được sau hôm nay, bắt đầu không sau kết thúc'; end if;

  -- giai đoạn đã có tiến độ thì khóa theo thực tế; chuẩn bị đứng trước sản xuất đã chạy thì coi là đã qua
  tdo := public.kh_tien_do(x.code);
  co_sx := exists (select 1 from jsonb_each(tdo) z where z.key::int >= 5);
  select coalesce(jsonb_object_agg(g::text, v.o), '{}') into khoa from generate_series(1, 13) g
   cross join lateral (select tdo -> g::text as t) a
   -- số ngày làm việc đã qua kể từ lần quét đầu (tính cả hôm nay)
   cross join lateral (select coalesce(public.kh_so_ngay((a.t ->> 'a')::date - 1, td), 0) as n) e
   cross join lateral (select case
       when a.t is not null and a.t ->> 'a' is null and (a.t ->> 'xong')::boolean then jsonb_build_object('st', 'XONG', 'nguon', 'DA_QUA')
       when a.t is not null and (a.t ->> 'xong')::boolean then jsonb_build_object('st', 'XONG', 'nguon', 'THUC_TE', 'bd', a.t ->> 'a', 'kt', a.t ->> 'b', 'pct', 100)
       when a.t is not null and not xong then jsonb_build_object('st', 'CHAY', 'nguon', 'THUC_TE', 'bd', a.t ->> 'a', 'pct', a.t -> 'pct',
            'theo', case when e.n >= 2 then 'TOC_DO' else 'MAU' end,
            'kt', public.kh_ngay(tdn, greatest(ceil(case when e.n >= 2 then e.n * ((a.t ->> 'tong')::numeric - (a.t ->> 'lam')::numeric) / (a.t ->> 'lam')::numeric
                   else greatest(coalesce((sn ->> g::text)::int, 0), 1) * (1 - (a.t ->> 'pct')::numeric / 100) end)::int, 1) - 1))
       when a.t is not null then jsonb_build_object('st', 'XONG', 'nguon', 'THUC_TE', 'bd', a.t ->> 'a', 'kt', a.t ->> 'b', 'pct', a.t -> 'pct')
       when not (kc ? g::text) and (xong or (g <= 4 and co_sx and coalesce((sn ->> g::text)::int, 0) > 0)) then jsonb_build_object('st', 'XONG', 'nguon', 'DA_QUA')
     end as o) v
   where v.o is not null;
  -- “Không cần” không áp cho giai đoạn đã có tiến độ
  kc := kc - array(select z.key from jsonb_each(khoa) z);

  if han is null and cach = 'MUON' then
    rows_ := '[]';
  else
    with y as (select * from public.kh_xep(han, sn, gap, dp, cach, tdn, khoa)),
    v as (select g.id, g.ten, g.chuan_bi, khoa -> g.id::text as k,
                 case when khoa -> g.id::text ->> 'nguon' = 'DA_QUA' then (tay -> g.id::text ->> 'bd')::date
                      when khoa ? g.id::text then (khoa -> g.id::text ->> 'bd')::date else y.bd end as bd,
                 case when khoa -> g.id::text ->> 'nguon' = 'DA_QUA' then (tay -> g.id::text ->> 'kt')::date
                      when khoa ? g.id::text then (khoa -> g.id::text ->> 'kt')::date else y.kt end as kt
            from public.kh_gd g left join y on y.gd = g.id)
    select min(v.bd) filter (where v.k is null), max(v.kt) filter (where v.k is null or v.k ->> 'st' = 'CHAY'),
           jsonb_agg(jsonb_build_object('gd', v.id, 'ten', v.ten, 'chuan_bi', v.chuan_bi,
             'ngay', coalesce((sn ->> v.id::text)::int, 0), 'bd', v.bd, 'kt', v.kt,
             'nguon', coalesce(v.k ->> 'nguon', 'KH'), 'theo', v.k ->> 'theo',
             -- không áp dụng: không có chi tiết / bước làm lại, chưa có tiến độ, không ai nhập gì
             'an', not (khoa ? v.id::text or kc ? v.id::text or coalesce((mc ->> v.id::text)::int, 0) > 0 or coalesce((sn ->> v.id::text)::int, 0) > 0), 'dang_lam', coalesce(v.k ->> 'st' = 'CHAY', false), 'pct', v.k -> 'pct',
             'khong_can', kc ? v.id::text, 'ly_do', coalesce(kc ->> v.id::text, ''),
             -- cân tải sơ bộ: số LSX khác của nhà máy cùng chạy giai đoạn này trong khoảng đó
             'tai', case when not v.chuan_bi and v.bd is not null and v.k is null then (
                select count(distinct o.code) from (
                  select d.lsx_code as code from public.kh_lsx_gd d where d.gd = v.id and d.bd <= v.kt and d.kt >= v.bd
                  union all
                  select s.lsx_code from public.lsx_lich s where s.start_date <= v.kt and s.end_date >= v.bd and public.sx_gd(s.stage) = v.id
                     and not exists (select 1 from public.kh_lsx z where z.lsx_code = s.lsx_code)) t
                  join public.lsx_plan o on o.code = t.code and o.code <> x.code and o.plant = x.plant and o.status not in ('HUY', 'HOAN_THANH')) end)
           order by v.id)
      into bd_min, kt_max, rows_ from v;
    if han is not null and not xong and kt_max is not null then
      du := public.kh_so_ngay(kt_max, han);
      -- cách Muộn nhất: cho biết nếu xếp sớm nhất thì còn dư bao nhiêu
      du_som := public.kh_so_ngay((select max(y.kt) from public.kh_xep(han, sn, gap, dp, 'SOM', tdn, khoa) y), han);
    end if;
  end if;

  -- khoảng lịch đi qua tháng có Tết mà chưa nhập ngày nghỉ Tết
  select coalesce(jsonb_agg(t.nam order by t.nam), '[]') into thieu_tet from public.lich_tet() t
   where date_trunc('month', t.d) <= date_trunc('month', greatest(kt_max, han, td)) and date_trunc('month', t.d) >= date_trunc('month', least(bd_min, td))
     and not exists (select 1 from public.ngay_nghi n where n.nhom = 'TET' and n.loai = 'NGHI' and n.nm in (x.plant, '*') and extract(year from n.d) = t.nam);

  return jsonb_build_object(
    'code', x.code, 'kind', x.kind, 'plant', x.plant, 'line', x.line, 'gom', x.gom, 'qty', x.qty, 'order_name', x.order_name,
    'uu_tien', x.kind = 'F',
    'trang_thai', case when k.lsx_code is null then 'CHUA_CO' else k.trang_thai end,
    'da_luu', k.lsx_code is not null, 'luu_luc', k.updated_at, 'luu_boi', k.updated_name, 'ghi_chu', coalesce(k.ghi_chu, ''),
    'han_giao', han, 'han_tu', han_tu, 'han_tinh', h.han, 'han_tinh_tu', h.tu,
    'gap', gap, 'du_phong', dp, 'tu', tu, 'gd', coalesce(rows_, '[]'), 'bd', bd_min, 'kt', kt_max, 'cach', cach, 'du', du, 'du_som', du_som, 'thieu_tet', case when xong then '[]'::jsonb else thieu_tet end, 'thieu', greatest(coalesce(-du, 0), 0), 'today', td, 'tt', g_.tt, 'pct', g_.pct,
    'duoc_sua', public.can_do('kh.lap') and not xong,
    'tuong_tu', coalesce((select jsonb_agg(jsonb_build_object('code', z.code, 'order_name', z.order_name) order by z.code desc) from (
        select y.code, y.order_name from public.lsx_plan y
         where y.line = x.line and y.code <> x.code and y.status <> 'HUY' and public.nm_ok(y.plant)
           and (y.status = 'HOAN_THANH' or coalesce((select s.pct from public.lsx_summary s where s.lsx = y.code), 0) >= 100)
         order by y.code desc limit 20) z), '[]'));
end $$;

-- trang Lịch làm việc
drop function if exists public.ngay_nghi_luu(date, text, boolean);
create or replace function public.lich_ds(p_nam int default null, p_nm text default '*') returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare y int := coalesce(p_nam, extract(year from public.v8_today())::int); m text := coalesce(nullif(p_nm, ''), '*');
begin
  perform public.lsx_need('kh.xem');
  return jsonb_build_object('nam', y, 'nm', m, 'duoc_sua', public.can_do('danhmuc.thoi_gian_chuan'),
    'tet', (select t.d from public.lich_tet() t where t.nam = y),
    'co_tet', exists (select 1 from public.ngay_nghi n where n.nhom = 'TET' and n.loai = 'NGHI' and n.nm in (m, '*') and extract(year from n.d) = y),
    'rows', coalesce((select jsonb_agg(to_jsonb(n) order by n.d, n.nm) from public.ngay_nghi n
                       where n.nm in (m, '*') and extract(year from n.d) = y), '[]'));
end $$;

create or replace function public.lich_luu(p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare a date := public.dh_date(p ->> 'd', 'Ngày'); z date := public.dh_date(p ->> 'den', 'Đến ngày');
        m text := coalesce(nullif(p ->> 'nm', ''), '*'); lo text := coalesce(p ->> 'loai', 'NGHI'); nh text := coalesce(p ->> 'nhom', 'KHAC');
begin
  perform public.lsx_need('danhmuc.thoi_gian_chuan');
  if a is null then raise exception 'Chưa chọn ngày'; end if;
  z := coalesce(z, a);
  if z < a or z - a > 30 then raise exception '“Đến ngày” phải sau “Từ ngày” và không quá 31 ngày'; end if;
  if m not in ('*', 'THCK', 'TBCD', 'NMK') then raise exception 'Nhà máy không hợp lệ'; end if;
  if m <> '*' and not public.nm_ok(m) then raise exception 'Bạn không được sửa lịch của nhà máy %', m; end if;
  if coalesce((p ->> 'xoa')::boolean, false) then
    delete from public.ngay_nghi where d between a and z and nm = m;
    return;
  end if;
  insert into public.ngay_nghi (d, nm, loai, nhom, ten)
  select g::date, m, lo, case when lo = 'LAM' then 'KHAC' else nh end, left(public.v8_trim(p ->> 'ten'), 100)
    from generate_series(a, z, interval '1 day') g
  on conflict (d, nm) do update set loai = excluded.loai, nhom = excluded.nhom, ten = excluded.ten;
end $$;

revoke all on function public.lich_tet(), public.lich_nghi(date, text), public.lich_so_ngay(date, date, text), public.kh_dat_nm(text),
  public.kh_nghi(date), public.kh_so_ngay(date, date), public.lsx_ngay(date, int), public.dh_delay(date, date, boolean, numeric, text),
  public.kh_tien_do(text) from public, anon, authenticated;
revoke all on function public.lich_ds(int, text), public.lich_luu(jsonb) from public, anon;
grant execute on function public.lich_ds(int, text), public.lich_luu(jsonb) to authenticated;
  $m0063$;
begin
  execute b;

  -- lịch công đoạn và cân tải theo lịch của nhà máy của LSX
  d := pg_get_functiondef('public.lsx_xep_ghi(text, text[])'::regprocedure);
  if position('kh_dat_nm' in d) = 0 then
    if position('if x.due_date is null then' in d) = 0 then raise exception 'lsx_xep_ghi không còn dòng mong đợi'; end if;
    execute replace(d, 'if x.due_date is null then', 'perform public.kh_dat_nm(x.plant);' || chr(10) || '  if x.due_date is null then');
  end if;
  d := pg_get_functiondef('public.lsx_can_tai(date, integer)'::regprocedure);
  if position('lich_nghi' in d) = 0 then
    if position('extract(isodow from d) <> 7' in d) = 0 then raise exception 'lsx_can_tai không còn dòng mong đợi'; end if;
    execute replace(d, 'extract(isodow from d) <> 7', 'not public.lich_nghi(d::date, x.plant)');
  end if;
  d := pg_get_functiondef('public.lsx_gon(text[])'::regprocedure);
  if position('a.plant' in d) = 0 then
    d := replace(d, 'coalesce(x.start_date, x.created_at::date) as bd', 'coalesce(x.start_date, x.created_at::date) as bd, x.plant');
    d := replace(d, 'h.co_bom, t.bd,', 'h.co_bom, t.bd, t.plant,');
    d := replace(d, 'select a.due, a.bd, a.pct, public.dh_delay(a.due, a.bd, a.pct >= 100, a.pct) as d',
                    'select a.due, a.bd, a.pct, a.plant, public.dh_delay(a.due, a.bd, a.pct >= 100, a.pct, a.plant) as d');
    d := replace(d, 'select h0.due, h0.bd, h0.pct from h0', 'select h0.due, h0.bd, h0.pct, h0.plant from h0');
    d := replace(d, 'select t.due_date, t.bd, t.pct from t where', 'select t.due_date, t.bd, t.pct, t.plant from t where');
    d := replace(d, 'tre.pct = t.pct', 'tre.pct = t.pct and tre.plant = t.plant');
    d := replace(d, 'tre.pct = h.pct', 'tre.pct = h.pct and tre.plant = h.plant');
    if (length(d) - length(replace(d, 'plant', ''))) / 5 <> 10 then raise exception 'lsx_gon không còn dòng mong đợi'; end if;
    execute d;
  end if;

  -- lịch nghỉ lễ điền sẵn, chỉ lần đầu (đã xóa thì không thêm lại). Tết âm lịch do công ty nhập.
  if not exists (select 1 from public.app_migrations where version = v) then
    insert into public.ngay_nghi (d, ten, nhom)
    select x.d::date, x.ten, 'LE' from (values
      ('2026-01-01', 'Tết Dương lịch'), ('2026-04-27', 'Nghỉ bù Giỗ Tổ Hùng Vương (26/04 là Chủ nhật)'), ('2026-04-30', 'Ngày Chiến thắng 30/04'),
      ('2026-05-01', 'Quốc tế Lao động'), ('2026-09-01', 'Quốc khánh (ngày liền kề)'), ('2026-09-02', 'Quốc khánh'), ('2026-11-24', 'Ngày Văn hóa Việt Nam'),
      ('2027-01-01', 'Tết Dương lịch'), ('2027-04-16', 'Giỗ Tổ Hùng Vương (10/3 âm lịch)'), ('2027-04-30', 'Ngày Chiến thắng 30/04'),
      ('2027-05-01', 'Quốc tế Lao động'), ('2027-07-27', 'Ngày Thương binh – Liệt sĩ (mới từ 2027)'), ('2027-09-02', 'Quốc khánh'),
      ('2027-09-03', 'Quốc khánh (ngày liền kề)'), ('2027-11-24', 'Ngày Văn hóa Việt Nam')) x(d, ten)
    on conflict do nothing;
  end if;

  insert into public.app_migrations (version, name) values (v, nm_) on conflict do nothing;
end
$mig$;
notify pgrst, 'reload schema';
