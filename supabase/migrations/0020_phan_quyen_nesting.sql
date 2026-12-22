-- =====================================================================
-- 0020_phan_quyen_nesting · Baocaotiendo SG · 20/12/2026. Chạy SAU 0019_cong_doan_lsx. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0019; hàm nào cần thêm điều kiện thì được dựng lại ở đây.
-- A. Nesting: bảng lsx_stage cộng sẵn số chi tiết / SL / KL theo LSX × công đoạn, chỉ tính lại LSX vừa thay đổi (báo tiến độ không đụng tới).
--    Chia theo mã hạng mục (THUNG, CHAS…): nest_cats, thêm bộ lọc cat cho nest_lsx, nest_stat, nest_page, nest_opts. Trang sau nối theo khóa, không đếm lại từ đầu.
-- B. Phân quyền theo chức vụ: Quản trị, Quản lý, Kế hoạch, Kỹ thuật, Chất lượng, Nhân viên × từng tab × Xem / Thêm / Sửa / Xóa + chức năng riêng.
--    Mẫu của chức vụ ở role_rights, phần thêm / bớt của từng người ở profiles.perms. Máy chủ chặn ở từng hàm, không chỉ ẩn nút.
--    TÀI KHOẢN ĐANG CÓ GIỮ NGUYÊN QUYỀN CŨ cho tới khi quản trị viên gán chức vụ; gán rồi vẫn trở về quyền cũ được.
-- C. Danh mục sản xuất và danh mục chất lượng tách khỏi Thiết lập, có quyền riêng, có nhật ký ai đổi danh mục (cfg_log).
--    Công đoạn đã phát sinh sản lượng / chuyển giao / phiếu lỗi: chỉ quản trị viên xóa được.
-- D. Tổng quan: ovw_cats, phân tích LSX theo mã hạng mục.
-- E. Ô tìm ở mọi tab nhận nhiều giá trị cách nhau dấu phẩy (v81_pats).
-- =====================================================================
do $mig$
declare v text := '0020'; nm text := 'phan_quyen_nesting'; old record; ck text;
  b text := $m0020$
do $$ begin
  if to_regclass('public.stage_alias') is null or to_regprocedure('public.nest_mark(text[])') is null
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'lsx_summary' and column_name = 'chg_at') then
    raise exception 'Thiếu 0019_cong_doan_lsx: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- A. NESTING: số liệu cộng sẵn theo LSX × công đoạn, chia theo mã hạng mục, trang nối tiếp theo khóa
-- ---------------------------------------------------------------------------------------------------------------------
-- Mã hạng mục = phần trước dấu chấm của số LSX (THUNG.12/12 → THUNG); nk = khóa xếp tự nhiên (số 9 đứng trước 10)
alter table public.lsx_summary
  add column if not exists cat text collate "C" generated always as (case when position('.' in lsx) > 1 then upper(btrim(split_part(lsx, '.', 1))) else '' end) stored,
  add column if not exists nk text collate "C" generated always as (public.v81_nat(lsx)) stored;
create index if not exists lsx_summary_cat_nk on public.lsx_summary (cat, nk, lsx);
create index if not exists lsx_summary_nk on public.lsx_summary (nk, lsx);

create table if not exists public.lsx_stage (
  lsx   text not null,
  stage text not null references public.stages (name) on update cascade on delete cascade,
  n     int not null,
  q     numeric not null,
  k     numeric not null,
  primary key (lsx, stage)
);
comment on table public.lsx_stage is 'Số chi tiết (n), SL/ĐH (q), KL/ĐH kg (k) theo LSX × công đoạn, không tính chi tiết đã hủy. Tự cập nhật khi chi tiết thay đổi; báo tiến độ không đụng tới. Chỉ đọc qua hàm nest_*.';
create index if not exists lsx_stage_stage on public.lsx_stage (stage);
alter table public.lsx_stage enable row level security;
revoke all on public.lsx_stage from public, anon, authenticated;

-- Tính lại các LSX trong danh sách (null = tất cả)
create or replace function public.lsx_stage_refresh(p_lsx text[]) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare l text;
begin
  if p_lsx is null then
    lock table public.lsx_stage in share row exclusive mode;
    delete from public.lsx_stage where true;
  else
    p_lsx := array(select distinct x from unnest(p_lsx) x where x is not null order by 1);
    if cardinality(p_lsx) = 0 then return; end if;
    foreach l in array p_lsx loop perform pg_advisory_xact_lock(780008, hashtext(l)); end loop;   -- cùng khóa với lsx_summary_refresh
    delete from public.lsx_stage z where z.lsx = any(p_lsx);
  end if;
  insert into public.lsx_stage (lsx, stage, n, q, k)
  select x.lsx, u.s, count(*), coalesce(sum(i.qty_required), 0), coalesce(sum(i.kl_dh), 0)
    from public.item_sum x join public.items i on i.id = x.item_id and i.cancel_at is null
   cross join lateral (select distinct z.s from unnest(x.stg) z(s)) u
    join public.stages g on g.name = u.s
   where p_lsx is null or x.lsx = any(p_lsx)
   group by 1, 2;
end $$;

-- Tên trigger đứng sau trg_isum_* theo bảng chữ cái: item_sum đã đúng rồi mới cộng
create or replace function public.lsx_stage_from_items() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare a text[];
begin
  if tg_op = 'INSERT' then
    select array_agg(distinct n.lsx) into a from new_rows n;
  elsif tg_op = 'DELETE' then
    select array_agg(distinct o.lsx) into a from old_rows o;
  else
    select array_agg(distinct x) into a from (
      select unnest(array[o.lsx, n.lsx]) as x from old_rows o join new_rows n on n.id = o.id
       where (o.cancel_at is null, o.lsx, o.qty_required, o.kl_dh, o.steps) is distinct from (n.cancel_at is null, n.lsx, n.qty_required, n.kl_dh, n.steps)) z;
  end if;
  if a is not null then perform public.lsx_stage_refresh(a); end if;
  return null;
end $$;
drop trigger if exists trg_lsx_stage_ins on public.items;
create trigger trg_lsx_stage_ins after insert on public.items referencing new table as new_rows for each statement execute function public.lsx_stage_from_items();
drop trigger if exists trg_lsx_stage_upd on public.items;
create trigger trg_lsx_stage_upd after update on public.items referencing old table as old_rows new table as new_rows for each statement execute function public.lsx_stage_from_items();
drop trigger if exists trg_lsx_stage_del on public.items;
create trigger trg_lsx_stage_del after delete on public.items referencing old table as old_rows for each statement execute function public.lsx_stage_from_items();

-- Thêm / đổi tên công đoạn: chỉ cộng lại LSX có đi qua công đoạn đó (đổi thứ tự thì không). Xóa công đoạn: khóa ngoại tự dọn.
create or replace function public.lsx_stage_from_stages() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare a text[]; nm text[];
begin
  if tg_op = 'INSERT' then
    select array_agg(n.name) into nm from new_rows n;
  else
    select array_agg(n.name) into nm from new_rows n where not exists (select 1 from old_rows o where o.name = n.name);
  end if;
  if nm is null then return null; end if;
  select array_agg(distinct z.lsx) into a from (select x.lsx from public.item_sum x where x.stg && nm union all select s.lsx from public.lsx_stage s where s.stage = any(nm)) z;
  if a is not null then perform public.lsx_stage_refresh(a); end if;
  return null;
end $$;
drop trigger if exists trg_lsx_stage_stages_ins on public.stages;
create trigger trg_lsx_stage_stages_ins after insert on public.stages referencing new table as new_rows for each statement execute function public.lsx_stage_from_stages();
drop trigger if exists trg_lsx_stage_stages_upd on public.stages;
create trigger trg_lsx_stage_stages_upd after update on public.stages referencing old table as old_rows new table as new_rows for each statement execute function public.lsx_stage_from_stages();

do $$ begin perform public.lsx_stage_refresh(null); end $$;

-- LSX theo ô tìm + trạng thái + mã hạng mục, cùng nguồn và điều kiện với Tổng quan. p_cat: null = tất cả, '-' = LSX không có mã
drop function if exists public.nest_lsxf(text, text, text[]);
create or replace function public.nest_lsxc(p_q text, p_st text, p_cat text, sc text[]) returns table (lsx text, name text, nk text, cat text, dn boolean)
language sql stable security definer set search_path = public, pg_temp as $$
  with p as (select nullif(array(select public.v81_pat(t) from regexp_split_to_table(coalesce(p_q, ''), '[,;\n]+') t
                                   where public.v8_trim(t) <> ''), '{}') as pats, public.is_admin() as adm)
  select s.lsx, coalesce(s.order_name, ''), s.nk, s.cat, s.done_at is not null
    from public.lsx_summary s, p
   where (p_cat is null or s.cat = case when p_cat = '-' then '' else p_cat end)
     and (coalesce(p_st, '') = '' or (p_st = 'open' and s.done_at is null) or (p_st = 'done' and s.done_at is not null))
     and (p.pats is null or public.v8_norm(s.lsx || ' ' || coalesce(s.order_name, '')) like any(p.pats))
     and (p.adm or s.per_stage ?| sc)
$$;

create or replace function public.nest_cat_arg(p text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select case when nullif(btrim(coalesce(p, '')), '') is null or btrim(p) = '*' then null else upper(btrim(p)) end
$$;

-- Dải mã hạng mục: số LSX của từng mã theo ô tìm + trạng thái. Không đọc chi tiết nên mở tab rất nhẹ
create or replace function public.nest_cats(p_q text default null, p_st text default 'open') returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare sc text[]; r jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_tab() then raise exception 'Bạn chưa được cấp quyền mở tab Nesting. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if coalesce(p_st, '') not in ('', 'open', 'done') then raise exception 'Tham số không hợp lệ: p_st (chỉ nhận open, done hoặc để trống)'; end if;
  sc := public.nest_scope();
  with nm as (select upper(btrim(e ->> 'code')) as c, max(coalesce(btrim(e ->> 'name'), '')) as t
                from public.app_settings s, jsonb_array_elements(case when jsonb_typeof(s.value -> 'list') = 'array' then s.value -> 'list' else '[]'::jsonb end) e
               where s.key = 'lsx_cats' group by 1),
       c as (select f.cat, count(*) as n from public.nest_lsxc(p_q, p_st, null, sc) f group by 1)
  select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('c', case when c.cat = '' then '-' else c.cat end, 'name', coalesce(nm.t, ''), 'n', c.n)
                                                       order by c.cat = '', c.cat), '[]'::jsonb),
                            'n', coalesce(sum(c.n), 0)) into r
    from c left join nm on nm.c = c.cat;
  return r;
end $$;

drop function if exists public.nest_lsx(text, text, int);
create or replace function public.nest_lsx(p_q text default null, p_st text default 'open', p_limit int default 500, p_cat text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare sc text[]; lim int := least(greatest(coalesce(p_limit, 500), 1), 5000); r jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_tab() then raise exception 'Bạn chưa được cấp quyền mở tab Nesting. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if coalesce(p_st, '') not in ('', 'open', 'done') then raise exception 'Tham số không hợp lệ: p_st (chỉ nhận open, done hoặc để trống)'; end if;
  sc := public.nest_scope();
  with l as materialized (select f.lsx, f.name, f.nk from public.nest_lsxc(p_q, p_st, public.nest_cat_arg(p_cat), sc) f order by f.nk, f.lsx collate "C" limit lim + 1),
       c as (select x.lsx, count(*) as n from public.item_sum x where x.lsx in (select l.lsx from l) and x.stg && sc group by 1),
       n as (select l.*, row_number() over (order by l.nk, l.lsx collate "C") as o, coalesce(c.n, 0) as c, s.ver, s.chg_at, s.chg_name
               from l join public.lsx_summary s on s.lsx = l.lsx left join c on c.lsx = l.lsx)
  select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('lsx', n.lsx, 'name', n.name, 'n', n.c, 'v', n.ver, 'at', n.chg_at,
                                                                         'who', coalesce(n.chg_name, '')) order by n.o) filter (where n.o <= lim), '[]'::jsonb),
                            'more', count(*) > lim)
    into r from n;
  return r;
