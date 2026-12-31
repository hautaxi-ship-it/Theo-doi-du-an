-- =====================================================================
-- 0069 · Sửa ngày dự kiến vô lý và tốc độ các trang kế hoạch
--  - Chỉ dùng tốc độ thực tế khi quét ít nhất 2 ngày khác nhau và đạt từ 10%, chưa đủ thì theo số ngày kế hoạch × phần còn lại
--  - Giai đoạn kéo quá 60 ngày làm việc được đánh dấu “Kiểm tra năng suất / đơn vị”
--  - Trang chỉ đọc kết quả đã tính sẵn; tính bù ở nền (kh_tinh) và theo lịch trên máy chủ (pg_cron)
-- =====================================================================
do $mig$
declare v text := '0069'; nm_ text := 'toc_do_ke_hoach'; d text; a text;
  b text := $m0069$
-- từng dòng của bảng, tính sẵn: đọc 2.000 LSX không phải tính lại trạng thái
create table if not exists public.kh_bang_tam (
  lsx_code text primary key references public.lsx_plan(code) on delete cascade on update cascade,
  dong jsonb not null,
  luc timestamptz not null default now()
);
alter table public.kh_bang_tam enable row level security;
revoke all on public.kh_bang_tam from public, anon, authenticated;

create or replace function public.kh_bang_lam(p_codes text[]) returns void
language plpgsql volatile security definer set search_path = public, pg_temp set jit = off as $$
begin
  if coalesce(cardinality(p_codes), 0) = 0 then return; end if;
  delete from public.kh_bang_tam where lsx_code = any(p_codes);
  insert into public.kh_bang_tam (lsx_code, dong)
  with g as materialized (select * from public.lsx_gon(p_codes)),
  cd as materialized (select * from public.lsx_cd_nhieu(p_codes)),
  st as materialized (select s.stage, public.sx_gd(s.stage) as gd, (select w.workshop from public.stage_plant(s.stage) w) as xuong
                        from (select distinct cd.stage from cd) s),
  td_ as (select t.lsx_code, t.gd, bool_and(t.q >= t.req) as xong, round(100 * sum(least(t.q, t.req)) / nullif(sum(t.req), 0), 1) as pct
            from (select cd.lsx_code, st.gd, cd.q, cd.req from cd join st on st.stage = cd.stage where st.gd is not null and cd.req > 0) t
           group by 1, 2),
  tj as materialized (select td_.lsx_code, jsonb_object_agg(td_.gd::text, jsonb_build_object('pct', td_.pct, 'xong', td_.xong)) as j from td_ group by 1),
  -- ngày kết thúc theo kế hoạch đã lưu: quá ngày mà chưa xong thì ô tô đỏ
  kj as materialized (select d.lsx_code, jsonb_object_agg(d.gd::text, d.kt) as j from public.kh_lsx_gd d where d.lsx_code = any(p_codes) and d.kt is not null group by 1),
  dd as (select distinct cd.lsx_code from cd join st on st.stage = cd.stage where st.xuong = 'DD')
  select x.code, jsonb_build_object(
           'code', x.code, 'plant', x.plant, 'line', x.line, 'kind', x.kind, 'name', x.order_name, 'dd', dd.lsx_code is not null,
           'tt', g.tt, 'delay', g.delay, 'pct', g.pct, 'han', coalesce(c.kq ->> 'han', x.due_date::text), 'kt', c.kq ->> 'kt', 'du', (c.kq ->> 'du')::int,
           'kh', case when k.lsx_code is null then 'CHUA_CO'
                      when k.duyet in ('CHO_KT', 'CHO_DUYET') then k.duyet
                      when k.duyet = 'DA_DUYET' then case when k.trang_thai = 'DE_XUAT' then 'DA_DUYET' else 'SO_BO_DUYET' end
                      when exists (select 1 from public.kh_goc o where o.lsx_code = x.code) then 'DIEU_CHINH' else k.trang_thai end,
           'gd', coalesce((
              select jsonb_object_agg(n::text, coalesce(c.kq -> 'gd' -> n::text, '{}'::jsonb) || coalesce(tj.j -> n::text, '{}'::jsonb)
                       || case when kj.j ? n::text then jsonb_build_object('kt_kh', kj.j -> n::text) else '{}'::jsonb end)
                from generate_series(1, 13) n
               where coalesce(c.kq -> 'gd' ? n::text, false) or coalesce(tj.j ? n::text, false)), '{}'))
    from public.lsx_plan x
    join g on g.code = x.code and g.tt not in ('HOAN_THANH', 'HUY')
    left join public.kh_lsx k on k.lsx_code = x.code
    left join public.kh_tai_tam c on c.lsx_code = x.code
    left join dd on dd.lsx_code = x.code
    left join tj on tj.lsx_code = x.code
    left join kj on kj.lsx_code = x.code
   where x.code = any(p_codes)
  on conflict (lsx_code) do update set dong = excluded.dong, luc = now();
