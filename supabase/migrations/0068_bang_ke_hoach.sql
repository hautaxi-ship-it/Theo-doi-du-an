-- =====================================================================
-- 0068 · Mốc 5B phần cuối (đặc tả F): dữ liệu trang Kế hoạch sản xuất, Gantt LSX → giai đoạn, tải giai đoạn × nhà máy
--  Ngày kế hoạch của mỗi LSX = đúng kết quả kh_so_bo (tab Kế hoạch), giữ trong kh_tai_tam, tính lại mỗi ngày.
--  % từng giai đoạn lấy trực tiếp từ số quét (lsx_cd_nhieu).
-- =====================================================================
do $mig$
declare v text := '0068'; nm_ text := 'bang_ke_hoach';
  b text := $m0068$
alter table public.kh_tai_tam add column if not exists kq jsonb;

drop function if exists public.kh_tai_cap_nhat(text, text);
create or replace function public.kh_tai_cap_nhat(p_nm text, p_code text, p_han timestamptz default null) returns int
language plpgsql volatile security definer set search_path = public, pg_temp set jit = off as $$
declare y record; r jsonb; j jsonb; td date := public.v8_today(); han timestamptz := coalesce(p_han, clock_timestamp() + interval '3 seconds'); con int := 0; p jsonb;
begin
  for y in
    select x.code, k.lsx_code is not null as da_luu, exists (select 1 from public.items i where i.lsx = x.code and i.cancel_at is null) as co_ct
      from public.lsx_plan x left join public.kh_lsx k on k.lsx_code = x.code
     where x.plant = p_nm and x.code <> p_code and x.status in ('DANG_CHAY', 'TAM_DUNG')
       and not exists (select 1 from public.kh_tai_tam c where c.lsx_code = x.code and c.ngay = td and c.kq is not null)
     order by x.code
  loop
    if clock_timestamp() > han then con := con + 1; continue; end if;
    begin
      p := case when y.da_luu then '{"khong_tai":true}'::jsonb
                else jsonb_build_object('khong_tai', true, 'cach', 'SOM', 'che_do', case when y.co_ct then 'DE_XUAT' else 'SO_BO' end) end;
      r := public.kh_so_bo(y.code, p);
      select coalesce(jsonb_agg(jsonb_build_object('gd', z -> 'gd', 'bd', z -> 'bd', 'kt', z -> 'kt',
               -- bị kéo dài (chờ bước trước) thì khối lượng rải đều trên cả khoảng
               'tai', round((z ->> 'rieng')::numeric * least(1, (z ->> 'ngay')::numeric / greatest(public.kh_so_ngay((z ->> 'bd')::date - 1, (z ->> 'kt')::date), 1)), 3))), '[]') into j
        from jsonb_array_elements(r -> 'gd') z
       where (z ->> 'rieng')::numeric > 0 and z ->> 'bd' is not null and z ->> 'kt' is not null and (z ->> 'nguon' = 'KH' or (z ->> 'dang_lam')::boolean);
      insert into public.kh_tai_tam (lsx_code, ngay, rows, kq) values (y.code, td, j, jsonb_build_object(
        'han', r -> 'han_giao', 'kt', r -> 'kt', 'du', r -> 'du',
        'gd', (select coalesce(jsonb_object_agg(z ->> 'gd', jsonb_build_object('bd', z -> 'bd', 'kt', z -> 'kt', 'qua', z ->> 'nguon' = 'DA_QUA')), '{}')
                 from jsonb_array_elements(r -> 'gd') z
                where not (z ->> 'an')::boolean and not (z ->> 'khong_can')::boolean and (z ->> 'bd' is not null or z ->> 'nguon' = 'DA_QUA'))))
      on conflict (lsx_code) do update set ngay = excluded.ngay, rows = excluded.rows, kq = excluded.kq;
    exception when others then
      raise warning 'kh_tai_cap_nhat %: %', y.code, sqlerrm;
      con := con + 1;
    end;
  end loop;
  return con;
end $$;

-- tính bù cho mọi nhà máy được xem, chung một quỹ thời gian
create or replace function public.kh_cap_nhat_het(p_moi boolean default false) returns int
language plpgsql volatile security definer set search_path = public, pg_temp set jit = off as $$
declare m text; con int := 0; han timestamptz := clock_timestamp() + interval '3.5 seconds';
begin
  if p_moi then
    delete from public.kh_tai_tam c using public.lsx_plan x where x.code = c.lsx_code and x.plant = any(public.nm_duoc());
  end if;
  foreach m in array public.nm_duoc() loop con := con + public.kh_tai_cap_nhat(m, '', han); end loop;
  return con;
end $$;