end $$;

-- p_f: {q, st, cat, lsx[]}. Dòng của trang + (chỉ trang đầu) tổng từng công đoạn: đều đọc từ lsx_stage, không quét chi tiết
create or replace function public.nest_stat(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 50) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare lim int := least(greatest(coalesce(p_limit, 50), 1), 500); sc text[]; sg jsonb; sst text; ct text; lx text[]; cur jsonb; ck text; cl text;
  pg text[]; ks text[]; nxt text; rws jsonb; cols jsonb; tot int; sm jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_tab() then raise exception 'Bạn chưa được cấp quyền mở tab Nesting. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if lim > 200 and not public.nest_exp() then raise exception 'Bạn chưa được cấp quyền “Xuất Excel Nesting”. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  p_f := coalesce(p_f, '{}'::jsonb);
  if jsonb_typeof(p_f) <> 'object' then raise exception 'Tham số không hợp lệ: p_f (cần đối tượng bộ lọc)'; end if;
  sst := nullif(p_f ->> 'st', '');
  if sst is not null and sst not in ('open', 'done') then raise exception 'Tham số không hợp lệ: st (chỉ nhận open, done hoặc để trống)'; end if;
  ct := public.nest_cat_arg(p_f ->> 'cat');
  if jsonb_typeof(p_f -> 'lsx') = 'array' then
    lx := array(select jsonb_array_elements_text(p_f -> 'lsx'));
    if cardinality(lx) > 5000 then raise exception 'Tham số không hợp lệ: lsx (tối đa 5.000 LSX)'; end if;
  elsif coalesce(jsonb_typeof(p_f -> 'lsx'), 'null') <> 'null' then
    raise exception 'Tham số không hợp lệ: lsx (cần mảng giá trị)';
  end if;
  if nullif(p_after, '') is not null then
    begin cur := p_after::jsonb; ck := cur ->> 'k'; cl := cur ->> 'l'; exception when others then ck := null; end;
    if ck is null or cl is null then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end if;
  end if;
  sc := public.nest_scope();

  select array_agg(f.lsx order by f.o), array_agg(f.nk order by f.o) into pg, ks
    from (select l.lsx, l.nk, row_number() over (order by l.nk, l.lsx collate "C") as o
            from public.nest_lsxc(p_f ->> 'q', sst, ct, sc) l
           where (lx is null or l.lsx = any(lx))
             and (ck is null or (l.nk, l.lsx collate "C") > (ck collate "C", cl collate "C"))
           order by l.nk, l.lsx collate "C" limit lim + 1) f;
  if coalesce(cardinality(pg), 0) > lim then nxt := jsonb_build_object('k', ks[lim], 'l', pg[lim])::text; pg := pg[1:lim]; end if;

  select coalesce(jsonb_agg(jsonb_build_object('lsx', o.l, 'name', coalesce(s.order_name, ''), 'ver', s.ver, 'at', s.chg_at, 'who', coalesce(s.chg_name, ''),
           'v', coalesce((select jsonb_object_agg(v.stage, jsonb_build_array(v.n, round(v.q, 3), round(v.k, 3)))
                            from public.lsx_stage v where v.lsx = o.l and v.stage = any(sc)), '{}'::jsonb)) order by o.o), '[]'::jsonb)
    into rws
    from unnest(coalesce(pg, '{}')) with ordinality o(l, o)
    left join public.lsx_summary s on s.lsx = o.l;

  if ck is not null then return jsonb_build_object('rows', rws, 'next', nxt); end if;

  select a.value into sg from public.app_settings a where a.key = 'stage_groups';
  with f as materialized (select l.lsx from public.nest_lsxc(p_f ->> 'q', sst, ct, sc) l where lx is null or l.lsx = any(lx)),
       t as (select z.stage, sum(z.n) as n, sum(z.q) as q, sum(z.k) as k from f join public.lsx_stage z on z.lsx = f.lsx where z.stage = any(sc) group by 1)
  select coalesce(jsonb_agg(jsonb_build_object('s', g.name, 'g', public.nest_grp(sg, g.name),
           't', jsonb_build_array(coalesce(t.n, 0), round(coalesce(t.q, 0), 3), round(coalesce(t.k, 0), 3))) order by g.seq, g.name), '[]'::jsonb),
         (select count(*) from f)
    into cols, tot
    from public.stages g left join t on t.stage = g.name
   where g.name = any(sc);
  select jsonb_build_object('all', count(*), 'open', count(*) filter (where not l.dn), 'done', count(*) filter (where l.dn))
    into sm from public.nest_lsxc(p_f ->> 'q', null, ct, sc) l;
  return jsonb_build_object('rows', rws, 'next', nxt, 'cols', cols, 'total', tot, 'sum', sm);
end $$;

create or replace function public.nest_cols(p_lsx text[] default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare sc text[]; sg jsonb; r jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_tab() then raise exception 'Bạn chưa được cấp quyền mở tab Nesting. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if p_lsx is not null and cardinality(p_lsx) > 500 then raise exception 'Mỗi lần chọn tối đa 500 LSX (đang chọn % LSX)', cardinality(p_lsx); end if;
  sc := public.nest_scope();
  select a.value into sg from public.app_settings a where a.key = 'stage_groups';
  select coalesce(jsonb_agg(jsonb_build_object('s', g.name, 'g', public.nest_grp(sg, g.name), 'n', coalesce(c.n, 0)) order by g.seq, g.name), '[]'::jsonb)
    into r
    from public.stages g
    left join (select z.stage, sum(z.n) as n from public.lsx_stage z where z.stage = any(sc) and (p_lsx is null or z.lsx = any(p_lsx)) group by 1) c on c.stage = g.name
   where g.name = any(sc);
  return r;
end $$;

-- Giá trị cho ô chọn ở Chi tiết công đoạn: thêm lọc theo mã hạng mục
drop function if exists public.nest_opts(text, text, text[], int);
create or replace function public.nest_opts(p_col text, p_q text default null, p_stages text[] default null, p_limit int default 200, p_cat text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare sc text[]; ss text[]; qn text; lim int := least(greatest(coalesce(p_limit, 200), 1), 1000); res jsonb; lx text[]; ct text := public.nest_cat_arg(p_cat);
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_tab() then raise exception 'Bạn chưa được cấp quyền mở tab Nesting. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if p_col is null or p_col not in ('stage', 'lsx', 'mat', 'thk') then
    raise exception 'Tham số không hợp lệ: p_col (chỉ nhận stage, lsx, mat, thk)'; end if;
  sc := public.nest_scope();
  qn := nullif(public.v8_norm(public.v8_trim(p_q)), '');
  if ct is not null then lx := array(select s.lsx from public.lsx_summary s where s.cat = case when ct = '-' then '' else ct end); end if;
  if p_col = 'stage' then
    select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('v', g.name, 'n', coalesce(c.n, 0)) order by g.seq, g.name), '[]'::jsonb), 'more', false) into res
      from public.stages g
      left join (select z.stage, sum(z.n) as n from public.lsx_stage z where z.stage = any(sc) and (lx is null or z.lsx = any(lx)) group by 1) c on c.stage = g.name
     where g.name = any(sc) and (qn is null or strpos(public.v8_norm(g.name), qn) > 0);
    return res;
  end if;
  ss := array(select s from unnest(sc) s where s = any(coalesce(p_stages, sc)));
  with w as (
    select coalesce(public.v8_trim(case p_col when 'lsx' then x.lsx when 'mat' then i.material else i.dim_t end), '') as val, count(*) as n
      from public.item_sum x join public.items i on i.id = x.item_id
     where x.stg && ss and (lx is null or x.lsx = any(lx))
     group by 1
  ), f as (select val, n from w where qn is null or strpos(public.v8_norm(val), qn) > 0
  ), t as (select val, n, case when p_col = 'thk' then public.v81_thk(val) else public.v81_nat(val) end as k from f order by 3, 1 limit lim + 1)
  select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('v', val, 'n', n) order by k, val) filter (where rn <= lim), '[]'::jsonb), 'more', count(*) > lim)
    into res from (select t.*, row_number() over (order by k, val) rn from t) z;
  return res;
end $$;

