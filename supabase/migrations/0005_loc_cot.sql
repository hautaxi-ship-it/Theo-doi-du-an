-- =====================================================================
-- 0005_loc_cot · nguồn: sql/supabase_patch_loc_cot.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0005 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0005'; nm text := 'loc_cot'; old text;
  b text := $m0005$
-- Bản vá: bộ lọc theo cột LSX / PO / Tên đơn hàng ở tag "Lệnh & In QR" · 09/12/2026
-- Chạy SAU supabase_patch_sg_v8_1.sql. Chạy lại nhiều lần an toàn. Không đổi dữ liệu.
-- Bộ lọc mới nằm trong p_f: f_lsx, f_po, f_on (mảng giá trị chính xác; "" = ô trống). Không có khóa => hành vi cũ.

-- Đọc 3 bộ lọc cột (null = không lọc)
create or replace function public.v81_data_f(p_f jsonb, out f_lsx text[], out f_po text[], out f_on text[])
language plpgsql immutable as $$
declare k text;
begin
  if p_f is null or jsonb_typeof(p_f) <> 'object' then return; end if;
  foreach k in array array['f_lsx', 'f_po', 'f_on'] loop
    if p_f ? k and jsonb_typeof(p_f -> k) not in ('array', 'null') then
      raise exception 'Tham số không hợp lệ: % (cần mảng giá trị)', k;
    end if;
  end loop;
  if jsonb_typeof(p_f -> 'f_lsx') = 'array' then f_lsx := array(select public.v8_trim(x) from jsonb_array_elements_text(p_f -> 'f_lsx') x); end if;
  if jsonb_typeof(p_f -> 'f_po') = 'array' then f_po := array(select public.v8_trim(x) from jsonb_array_elements_text(p_f -> 'f_po') x); end if;
  if jsonb_typeof(p_f -> 'f_on') = 'array' then f_on := array(select public.v8_trim(x) from jsonb_array_elements_text(p_f -> 'f_on') x); end if;
  if cardinality(f_lsx) > 500 or cardinality(f_po) > 500 or cardinality(f_on) > 500 then
    raise exception 'Tham số không hợp lệ: mỗi bộ lọc cột tối đa 500 giá trị';
  end if;
end $$;

-- Điều kiện một dòng item_sum: LSX từ item_sum, PO / Tên đơn hàng tra từ bảng items (chỉ khi có lọc)
create or replace function public.v81_colf(p_id uuid, p_lsx text, f_lsx text[], f_po text[], f_on text[]) returns boolean
language sql stable parallel safe as $$
  select (f_lsx is null or public.v8_trim(p_lsx) = any(f_lsx))
     and (f_po is null or exists (select 1 from public.items i where i.id = p_id and public.v8_trim(i.po) = any(f_po)))
     and (f_on is null or exists (select 1 from public.items i where i.id = p_id and public.v8_trim(i.order_name) = any(f_on)))
$$;

-- Danh sách giá trị để chọn (có tìm kiếm, không phân biệt dấu/hoa thường), trong phạm vi công đoạn người dùng được xem
create or replace function public.ord_col_opts(p_col text, p_q text default null, p_limit int default 200)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare c record; qn text; lim int := least(greatest(coalesce(p_limit, 200), 1), 1000); res jsonb; more boolean;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_col not in ('lsx', 'po', 'on') then raise exception 'Tham số không hợp lệ: p_col (chỉ nhận lsx, po, on)'; end if;
  select * into c from public.v81_data_ctx('{}'::jsonb);
  if not c.adm and cardinality(c.sc) = 0 then return jsonb_build_object('rows', '[]'::jsonb, 'more', false); end if;
  qn := nullif(public.v8_norm(public.v8_trim(p_q)), '');
  with v as (
    select public.v8_trim(case p_col when 'lsx' then x.lsx when 'po' then i.po else i.order_name end) as val, count(*) as n
      from public.item_sum x join public.items i on i.id = x.item_id
     where (c.adm or x.stg && c.sc)
     group by 1
  ), f as (
    select val, n from v where qn is null or strpos(public.v8_norm(val), qn) > 0
  ), t as (select val, n, public.v81_nat(val) as k from f order by k limit lim + 1)
  select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('v', val, 'n', n) order by k) filter (where rn <= lim), '[]'::jsonb), 'more', count(*) > lim)
    into res from (select t.*, row_number() over (order by k) rn from t) z;
  return res;
