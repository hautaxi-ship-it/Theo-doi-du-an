-- =====================================================================
-- 0064 · Mốc 5B phần 4: ĐỀ XUẤT KẾ HOẠCH TỪ BOM (đặc tả D.2)
--  - items.dt_son (m²), items.m_han (mét đường hàn) lấy từ file BOM
--  - kh_nang_suat: năng suất / số ngày tối thiểu theo nhà máy, giai đoạn, đơn vị
--  - Số ngày sản xuất = max(tối thiểu, khối lượng / năng suất); Hàn theo mét (thiếu thì cụm), Bề mặt theo m² (thiếu thì lượt)
--  - Tránh xếp vượt năng lực (theo các kế hoạch đã lưu) khi còn chỗ trước hạn; chờ vật tư; ngày sửa tay được giữ
-- =====================================================================
do $mig$
declare v text := '0064'; nm_ text := 'de_xuat_bom'; d text;
  b text := $m0064$
alter table public.items add column if not exists dt_son numeric;
alter table public.items add column if not exists m_han numeric;
alter table public.kh_lsx add column if not exists bom_ver int;
alter table public.kh_lsx add column if not exists so_bo jsonb;
alter table public.kh_lsx drop constraint if exists kh_lsx_trang_thai_check;
alter table public.kh_lsx add constraint kh_lsx_trang_thai_check check (trang_thai in ('SO_BO', 'DE_XUAT'));
alter table public.kh_lsx_gd add column if not exists tai numeric;          -- phần năng lực mỗi ngày (1 = trọn năng lực)

create table if not exists public.kh_nang_suat (
  plant text not null default '*', gd int not null references public.kh_gd (id),
  dv text not null check (dv in ('LUOT', 'CUM', 'MET', 'M2', 'SP')),
  nang_suat numeric not null check (nang_suat > 0),       -- khối lượng / ngày
  toi_thieu int not null default 1 check (toi_thieu between 1 and 120),
  updated_at timestamptz, updated_name text,
  primary key (plant, gd, dv));
alter table public.kh_nang_suat enable row level security;
revoke all on public.kh_nang_suat from anon, authenticated;
insert into public.kh_nang_suat (plant, gd, dv, nang_suat, toi_thieu) values
  ('*', 5, 'LUOT', 400, 2), ('*', 6, 'LUOT', 300, 1), ('*', 7, 'LUOT', 60, 2), ('NMK', 7, 'LUOT', 15, 5),
  ('*', 8, 'CUM', 40, 2), ('*', 8, 'MET', 200, 2), ('*', 9, 'LUOT', 300, 2), ('*', 9, 'M2', 400, 2),
  ('*', 10, 'SP', 1000000, 15), ('*', 11, 'SP', 5, 2), ('*', 12, 'SP', 20, 1), ('*', 13, 'SP', 1000000, 1)
on conflict do nothing;

-- vật tư cần theo BOM so với tồn kho nhập tay
create or replace function public.kh_vat_tu(p_code text) returns table (thieu boolean, ngay_ve date)
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(s.ton, 0) < coalesce(g.kg, 0), s.ngay_ve
    from (select t.material as vat_lieu,
                 concat_ws(' · ', nullif(t.shape, ''), 'Ø' || nullif(t.dn, ''), 'DT ' || nullif(t.dt, ''), 'dày ' || nullif(t.dim_t, '')) as quy_cach, sum(t.kl_dh) as kg
            from public.items t
           where t.lsx = p_code and t.cancel_at is null and coalesce(t.material, '') <> ''
             and not exists (select 1 from public.items c where c.parent_id = t.id and c.cancel_at is null)
           group by 1, 2) g
    join public.vt_ton s on s.lsx = p_code and s.vat_lieu = g.vat_lieu and s.quy_cach = g.quy_cach
$$;

