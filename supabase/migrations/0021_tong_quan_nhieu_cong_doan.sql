-- =====================================================================
-- 0021_tong_quan_nhieu_cong_doan · Baocaotiendo SG · 21/12/2026. Chạy SAU 0020_phan_quyen_nesting. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0020.
-- Tổng quan chọn được nhiều công đoạn cùng lúc (giống Báo cáo tiến độ): thêm tham số p_stages text[] cho ovw_page, ovw_stats, ovw_cats.
--   · Hiện LSX có ÍT NHẤT MỘT công đoạn đã chọn. Trạng thái, % tiến độ, số đếm, biểu đồ tính gộp các công đoạn đã chọn.
--   · Chọn một công đoạn: kết quả như trước. Bỏ trống: mọi công đoạn (người chỉ được phân một số công đoạn: mọi công đoạn của mình).
--   · Cách gọi cũ chỉ có p_stage vẫn chạy (app cũ /cu/, máy còn giữ giao diện cũ trong lúc chuyển bản).
-- Hàm Tổng quan không có dòng perm_need: quyền "Tổng quan · Xem" luôn bật (0020), giữ nguyên như vậy.
-- Gộp thêm (21/12/2026, 0021 chưa chạy ở máy chủ nào):
--   PHẦN 2 · Bước trước tự hoàn thành theo bước sau (tính khi đọc, không tạo dòng tiến độ) — xem chú thích ở PHẦN 2.
--   PHẦN 3 · Báo cáo tiến độ lọc từng cột công đoạn theo Bước 1, Bước 2… (rep_step_opts, v81_cols_ok nhận số bước).
--   PHẦN 4 · Cụm (BOM nhiều cấp): chi tiết nhớ cụm cha + cấp (items.parent_id, items.lvl), Import theo BOM ghi cụm cha,
--            cụm cha đã báo n bộ thì chi tiết con tính ít nhất n × (SL/ĐH con / SL/ĐH cụm) ở mọi bước (tính khi đọc, như PHẦN 2),
--            Mục cụm (I, I.1, II.3…) sắp theo số La Mã. Cột mới và hàm nền nằm ở đầu PHẦN 2 vì PHẦN 2 dùng tới.
-- Hàm dựng lại từ bản đang chạy (0002–0020) và GIỮ NGUYÊN dòng perm_need của 0020; chỉ đổi chỗ có ghi chú "0021".
-- Cuối file nạp lại item_sum / lsx_summary: chạy ngoài giờ quét nếu dữ liệu lớn.
-- =====================================================================
do $mig$
declare v text := '0021'; nm text := 'tong_quan_nhieu_cong_doan'; old record; ck text;
  b text := $m0021$
do $$ begin
  if to_regclass('public.role_rights') is null or to_regprocedure('public.v81_pats(text, boolean)') is null
     or to_regprocedure('public.perm_need(text[])') is null then
    raise exception 'Thiếu 0020_phan_quyen_nesting: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- Công đoạn người dùng chọn ở Tổng quan: p_stages (nhiều) gộp với p_stage (cách gọi cũ), bỏ trùng, giữ thứ tự chọn.
-- null = không chọn (mọi công đoạn). Công đoạn không còn, hoặc người dùng chưa được phân: báo lỗi rõ, không lặng lẽ bỏ qua.
create or replace function public.ovw_sel(p_stage text, p_stages text[]) returns text[]
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare r text[]; k text; adm boolean := public.is_admin(); sc text[];
begin
  select array_agg(t order by o) into r
    from (select distinct on (t) t, o
            from (select nullif(public.v8_trim(x), '') as t, o from unnest(coalesce(p_stages, '{}') || array[p_stage]) with ordinality u(x, o)) z
           where t is not null order by t, o) d;
  if r is null then return null; end if;
  if cardinality(r) > 200 then raise exception 'Chọn tối đa 200 công đoạn một lần'; end if;
  if not adm then sc := coalesce(public.my_stages(), '{}'); end if;
  foreach k in array r loop
    if not exists (select 1 from public.stages where name = k) then
      raise exception 'Không tìm thấy công đoạn % (có thể đã đổi tên hoặc bị xóa). Tải lại trang rồi chọn lại.', k;
    end if;
    if not adm and not (k = any(sc)) then
      raise exception 'Bạn chưa được phân công đoạn %, nên chưa xem được Tổng quan theo công đoạn này. Chọn công đoạn của mình.', k;
    end if;
  end loop;
  return r;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- Danh sách LSX: như bản 0020, công đoạn chọn là một danh sách. Thêm trường 'stages' (danh sách đã chọn) ở từng dòng.
-- ---------------------------------------------------------------------------------------------------------------------
drop function if exists public.ovw_page(text, text, text, int, text);
create or replace function public.ovw_page(p_q text default null, p_status text default null, p_after text default null, p_limit int default 50,
  p_stage text default null, p_stages text[] default null)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; sc text[]; ss text[]; pat text[]; lim int; td date := public.v8_today(); res jsonb; sel text[];
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_status is not null and p_status not in ('todo', 'doing', 'late', 'done') then
    raise exception 'Trạng thái lọc không hợp lệ: % (chỉ nhận todo, doing, late, done)', p_status;
  end if;
  adm := public.is_admin();
  sc := coalesce(public.my_stages(), '{}');
  sel := public.ovw_sel(p_stage, p_stages);
  lim := least(greatest(coalesce(p_limit, 50), 1), 500);
  pat := public.v81_pats(p_q);

  if adm and sel is null then
    with base as (
      select s.* from public.lsx_summary s
       where pat is null or s.search like any(pat)
    ), w as (
      select b.lsx, b.order_name, b.n_items, b.n_done, b.n_started, b.pct, b.due_min_open, b.per_stage,
             case when b.n_items > 0 and b.n_done = b.n_items then 'done'
                  when b.due_min_open < td then 'late'
                  when b.n_started > 0 then 'doing' else 'todo' end as status
        from base b
    ), pg as (
      select * from w where (p_status is null or status = p_status) and (p_after is null or lsx > p_after)
       order by lsx limit lim + 1
    ), pr as (select pg.*, row_number() over (order by lsx) as rn from pg)
    select jsonb_build_object(
      'rows', coalesce((select jsonb_agg(jsonb_build_object('lsx', lsx, 'order_name', order_name, 'n_items', n_items, 'n_done', n_done,
                         'n_started', n_started, 'pct', pct, 'due_min_open', due_min_open, 'status', status, 'per_stage', per_stage) order by lsx)
                         from pr where rn <= lim), '[]'::jsonb),
      'next', (select lsx from pr where rn = lim and exists (select 1 from pr where rn > lim)),
      'totals', (select jsonb_build_object('all', count(*), 'todo', count(*) filter (where status = 'todo'),
                   'doing', count(*) filter (where status = 'doing'), 'late', count(*) filter (where status = 'late'),
                   'done', count(*) filter (where status = 'done')) from w))
      into res;
  else
    ss := coalesce(sel, sc);   -- công đoạn tính trạng thái / tiến độ
    with base as (
      select s.* from public.lsx_summary s
       where s.per_stage ?| ss
         and (pat is null or s.search like any(pat))
    ), w0 as (
      select b.lsx, b.order_name, b.n_items, b.n_done, b.n_started, b.per_stage, a.all_d, a.m, a.sq, a.sr
        from base b
        cross join lateral (
          select bool_and((x.v ->> 'd')::int >= (x.v ->> 't')::int) as all_d,
                 min((x.v ->> 'm')::date) as m,
                 sum((x.v ->> 'q')::numeric) as sq, sum((x.v ->> 'r')::numeric) as sr
            from (select b.per_stage -> k as v from unnest(ss) k) x where x.v is not null) a
    ), w as (
      select w0.*, coalesce(least(100, floor(100 * sq / nullif(sr, 0)))::int, 0) as pct,
             case when all_d then 'done' when m < td then 'late' when sq > 0 then 'doing' else 'todo' end as status
        from w0
    ), pg as (
      select * from w where (p_status is null or status = p_status) and (p_after is null or lsx > p_after)
       order by lsx limit lim + 1
    ), pr as (select pg.*, row_number() over (order by lsx) as rn, public.v81_adj(pg.lsx, ss) as adj from pg)
    select jsonb_build_object(
      'rows', coalesce((select jsonb_agg(jsonb_build_object('lsx', lsx, 'order_name', order_name, 'n_items', n_items, 'n_done', n_done,
                         'n_started', n_started, 'pct', pct, 'due_min_open', m, 'status', status,
                         'per_stage', case when adm then per_stage
                                           else (select jsonb_object_agg(k, per_stage -> k) from unnest(sc) k where per_stage ? k) end,
                         'stage', case when cardinality(sel) = 1 then sel[1] end,
                         'stages', to_jsonb(sel),
                         'pv', (select coalesce(jsonb_object_agg(k, per_stage -> k), '{}'::jsonb) from jsonb_array_elements_text(adj -> 'pv') k where per_stage ? k),
                         'nx', (select coalesce(jsonb_object_agg(k, per_stage -> k), '{}'::jsonb) from jsonb_array_elements_text(adj -> 'nx') k where per_stage ? k))
                         order by lsx)
                         from pr where rn <= lim), '[]'::jsonb),
      'next', (select lsx from pr where rn = lim and exists (select 1 from pr where rn > lim)),
      'totals', (select jsonb_build_object('all', count(*), 'todo', count(*) filter (where status = 'todo'),
                   'doing', count(*) filter (where status = 'doing'), 'late', count(*) filter (where status = 'late'),
                   'done', count(*) filter (where status = 'done')) from w))
      into res;
  end if;
  return res;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- Biểu đồ: sản lượng 14 ngày và công đoạn chậm nhất, trong các công đoạn đã chọn
