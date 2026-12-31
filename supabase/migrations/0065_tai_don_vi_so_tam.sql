-- =====================================================================
-- 0065 · Sửa đề xuất kế hoạch (0064) theo phản hồi:
--  - Đường hàn (GB), diện tích sơn (FZ) là m/CT, m²/CT (nhân SL); ED (GA) ghi /ĐH nên chia SL/ĐH
--  - Năng suất m hàn, m² là số tạm cho tới khi có người lưu
--  - Tải xưởng: mọi LSX đã phát hành / đang sản xuất; chưa lưu kế hoạch thì dùng đề xuất tự động
--  - Bước Kho là mốc, không cảnh báo “chưa gán giai đoạn”
-- =====================================================================
do $mig$
declare v text := '0065'; nm_ text := 'tai_don_vi_so_tam'; d text; l text;
  b text := $m0065$
alter table public.kh_nang_suat add column if not exists tam boolean not null default false;
update public.kh_nang_suat set tam = true where dv in ('MET', 'M2') and updated_at is null;

-- phần tải tính tự động của LSX chưa lưu kế hoạch đề xuất (tính lại mỗi ngày)
create table if not exists public.kh_tai_tam (
  lsx_code text primary key references public.lsx_plan (code) on update cascade on delete cascade,
  ngay date not null, rows jsonb not null default '[]');
alter table public.kh_tai_tam enable row level security;
revoke all on public.kh_tai_tam from anon, authenticated;

create or replace function public.kh_tai_xoa() returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if tg_table_name = 'kh_nang_suat' then delete from public.kh_tai_tam where true;
  elsif tg_table_name = 'bom_pb' then delete from public.kh_tai_tam where lsx_code = new.lsx;
  else delete from public.kh_tai_tam where lsx_code = coalesce(new.lsx_code, old.lsx_code); end if;
  return null;
end $$;
drop trigger if exists kh_tai_xoa on public.kh_nang_suat;
create trigger kh_tai_xoa after insert or update or delete on public.kh_nang_suat for each statement execute function public.kh_tai_xoa();
drop trigger if exists kh_tai_xoa on public.bom_pb;
create trigger kh_tai_xoa after insert on public.bom_pb for each row execute function public.kh_tai_xoa();
drop trigger if exists kh_tai_xoa on public.kh_lsx;
create trigger kh_tai_xoa after insert or update or delete on public.kh_lsx for each row execute function public.kh_tai_xoa();

-- tải của các LSX khác trong nhà máy: kế hoạch đề xuất đã lưu, còn lại (đã phát hành / đang làm) lấy bản tự động
create or replace function public.kh_tai_ct(p_nm text, p_code text) returns table (code text, gd int, bd date, kt date, tai numeric, luu boolean)
language sql stable security definer set search_path = public, pg_temp as $$
  select x.code, s.gd, s.bd, s.kt, s.tai, true
    from public.kh_lsx k join public.lsx_plan x on x.code = k.lsx_code join public.kh_lsx_gd s on s.lsx_code = k.lsx_code
   where k.trang_thai = 'DE_XUAT' and x.plant = p_nm and x.code <> p_code and x.status not in ('HUY', 'HOAN_THANH') and s.tai > 0
  union all
  select x.code, (r ->> 'gd')::int, (r ->> 'bd')::date, (r ->> 'kt')::date, (r ->> 'tai')::numeric, false
    from public.kh_tai_tam c join public.lsx_plan x on x.code = c.lsx_code cross join lateral jsonb_array_elements(c.rows) r
   where x.plant = p_nm and x.code <> p_code and x.status = 'DANG_CHAY' and (x.duyet = 'PHAT_HANH' or coalesce(x.sx_truoc, false))
     and not exists (select 1 from public.kh_lsx k where k.lsx_code = x.code and k.trang_thai = 'DE_XUAT')
$$;

create or replace function public.kh_tai_max(p_nm text, p_gd int, a date, b date, p_code text) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  with o as (select t.bd, t.kt, t.tai from public.kh_tai_ct(p_nm, p_code) t where t.gd = p_gd and t.bd <= b and t.kt >= a)
  select coalesce(max(t.s), 0) from (
    select sum(o.tai) as s from generate_series(a, b, interval '1 day') z join o on z::date between o.bd and o.kt group by z) t
$$;