end $$;
revoke all on function public.v81_data_f(jsonb), public.v81_colf(uuid, text, text[], text[], text[]) from public, anon;
grant execute on function public.v81_data_f(jsonb), public.v81_colf(uuid, text, text[], text[], text[]) to authenticated;
revoke all on function public.ord_col_opts(text, text, int) from public, anon;
grant execute on function public.ord_col_opts(text, text, int) to authenticated;

create or replace function public.data_page(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 100)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare c record; e record; g record; td date := public.v8_today(); lim int; cur jsonb; ck text; cid uuid; cand text[]; ids uuid[]; ks text[]; nxt text; tot jsonb; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into c from public.v81_data_ctx(p_f);
  select * into e from public.v81_data_x(p_f);
  select * into g from public.v81_data_f(p_f);
  lim := least(greatest(coalesce(p_limit, 100), 1), 1000);
  cur := public.v81_cur(p_after);
  begin ck := cur ->> 'k'; cid := (cur ->> 'id')::uuid;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;
  if not c.adm and cardinality(c.sc) = 0 then
    return jsonb_build_object('rows', '[]'::jsonb, 'next', null, 'total', 0,
      'facets', jsonb_build_object('st', jsonb_build_object('todo', 0, 'doing', 0, 'late', 0, 'done', 0), 'dl', jsonb_build_object('dl', 0, 'wip', 0, 'nw', 0)));
  end if;
  if c.dl is not null then
    select array_agg(d.lsx) into cand from public.v81_lsx_dl(c.adm, c.sc, null) d where d.dlv = c.dl;
    cand := coalesce(cand, '{}');
  end if;

  select array_agg(z.item_id order by z.o), array_agg(z.k order by z.o) into ids, ks
    from (select y.item_id, y.k, row_number() over () as o from (
            select x.item_id, case when e.srt is null then x.dkey else public.v81_ikey(x.rkey) end as k
              from public.item_sum x
             where (c.adm or x.stg && c.sc)
               and public.v81_qmatch(x.srch, c.pats, e.terms, e.fl)
               and public.v81_colf(x.item_id, x.lsx, g.f_lsx, g.f_po, g.f_on)
               and ((c.sg is null and c.sn is null) or cardinality(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)) > 0)
               and (c.st is null or c.st = any(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)))
               and (cand is null or x.lsx in (select unnest(cand)))
               and (ck is null
                    or (e.srt is null and (x.dkey, x.item_id) > (ck collate "C", cid))
                    or (e.srt = 'item_asc' and (public.v81_ikey(x.rkey), x.item_id) > (ck collate "C", cid))
                    or (e.srt = 'item_desc' and (public.v81_ikey(x.rkey), x.item_id) < (ck collate "C", cid)))
             order by case when e.srt is null then x.dkey end, case when e.srt = 'item_asc' then public.v81_ikey(x.rkey) end,
                      case when e.srt = 'item_desc' then public.v81_ikey(x.rkey) end desc,
                      case when e.srt = 'item_desc' then x.item_id end desc, x.item_id
             limit lim + 1) y) z;
  n := coalesce(cardinality(ids), 0);
  if n > lim then nxt := jsonb_build_object('k', ks[lim], 'id', ids[lim])::text; ids := ids[1:lim]; end if;

  if ck is null then                     -- trang đầu: tổng + số đếm từng lựa chọn (như dFacets)
    with r as materialized (
      select y.item_id, y.lsx, y.sts from (
        select x.item_id, x.lsx, public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td) as sts from public.item_sum x
         where (c.adm or x.stg && c.sc)
           and public.v81_qmatch(x.srch, c.pats, e.terms, e.fl)
               and public.v81_colf(x.item_id, x.lsx, g.f_lsx, g.f_po, g.f_on)) y
       where (c.sg is null and c.sn is null) or cardinality(y.sts) > 0
    ), d as materialized (select * from public.v81_lsx_dl(c.adm, c.sc, (select array_agg(distinct lsx) from r))
    ), rd as materialized (select r.*, d.dlv from r left join d on d.lsx = r.lsx)
    select jsonb_build_object(
      'total', (select count(*) from rd where (c.st is null or c.st = any(sts)) and (c.dl is null or dlv = c.dl)),
      'facets', jsonb_build_object(
        'st', (select jsonb_build_object('todo', count(*) filter (where 'todo' = any(sts)), 'doing', count(*) filter (where 'doing' = any(sts)),
                       'late', count(*) filter (where 'late' = any(sts)), 'done', count(*) filter (where 'done' = any(sts)))
                 from rd where c.dl is null or dlv = c.dl),
        'dl', (select jsonb_build_object('dl', count(*) filter (where dlv = 'dl'), 'wip', count(*) filter (where dlv = 'wip'),
                       'nw', count(*) filter (where dlv = 'nw'))
                 from (select distinct lsx, dlv from rd where c.st is null or c.st = any(sts)) z)))
      into tot;
  end if;
  return jsonb_build_object('rows', case when ids is null then '[]'::jsonb else public.v81_data_rows_o(ids, c.adm, c.sc, td) end, 'next', nxt)
         || coalesce(tot, '{}'::jsonb);
