-- =====================================================================
-- 0061 · Mốc 5B phần 3: KẾ HOẠCH SƠ BỘ theo giai đoạn (chưa cần BOM)
--  - Mẫu số ngày theo dòng sản phẩm (kh_mau, dòng “*” là mặc định), danh sách ngày nghỉ (ngay_nghi)
--  - Lùi lịch từ hạn giao (kh_lui): chuẩn bị 1→2→3→4→5 nối cứng; sản xuất gối đầu; Định hình và Cắt gọt song song;
--    mua ngoài về trước Lắp ráp; bỏ Chủ nhật và ngày nghỉ
--  - Kế hoạch sơ bộ của LSX (kh_lsx, kh_lsx_gd), chép thời gian từ LSX đã hoàn thành, cân tải sơ bộ
--  - Quyền kh.xem, kh.lap
-- =====================================================================
do $mig$
declare v text := '0061'; nm text := 'kh_so_bo'; old record; ck text;
  b text := $m0061$
create table if not exists public.ngay_nghi (d date primary key, ten text not null default '');
create table if not exists public.kh_mau (
  line text primary key,                       -- mã dòng sản phẩm; '*' = mẫu mặc định
  ngay jsonb not null,                         -- {"1": số ngày, …, "13": số ngày}
  gap int not null default 30 check (gap between 0 and 90),        -- % gối đầu
  du_phong int not null default 2 check (du_phong between 0 and 30),
  updated_at timestamptz, updated_name text);
create table if not exists public.kh_lsx (
  lsx_code text primary key references public.lsx_plan (code) on delete cascade,
  trang_thai text not null default 'SO_BO' check (trang_thai in ('SO_BO')),
  han_giao date not null,
  han_tu text not null default '',             -- hạn lấy từ đâu (hoặc “Người lập nhập”)
  gap int not null, du_phong int not null,
  tu text not null default '',                 -- chép từ mẫu / LSX nào
  ghi_chu text not null default '',
  updated_at timestamptz not null default now(), updated_by uuid, updated_name text);
create table if not exists public.kh_lsx_gd (
  lsx_code text not null references public.kh_lsx (lsx_code) on delete cascade,
  gd int not null references public.kh_gd (id),
  ngay int not null default 0 check (ngay between 0 and 365),
  bd date, kt date,
  khong_can boolean not null default false,
  ly_do text not null default '',
  primary key (lsx_code, gd));
create index if not exists kh_lsx_gd_gd_idx on public.kh_lsx_gd (gd, bd, kt);
alter table public.ngay_nghi enable row level security;
alter table public.kh_mau enable row level security;
alter table public.kh_lsx enable row level security;
alter table public.kh_lsx_gd enable row level security;
revoke all on public.ngay_nghi, public.kh_mau, public.kh_lsx, public.kh_lsx_gd from anon, authenticated;

-- mặc định: chuẩn bị theo đặc tả D.1; sản xuất lấy thời gian tối thiểu của D.2 (mua hàng 15 ngày)
insert into public.kh_mau (line, ngay) values ('*', '{"1":4,"2":1,"3":2,"4":1,"5":2,"6":1,"7":2,"8":2,"9":2,"10":15,"11":2,"12":1,"13":1}')
on conflict (line) do nothing;

-- ngày làm việc: bỏ Chủ nhật và ngày nghỉ
create or replace function public.kh_nghi(p date) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select extract(isodow from p) = 7 or exists (select 1 from public.ngay_nghi n where n.d = p)
$$;
create or replace function public.kh_truoc(p date) returns date          -- ngày làm việc gần nhất, không sau p
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare d date := p; begin while public.kh_nghi(d) loop d := d - 1; end loop; return d; end $$;
create or replace function public.kh_ngay(p date, p_n int) returns date  -- dịch p_n ngày làm việc
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare d date := p; n int := abs(p_n); b int := case when p_n < 0 then -1 else 1 end;
begin
  while n > 0 loop d := d + b; if not public.kh_nghi(d) then n := n - 1; end if; end loop;
  return d;
end $$;