-- tính bản tự động còn thiếu (tối đa khoảng 3 giây mỗi lần); trả về số LSX chưa kịp tính
create or replace function public.kh_tai_cap_nhat(p_nm text, p_code text) returns int
language plpgsql volatile security definer set search_path = public, pg_temp set jit = off as $$
declare y record; r jsonb; td date := public.v8_today(); t0 timestamptz := clock_timestamp(); con int := 0; j jsonb;
begin
  for y in
    select x.code from public.lsx_plan x
     where x.plant = p_nm and x.code <> p_code and x.status = 'DANG_CHAY' and (x.duyet = 'PHAT_HANH' or coalesce(x.sx_truoc, false))
       and not exists (select 1 from public.kh_lsx k where k.lsx_code = x.code and k.trang_thai = 'DE_XUAT')
       and exists (select 1 from public.items i where i.lsx = x.code and i.cancel_at is null)
       and not exists (select 1 from public.kh_tai_tam c where c.lsx_code = x.code and c.ngay = td)
     order by x.code
  loop
    if clock_timestamp() - t0 > interval '3 seconds' then con := con + 1; continue; end if;
    begin
      r := public.kh_so_bo(y.code, '{"che_do":"DE_XUAT","cach":"SOM","khong_tai":true}');
      select coalesce(jsonb_agg(jsonb_build_object('gd', z -> 'gd', 'bd', z -> 'bd', 'kt', z -> 'kt',
               -- bị kéo dài (chờ bước trước) thì khối lượng rải đều trên cả khoảng
               'tai', round((z ->> 'rieng')::numeric * least(1, (z ->> 'ngay')::numeric / greatest(public.kh_so_ngay((z ->> 'bd')::date - 1, (z ->> 'kt')::date), 1)), 3))), '[]') into j
        from jsonb_array_elements(r -> 'gd') z
       where (z ->> 'rieng')::numeric > 0 and z ->> 'bd' is not null and z ->> 'kt' is not null and (z ->> 'nguon' = 'KH' or (z ->> 'dang_lam')::boolean);
      insert into public.kh_tai_tam (lsx_code, ngay, rows) values (y.code, td, j)
      on conflict (lsx_code) do update set ngay = excluded.ngay, rows = excluded.rows;
    exception when others then
      raise warning 'kh_tai_cap_nhat %: %', y.code, sqlerrm;
      con := con + 1;
    end;
  end loop;
  return con;
end $$;

create or replace function public.kh_ns_ds() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('kh.xem');
  return jsonb_build_object('duoc_sua', public.can_do('danhmuc.thoi_gian_chuan'),
    'rows', (select jsonb_agg(jsonb_build_object('plant', z.plant, 'gd', z.gd, 'ten', g.ten, 'dv', z.dv, 'nang_suat', z.nang_suat, 'toi_thieu', z.toi_thieu, 'tam', z.tam)
                              order by z.gd, z.dv, (z.plant <> '*'), z.plant)
               from public.kh_nang_suat z join public.kh_gd g on g.id = z.gd where z.gd not in (10, 13) or z.plant = '*'));