end $$;

create or replace function public.data_ids(p_f jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare c record; e record; g record; td date := public.v8_today(); cand text[]; ids uuid[];
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into c from public.v81_data_ctx(p_f);
  select * into e from public.v81_data_x(p_f);
  select * into g from public.v81_data_f(p_f);
  if not c.adm and cardinality(c.sc) = 0 then return jsonb_build_object('ids', '[]'::jsonb, 'n', 0, 'capped', false); end if;
  if c.dl is not null then
    select array_agg(d.lsx) into cand from public.v81_lsx_dl(c.adm, c.sc, null) d where d.dlv = c.dl;
    cand := coalesce(cand, '{}');
  end if;
  select array_agg(z.item_id order by z.o) into ids
    from (select y.item_id, row_number() over () as o from (
            select x.item_id from public.item_sum x
             where (c.adm or x.stg && c.sc)
               and public.v81_qmatch(x.srch, c.pats, e.terms, e.fl)
               and public.v81_colf(x.item_id, x.lsx, g.f_lsx, g.f_po, g.f_on)
               and ((c.sg is null and c.sn is null) or cardinality(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)) > 0)
               and (c.st is null or c.st = any(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)))
               and (cand is null or x.lsx in (select unnest(cand)))
             order by case when e.srt is null then x.dkey end, case when e.srt = 'item_asc' then public.v81_ikey(x.rkey) end,
                      case when e.srt = 'item_desc' then public.v81_ikey(x.rkey) end desc,
                      case when e.srt = 'item_desc' then x.item_id end desc, x.item_id
             limit 5001) y) z;
  return jsonb_build_object('ids', to_jsonb(coalesce(ids[1:5000], '{}')), 'n', least(coalesce(cardinality(ids), 0), 5000),
                            'capped', coalesce(cardinality(ids), 0) > 5000);
end $$;

notify pgrst, 'reload schema';
$m0005$;
begin
  if to_regclass('public.app_migrations') is null then
    raise exception 'Chưa có bảng app_migrations: chạy 0000_baseline.sql (hoặc cả SG_migrate_v14.sql) trước';
  end if;
  perform pg_advisory_xact_lock(hashtext('public.app_migrations'));
  select m.checksum into old from public.app_migrations m where m.version = v;
  if found then
    raise notice 'Bỏ qua % (%): đã chạy%', v, nm,
      case when old is distinct from md5(b) and old <> 'baseline' then ' — LƯU Ý: nội dung khác bản đã chạy' else '' end;
    return;
  end if;
  execute b;
  insert into public.app_migrations (version, name, checksum) values (v, nm, md5(b));
  raise notice 'Đã chạy % (%)', v, nm;
end $mig$;
