-- =====================================================================
-- 0062 · Kế hoạch sơ bộ: theo tiến độ thực tế, hai cách xếp lịch
--  - Giai đoạn đã có tiến độ lấy ngày thực tế; chuẩn bị đứng trước sản xuất đã chạy coi là “Đã qua” (nhập tay ngày được)
--  - Chỉ xếp phần còn lại từ hôm nay: “SOM” (sớm nhất, mặc định) hoặc “MUON” (lùi từ hạn giao), lưu theo LSX
--  - Trả khoảng dự phòng so với hạn giao (dương = dư, âm = thiếu)
-- =====================================================================
do $mig$
declare v text := '0062'; nm text := 'kh_xep_lich';
  b text := $m0062$
alter table public.kh_lsx add column if not exists cach text not null default 'SOM' check (cach in ('SOM', 'MUON'));
alter table public.kh_lsx_gd add column if not exists bd_tay date;
alter table public.kh_lsx_gd add column if not exists kt_tay date;

-- số ngày làm việc từ a đến b (âm khi b trước a)
create or replace function public.kh_so_ngay(a date, b date) returns int
language sql stable security definer set search_path = public, pg_temp as $$
  select case when a is null or b is null then null else
    (case when b >= a then 1 else -1 end) * (select count(*)::int from generate_series(least(a, b) + 1, greatest(a, b), interval '1 day') z where not public.kh_nghi(z::date))
  end
$$;

-- tiến độ thực tế theo giai đoạn: chỉ trả giai đoạn đã có số; a/b = ngày quét đầu / cuối
create or replace function public.kh_tien_do(p_code text) returns jsonb
language sql stable security definer set search_path = public, pg_temp set jit = off as $$
  with t as (
    select s.gd, bool_and(s.cum >= s.req) as xong, round(100 * sum(least(s.cum, s.req)) / nullif(sum(s.req), 0), 1) as pct
      from public.sx_buoc(array[p_code]) s where s.gd is not null group by s.gd having sum(s.cum) > 0),
  q as (
    select public.sx_gd(p.stage) as gd, min((p.created_at at time zone 'Asia/Ho_Chi_Minh')::date) as a,
           max((p.created_at at time zone 'Asia/Ho_Chi_Minh')::date) as b
      from public.progress p join public.items i on i.id = p.item_id
     where i.lsx = p_code and p.qty > 0 group by 1)
  select coalesce(jsonb_object_agg(t.gd::text, jsonb_build_object('xong', t.xong, 'pct', coalesce(t.pct, 0), 'a', q.a, 'b', q.b)), '{}'::jsonb)
    from t left join q on q.gd = t.gd
$$;

-- xếp phần còn lại (xếp tiến). p_khoa: giai đoạn đã xong (“XONG”) hoặc đang làm (“CHAY”, kt = ngày xong dự kiến).
-- Cách “MUON”: ngày lùi từ hạn là mốc bắt đầu sớm nhất của từng giai đoạn, nhưng không trước hôm nay.
create or replace function public.kh_xep(p_han date, p_ngay jsonb, p_gap int, p_du_phong int, p_cach text, p_td date, p_khoa jsonb)
returns table (gd int, ngay int, bd date, kt date)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare n int[] := array(select greatest(coalesce((p_ngay ->> g::text)::int, 0), 0) from generate_series(1, 13) g order by g);
        s date[] := array_fill(null::date, array[13]); e date[] := array_fill(null::date, array[13]);
        moc date[] := array_fill(null::date, array[13]);
        len int[] := array_fill(0, array[13]); cung boolean[] := array_fill(false, array[13]);
        i int; c record; bdau date; kthuc date; k int; st text; chua jsonb;