-- Chi tiết theo công đoạn: như 0016, thêm bộ lọc cat và thu hẹp theo LSX trước khi đọc chi tiết
create or replace function public.nest_page(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 50) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare td date := public.v8_today(); lim int := least(greatest(coalesce(p_limit, 50), 1), 1000);
  sc text[]; ss text[]; cs text; pats text[]; terms text[]; fl text[]; fx text[]; fm text[]; ft text[]; sst text; srt text; na boolean;
  cur jsonb; ck text; cid uuid; ids uuid[]; ks text[]; nxt text; rws jsonb; tabs jsonb; nl int; ct text; lx text[];
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_tab() then raise exception 'Bạn chưa được cấp quyền mở tab Nesting. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if lim > 200 and not public.nest_exp() then raise exception 'Bạn chưa được cấp quyền “Xuất Excel Nesting”. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  p_f := coalesce(p_f, '{}'::jsonb);
  if jsonb_typeof(p_f) <> 'object' then raise exception 'Tham số không hợp lệ: p_f (cần đối tượng bộ lọc)'; end if;

  sc := public.nest_scope();
  fx := public.nest_arr(p_f, 'stages');
  ss := array(select s from unnest(sc) s where s = any(fx));          -- công đoạn ngoài phạm vi / đã đổi tên: bỏ qua
  if cardinality(ss) = 0 then return jsonb_build_object('stage', null, 'rows', '[]'::jsonb, 'next', null, 'n_lsx', 0, 'tabs', '[]'::jsonb); end if;
  cs := coalesce((select s from unnest(ss) s where s = p_f ->> 'stage'), ss[1]);

  terms := array(select public.v8_norm(public.v8_trim(t)) from regexp_split_to_table(coalesce(p_f ->> 'q', ''), '[,;\n]+') t where public.v8_trim(t) <> '');
  pats := nullif(array(select public.v81_pat(t) from regexp_split_to_table(coalesce(p_f ->> 'q', ''), '[,;\n]+') t where public.v8_trim(t) <> ''), '{}');
  fl := coalesce(public.nest_arr(p_f, 'qf'), array['lsx', 'code', 'name', 'item', 'mat']);
  if not fl <@ array['lsx', 'code', 'name', 'item', 'mat'] then raise exception 'Tham số không hợp lệ: qf (chỉ nhận lsx, code, name, item, mat)'; end if;
  fx := public.nest_arr(p_f, 'f_lsx'); fm := public.nest_arr(p_f, 'f_mat'); ft := public.nest_arr(p_f, 'f_thk');
  sst := nullif(p_f ->> 'st', '');
  if sst is not null and sst not in ('open', 'todo', 'doing', 'late', 'done') then raise exception 'Tham số không hợp lệ: st (chỉ nhận open, todo, doing, late, done)'; end if;
  srt := coalesce(nullif(p_f ->> 'sort', ''), 'lsx');
  if srt not in ('lsx', 'mat') then raise exception 'Tham số không hợp lệ: sort (chỉ nhận lsx, mat)'; end if;
  na := coalesce(p_f -> 'noasm' = 'true'::jsonb, false);
  -- thu hẹp theo LSX trước (mã hạng mục, LSX đang chọn) để dùng chỉ mục, không quét mọi chi tiết
  ct := public.nest_cat_arg(p_f ->> 'cat');
  if ct is not null or fx is not null then
    lx := array(select s.lsx from public.lsx_summary s where (ct is null or s.cat = case when ct = '-' then '' else ct end) and (fx is null or public.v8_trim(s.lsx) = any(fx)));
  end if;
  cur := public.v81_cur(p_after);
  begin ck := cur ->> 'k'; cid := (cur ->> 'id')::uuid;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;

  select array_agg(z.item_id order by z.o), array_agg(z.k order by z.o) into ids, ks
    from (select y.*, row_number() over () as o from (
            select x.item_id, case when srt = 'lsx' then x.rkey else x.dkey end as k
              from public.item_sum x join public.items i on i.id = x.item_id
             where x.stg @> array[cs]
               and public.nest_match(x.srch, i.material, pats, terms, fl)
               and (lx is null or x.lsx = any(lx))
               and (fm is null or coalesce(public.v8_trim(i.material), '') = any(fm))
               and (ft is null or coalesce(public.v8_trim(i.dim_t), '') = any(ft))
               and (sst is null or case when sst = 'open' then public.v81_stk(x.stg, x.pn, x.pu, cs, td) <> 'done'
                                        else public.v81_stk(x.stg, x.pn, x.pu, cs, td) = sst end)
               and (not na or not public.nest_asm(i))
               and (ck is null or (case when srt = 'lsx' then x.rkey else x.dkey end, x.item_id) > (ck collate "C", cid))
             order by 2, 1 limit lim + 1) y) z;
  if coalesce(cardinality(ids), 0) > lim then nxt := jsonb_build_object('k', ks[lim], 'id', ids[lim])::text; ids := ids[1:lim]; end if;

  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'lsx', i.lsx, 'item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
           'material', i.material, 'dim_l', i.dim_l, 'dim_w', i.dim_w, 'dim_t', i.dim_t, 'shape', i.shape, 'dn', i.dn, 'dt', i.dt,
           'sp', i.qty_per_product, 'qty', i.qty_required, 'kl_dh', i.kl_dh, 'tech_note', i.tech_note,
           'prv', q.prv, 'nos', q.nos, 'nxt', q.nxt, 'st', public.v81_stk(x.stg, x.pn, x.pu, cs, td), 'asm', public.nest_asm(i)) order by o.o), '[]'::jsonb)
    into rws
    from unnest(ids) with ordinality o(id, o)
    join public.items i on i.id = o.id
    join public.item_sum x on x.item_id = o.id
    cross join lateral public.nest_seq(i.steps, cs) q;

  if ck is null and pats is null and fm is null and ft is null and sst is null and not na then
    -- không có bộ lọc nào xuống tới chi tiết: lấy số đã cộng sẵn
    with r as materialized (select z.* from public.lsx_stage z where z.stage = any(ss) and (lx is null or z.lsx = any(lx))),
         a as (select r.stage, sum(r.n) as n, count(*) as l, sum(r.q) as q, sum(r.k) as k from r group by 1)
    select jsonb_agg(jsonb_build_object('stage', t.s, 'n', coalesce(a.n, 0), 'lsx', coalesce(a.l, 0), 'qty', coalesce(a.q, 0), 'kl', coalesce(a.k, 0)) order by t.o),
           (select count(distinct r.lsx) from r)
      into tabs, nl
      from unnest(ss) with ordinality t(s, o) left join a on a.stage = t.s;
    return jsonb_build_object('stage', cs, 'rows', rws, 'next', nxt, 'n_lsx', nl, 'tabs', tabs);
  elsif ck is null then
    with r as materialized (
      select u.s, x.lsx, i.qty_required as qty, i.kl_dh as kl
        from public.item_sum x join public.items i on i.id = x.item_id
        cross join lateral (select distinct g.s from unnest(x.stg) g(s) where g.s = any(ss)) u
       where x.stg && ss
         and public.nest_match(x.srch, i.material, pats, terms, fl)
         and (lx is null or x.lsx = any(lx))
         and (fm is null or coalesce(public.v8_trim(i.material), '') = any(fm))
         and (ft is null or coalesce(public.v8_trim(i.dim_t), '') = any(ft))
         and (sst is null or case when sst = 'open' then public.v81_stk(x.stg, x.pn, x.pu, u.s, td) <> 'done'
                                  else public.v81_stk(x.stg, x.pn, x.pu, u.s, td) = sst end)
         and (not na or not public.nest_asm(i))
    ), a as (select s, count(*) as n, count(distinct lsx) as l, coalesce(sum(qty), 0) as q, coalesce(sum(kl), 0) as k from r group by s)
    select jsonb_agg(jsonb_build_object('stage', t.s, 'n', coalesce(a.n, 0), 'lsx', coalesce(a.l, 0), 'qty', coalesce(a.q, 0), 'kl', coalesce(a.k, 0)) order by t.o),
           (select count(distinct lsx) from r)
      into tabs, nl
      from unnest(ss) with ordinality t(s, o) left join a on a.s = t.s;
    return jsonb_build_object('stage', cs, 'rows', rws, 'next', nxt, 'n_lsx', nl, 'tabs', tabs);
  end if;
  return jsonb_build_object('stage', cs, 'rows', rws, 'next', nxt);
end $$;

do $$ declare f text; begin
  foreach f in array array['lsx_stage_refresh(text[])', 'lsx_stage_from_items()', 'lsx_stage_from_stages()', 'nest_lsxc(text, text, text, text[])', 'nest_cat_arg(text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['nest_cats(text, text)', 'nest_lsx(text, text, int, text)', 'nest_stat(jsonb, text, int)', 'nest_cols(text[])',
    'nest_opts(text, text, text[], int, text)', 'nest_page(jsonb, text, int)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- B. PHÂN QUYỀN THEO CHỨC VỤ: 6 chức vụ × tab × Xem / Thêm / Sửa / Xóa + chức năng riêng, chỉnh thêm cho từng người
--    Mã quyền "tab.quyền" (ví dụ data.t). profiles.perms của tài khoản đã gán chức vụ:
--      {v:2, cv, add[], del[], all, r[], tabs[], acts{}, groups{}, old{}}; r = quyền thực tế, tabs/acts/groups = dạng cũ dựng từ r
--      để mọi hàm đã có tiếp tục chạy. Tài khoản chưa gán chức vụ (không có r): giữ nguyên quyền cũ, không hàm nào dưới đây siết thêm.
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.perm_codes() returns table (o int, code text, label text)
language sql immutable set search_path = public, pg_temp as $$
  select row_number() over ()::int, c, l from (values
    ('ovw.x', 'Tổng quan · Xem'),
    ('rep.x', 'Báo cáo tiến độ · Xem'), ('rep.xl', 'Báo cáo tiến độ · Xuất Excel'),
    ('syn.x', 'Báo cáo đồng bộ · Xem'), ('syn.xl', 'Báo cáo đồng bộ · Xuất Excel'),
    ('his.x', 'Lịch sử · Xem'), ('his.xl', 'Lịch sử · Xuất Excel'),
    ('scan.x', 'Nhập tiến độ · Xem'), ('scan.t', 'Nhập tiến độ · Báo tiến độ'), ('scan.d', 'Nhập tiến độ · Hoàn tác lần báo của mình'),
    ('scan.cg', 'Nhập tiến độ · Nhận / trả chuyển giao'),
    ('data.x', 'Lệnh & In QR · Xem'), ('data.t', 'Lệnh & In QR · Import lệnh'), ('data.s', 'Lệnh & In QR · Sửa chi tiết'), ('data.d', 'Lệnh & In QR · Xóa chi tiết'),
    ('data.huy', 'Lệnh & In QR · Báo hủy / khôi phục'), ('data.qr', 'Lệnh & In QR · In nhãn QR'), ('data.cn', 'Lệnh & In QR · In công nghệ máy'),
    ('data.cfg', 'Lệnh & In QR · Cấu hình công nghệ máy'), ('data.xl', 'Lệnh & In QR · Xuất Excel'),
    ('nest.x', 'Nesting · Xem'), ('nest.xl', 'Nesting · Xuất Excel'),
    ('bb.x', 'Tạo BBGH · Xem'), ('bb.t', 'Tạo BBGH · Lập biên bản'), ('bb.s', 'Tạo BBGH · Sửa biên bản'), ('bb.in', 'Tạo BBGH · In biên bản'),
    ('esign.x', 'Ký E-Sign · Xem'), ('esign.t', 'Ký E-Sign · Tạo hồ sơ'), ('esign.d', 'Ký E-Sign · Hủy hồ sơ'), ('esign.ky', 'Ký E-Sign · Ký / từ chối'),
    ('chk.x', 'Scan kiểm tra · Xem'), ('chk.loi', 'Scan kiểm tra · Ghi lỗi'), ('chk.dat', 'Scan kiểm tra · Ghi đạt'),
    ('qc.x', 'Kiểm soát chất lượng · Xem'), ('qc.t', 'Kiểm soát chất lượng · Ghi lỗi từ lô'), ('qc.s', 'Kiểm soát chất lượng · Sửa phiếu'),
    ('qc.d', 'Kiểm soát chất lượng · Xóa phiếu'), ('qc.xp', 'Kiểm soát chất lượng · Xử lý phiếu'), ('qc.lo', 'Kiểm soát chất lượng · Xác nhận lô đạt'),
    ('qc.ht', 'Kiểm soát chất lượng · Hoàn tác xử lý'), ('qc.xl', 'Kiểm soát chất lượng · Xuất Excel'),
    ('qcat.x', 'Danh mục chất lượng · Xem'), ('qcat.t', 'Danh mục chất lượng · Thêm'), ('qcat.s', 'Danh mục chất lượng · Sửa'), ('qcat.d', 'Danh mục chất lượng · Xóa'),
    ('cat.x', 'Danh mục sản xuất · Xem'), ('cat.t', 'Danh mục sản xuất · Thêm'), ('cat.s', 'Danh mục sản xuất · Sửa'), ('cat.d', 'Danh mục sản xuất · Xóa'),
    ('cat.xl', 'Danh mục sản xuất · Nhập / xuất Excel')) v(c, l)
$$;
create or replace function public.perm_label(k text) returns text
language sql immutable set search_path = public, pg_temp as $$ select coalesce((select c.label from public.perm_codes() c where c.code = k), k) $$;

create table if not exists public.role_rights (
  cv         text primary key,
  o          int not null,
  name       text not null,
  base       text not null check (base in ('admin', 'user', 'manager', 'qc')),   -- vai trò nền trong profiles.role
  r          text[] not null default '{}',
  updated_at timestamptz not null default now(),
  updated_by text
);
comment on table public.role_rights is 'Quyền mặc định của từng chức vụ. Chỉ sửa qua perm_role_save / perm_import.';
alter table public.role_rights enable row level security;
revoke all on public.role_rights from public, anon, authenticated;
insert into public.role_rights (cv, o, name, base, r) values
  ('qt', 1, 'Quản trị', 'admin', array(select code from public.perm_codes())),
  ('ql', 2, 'Quản lý', 'manager', '{ovw.x,rep.x,rep.xl,syn.x,syn.xl,his.x,his.xl,scan.x,data.x,data.qr,data.xl,nest.x,nest.xl,bb.x,esign.x,esign.ky,chk.x,qc.x,qc.xl,qcat.x,cat.x}'),
  ('kh', 3, 'Kế hoạch', 'user', '{ovw.x,rep.x,rep.xl,syn.x,syn.xl,his.x,his.xl,data.x,data.t,data.s,data.d,data.huy,data.qr,data.xl,nest.x,nest.xl,bb.x,esign.x,esign.ky,qc.x,cat.x,cat.t,cat.s,cat.d,cat.xl}'),
  ('kt', 4, 'Kỹ thuật', 'user', '{ovw.x,data.x,nest.x,nest.xl}'),
  ('cl', 5, 'Chất lượng', 'qc', '{ovw.x,rep.x,esign.x,esign.ky,chk.x,chk.loi,chk.dat,qc.x,qc.t,qc.s,qc.d,qc.xp,qc.lo,qc.ht,qc.xl,qcat.x,qcat.t,qcat.s}'),
  ('nv', 6, 'Nhân viên', 'user', '{ovw.x,rep.x,syn.x,his.x,scan.x,scan.t,scan.d,scan.cg,chk.x}')
on conflict (cv) do nothing;

-- Nhật ký thay đổi danh mục, quyền
create table if not exists public.cfg_log (
  id    bigint generated always as identity primary key,
  at    timestamptz not null default now(),
  uid   uuid,
  name  text,
  kind  text not null check (kind in ('cat', 'qcat', 'role', 'user')),
  what  text not null,
  d     jsonb not null default '{}'::jsonb
);
comment on table public.cfg_log is 'Ai đổi danh mục sản xuất (cat), danh mục chất lượng (qcat), lúc nào. Chỉ đọc qua cfg_log_page.';
create index if not exists cfg_log_kind on public.cfg_log (kind, id desc);
alter table public.cfg_log enable row level security;
revoke all on public.cfg_log from public, anon, authenticated;
create or replace function public.cfg_log_add(p_kind text, p_what text, p_d jsonb) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.cfg_log (uid, name, kind, what, d)
  values (auth.uid(), (select coalesce(nullif(p.full_name, ''), split_part(p.email, '@', 1)) from public.profiles p where p.id = auth.uid()), p_kind, p_what, coalesce(p_d, '{}'::jsonb))
$$;

create or replace function public.jarr(p jsonb) returns text[]
language sql immutable set search_path = public, pg_temp as $$
  select case when jsonb_typeof(p) = 'array' then array(select jsonb_array_elements_text(p)) else '{}'::text[] end
$$;

-- Kiểm quyền --------------------------------------------------------------------------------------------------------------
create or replace function public.perm_v2() returns boolean                                       -- tài khoản đã gán chức vụ (không phải quản trị)
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.profiles p where p.id = auth.uid() and p.role <> 'admin' and jsonb_typeof(p.perms -> 'r') = 'array')
$$;
create or replace function public.can_do(variadic k text[]) returns boolean                        -- có một trong các quyền
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.profiles p where p.id = auth.uid() and not coalesce(p.locked, false)
                  and (p.role = 'admin' or (jsonb_typeof(p.perms -> 'r') = 'array' and (p.perms -> 'r') ?| k)))