create or replace function public.kh_bang(p_moi boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp set jit = off as $$
declare con int; td date := public.v8_today(); codes text[];
begin
  perform public.lsx_need('kh.xem');
  con := public.kh_cap_nhat_het(p_moi);
  select coalesce(array_agg(x.code), '{}') into codes from public.lsx_plan x
   where x.status in ('DANG_CHAY', 'TAM_DUNG') and x.plant = any(public.nm_duoc());
  return jsonb_build_object('today', td, 'con', con, 'rows', coalesce((
    with g as materialized (select * from public.lsx_gon(codes)),
    cd as materialized (select * from public.lsx_cd_nhieu(codes)),
    st as materialized (select s.stage, public.sx_gd(s.stage) as gd, (select w.workshop from public.stage_plant(s.stage) w) as xuong
                          from (select distinct cd.stage from cd) s),
    td_ as (select t.lsx_code, t.gd, bool_and(t.q >= t.req) as xong, round(100 * sum(least(t.q, t.req)) / nullif(sum(t.req), 0), 1) as pct
              from (select cd.lsx_code, st.gd, cd.q, cd.req from cd join st on st.stage = cd.stage where st.gd is not null and cd.req > 0) t
             group by 1, 2),
    dd as (select distinct cd.lsx_code from cd join st on st.stage = cd.stage where st.xuong = 'DD')
    select jsonb_agg(jsonb_build_object(
             'code', x.code, 'plant', x.plant, 'line', x.line, 'kind', x.kind, 'name', x.order_name, 'dd', dd.lsx_code is not null,
             'tt', g.tt, 'delay', g.delay, 'pct', g.pct, 'han', coalesce(c.kq ->> 'han', x.due_date::text), 'kt', c.kq ->> 'kt', 'du', (c.kq ->> 'du')::int,
             'kh', case when k.lsx_code is null then 'CHUA_CO'
                        when k.duyet in ('CHO_KT', 'CHO_DUYET') then k.duyet
                        when k.duyet = 'DA_DUYET' then case when k.trang_thai = 'DE_XUAT' then 'DA_DUYET' else 'SO_BO_DUYET' end
                        when exists (select 1 from public.kh_goc o where o.lsx_code = x.code) then 'DIEU_CHINH' else k.trang_thai end,
             'gd', coalesce((
                select jsonb_object_agg(n.gd::text, coalesce(c.kq -> 'gd' -> n.gd::text, '{}'::jsonb)
                         || case when t.gd is null then '{}'::jsonb else jsonb_build_object('pct', t.pct, 'xong', t.xong) end
                         -- ngày kết thúc theo kế hoạch đã lưu: quá ngày mà chưa xong thì ô tô đỏ
                         || coalesce((select jsonb_build_object('kt_kh', d.kt) from public.kh_lsx_gd d where d.lsx_code = x.code and d.gd = n.gd and d.kt is not null), '{}'))
                  from generate_series(1, 13) n(gd) left join td_ t on t.lsx_code = x.code and t.gd = n.gd
                 where c.kq -> 'gd' ? n.gd::text or t.gd is not null), '{}'))
           order by coalesce(c.kq ->> 'han', x.due_date::text) nulls last, x.code)
      from public.lsx_plan x
      join g on g.code = x.code and g.tt not in ('HOAN_THANH', 'HUY')
      left join public.kh_lsx k on k.lsx_code = x.code
      left join public.kh_tai_tam c on c.lsx_code = x.code
      left join dd on dd.lsx_code = x.code
     where x.code = any(codes)), '[]'));
end $$;

-- tải theo giai đoạn × nhà máy × tuần (1 = trọn năng lực cả tuần)
create or replace function public.kh_tai_tuan(p_tu date default null, p_so int default 8) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp set jit = off as $$
declare con int; tu date := date_trunc('week', coalesce(p_tu, public.v8_today()))::date; n int := least(greatest(coalesce(p_so, 8), 1), 26);
begin
  perform public.lsx_need('kh.xem');
  con := public.kh_cap_nhat_het(false);
  return jsonb_build_object('tu', tu, 'so', n, 'con', con, 'rows', coalesce((
    with p as (select unnest(public.nm_duoc()) as plant),
    ngay as materialized (select p.plant, z::date as d, ((z::date - tu) / 7) as w
                            from p cross join generate_series(tu, tu + n * 7 - 1, interval '1 day') z
                           where not public.lich_nghi(z::date, p.plant)),
    tuan as (select ngay.plant, ngay.w, count(*) as so from ngay group by 1, 2),
    t as materialized (select p.plant, r.* from p cross join lateral public.kh_tai_ct(p.plant, '') r),
    s as (select t.plant, t.gd, ngay.w, sum(t.tai) as tai, count(distinct t.code) as lsx
            from t join ngay on ngay.plant = t.plant and ngay.d between t.bd and t.kt group by 1, 2, 3)
    select jsonb_agg(jsonb_build_object('plant', s.plant, 'gd', s.gd, 'w', s.w, 'tai', round(s.tai / tuan.so, 3), 'lsx', s.lsx) order by s.gd, s.plant, s.w)
      from s join tuan on tuan.plant = s.plant and tuan.w = s.w), '[]'));
end $$;

revoke all on function public.kh_tai_cap_nhat(text, text, timestamptz), public.kh_cap_nhat_het(boolean) from public, anon, authenticated;
revoke all on function public.kh_bang(boolean), public.kh_tai_tuan(date, int) from public, anon;
grant execute on function public.kh_bang(boolean), public.kh_tai_tuan(date, int) to authenticated;
  $m0068$;
begin
  execute b;
  insert into public.app_migrations (version, name) values (v, nm_) on conflict do nothing;
end
$mig$;
notify pgrst, 'reload schema';