begin
  if p_cach = 'MUON' and p_han is not null then
    chua := p_ngay || (select coalesce(jsonb_object_agg(z.key, 0), '{}') from jsonb_each(p_khoa) z);
    for c in select * from public.kh_lui(p_han, chua, p_gap, p_du_phong) loop moc[c.gd] := c.bd; end loop;
  end if;
  for i in 1 .. 13 loop
    st := p_khoa -> i::text ->> 'st';
    if st = 'XONG' then continue; end if;                                   -- đã xong: không ràng buộc bước sau
    if st = 'CHAY' then e[i] := (p_khoa -> i::text ->> 'kt')::date; len[i] := greatest(n[i], 1); continue; end if;
    bdau := greatest(p_td, moc[i]); kthuc := null;
    for c in select v.truoc as p, v.h from (values (2, 1, true), (3, 2, true), (4, 3, true), (5, 4, true), (6, 5, false), (7, 5, false),
                 (8, 6, false), (8, 7, false), (9, 8, false), (10, 2, true), (11, 9, false), (11, 10, true), (12, 11, false), (13, 12, true)) v(sau, truoc, h)
              where v.sau = i loop
      if e[c.p] is null then continue; end if;
      if n[i] = 0 then                                                       -- giai đoạn bỏ qua: chuyển tiếp ràng buộc
        if e[i] is null or e[c.p] > e[i] then e[i] := e[c.p]; len[i] := len[c.p]; cung[i] := c.h or cung[c.p]; end if;
      else
        k := case when c.h or cung[c.p] then 0 else p_gap * least(n[i], len[c.p]) / 100 end;
        bdau := greatest(bdau, public.kh_ngay(e[c.p], 1 - k));
        kthuc := greatest(kthuc, public.kh_ngay(e[c.p], 1));
      end if;
    end loop;
    if n[i] > 0 then
      s[i] := bdau; e[i] := greatest(public.kh_ngay(bdau, n[i] - 1), kthuc); len[i] := n[i];
    end if;
  end loop;
  return query select g, n[g], s[g], e[g] from generate_series(1, 13) g where s[g] is not null order by g;
end $$;