$$;
create or replace function public.perm_need(variadic k text[]) returns void                        -- chặn khi đã gán chức vụ mà thiếu quyền; tài khoản quyền cũ: bỏ qua
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if public.perm_v2() and not public.can_do(variadic k) then
    raise exception 'Bạn chưa được cấp quyền “%”. Nhờ quản trị viên cấp ở Nhân sự › Phân quyền.', public.perm_label(k[1]);
  end if;
end $$;

create or replace function public.my_stages() returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select case when public.is_manager() or exists (select 1 from public.profiles p where p.id = auth.uid() and not p.locked
                                                     and jsonb_typeof(p.perms -> 'r') = 'array' and p.perms -> 'all' = 'true'::jsonb)
              then (select coalesce(array_agg(g.name order by g.seq, g.name), '{}') from public.stages g)
              else public.my_stages_base() end
$$;

create or replace function public.rr_perm(k text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((
    select case when jsonb_typeof(p.perms -> 'r') = 'array' then coalesce((p.perms -> 'acts' ->> k)::boolean, false)
                else k <> 'cncfg' and coalesce(case when jsonb_typeof(p.perms -> 'acts' -> k) = 'boolean' then (p.perms -> 'acts' ->> k)::boolean end,
                                               p.role = 'manager' and k = 'print') end
      from public.profiles p where p.id = auth.uid() and p.role in ('manager', 'qc') and not p.locked), false)
$$;

create or replace function public.cn_cfg_can() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or case when public.perm_v2() then public.can_do('data.cfg') else not public.is_ro() and public.has_perm('cncfg') end
$$;
create or replace function public.nest_exp() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.nest_tab() and (public.is_admin() or case when public.perm_v2() then public.can_do('nest.xl')
                                                          when public.is_ro() then public.rr_perm('nest') else public.has_perm('nest') end)
$$;
create or replace function public.qc_can_edit(p_stage text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or (case when public.perm_v2() then public.can_do('chk.loi', 'chk.dat', 'qc.t', 'qc.s', 'qc.d', 'qc.xp', 'qc.lo', 'qc.ht') else public.is_qc() end
                               and p_stage = any(coalesce(public.my_stages(), '{}')))
$$;
create or replace function public.esign_ro() returns boolean                                       -- không được tạo hồ sơ trình ký
language sql stable security definer set search_path = public, pg_temp as $$
  select case when public.perm_v2() then not public.can_do('esign.t') else public.is_ro() end
$$;
create or replace function public.esign_ro_huy() returns boolean                                   -- không được hủy hồ sơ trình ký
language sql stable security definer set search_path = public, pg_temp as $$
  select case when public.perm_v2() then not public.can_do('esign.d') else public.is_ro() end
$$;
create or replace function public.esign_can_create() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select auth.uid() is not null and not public.esign_ro() and public.esign_tab(auth.uid())
$$;

-- Ghi thẳng vào bảng (không qua hàm) của tài khoản đã gán chức vụ: đối chiếu bảng + thao tác. Ghi qua hàm: hàm đã tự kiểm ở mục dưới.
-- Vai trò Quản lý / QC theo quyền cũ: giữ nguyên cách chặn của 0011 / 0012 / 0018.
create or replace function public.mgr_block() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare r text; v2 boolean; k text; need text;
begin
  select p.role, jsonb_typeof(p.perms -> 'r') = 'array' into r, v2 from public.profiles p
   where p.id = auth.uid() and p.role <> 'admin' and not p.locked and (p.role in ('manager', 'qc') or jsonb_typeof(p.perms -> 'r') = 'array');
  if r is null then return null; end if;
  k := public.rr_ctx_key();
  if coalesce(v2, false) then
    if k = 'ho' then perform public.perm_need('scan.cg', 'scan.t'); end if;                          -- ack_handovers viết bằng SQL, không tự kiểm được
    if k is not null or pg_trigger_depth() > 1 or tg_table_name in ('stages', 'app_settings') then return null; end if;   -- 2 bảng danh mục: chính sách + trigger riêng
    need := case tg_table_name
      when 'items' then case tg_op when 'INSERT' then 'data.t' when 'UPDATE' then 'data.s' else 'data.d' end
      when 'progress' then case tg_op when 'INSERT' then 'scan.t' else 'scan.d' end
      when 'handover' then 'scan.cg' end;
    if need is null then raise exception 'Chỉ quản trị viên được sửa dữ liệu này'; end if;
    perform public.perm_need(need);
    return null;
  end if;
  if k = 'qc' then return null; end if;                                  -- hàm QC tự kiểm quyền
  if k is null and tg_table_name = 'items' and tg_op in ('INSERT', 'UPDATE') then k := 'import'; end if;
  if k is not null and k <> '-' and public.rr_perm(k) then return null; end if;
  if r = 'manager' then
    raise exception 'Vai trò Quản lý chỉ được xem: %. Nhờ quản trị viên tích quyền ở Nhân sự › Phân quyền › “Được thực hiện” nếu cần.',
      coalesce('chưa được cấp quyền “' || public.rr_act_label(k) || '”', 'không có quyền sửa, xóa, xác nhận tiến độ, lập BBGH hay đổi thiết lập');
  end if;
  raise exception 'Vai trò Kiểm soát chất lượng: %. Nhờ quản trị viên tích quyền ở Nhân sự › Phân quyền › “Được thực hiện” nếu cần.',
    coalesce('chưa được cấp quyền “' || public.rr_act_label(k) || '”', 'chỉ ghi / xử lý phiếu lỗi, không sửa dữ liệu sản xuất hay thiết lập');
end $$;

-- Thêm dòng kiểm quyền vào đầu các hàm đã có, phần còn lại của hàm giữ nguyên từng chữ. Nhiều mã = chỉ cần một.
-- Bản vá sau dựng lại hàm nào trong danh sách này thì giữ dòng perm_need ở đầu hàm.
do $$ declare x record; f regprocedure; d text; n int; begin
  for x in select * from (values
    ('rep_page(jsonb, text, int)', '{rep.x}'), ('rep_totals(jsonb)', '{rep.x}'), ('syn_lsx(text, text, text, int)', '{syn.x}'),
    ('his_page(text, timestamptz, int)', '{his.x}'), ('his_detail(uuid, int, int)', '{his.x}'), ('his_export(text, text, int)', '{his.xl}'),
    ('data_page(jsonb, text, int)', '{data.x}'), ('data_page_off(jsonb, text, int)', '{data.x}'), ('data_ids(jsonb)', '{data.x}'), ('ord_col_opts(text, text, int)', '{data.x}'),
    ('lsx_check()', '{data.x}'), ('cancel_get(uuid)', '{data.x}'), ('cancel_lsx(text)', '{data.huy}'),
    ('import_items(jsonb, text)', '{data.t}'), ('import_bom(jsonb, text)', '{data.t}'), ('items_delete(uuid[], boolean)', '{data.d}'),
    ('item_cancel(uuid[], text[], text, boolean)', '{data.huy}'), ('item_restore(uuid[], text)', '{data.huy}'),
    ('cn_items(text[], text[])', '{data.cn}'), ('cn_lsx_list()', '{data.cn}'),
    ('save_scans(jsonb, text)', '{scan.t}'), ('undo_scan(bigint)', '{scan.d}'), ('prog_tpl(text, text[], int)', '{scan.t}'), ('prog_imp_check(text, jsonb)', '{scan.t}'),
    ('report_received(jsonb)', '{scan.t}'), ('receive_handovers(jsonb)', '{scan.cg}'), ('confirm_handovers(jsonb)', '{scan.cg}'), ('return_handovers(jsonb)', '{scan.cg}'),
    ('delete_received(jsonb)', '{scan.cg}'),
    ('bb_list(text, text, int)', '{bb.x}'), ('bb_pending(text, text, int)', '{bb.x}'), ('bbgh_hist(text, bigint, int)', '{bb.x}'), ('bbgh_doc(bigint)', '{bb.x,esign.x}'),
    ('make_bbgh(jsonb, jsonb)', '{bb.t}'), ('make_bbgh_scan(jsonb, jsonb)', '{bb.t}'), ('bbgh_doc_update(bigint, jsonb)', '{bb.s}'),
    ('esign_list(text, text, text, int)', '{esign.x}'), ('esign_sign(bigint)', '{esign.ky}'), ('esign_refuse(bigint, text)', '{esign.ky}'),
    ('check_scan(text)', '{chk.x}'), ('qc_item(uuid)', '{chk.x,qc.x}'), ('qc_get(bigint)', '{qc.x,chk.x}'),
    ('qc_page(jsonb, text, int)', '{qc.x}'), ('qc_kpi(jsonb)', '{qc.x}'), ('qc_col_opts(text, int)', '{qc.x}'), ('qc_lots(jsonb, text, int)', '{qc.x}'), ('qc_lot_get(jsonb)', '{qc.x}'),
    ('qc_export(jsonb)', '{qc.xl}'), ('qc_create(jsonb)', '{chk.loi,qc.t}'), ('qc_update(bigint, jsonb, text)', '{qc.s}'), ('qc_resolve(bigint, text, text, numeric)', '{qc.xp}'),
    ('qc_delete(bigint, text)', '{qc.d}'), ('qc_undo(bigint, text)', '{qc.ht}'), ('qc_item_ok(uuid, text, int, text)', '{chk.dat}'),
    ('qc_lot_ok(jsonb, text)', '{qc.lo}'), ('qc_lot_ok_item(uuid, text, text)', '{qc.lo,chk.dat}'),
    ('qc_att_add(bigint, jsonb)', '{qc.s,qc.xp,chk.loi,qc.t}'), ('qc_att_del(bigint, text)', '{qc.s,qc.xp}')
  ) v(fn, ks) loop
    f := to_regprocedure('public.' || x.fn);
    if f is null then raise exception 'Không thấy hàm % trên máy chủ này: kiểm tra đã chạy đủ migrations trước 0020', x.fn; end if;
    d := replace(pg_get_functiondef(f), chr(13), '');
    d := regexp_replace(d, E'\n  perform public\\.perm_need\\([^\n]*', '', 'g');
    n := strpos(d, E'\nbegin\n');
    if n = 0 then raise exception 'Hàm % có cấu trúc khác dự kiến, không chèn được dòng kiểm quyền', x.fn; end if;
    execute substr(d, 1, n) || 'begin' || E'\n  perform public.perm_need(' || (select string_agg(quote_literal(z.c), ', ' order by z.o) from unnest(x.ks::text[]) with ordinality z(c, o))
            || ');   -- 0020' || substr(d, n + 6);
  end loop;
  -- Ba hàm E-Sign: quyền tạo / hủy theo chức vụ thay cho "vai trò hạn chế"
  for x in select * from (values ('esign_create(jsonb)', 'esign_ro()'), ('esign_cancel(bigint, text)', 'esign_ro_huy()'), ('esign_get(bigint)', 'esign_ro_huy()')) v(fn, ks) loop
    f := to_regprocedure('public.' || x.fn);
    if f is null then raise exception 'Không thấy hàm % trên máy chủ này', x.fn; end if;
    d := pg_get_functiondef(f);
    if strpos(d, 'public.' || x.ks) = 0 then
      if strpos(d, 'public.is_ro()') = 0 then raise exception 'Hàm % có cấu trúc khác dự kiến', x.fn; end if;
      execute replace(d, 'public.is_ro()', 'public.' || x.ks);
    end if;
  end loop;
end $$;

-- perm_at: tài khoản đã gán chức vụ tra thẳng bảng quyền; còn lại như cũ (hàm cũ giữ nguyên dưới tên perm_at_base)
do $$ declare d text; begin
  if to_regprocedure('public.perm_at_base(text, text)') is null then
    d := pg_get_functiondef('public.perm_at(text, text)'::regprocedure);
    execute replace(d, 'FUNCTION public.perm_at(', 'FUNCTION public.perm_at_base(');
  end if;
end $$;
create or replace function public.perm_at(k text, st text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select case when public.perm_v2()
              then public.can_do(case k when 'import' then 'data.t' when 'delete' then 'data.d' when 'print' then 'data.qr' when 'cn' then 'data.cn' when 'cncfg' then 'data.cfg'
                                        when 'nest' then 'nest.xl' when 'bbgh' then 'bb.t' when 'scan' then 'scan.t' when 'ho' then 'scan.cg' else k end)
              else public.perm_at_base(k, st) end
$$;

-- Dựng và lưu quyền -------------------------------------------------------------------------------------------------------
-- Quyền thực tế = (mẫu chức vụ ∪ thêm) − bớt; có quyền con thì phải có Xem, bỏ Xem thì bỏ cả tab
create or replace function public.perm_eff(p_base text[], p_add text[], p_del text[]) returns text[]
language sql stable set search_path = public, pg_temp as $$
  with a as (select unnest(p_base) as c union select unnest(p_add) union select split_part(x, '.', 1) || '.x' from unnest(p_add) x),
       b as (select a.c from a where not (a.c = any(p_del)) or a.c = 'ovw.x')
  select coalesce(array_agg(z.code order by z.o), '{}') from public.perm_codes() z
   where z.code in (select b.c from b) and (split_part(z.code, '.', 1) || '.x') in (select b.c from b)
$$;
create or replace function public.perm_build(p_cv text, p_add text[], p_del text[], p_all boolean, p_groups text[], p_old jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_b text[]; v_r text[]; v_a text[]; v_e text[]; t jsonb; ac jsonb;
begin
  select g.r into v_b from public.role_rights g where g.cv = p_cv;
  if v_b is null then raise exception 'Chức vụ không hợp lệ: %', p_cv; end if;
  if p_cv = 'qt' then return jsonb_strip_nulls(jsonb_build_object('cv', 'qt', 'old', p_old)); end if;
  v_r := public.perm_eff(v_b, coalesce(p_add, '{}'), coalesce(p_del, '{}'));
  v_a := array(select z.code from public.perm_codes() z where z.code = any(v_r) and not (z.code = any(v_b)) order by z.o);
  v_e := array(select z.code from public.perm_codes() z where z.code = any(v_b) and not (z.code = any(v_r)) order by z.o);
  t := (select coalesce(jsonb_agg(x), '[]'::jsonb) from unnest(array['scan', 'chk', 'rep', 'syn', 'his', 'data', 'nest', 'esign']) x where (x || '.x') = any(v_r));
  ac := jsonb_build_object('import', v_r && '{data.t,data.s,data.huy}'::text[], 'delete', 'data.d' = any(v_r), 'print', 'data.qr' = any(v_r), 'cn', 'data.cn' = any(v_r),
          'cncfg', 'data.cfg' = any(v_r), 'nest', 'nest.xl' = any(v_r), 'bbgh', 'bb.t' = any(v_r), 'scan', 'scan.t' = any(v_r), 'ho', 'scan.cg' = any(v_r));
  return jsonb_strip_nulls(jsonb_build_object('v', 2, 'cv', p_cv, 'add', to_jsonb(v_a), 'del', to_jsonb(v_e), 'all', coalesce(p_all, false), 'r', to_jsonb(v_r), 'tabs', t, 'acts', ac,
    'groups', (select jsonb_object_agg(g, jsonb_build_object('tabs', t, 'acts', ac)) from unnest(p_groups) g where coalesce(g, '') <> ''))) || case when p_old is null then '{}'::jsonb else jsonb_build_object('old', p_old) end;
end $$;

-- p = {cv, add[], del[], all, groups[], stages[]}; cv rỗng = trở về quyền cũ trước khi gán chức vụ. Hàm nội bộ, nơi gọi đã kiểm quản trị
create or replace function public.perm_put(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare v public.profiles; v_cv text := nullif(btrim(coalesce(p ->> 'cv', '')), ''); rl text; pm jsonb; st text[]; bad text;
begin
  select * into v from public.profiles x where x.id = p_id for update;
  if not found then raise exception 'Không tìm thấy nhân sự (có thể đã bị xóa)'; end if;
  if v_cv is null then
    if jsonb_typeof(v.perms -> 'old') is distinct from 'object' then
      if v.perms ? 'cv' then raise exception 'Tài khoản % tạo mới theo chức vụ nên không có quyền cũ để trở về', coalesce(v.full_name, v.email); end if;
      return;
    end if;
    rl := v.perms -> 'old' ->> 'role'; pm := nullif(v.perms -> 'old' -> 'perms', 'null'::jsonb);
  else
    select g.base into rl from public.role_rights g where g.cv = v_cv;
    if rl is null then raise exception 'Chức vụ không hợp lệ: %', v_cv; end if;
    select string_agg(x, ', ') into bad from unnest(public.jarr(p -> 'add') || public.jarr(p -> 'del')) x where not exists (select 1 from public.perm_codes() c where c.code = x);
    if bad is not null then raise exception 'Mã quyền không hợp lệ: %', bad; end if;
    pm := public.perm_build(v_cv, public.jarr(p -> 'add'), public.jarr(p -> 'del'), p -> 'all' = 'true'::jsonb, public.jarr(p -> 'groups'),
            case when coalesce(v.perms, '{}'::jsonb) ? 'cv' then v.perms -> 'old' when p -> 'new' = 'true'::jsonb then null
                 else jsonb_build_object('role', v.role, 'perms', v.perms) end);
  end if;
  if v.role = 'admin' and rl <> 'admin' then
    if p_id = auth.uid() then raise exception 'Không tự bỏ quyền Quản trị của chính mình. Nhờ quản trị viên khác.'; end if;
    if not exists (select 1 from public.profiles x where x.role = 'admin' and not x.locked and x.id <> p_id) then raise exception 'Phải còn ít nhất một quản trị viên đang hoạt động'; end if;
  end if;
  st := case when jsonb_typeof(p -> 'stages') = 'array' then array(select s.name from public.stages s where s.name = any(public.jarr(p -> 'stages')) order by s.seq, s.name) else v.stages end;
  update public.profiles x set role = rl, perms = pm, stages = st, stage = case when jsonb_typeof(p -> 'stages') = 'array' then st[1] else x.stage end where x.id = p_id;
end $$;

create or replace function public.perm_admin() returns void
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not (public.is_active() and public.is_admin()) then raise exception 'Chỉ quản trị viên được phân quyền'; end if;
end $$;

create or replace function public.perm_roles() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_admin();
  return (select jsonb_agg(jsonb_build_object('cv', g.cv, 'name', g.name, 'base', g.base, 'r', to_jsonb(g.r), 'at', g.updated_at, 'by', coalesce(g.updated_by, ''),
            'n', (select count(*) from public.profiles p where case when g.cv = 'qt' then p.role = 'admin' else p.role <> 'admin' and p.perms ->> 'cv' = g.cv end)) order by g.o) from public.role_rights g);
end $$;

create or replace function public.perm_save(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_admin();
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Tham số không hợp lệ'; end if;
  perform public.perm_put(p_id, p);
  return (select jsonb_build_object('role', x.role, 'perms', x.perms, 'stages', x.stages, 'stage', x.stage) from public.profiles x where x.id = p_id);
end $$;

-- Lưu quyền mẫu của chức vụ rồi dựng lại quyền của mọi người giữ chức vụ đó (phần thêm / bớt riêng từng người giữ nguyên)
create or replace function public.perm_role_put(p_cv text, p_r text[]) returns int
language plpgsql security definer set search_path = public, pg_temp as $$
declare v public.role_rights; v_r text[]; bad text; n int;
begin
  select * into v from public.role_rights g where g.cv = p_cv for update;
  if not found then raise exception 'Chức vụ không hợp lệ: %', p_cv; end if;
  if p_cv = 'qt' then raise exception 'Quản trị luôn có toàn quyền, không chỉnh được'; end if;
  select string_agg(x, ', ') into bad from unnest(p_r) x where not exists (select 1 from public.perm_codes() c where c.code = x);
  if bad is not null then raise exception 'Mã quyền không hợp lệ: %', bad; end if;
  v_r := public.perm_eff('{ovw.x}', coalesce(p_r, '{}'), '{}');
  if v_r @> v.r and v.r @> v_r then return 0; end if;
  update public.role_rights g set r = v_r, updated_at = now(),
         updated_by = (select coalesce(nullif(x.full_name, ''), split_part(x.email, '@', 1)) from public.profiles x where x.id = auth.uid()) where g.cv = p_cv;
  update public.profiles p set perms = public.perm_build(p_cv, public.jarr(p.perms -> 'add'), public.jarr(p.perms -> 'del'), p.perms -> 'all' = 'true'::jsonb,
           case when jsonb_typeof(p.perms -> 'groups') = 'object' then array(select jsonb_object_keys(p.perms -> 'groups')) else '{}' end, p.perms -> 'old')
   where p.perms ->> 'cv' = p_cv and p.role <> 'admin';
  get diagnostics n = row_count;
  return n;
end $$;
create or replace function public.perm_role_save(p_cv text, p_r text[]) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_admin();
  return jsonb_build_object('n', public.perm_role_put(p_cv, p_r));
end $$;

-- Nhập lại file phân quyền. p_roles = [{cv, r[]}], p_users = [{id, name, cv, r[], all, groups[], stages[]}] (r = quyền thực tế mong muốn; cv 'old' = trở về quyền cũ).
-- p_apply = false: chỉ kiểm tra và liệt kê thay đổi. Có lỗi ở bất kỳ dòng nào thì không ghi gì.
create or replace function public.perm_import(p_roles jsonb, p_users jsonb, p_apply boolean default false) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare e jsonb; g public.role_rights; v public.profiles; tpl jsonb; v_r text[]; v_b text[]; cur text[]; nm text; bad text; errs jsonb := '[]'::jsonb; ch jsonb := '[]'::jsonb;
  ad text[]; de text[]; v_cv text; cv0 text; sc boolean; gs text[]; st text[]; nr int := 0; nu int := 0;
begin
  perform public.perm_admin();
  if jsonb_typeof(coalesce(p_roles, '[]'::jsonb)) <> 'array' or jsonb_typeof(coalesce(p_users, '[]'::jsonb)) <> 'array' then raise exception 'Tham số không hợp lệ'; end if;
  if jsonb_array_length(coalesce(p_users, '[]'::jsonb)) > 2000 then raise exception 'Mỗi lần nhập tối đa 2.000 nhân sự'; end if;
  select jsonb_object_agg(z.cv, to_jsonb(z.r)) into tpl from public.role_rights z;
  for e in select x from jsonb_array_elements(coalesce(p_roles, '[]'::jsonb)) x loop
    select * into g from public.role_rights z where z.cv = e ->> 'cv';
    if not found then errs := errs || to_jsonb('Chức vụ không hợp lệ: ' || coalesce(e ->> 'cv', '(trống)')); continue; end if;
    continue when g.cv = 'qt';
    select string_agg(y, ', ') into bad from unnest(public.jarr(e -> 'r')) y where not exists (select 1 from public.perm_codes() c where c.code = y);
    if bad is not null then errs := errs || to_jsonb('Chức vụ ' || g.name || ': mã quyền không hợp lệ ' || bad); continue; end if;
    v_r := public.perm_eff('{ovw.x}', public.jarr(e -> 'r'), '{}');
    tpl := tpl || jsonb_build_object(g.cv, to_jsonb(v_r));
    if not (v_r @> g.r and g.r @> v_r) then
      nr := nr + 1;
      ch := ch || jsonb_build_object('t', 'role', 'name', g.name, 'add', (select coalesce(jsonb_agg(public.perm_label(y)), '[]'::jsonb) from unnest(v_r) y where not (y = any(g.r))),
                                     'del', (select coalesce(jsonb_agg(public.perm_label(y)), '[]'::jsonb) from unnest(g.r) y where not (y = any(v_r))));
    end if;
  end loop;
  if p_apply and jsonb_array_length(errs) = 0 then
    for e in select x from jsonb_array_elements(coalesce(p_roles, '[]'::jsonb)) x where x ->> 'cv' <> 'qt' loop perform public.perm_role_put(e ->> 'cv', public.jarr(e -> 'r')); end loop;
  end if;
  for e in select x from jsonb_array_elements(coalesce(p_users, '[]'::jsonb)) x loop
    v_cv := nullif(btrim(coalesce(e ->> 'cv', '')), '');
    continue when v_cv is null;                                            -- để trống chức vụ = giữ quyền cũ
    select * into v from public.profiles p where p.id = (e ->> 'id')::uuid;
    if not found then errs := errs || to_jsonb('Không tìm thấy nhân sự ' || coalesce(e ->> 'name', e ->> 'id', '?')); continue; end if;
    nm := coalesce(nullif(v.full_name, ''), split_part(v.email, '@', 1));
    if v_cv = 'old' then                                                  -- trở về quyền trước khi gán chức vụ (file tải trước đó)
      continue when not coalesce(v.perms, '{}'::jsonb) ? 'cv';
      if jsonb_typeof(v.perms -> 'old') is distinct from 'object' then errs := errs || to_jsonb(nm || ': tài khoản tạo mới theo chức vụ nên không có quyền cũ để trở về'); continue; end if;
      if v.id = auth.uid() and v.role = 'admin' and v.perms -> 'old' ->> 'role' is distinct from 'admin' then errs := errs || to_jsonb('Không tự bỏ quyền Quản trị của chính mình: ' || nm); continue; end if;
      nu := nu + 1;
      ch := ch || jsonb_build_object('t', 'user', 'name', nm, 'code', split_part(v.email, '@', 1), 'cv0', case when v.role = 'admin' then 'qt' else v.perms ->> 'cv' end, 'cv', 'old', 'scope', false, 'add', '[]'::jsonb, 'del', '[]'::jsonb);
      if p_apply and jsonb_array_length(errs) = 0 then
        perform public.perm_put(v.id, case when jsonb_typeof(e -> 'stages') = 'array' then jsonb_build_object('stages', e -> 'stages') else '{}'::jsonb end);
      end if;
      continue;
    end if;
    if not tpl ? v_cv then errs := errs || to_jsonb(nm || ': chức vụ không hợp lệ ' || v_cv); continue; end if;
    v_b := public.jarr(tpl -> v_cv);
    select string_agg(y, ', ') into bad from unnest(public.jarr(e -> 'r')) y where not exists (select 1 from public.perm_codes() c where c.code = y);
    if bad is not null then errs := errs || to_jsonb(nm || ': mã quyền không hợp lệ ' || bad); continue; end if;
    v_r := case when v_cv = 'qt' then v_b else public.perm_eff('{ovw.x}', public.jarr(e -> 'r'), '{}') end;
    cv0 := case when v.role = 'admin' then 'qt' else v.perms ->> 'cv' end;
    cur := case when cv0 = 'qt' then public.jarr(tpl -> 'qt') else public.jarr(v.perms -> 'r') end;
    gs := array(select y from unnest(public.jarr(e -> 'groups')) y order by 1);
    st := array(select s.name from public.stages s where s.name = any(public.jarr(e -> 'stages')) order by s.name);
    sc := v_cv <> 'qt' and (coalesce(e -> 'all' = 'true'::jsonb, false) <> coalesce(v.perms -> 'all' = 'true'::jsonb, false)
          or gs is distinct from array(select y from jsonb_object_keys(case when jsonb_typeof(v.perms -> 'groups') = 'object' then v.perms -> 'groups' else '{}'::jsonb end) y order by 1)
          or st is distinct from array(select s.name from public.stages s where s.name = any(coalesce(v.stages, '{}')) order by s.name));
    ad := array(select y from unnest(v_r) y where not (y = any(cur))); de := array(select y from unnest(cur) y where not (y = any(v_r)));
    continue when v_cv is not distinct from cv0 and cardinality(ad) = 0 and cardinality(de) = 0 and not sc;
    nu := nu + 1;
    ch := ch || jsonb_build_object('t', 'user', 'name', nm, 'code', split_part(v.email, '@', 1), 'cv0', cv0, 'cv', v_cv, 'scope', sc,
            'add', case when cv0 is null then '[]'::jsonb else (select coalesce(jsonb_agg(public.perm_label(y)), '[]'::jsonb) from unnest(ad) y) end,
            'del', case when cv0 is null then '[]'::jsonb else (select coalesce(jsonb_agg(public.perm_label(y)), '[]'::jsonb) from unnest(de) y) end);
    if v.id = auth.uid() and v.role = 'admin' and v_cv <> 'qt' then errs := errs || to_jsonb('Không tự bỏ quyền Quản trị của chính mình: ' || nm); continue; end if;
    if p_apply and jsonb_array_length(errs) = 0 then
      perform public.perm_put(v.id, jsonb_build_object('cv', v_cv, 'add', (select coalesce(jsonb_agg(y), '[]'::jsonb) from unnest(v_r) y where not (y = any(v_b))),
             'del', (select coalesce(jsonb_agg(y), '[]'::jsonb) from unnest(v_b) y where not (y = any(v_r))), 'all', coalesce(e -> 'all' = 'true'::jsonb, false),
             'groups', to_jsonb(gs), 'stages', to_jsonb(st)));
    end if;
  end loop;
  if p_apply and jsonb_array_length(errs) > 0 then raise exception 'File có % lỗi nên chưa áp dụng dòng nào. Lỗi đầu tiên: %', jsonb_array_length(errs), errs ->> 0; end if;
  return jsonb_build_object('roles', nr, 'users', nu, 'changes', ch, 'errs', errs, 'applied', coalesce(p_apply, false));
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- C. DANH MỤC SẢN XUẤT (nhà máy, nhóm công đoạn, công đoạn, đơn vị giao nhận, hạng mục LSX) VÀ DANH MỤC CHẤT LƯỢNG (loại lỗi)
--    Ghi như cũ (bảng stages, app_settings), thêm quyền theo chức vụ. Thêm / sửa / xóa được nhận ra bằng cách so nội dung cũ và mới.
-- ---------------------------------------------------------------------------------------------------------------------
-- Các mục trong một giá trị danh mục: kind 1 = mục (thêm / xóa tính là Thêm / Xóa), kind 2 = thuộc tính của công đoạn (mọi thay đổi tính là Sửa)
create or replace function public.cat_items(p_key text, v jsonb) returns table (kind int, k text, label text, d jsonb)
language sql immutable set search_path = public, pg_temp as $$
  select distinct on (z.kind, z.k) z.kind, z.k, z.label, z.d from (
    select 1, coalesce(nullif(btrim(e ->> 'tax'), ''), lower(btrim(e ->> 'name'))), 'Đơn vị ' || (e ->> 'name'), e
      from jsonb_array_elements(case when jsonb_typeof(v -> 'list') = 'array' then v -> 'list' else '[]'::jsonb end) e where p_key = 'units' and jsonb_typeof(e) = 'object'
    union all
    select 1, upper(btrim(e ->> 'code')), 'Hạng mục LSX ' || (e ->> 'code'), e
      from jsonb_array_elements(case when jsonb_typeof(v -> 'list') = 'array' then v -> 'list' else '[]'::jsonb end) e where p_key = 'lsx_cats' and jsonb_typeof(e) = 'object'
    union all
    select 1, e, 'Loại lỗi ' || e, null::jsonb from unnest(public.jarr(v -> 'types')) e where p_key = 'qc'
    union all
    select 1, 'f|' || e, 'Nhà máy ' || e, null::jsonb from unnest(public.jarr(v -> 'list')) e where p_key = 'stage_groups'
    union all
    select 1, 's|' || (e ->> 'id'), 'Nhóm công đoạn ' || coalesce(e ->> 'n', ''), e
      from jsonb_array_elements(case when jsonb_typeof(v -> 'sub') = 'array' then v -> 'sub' else '[]'::jsonb end) e where p_key = 'stage_groups' and jsonb_typeof(e) = 'object'
    union all
    select 2, 'm|' || m.key, 'Công đoạn ' || m.key, jsonb_build_object('Nhà máy', m.value) from jsonb_each_text(case when jsonb_typeof(v -> 'map') = 'object' then v -> 'map' else '{}'::jsonb end) m where p_key = 'stage_groups'
    union all
    select 2, 'g|' || m.key, 'Công đoạn ' || m.key,
           jsonb_build_object('Nhóm', coalesce((select x ->> 'n' from jsonb_array_elements(case when jsonb_typeof(v -> 'sub') = 'array' then v -> 'sub' else '[]'::jsonb end) x where x ->> 'id' = m.value limit 1), m.value))
      from jsonb_each_text(case when jsonb_typeof(v -> 'smap') = 'object' then v -> 'smap' else '{}'::jsonb end) m where p_key = 'stage_groups'
  ) z(kind, k, label, d) where z.k is not null and z.k <> ''
$$;
create or replace function public.cat_diff(p_key text, a jsonb, b jsonb) returns jsonb
language sql immutable set search_path = public, pg_temp as $$
  with o as (select * from public.cat_items(p_key, a)), n as (select * from public.cat_items(p_key, b)),
       j as (select coalesce(n.kind, o.kind) as kind, coalesce(n.label, o.label) as label, o.k is null as ad, n.k is null as de, o.d as od, n.d as nd,
                    o.k is not null and n.k is not null and (o.d is distinct from n.d or o.label <> n.label) as ch
               from o full join n on n.kind = o.kind and n.k = o.k)
  select jsonb_strip_nulls(jsonb_build_object(
    'add', (select jsonb_agg(j.label order by j.label) from j where j.kind = 1 and j.ad),
    'del', (select jsonb_agg(j.label order by j.label) from j where j.kind = 1 and j.de),
    'chg', (select jsonb_agg(jsonb_build_object('t', j.label, 'a', coalesce(j.od, '{}'::jsonb), 'b', coalesce(j.nd, '{}'::jsonb)) order by j.label) from j where j.ch or (j.kind = 2 and (j.ad or j.de)))))
$$;
create or replace function public.cat_tab(p_key text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select case when p_key in ('stage_groups', 'units', 'lsx_cats') then 'cat' when p_key = 'qc' then 'qcat' end
$$;

-- Chặn ghi khi thiếu quyền Thêm / Sửa / Xóa tương ứng (chỉ xét tài khoản gán chức vụ; tài khoản quyền cũ đã bị chính sách bảng chặn)
create or replace function public.cat_guard() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare t text := public.cat_tab(new.key); ov jsonb; d jsonb;
begin
  if t is null or not public.perm_v2() then return new; end if;
  select a.value into ov from public.app_settings a where a.key = new.key;                          -- upsert: nhánh INSERT cũng so với bản đang có
  if ov is not distinct from new.value then return new; end if;
  d := public.cat_diff(new.key, ov, new.value);
  if d ? 'add' then perform public.perm_need(t || '.t'); end if;
  if d ? 'del' then perform public.perm_need(t || '.d'); end if;
  if d ? 'chg' or d = '{}'::jsonb then perform public.perm_need(t || '.s'); end if;
  return new;
end $$;
drop trigger if exists trg_cat_guard on public.app_settings;
create trigger trg_cat_guard before insert or update on public.app_settings for each row execute function public.cat_guard();

create or replace function public.cat_log_tg() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare t text := public.cat_tab(new.key); ov jsonb := case when tg_op = 'UPDATE' then old.value end; d jsonb; nm text;
begin
  if t is null or ov is not distinct from new.value then return null; end if;
  d := public.cat_diff(new.key, ov, new.value);
  if d = '{}'::jsonb then d := '{"ord": true}'::jsonb; end if;                                      -- chỉ đổi thứ tự
  nm := case new.key when 'units' then 'Đơn vị giao nhận' when 'lsx_cats' then 'Hạng mục LSX' when 'qc' then 'Loại lỗi QC' else 'Nhà máy · nhóm công đoạn' end;
  perform public.cfg_log_add(t, nm, d);
  return null;
end $$;
drop trigger if exists trg_cat_log on public.app_settings;
create trigger trg_cat_log after insert or update on public.app_settings for each row execute function public.cat_log_tg();

drop policy if exists "cat insert settings" on public.app_settings;
create policy "cat insert settings" on public.app_settings for insert to authenticated
  with check (key in ('stage_groups', 'units', 'lsx_cats', 'qc') and public.can_do(public.cat_tab(key) || '.t', public.cat_tab(key) || '.s', public.cat_tab(key) || '.d'));
drop policy if exists "cat update settings" on public.app_settings;
create policy "cat update settings" on public.app_settings for update to authenticated
  using (key in ('stage_groups', 'units', 'lsx_cats', 'qc') and public.can_do(public.cat_tab(key) || '.t', public.cat_tab(key) || '.s', public.cat_tab(key) || '.d'))
  with check (key in ('stage_groups', 'units', 'lsx_cats', 'qc'));

drop policy if exists "cat insert stages" on public.stages;
create policy "cat insert stages" on public.stages for insert to authenticated with check ((select public.can_do('cat.t')));
drop policy if exists "cat update stages" on public.stages;
create policy "cat update stages" on public.stages for update to authenticated using ((select public.can_do('cat.s', 'cat.t'))) with check ((select public.can_do('cat.s', 'cat.t')));
drop policy if exists "cat delete stages" on public.stages;
create policy "cat delete stages" on public.stages for delete to authenticated using ((select public.can_do('cat.d')));

-- Công đoạn đã phát sinh sản lượng / chuyển giao / phiếu lỗi: chỉ quản trị viên xóa được
create or replace function public.stage_use(p_stage text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.can_do('cat.x') then raise exception 'Bạn chưa được cấp quyền “Danh mục sản xuất · Xem”'; end if;
  return jsonb_build_object(
    'lsx', (select count(*) from public.lsx_stage z where z.stage = p_stage), 'items', (select coalesce(sum(z.n), 0) from public.lsx_stage z where z.stage = p_stage),
    'prog', (select count(*) from public.progress p where p.stage = p_stage),
    'ho', (select count(*) from public.handover h where h.from_stage = p_stage or h.to_stage = p_stage),
    'qc', (select count(*) from public.qc_ticket q where q.stage = p_stage));
end $$;
create or replace function public.stage_guard() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    if auth.uid() is not null and not public.is_admin()
       and (exists (select 1 from public.progress p where p.stage = old.name) or exists (select 1 from public.handover h where h.from_stage = old.name or h.to_stage = old.name)
            or exists (select 1 from public.qc_ticket q where q.stage = old.name)) then
      raise exception 'Công đoạn “%” đã phát sinh sản lượng, chuyển giao hoặc phiếu lỗi: chỉ quản trị viên được xóa', old.name;
    end if;
    return old;
  end if;
  if new.name is distinct from old.name then perform public.perm_need('cat.s'); end if;              -- đổi thứ tự khi thêm mới: chỉ cần Thêm hoặc Sửa
  return new;
end $$;
drop trigger if exists trg_stage_guard on public.stages;
create trigger trg_stage_guard before delete or update on public.stages for each row execute function public.stage_guard();

create or replace function public.stage_log_tg() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then perform public.cfg_log_add('cat', 'Công đoạn', jsonb_build_object('add', jsonb_build_array('Công đoạn ' || new.name)));
  elsif tg_op = 'DELETE' then perform public.cfg_log_add('cat', 'Công đoạn', jsonb_build_object('del', jsonb_build_array('Công đoạn ' || old.name)));
  elsif new.name is distinct from old.name then
    perform public.cfg_log_add('cat', 'Công đoạn', jsonb_build_object('chg', jsonb_build_array(jsonb_build_object('t', 'Tên công đoạn', 'a', jsonb_build_object('Tên', old.name), 'b', jsonb_build_object('Tên', new.name)))));
  end if;
  return null;
end $$;
drop trigger if exists trg_stage_log on public.stages;
create trigger trg_stage_log after insert or delete or update of name on public.stages for each row execute function public.stage_log_tg();

create or replace function public.stage_alias_add(p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  if public.perm_v2() then perform public.perm_need('data.t', 'cat.t', 'cat.s');
  elsif not (public.is_admin() or public.has_perm('import')) then raise exception 'Bạn chưa được cấp quyền nhập lệnh sản xuất'; end if;
  return jsonb_build_object('n', public.stage_alias_put(p_rows));
end $$;
create or replace function public.stage_alias_set(p_stage text, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare n int; d int; a0 jsonb; a1 jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.can_do('cat.s') then raise exception 'Bạn chưa được cấp quyền “Danh mục sản xuất · Sửa”. Nhờ quản trị viên cấp ở Nhân sự › Phân quyền.'; end if;
  select coalesce(jsonb_agg(a.alias || case when a.fac <> '' then ' (' || a.fac || ')' else '' end order by a.alias, a.fac), '[]'::jsonb) into a0 from public.stage_alias a where a.stage = p_stage;
  n := public.stage_alias_put((select coalesce(jsonb_agg(x || jsonb_build_object('stage', p_stage)), '[]'::jsonb) from jsonb_array_elements(p_rows) x));
  delete from public.stage_alias a where a.stage = p_stage
     and not exists (select 1 from jsonb_array_elements(p_rows) x
                      where public.stage_akey(x ->> 'alias') = a.akey and public.stage_akey(x ->> 'fac') = a.fkey);
  get diagnostics d = row_count;
  select coalesce(jsonb_agg(a.alias || case when a.fac <> '' then ' (' || a.fac || ')' else '' end order by a.alias, a.fac), '[]'::jsonb) into a1 from public.stage_alias a where a.stage = p_stage;
  if a0 <> a1 then
    perform public.cfg_log_add('cat', 'Tên tương đương', jsonb_build_object('chg', jsonb_build_array(jsonb_build_object('t', 'Công đoạn ' || p_stage, 'a', jsonb_build_object('Tên tương đương', a0), 'b', jsonb_build_object('Tên tương đương', a1)))));
  end if;
  return jsonb_build_object('n', n, 'del', d);
end $$;

-- Nhật ký thay đổi: danh mục sản xuất cần cat.x, danh mục chất lượng cần qcat.x
create or replace function public.cfg_log_page(p_kind text, p_after bigint default null, p_limit int default 50) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare lim int := least(greatest(coalesce(p_limit, 50), 1), 200); r jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_kind is null or p_kind not in ('cat', 'qcat') then raise exception 'Tham số không hợp lệ: p_kind (chỉ nhận cat, qcat)'; end if;
  if not public.can_do(p_kind || '.x') then raise exception 'Bạn chưa được cấp quyền “%”', public.perm_label(p_kind || '.x'); end if;
  select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'at', z.at, 'who', coalesce(z.name, 'Máy chủ'), 'kind', z.kind, 'what', z.what, 'd', z.d) order by z.id desc) filter (where z.o <= lim), '[]'::jsonb),
                            'next', case when count(*) > lim then min(z.id) filter (where z.o <= lim) end) into r
    from (select l.*, row_number() over (order by l.id desc) as o from public.cfg_log l where l.kind = p_kind and (p_after is null or l.id < p_after) order by l.id desc limit lim + 1) z;
  return r;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- D. TỔNG QUAN: phân tích theo mã hạng mục (THUNG, CHAS…). Cùng nguồn, cùng phạm vi, cùng cách xếp trạng thái với ovw_page
-- ---------------------------------------------------------------------------------------------------------------------
-- Nhiều giá trị trong một ô tìm → danh sách mẫu LIKE (ô trống: null). p_raw: giữ nguyên dấu, dùng với ILIKE (tab Lịch sử)
create or replace function public.v81_pats(p_q text, p_raw boolean default false) returns text[]
language sql immutable parallel safe set search_path = public, pg_temp as $$
  select nullif(array(select case when p_raw then '%' || replace(replace(replace(public.v8_trim(t), '\', '\\'), '%', '\%'), '_', '\_') || '%' else public.v81_pat(t) end
                        from regexp_split_to_table(coalesce(p_q, ''), '[,;\n]+') t where public.v8_trim(t) <> ''), '{}')
$$;
create or replace function public.ovw_cats(p_stage text default null, p_q text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; ss text[]; stg text := nullif(public.v8_trim(p_stage), ''); td date := public.v8_today(); pats text[] := public.v81_pats(p_q); r jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  adm := public.is_admin();
  ss := case when adm then array(select name from public.stages) else coalesce(public.my_stages(), '{}') end;
  if stg is not null then
    if not (stg = any(ss)) then raise exception 'Bạn chưa được phân công đoạn %', stg; end if;
    ss := array[stg];
  end if;
  with w as (
    select s.cat, s.n_items, a.sq, a.sr,
           case when adm and stg is null then case when s.n_items > 0 and s.n_done = s.n_items then 'done' when s.due_min_open < td then 'late' when s.n_started > 0 then 'doing' else 'todo' end
                else case when a.all_d then 'done' when a.m < td then 'late' when a.sq > 0 then 'doing' else 'todo' end end as st
      from public.lsx_summary s
      cross join lateral (select bool_and((x.v ->> 'd')::int >= (x.v ->> 't')::int) as all_d, min((x.v ->> 'm')::date) as m, sum((x.v ->> 'q')::numeric) as sq, sum((x.v ->> 'r')::numeric) as sr
                            from (select e.value as v from jsonb_each(s.per_stage) e where e.key = any(ss)) x) a
     where (adm and stg is null or s.per_stage ?| ss) and (pats is null or s.search like any(pats))
  ), g as (
    select w.cat, count(*) as n, count(*) filter (where w.st = 'todo') as todo, count(*) filter (where w.st = 'doing') as doing,
           count(*) filter (where w.st = 'late') as late, count(*) filter (where w.st = 'done') as done, sum(w.n_items) as items,
           coalesce(least(100, floor(100 * sum(w.sq) / nullif(sum(w.sr), 0)))::int, 0) as pct
      from w group by 1
  ), nm as (select upper(btrim(e ->> 'code')) as c, max(coalesce(btrim(e ->> 'name'), '')) as t
              from public.app_settings s, jsonb_array_elements(case when jsonb_typeof(s.value -> 'list') = 'array' then s.value -> 'list' else '[]'::jsonb end) e where s.key = 'lsx_cats' group by 1)
  select coalesce(jsonb_agg(jsonb_build_object('c', case when g.cat = '' then '-' else g.cat end, 'name', coalesce(nm.t, ''), 'n', g.n, 'todo', g.todo, 'doing', g.doing,
           'late', g.late, 'done', g.done, 'items', g.items, 'pct', g.pct) order by g.n desc, g.cat), '[]'::jsonb) into r
    from g left join nm on nm.c = g.cat;
  return r;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- E. TÌM NHIỀU GIÁ TRỊ: "LSX A, LSX B" ở ô tìm của mọi tab, ngăn cách bằng , ; hoặc xuống dòng, khớp bất kỳ giá trị nào. Một giá trị: kết quả như cũ.
--    Các hàm cũ được dựng lại từ bản đang có trên máy chủ, chỉ thay điều kiện tìm. Khác cấu trúc dự kiến thì báo lỗi, không bỏ qua.
-- ---------------------------------------------------------------------------------------------------------------------
do $$ declare x record; f regprocedure; d text; k text; n int; begin
  -- v81_rep_ctx trả pat dạng danh sách: đổi kiểu tham số ra nên phải dựng lại (hàm nội bộ của Báo cáo tiến độ)
  d := replace(pg_get_functiondef('public.v81_rep_ctx(jsonb)'::regprocedure), chr(13), '');
  if strpos(d, 'v81_pats(') = 0 then
    if strpos(d, 'OUT pat text,') = 0 or strpos(d, 'pat := public.v81_pat(p_f ->> ''q'');') = 0 then raise exception 'Hàm v81_rep_ctx có cấu trúc khác dự kiến'; end if;
    d := replace(replace(d, 'OUT pat text,', 'OUT pat text[],'), 'pat := public.v81_pat(p_f ->> ''q'');', 'pat := public.v81_pats(p_f ->> ''q'');');
    drop function public.v81_rep_ctx(jsonb);
    execute d;
  end if;
  revoke all on function public.v81_rep_ctx(jsonb) from public, anon, authenticated;

  perform set_config('check_function_bodies', 'off', true);                    -- một hàm thay nhiều đoạn: kiểm cú pháp một lần sau khi thay xong
  -- (hàm, số lần phải thay, đoạn cũ, đoạn mới). Đoạn cũ phải có mặt đúng số lần đó, sai thì dừng cả bản vá
  for x in select * from (values
    ('rep_page(jsonb, text, int)', 1, 'x.srch like c.pat', 'x.srch like any(c.pat)'),
    ('rep_totals(jsonb)', 1, 'x.srch like c.pat', 'x.srch like any(c.pat)'),
    ('v81_rep_lsx(jsonb, date)', 1, 'x.srch like c.pat', 'x.srch like any(c.pat)'),
    ('ovw_page(text, text, text, int, text)', 1, 'q text; pat text;', 'pat text[];'),
    ('ovw_page(text, text, text, int, text)', 1, $q$  q := nullif(public.v8_trim(p_q), '');
  pat := case when q is not null then '%' || replace(replace(replace(public.v8_norm(q), '\', '\\'), '%', '\%'), '_', '\_') || '%' end;$q$, '  pat := public.v81_pats(p_q);'),
    ('ovw_page(text, text, text, int, text)', 2, 'q is null or s.search like pat', 'pat is null or s.search like any(pat)'),
    ('ho_list(text, text, text, text, int)', 1, ' pat text;', ' pat text[];'),
    ('ho_list(text, text, text, text, int)', 1, 'public.v81_pat(p_q)', 'public.v81_pats(p_q)'),
    ('ho_list(text, text, text, text, int)', 3, ' like pat)', ' like any(pat))'),
    ('bb_list(text, text, int)', 1, ' pat text;', ' pat text[];'),
    ('bb_list(text, text, int)', 1, 'public.v81_pat(p_q)', 'public.v81_pats(p_q)'),
    ('bb_list(text, text, int)', 1, ' like pat', ' like any(pat)'),
    ('bb_pending(text, text, int)', 1, ' pat text;', ' pat text[];'),
    ('bb_pending(text, text, int)', 1, 'public.v81_pat(p_q)', 'public.v81_pats(p_q)'),
    ('bb_pending(text, text, int)', 1, ' like pat', ' like any(pat)'),
    ('his_page(text, timestamptz, int)', 1, 'q text; pat text;', 'pat text[];'),
    ('his_page(text, timestamptz, int)', 1, $q$  q := nullif(public.v8_trim(p_q), '');
  pat := case when q is not null then '%' || replace(replace(replace(q, '\', '\\'), '%', '\%'), '_', '\_') || '%' end;$q$, '  pat := public.v81_pats(p_q, true);'),
    ('his_page(text, timestamptz, int)', 4, 'h.lsx ilike pat', 'h.lsx ilike any(pat)'),
    ('his_export(text, text, int)', 1, ' pat text;', ' pat text[];'),
    ('his_export(text, text, int)', 1, ' res jsonb; q text;', ' res jsonb;'),
    ('his_export(text, text, int)', 1, $q$  q := nullif(public.v8_trim(p_q), '');
  pat := case when q is not null then '%' || replace(replace(replace(q, '\', '\\'), '%', '\%'), '_', '\_') || '%' end;$q$, '  pat := public.v81_pats(p_q, true);'),
    ('his_export(text, text, int)', 1, 'h.lsx ilike pat', 'h.lsx ilike any(pat)'),
    ('bbgh_hist(text, bigint, int)', 1, 'q text := public.v8_norm(public.v8_trim(p_q));', 'q text[] := public.v81_pats(p_q);'),
    ('bbgh_hist(text, bigint, int)', 1, $q$q = ''$q$, 'q is null'),
    ('bbgh_hist(text, bigint, int)', 1, $q$like '%' || replace(replace(q, '%', '\%'), '_', '\_') || '%'$q$, 'like any(q)'),
    ('esign_bbgh_list(text, int)', 1, 'q text := public.v8_norm(public.v8_trim(p_q));', 'q text[] := public.v81_pats(p_q);'),
    ('esign_bbgh_list(text, int)', 1, $q$q = ''$q$, 'q is null'),
    ('esign_bbgh_list(text, int)', 1, $q$like '%' || replace(replace(q, '%', '\%'), '_', '\_') || '%'$q$, 'like any(q)'),
    ('esign_list(text, text, text, int)', 1, 'q text := public.v8_norm(public.v8_trim(p_q));', 'q text[] := public.v81_pats(p_q);'),
    ('esign_list(text, text, text, int)', 1, $q$q = ''$q$, 'q is null'),
    ('esign_list(text, text, text, int)', 1, $q$like '%' || replace(replace(q, '%', '\%'), '_', '\_') || '%'$q$, 'like any(q)'),
    ('esign_bbgh_recent(text, int, bigint, int)', 1, 'q text := public.v8_norm(public.v8_trim(p_q));', 'q text[] := public.v81_pats(p_q);'),
    ('esign_bbgh_recent(text, int, bigint, int)', 1, $q$q = '' or strpos(public.v8_norm(concat_ws(' ', b.no, b.rcv_name, b.by_name, array_to_string(b.lsxs, ' '))), q) > 0$q$,
                                                      $q$q is null or public.v8_norm(concat_ws(' ', b.no, b.rcv_name, b.by_name, array_to_string(b.lsxs, ' '))) like any(q)$q$),
    ('qc_lots(jsonb, text, int)', 1, ' v_q text;', ' v_q text[];'),
    ('qc_lots(jsonb, text, int)', 1, $q$nullif(public.v8_norm(public.v8_trim(f ->> 'q')), '')$q$, $q$public.v81_pats(f ->> 'q')$q$),
    ('qc_lots(jsonb, text, int)', 1, 'strpos(x.srch, v_q) > 0', 'x.srch like any(v_q)'),
    ('qc_lots(jsonb, text, int)', 1, $q$strpos(public.v8_norm(coalesce(p.full_name, '') || ' ' || coalesce(p.email, '')), v_q) > 0$q$,
                                     $q$public.v8_norm(coalesce(p.full_name, '') || ' ' || coalesce(p.email, '')) like any(v_q)$q$),
    ('cancel_lsx(text)', 1, 'k text := public.v8_norm(public.v8_trim(p_q));', 'k text[] := public.v81_pats(p_q);'),
    ('cancel_lsx(text)', 1, $q$coalesce(k, '') = '' or strpos(public.v8_norm(z.lsx || ' ' || coalesce(z.order_name, '')), k) > 0$q$,
                            $q$k is null or public.v8_norm(z.lsx || ' ' || coalesce(z.order_name, '')) like any(k)$q$)
  ) v(fn, n, a, b) loop
    f := to_regprocedure('public.' || x.fn);
    if f is null then raise exception 'Không thấy hàm % trên máy chủ này: kiểm tra đã chạy đủ migrations trước 0020', x.fn; end if;
    d := replace(pg_get_functiondef(f), chr(13), ''); k := replace(x.a, chr(13), '');
    n := (length(d) - length(replace(d, k, ''))) / length(k);
    if n = 0 and strpos(d, x.b) > 0 then continue; end if;                     -- đã thay ở lần chạy trước
    if n <> x.n then raise exception 'Hàm % có cấu trúc khác dự kiến (tìm “%” thấy % lần, cần %)', x.fn, left(k, 60), n, x.n; end if;
    execute replace(d, k, x.b);
  end loop;
  perform set_config('check_function_bodies', 'on', true);
  for x in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and strpos(p.prosrc, 'v81_pats(') > 0 and p.proname <> 'v81_pats' loop
    execute pg_get_functiondef(x.oid);
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- Quyền gọi
-- ---------------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['perm_codes()', 'perm_label(text)', 'cfg_log_add(text, text, jsonb)', 'perm_at_base(text, text)', 'perm_eff(text[], text[], text[])',
    'perm_build(text, text[], text[], boolean, text[], jsonb)', 'jarr(jsonb)', 'perm_put(uuid, jsonb)', 'perm_admin()', 'perm_role_put(text, text[])',
    'cat_items(text, jsonb)', 'cat_diff(text, jsonb, jsonb)', 'cat_guard()', 'cat_log_tg()', 'stage_guard()', 'stage_log_tg()', 'mgr_block()', 'qc_can_edit(text)', 'nest_exp()',
    'v81_pats(text, boolean)', 'perm_need(text[])', 'perm_v2()', 'esign_ro()', 'esign_ro_huy()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['can_do(text[])', 'cat_tab(text)', 'my_stages()', 'rr_perm(text)', 'cn_cfg_can()', 'esign_can_create()', 'perm_at(text, text)', 'perm_roles()', 'perm_save(uuid, jsonb)',
    'perm_role_save(text, text[])', 'perm_import(jsonb, jsonb, boolean)', 'stage_use(text)', 'stage_alias_add(jsonb)', 'stage_alias_set(text, jsonb)', 'cfg_log_page(text, bigint, int)', 'ovw_cats(text, text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0020$;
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