-- lùi lịch từ hạn giao; chỉ trả giai đoạn có số ngày > 0
create or replace function public.kh_lui(p_han date, p_ngay jsonb, p_gap int, p_du_phong int)
returns table (gd int, ngay int, bd date, kt date)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare n int[] := array(select greatest(coalesce((p_ngay ->> g::text)::int, 0), 0) from generate_series(1, 13) g order by g);
        s date[] := array_fill(null::date, array[13]); e date[] := array_fill(null::date, array[13]);
        lim date; s12 date; e12 date; s11 date; e11 date; s9 date; e9 date; s8 date; e8 date; s6 date; e6 date; s5 date; e5 date; sx date;
        i int; sau date; sau_kt date; sn int := 0; n67 int := 0;  -- sn: số ngày của bước sau

begin
  -- giao hàng kết thúc đúng hạn giao; các bước sản xuất kết thúc trước hạn nội bộ (hạn giao − dự phòng) và trước ngày giao
  lim := public.kh_truoc(public.kh_ngay(p_han, -p_du_phong));
  if n[13] > 0 then
    e[13] := public.kh_truoc(p_han); s[13] := public.kh_ngay(e[13], 1 - n[13]);
    lim := least(lim, public.kh_ngay(s[13], -1));
  end if;
  -- “bước sau”: sau = ngày bắt đầu, sau_kt = ngày kết thúc; giai đoạn bỏ qua thì chuyển tiếp
  sau := public.kh_ngay(lim, 1); sau_kt := lim;
  if n[12] > 0 then e[12] := lim; s[12] := public.kh_ngay(e[12], 1 - n[12]); sau := s[12]; sau_kt := e[12]; sn := n[12]; end if;
  s12 := sau; e12 := sau_kt;
  if n[11] > 0 then
    e[11] := least(public.kh_ngay(sau, (p_gap * least(n[11], sn) / 100) - 1), e12);
    s[11] := public.kh_ngay(e[11], 1 - n[11]); sau := s[11]; sau_kt := e[11]; sn := n[11];
  end if;
  s11 := sau; e11 := sau_kt;
  -- mua ngoài: về đủ trước Lắp ráp, không gối
  if n[10] > 0 then e[10] := public.kh_ngay(s11, -1); s[10] := public.kh_ngay(e[10], 1 - n[10]); end if;
  -- 9 → 11, 8 → 9
  foreach i in array array[9, 8] loop
    if n[i] > 0 then
      e[i] := least(public.kh_ngay(sau, (p_gap * least(n[i], sn) / 100) - 1), sau_kt);
      s[i] := public.kh_ngay(e[i], 1 - n[i]); sau := s[i]; sau_kt := e[i]; sn := n[i];
    end if;
  end loop;
  s8 := sau; e8 := sau_kt;
  -- Định hình và Cắt gọt song song, cùng trước Hàn
  sx := null;
  foreach i in array array[6, 7] loop
    if n[i] > 0 then
      e[i] := least(public.kh_ngay(s8, (p_gap * least(n[i], sn) / 100) - 1), e8);
      s[i] := public.kh_ngay(e[i], 1 - n[i]); sx := least(coalesce(sx, s[i]), s[i]); n67 := greatest(n67, n[i]);
    end if;
  end loop;
  if n67 > 0 then sn := n67; end if;
  if sx is not null then sau := sx; sau_kt := coalesce(greatest(e[6], e[7]), e8); else sau := s8; sau_kt := e8; end if;
  if n[5] > 0 then
    e[5] := least(public.kh_ngay(sau, (p_gap * least(n[5], sn) / 100) - 1), sau_kt);
    s[5] := public.kh_ngay(e[5], 1 - n[5]); sau := s[5];
  end if;
  -- chuẩn bị 4 → 3 → 2 → 1 nối cứng (xong mới làm); đặt mua (10) chỉ sau khi kiểm tra vật tư (2)
  foreach i in array array[4, 3, 2, 1] loop
    if i = 2 and n[10] > 0 then sau := least(sau, s[10]); end if;
    if n[i] > 0 then e[i] := public.kh_ngay(sau, -1); s[i] := public.kh_ngay(e[i], 1 - n[i]); sau := s[i]; end if;
  end loop;
  return query select g, n[g], s[g], e[g] from generate_series(1, 13) g where n[g] > 0 order by g;
end $$;