-- khối lượng và số ngày từng giai đoạn sản xuất, kèm từng công đoạn
create or replace function public.kh_khoi_luong(p_code text) returns jsonb
language sql stable security definer set search_path = public, pg_temp set jit = off as $$
  with x as (select * from public.lsx_plan where code = p_code),
  sp as (select coalesce(nullif((select qty from x), 0), (select sum(k.qty) from public.lsx_po_line k where k.lsx_code = p_code), 1) as n),
  b as materialized (
    select s.gd, s.stage, s.item_id, s.req, coalesce(s.kl, 0) as kg, i.m_han, i.dt_son
      from public.sx_buoc(array[p_code]) s join public.items i on i.id = s.item_id where s.gd between 5 and 13),
  -- mỗi chi tiết tính một lần cho một giai đoạn (cụm, mét hàn, m²)
  ct as (select distinct on (b.gd, b.item_id) b.gd, b.item_id, b.req, b.m_han, b.dt_son from b order by b.gd, b.item_id),
  g as (select c.gd, count(*) as n, count(*) filter (where c.m_han > 0) as co_han, count(*) filter (where c.dt_son > 0) as co_son,
               sum(c.req) as cum, sum(c.m_han) as met, sum(c.dt_son) as m2 from ct c group by c.gd),
  l as (select b.gd, sum(b.req) as luot, sum(b.kg) as kg from b group by b.gd),
  co as (
    select l.gd from l
    union select 12 union select 13
    union select 10 from public.bom_pb p where p.lsx = p_code and p.n_mua > 0),
  dv as (
    select co.gd,
           case when co.gd in (10, 11, 12, 13) then 'SP'
                when co.gd = 8 then case when g.co_han = g.n then 'MET' else 'CUM' end
                when co.gd = 9 then case when g.co_son = g.n then 'M2' else 'LUOT' end
                else 'LUOT' end as dv,
           g.n, g.co_han, g.co_son, g.cum, g.met, g.m2, l.luot, l.kg
      from co left join g on g.gd = co.gd left join l on l.gd = co.gd
     where (select kind from x) <> 'F' or l.gd is not null),
  t as (
    select dv.*, case dv.dv when 'SP' then (select n from sp) when 'MET' then dv.met when 'CUM' then dv.cum when 'M2' then dv.m2 else dv.luot end as sl,
           ns.nang_suat, ns.toi_thieu,
           case when dv.gd = 9 and exists (select 1 from b join public.bom_cd c on c.stage = b.stage and c.cot = 'FK' where b.gd = 9) then 7 else 0 end as them
      from dv cross join lateral (select z.nang_suat, z.toi_thieu from public.kh_nang_suat z
              where z.gd = dv.gd and z.dv = dv.dv and z.plant in ((select plant from x), '*') order by (z.plant = '*') limit 1) ns),
  cd as (
    select t.gd, jsonb_agg(jsonb_build_object('stage', y.stage, 'sl', round(y.sl, 2), 'luot', y.luot, 'kg', round(y.kg, 1),
             'ngay', greatest(ceil(y.sl / t.nang_suat), 1)) order by y.stage) as j
      from t join lateral (
        select z.stage, sum(z.req) as luot, sum(z.kg) as kg,
               case t.dv when 'MET' then sum(z.m_han) when 'M2' then sum(z.dt_son) else sum(z.req) end as sl
          from b z where z.gd = t.gd group by z.stage) y on true
     group by t.gd)
  select coalesce(jsonb_object_agg(t.gd::text, jsonb_build_object(
           'dv', t.dv, 'sl', round(t.sl, 2), 'luot', t.luot, 'kg', round(t.kg, 1),
           'ngay', greatest(t.toi_thieu, ceil(t.sl / t.nang_suat)::int) + t.them,
           'can', case when t.gd in (10, 13) then null else round(t.sl / t.nang_suat, 3) end,
           'ns', t.nang_suat, 'toi_thieu', t.toi_thieu, 'them', t.them,
           'thieu', case when t.gd = 8 and t.dv = 'CUM' then t.n - t.co_han when t.gd = 9 and t.dv = 'LUOT' then t.n - t.co_son else 0 end,
           'cd', coalesce(cd.j, '[]'::jsonb))), '{}'::jsonb)
    from t left join cd on cd.gd = t.gd
$$;

-- tải cao nhất (phần năng lực) của các LSX khác ở một giai đoạn trong khoảng ngày
create or replace function public.kh_tai_max(p_nm text, p_gd int, a date, b date, p_code text) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  with o as (select g.bd, g.kt, g.tai from public.kh_lsx_gd g join public.lsx_plan x on x.code = g.lsx_code
              where g.gd = p_gd and g.tai > 0 and g.bd <= b and g.kt >= a and x.plant = p_nm and x.code <> p_code and x.status not in ('HUY', 'HOAN_THANH'))
  select coalesce(max(t.s), 0) from (
    select sum(o.tai) as s from generate_series(a, b, interval '1 day') z join o on z::date between o.bd and o.kt group by z) t
