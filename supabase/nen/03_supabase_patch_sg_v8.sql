-- ============================================================================
-- Vá SG v8 (04/12/2026): bảng tổng hợp theo LSX + RPC phân trang cho 200.000+ chi tiết
-- Chạy SAU supabase_patch_sg_v7.sql (hoặc SG_toan_bo_SQL_v7.sql). An toàn khi chạy lại nhiều lần. Gói trong một giao dịch.
-- Nên chạy thử trên project phụ trước, rồi mới chạy cho project đang dùng.
--
-- 1) lsx_summary: mỗi LSX một dòng (số chi tiết, số đã xong, đã bắt đầu, hạn sớm nhất còn mở, lũy kế theo công đoạn,
--    thời điểm hoàn thành). Trigger MỨC CÂU LỆNH trên items và item_stage_summary chỉ tính lại các LSX bị ảnh hưởng.
--    lsx_summary_rebuild(): nạp lại toàn bộ (tự chạy ở cuối bản vá).
-- 2) pg_trgm + chỉ mục GIN cho ô tìm kiếm; chỉ mục cho quét tem (không cần tải toàn bộ chi tiết về máy).
-- 3) RPC: app_boot, ovw_page, lsx_items, resolve_scan, save_scans, his_page, auto_archive_done, lsx_reminders.
-- 4) archive_lsx() tách phần lõi thành archive_lsx_core() (dùng chung cho nút "Lưu Lịch sử" và lịch chạy tự động).
-- 5) Lịch chạy auto_archive_done mỗi giờ bằng pg_cron (job 'sg_auto_archive') NẾU extension pg_cron đã bật.
--    Trên Supabase: Dashboard › Database › Extensions › bật "pg_cron" TRƯỚC, rồi chạy lại bản vá này để tạo lịch.
-- Ứng dụng cũ (v7) vẫn chạy bình thường sau bản vá này (không đổi bảng/hàm cũ, archive_lsx giữ nguyên hành vi).
-- ============================================================================
begin;

-- ---------------------------------------------------------------------------
-- 0. Extension tìm kiếm gần đúng (Supabase đặt extension trong schema "extensions")
--    Nếu pg_trgm đã được bật ở schema khác (vd. public) thì giữ nguyên, chỉ mục bên dưới tự dò đúng schema.
-- ---------------------------------------------------------------------------
create schema if not exists extensions;
create extension if not exists pg_trgm with schema extensions;

-- ---------------------------------------------------------------------------
-- 1. Hàm phụ trợ
-- ---------------------------------------------------------------------------
-- Ngày hôm nay theo giờ Việt Nam (máy chủ Supabase chạy giờ UTC; "trễ hạn" tính theo ngày ở xưởng)
create or replace function public.v8_today() returns date
language sql stable as $$ select (now() at time zone 'Asia/Ho_Chi_Minh')::date $$;

-- Đọc ngày 'YYYY-MM-DD...' an toàn: chuỗi sai / ngày không tồn tại -> null (không báo lỗi)
create or replace function public.v8_date(t text) returns date
language plpgsql immutable parallel safe as $$
declare y int; m int; d int;
begin
  if t is null or t !~ '^\d{4}-\d{2}-\d{2}' then return null; end if;
  y := substr(t, 1, 4)::int; m := substr(t, 6, 2)::int; d := substr(t, 9, 2)::int;
  if y < 1 or m < 1 or m > 12 or d < 1
     or d > extract(day from (make_date(y, m, 1) + interval '1 month - 1 day'))::int then return null; end if;
  return make_date(y, m, d);
end $$;

-- Bỏ khoảng trắng hai đầu (kể cả khoảng trắng Unicode, giống String.trim() của app)
create or replace function public.v8_trim(t text) returns text
language sql immutable parallel safe as $$ select regexp_replace(coalesce(t, ''), '^\s+|\s+$', '', 'g') $$;

-- Khóa so khớp tem: giống qf(v).toLowerCase() của app (bỏ | và xuống dòng, gộp khoảng trắng, chữ thường)
create or replace function public.v8_qk(t text) returns text
language sql immutable parallel safe as $$
  select lower(btrim(regexp_replace(regexp_replace(coalesce(t, ''), '[|\r\n\t]+', ' ', 'g'), '\s+', ' ', 'g')))
$$;

-- Bỏ dấu tiếng Việt + chữ thường (giống normTxt của app)
create or replace function public.v8_norm(t text) returns text
language sql immutable parallel safe as $$
  select lower(translate(regexp_replace(normalize(coalesce(t, ''), NFD), '[̀-ͯ]', '', 'g'), 'đĐ', 'dd'))
$$;

-- Trình tự bước của chi tiết: items.steps, LỌC công đoạn còn tồn tại; visit = lần đi qua; k = thứ tự bước (từ 0) sau khi lọc
create or replace function public.v8_steps(p_steps jsonb)
returns table(stage text, visit int, k int) language sql stable as $$
  select t.stage,
         (row_number() over (partition by t.stage order by t.ord))::int,
         (row_number() over (order by t.ord) - 1)::int
    from jsonb_array_elements_text(case when jsonb_typeof(p_steps) = 'array' then p_steps else '[]'::jsonb end)
         with ordinality as t(stage, ord)
   where exists (select 1 from public.stages g where g.name = t.stage)
$$;

-- Lệnh gọi từ hệ thống (pg_cron, SQL Editor bằng tài khoản postgres): không có auth.uid(), không SET ROLE
-- (PostgREST luôn SET ROLE anon/authenticated nên lời gọi qua API không bao giờ lọt vào đây)
create or replace function public.v8_is_system() returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is null
     and coalesce(nullif(current_setting('role', true), ''), 'none') = 'none'
     and (session_user::text in ('postgres', 'supabase_admin')
          or exists (select 1 from pg_roles r where r.rolname = session_user and r.rolsuper))
$$;

-- LSX còn dòng chuyển giao tới Giao hàng/Kho mà BBGH chưa lập (cùng điều kiện với archive_lsx v6)
create or replace function public.v8_bb_pending(p_lsx text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.handover h join public.items i on i.id = h.item_id
     where i.lsx = p_lsx and h.bbable > 0
       and (h.to_stage ~* 'giao h[aà]ng' or lower(h.to_stage) ~ '(^|[^[:alpha:]])kho([^[:alpha:]]|$)')
       and public.bb_avail(h.id) > 0)
$$;