end $$;

-- ít LSX thì tính ngay (số mới nhất); nhiều thì đọc bản tính sẵn, chỉ tính bù LSX chưa có
create or replace function public.kh_bang(p_moi boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp set jit = off as $$
declare codes text[]; lam text[];
begin
  perform public.lsx_need('kh.xem');
  if p_moi then update public.kh_tai_tam c set ngay = date '2000-01-01' from public.lsx_plan x where x.code = c.lsx_code and x.plant = any(public.nm_duoc()); end if;
  select coalesce(array_agg(x.code), '{}') into codes from public.lsx_plan x
   where x.status in ('DANG_CHAY', 'TAM_DUNG') and x.plant = any(public.nm_duoc());
  if cardinality(codes) <= 200 then lam := codes;
  else lam := array(select c from unnest(codes) c where not exists (select 1 from public.kh_bang_tam b where b.lsx_code = c) limit 100);
  end if;
  perform public.kh_bang_lam(lam);
  return jsonb_build_object('today', public.v8_today(), 'con', public.kh_con(),
    'rows', coalesce((select jsonb_agg(b.dong order by b.dong ->> 'han' nulls last, b.lsx_code) from public.kh_bang_tam b where b.lsx_code = any(codes)), '[]'));
end $$;
revoke all on function public.kh_bang_lam(text[]) from public, anon, authenticated;

-- tính bù một đợt khoảng 3 giây, trả về số LSX còn lại
create or replace function public.kh_tinh() returns int
language plpgsql volatile security definer set search_path = public, pg_temp set jit = off as $$
declare m text; con int := 0; han timestamptz := clock_timestamp() + interval '3 seconds';
begin
  perform public.lsx_need('kh.xem');
  foreach m in array public.nm_duoc() loop con := con + public.kh_tai_cap_nhat(m, '', han); end loop;
  perform public.kh_bang_lam(array(select b.lsx_code from public.kh_bang_tam b join public.kh_tai_tam c on c.lsx_code = b.lsx_code
                                    where c.ngay = public.v8_today() and c.kq ->> 'kt' is distinct from b.dong ->> 'kt' limit 200));
  return con;
end $$;

-- số LSX đang chạy chưa có kết quả của hôm nay
create or replace function public.kh_con() returns int
language sql stable security definer set search_path = public, pg_temp as $$
  select count(*)::int from public.lsx_plan x
   where x.status in ('DANG_CHAY', 'TAM_DUNG') and x.plant = any(public.nm_duoc())
     and not exists (select 1 from public.kh_tai_tam c where c.lsx_code = x.code and c.ngay = public.v8_today() and c.kq is not null)
$$;

create or replace function public.kh_tai_tuan(p_tu date default null, p_so int default 8) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare tu date := date_trunc('week', coalesce(p_tu, public.v8_today()))::date; n int := least(greatest(coalesce(p_so, 8), 1), 26);
begin
  perform public.lsx_need('kh.xem');
  return jsonb_build_object('tu', tu, 'so', n, 'con', public.kh_con(),
    -- đang chạy, đã phát hành nhưng chưa có chi tiết nên chưa tính được tải
    'khong_ct', (select count(*) from public.lsx_plan x where x.status = 'DANG_CHAY' and x.plant = any(public.nm_duoc())
                    and (x.duyet = 'PHAT_HANH' or coalesce(x.sx_truoc, false)) and not exists (select 1 from public.items i where i.lsx = x.code and i.cancel_at is null)),
    'rows', coalesce((
    with p as (select unnest(public.nm_duoc()) as plant),
    ngay as materialized (select p.plant, z::date as d, ((z::date - tu) / 7) as w
                            from p cross join generate_series(tu, tu + n * 7 - 1, interval '1 day') z
                           where not public.lich_nghi(z::date, p.plant)),
    tuan as (select ngay.plant, ngay.w, count(*) as so from ngay group by 1, 2),
    t as materialized (select p.plant, r.* from p cross join lateral public.kh_tai_ct(p.plant, '') r where r.kt >= tu and r.bd < tu + n * 7),
    s as (select t.plant, t.gd, ngay.w, sum(t.tai) as tai, count(distinct t.code) as lsx
            from t join ngay on ngay.plant = t.plant and ngay.d between t.bd and t.kt group by 1, 2, 3)
    select jsonb_agg(jsonb_build_object('plant', s.plant, 'gd', s.gd, 'w', s.w, 'tai', round(s.tai / tuan.so, 3), 'lsx', s.lsx) order by s.gd, s.plant, s.w)
      from s join tuan on tuan.plant = s.plant and tuan.w = s.w), '[]'));
end $$;

drop function if exists public.kh_cap_nhat_het(boolean);

-- chạy theo lịch trên máy chủ: tính trước để người dùng mở trang là có. Ghi từng đợt ngắn để không giữ khóa lâu.
create or replace procedure public.kh_cron(p_giay int default 90) language plpgsql as $$
declare adm uuid; m text; con int; t0 timestamptz := clock_timestamp();
begin
  select id into adm from public.profiles where role = 'admin' and not coalesce(locked, false) and not must_change_pw order by email limit 1;
  if adm is null then return; end if;
  perform public.lsx_cd_lam_moi();
  commit;
  loop
    con := 0;
    foreach m in array array['THCK', 'NMK', 'TBCD'] loop
      perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
      con := con + public.kh_tai_cap_nhat(m, '', clock_timestamp() + interval '2 seconds');
      commit;
    end loop;
    exit when con = 0 or clock_timestamp() > t0 + make_interval(secs => p_giay);
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  perform public.kh_bang_lam(array(select x.code from public.lsx_plan x where x.status in ('DANG_CHAY', 'TAM_DUNG')));
end $$;

revoke all on function public.kh_con() from public, anon, authenticated;
revoke all on procedure public.kh_cron(int) from public, anon, authenticated;
revoke all on function public.kh_tinh() from public, anon;
grant execute on function public.kh_tinh() to authenticated;
  $m0069$;
begin
  execute b;

  d := pg_get_functiondef('public.kh_so_bo(text, jsonb)'::regprocedure);
  if position('b.t_hai_ngay' in d) = 0 and position('(a.t ->> ''b'') > (a.t ->> ''a'')' in d) = 0 then
    if position('e.n >= 2' in d) = 0 or position('not v.chuan_bi and v.bd is not null and v.k is null then' in d) = 0
       or position('where y.line = x.line and y.code <> x.code' in d) = 0 or position('''qua_tai'', coalesce(v.pt > 1.001, false), ' in d) = 0 then
      raise exception 'kh_so_bo không còn dòng mong đợi'; end if;
    d := replace(d, 'e.n >= 2', '(e.n >= 2 and (a.t ->> ''b'') > (a.t ->> ''a'') and (a.t ->> ''pct'')::numeric >= 10)');
    -- bản tính nền không cần đếm LSX cùng tải và gợi ý LSX tương tự
    d := replace(d, 'not v.chuan_bi and v.bd is not null and v.k is null then', 'not khong_tai and not v.chuan_bi and v.bd is not null and v.k is null then');
    d := replace(d, 'where y.line = x.line and y.code <> x.code', 'where not khong_tai and y.line = x.line and y.code <> x.code');
    d := replace(d, '''qua_tai'', coalesce(v.pt > 1.001, false), ', '''qua_tai'', coalesce(v.pt > 1.001, false), ' ||
      '''dai'', case when v.k ->> ''st'' = ''CHAY'' then public.kh_so_ngay(td - 1, v.kt) > 60 else coalesce(v.k ->> ''nguon'', ''KH'') = ''KH'' and coalesce((sn ->> v.id::text)::int, 0) > 60 end, ');
    execute d;
  end if;

  d := pg_get_functiondef('public.kh_tai_cap_nhat(text, text, timestamptz)'::regprocedure);
  if position('''dai''' in d) = 0 then
    a := '''qua'', z ->> ''nguon'' = ''DA_QUA''';
    if position(a in d) = 0 then raise exception 'kh_tai_cap_nhat không còn dòng mong đợi'; end if;
    execute replace(d, a, a || ', ''dai'', z -> ''dai''');
  end if;

  delete from public.kh_tai_tam where true;
  -- bỏ các khóa trống để bảng 2.000 LSX nhẹ hơn khi tải
  d := pg_get_functiondef('public.kh_bang_lam(text[])'::regprocedure);
  if position('jsonb_strip_nulls' in d) = 0 then
    if position('select x.code, jsonb_build_object(' in d) = 0 or position(', ''{}''))' || chr(10) || '    from public.lsx_plan x' in d) = 0 then raise exception 'kh_bang_lam không còn dòng mong đợi'; end if;
    d := replace(d, 'select x.code, jsonb_build_object(', 'select x.code, jsonb_strip_nulls(jsonb_build_object(');
    d := replace(d, ', ''{}''))' || chr(10) || '    from public.lsx_plan x', ', ''{}'')))' || chr(10) || '    from public.lsx_plan x');
    execute d;
  end if;
  delete from public.kh_bang_tam where true;

  insert into public.app_migrations (version, name) values (v, nm_) on conflict do nothing;
end
$mig$;

create extension if not exists pg_cron;
select cron.schedule('kh-tinh-san', '*/5 * * * *', 'call public.kh_cron()');
notify pgrst, 'reload schema';