-- ---------------------------------------------------------------------------------------------------------------------
drop function if exists public.ovw_stats(text);
create or replace function public.ovw_stats(p_stage text default null, p_stages text[] default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; ss text[]; sel text[]; td date := public.v8_today();
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  adm := public.is_admin();
  sel := public.ovw_sel(p_stage, p_stages);
  ss := coalesce(sel, case when adm then array(select name from public.stages) else coalesce(public.my_stages(), '{}') end);
  return jsonb_build_object(
    'days', (select jsonb_agg(jsonb_build_object('d', g::date, 'q', greatest(coalesce((select sum(p.q) from public.prog_day p where p.d = g::date and p.stage = any(ss)), 0), 0)) order by g)
               from generate_series((td - 13)::timestamp, td::timestamp, interval '1 day') g),
    'slow', coalesce((select jsonb_agg(jsonb_build_object('stage', z.k, 'pct', z.pct, 'q', z.q, 'r', z.r, 'late', z.late) order by z.pct, z.r desc, z.k)
               from (select k, floor(100 * sum((s.per_stage -> k ->> 'q')::numeric) / nullif(sum((s.per_stage -> k ->> 'r')::numeric), 0))::int as pct,
                            sum((s.per_stage -> k ->> 'q')::numeric) as q, sum((s.per_stage -> k ->> 'r')::numeric) as r,
                            count(*) filter (where (s.per_stage -> k ->> 'm')::date < td) as late
                       from public.lsx_summary s cross join unnest(ss) k where s.per_stage ? k
                      group by k having sum((s.per_stage -> k ->> 'q')::numeric) < sum((s.per_stage -> k ->> 'r')::numeric)
                      order by 2, 4 desc, 1 limit 5) z), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- Phân tích theo mã hạng mục, trong các công đoạn đã chọn
-- ---------------------------------------------------------------------------------------------------------------------
drop function if exists public.ovw_cats(text, text);
create or replace function public.ovw_cats(p_stage text default null, p_q text default null, p_stages text[] default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; ss text[]; sel text[]; td date := public.v8_today(); pats text[] := public.v81_pats(p_q); r jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  adm := public.is_admin();
  sel := public.ovw_sel(p_stage, p_stages);
  ss := coalesce(sel, case when adm then array(select name from public.stages) else coalesce(public.my_stages(), '{}') end);
  with w as (
    select s.cat, s.n_items, a.sq, a.sr,
           case when adm and sel is null then case when s.n_items > 0 and s.n_done = s.n_items then 'done' when s.due_min_open < td then 'late' when s.n_started > 0 then 'doing' else 'todo' end
                else case when a.all_d then 'done' when a.m < td then 'late' when a.sq > 0 then 'doing' else 'todo' end end as st
      from public.lsx_summary s
      cross join lateral (select bool_and((x.v ->> 'd')::int >= (x.v ->> 't')::int) as all_d, min((x.v ->> 'm')::date) as m, sum((x.v ->> 'q')::numeric) as sq, sum((x.v ->> 'r')::numeric) as sr
                            from (select e.value as v from jsonb_each(s.per_stage) e where e.key = any(ss)) x) a
     where (adm and sel is null or s.per_stage ?| ss) and (pats is null or s.search like any(pats))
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

-- =====================================================================================================================
-- PHẦN 2 · Bước trước tự hoàn thành theo bước sau (tính khi đọc, không tạo dòng tiến độ)
--   Cùng một chi tiết (QR): bước sau đã báo bao nhiêu thì mọi bước trước tính ÍT NHẤT bằng chừng đó.
--   Bước trước đã báo nhiều hơn thì giữ số của nó. Ví dụ Hàn báo 5/10, Laser chưa báo → Laser tính 5/10.
--   lũy kế hiệu lực của bước k = lớn nhất (lũy kế đã báo của bước k, của mọi bước sau k).
--   · Áp dụng cho: bảng tóm tắt item_sum / lsx_summary (Tổng quan, Báo cáo tiến độ, Báo cáo đồng bộ, Nesting, Lệnh & In QR,
--     thông báo), Nhập tiến độ (bước đã tự xong báo "đã đủ"), Nhập tiến độ từ Excel, Scan kiểm tra, danh sách chờ nhận.
--   · KHÔNG đổi: dòng tiến độ, lịch sử, sản lượng theo ngày, BBGH, QC, chặn vượt SL/ĐH khi ghi (vẫn theo số đã báo thật).
--   · Hoàn tác (undo) bước sau → bước trước tự trở lại số của nó. Dữ liệu cũ áp dụng ngay (nạp lại tóm tắt ở cuối file).
--   · Bước có phần tính theo bước sau trả thêm khóa "auto" = phần đó (giao diện ghi chú "theo công đoạn sau / cụm").
--   · PHẦN 4: chi tiết thuộc cụm còn tính thêm phần theo cụm cha (ecum_pf) ở mọi bước.
-- =====================================================================================================================

-- PHẦN 4 (nền) · Cụm cha và cấp của chi tiết. Chỉ Import theo BOM ghi hai cột này; chi tiết cũ / nhập tay để trống = không thuộc cụm.
-- Không đặt khóa ngoại: cụm cha bị xóa thì coi như không còn cụm (không chạy dây chuyền cập nhật trên bảng items).
alter table public.items add column if not exists parent_id uuid;
alter table public.items add column if not exists lvl smallint;
create index if not exists items_parent_idx on public.items (parent_id) where parent_id is not null;

-- Khóa sắp xếp Mục: Mục cụm bắt đầu bằng số La Mã (I, II.3, IX.1.2…) xếp sau Mục thường và theo giá trị số
-- (I < II < … < IX < X). Chỉ dùng cho chi tiết có cấp (p_lvl khác null, tức nhập từ BOM nhiều cấp); còn lại như v81_nat.
create or replace function public.ino_nat(p_ino text, p_lvl smallint) returns text
language sql immutable parallel safe as $$
  select case when p_lvl is null or m is null or m[1] = '' then public.v81_nat(p_ino)
              else '~' || lpad((select sum(case when z.v < z.nx then -z.v else z.v end)
                                  from (select x.v, lead(x.v, 1, 0) over (order by x.o) as nx
                                          from (select o, case c when 'I' then 1 when 'V' then 5 else 10 end as v
                                                  from regexp_split_to_table(m[1], '') with ordinality y(c, o)) x) z)::text, 3, '0')
                   || public.v81_nat(coalesce(m[2], '')) end
    from (select regexp_match(upper(public.v8_trim(p_ino)), '^(X{0,3}(?:IX|IV|V?I{0,3}))(\..*)?$') as m) q
$$;

-- Phần chi tiết con tự xong theo cụm cha: cụm cha đã báo n bộ ở bất kỳ bước nào (gồm phần cụm ông đẩy xuống)
-- thì con tính ít nhất floor(n × SL/ĐH con / SL/ĐH cha), không quá SL/ĐH con. Không thuộc cụm = 0.
-- Cụm cha đã báo hủy / không còn: dừng ở đó. Tối đa 12 cấp, có chặn vòng lặp.
create or replace function public.ecum_pf(p_item uuid) returns numeric
language plpgsql stable set search_path = public, pg_temp as $$
declare ids uuid[] := '{}'; qs numeric[] := '{}'; x uuid := p_item; r record; f numeric := 0; top numeric; n int;
begin
  loop
    select i.id, i.parent_id, i.qty_required into r from public.items i where i.id = x and (x = p_item or i.cancel_at is null);
    exit when not found;
    ids := ids || r.id; qs := qs || r.qty_required;
    exit when r.parent_id is null or r.parent_id = any(ids) or cardinality(ids) >= 12;
    x := r.parent_id;
  end loop;
  n := cardinality(ids);
  for j in reverse n .. 2 loop
    select coalesce(max(z.qty), 0) into top
      from public.items i cross join lateral public.v8_steps(i.steps) s
      join public.item_stage_summary z on z.item_id = i.id and z.stage = s.stage and z.visit = s.visit
     where i.id = ids[j];
    top := greatest(top, f);
    f := case when coalesce(qs[j], 0) > 0 then least(qs[j - 1], floor(top * qs[j - 1] / qs[j])) else 0 end;
  end loop;
  return greatest(coalesce(f, 0), 0);
end $$;

-- Mọi bước của chi tiết: raw = lũy kế đã báo ở bước; cum = lũy kế hiệu lực (gồm phần theo bước sau và theo cụm cha).
create or replace function public.ecum_steps(p_item uuid, p_steps jsonb)
returns table(stage text, visit int, k int, raw numeric, cum numeric)
language sql stable as $$
  select s.stage, s.visit, s.k, coalesce(z.qty, 0),
         greatest(max(coalesce(z.qty, 0)) over (order by s.k desc rows between unbounded preceding and current row), f.pf)
    from public.v8_steps(p_steps) s
    cross join (select public.ecum_pf(p_item) as pf) f   -- 0021 PHẦN 4: theo cụm cha
    left join public.item_stage_summary z on z.item_id = p_item and z.stage = s.stage and z.visit = s.visit
$$;

-- Lũy kế hiệu lực của một bước (stage, visit). Bước không còn trong trình tự: số đã báo như cũ.
create or replace function public.ecum_step(p_item uuid, p_stage text, p_visit int) returns numeric
language sql stable as $$
  select coalesce((select e.cum from public.items i cross join lateral public.ecum_steps(i.id, i.steps) e
                    where i.id = p_item and e.stage = p_stage and e.visit = p_visit),
                  public.v81_cum(p_item, p_stage, p_visit))
$$;

-- Bảng tóm tắt chi tiết tính theo lũy kế hiệu lực. Phần còn lại giữ nguyên bản trước.
CREATE OR REPLACE FUNCTION public.isum_refresh(p_ids uuid[])
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
 SET jit TO 'off'
AS $function$
declare n int := 0; x uuid;
begin
  -- 0021 PHẦN 4: chi tiết con (mọi cấp) của chi tiết đổi số cũng phải tính lại (phần tự xong theo cụm cha)
  if p_ids is not null then
    p_ids := array(with recursive d(id) as (select u from unnest(p_ids) u where u is not null
                                            union select c.id from d join public.items c on c.parent_id = d.id)
                   select id from d);
  end if;
  perform public.isum_refresh_off(p_ids);
  delete from public.item_sum s using public.items i where i.id = s.item_id and i.cancel_at is not null and (p_ids is null or s.item_id = any(p_ids));
  if p_ids is null then
    lock table public.item_sum in share row exclusive mode;
    p_ids := array(select id from public.items where cancel_at is null order by 1);
  else
    -- chỉ chi tiết còn tồn tại (trigger của các dòng xóa dây chuyền có thể chạy sau khi chi tiết đã bị xóa)
    p_ids := array(select distinct u from unnest(p_ids) u where u is not null
                     and exists (select 1 from public.items i where i.id = u and i.cancel_at is null) order by 1);
    if cardinality(p_ids) = 0 then return 0; end if;
    if cardinality(p_ids) > 1000 then
      lock table public.item_sum in share row exclusive mode;
    else
      foreach x in array p_ids loop perform pg_advisory_xact_lock(780081, hashtext(x::text)); end loop;
    end if;
  end if;

  with it as materialized (
    select i.id, i.lsx, i.po, i.item_no, i.part_code, i.part_name, i.qty_required as req, i.steps, i.due_dates, i.delivery_date,
           i.material, i.dim_t, i.lvl,
           case when i.parent_id is null then 0 else public.ecum_pf(i.id) end as pf   -- 0021 PHẦN 4: theo cụm cha
      from public.items i where i.id = any(p_ids)
  ), st as materialized (
    select it.id, s.stage, s.visit, s.k, it.req,
           -- 0021: lũy kế hiệu lực (bước sau đã báo bao nhiêu thì bước trước ít nhất bằng chừng đó)
           greatest(max(coalesce(z.qty, 0)) over (partition by it.id order by s.k desc rows between unbounded preceding and current row), it.pf) as cum,
           coalesce(case when it.due_dates ? s.stage then public.v8_date(it.due_dates ->> s.stage) end, it.delivery_date) as due
      from it cross join lateral public.v8_steps(it.steps) s
      left join lateral (select y.qty from public.item_stage_summary y
                          where y.item_id = it.id and y.stage = s.stage and y.visit = s.visit) z on true
  ), pss as materialized (            -- theo (chi tiết, công đoạn): ix = vị trí trong stg
    select id, stage, row_number() over (partition by id order by min(k)) as ix, count(*)::int as t,
           count(*) filter (where cum >= req)::int as d, min(due) as u, bool_or(cum > 0 or cum >= req) as s
      from st group by id, stage
  ), pi as (
    select id, array_agg(stage order by ix) as stg,
           array_agg(t + 1024 * d + case when s then 1048576 else 0 end order by ix) as pn,
           array_agg(u order by ix) as pu,
           bool_or(d >= t) as any_done,
           min(u) filter (where d < t) as due_open,
           max(coalesce(u, 'infinity'::date)) filter (where d < t and s) as doing_max,
           max(coalesce(u, 'infinity'::date)) filter (where d < t and not s) as todo_max
      from pss group by id
  ), pk as (
    select st.id, array_agg(pss.ix::int2 order by st.k) as sk, array_agg(st.cum order by st.k) as stc,
           bool_and(st.cum >= st.req) as done, bool_or(least(st.cum, st.req) > 0) as started,
           (array_agg(st.cum >= st.req order by st.k desc))[1] as last_full,
           sum(least(st.cum, st.req)) as q, sum(st.req) as r
      from st join pss on pss.id = st.id and pss.stage = st.stage
     group by st.id
  )
  insert into public.item_sum as s (item_id, due_open, doing_max, todo_max, done, started, last_full, any_done, lsx, req, q, r,
                                    stg, sk, stc, pn, pu, srch, rkey, dkey)
  select it.id, pi.due_open, pi.doing_max, pi.todo_max, coalesce(pk.done, false), coalesce(pk.started, false),
         coalesce(pk.last_full, false), coalesce(pi.any_done, false), it.lsx, it.req, coalesce(pk.q, 0), coalesce(pk.r, 0),
         coalesce(pi.stg, '{}'), coalesce(pk.sk, '{}'), coalesce(pk.stc, '{}'), coalesce(pi.pn, '{}'), coalesce(pi.pu, '{}'),
         public.v8_norm(concat_ws(E'\n', it.lsx, it.po, it.item_no, it.part_code, it.part_name)),
         public.v81_nat(it.lsx) || chr(1) || public.ino_nat(it.item_no, it.lvl),   -- 0021 PHẦN 4: Mục cụm theo số La Mã
         (case when public.v8_norm(public.v8_trim(it.material)) = '' then '1' else '0' end) || public.v81_nat(public.v8_trim(it.material))
           || chr(1) || public.v81_thk(it.dim_t) || chr(1) || public.v81_nat(it.lsx) || chr(1) || public.v81_nat(it.po)
           || chr(1) || public.ino_nat(it.item_no, it.lvl)
    from it left join pi on pi.id = it.id left join pk on pk.id = it.id
  on conflict (item_id) do update set
    due_open = excluded.due_open, doing_max = excluded.doing_max, todo_max = excluded.todo_max, done = excluded.done,
    started = excluded.started, last_full = excluded.last_full, any_done = excluded.any_done, lsx = excluded.lsx,
    req = excluded.req, q = excluded.q, r = excluded.r, stg = excluded.stg, sk = excluded.sk, stc = excluded.stc,
    pn = excluded.pn, pu = excluded.pu, srch = excluded.srch, rkey = excluded.rkey, dkey = excluded.dkey
  where (s.due_open, s.doing_max, s.todo_max, s.done, s.started, s.last_full, s.any_done, s.lsx, s.req, s.q, s.r,
         s.stg, s.sk, s.stc, s.pn, s.pu, s.srch, s.rkey, s.dkey)
        is distinct from
        (excluded.due_open, excluded.doing_max, excluded.todo_max, excluded.done, excluded.started, excluded.last_full,
         excluded.any_done, excluded.lsx, excluded.req, excluded.q, excluded.r, excluded.stg, excluded.sk, excluded.stc,
         excluded.pn, excluded.pu, excluded.srch, excluded.rkey, excluded.dkey);
  get diagnostics n = row_count;
  return n;
end $function$;

-- Bảng tóm tắt chi tiết (chi tiết đã hủy) tính theo lũy kế hiệu lực. Phần còn lại giữ nguyên bản trước.
CREATE OR REPLACE FUNCTION public.isum_refresh_off(p_ids uuid[])
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
 SET jit TO 'off'
AS $function$
declare n int := 0; x uuid;
begin
  delete from public.item_sum_off s using public.items i where i.id = s.item_id and i.cancel_at is null and (p_ids is null or s.item_id = any(p_ids));
  if p_ids is null then
    lock table public.item_sum_off in share row exclusive mode;
    p_ids := array(select id from public.items where cancel_at is not null order by 1);
  else
    -- chỉ chi tiết còn tồn tại (trigger của các dòng xóa dây chuyền có thể chạy sau khi chi tiết đã bị xóa)
    p_ids := array(select distinct u from unnest(p_ids) u where u is not null
                     and exists (select 1 from public.items i where i.id = u and i.cancel_at is not null) order by 1);
    if cardinality(p_ids) = 0 then return 0; end if;
    if cardinality(p_ids) > 1000 then
      lock table public.item_sum_off in share row exclusive mode;
    else
      foreach x in array p_ids loop perform pg_advisory_xact_lock(780081, hashtext(x::text)); end loop;
    end if;
  end if;

  with it as materialized (
    select i.id, i.lsx, i.po, i.item_no, i.part_code, i.part_name, i.qty_required as req, i.steps, i.due_dates, i.delivery_date,
           i.material, i.dim_t, i.lvl,
           case when i.parent_id is null then 0 else public.ecum_pf(i.id) end as pf   -- 0021 PHẦN 4: theo cụm cha
      from public.items i where i.id = any(p_ids)
  ), st as materialized (
    select it.id, s.stage, s.visit, s.k, it.req,
           -- 0021: lũy kế hiệu lực (bước sau đã báo bao nhiêu thì bước trước ít nhất bằng chừng đó)
           greatest(max(coalesce(z.qty, 0)) over (partition by it.id order by s.k desc rows between unbounded preceding and current row), it.pf) as cum,
           coalesce(case when it.due_dates ? s.stage then public.v8_date(it.due_dates ->> s.stage) end, it.delivery_date) as due
      from it cross join lateral public.v8_steps(it.steps) s
      left join lateral (select y.qty from public.item_stage_summary y
                          where y.item_id = it.id and y.stage = s.stage and y.visit = s.visit) z on true
  ), pss as materialized (            -- theo (chi tiết, công đoạn): ix = vị trí trong stg
    select id, stage, row_number() over (partition by id order by min(k)) as ix, count(*)::int as t,
           count(*) filter (where cum >= req)::int as d, min(due) as u, bool_or(cum > 0 or cum >= req) as s
      from st group by id, stage
  ), pi as (
    select id, array_agg(stage order by ix) as stg,
           array_agg(t + 1024 * d + case when s then 1048576 else 0 end order by ix) as pn,
           array_agg(u order by ix) as pu,
           bool_or(d >= t) as any_done,
           min(u) filter (where d < t) as due_open,
           max(coalesce(u, 'infinity'::date)) filter (where d < t and s) as doing_max,
           max(coalesce(u, 'infinity'::date)) filter (where d < t and not s) as todo_max
      from pss group by id
  ), pk as (
    select st.id, array_agg(pss.ix::int2 order by st.k) as sk, array_agg(st.cum order by st.k) as stc,
           bool_and(st.cum >= st.req) as done, bool_or(least(st.cum, st.req) > 0) as started,
           (array_agg(st.cum >= st.req order by st.k desc))[1] as last_full,
           sum(least(st.cum, st.req)) as q, sum(st.req) as r
      from st join pss on pss.id = st.id and pss.stage = st.stage
     group by st.id
  )
  insert into public.item_sum_off as s (item_id, due_open, doing_max, todo_max, done, started, last_full, any_done, lsx, req, q, r,
                                    stg, sk, stc, pn, pu, srch, rkey, dkey)
  select it.id, pi.due_open, pi.doing_max, pi.todo_max, coalesce(pk.done, false), coalesce(pk.started, false),
         coalesce(pk.last_full, false), coalesce(pi.any_done, false), it.lsx, it.req, coalesce(pk.q, 0), coalesce(pk.r, 0),
         coalesce(pi.stg, '{}'), coalesce(pk.sk, '{}'), coalesce(pk.stc, '{}'), coalesce(pi.pn, '{}'), coalesce(pi.pu, '{}'),
         public.v8_norm(concat_ws(E'\n', it.lsx, it.po, it.item_no, it.part_code, it.part_name)),
         public.v81_nat(it.lsx) || chr(1) || public.ino_nat(it.item_no, it.lvl),   -- 0021 PHẦN 4: Mục cụm theo số La Mã
         (case when public.v8_norm(public.v8_trim(it.material)) = '' then '1' else '0' end) || public.v81_nat(public.v8_trim(it.material))
           || chr(1) || public.v81_thk(it.dim_t) || chr(1) || public.v81_nat(it.lsx) || chr(1) || public.v81_nat(it.po)
           || chr(1) || public.ino_nat(it.item_no, it.lvl)
    from it left join pi on pi.id = it.id left join pk on pk.id = it.id
  on conflict (item_id) do update set
    due_open = excluded.due_open, doing_max = excluded.doing_max, todo_max = excluded.todo_max, done = excluded.done,
    started = excluded.started, last_full = excluded.last_full, any_done = excluded.any_done, lsx = excluded.lsx,
    req = excluded.req, q = excluded.q, r = excluded.r, stg = excluded.stg, sk = excluded.sk, stc = excluded.stc,
    pn = excluded.pn, pu = excluded.pu, srch = excluded.srch, rkey = excluded.rkey, dkey = excluded.dkey
  where (s.due_open, s.doing_max, s.todo_max, s.done, s.started, s.last_full, s.any_done, s.lsx, s.req, s.q, s.r,
         s.stg, s.sk, s.stc, s.pn, s.pu, s.srch, s.rkey, s.dkey)
        is distinct from
        (excluded.due_open, excluded.doing_max, excluded.todo_max, excluded.done, excluded.started, excluded.last_full,
         excluded.any_done, excluded.lsx, excluded.req, excluded.q, excluded.r, excluded.stg, excluded.sk, excluded.stc,
         excluded.pn, excluded.pu, excluded.srch, excluded.rkey, excluded.dkey);
  get diagnostics n = row_count;
  return n;
end $function$;

-- Tổng hợp LSX (Tổng quan, Nesting, thông báo) theo lũy kế hiệu lực.
CREATE OR REPLACE FUNCTION public.lsx_summary_refresh(p_lsx text[])
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
 SET jit TO 'off'
AS $function$
declare l text; n int := 0;
begin
  if p_lsx is null then
    lock table public.lsx_summary in share row exclusive mode;
    p_lsx := array(select distinct lsx from public.items where cancel_at is null order by 1);
    delete from public.lsx_summary s where not (s.lsx = any(p_lsx));
  else
    p_lsx := array(select distinct x from unnest(p_lsx) x where x is not null order by 1);
    if cardinality(p_lsx) = 0 then return 0; end if;
    foreach l in array p_lsx loop
      perform pg_advisory_xact_lock(780008, hashtext(l));
    end loop;
    delete from public.lsx_summary s
     where s.lsx = any(p_lsx) and not exists (select 1 from public.items i where i.lsx = s.lsx and i.cancel_at is null);
  end if;

  with it as materialized (
    select i.id, i.lsx, i.qty_required as req, i.order_name, i.due_dates, i.delivery_date, i.steps, i.part_code, i.part_name,
           case when i.parent_id is null then 0 else public.ecum_pf(i.id) end as pf   -- 0021 PHẦN 4: theo cụm cha
      from public.items i where i.lsx = any(p_lsx) and i.cancel_at is null
  ), zq as materialized (   -- lũy kế của các chi tiết: đọc theo chỉ mục item_id (lateral -> không quét cả bảng dù kế hoạch nào)
    select z.item_id, z.stage, z.visit, z.qty
      from it cross join lateral (select y.item_id, y.stage, y.visit, y.qty from public.item_stage_summary y where y.item_id = it.id) z
  ), se as materialized (   -- 0021: lũy kế hiệu lực của từng bước
    select it.id, it.lsx, it.req, s.stage,
           greatest(max(coalesce(zq.qty, 0)) over (partition by it.id order by s.k desc rows between unbounded preceding and current row), it.pf) as eq,
           coalesce(case when it.due_dates ? s.stage then public.v8_date(it.due_dates ->> s.stage) end, it.delivery_date) as due
      from it cross join lateral public.v8_steps(it.steps) s
      left join zq on zq.item_id = it.id and zq.stage = s.stage and zq.visit = s.visit
  ), st as materialized (
    select id, lsx, req, stage, least(eq, req) as cq, eq >= req as dn, due from se
  ), pi as (           -- theo chi tiết: xong = có bước và mọi bước đủ SL/ĐH
    select it.id, it.lsx, it.req, it.order_name, it.part_code, it.part_name,
           count(st.id) > 0 and coalesce(bool_and(st.dn), false) as done,
           coalesce(bool_or(st.cq > 0), false) as started
      from it left join st on st.id = it.id
     group by it.id, it.lsx, it.req, it.order_name, it.part_code, it.part_name
  ), pl as (
    select lsx, count(*)::int as n_items, count(*) filter (where done)::int as n_done,
           count(*) filter (where started)::int as n_started, sum(req) as qty_total,
           max(nullif(order_name, '')) as order_name,
           public.v8_norm(lsx || E'\n' || coalesce(max(nullif(order_name, '')), '')
                 || E'\n' || coalesce(string_agg(distinct nullif(part_code, ''), E'\n' order by nullif(part_code, '')), '')
                 || E'\n' || coalesce(string_agg(distinct nullif(part_name, ''), E'\n' order by nullif(part_name, '')), '')) as search
      from pi group by lsx
  ), ps as (
    select lsx, stage, count(*) as t, count(*) filter (where dn) as d, sum(cq) as q, sum(req) as r,
           min(due) filter (where not dn) as m
      from st group by lsx, stage
  ), pa as (
    select lsx, jsonb_object_agg(stage, jsonb_build_object('t', t, 'd', d, 'q', q, 'r', r, 'm', m)) as per_stage,
           min(m) as due_min_open, sum(q) as sq, sum(r) as sr
      from ps group by lsx
  )
  insert into public.lsx_summary as s (lsx, order_name, n_items, n_done, n_started, qty_total, due_min_open, per_stage, pct, done_at, search, updated_at)
  select pl.lsx, pl.order_name, pl.n_items, pl.n_done, pl.n_started, pl.qty_total, pa.due_min_open,
         coalesce(pa.per_stage, '{}'::jsonb),
         coalesce(least(100, floor(100 * pa.sq / nullif(pa.sr, 0)))::int, 0),
         case when pl.n_done = pl.n_items then
           coalesce(greatest((select max(p.created_at) from public.progress p join public.items x on x.id = p.item_id where x.lsx = pl.lsx and x.cancel_at is null), (select max(x.cancel_at) from public.items x where x.lsx = pl.lsx)), now())
         end,
         pl.search,
         now()
    from pl left join pa on pa.lsx = pl.lsx
  on conflict (lsx) do update set
    order_name = excluded.order_name, n_items = excluded.n_items, n_done = excluded.n_done, n_started = excluded.n_started,
    qty_total = excluded.qty_total, due_min_open = excluded.due_min_open, per_stage = excluded.per_stage, pct = excluded.pct,
    done_at = excluded.done_at, updated_at = excluded.updated_at,
    search = case when s.search = excluded.search then s.search else excluded.search end   -- giữ nguyên giá trị cũ -> cập nhật HOT
  where (s.order_name, s.n_items, s.n_done, s.n_started, s.qty_total, s.due_min_open, s.per_stage, s.pct, s.done_at, s.search)
        is distinct from
        (excluded.order_name, excluded.n_items, excluded.n_done, excluded.n_started, excluded.qty_total, excluded.due_min_open,
         excluded.per_stage, excluded.pct, excluded.done_at, excluded.search);
  get diagnostics n = row_count;
  return n;
end $function$;

-- Các bước của chi tiết (Lệnh & In QR, Scan kiểm tra): lũy kế hiệu lực; "auto" = phần tính theo bước sau.
create or replace function public.v81_steps(i public.items, p_only text[], td date) returns jsonb
language sql stable as $$
  select coalesce(jsonb_agg(jsonb_build_object('stage', s.stage, 'visit', s.visit, 'k', s.k, 'cum', s.cum,
            'status', public.v81_sst(s.cum, i.qty_required, s.due, td), 'due', s.due)
            || case when s.cum > s.raw then jsonb_build_object('auto', s.cum - s.raw) else '{}'::jsonb end order by s.k), '[]'::jsonb)
    from (select x.stage, x.visit, x.k, x.raw, x.cum,
                 coalesce(case when i.due_dates ? x.stage then public.v8_date(i.due_dates ->> x.stage) end, i.delivery_date) as due
            from public.ecum_steps(i.id, i.steps) x
           where p_only is null or x.stage = any(p_only)) s
$$;

-- Dòng chuyển giao còn chờ nhận: bước nhận đã tự xong theo bước sau thì không còn chờ.
create or replace function public.v81_open(p_stg text[], p_sk int2[], p_stc numeric[], p_req numeric, p_item uuid, p_stage text, p_visit int)
returns boolean language sql stable as $$
  select case when p_visit = 1 and array_position(p_stg, p_stage) is not null
              then p_stc[array_position(p_sk, array_position(p_stg, p_stage)::int2)] < p_req
              else public.ecum_step(p_item, p_stage, p_visit) < p_req end
$$;

-- Chi tiết của một LSX theo lũy kế hiệu lực.
CREATE OR REPLACE FUNCTION public.lsx_items(p_lsx text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
 SET jit TO 'off'
AS $function$
declare adm boolean; sc text[]; td date := public.v8_today(); res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  adm := public.is_admin();
  sc := coalesce(public.my_stages(), '{}');
  select coalesce(jsonb_agg(r.j order by r.po, r.ino, r.part_code), '[]'::jsonb) into res
    from (
      select i.po, case when i.item_no ~ '^\d+$' then lpad(i.item_no, 12, '0') else i.item_no end as ino, i.part_code,
             jsonb_build_object('id', i.id, 'po', i.po, 'item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
                                'qty', i.qty_required, 'steps', st.steps) as j
        from public.items i
        cross join lateral (
          select jsonb_agg(jsonb_build_object('stage', s.stage, 'visit', s.visit, 'k', s.k, 'cum', s.cum,
                   'status', case when s.cum >= i.qty_required then 'done' when s.due < td then 'late'
                                  when s.cum > 0 then 'doing' else 'todo' end,
                   'due', s.due)
                   || case when s.cum > s.raw then jsonb_build_object('auto', s.cum - s.raw) else '{}'::jsonb end order by s.k) as steps
            from (select x.stage, x.visit, x.k, x.raw, x.cum,   -- 0021: lũy kế hiệu lực
                         coalesce(public.v8_date(i.due_dates ->> x.stage), i.delivery_date) as due
                    from public.ecum_steps(i.id, i.steps) x
                   where adm or x.stage = any(sc)) s
        ) st
       where i.lsx = p_lsx and i.cancel_at is null and (adm or st.steps is not null)
    ) r;
  return jsonb_build_object('rows', res);
end $function$;

-- Báo cáo tiến độ: ô lũy kế, liền trước / kế tiếp theo lũy kế hiệu lực; "auto" = phần tính theo bước sau.
CREATE OR REPLACE FUNCTION public.rep_page(p_f jsonb DEFAULT '{}'::jsonb, p_after text DEFAULT NULL::text, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
 SET jit TO 'off'
AS $function$
declare c record; td date := public.v8_today(); lim int; cur jsonb; ck text; cid uuid; cand text[]; ids uuid[]; ks text[]; nxt text; res jsonb;
begin
  perform public.perm_need('rep.x');   -- 0020
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into c from public.v81_rep_ctx(p_f);
  lim := least(greatest(coalesce(p_limit, 50), 1), 2000);
  cur := public.v81_cur(p_after);
  begin ck := cur ->> 'k'; cid := (cur ->> 'id')::uuid;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;
  if not c.adm and cardinality(c.sc) = 0 then return jsonb_build_object('rows', '[]'::jsonb, 'next', null); end if;
  cand := public.v81_rep_lsx(p_f, td);

  select array_agg(z.item_id order by z.rkey, z.item_id), array_agg(z.rkey order by z.rkey, z.item_id) into ids, ks
    from (select x.item_id, x.rkey from public.item_sum x
           where (c.adm or x.stg && c.sc) and (c.allv or x.stg && c.s)
             and (c.pat is null or x.srch like any(c.pat))
             and (c.lsx is null or x.lsx = c.lsx)
             and (cand is null or x.lsx in (select unnest(cand)))
             and (c.st is null or public.v81_has_st(x, c.s, c.fll, c.st, td))
             and (not c.undone or public.v81_undone(x, c.s, c.fll))
             and (c.cols is null or public.v81_cols_ok(x, c.cols, td))
             and (ck is null or (x.rkey, x.item_id) > (ck collate "C", cid))
           order by x.rkey, x.item_id limit lim + 1) z;
  if ids is null then return jsonb_build_object('rows', '[]'::jsonb, 'next', null); end if;
  if cardinality(ids) > lim then
    nxt := jsonb_build_object('k', ks[lim], 'id', ids[lim])::text;
    ids := ids[1:lim];
  end if;

  select coalesce(jsonb_agg(public.v81_ct(i)
           || jsonb_build_object('lsx_status', public.v81_lsx_st(ls, c.s, c.fll, td), 'pct', p.pct, 'steps', p.steps)
           order by o.o), '[]'::jsonb)
    into res
    from unnest(ids) with ordinality o(id, o)
    join public.items i on i.id = o.id
    left join public.lsx_summary ls on ls.lsx = i.lsx
    cross join lateral (
      select coalesce(jsonb_agg(jsonb_build_object('stage', s.stage, 'visit', s.visit, 'k', s.k, 'cum', s.cum,
               'status', public.v81_sst(s.cum, i.qty_required, s.due, td), 'due', s.due,
               'wait', s.wait, 'nx', s.nx,
               'pv', case when s.ps is not null then jsonb_build_object('stage', s.ps, 'visit', s.pvv, 'cum', s.pcum,
                       'status', public.v81_sst(s.pcum, i.qty_required, s.pdue, td)) end,
               'ns', case when s.ns is not null then jsonb_build_object('stage', s.ns, 'visit', s.nv, 'cum', s.ncum,
                       'status', public.v81_sst(s.ncum, i.qty_required, s.ndue, td)) end)
               || case when s.cum > s.raw then jsonb_build_object('auto', s.cum - s.raw) else '{}'::jsonb end order by s.k), '[]'::jsonb) as steps,
             case when count(*) > 0 then round(100 * sum(least(s.cum, i.qty_required)) / (i.qty_required * count(*)))::int else 0 end as pct
        from (select x.stage, x.visit, x.k, x.ns, x.nv, x.ps, x.pvv, x.raw,
                     x.cum,
                     coalesce(case when i.due_dates ? x.stage then public.v8_date(i.due_dates ->> x.stage) end, i.delivery_date) as due,
                     x.pcum,
                     case when x.ps is not null then coalesce(case when i.due_dates ? x.ps then public.v8_date(i.due_dates ->> x.ps) end, i.delivery_date) end as pdue,
                     x.ncum,
                     case when x.ns is not null then coalesce(case when i.due_dates ? x.ns then public.v8_date(i.due_dates ->> x.ns) end, i.delivery_date) end as ndue,
                     coalesce((select sum(public.v81_cap(h.pend, i.qty_required, h.item_id, h.to_stage, h.to_visit)) from public.handover h
                                where h.item_id = i.id and h.from_stage = x.stage and h.from_visit = x.visit and h.pend > 0
                                  and public.v81_cap(h.pend, i.qty_required, h.item_id, h.to_stage, h.to_visit) > 0), 0) as wait,
                     case when not c.adm and x.stage = any(c.sc) and x.ns is not null then
                       (select jsonb_build_object('stage', x.ns, 'visit', x.nv, 'sent', coalesce(sum(h.qty), 0),
                                 'recv', coalesce(sum(h.conf_qty + h.rcv_qty), 0), 'wait', coalesce(sum(h.pend), 0),
                                 'ret', coalesce(sum(h.ret_qty), 0))
                          from public.handover h
                         where h.item_id = i.id and h.from_stage = x.stage and h.from_visit = x.visit
                           and h.to_stage = x.ns and h.to_visit = x.nv) end as nx
                from (select v.*, lead(v.stage) over (order by v.k) as ns, lead(v.visit) over (order by v.k) as nv,
                             lag(v.stage) over (order by v.k) as ps, lag(v.visit) over (order by v.k) as pvv,
                             lead(v.cum) over (order by v.k) as ncum, lag(v.cum) over (order by v.k) as pcum
                        from public.ecum_steps(i.id, i.steps) v) x   -- 0021: lũy kế hiệu lực
               where x.stage = any(c.s)) s
    ) p;
  return jsonb_build_object('rows', res, 'next', nxt);
end $function$;

-- Báo cáo đồng bộ theo lũy kế hiệu lực.
CREATE OR REPLACE FUNCTION public.syn_lsx(p_lsx text, p_stage text DEFAULT NULL::text, p_after text DEFAULT NULL::text, p_limit integer DEFAULT 200)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
 SET jit TO 'off'
AS $function$
declare adm boolean; sc text[]; s text[]; td date := public.v8_today(); lim int; cur jsonb; ck text; cid uuid; res jsonb; l text;
begin
  perform public.perm_need('syn.x');   -- 0020
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  l := nullif(public.v8_trim(p_lsx), '');
  if l is null then raise exception 'Chưa chọn LSX'; end if;
  adm := public.is_admin();
  sc := case when adm then (select coalesce(array_agg(name order by seq, name), '{}') from public.stages)
             else (select coalesce(array_agg(g.name order by g.seq, g.name), '{}') from public.stages g where g.name = any(coalesce(public.my_stages(), '{}'))) end;
  s := case when nullif(public.v8_trim(p_stage), '') is not null and public.v8_trim(p_stage) = any(sc) then array[public.v8_trim(p_stage)] else sc end;
  lim := least(greatest(coalesce(p_limit, 200), 1), 5000);
  cur := public.v81_cur(p_after);
  begin ck := cur ->> 'k'; cid := (cur ->> 'id')::uuid;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;
  if not exists (select 1 from public.items where lsx = l and cancel_at is null) then raise exception 'Không tìm thấy LSX %', l; end if;

  with alli as materialized (
    select i.* from public.items i join public.item_sum x on x.item_id = i.id
     where i.lsx = l and (adm or x.stg && sc)
  ), st as materialized (
    select i.id, i.part_code, i.part_name, i.qty_required as req, greatest(i.qty_per_product, 1) as sp, v.stage, v.visit,
           v.cum,   -- 0021: lũy kế hiệu lực
           coalesce(case when i.due_dates ? v.stage then public.v8_date(i.due_dates ->> v.stage) end, i.delivery_date) as due
      from alli i cross join lateral public.ecum_steps(i.id, i.steps) v
     where v.stage = any(s)
  ), its as materialized (
    select i.* from alli i where exists (select 1 from st where st.id = i.id)
  ), cols as materialized (
    select g.stage, v.visit, g.o, g.stage || '|' || v.visit as key,
           case when m.mv > 1 then g.stage || ' · lần ' || v.visit else g.stage end as label
      from unnest(s) with ordinality g(stage, o)
      cross join lateral (select max(st.visit) as mv from st where st.stage = g.stage) m
      cross join lateral generate_series(1, coalesce(m.mv, 0)) v(visit)
  ), cells as materialized (
    select st.*, c.key, c.o, floor(st.cum / st.sp) as n from st join cols c on c.stage = st.stage and c.visit = st.visit
  ), per as (
    select c.key, c.o, c.visit, min(n) as n, max(n) > min(n) as spread from cells c group by c.key, c.o, c.visit
  ), tg as (
    select coalesce(min(floor(i.qty_required / greatest(i.qty_per_product, 1))), 0) as target from its i
  ), best as (                         -- công đoạn có ít bộ nhất của mỗi chi tiết (Top 10)
    select distinct on (c.id) c.* from cells c order by c.id, c.n, c.o, c.visit
  ), top as (
    select b.*, least((b.n + 1) * b.sp, b.req) - b.cum as need, b.due < td as late
      from best b, tg where b.n < tg.target and b.cum < b.req
     order by b.n, (b.due < td) desc nulls last, coalesce(b.due, '9999-12-31'), public.v81_nat(b.part_code), b.id limit 10
  ), rw as (
    select i.*, x.rkey from its i join public.item_sum x on x.item_id = i.id
     where ck is null or (x.rkey, i.id) > (ck collate "C", cid)
     order by x.rkey, i.id limit lim + 1
  ), rn as (select rw.*, row_number() over (order by rkey, id) as n from rw)
  select jsonb_build_object(
    'lsx', l, 'n_all', (select count(*) from alli), 'n_items', (select count(*) from its), 'target', (select target from tg),
    'cols', coalesce((select jsonb_agg(jsonb_build_object('key', key, 'stage', stage, 'visit', visit, 'label', label) order by o, visit) from cols), '[]'::jsonb),
    'per', coalesce((select jsonb_object_agg(c.key, case when p.key is null then null else jsonb_build_object('n', p.n, 'spread', p.spread) end)
                       from cols c left join per p on p.key = c.key), '{}'::jsonb),
    'final', (select jsonb_build_object('key', key, 'n', n) from per order by o desc, visit desc limit 1),
    'top', case when ck is null then coalesce((select jsonb_agg(jsonb_build_object(
              'item', jsonb_build_object('id', id, 'part_code', part_code, 'part_name', part_name, 'qty', req, 'sp', sp),
              'key', key, 'n', n, 'cum', cum, 'need', need, 'due', due, 'late', coalesce(late, false))
              order by n, late desc nulls last, coalesce(due, '9999-12-31'), public.v81_nat(part_code), id) from top), '[]'::jsonb) end,
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'part_code', r.part_code, 'part_name', r.part_name,
              'sp', greatest(r.qty_per_product, 1), 'qty', r.qty_required, 'plan', floor(r.qty_required / greatest(r.qty_per_product, 1)),
              'cells', (select jsonb_object_agg(c.key, (select jsonb_build_object('cum', e.cum, 'n', e.n,
                                 'status', public.v81_sst(e.cum, e.req, e.due, td)) from cells e where e.id = r.id and e.key = c.key)) from cols c))
              order by r.n) from rn r where r.n <= lim), '[]'::jsonb),
    'next', (select jsonb_build_object('k', rkey, 'id', id)::text from rn where n = lim and exists (select 1 from rn x where x.n > lim)))
  into res;
  return res;
end $function$;

-- Nhập tiến độ (quét QR): bước đã tự xong theo bước sau báo "đã đủ"; lũy kế / còn lại theo lũy kế hiệu lực.
CREATE OR REPLACE FUNCTION public.resolve_scan(p_code text, p_stage text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
 SET jit TO 'off'
AS $function$
declare adm boolean; sc text[]; iid uuid; e text; it public.items; nm text; stg text; st record; au text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  adm := public.is_admin();
  sc := coalesce(public.my_stages(), '{}');
  if not adm and cardinality(sc) = 0 then return jsonb_build_object('ok', false, 'err', 'Tài khoản chưa được gán công đoạn'); end if;
  stg := nullif(public.v8_trim(p_stage), '');
  if stg is null then return jsonb_build_object('ok', false, 'err', 'Chưa chọn công đoạn'); end if;
  if not exists (select 1 from public.stages where name = stg) then
    return jsonb_build_object('ok', false, 'err', format('Công đoạn %s không tồn tại', stg));
  end if;
  if not adm and not (stg = any(sc)) then
    return jsonb_build_object('ok', false, 'err', format('Bạn không thuộc công đoạn %s (ngoài phạm vi được giao)', stg));
  end if;

  select r.iid, r.err into iid, e from public.v81_resolve(p_code) r;
  if e is not null then return jsonb_build_object('ok', false, 'err', e) || case when e like 'ĐÃ HỦY%' then '{"off": true}'::jsonb else '{}'::jsonb end; end if;

  select * into it from public.items where id = iid;
  nm := coalesce(nullif(it.part_code, ''), nullif(it.part_name, ''), 'Mục ' || it.item_no);
  if not exists (select 1 from public.v8_steps(it.steps) x where x.stage = stg) then
    return jsonb_build_object('ok', false, 'err', format('Chi tiết %s không đi qua công đoạn %s', nm, stg));
  end if;
  -- 0021: chọn bước theo lũy kế hiệu lực (bước đã tự xong theo bước sau thì coi như đủ)
  select y.visit, y.k, y.cum, y.raw into st
    from public.ecum_steps(it.id, it.steps) y
   where y.stage = stg and y.cum < it.qty_required
   order by y.k limit 1;
  if not found then
    au := case when exists (select 1 from public.ecum_steps(it.id, it.steps) y where y.stage = stg and y.raw < it.qty_required)
               then ' (tự xong theo công đoạn sau / cụm đã báo đủ)' else '' end;
    -- Chống ghi trùng: kèm lần ghi gần nhất trong 30 ngày (ngày giờ VN · người ghi · số lượng)
    return jsonb_build_object('ok', false, 'dup', true, 'err', format('%s đã đủ số lượng ở công đoạn %s%s', nm, stg, au)
      || coalesce((select format(' · Đã ghi %s · %s · SL %s', to_char(p.created_at at time zone 'Asia/Ho_Chi_Minh', 'DD/MM/YYYY HH24:MI'),
                                 coalesce(nullif(pr.full_name, ''), split_part(pr.email, '@', 1), '?'), trim(to_char(p.qty, 'FM999999990.##')))
                     from public.progress p left join public.profiles pr on pr.id = p.user_id
                    where p.item_id = it.id and p.stage = stg and p.created_at > now() - interval '30 days'
                    order by p.created_at desc limit 1), ''));
  end if;
  return jsonb_build_object('ok', true,
    'item', jsonb_build_object('id', it.id, 'lsx', it.lsx, 'po', it.po, 'item_no', it.item_no, 'part_code', it.part_code,
                               'part_name', it.part_name, 'qty', it.qty_required, 'order_name', it.order_name, 'tech_note', it.tech_note),
    'step', jsonb_build_object('visit', st.visit, 'k', st.k, 'cum', st.cum, 'remaining', it.qty_required - st.cum)
            || case when st.cum > st.raw then jsonb_build_object('auto', st.cum - st.raw) else '{}'::jsonb end,
    -- Công đoạn liền trước (kèm lũy kế) và liền sau theo trình tự của chi tiết
    'prev', (select jsonb_build_object('stage', x.stage, 'visit', x.visit, 'cum', x.cum)
               from public.ecum_steps(it.id, it.steps) x where x.k = st.k - 1),
    'next', (select jsonb_build_object('stage', x.stage, 'visit', x.visit) from public.v8_steps(it.steps) x where x.k = st.k + 1),
    'suggest', it.qty_required - st.cum);
end $function$;

-- Nhập tiến độ từ Excel: kiểm theo lũy kế hiệu lực (giống quét QR).
CREATE OR REPLACE FUNCTION public.prog_imp_check(p_stage text, p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
 SET jit TO 'off'
AS $function$
declare adm boolean; sc text[]; v_st text := public.v8_trim(p_stage); res jsonb := '[]'::jsonb; e jsonb; o int := 0;
        rn int; l text; ino text; pc text; qt text; q numeric; m text; it public.items; nm text; cnt int; st record; seen jsonb := '{}'::jsonb; ky text;
begin
  perform public.perm_need('scan.t');   -- 0020
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' then raise exception 'Dữ liệu không hợp lệ (cần danh sách dòng)'; end if;
  if jsonb_array_length(p_rows) > 2000 then raise exception 'Mỗi lần nhập tối đa 2.000 dòng (đang gửi % dòng), hãy chia nhỏ file', jsonb_array_length(p_rows); end if;
  adm := public.is_admin();
  sc := coalesce(public.my_stages(), '{}');
  if v_st = '' or not exists (select 1 from public.stages where name = v_st) then raise exception 'Chưa chọn công đoạn hợp lệ'; end if;
  if not adm and not (v_st = any(sc)) then raise exception 'Bạn không thuộc công đoạn % (ngoài phạm vi được giao)', v_st; end if;
  for e in select x from jsonb_array_elements(p_rows) x loop
    o := o + 1; m := null; it := null; st := null;
    rn := case when e ->> 'r' ~ '^\d{1,7}$' then (e ->> 'r')::int else o end;
    l := public.v8_trim(e ->> 'lsx'); ino := public.v8_trim(e ->> 'item_no'); pc := public.v8_trim(e ->> 'part_code');
    qt := public.v8_trim(e ->> 'qty'); q := null;
    if l = '' then m := 'thiếu LSX';
    elsif ino = '' then m := 'thiếu Mục';
    elsif qt !~ '^\d{1,9}([.,]\d{1,3})?$' then m := 'SL báo phải là số lớn hơn 0 (tối đa 3 chữ số thập phân)';
    else
      q := replace(qt, ',', '.')::numeric;
      if q <= 0 then m := 'SL báo phải là số lớn hơn 0'; end if;
    end if;
    if m is null then
      select count(*) into cnt from public.items i
       where i.cancel_at is null and i.lsx = l and i.item_no = ino and (pc = '' or lower(i.part_code) = lower(pc));
      if cnt = 0 and public.item_off_key(l, ino, pc) is not null then m := public.item_off_key(l, ino, pc);
      elsif cnt = 0 then m := format('không tìm thấy chi tiết LSX %s · Mục %s%s', l, ino, case when pc <> '' then ' · Mã CT ' || pc else '' end);
      elsif cnt > 1 then m := format('LSX %s · Mục %s khớp %s chi tiết (khác PO / Mã CT) — ghi thêm cột Mã CT để phân biệt', l, ino, cnt);
      else
        select i.* into it from public.items i
         where i.cancel_at is null and i.lsx = l and i.item_no = ino and (pc = '' or lower(i.part_code) = lower(pc));
        nm := coalesce(nullif(it.part_code, ''), nullif(it.part_name, ''), 'Mục ' || it.item_no);
        if not exists (select 1 from public.v8_steps(it.steps) x where x.stage = v_st) then
          m := format('chi tiết %s không đi qua công đoạn %s', nm, v_st);
        else
          select y.visit, y.k, y.cum, y.raw into st   -- 0021: lũy kế hiệu lực
            from public.ecum_steps(it.id, it.steps) y
           where y.stage = v_st and y.cum < it.qty_required order by y.k limit 1;
          if st.visit is null then m := format('%s đã đủ số lượng ở công đoạn %s', nm, v_st);
          elsif q > it.qty_required - st.cum then
            m := format('vượt số còn lại: báo %s, còn %s (SL/ĐH %s, đã làm %s)', public.qc_n(q), public.qc_n(it.qty_required - st.cum),
                        public.qc_n(it.qty_required), public.qc_n(st.cum));
          else
            ky := it.id::text || '|' || st.visit;
            if seen ? ky then m := format('trùng dòng %s (cùng chi tiết) — gộp số lượng vào một dòng', seen ->> ky);
            else seen := seen || jsonb_build_object(ky, rn); end if;
          end if;
        end if;
      end if;
    end if;
    if m is not null then
      res := res || jsonb_build_array(jsonb_build_object('r', rn, 'ok', false, 'err', m, 'qty', q, 'lsx', l, 'item_no', ino, 'part_code', pc)
             || case when it.id is not null then jsonb_build_object('item', public.v81_ct1(it) || jsonb_build_object('order_name', it.order_name, 'tech_note', it.tech_note)) else '{}'::jsonb end);
    else
      res := res || jsonb_build_array(jsonb_build_object('r', rn, 'ok', true, 'qty', q,
        'item', public.v81_ct1(it) || jsonb_build_object('order_name', it.order_name, 'tech_note', it.tech_note),
        'step', jsonb_build_object('visit', st.visit, 'k', st.k, 'cum', st.cum, 'remaining', it.qty_required - st.cum)
                || case when st.cum > st.raw then jsonb_build_object('auto', st.cum - st.raw) else '{}'::jsonb end,
        'prev', (select jsonb_build_object('stage', x.stage, 'visit', x.visit, 'cum', x.cum)
                   from public.ecum_steps(it.id, it.steps) x where x.k = st.k - 1),
        'next', (select jsonb_build_object('stage', x.stage, 'visit', x.visit) from public.v8_steps(it.steps) x where x.k = st.k + 1)));
    end if;
  end loop;
  return jsonb_build_object('stage', v_st, 'rows', res);
end $function$;

-- Mẫu Excel nhập tiến độ: chỉ dòng còn thiếu theo lũy kế hiệu lực.
CREATE OR REPLACE FUNCTION public.prog_tpl(p_stage text, p_lsx text[] DEFAULT NULL::text[], p_limit integer DEFAULT 5000)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
 SET jit TO 'off'
AS $function$
declare adm boolean; sc text[]; v_st text := public.v8_trim(p_stage); lim int := least(greatest(coalesce(p_limit, 5000), 1), 5000); res jsonb;
begin
  perform public.perm_need('scan.t');   -- 0020
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  adm := public.is_admin();
  sc := coalesce(public.my_stages(), '{}');
  if v_st = '' or not exists (select 1 from public.stages where name = v_st) then raise exception 'Chưa chọn công đoạn hợp lệ'; end if;
  if not adm and not (v_st = any(sc)) then raise exception 'Bạn không thuộc công đoạn % (ngoài phạm vi được giao)', v_st; end if;
  if p_lsx is null or cardinality(p_lsx) = 0 then
    return jsonb_build_object('rows', '[]'::jsonb, 'more', false, 'need_lsx', true);
  end if;
  if cardinality(p_lsx) > 50 then raise exception 'Mỗi lần tối đa 50 LSX — lọc bớt LSX'; end if;
  with c as (
    select i.lsx, i.po, i.item_no, i.part_code, i.part_name, i.qty_required as qty, x.visit,
           i.qty_required - x.cum as rem, i.lvl
      from public.items i
      cross join lateral public.ecum_steps(i.id, i.steps) x   -- 0021: lũy kế hiệu lực
     where i.cancel_at is null and i.lsx = any(array(select public.v8_trim(t) from unnest(p_lsx) t)) and x.stage = v_st
       and i.qty_required - x.cum > 0
  ), f as (   -- chỉ lần đầu chưa xong (giống resolve_scan)
    select distinct on (lsx, po, item_no, part_code) * from c order by lsx, po, item_no, part_code, visit
  )
  select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('lsx', lsx, 'po', po, 'item_no', item_no, 'part_code', part_code,
           'part_name', part_name, 'qty', qty, 'rem', rem, 'visit', visit) order by public.v81_nat(lsx), public.ino_nat(item_no, lvl)) filter (where rn <= lim), '[]'::jsonb),
           'more', count(*) > lim)
    into res from (select f.*, row_number() over (order by public.v81_nat(lsx), public.ino_nat(item_no, lvl)) as rn from f) z;
  return res;
end $function$;

-- =====================================================================================================================
-- PHẦN 3 · Báo cáo tiến độ: lọc từng cột công đoạn theo Bước (Bước 1, Bước 2…)
--   p_f.cols = {công đoạn: [số bước, …]} → chi tiết có công đoạn đó ở một trong các bước đã chọn
--   (số bước = thứ tự trong trình tự của chi tiết, giống "B1, B2…" trong ô). Cách lọc cũ theo trạng thái
--   ({công đoạn: ["todo", "done"…]}) vẫn nhận (app cũ /cu/).
-- =====================================================================================================================
create or replace function public.v81_cols_ok(x public.item_sum, p_cols jsonb, td date) returns boolean
language sql immutable as $$
  select p_cols is null or jsonb_typeof(p_cols) <> 'object'
      or not exists (select 1 from jsonb_each(p_cols) c
                      where jsonb_typeof(c.value) = 'array'
                        and not (c.value ? public.v81_stk(x.stg, x.pn, x.pu, c.key, td)
                                 or exists (select 1 from generate_subscripts(x.sk, 1) u(i)
                                             where x.sk[u.i] = array_position(x.stg, c.key) and c.value @> to_jsonb(u.i))))
$$;

-- Các bước có công đoạn p_stage trong phạm vi bộ lọc hiện tại (bỏ lọc của chính cột đó): [{n: số bước, c: số chi tiết}]
create or replace function public.rep_step_opts(p_f jsonb, p_stage text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare c record; td date := public.v8_today(); cand text[]; g text := nullif(public.v8_trim(p_stage), ''); res jsonb;
begin
  perform public.perm_need('rep.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if g is null then raise exception 'Chưa chọn công đoạn'; end if;
  if jsonb_typeof(p_f) = 'object' and jsonb_typeof(p_f -> 'cols') = 'object' then
    p_f := jsonb_set(p_f, '{cols}', (p_f -> 'cols') - g);
  end if;
  select * into c from public.v81_rep_ctx(p_f);
  if (not c.adm and cardinality(c.sc) = 0) or not (g = any(c.s)) then return '[]'::jsonb; end if;
  cand := public.v81_rep_lsx(p_f, td);
  select coalesce(jsonb_agg(jsonb_build_object('n', z.n, 'c', z.c) order by z.n), '[]'::jsonb) into res
    from (select u.i as n, count(distinct x.item_id) as c
            from public.item_sum x cross join lateral generate_subscripts(x.sk, 1) u(i)
           where x.stg @> array[g] and x.sk[u.i] = array_position(x.stg, g)
             and (c.adm or x.stg && c.sc) and (c.allv or x.stg && c.s)
             and (c.pat is null or x.srch like any(c.pat))
             and (c.lsx is null or x.lsx = c.lsx)
             and (cand is null or x.lsx in (select unnest(cand)))
             and (c.st is null or public.v81_has_st(x, c.s, c.fll, c.st, td))
             and (not c.undone or public.v81_undone(x, c.s, c.fll))
             and (c.cols is null or public.v81_cols_ok(x, c.cols, td))
           group by u.i) z;
  return res;
end $$;

-- =====================================================================================================================
-- PHẦN 4 · Cụm (BOM nhiều cấp) — cột, ino_nat, ecum_pf ở đầu PHẦN 2
--   · Import theo BOM: Mục cụm ghi kèm số cụm La Mã (I, I.1, I.1.1, II.3…) để một LSX không có 2 dòng cùng Mục;
--     giao diện gửi thêm parent_no (Mục cụm cha) và lvl (cấp ở cột D–M). import_bom ghi parent_id / lvl sau khi thêm chi tiết.
--   · Cụm cha đã báo n bộ ở bất kỳ bước nào thì mọi bước của chi tiết con tính ít nhất n × (SL/ĐH con / SL/ĐH cụm)
--     (tính khi đọc như PHẦN 2: không tạo dòng tiến độ; BBGH, QC, sản lượng ngày, chặn vượt khi ghi theo số đã báo thật).
--   · v81_ct trả thêm pno / pname (Mục và tên cụm cha) cho Lệnh & In QR, Báo cáo tiến độ.
-- =====================================================================================================================
CREATE OR REPLACE FUNCTION public.import_bom(p_rows jsonb, p_mode text DEFAULT 'check'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
 SET jit TO 'off'
AS $function$
declare ls text[]; l text; c text; m text; n int; k int := 0; r jsonb; rows2 jsonb;
        acc jsonb := jsonb_build_object('n_new', 0, 'n_existing', 0, 'existing', '[]'::jsonb, 'errors', '[]'::jsonb, 'locked', '[]'::jsonb);
        ins int := 0; upd int := 0; skp int := 0; h record; cids uuid[];
begin
  perform public.perm_need('data.t');   -- 0020
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.has_perm('import') then raise exception 'Bạn chưa được cấp quyền nhập lệnh sản xuất'; end if;
  if p_mode is null or p_mode not in ('check', 'skip') then raise exception 'Tham số không hợp lệ: p_mode (chỉ nhận check, skip)'; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'File BOM không có dòng dữ liệu'; end if;
  n := jsonb_array_length(p_rows);
  if n > 5000 then raise exception 'Mỗi lần import theo BOM tối đa 5.000 chi tiết (đang gửi % dòng)', n; end if;
  ls := array(select distinct public.v8_trim(x ->> 'lsx') from jsonb_array_elements(p_rows) x);
  if cardinality(ls) <> 1 then raise exception 'Import theo BOM chỉ nhận MỘT LSX mỗi lần (đang có % LSX)', cardinality(ls); end if;
  l := ls[1];
  m := public.lsx_bad(l, true);
  if m is not null then raise exception '%', m; end if;
  if exists (select 1 from jsonb_array_elements(p_rows) x where public.v8_trim(x ->> 'po') = '') then raise exception 'Thiếu PO — Import theo BOM bắt buộc nhập PO.'; end if;
  m := (select string_agg('Mục ' || z.ino || ' (dòng ' || z.rs || ')', '; ') from (select upper(public.v8_trim(x ->> 'item_no')) as ino, string_agg(coalesce(x ->> '__row', '?'), ', ' order by o) as rs from jsonb_array_elements(p_rows) with ordinality t(x, o) where public.v8_trim(x ->> 'item_no') <> '' group by 1 having count(*) > 1 order by min(o) limit 10) z);
  if m is not null then raise exception 'File BOM có 2 dòng cùng số Mục: %. Sửa file rồi nhập lại.', m; end if;
  c := public.lsx_norm(l);
  perform pg_advisory_xact_lock(hashtextextended('import_bom|' || c, 0));
  select i.lsx, coalesce(i.imp_at, i.created_at) as at, coalesce(nullif(i.imp_name, ''), '') as who into h
    from public.items i where public.lsx_norm(i.lsx) = c order by coalesce(i.imp_at, i.created_at) nulls last limit 1;
  if found then
    if not exists (select 1 from public.items i where i.lsx = h.lsx and i.cancel_at is null) then raise exception 'LSX % đã báo hủy toàn bộ — không import trùng. Cần chạy lại thì khôi phục ở Lệnh & In QR.', h.lsx; end if;
    raise exception '%', format('LSX %s đã có trong hệ thống (đã upload lúc %s%s) — không import trùng. Kiểm tra lại số LSX; cần thêm chi tiết vào LSX này thì dùng Import theo mẫu hoặc Thêm chi tiết.',
      h.lsx, coalesce(to_char(h.at at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM/YYYY'), '(không rõ thời điểm)'),
      case when h.who <> '' then ' bởi ' || h.who else '' end);
  end if;
  select x.lsx, x.completed_at as at into h from public.lsx_history x where public.lsx_norm(x.lsx) = c limit 1;
  if found then
    raise exception 'LSX % đã có trong hệ thống: đã hoàn thành và lưu ở Lịch sử lúc % — không import trùng. Kiểm tra lại số LSX.',
      h.lsx, to_char(h.at at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM/YYYY');
  end if;
  rows2 := (select jsonb_agg(x || jsonb_build_object('lsx', c) order by o) from jsonb_array_elements(p_rows) with ordinality t(x, o));
  while k < n loop
    r := public.import_items((select jsonb_agg(x order by o) from jsonb_array_elements(rows2) with ordinality t(x, o) where o > k and o <= k + 1000), p_mode);
    if p_mode = 'check' then
      acc := jsonb_build_object('n_new', (acc ->> 'n_new')::int + (r ->> 'n_new')::int,
                                'n_existing', (acc ->> 'n_existing')::int + (r ->> 'n_existing')::int,
                                'existing', (acc -> 'existing') || coalesce(r -> 'existing', '[]'::jsonb),
                                'errors', (acc -> 'errors') || coalesce(r -> 'errors', '[]'::jsonb),
                                'locked', (acc -> 'locked') || coalesce(r -> 'locked', '[]'::jsonb));
    else
      ins := ins + (r ->> 'inserted')::int; upd := upd + (r ->> 'updated')::int; skp := skp + (r ->> 'skipped')::int;
    end if;
    k := k + 1000;
  end loop;
  if p_mode = 'check' then return acc || jsonb_build_object('ok', true, 'mode', p_mode, 'n', n, 'lsx', c); end if;
  -- 0021 PHẦN 4: ghi cụm cha (theo Mục cụm cha trong cùng LSX) và cấp. Cụm cha không có trong lần nhập = không thuộc cụm.
  with z as (
    select upper(public.v8_trim(x ->> 'item_no')) as ino, nullif(upper(public.v8_trim(x ->> 'parent_no')), '') as pno,
           case when x ->> 'lvl' ~ '^\s*\d{1,2}\s*$' then (x ->> 'lvl')::smallint end as lvl
      from jsonb_array_elements(p_rows) x
  ), u as (
    update public.items i set parent_id = p.id, lvl = z.lvl
      from z left join public.items p on p.lsx = c and p.cancel_at is null and upper(btrim(p.item_no)) = z.pno
     where i.lsx = c and i.cancel_at is null and upper(btrim(i.item_no)) = z.ino and (z.pno is not null or z.lvl is not null)
       and p.id is distinct from i.id and (i.parent_id, i.lvl) is distinct from (p.id, z.lvl)
    returning i.id
  )
  select array_agg(id) into cids from u;
  if cids is not null then
    perform public.isum_refresh(cids);              -- cột cụm không nằm trong trigger tóm tắt: tính lại ngay
    perform public.lsx_summary_refresh(array[c]);
  end if;
  return jsonb_build_object('ok', true, 'mode', p_mode, 'n', n, 'lsx', c, 'inserted', ins, 'updated', upd, 'skipped', skp);
end $function$;

CREATE OR REPLACE FUNCTION public.v81_ct(i items)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
AS $function$
  select jsonb_build_object('id', i.id, 'lsx', i.lsx, 'po', i.po, 'item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
    'qty', i.qty_required, 'sp', i.qty_per_product, 'order_name', i.order_name, 'tech_note', i.tech_note, 'receiver', i.receiver,
    'mat_desc', i.mat_desc, 'kl_dh', i.kl_dh, 'material', i.material, 'dim_l', i.dim_l, 'dim_w', i.dim_w, 'dim_t', i.dim_t, 'shape', i.shape, 'dn', i.dn, 'dt', i.dt,
    'delivery_date', i.delivery_date,
    'due', coalesce(i.delivery_date, (select min(public.v8_date(e.value)) from jsonb_each_text(case when jsonb_typeof(i.due_dates) = 'object' then i.due_dates else '{}'::jsonb end) e)))
    -- 0021 PHẦN 4: cụm cha (Mục, tên) để hiện "thuộc cụm …"
    || case when i.parent_id is null then '{}'::jsonb
            else coalesce((select jsonb_build_object('pno', p.item_no, 'pname', p.part_name) from public.items p where p.id = i.parent_id), '{}'::jsonb) end
$function$;


-- ---------------------------------------------------------------------------------------------------------------------
-- Quyền gọi
-- ---------------------------------------------------------------------------------------------------------------------
revoke all on function public.ovw_sel(text, text[]) from public, anon, authenticated;
revoke all on function public.ecum_steps(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.ecum_step(uuid, text, int) from public, anon, authenticated;
revoke all on function public.ecum_pf(uuid) from public, anon, authenticated;
revoke all on function public.rep_step_opts(jsonb, text) from public, anon;
grant execute on function public.rep_step_opts(jsonb, text) to authenticated;
do $$ declare f text; begin
  foreach f in array array['ovw_page(text, text, text, int, text, text[])', 'ovw_stats(text, text[])', 'ovw_cats(text, text, text[])'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- Nạp lại bảng tóm tắt theo lũy kế hiệu lực (chỉ ghi dòng thật sự đổi). Khóa ghi tiến độ trong lúc chạy:
-- vài giây ở vài nghìn chi tiết, ~20–60 giây ở 200.000 chi tiết → chạy ngoài giờ quét.
-- ---------------------------------------------------------------------------------------------------------------------
do $$ declare a int; b int; begin
  a := public.isum_refresh(null);
  b := public.lsx_summary_refresh(null);
  raise notice '0021: nạp lại tóm tắt % chi tiết, % LSX có số liệu đổi', a, b;
end $$;

notify pgrst, 'reload schema';
$m0021$;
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