$$;

drop function if exists public.kh_xep(date, jsonb, int, int, text, date, jsonb);
create or replace function public.kh_xep(p_han date, p_ngay jsonb, p_gap int, p_du_phong int, p_cach text, p_td date, p_khoa jsonb,
                                         p_san jsonb default '{}', p_tai jsonb default null, p_nm text default null, p_code text default null)
returns table (gd int, ngay int, bd date, kt date, tai numeric)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare n int[] := array(select greatest(coalesce((p_ngay ->> g::text)::int, 0), 0) from generate_series(1, 13) g order by g);
        s date[] := array_fill(null::date, array[13]); e date[] := array_fill(null::date, array[13]);
        moc date[] := array_fill(null::date, array[13]); pt numeric[] := array_fill(null::numeric, array[13]);
        len int[] := array_fill(0, array[13]); cung boolean[] := array_fill(false, array[13]);
        i int; c record; som date; bdau date; kthuc date; k int; st text; chua jsonb; rieng numeric; t date;
begin
  if p_han is not null then
    chua := p_ngay || (select coalesce(jsonb_object_agg(z.key, 0), '{}') from jsonb_each(p_khoa) z);
    for c in select * from public.kh_lui(p_han, chua, p_gap, p_du_phong) loop moc[c.gd] := c.bd; end loop;
  end if;
  for i in 1 .. 13 loop
    st := p_khoa -> i::text ->> 'st';
    if st = 'XONG' then continue; end if;                                   -- đã xong: không ràng buộc bước sau
    if st = 'CHAY' then e[i] := (p_khoa -> i::text ->> 'kt')::date; len[i] := greatest(n[i], 1); continue; end if;
    if st = 'TAY' then
      s[i] := (p_khoa -> i::text ->> 'bd')::date; e[i] := (p_khoa -> i::text ->> 'kt')::date; len[i] := greatest(n[i], 1);
      continue;
    end if;
    som := greatest(p_td, (p_san -> i::text ->> 'bd')::date); kthuc := (p_san -> i::text ->> 'kt')::date;
    for c in select v.truoc as p, v.h from (values (2, 1, true), (3, 2, true), (4, 3, true), (5, 4, true), (6, 5, false), (7, 5, false),
                 (8, 6, false), (8, 7, false), (9, 8, false), (10, 2, true), (11, 9, false), (11, 10, true), (12, 11, false), (13, 12, true)) v(sau, truoc, h)
              where v.sau = i loop
      if e[c.p] is null then continue; end if;
      if n[i] = 0 then                                                       -- giai đoạn bỏ qua: chuyển tiếp ràng buộc
        if e[i] is null or e[c.p] > e[i] then e[i] := e[c.p]; len[i] := len[c.p]; cung[i] := c.h or cung[c.p]; end if;
      else
        k := case when c.h or cung[c.p] then 0 else p_gap * least(n[i], len[c.p]) / 100 end;
        som := greatest(som, public.kh_ngay(e[c.p], 1 - k));
        kthuc := greatest(kthuc, public.kh_ngay(e[c.p], 1));
      end if;
    end loop;
    if n[i] = 0 then continue; end if;
    bdau := case when p_cach = 'MUON' then greatest(som, moc[i]) else som end;
    rieng := (p_tai ->> i::text)::numeric;
    if rieng > 0 then
      pt[i] := rieng + public.kh_tai_max(p_nm, i, bdau, greatest(public.kh_ngay(bdau, n[i] - 1), kthuc), p_code);
      t := bdau;
      -- quá tải thì tìm chỗ trống: sớm nhất dời muộn lại (không quá mốc kịp hạn), muộn nhất dời sớm lên
      while pt[i] > 1.001 and (case when p_cach = 'MUON' then t > som else t < moc[i] end) loop
        t := public.kh_ngay(t, case when p_cach = 'MUON' then -1 else 1 end);
        if rieng + public.kh_tai_max(p_nm, i, t, greatest(public.kh_ngay(t, n[i] - 1), kthuc), p_code) <= 1.001 then
          bdau := t; pt[i] := rieng + public.kh_tai_max(p_nm, i, t, greatest(public.kh_ngay(t, n[i] - 1), kthuc), p_code);
        end if;
      end loop;
    end if;
    s[i] := bdau; e[i] := greatest(public.kh_ngay(bdau, n[i] - 1), kthuc); len[i] := n[i];
  end loop;
  return query select g, n[g], s[g], e[g], round(pt[g], 3) from generate_series(1, 13) g where s[g] is not null order by g;