end $$;
create or replace function public.kh_ns_luu(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare m text := coalesce(nullif(p ->> 'plant', ''), '*'); ns numeric := (p ->> 'nang_suat')::numeric; tt int := coalesce((p ->> 'toi_thieu')::int, 1); con_tam boolean;
begin
  perform public.lsx_need('danhmuc.thoi_gian_chuan');
  if m not in ('*', 'THCK', 'TBCD', 'NMK') then raise exception 'Nhà máy không hợp lệ'; end if;
  if coalesce(ns, 0) <= 0 then raise exception 'Năng suất phải lớn hơn 0'; end if;
  -- thêm dòng riêng chép y số tạm dùng chung thì vẫn là số tạm
  con_tam := exists (select 1 from public.kh_nang_suat z where z.plant = '*' and m <> '*' and z.gd = (p ->> 'gd')::int and z.dv = p ->> 'dv' and z.tam and z.nang_suat = ns and z.toi_thieu = tt);
  insert into public.kh_nang_suat (plant, gd, dv, nang_suat, toi_thieu, updated_at, updated_name, tam)
  values (m, (p ->> 'gd')::int, p ->> 'dv', ns, tt, now(), public.cfg_me(), con_tam)
  on conflict (plant, gd, dv) do update set nang_suat = excluded.nang_suat, toi_thieu = excluded.toi_thieu, updated_at = now(), updated_name = excluded.updated_name, tam = false;
  return public.kh_ns_ds();
end $$;

revoke all on function public.kh_tai_xoa(), public.kh_tai_ct(text, text), public.kh_tai_cap_nhat(text, text) from public, anon, authenticated;
  $m0065$;
begin
  execute b;

  -- đơn vị: đường hàn và diện tích sơn theo 1 chi tiết; ED/xi mạ theo đơn hàng
  d := pg_get_functiondef('public.bom_nhap(jsonb, jsonb, jsonb, text)'::regprocedure);
  l := substring(d from 'dt_son = case when[^' || chr(10) || ']*');
  if l is null then raise exception 'bom_nhap không còn dòng dt_son'; end if;
  d := replace(d, l, 'dt_son = case when s2.z ->> ''paint_area'' ~ ''^\d{1,9}([.,]\d+)?$'' then round(replace(s2.z ->> ''paint_area'', '','', ''.'')::numeric * n.qty, 3) when s2.z ->> ''ed_area'' ~ ''^\d{1,9}([.,]\d+)?$'' and n.qf > 0 then round(replace(s2.z ->> ''ed_area'', '','', ''.'')::numeric * n.qty / n.qf, 3) end,');
  l := substring(d from 'm_han = case when[^' || chr(10) || ']*');
  if l is null then raise exception 'bom_nhap không còn dòng m_han'; end if;
  execute replace(d, l, 'm_han = case when s2.z ->> ''weld_len'' ~ ''^\d{1,9}([.,]\d+)?$'' then round(replace(s2.z ->> ''weld_len'', '','', ''.'')::numeric * n.qty, 3) end,');

  d := pg_get_functiondef('public.kh_khoi_luong(text)'::regprocedure);
  if position('t.tam' in d) = 0 then
    if position('select z.nang_suat, z.toi_thieu from' in d) = 0 or position('ns.nang_suat, ns.toi_thieu,' in d) = 0 or position('''ns'', t.nang_suat,' in d) = 0 then
      raise exception 'kh_khoi_luong không còn dòng mong đợi'; end if;
    execute replace(replace(replace(d, 'select z.nang_suat, z.toi_thieu from', 'select z.nang_suat, z.toi_thieu, z.tam from'),
      'ns.nang_suat, ns.toi_thieu,', 'ns.nang_suat, ns.toi_thieu, ns.tam,'), '''ns'', t.nang_suat,', '''tam'', t.tam, ''ns'', t.nang_suat,');
  end if;

  d := pg_get_functiondef('public.kh_so_bo(text, jsonb)'::regprocedure);
  if position('khong_tai' in d) = 0 then
    if position('che_do text; kl jsonb' in d) = 0 or position('if exists (select 1 from public.items i where i.lsx = x.code and i.cancel_at is null) then kl' in d) = 0
       or position('case when che_do = ''DE_XUAT'' then own end' in d) = 0 or position('''kl'', kl -> v.id::text, ' in d) = 0
       or position('where b.gd is null)),' in d) = 0 or position('''duoc_sua'', public.can_do' in d) = 0 then
      raise exception 'kh_so_bo không còn dòng mong đợi'; end if;
    d := replace(d, 'che_do text; kl jsonb', 'khong_tai boolean := coalesce((p ->> ''khong_tai'')::boolean, false); tai_con int := 0; che_do text; kl jsonb');
    d := replace(d, 'if exists (select 1 from public.items i where i.lsx = x.code and i.cancel_at is null) then kl',
      'if che_do = ''DE_XUAT'' and not khong_tai then tai_con := public.kh_tai_cap_nhat(x.plant, x.code); end if;' || chr(10) ||
      '  if exists (select 1 from public.items i where i.lsx = x.code and i.cancel_at is null) then kl');
    d := replace(d, 'case when che_do = ''DE_XUAT'' then own end', 'case when che_do = ''DE_XUAT'' and not khong_tai then own end');
    d := replace(d, '''kl'', kl -> v.id::text, ', '''kl'', kl -> v.id::text, ' ||
      '''tai_ds'', case when che_do = ''DE_XUAT'' and not khong_tai and own ? v.id::text and v.bd is not null then (select coalesce(jsonb_agg(jsonb_build_object(''code'', t.code, ''tai'', t.tai, ''luu'', t.luu) order by t.tai desc, t.code), ''[]'') from public.kh_tai_ct(x.plant, x.code) t where t.gd = v.id and t.bd <= v.kt and t.kt >= v.bd) end, ');
    d := replace(d, 'where b.gd is null)),', 'where b.gd is null and b.stage !~* ''^kho( |$)'' and not exists (select 1 from public.bom_cd c where c.stage = b.stage and c.loai = ''KHO''))),');
    d := replace(d, '''duoc_sua'', public.can_do', '''tai_con'', tai_con, ''duoc_sua'', public.can_do');
    execute d;
  end if;

  d := pg_get_functiondef('public.kh_so_bo_luu(text, jsonb)'::regprocedure);
  if position('dang_lam' in d) = 0 then
    if position('case when z ->> ''nguon'' = ''KH'' then (z ->> ''rieng'')' in d) = 0 then raise exception 'kh_so_bo_luu không còn dòng mong đợi'; end if;
    execute replace(d, 'case when z ->> ''nguon'' = ''KH'' then (z ->> ''rieng'')', 'case when z ->> ''nguon'' = ''KH'' or (z ->> ''dang_lam'')::boolean then (z ->> ''rieng'')');
  end if;

  d := pg_get_functiondef('public.kh_so_bo_luu(text, jsonb)'::regprocedure);
  if position('kh_so_ngay((z' in d) = 0 then
    if position('then (z ->> ''rieng'')::numeric' in d) = 0 then raise exception 'kh_so_bo_luu không còn dòng phần năng lực'; end if;
    execute replace(d, 'then (z ->> ''rieng'')::numeric', 'then round((z ->> ''rieng'')::numeric * least(1, (z ->> ''ngay'')::numeric / greatest(public.kh_so_ngay((z ->> ''bd'')::date - 1, (z ->> ''kt'')::date), 1)), 3)');
  end if;

  insert into public.app_migrations (version, name) values (v, nm_) on conflict do nothing;
end
$mig$;
notify pgrst, 'reload schema';