-- ---------------------------------------------------------------------------
-- 2. Bảng tổng hợp theo LSX (chỉ trigger/hàm máy chủ ghi; tài khoản đăng nhập chỉ đọc)
--    per_stage = {công đoạn: {"t": số bước, "d": số bước xong, "q": lũy kế (chặn trên SL/ĐH từng bước),
--                             "r": tổng SL/ĐH, "m": hạn sớm nhất của các bước CHƯA xong (null nếu không có)}}
--    "Trễ" không lưu: tính lúc đọc = due_min_open < hôm nay.
-- ---------------------------------------------------------------------------
create table if not exists public.lsx_summary (
  lsx          text primary key,
  order_name   text,
  n_items      int not null default 0,
  n_done       int not null default 0,
  n_started    int not null default 0,
  qty_total    numeric not null default 0,
  due_min_open date,
  per_stage    jsonb not null default '{}'::jsonb,
  done_at      timestamptz,
  updated_at   timestamptz not null default now()
);
alter table public.lsx_summary add column if not exists pct int not null default 0;   -- % theo số lượng mọi bước
-- Chuỗi tìm kiếm của LSX (chữ thường): LSX, tên đơn hàng, các mã + tên chi tiết (bỏ trùng), cách nhau bằng xuống dòng.
-- Ô tìm kiếm Tổng quan chỉ quét 4.000 dòng này thay vì 200.000 chi tiết; lưu không nén để LIKE chạy nhanh.
alter table public.lsx_summary add column if not exists search text not null default '';
-- Lưu KHÔNG nén và giữ trong dòng (tới ~8 KB): đọc per_stage / tìm search không phải giải nén hay đọc bảng TOAST.
alter table public.lsx_summary alter column search set storage external;
alter table public.lsx_summary alter column per_stage set storage external;
alter table public.lsx_summary set (fillfactor = 80, toast_tuple_target = 8160);   -- fillfactor: chừa chỗ để cập nhật sau mỗi lần quét là HOT
create index if not exists lsx_summary_done_at_idx on public.lsx_summary (done_at) where done_at is not null;

alter table public.lsx_summary enable row level security;
drop policy if exists "lsx_summary read" on public.lsx_summary;
create policy "lsx_summary read" on public.lsx_summary for select to authenticated using (true);
revoke all on public.lsx_summary from public, anon, authenticated;
grant select on public.lsx_summary to authenticated;