end $$;

-- đọc / tính thử kế hoạch sơ bộ. p null = kế hoạch đã lưu (chưa có thì theo mẫu)
create or replace function public.kh_so_bo(p_code text, p jsonb default null) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp set jit = off as $$
declare x public.lsx_plan; k public.kh_lsx; td date := public.v8_today(); m record; h record;
        sn jsonb; kc jsonb; han date; han_tu text; gap int; dp int; tu text; rows_ jsonb; bd_min date; kt_max date; du int; du_som int;
        cach text; tdn date; tdo jsonb; khoa jsonb := '{}'; tay jsonb; co_sx boolean;
        che_do text; kl jsonb := '{}'; san jsonb := '{}'; own jsonb; vt record; bom record;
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

  che_do := coalesce(p ->> 'che_do', k.trang_thai, 'SO_BO');
  if che_do not in ('SO_BO', 'DE_XUAT') then raise exception 'Loại kế hoạch không hợp lệ'; end if;
  if exists (select 1 from public.items i where i.lsx = x.code and i.cancel_at is null) then kl := public.kh_khoi_luong(x.code);
  elsif che_do = 'DE_XUAT' then raise exception 'LSX % chưa có chi tiết: import BOM trước khi đề xuất', x.code; end if;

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
  -- đề xuất: chuẩn bị theo mẫu, sản xuất theo khối lượng BOM ÷ năng suất
  if che_do = 'DE_XUAT' then
    select coalesce(jsonb_object_agg(g::text, case when g <= 4 then coalesce((mc ->> g::text)::int, 0) else coalesce((kl -> g::text ->> 'ngay')::int, 0) end), '{}')
      into sn from generate_series(1, 13) g;
    tu := 'Đề xuất từ BOM';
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
  if exists (select 1 from jsonb_each(tay) z where khoa -> z.key ->> 'nguon' = 'DA_QUA'
              and ((z.value ->> 'bd')::date > td or (z.value ->> 'kt')::date > td)) then raise exception 'Ngày thực tế nhập tay không được sau hôm nay'; end if;
  if exists (select 1 from jsonb_each(tay) z where (z.value ->> 'bd')::date > (z.value ->> 'kt')::date) then raise exception 'Ngày bắt đầu không được sau ngày kết thúc'; end if;
  -- ngày người lập sửa tay của giai đoạn chưa làm: giữ nguyên, bước sau xếp theo
  khoa := khoa || (select coalesce(jsonb_object_agg(z.key, jsonb_build_object('st', 'TAY', 'nguon', 'KH', 'bd', z.value ->> 'bd', 'kt', z.value ->> 'kt')), '{}')
                     from jsonb_each(tay) z where not (khoa ? z.key) and not (kc ? z.key) and z.value ->> 'bd' is not null and z.value ->> 'kt' is not null);
  -- tỷ lệ năng lực mỗi ngày mà LSX này chiếm ở từng giai đoạn
  select coalesce(jsonb_object_agg(z.key, round((z.value ->> 'can')::numeric / greatest((sn ->> z.key)::int, 1), 3)), '{}') into own
    from jsonb_each(kl) z where (z.value ->> 'can') is not null and coalesce((sn ->> z.key)::int, 0) > 0;
  -- chờ vật tư: Nesting xong sau ngày vật tư về
  select max(v.ngay_ve) filter (where v.thieu and v.ngay_ve >= td) as ve, count(*) filter (where v.thieu and v.ngay_ve is null)::int as chua_ngay,
         count(*) filter (where v.thieu)::int as thieu into vt from public.kh_vat_tu(x.code) v;
  if che_do = 'DE_XUAT' and vt.ve is not null then
    san := jsonb_build_object('3', jsonb_build_object('kt', public.kh_ngay(vt.ve, 1)), '5', jsonb_build_object('bd', public.kh_ngay(vt.ve, 2)));
  end if;

  if han is null and cach = 'MUON' then
    rows_ := '[]';
  else
    with y as (select * from public.kh_xep(han, sn, gap, dp, cach, tdn, khoa, san, case when che_do = 'DE_XUAT' then own end, x.plant, x.code)),
    v as (select g.id, g.ten, g.chuan_bi, khoa -> g.id::text as k,
                 case when khoa -> g.id::text ->> 'nguon' = 'DA_QUA' then (tay -> g.id::text ->> 'bd')::date
                      when khoa ? g.id::text then (khoa -> g.id::text ->> 'bd')::date else y.bd end as bd,
                 case when khoa -> g.id::text ->> 'nguon' = 'DA_QUA' then (tay -> g.id::text ->> 'kt')::date
                      when khoa ? g.id::text then (khoa -> g.id::text ->> 'kt')::date else y.kt end as kt
            , y.tai as pt
            from public.kh_gd g left join y on y.gd = g.id)
    select min(v.bd) filter (where coalesce(v.k ->> 'nguon', 'KH') = 'KH'), max(v.kt) filter (where coalesce(v.k ->> 'nguon', 'KH') = 'KH' or v.k ->> 'st' = 'CHAY'),
           jsonb_agg(jsonb_build_object('gd', v.id, 'ten', v.ten, 'chuan_bi', v.chuan_bi,
             'ngay', coalesce((sn ->> v.id::text)::int, 0), 'bd', v.bd, 'kt', v.kt,
             'nguon', coalesce(v.k ->> 'nguon', 'KH'), 'theo', v.k ->> 'theo',
             -- không áp dụng: không có chi tiết / bước làm lại, chưa có tiến độ, không ai nhập gì
             'an', not (khoa ? v.id::text or kc ? v.id::text or coalesce((mc ->> v.id::text)::int, 0) > 0 or coalesce((sn ->> v.id::text)::int, 0) > 0), 'dang_lam', coalesce(v.k ->> 'st' = 'CHAY', false), 'tay', coalesce(v.k ->> 'st' = 'TAY', false),
             'kl', kl -> v.id::text, 'pt', v.pt, 'qua_tai', coalesce(v.pt > 1.001, false), 'rieng', own -> v.id::text, 'pct', v.k -> 'pct',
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
      du_som := public.kh_so_ngay((select max(y.kt) from public.kh_xep(han, sn, gap, dp, 'SOM', tdn, khoa, san, case when che_do = 'DE_XUAT' then own end, x.plant, x.code) y), han);
    end if;
  end if;

  -- khoảng lịch đi qua tháng có Tết mà chưa nhập ngày nghỉ Tết
  select coalesce(jsonb_agg(t.nam order by t.nam), '[]') into thieu_tet from public.lich_tet() t
   where date_trunc('month', t.d) <= date_trunc('month', greatest(kt_max, han, td)) and date_trunc('month', t.d) >= date_trunc('month', least(bd_min, td))
     and not exists (select 1 from public.ngay_nghi n where n.nhom = 'TET' and n.loai = 'NGHI' and n.nm in (x.plant, '*') and extract(year from n.d) = t.nam);

  select b.ver, b.imported_at, b.imported_name, b.n_chi_tiet, b.n_mua, b.file_name, b.diff into bom from public.bom_pb b where b.lsx = x.code order by b.imported_at desc, b.id desc limit 1;

  return jsonb_build_object(
    'code', x.code, 'kind', x.kind, 'plant', x.plant, 'line', x.line, 'gom', x.gom, 'qty', x.qty, 'order_name', x.order_name,
    'uu_tien', x.kind = 'F',
    'trang_thai', case when k.lsx_code is null then 'CHUA_CO' else k.trang_thai end,
    'da_luu', k.lsx_code is not null, 'luu_luc', k.updated_at, 'luu_boi', k.updated_name, 'ghi_chu', coalesce(k.ghi_chu, ''),
    'han_giao', han, 'han_tu', han_tu, 'han_tinh', h.han, 'han_tinh_tu', h.tu,
    'gap', gap, 'du_phong', dp, 'tu', tu, 'gd', coalesce(rows_, '[]'), 'bd', bd_min, 'kt', kt_max, 'cach', cach, 'du', du, 'du_som', du_som, 'che_do', che_do, 'co_bom', kl <> '{}'::jsonb,
    'bom', case when bom.ver is not null then jsonb_build_object('ver', bom.ver, 'at', bom.imported_at, 'by', bom.imported_name, 'n', bom.n_chi_tiet, 'n_mua', bom.n_mua, 'file', bom.file_name, 'diff', bom.diff) end,
    'bom_ver_kh', k.bom_ver, 'so_bo', k.so_bo,
    'tom_tat', jsonb_build_object('chi_tiet', (select count(*) from public.items i where i.lsx = x.code and i.cancel_at is null),
       'kg', (select round(sum(i.kl_dh), 1) from public.items i where i.lsx = x.code and i.cancel_at is null),
       'chua_gd', (select count(*) from public.sx_buoc(array[x.code]) b where b.gd is null)),
    'vat_tu', jsonb_build_object('thieu', vt.thieu, 'chua_ngay', vt.chua_ngay, 've', vt.ve), 'thieu_tet', case when xong then '[]'::jsonb else thieu_tet end, 'thieu', greatest(coalesce(-du, 0), 0), 'today', td, 'tt', g_.tt, 'pct', g_.pct,
    'duoc_sua', public.can_do('kh.lap') and not xong,
    'tuong_tu', coalesce((select jsonb_agg(jsonb_build_object('code', z.code, 'order_name', z.order_name) order by z.code desc) from (
        select y.code, y.order_name from public.lsx_plan y
         where y.line = x.line and y.code <> x.code and y.status <> 'HUY' and public.nm_ok(y.plant)
           and (y.status = 'HOAN_THANH' or coalesce((select s.pct from public.lsx_summary s where s.lsx = y.code), 0) >= 100)
         order by y.code desc limit 20) z), '[]'));
end $$;

create or replace function public.kh_so_bo_luu(p_code text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare x public.lsx_plan; r jsonb; cu public.kh_lsx; sb jsonb;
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
  select * into cu from public.kh_lsx where lsx_code = x.code;
  r := public.kh_so_bo(x.code, p - 'chep');
  -- giữ bản sơ bộ để so sánh khi lưu đề xuất lần đầu
  if r ->> 'che_do' = 'DE_XUAT' then
    sb := coalesce(cu.so_bo, public.kh_so_bo(x.code, '{"che_do":"SO_BO"}') -> 'gd');
  end if;
  if r ->> 'han_giao' is null then raise exception 'LSX % chưa có hạn giao: nhập hạn giao trước khi lưu', x.code; end if;
  if not exists (select 1 from jsonb_array_elements(r -> 'gd') z where (z ->> 'ngay')::int > 0) then raise exception 'Kế hoạch chưa có giai đoạn nào'; end if;
  insert into public.kh_lsx as t (lsx_code, han_giao, han_tu, gap, du_phong, tu, ghi_chu, updated_at, updated_by, updated_name, cach, trang_thai, bom_ver, so_bo)
  values (x.code, (r ->> 'han_giao')::date, r ->> 'han_tu', (r ->> 'gap')::int, (r ->> 'du_phong')::int, coalesce(r ->> 'tu', ''),
          left(public.v8_trim(p ->> 'ghi_chu'), 500), now(), auth.uid(), public.cfg_me(), r ->> 'cach', r ->> 'che_do', (r -> 'bom' ->> 'ver')::int, sb)
  on conflict (lsx_code) do update set han_giao = excluded.han_giao, han_tu = excluded.han_tu, gap = excluded.gap, du_phong = excluded.du_phong,
      tu = excluded.tu, cach = excluded.cach, trang_thai = excluded.trang_thai, bom_ver = excluded.bom_ver, so_bo = excluded.so_bo, ghi_chu = excluded.ghi_chu, updated_at = now(), updated_by = excluded.updated_by, updated_name = excluded.updated_name;
  delete from public.kh_lsx_gd where lsx_code = x.code;
  insert into public.kh_lsx_gd (lsx_code, gd, ngay, bd, kt, khong_can, ly_do, bd_tay, kt_tay, tai)
  select x.code, (z ->> 'gd')::int, (z ->> 'ngay')::int, (z ->> 'bd')::date, (z ->> 'kt')::date, (z ->> 'khong_can')::boolean, z ->> 'ly_do',
         case when z ->> 'nguon' = 'DA_QUA' or (z ->> 'tay')::boolean then (z ->> 'bd')::date end,
         case when z ->> 'nguon' = 'DA_QUA' or (z ->> 'tay')::boolean then (z ->> 'kt')::date end,
         case when z ->> 'nguon' = 'KH' then (z ->> 'rieng')::numeric end
    from jsonb_array_elements(r -> 'gd') z;
  perform public.lsx_log_add(x.code, 'KH_SO_BO', case when r ->> 'che_do' = 'DE_XUAT' then 'Lưu kế hoạch đề xuất từ BOM' else 'Lưu kế hoạch sơ bộ' end || ': hạn giao ' || to_char((r ->> 'han_giao')::date, 'DD/MM/YYYY')
    || coalesce(', xong dự kiến ' || to_char((r ->> 'kt')::date, 'DD/MM/YYYY'), ''));
  return public.kh_so_bo(x.code);
end $$;

-- năng suất (trang Mẫu kế hoạch giai đoạn)
create or replace function public.kh_ns_ds() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('kh.xem');
  return jsonb_build_object('duoc_sua', public.can_do('danhmuc.thoi_gian_chuan'),
    'rows', (select jsonb_agg(jsonb_build_object('plant', z.plant, 'gd', z.gd, 'ten', g.ten, 'dv', z.dv, 'nang_suat', z.nang_suat, 'toi_thieu', z.toi_thieu)
                              order by z.gd, z.dv, (z.plant <> '*'), z.plant)
               from public.kh_nang_suat z join public.kh_gd g on g.id = z.gd where z.gd not in (10, 13) or z.plant = '*'));
end $$;
create or replace function public.kh_ns_luu(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare m text := coalesce(nullif(p ->> 'plant', ''), '*');
begin
  perform public.lsx_need('danhmuc.thoi_gian_chuan');
  if m not in ('*', 'THCK', 'TBCD', 'NMK') then raise exception 'Nhà máy không hợp lệ'; end if;
  if coalesce((p ->> 'nang_suat')::numeric, 0) <= 0 then raise exception 'Năng suất phải lớn hơn 0'; end if;
  insert into public.kh_nang_suat (plant, gd, dv, nang_suat, toi_thieu, updated_at, updated_name)
  values (m, (p ->> 'gd')::int, p ->> 'dv', (p ->> 'nang_suat')::numeric, coalesce((p ->> 'toi_thieu')::int, 1), now(), public.cfg_me())
  on conflict (plant, gd, dv) do update set nang_suat = excluded.nang_suat, toi_thieu = excluded.toi_thieu, updated_at = now(), updated_name = excluded.updated_name;
  return public.kh_ns_ds();
end $$;

revoke all on function public.kh_vat_tu(text), public.kh_khoi_luong(text), public.kh_tai_max(text, int, date, date, text),
  public.kh_xep(date, jsonb, int, int, text, date, jsonb, jsonb, jsonb, text, text) from public, anon, authenticated;
revoke all on function public.kh_ns_ds(), public.kh_ns_luu(jsonb) from public, anon;
grant execute on function public.kh_ns_ds(), public.kh_ns_luu(jsonb) to authenticated;
  $m0064$;
begin
  execute b;

  -- import BOM ghi thêm diện tích sơn (hoặc ED) và mét đường hàn của từng chi tiết, theo SL của lệnh
  d := pg_get_functiondef('public.bom_nhap(jsonb, jsonb, jsonb, text)'::regprocedure);
  if position('m_han' in d) = 0 then
    if position('kl_dh = case when' in d) = 0 then raise exception 'bom_nhap không còn dòng mong đợi'; end if;
    execute replace(d, 'kl_dh = case when',
      'dt_son = case when coalesce(nullif(s2.z ->> ''paint_area'', ''''), s2.z ->> ''ed_area'') ~ ''^\d{1,9}([.,]\d+)?$'' and n.qf > 0 then round(replace(coalesce(nullif(s2.z ->> ''paint_area'', ''''), s2.z ->> ''ed_area''), '','', ''.'')::numeric * n.qty / n.qf, 3) end,' || chr(10) ||
      '             m_han = case when s2.z ->> ''weld_len'' ~ ''^\d{1,9}([.,]\d+)?$'' and n.qf > 0 then round(replace(s2.z ->> ''weld_len'', '','', ''.'')::numeric * n.qty / n.qf, 3) end,' || chr(10) ||
      '             kl_dh = case when');
  end if;

  insert into public.app_migrations (version, name) values (v, nm_) on conflict do nothing;
end
$mig$;
notify pgrst, 'reload schema';