-- đọc / tính thử kế hoạch sơ bộ. p null = kế hoạch đã lưu (chưa có thì theo mẫu)
create or replace function public.kh_so_bo(p_code text, p jsonb default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare x public.lsx_plan; k public.kh_lsx; td date := public.v8_today(); m record; h record;
        sn jsonb; kc jsonb; han date; han_tu text; gap int; dp int; tu text; rows_ jsonb; bd_min date; kt_max date; du int; du_som int;
        cach text; tdn date; tdo jsonb; khoa jsonb := '{}'; tay jsonb; co_sx boolean;
        che text; g_ record; xong boolean;
begin
  perform public.lsx_need('kh.xem');
  x := public.kh_lsx_nap(p_code);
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
   cross join lateral (select case
       when a.t is not null and a.t ->> 'a' is null and (a.t ->> 'xong')::boolean then jsonb_build_object('st', 'XONG', 'nguon', 'DA_QUA')
       when a.t is not null and (a.t ->> 'xong')::boolean then jsonb_build_object('st', 'XONG', 'nguon', 'THUC_TE', 'bd', a.t ->> 'a', 'kt', a.t ->> 'b', 'pct', 100)
       when a.t is not null and not xong then jsonb_build_object('st', 'CHAY', 'nguon', 'THUC_TE', 'bd', a.t ->> 'a', 'pct', a.t -> 'pct',
            'kt', public.kh_ngay(tdn, greatest(ceil(greatest(coalesce((sn ->> g::text)::int, 0), 1) * (1 - (a.t ->> 'pct')::numeric / 100))::int, 1) - 1))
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
             'nguon', coalesce(v.k ->> 'nguon', 'KH'), 'dang_lam', coalesce(v.k ->> 'st' = 'CHAY', false), 'pct', v.k -> 'pct',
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

  return jsonb_build_object(
    'code', x.code, 'kind', x.kind, 'plant', x.plant, 'line', x.line, 'gom', x.gom, 'qty', x.qty, 'order_name', x.order_name,
    'uu_tien', x.kind = 'F',
    'trang_thai', case when k.lsx_code is null then 'CHUA_CO' else k.trang_thai end,
    'da_luu', k.lsx_code is not null, 'luu_luc', k.updated_at, 'luu_boi', k.updated_name, 'ghi_chu', coalesce(k.ghi_chu, ''),
    'han_giao', han, 'han_tu', han_tu, 'han_tinh', h.han, 'han_tinh_tu', h.tu,
    'gap', gap, 'du_phong', dp, 'tu', tu, 'gd', coalesce(rows_, '[]'), 'bd', bd_min, 'kt', kt_max, 'cach', cach, 'du', du, 'du_som', du_som, 'thieu', greatest(coalesce(-du, 0), 0), 'today', td, 'tt', g_.tt, 'pct', g_.pct,
    'duoc_sua', public.can_do('kh.lap') and not xong,
    'tuong_tu', coalesce((select jsonb_agg(jsonb_build_object('code', z.code, 'order_name', z.order_name) order by z.code desc) from (
        select y.code, y.order_name from public.lsx_plan y
         where y.line = x.line and y.code <> x.code and y.status <> 'HUY' and public.nm_ok(y.plant)
           and (y.status = 'HOAN_THANH' or coalesce((select s.pct from public.lsx_summary s where s.lsx = y.code), 0) >= 100)
         order by y.code desc limit 20) z), '[]'));
end $$;

create or replace function public.kh_so_bo_luu(p_code text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare x public.lsx_plan; r jsonb;
begin
  perform public.lsx_need('kh.lap');
  x := public.kh_lsx_nap(p_code);
  perform 1 from public.lsx_plan where code = x.code for update;
  if (select g.tt from public.lsx_gon(array[x.code]) g) in ('HUY', 'HOAN_THANH') then raise exception 'LSX % đã hủy hoặc hoàn thành, không lập kế hoạch', x.code; end if;
  if jsonb_typeof(p -> 'gd') is distinct from 'array' then raise exception 'Thiếu số ngày các giai đoạn'; end if;
  if exists (select 1 from jsonb_array_elements(p -> 'gd') z
              where coalesce((z ->> 'khong_can')::boolean, false) and public.v8_trim(z ->> 'ly_do') = '') then
    raise exception 'Giai đoạn đánh dấu “Không cần” phải ghi lý do';
  end if;
  r := public.kh_so_bo(x.code, p - 'chep');
  if r ->> 'han_giao' is null then raise exception 'LSX % chưa có hạn giao: nhập hạn giao trước khi lưu', x.code; end if;
  if not exists (select 1 from jsonb_array_elements(r -> 'gd') z where (z ->> 'ngay')::int > 0) then raise exception 'Kế hoạch chưa có giai đoạn nào'; end if;
  insert into public.kh_lsx as t (lsx_code, han_giao, han_tu, gap, du_phong, tu, ghi_chu, updated_at, updated_by, updated_name, cach)
  values (x.code, (r ->> 'han_giao')::date, r ->> 'han_tu', (r ->> 'gap')::int, (r ->> 'du_phong')::int, coalesce(r ->> 'tu', ''),
          left(public.v8_trim(p ->> 'ghi_chu'), 500), now(), auth.uid(), public.cfg_me(), r ->> 'cach')
  on conflict (lsx_code) do update set han_giao = excluded.han_giao, han_tu = excluded.han_tu, gap = excluded.gap, du_phong = excluded.du_phong,
      tu = excluded.tu, cach = excluded.cach, ghi_chu = excluded.ghi_chu, updated_at = now(), updated_by = excluded.updated_by, updated_name = excluded.updated_name;
  delete from public.kh_lsx_gd where lsx_code = x.code;
  insert into public.kh_lsx_gd (lsx_code, gd, ngay, bd, kt, khong_can, ly_do, bd_tay, kt_tay)
  select x.code, (z ->> 'gd')::int, (z ->> 'ngay')::int, (z ->> 'bd')::date, (z ->> 'kt')::date, (z ->> 'khong_can')::boolean, z ->> 'ly_do',
         case when z ->> 'nguon' = 'DA_QUA' then (z ->> 'bd')::date end, case when z ->> 'nguon' = 'DA_QUA' then (z ->> 'kt')::date end
    from jsonb_array_elements(r -> 'gd') z;
  perform public.lsx_log_add(x.code, 'KH_SO_BO', 'Lưu kế hoạch sơ bộ: hạn giao ' || to_char((r ->> 'han_giao')::date, 'DD/MM/YYYY')
    || ', xếp ' || case when r ->> 'cach' = 'SOM' then 'sớm nhất' else 'muộn nhất' end
    || coalesce(', xong dự kiến ' || to_char((r ->> 'kt')::date, 'DD/MM/YYYY'), ''));
  return public.kh_so_bo(x.code);
end $$;

revoke all on function public.kh_so_ngay(date, date), public.kh_tien_do(text),
  public.kh_xep(date, jsonb, int, int, text, date, jsonb) from public, anon, authenticated;
  $m0062$;
begin
  execute b;
  insert into public.app_migrations (version, name) values (v, nm) on conflict do nothing;
end
$mig$;
notify pgrst, 'reload schema';