-- hạn giao dùng để lùi lịch, theo loại lệnh
create or replace function public.kh_han(x public.lsx_plan) returns table (han date, tu text)
language sql stable security definer set search_path = public, pg_temp as $$
  with ds as (
    select f.ngay_can as d, 'Ngày LSX gốc ' || f.origin_code || ' cần' as tu, 0 as uu from public.lsx_f f
     where f.lsx_code = x.code and x.kind = 'F' and f.ngay_can is not null
    union all
    select min(k.due), 'Hạn PO sớm nhất chưa giao đủ', 1 from public.lsx_po_line k join public.po_line l on l.id = k.line_id
     where k.lsx_code = x.code and x.kind <> 'F' and public.bb_done(l.id) < l.qty
    union all
    select min(c.ngay_dong), 'Ngày đóng cont', 1 from public.lsx_po_line k join public.chuyen_line cl on cl.po_line_id = k.line_id
      join public.chuyen c on c.id = cl.chuyen_id and c.status = 'DU_KIEN'
     where k.lsx_code = x.code and x.kind <> 'F'
    union all
    select x.due_date, 'Hạn hoàn thành của LSX', 2)
  select ds.d, ds.tu from ds where ds.d is not null
   order by (ds.uu = 0) desc, case when ds.uu = 2 then 1 else 0 end, ds.d limit 1
$$;

create or replace function public.kh_lsx_nap(p_code text) returns public.lsx_plan
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan;
begin
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code);
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy LSX %', p_code; end if;
  return x;
end $$;

-- số ngày đề xuất theo mẫu, ẩn giai đoạn không có chi tiết; lệnh F chỉ các giai đoạn của bước làm lại
create or replace function public.kh_mau_cua(x public.lsx_plan) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with m as (select ngay from public.kh_mau where line in (x.line, '*') order by (line = '*') limit 1),
  co as (select distinct public.sx_gd(t.stage) as gd from public.items i cross join lateral public.v8_steps(i.steps) t
          where i.lsx = x.code and i.cancel_at is null)
  select jsonb_object_agg(g::text, case
      when x.kind = 'F' then case when g in (select co.gd from co) then coalesce((m.ngay ->> g::text)::int, 1) else 0 end
      when g between 5 and 10 and exists (select 1 from co where co.gd is not null) and g not in (select co.gd from co where co.gd is not null) then 0
      else coalesce((m.ngay ->> g::text)::int, 0) end)
    from m cross join generate_series(1, 13) g
$$;

-- thời gian thực tế của một LSX đã hoàn thành: số ngày làm việc từ lần quét đầu đến lần quét cuối của mỗi giai đoạn sản xuất
create or replace function public.kh_thuc_te(p_code text) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with q as (
    select public.sx_gd(p.stage) as gd, min((p.created_at at time zone 'Asia/Ho_Chi_Minh')::date) as a,
           max((p.created_at at time zone 'Asia/Ho_Chi_Minh')::date) as b
      from public.progress p join public.items i on i.id = p.item_id
     where i.lsx = p_code and p.qty > 0 group by 1)
  select coalesce(jsonb_object_agg(q.gd::text,
           (select greatest(count(*), 1) from generate_series(q.a, q.b, interval '1 day') z where not public.kh_nghi(z::date))), '{}'::jsonb)
    from q where q.gd is not null
$$;