-- 2a. Tính lại các LSX trong danh sách (null = toàn bộ). Khóa theo từng LSX (thứ tự cố định, không deadlock giữa các lần lưu)
--     rồi mới tính ở câu lệnh sau -> luôn thấy số liệu mới nhất đã ghi của giao dịch khác (không ghi đè số cũ).
create or replace function public.lsx_summary_refresh(p_lsx text[]) returns integer
language plpgsql security definer set search_path = public set jit = off as $$
declare l text; n int := 0;
begin
  if p_lsx is null then
    lock table public.lsx_summary in share row exclusive mode;
    p_lsx := array(select distinct lsx from public.items order by 1);
    delete from public.lsx_summary s where not (s.lsx = any(p_lsx));
  else
    p_lsx := array(select distinct x from unnest(p_lsx) x where x is not null order by 1);
    if cardinality(p_lsx) = 0 then return 0; end if;
    foreach l in array p_lsx loop
      perform pg_advisory_xact_lock(780008, hashtext(l));
    end loop;
    delete from public.lsx_summary s
     where s.lsx = any(p_lsx) and not exists (select 1 from public.items i where i.lsx = s.lsx);
  end if;

  with it as (
    select i.id, i.lsx, i.qty_required as req, i.order_name, i.due_dates, i.delivery_date, i.steps, i.part_code, i.part_name
      from public.items i where i.lsx = any(p_lsx)
  ), zq as materialized (   -- lũy kế của các chi tiết: đọc theo chỉ mục item_id (lateral -> không quét cả bảng dù kế hoạch nào)
    select z.item_id, z.stage, z.visit, z.qty
      from it cross join lateral (select y.item_id, y.stage, y.visit, y.qty from public.item_stage_summary y where y.item_id = it.id) z
  ), st as materialized (
    select it.id, it.lsx, it.req, s.stage,
           least(coalesce(zq.qty, 0), it.req) as cq,
           coalesce(zq.qty, 0) >= it.req as dn,
           coalesce(case when it.due_dates ? s.stage then public.v8_date(it.due_dates ->> s.stage) end, it.delivery_date) as due
      from it cross join lateral public.v8_steps(it.steps) s
      left join zq on zq.item_id = it.id and zq.stage = s.stage and zq.visit = s.visit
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
           coalesce((select max(p.created_at) from public.progress p join public.items x on x.id = p.item_id where x.lsx = pl.lsx), now())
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
end $$;
revoke all on function public.lsx_summary_refresh(text[]) from public, anon, authenticated;

-- 2b. Trigger trên items: trước câu lệnh bật cờ "hoãn" (để trigger của item_stage_summary không tính lại từng dòng),
--     sau câu lệnh tính lại một lần các LSX bị ảnh hưởng (cả LSX cũ và mới khi đổi LSX).
create or replace function public.lsx_summary_defer() returns trigger
language plpgsql security definer set search_path = public set jit = off as $$
begin perform set_config('app.lsx_defer', '1', true); return null; end $$;

create or replace function public.lsx_summary_from_items() returns trigger
language plpgsql security definer set search_path = public set jit = off as $$
declare a text[];
begin
  perform set_config('app.lsx_defer', '', true);
  if tg_op = 'INSERT' then
    select array_agg(distinct n.lsx) into a from new_rows n;
  elsif tg_op = 'DELETE' then
    select array_agg(distinct o.lsx) into a from old_rows o;
  else
    select array_agg(distinct x) into a from (
      select unnest(array[o.lsx, n.lsx]) as x
        from old_rows o join new_rows n on n.id = o.id
       where (o.lsx, o.qty_required, o.steps, o.due_dates, o.delivery_date, o.order_name, o.part_code, o.part_name)
             is distinct from (n.lsx, n.qty_required, n.steps, n.due_dates, n.delivery_date, n.order_name, n.part_code, n.part_name)) z;
  end if;
  if a is not null then perform public.lsx_summary_refresh(a); end if;
  return null;
end $$;

drop trigger if exists trg_lsx_sum_items_before on public.items;
drop trigger if exists trg_lsx_sum_items_ins on public.items;
drop trigger if exists trg_lsx_sum_items_upd on public.items;
drop trigger if exists trg_lsx_sum_items_del on public.items;
create trigger trg_lsx_sum_items_before before insert or update or delete on public.items
  for each statement execute function public.lsx_summary_defer();
create trigger trg_lsx_sum_items_ins after insert on public.items
  referencing new table as new_rows for each statement execute function public.lsx_summary_from_items();
create trigger trg_lsx_sum_items_upd after update on public.items
  referencing old table as old_rows new table as new_rows for each statement execute function public.lsx_summary_from_items();
create trigger trg_lsx_sum_items_del after delete on public.items
  referencing old table as old_rows for each statement execute function public.lsx_summary_from_items();

-- 2c. Trigger trên item_stage_summary (lũy kế đổi do quét/xác nhận/trả lại/xóa tiến độ, đổi tên/xóa công đoạn)
create or replace function public.lsx_summary_from_iss() returns trigger
language plpgsql security definer set search_path = public set jit = off as $$
declare a text[];
begin
  if coalesce(current_setting('app.lsx_defer', true), '') = '1' then return null; end if;   -- đang trong câu lệnh items / save_scans
  if tg_op = 'INSERT' then
    select array_agg(distinct i.lsx) into a from new_rows r join public.items i on i.id = r.item_id;
  elsif tg_op = 'DELETE' then
    select array_agg(distinct i.lsx) into a from old_rows r join public.items i on i.id = r.item_id;
  else
    select array_agg(distinct i.lsx) into a
      from (select item_id from old_rows union select item_id from new_rows) r join public.items i on i.id = r.item_id;
  end if;
  if a is not null then perform public.lsx_summary_refresh(a); end if;
  return null;
end $$;

drop trigger if exists trg_lsx_sum_iss_ins on public.item_stage_summary;
drop trigger if exists trg_lsx_sum_iss_upd on public.item_stage_summary;
drop trigger if exists trg_lsx_sum_iss_del on public.item_stage_summary;
create trigger trg_lsx_sum_iss_ins after insert on public.item_stage_summary
  referencing new table as new_rows for each statement execute function public.lsx_summary_from_iss();
create trigger trg_lsx_sum_iss_upd after update on public.item_stage_summary
  referencing old table as old_rows new table as new_rows for each statement execute function public.lsx_summary_from_iss();
create trigger trg_lsx_sum_iss_del after delete on public.item_stage_summary
  referencing old table as old_rows for each statement execute function public.lsx_summary_from_iss();

-- 2d. Thêm công đoạn / đổi tên công đoạn: chi tiết có steps chứa tên MỚI có thể có thêm bước -> tính lại LSX đó
--     (xóa công đoạn đã được 2c xử lý qua item_stage_summary)
create or replace function public.lsx_summary_from_stages() returns trigger
language plpgsql security definer set search_path = public set jit = off as $$
declare nm text[]; a text[];
begin
  if tg_op = 'INSERT' then
    select array_agg(n.name) into nm from new_rows n;
  else
    select array_agg(n.name) into nm from new_rows n where not exists (select 1 from old_rows o where o.name = n.name);
  end if;
  if nm is null then return null; end if;
  select array_agg(distinct i.lsx) into a from public.items i where jsonb_typeof(i.steps) = 'array' and i.steps ?| nm;
  if a is not null then perform public.lsx_summary_refresh(a); end if;
  return null;
end $$;
drop trigger if exists trg_lsx_sum_stages_ins on public.stages;
drop trigger if exists trg_lsx_sum_stages_upd on public.stages;
create trigger trg_lsx_sum_stages_ins after insert on public.stages
  referencing new table as new_rows for each statement execute function public.lsx_summary_from_stages();
create trigger trg_lsx_sum_stages_upd after update on public.stages
  referencing old table as old_rows new table as new_rows for each statement execute function public.lsx_summary_from_stages();

-- 2e. Nạp lại toàn bộ (admin, hoặc postgres trong SQL Editor / pg_cron)
create or replace function public.lsx_summary_rebuild() returns jsonb
language plpgsql security definer set search_path = public set jit = off as $$
declare n int; t0 timestamptz := clock_timestamp();
begin
  if auth.uid() is null then
    if not public.v8_is_system() then raise exception 'Chưa đăng nhập'; end if;
  elsif not public.is_admin() then raise exception 'Chỉ quản trị viên được nạp lại bảng tổng hợp'; end if;
  n := public.lsx_summary_refresh(null);
  return jsonb_build_object('lsx', (select count(*) from public.lsx_summary), 'changed', n,
                            'ms', round(extract(epoch from clock_timestamp() - t0) * 1000));
end $$;
revoke all on function public.lsx_summary_rebuild() from public, anon;
grant execute on function public.lsx_summary_rebuild() to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Chỉ mục: tìm kiếm (pg_trgm), quét tem, Lịch sử
-- ---------------------------------------------------------------------------
do $$
declare sch text;
begin
  select n.nspname into sch from pg_extension e join pg_namespace n on n.oid = e.extnamespace where e.extname = 'pg_trgm';
  execute format('create index if not exists lsx_summary_lsx_trgm on public.lsx_summary using gin (lsx %I.gin_trgm_ops)', sch);
  execute format('create index if not exists lsx_summary_search_trgm on public.lsx_summary using gin (search %I.gin_trgm_ops)', sch);
  execute format('create index if not exists items_lsx_trgm on public.items using gin (lsx %I.gin_trgm_ops)', sch);
  execute format('create index if not exists items_part_code_trgm on public.items using gin (part_code %I.gin_trgm_ops)', sch);
  execute format('create index if not exists items_part_name_trgm on public.items using gin (part_name %I.gin_trgm_ops)', sch);
  execute format('create index if not exists lsx_history_lsx_trgm on public.lsx_history using gin (lsx %I.gin_trgm_ops)', sch);
end $$;
create index if not exists items_part_code_idx    on public.items (part_code);
create index if not exists items_part_code_lc_idx on public.items (lower(part_code));                          -- quét mã chi tiết
create index if not exists items_qr_idx           on public.items (public.v8_qk(lsx), public.v8_qk(item_no));   -- quét tem LSX | Mục | ...
create index if not exists lsx_history_completed_idx on public.lsx_history (completed_at desc, id);

-- ---------------------------------------------------------------------------
-- 4. Lưu Lịch sử: tách phần lõi của archive_lsx (v6) để lịch chạy tự động (không có auth.uid()) dùng chung.
--    Logic giữ NGUYÊN như v6; chỉ khác: người lưu (archived_by) truyền vào thay vì auth.uid().
--    Hàm lõi KHÔNG cấp cho tài khoản đăng nhập (chỉ gọi qua archive_lsx / auto_archive_done).
-- ---------------------------------------------------------------------------
create or replace function public.archive_lsx_core(p_lsx text, p_apply boolean, p_force boolean, p_by uuid) returns jsonb
language plpgsql security definer set search_path = public set jit = off as $$
declare l text; names text[] := '{}'; blocked text[] := '{}'; nitems int := 0; skipped int := 0; cnt int;
begin
  for l in
    select x.lsx from (select distinct lsx from public.items where p_lsx is null or lsx = p_lsx) x
    where not exists (                                   -- còn chi tiết chưa xong
      select 1 from public.items i
       where i.lsx = x.lsx and (
             jsonb_typeof(i.steps) <> 'array' or jsonb_array_length(i.steps) = 0
          or exists (select 1 from public.iss_steps(i.steps) st
                      where coalesce((select sum(p.qty) from public.progress p
                                       where p.item_id = i.id and p.stage = st.stage and p.visit = st.visit), 0) < i.qty_required)))
  loop
    if not p_force and public.v8_bb_pending(l) then blocked := blocked || l; continue; end if;   -- còn BBGH chưa lập
    if exists (select 1 from public.lsx_history where lsx = l) then skipped := skipped + 1; continue; end if;
    names := names || l;
    if p_apply then
      insert into public.lsx_history(lsx, total_items, total_qty, started_at, completed_at, payload, archived_by)
      select i.lsx, count(*)::int, sum(i.qty_required),
             (select min(p.created_at) from public.progress p join public.items x on x.id = p.item_id where x.lsx = l),
             coalesce((select max(p.created_at) from public.progress p join public.items x on x.id = p.item_id where x.lsx = l), now()),
             jsonb_agg(jsonb_build_object(
               'po', i.po, 'receiver', i.receiver, 'item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
               'qty', i.qty_required, 'steps', i.steps, 'due_dates', i.due_dates,
               'material', i.material, 'dim_l', i.dim_l, 'dim_w', i.dim_w, 'dim_t', i.dim_t, 'shape', i.shape, 'dn', i.dn, 'dt', i.dt,
               'cum', (select coalesce(jsonb_object_agg(z.stage, z.q), '{}'::jsonb)
                         from (select stage, sum(qty) as q from public.progress where item_id = i.id group by stage) z)
             ) order by i.po, i.item_no, i.part_code),
             p_by
        from public.items i where i.lsx = l group by i.lsx
      on conflict (lsx) do nothing;
      delete from public.items where lsx = l;            -- progress, handover, item_stage_summary, lsx_summary xóa theo
      get diagnostics cnt = row_count; nitems := nitems + cnt;
    end if;
  end loop;
  return jsonb_build_object('n', coalesce(array_length(names, 1), 0), 'items', nitems, 'skipped', skipped, 'blocked', to_jsonb(blocked), 'forced', p_force, 'lsx', to_jsonb(names), 'applied', p_apply);
end $$;
revoke all on function public.archive_lsx_core(text, boolean, boolean, uuid) from public, anon, authenticated;

create or replace function public.archive_lsx(p_lsx text default null, p_apply boolean default true, p_force boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_lsx is null and not public.is_admin() then raise exception 'Chỉ quản trị viên được lưu hàng loạt'; end if;
  if p_force and not public.is_admin() then raise exception 'Chỉ quản trị viên được bỏ qua BBGH'; end if;
  return public.archive_lsx_core(p_lsx, p_apply, p_force, auth.uid());
end $$;
grant execute on function public.archive_lsx(text, boolean, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- 5. RPC cho giao diện
-- ---------------------------------------------------------------------------

-- 5a. Khởi động: hồ sơ + phạm vi công đoạn, danh sách công đoạn, khẩu hiệu, giờ máy chủ, phiên bản bảng, số LSX cần nhắc
create or replace function public.app_boot() returns jsonb
language plpgsql stable security definer set search_path = public set jit = off as $$
declare p public.profiles; adm boolean; sc text[]; v jsonb := '{}'::jsonb; t text; n bigint; stale int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into p from public.profiles where id = auth.uid();
  if not found then raise exception 'Không tìm thấy hồ sơ tài khoản, liên hệ quản trị viên'; end if;
  if p.locked then raise exception 'Tài khoản đã bị khóa'; end if;
  adm := p.role = 'admin';
  sc := coalesce(public.my_stages(), '{}');
  foreach t in array array['items','progress','handover','stages','processes','app_settings','profiles','lsx_history'] loop
    if to_regclass(format('public.%I', 'sync_seq_' || t)) is not null then
      execute format('select case when is_called then last_value else 0 end from public.%I', 'sync_seq_' || t) into n;
      v := v || jsonb_build_object(t, n);
    end if;
  end loop;
  select count(*) into stale from public.lsx_summary s
   where s.done_at < now() - interval '7 days' and (adm or s.per_stage ?| sc);
  return jsonb_build_object(
    'me', jsonb_build_object('id', p.id, 'full_name', p.full_name, 'email', p.email, 'role', p.role, 'stages', to_jsonb(sc)),
    'stages', coalesce((select jsonb_agg(jsonb_build_object('name', s.name, 'seq', s.seq) order by s.seq, s.name) from public.stages s), '[]'::jsonb),
    'slogan', coalesce((select a.value ->> 'text' from public.app_settings a where a.key = 'slogan'), ''),
    'now', now(),
    'ver', v,
    'reminders', jsonb_build_object('stale_lsx', stale));
end $$;

-- 5b. Tổng quan: trang LSX (phân trang theo LSX), lọc trạng thái, tìm kiếm, đếm theo trạng thái
--     Quản trị: trạng thái theo mọi công đoạn. Nhân viên: chỉ LSX có chi tiết đi qua công đoạn của mình,
--     per_stage / pct / due_min_open / status tính trên các công đoạn của mình (giống lsxSt(its, sc) của app).
create or replace function public.ovw_page(p_q text default null, p_status text default null, p_after text default null, p_limit int default 50)
returns jsonb language plpgsql stable security definer set search_path = public set jit = off as $$
declare adm boolean; sc text[]; q text; pat text; lim int; td date := public.v8_today(); res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_status is not null and p_status not in ('todo', 'doing', 'late', 'done') then
    raise exception 'Trạng thái lọc không hợp lệ: % (chỉ nhận todo, doing, late, done)', p_status;
  end if;
  adm := public.is_admin();
  sc := coalesce(public.my_stages(), '{}');
  lim := least(greatest(coalesce(p_limit, 50), 1), 500);
  q := nullif(public.v8_trim(p_q), '');
  pat := case when q is not null then '%' || replace(replace(replace(public.v8_norm(q), '\', '\\'), '%', '\%'), '_', '\_') || '%' end;  -- không phân biệt dấu, hoa thường

  if adm then
    with base as (
      select s.* from public.lsx_summary s
       where q is null or s.search like pat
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
    with base as (
      select s.* from public.lsx_summary s
       where s.per_stage ?| sc
         and (q is null or s.search like pat)
    ), w0 as (          -- chỉ đọc đúng các công đoạn của mình (thường 1-3 khóa), không duyệt cả per_stage
      select b.lsx, b.order_name, b.n_items, b.n_done, b.n_started, b.per_stage, a.all_d, a.m, a.sq, a.sr
        from base b
        cross join lateral (
          select bool_and((x.v ->> 'd')::int >= (x.v ->> 't')::int) as all_d,
                 min((x.v ->> 'm')::date) as m,
                 sum((x.v ->> 'q')::numeric) as sq, sum((x.v ->> 'r')::numeric) as sr
            from (select b.per_stage -> k as v from unnest(sc) k) x where x.v is not null) a
    ), w as (
      select w0.*, coalesce(least(100, floor(100 * sq / nullif(sr, 0)))::int, 0) as pct,
             case when all_d then 'done' when m < td then 'late' when sq > 0 then 'doing' else 'todo' end as status
        from w0
    ), pg as (
      select * from w where (p_status is null or status = p_status) and (p_after is null or lsx > p_after)
       order by lsx limit lim + 1
    ), pr as (select pg.*, row_number() over (order by lsx) as rn from pg)
    select jsonb_build_object(
      'rows', coalesce((select jsonb_agg(jsonb_build_object('lsx', lsx, 'order_name', order_name, 'n_items', n_items, 'n_done', n_done,
                         'n_started', n_started, 'pct', pct, 'due_min_open', m, 'status', status,
                         'per_stage', (select jsonb_object_agg(k, per_stage -> k) from unnest(sc) k where per_stage ? k)) order by lsx)
                         from pr where rn <= lim), '[]'::jsonb),
      'next', (select lsx from pr where rn = lim and exists (select 1 from pr where rn > lim)),
      'totals', (select jsonb_build_object('all', count(*), 'todo', count(*) filter (where status = 'todo'),
                   'doing', count(*) filter (where status = 'doing'), 'late', count(*) filter (where status = 'late'),
                   'done', count(*) filter (where status = 'done')) from w))
      into res;
  end if;
  return res;
end $$;

-- 5c. Chi tiết của một LSX (màn hình mở rộng). Nhân viên: chỉ chi tiết / bước thuộc công đoạn của mình.
create or replace function public.lsx_items(p_lsx text) returns jsonb
language plpgsql stable security definer set search_path = public set jit = off as $$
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
                   'due', s.due) order by s.k) as steps
            from (select x.stage, x.visit, x.k,
                         coalesce((select z.qty from public.item_stage_summary z
                                    where z.item_id = i.id and z.stage = x.stage and z.visit = x.visit), 0) as cum,
                         coalesce(public.v8_date(i.due_dates ->> x.stage), i.delivery_date) as due
                    from public.v8_steps(i.steps) x
                   where adm or x.stage = any(sc)) s
        ) st
       where i.lsx = p_lsx and (adm or st.steps is not null)
    ) r;
  return jsonb_build_object('rows', res);
end $$;

-- 5d. Nhận diện mã quét (tem QR / UUID / mã chi tiết / LSX / 12 ký tự hex đầu của id) + bước cần báo ở công đoạn đang chọn
create or replace function public.resolve_scan(p_code text, p_stage text) returns jsonb
language plpgsql stable security definer set search_path = public set jit = off as $$
declare adm boolean; sc text[]; raw text; k text; pp text[]; c uuid[]; c2 uuid[]; lb text; iid uuid; it public.items;
        nm text; stg text; st record; lo uuid; hi uuid;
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

  raw := public.v8_trim(p_code);
  k := lower(public.v8_trim(translate(regexp_replace(raw, '[\x01-\x1f]', '', 'g'), '｜│¦ǀ', '||||')));
  if k = '' then return jsonb_build_object('ok', false, 'err', 'Mã trống'); end if;

  if position('|' in k) > 0 then
    -- Tem: LSX | Mục | Mã CT | Tên chi tiết | SL/ĐH  (Mã CT có thể trống: nhận theo LSX + Mục, rồi Tên + SL/ĐH)
    select array_agg(public.v8_trim(x) order by o) into pp from unnest(string_to_array(k, '|')) with ordinality u(x, o);
    if cardinality(pp) >= 3 and pp[1] <> '' and (pp[3] <> '' or pp[2] <> '') then
      select array_agg(i.id) into c from public.items i
       where public.v8_qk(i.lsx) = pp[1] and public.v8_qk(i.item_no) = pp[2] and public.v8_qk(i.part_code) = pp[3];
      if cardinality(c) > 1 and coalesce(pp[4], '') <> '' then
        select array_agg(i.id) into c2 from public.items i
         where i.id = any(c) and public.v8_norm(public.v8_qk(i.part_name)) = public.v8_norm(pp[4]);
        if cardinality(c2) > 0 then c := c2; end if;
      end if;
      if cardinality(c) > 1 and coalesce(pp[5], '') <> '' then
        select array_agg(i.id) into c2 from public.items i where i.id = any(c) and trim_scale(i.qty_required)::text = pp[5];
        if cardinality(c2) > 0 then c := c2; end if;
      end if;
      if cardinality(c) = 1 then
        iid := c[1];
      else
        lb := upper(pp[1]) || ' | Mục ' || coalesce(nullif(pp[2], ''), '(trống)') || ' | '
              || case when pp[3] <> '' then upper(pp[3]) else 'không có Mã CT' end
              || case when coalesce(pp[4], '') <> '' and pp[3] = '' then ' | ' || upper(pp[4]) else '' end;
        if cardinality(c) > 1 then
          return jsonb_build_object('ok', false, 'err', format('Tem %s trùng %s chi tiết, hãy kiểm tra dữ liệu', lb, cardinality(c)));
        end if;
        return jsonb_build_object('ok', false, 'err', format('Tem không khớp chi tiết nào (%s). Có thể đã xóa hoặc đổi mã, hãy in lại tem', lb));
      end if;
    else
      return jsonb_build_object('ok', false, 'err', format('Tem đọc thiếu hoặc sai định dạng (cần LSX | Mục | Mã CT | Tên chi tiết | SL/ĐH). Đã đọc: “%s”. Quét lại; nếu vẫn lỗi hãy in lại tem', left(raw, 60)));
    end if;
  else
    -- tem cũ (UUID)
    if k ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      select i.id into iid from public.items i where i.id = k::uuid;
    end if;
    -- mã chi tiết duy nhất
    if iid is null then
      select array_agg(i.id) into c from public.items i where lower(i.part_code) = k;
      if cardinality(c) = 1 then iid := c[1];
      elsif cardinality(c) > 1 then
        return jsonb_build_object('ok', false, 'err', format('Mã %s trùng %s chi tiết, hãy quét tem QR', raw, cardinality(c)));
      end if;
    end if;
    -- LSX chỉ có 1 chi tiết
    if iid is null then
      select array_agg(i.id) into c from public.items i where public.v8_qk(i.lsx) = public.v8_qk(k) and lower(i.lsx) = k;
      if cardinality(c) = 1 then iid := c[1];
      elsif cardinality(c) > 1 then
        return jsonb_build_object('ok', false, 'err', format('LSX %s có %s chi tiết, hãy quét tem QR', raw, cardinality(c)));
      end if;
    end if;
    -- mã vạch: 12 ký tự hex đầu của id
    if iid is null and k ~ '^[0-9a-f]{12}$' then
      lo := (substr(k, 1, 8) || '-' || substr(k, 9, 4) || '-0000-0000-000000000000')::uuid;
      hi := (substr(k, 1, 8) || '-' || substr(k, 9, 4) || '-ffff-ffff-ffffffffffff')::uuid;
      select array_agg(i.id) into c from public.items i where i.id between lo and hi;
      if cardinality(c) = 1 then iid := c[1];
      elsif cardinality(c) > 1 then
        return jsonb_build_object('ok', false, 'err', format('Mã barcode %s trùng %s chi tiết, hãy quét tem QR', raw, cardinality(c)));
      end if;
    end if;
    if iid is null then return jsonb_build_object('ok', false, 'err', 'Mã không thuộc hệ thống: ' || left(raw, 40)); end if;
  end if;

  select * into it from public.items where id = iid;
  nm := coalesce(nullif(it.part_code, ''), nullif(it.part_name, ''), 'Mục ' || it.item_no);
  if not exists (select 1 from public.v8_steps(it.steps) x where x.stage = stg) then
    return jsonb_build_object('ok', false, 'err', format('Chi tiết %s không đi qua công đoạn %s', nm, stg));
  end if;
  select y.visit, y.k, y.cum into st
    from (select x.visit, x.k,
                 coalesce((select z.qty from public.item_stage_summary z
                            where z.item_id = it.id and z.stage = x.stage and z.visit = x.visit), 0) as cum
            from public.v8_steps(it.steps) x where x.stage = stg) y
   where y.cum < it.qty_required
   order by y.k limit 1;
  if not found then
    return jsonb_build_object('ok', false, 'err', format('%s đã đủ số lượng ở công đoạn %s', nm, stg));
  end if;
  return jsonb_build_object('ok', true,
    'item', jsonb_build_object('id', it.id, 'lsx', it.lsx, 'po', it.po, 'item_no', it.item_no, 'part_code', it.part_code,
                               'part_name', it.part_name, 'qty', it.qty_required, 'order_name', it.order_name, 'tech_note', it.tech_note),
    'step', jsonb_build_object('visit', st.visit, 'k', st.k, 'cum', st.cum, 'remaining', it.qty_required - st.cum),
    'suggest', it.qty_required - st.cum);
end $$;

-- 5e. Lưu danh sách quét: p_rows = [{"item_id":"…","stage":"Hàn","visit":1,"qty":5}, …]
--     Một giao dịch: lỗi ở bất kỳ dòng nào thì không lưu dòng nào. Trigger tạo lô chuyển giao (Phần 14) vẫn chạy.
-- Chống ghi trùng: mỗi lần bấm "Lưu tất cả" gửi kèm mã lần lưu (p_client_id). Mạng rớt giữa chừng rồi gửi lại cùng mã
-- -> trả lại đúng kết quả lần đầu (dup = true), không ghi thêm. Lần lưu lỗi bị hủy cả giao dịch nên gửi lại sẽ ghi bình thường.
create table if not exists public.scan_batches (
  client_id text primary key,
  user_id uuid not null,
  result jsonb,
  created_at timestamptz not null default now()
);
create index if not exists scan_batches_created_idx on public.scan_batches (created_at);
alter table public.scan_batches enable row level security;
revoke all on public.scan_batches from public, anon, authenticated;

drop function if exists public.save_scans(jsonb);
create or replace function public.save_scans(p_rows jsonb, p_client_id text default null) returns jsonb
language plpgsql security definer set search_path = public set jit = off as $$
declare bt public.scan_batches; res jsonb;
        adm boolean; sc text[]; e jsonb; o int := 0; n int;
        a_item uuid[] := '{}'; a_stage text[] := '{}'; a_visit int[] := '{}'; a_qty numeric[] := '{}';
        v_item uuid; v_stage text; v_visit int; v_qty numeric; it public.items; nm text; g record; ids bigint[]; ls text[]; old_defer text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' then raise exception 'Dữ liệu lưu không hợp lệ (cần danh sách dòng quét)'; end if;
  if p_client_id is not null then
    if p_client_id !~ '^[A-Za-z0-9_-]{8,64}$' then raise exception 'Mã lần lưu không hợp lệ'; end if;
    -- Lần gửi lặp chạy song song sẽ chờ ở khóa chính tới khi lần đầu xong rồi mới đọc kết quả.
    insert into public.scan_batches (client_id, user_id) values (p_client_id, auth.uid()) on conflict do nothing;
    if not found then
      select * into bt from public.scan_batches where client_id = p_client_id;
      if bt.user_id is distinct from auth.uid() then raise exception 'Mã lần lưu không hợp lệ'; end if;
      return coalesce(bt.result, jsonb_build_object('ok', true, 'n', 0, 'ids', '[]'::jsonb)) || jsonb_build_object('dup', true);
    end if;
    if random() < 0.02 then delete from public.scan_batches where created_at < now() - interval '7 days'; end if;
  end if;
  n := jsonb_array_length(p_rows);
  if n = 0 then
    res := jsonb_build_object('ok', true, 'n', 0, 'ids', '[]'::jsonb);
    if p_client_id is not null then update public.scan_batches set result = res where client_id = p_client_id; end if;
    return res;
  end if;
  if n > 500 then raise exception 'Mỗi lần lưu tối đa 500 dòng (đang gửi % dòng)', n; end if;
  adm := public.is_admin();
  sc := coalesce(public.my_stages(), '{}');

  -- 1. Kiểm từng dòng
  for e in select x from jsonb_array_elements(p_rows) x loop
    o := o + 1;
    if jsonb_typeof(e) <> 'object' then raise exception 'Dòng %: dữ liệu không hợp lệ', o; end if;
    if coalesce(e ->> 'item_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Dòng %: mã chi tiết không hợp lệ', o;
    end if;
    v_item := (e ->> 'item_id')::uuid;
    v_stage := nullif(public.v8_trim(e ->> 'stage'), '');
    if v_stage is null then raise exception 'Dòng %: chưa có công đoạn', o; end if;
    if coalesce(e ->> 'visit', '1') !~ '^\d{1,4}$' or coalesce(e ->> 'visit', '1')::int < 1 then
      raise exception 'Dòng %: lần đi qua công đoạn không hợp lệ', o;
    end if;
    v_visit := coalesce(e ->> 'visit', '1')::int;
    if coalesce(e ->> 'qty', '') !~ '^\s*[-+]?(\d+(\.\d*)?|\.\d+)\s*$' then raise exception 'Dòng %: số lượng không hợp lệ', o; end if;
    v_qty := (e ->> 'qty')::numeric;
    if v_qty <= 0 then raise exception 'Dòng %: số lượng phải lớn hơn 0', o; end if;
    if not exists (select 1 from public.stages where name = v_stage) then
      raise exception 'Dòng %: công đoạn % không tồn tại', o, v_stage;
    end if;
    if not adm and not (v_stage = any(sc)) then
      raise exception 'Bạn không thuộc công đoạn % nên không ghi tiến độ được', v_stage;
    end if;
    select * into it from public.items where id = v_item;
    if not found then raise exception 'Dòng %: không tìm thấy chi tiết (có thể đã bị xóa), hãy quét lại', o; end if;
    if not exists (select 1 from public.v8_steps(it.steps) x where x.stage = v_stage and x.visit = v_visit) then
      nm := coalesce(nullif(it.part_code, ''), nullif(it.part_name, ''), 'Mục ' || it.item_no);
      raise exception 'Chi tiết % (LSX %) không đi qua công đoạn % lần %', nm, it.lsx, v_stage, v_visit;
    end if;
    a_item := a_item || v_item; a_stage := a_stage || v_stage; a_visit := a_visit || v_visit; a_qty := a_qty || v_qty;
  end loop;

  -- 2. Khóa từng bước (thứ tự cố định) rồi mới đọc lũy kế -> hai máy quét cùng bước không thể cùng vượt SL/ĐH
  for g in select distinct u.i, u.s, u.v from unnest(a_item, a_stage, a_visit) u(i, s, v) order by 1, 2, 3 loop
    perform pg_advisory_xact_lock(hashtextextended(g.i::text || '|' || g.s || '|' || g.v, 780008));
  end loop;

  -- 3. Chặn vượt SL/ĐH (gộp các dòng cùng bước trong lần lưu này)
  for g in
    select y.*, coalesce((select z.qty from public.item_stage_summary z where z.item_id = y.i and z.stage = y.s and z.visit = y.v), 0) as cur
      from (select u.i, u.s, u.v, sum(u.q) as add, max(it2.qty_required) as req, max(it2.lsx) as lsx,
                   max(coalesce(nullif(it2.part_code, ''), nullif(it2.part_name, ''), 'Mục ' || it2.item_no)) as nm
              from unnest(a_item, a_stage, a_visit, a_qty) u(i, s, v, q)
              join public.items it2 on it2.id = u.i
             group by u.i, u.s, u.v) y
     where coalesce((select z.qty from public.item_stage_summary z where z.item_id = y.i and z.stage = y.s and z.visit = y.v), 0) + y.add > y.req
     order by y.i, y.s, y.v
     limit 1
  loop
    raise exception 'Vượt SL/ĐH tại công đoạn % (lần %) của chi tiết % (LSX %): đã % + % > %',
      g.s, g.v, g.nm, g.lsx, trim_scale(g.cur), trim_scale(g.add), trim_scale(g.req);
  end loop;

  -- 4. Ghi (một câu lệnh: trigger tạo lô chuyển giao gom cả lô vào một batch), rồi tính lại tổng hợp LSX một lần
  old_defer := coalesce(current_setting('app.lsx_defer', true), '');
  perform set_config('app.lsx_defer', '1', true);
  with ins as (
    insert into public.progress (item_id, stage, visit, qty, user_id)
    select u.i, u.s, u.v, u.q, auth.uid()
      from unnest(a_item, a_stage, a_visit, a_qty) with ordinality u(i, s, v, q, o)
     order by u.o
    returning id
  )
  select array_agg(id order by id) into ids from ins;
  perform set_config('app.lsx_defer', old_defer, true);
  select array_agg(distinct i.lsx) into ls from public.items i where i.id = any(a_item);
  perform public.lsx_summary_refresh(ls);
  res := jsonb_build_object('ok', true, 'n', cardinality(ids), 'ids', to_jsonb(ids));
  if p_client_id is not null then update public.scan_batches set result = res where client_id = p_client_id; end if;
  return res;
end $$;

-- 5f. Lịch sử: trang theo completed_at giảm dần (con trỏ = completed_at của dòng cuối).
--     Các dòng trùng completed_at với dòng cuối được trả hết trong cùng trang (không mất dòng khi sang trang).
create or replace function public.his_page(p_q text default null, p_after timestamptz default null, p_limit int default 50)
returns jsonb language plpgsql stable security definer set search_path = public set jit = off as $$
declare q text; pat text; lim int; cut timestamptz; cnt int; res jsonb; nxt timestamptz;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  lim := least(greatest(coalesce(p_limit, 50), 1), 500);
  q := nullif(public.v8_trim(p_q), '');
  pat := case when q is not null then '%' || replace(replace(replace(q, '\', '\\'), '%', '\%'), '_', '\_') || '%' end;
  select count(*), min(h.completed_at) into cnt, cut from (
    select h.completed_at from public.lsx_history h
     where (p_after is null or h.completed_at < p_after) and (pat is null or h.lsx ilike pat)
     order by h.completed_at desc, h.id limit lim) h;
  if cnt < lim then cut := null; end if;       -- trang cuối
  select coalesce(jsonb_agg(jsonb_build_object('id', h.id, 'lsx', h.lsx, 'total_items', h.total_items, 'total_qty', h.total_qty,
                                               'started_at', h.started_at, 'completed_at', h.completed_at)
                            order by h.completed_at desc, h.id), '[]'::jsonb) into res
    from public.lsx_history h
   where (p_after is null or h.completed_at < p_after) and (pat is null or h.lsx ilike pat)
     and (cut is null or h.completed_at >= cut);
  if cut is not null and exists (select 1 from public.lsx_history h where h.completed_at < cut and (pat is null or h.lsx ilike pat)) then
    nxt := cut;
  end if;
  return jsonb_build_object('rows', res, 'next', nxt);
end $$;

-- 5g. Tự chuyển Lịch sử các LSX đã hoàn thành từ p_days ngày trở lên (pg_cron mỗi giờ; admin cũng gọi được).
--     Gọi lõi của archive_lsx(lsx, true, false) cho từng LSX; LSX còn BBGH chưa lập -> blocked.
--     skipped = LSX đã đủ theo bảng tổng hợp nhưng archive_lsx không lưu (trùng tên trong Lịch sử, hoặc lỗi).
create or replace function public.auto_archive_done(p_days int default 1) returns jsonb
language plpgsql security definer set search_path = public set jit = off as $$
declare l text; r jsonb; archived text[] := '{}'; blocked text[] := '{}'; skipped text[] := '{}'; by_ uuid := auth.uid();
begin
  if by_ is null then
    if not public.v8_is_system() then raise exception 'Chưa đăng nhập'; end if;
  elsif not public.is_admin() then
    raise exception 'Chỉ quản trị viên được chạy tự động chuyển Lịch sử';
  end if;
  if p_days is null or p_days < 0 then raise exception 'Số ngày không hợp lệ: %', p_days; end if;
  for l in select s.lsx from public.lsx_summary s
            where s.done_at is not null and s.done_at <= now() - make_interval(days => p_days) order by s.lsx loop
    begin
      r := public.archive_lsx_core(l, true, false, by_);
      if r -> 'lsx' ? l then archived := archived || l;
      elsif r -> 'blocked' ? l then blocked := blocked || l;
      else skipped := skipped || l; end if;
    exception when others then
      raise warning 'auto_archive_done: LSX % lỗi: %', l, sqlerrm;
      skipped := skipped || l;
    end;
  end loop;
  return jsonb_build_object('archived', to_jsonb(archived), 'blocked', to_jsonb(blocked), 'skipped', to_jsonb(skipped));
end $$;

-- 5h. Nhắc nhở: LSX hoàn thành hơn 7 ngày mà vẫn chưa chuyển Lịch sử
create or replace function public.lsx_reminders() returns jsonb
language plpgsql stable security definer set search_path = public set jit = off as $$
declare adm boolean; sc text[]; res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  adm := public.is_admin();
  sc := coalesce(public.my_stages(), '{}');
  select coalesce(jsonb_agg(jsonb_build_object('lsx', s.lsx, 'done_at', s.done_at,
           'days', floor(extract(epoch from now() - s.done_at) / 86400)::int,
           'reason', case when public.v8_bb_pending(s.lsx) then 'Còn BBGH chưa lập'
                          when exists (select 1 from public.lsx_history h where h.lsx = s.lsx) then 'Trùng tên LSX đã có trong Lịch sử'
                          else 'Chưa được chuyển Lịch sử (kiểm tra lịch chạy tự động)' end)
         order by s.done_at, s.lsx), '[]'::jsonb) into res
    from public.lsx_summary s
   where s.done_at < now() - interval '7 days' and (adm or s.per_stage ?| sc);
  return jsonb_build_object('rows', res);
end $$;

-- 5i. Quyền gọi: chỉ tài khoản đăng nhập; hàm nội bộ / trigger không cấp cho ai
revoke all on function public.app_boot(), public.ovw_page(text, text, text, int), public.lsx_items(text),
  public.resolve_scan(text, text), public.save_scans(jsonb, text), public.his_page(text, timestamptz, int),
  public.auto_archive_done(int), public.lsx_reminders() from public, anon;
grant execute on function public.app_boot(), public.ovw_page(text, text, text, int), public.lsx_items(text),
  public.resolve_scan(text, text), public.save_scans(jsonb, text), public.his_page(text, timestamptz, int),
  public.auto_archive_done(int), public.lsx_reminders() to authenticated;
revoke all on function public.lsx_summary_defer(), public.lsx_summary_from_items(), public.lsx_summary_from_iss(),
  public.lsx_summary_from_stages(), public.v8_is_system(), public.v8_bb_pending(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. Nạp bảng tổng hợp lần đầu (chạy lại bản vá = tính lại toàn bộ, kết quả như nhau)
-- ---------------------------------------------------------------------------
select public.lsx_summary_refresh(null);

-- ---------------------------------------------------------------------------
-- 7. Lịch chạy tự động chuyển Lịch sử mỗi giờ (phút 7) bằng pg_cron, CHỈ khi extension đã bật.
--    Supabase: Dashboard › Database › Extensions › pg_cron (bật trước), rồi chạy lại bản vá.
--    Xem lịch: select * from cron.job;  Gỡ lịch: select cron.unschedule('sg_auto_archive');
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if exists (select 1 from cron.job where jobname = 'sg_auto_archive') then
      perform cron.unschedule('sg_auto_archive');
    end if;
    perform cron.schedule('sg_auto_archive', '7 * * * *', 'select public.auto_archive_done(1)');
    raise notice 'Đã đặt lịch pg_cron sg_auto_archive (mỗi giờ, phút 7).';
  elsif exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    raise notice 'pg_cron có sẵn nhưng CHƯA bật: bật ở Dashboard › Database › Extensions rồi chạy lại bản vá để đặt lịch tự động chuyển Lịch sử.';
  else
    raise notice 'Máy chủ không có pg_cron: bỏ qua lịch tự động (quản trị viên gọi auto_archive_done() thủ công).';
  end if;
end $$;

commit;
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- KIỂM TRA SAU KHI CHẠY (tùy chọn, trong SQL Editor):
--   select count(*) from public.lsx_summary;                 -- = số LSX đang có
--   select public.lsx_summary_rebuild();                     -- nạp lại toàn bộ, trả {"lsx":…, "ms":…}
--   select * from cron.job where jobname = 'sg_auto_archive';  -- nếu đã bật pg_cron
-- GỠ BẢN VÁ (quay về v7; dữ liệu nghiệp vụ không đổi):
--   select cron.unschedule('sg_auto_archive');               -- nếu đã đặt lịch
--   drop trigger if exists trg_lsx_sum_items_before on public.items;  drop trigger if exists trg_lsx_sum_items_ins on public.items;
--   drop trigger if exists trg_lsx_sum_items_upd on public.items;     drop trigger if exists trg_lsx_sum_items_del on public.items;
--   drop trigger if exists trg_lsx_sum_iss_ins on public.item_stage_summary; drop trigger if exists trg_lsx_sum_iss_upd on public.item_stage_summary;
--   drop trigger if exists trg_lsx_sum_iss_del on public.item_stage_summary;
--   drop trigger if exists trg_lsx_sum_stages_ins on public.stages;   drop trigger if exists trg_lsx_sum_stages_upd on public.stages;
--   drop table if exists public.lsx_summary;
--   (archive_lsx v8 cho kết quả giống hệt v6 nên có thể giữ; các hàm/chỉ mục v8 khác không ảnh hưởng app v7)
-- ---------------------------------------------------------------------------