-- đọc / tính thử kế hoạch sơ bộ. p null = kế hoạch đã lưu (chưa có thì theo mẫu)
create or replace function public.kh_so_bo(p_code text, p jsonb default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare x public.lsx_plan; k public.kh_lsx; td date := public.v8_today(); m record; h record;
        sn jsonb; kc jsonb; han date; han_tu text; gap int; dp int; tu text; rows_ jsonb; bd_min date; kt_max date; tre int := 0;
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

  if han is null then
    rows_ := '[]';
  else
    with l as (select * from public.kh_lui(han, sn, gap, dp))
    select min(l.bd), max(l.kt),
           (select jsonb_agg(jsonb_build_object('gd', g.id, 'ten', g.ten, 'chuan_bi', g.chuan_bi,
                     'ngay', coalesce((sn ->> g.id::text)::int, 0), 'bd', y.bd, 'kt', y.kt,
                     'khong_can', kc ? g.id::text, 'ly_do', coalesce(kc ->> g.id::text, ''),
                     -- cân tải sơ bộ: số LSX khác của nhà máy cùng chạy giai đoạn này trong khoảng đó
                     'tai', case when not g.chuan_bi and y.bd is not null then (
                        select count(distinct o.code) from (
                          select d.lsx_code as code from public.kh_lsx_gd d where d.gd = g.id and d.bd <= y.kt and d.kt >= y.bd
                          union all
                          select s.lsx_code from public.lsx_lich s where s.start_date <= y.kt and s.end_date >= y.bd and public.sx_gd(s.stage) = g.id
                             and not exists (select 1 from public.kh_lsx z where z.lsx_code = s.lsx_code)) t
                          join public.lsx_plan o on o.code = t.code and o.code <> x.code and o.plant = x.plant and o.status not in ('HUY', 'HOAN_THANH')) end)
                     order by g.id)
              from public.kh_gd g left join (select * from public.kh_lui(han, sn, gap, dp)) y on y.gd = g.id)
      into bd_min, kt_max, rows_ from l;
    if bd_min < td and not xong then
      select count(*) into tre from generate_series(bd_min, td - 1, interval '1 day') z where not public.kh_nghi(z::date);
    end if;
  end if;

  return jsonb_build_object(
    'code', x.code, 'kind', x.kind, 'plant', x.plant, 'line', x.line, 'gom', x.gom, 'qty', x.qty, 'order_name', x.order_name,
    'uu_tien', x.kind = 'F',
    'trang_thai', case when k.lsx_code is null then 'CHUA_CO' else k.trang_thai end,
    'da_luu', k.lsx_code is not null, 'luu_luc', k.updated_at, 'luu_boi', k.updated_name, 'ghi_chu', coalesce(k.ghi_chu, ''),
    'han_giao', han, 'han_tu', han_tu, 'han_tinh', h.han, 'han_tinh_tu', h.tu,
    'gap', gap, 'du_phong', dp, 'tu', tu, 'gd', coalesce(rows_, '[]'), 'bd', bd_min, 'kt', kt_max, 'thieu', tre, 'today', td, 'tt', g_.tt, 'pct', g_.pct,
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
  if r ->> 'bd' is null then raise exception 'Kế hoạch chưa có giai đoạn nào'; end if;
  insert into public.kh_lsx as t (lsx_code, han_giao, han_tu, gap, du_phong, tu, ghi_chu, updated_at, updated_by, updated_name)
  values (x.code, (r ->> 'han_giao')::date, r ->> 'han_tu', (r ->> 'gap')::int, (r ->> 'du_phong')::int, coalesce(r ->> 'tu', ''),
          left(public.v8_trim(p ->> 'ghi_chu'), 500), now(), auth.uid(), public.cfg_me())
  on conflict (lsx_code) do update set han_giao = excluded.han_giao, han_tu = excluded.han_tu, gap = excluded.gap, du_phong = excluded.du_phong,
      tu = excluded.tu, ghi_chu = excluded.ghi_chu, updated_at = now(), updated_by = excluded.updated_by, updated_name = excluded.updated_name;
  delete from public.kh_lsx_gd where lsx_code = x.code;
  insert into public.kh_lsx_gd (lsx_code, gd, ngay, bd, kt, khong_can, ly_do)
  select x.code, (z ->> 'gd')::int, (z ->> 'ngay')::int, (z ->> 'bd')::date, (z ->> 'kt')::date, (z ->> 'khong_can')::boolean, z ->> 'ly_do'
    from jsonb_array_elements(r -> 'gd') z;
  perform public.lsx_log_add(x.code, 'KH_SO_BO', 'Lưu kế hoạch sơ bộ: hạn giao ' || to_char((r ->> 'han_giao')::date, 'DD/MM/YYYY')
    || ', bắt đầu ' || to_char((r ->> 'bd')::date, 'DD/MM/YYYY'));
  return public.kh_so_bo(x.code);
end $$;

-- mẫu kế hoạch và ngày nghỉ
create or replace function public.kh_mau_ds() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('kh.xem');
  return jsonb_build_object(
    'gd', (select jsonb_agg(jsonb_build_object('id', g.id, 'ten', g.ten) order by g.id) from public.kh_gd g),
    'mau', (select jsonb_agg(to_jsonb(m) order by (m.line <> '*'), m.line) from public.kh_mau m),
    'nghi', coalesce((select jsonb_agg(to_jsonb(n) order by n.d) from public.ngay_nghi n where n.d >= public.v8_today() - 31), '[]'),
    'duoc_sua', public.can_do('danhmuc.thoi_gian_chuan'));
end $$;

create or replace function public.kh_mau_luu(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare l text := upper(public.v8_trim(p ->> 'line')); n jsonb;
begin
  perform public.lsx_need('danhmuc.thoi_gian_chuan');
  if l = '' or length(l) > 10 then raise exception 'Chưa chọn dòng sản phẩm'; end if;
  if coalesce((p ->> 'xoa')::boolean, false) then
    if l = '*' then raise exception 'Không xóa được mẫu mặc định'; end if;
    delete from public.kh_mau where line = l;
    return public.kh_mau_ds();
  end if;
  select jsonb_object_agg(g::text, coalesce((p -> 'ngay' ->> g::text)::int, 0)) into n from generate_series(1, 13) g;
  if exists (select 1 from jsonb_each_text(n) z where z.value::int not between 0 and 365) then raise exception 'Số ngày phải từ 0 đến 365'; end if;
  insert into public.kh_mau (line, ngay, gap, du_phong, updated_at, updated_name)
  values (l, n, coalesce((p ->> 'gap')::int, 30), coalesce((p ->> 'du_phong')::int, 2), now(), public.cfg_me())
  on conflict (line) do update set ngay = excluded.ngay, gap = excluded.gap, du_phong = excluded.du_phong, updated_at = now(), updated_name = excluded.updated_name;
  return public.kh_mau_ds();
end $$;

create or replace function public.ngay_nghi_luu(p_d date, p_ten text default '', p_xoa boolean default false) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('danhmuc.thoi_gian_chuan');
  if p_d is null then raise exception 'Chưa chọn ngày'; end if;
  if p_xoa then delete from public.ngay_nghi where d = p_d;
  else insert into public.ngay_nghi (d, ten) values (p_d, left(public.v8_trim(p_ten), 100)) on conflict (d) do update set ten = excluded.ten;
  end if;
  return public.kh_mau_ds();
end $$;

revoke all on function public.kh_nghi(date), public.kh_truoc(date), public.kh_ngay(date, int), public.kh_lui(date, jsonb, int, int),
  public.kh_han(public.lsx_plan), public.kh_lsx_nap(text), public.kh_mau_cua(public.lsx_plan), public.kh_thuc_te(text) from public, anon, authenticated;
revoke all on function public.kh_so_bo(text, jsonb), public.kh_so_bo_luu(text, jsonb), public.kh_mau_ds(), public.kh_mau_luu(jsonb),
  public.ngay_nghi_luu(date, text, boolean) from public, anon;
grant execute on function public.kh_so_bo(text, jsonb), public.kh_so_bo_luu(text, jsonb), public.kh_mau_ds(), public.kh_mau_luu(jsonb),
  public.ngay_nghi_luu(date, text, boolean) to authenticated;
  $m0061$;
  d text; cu text := '(''bom.import'', ''Import BOM vào LSX'')'; k text; r text[]; them text[];
begin
  execute b;

  d := pg_get_functiondef('public.perm_codes()'::regprocedure);
  if position('kh.xem' in d) = 0 then
    if position(cu in d) = 0 then raise exception 'perm_codes không còn dòng mong đợi'; end if;
    execute replace(d, cu, cu || ', (''kh.xem'', ''Kế hoạch giai đoạn · Xem''), (''kh.lap'', ''Kế hoạch giai đoạn · Lập'')');
  end if;
  if not exists (select 1 from public.app_migrations where version = v) then
    update public.role_rights set r = array(select c.code from public.perm_codes() c order by c.o) where cv = 'qt';
    for k in select cv from public.role_rights where cv <> 'qt' loop
      select g.r into r from public.role_rights g where g.cv = k;
      them := '{}';
      if 'lsx.x' = any(r) then them := them || 'kh.xem'::text; end if;
      if 'lsx.tao' = any(r) then them := them || 'kh.lap'::text; end if;
      if cardinality(them) > 0 then perform public.perm_role_put(k, r || them); end if;
    end loop;
  end if;

  insert into public.app_migrations (version, name) values (v, nm) on conflict do nothing;
end
$mig$;
notify pgrst, 'reload schema';
