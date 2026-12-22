-- =====================================================================
-- 0002_v8_1 · nguồn: sql/supabase_patch_sg_v8_1.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0002 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0002'; nm text := 'v8_1'; old text;
  b text := $m0002$
-- ============================================================================
-- Vá SG v8.1 (04/12/2026): RPC phân trang / tổng hợp trên máy chủ cho các màn hình còn lại của app
-- (Nhập tiến độ · chuyển giao, Scan kiểm tra, Báo cáo tiến độ, Báo cáo đồng bộ, Lịch sử, Tạo BBGH, Lệnh & In QR, nhập Excel).
-- Chạy SAU supabase_patch_sg_v8.sql. An toàn khi chạy lại nhiều lần. Gói trong một giao dịch.
-- Hợp đồng API: CONTRACT_v81.md. Ứng dụng cũ (v7) và giao diện v8 vẫn chạy bình thường sau bản vá này.
--
-- 1) item_sum: mỗi chi tiết một dòng tóm tắt (công đoạn đi qua, trạng thái từng công đoạn, cờ xong / đã bắt đầu / bước cuối đủ,
--    khóa sắp xếp, chuỗi tìm kiếm). Trigger MỨC CÂU LỆNH trên items / item_stage_summary / stages cập nhật đúng các chi tiết bị ảnh hưởng.
--    Nhờ bảng này, lọc + đếm theo trạng thái trên 200.000 chi tiết không phải đọc 1.000.000 dòng lũy kế mỗi lần.
--    "Trễ" KHÔNG lưu (đổi theo ngày): lưu hạn và tính lúc đọc.
-- 2) RPC mới: ho_counts, ho_list, undo_scan, check_scan, rep_page, rep_totals, syn_lsx, his_detail, his_export, bb_list,
--    data_page, data_ids, items_get, items_delete, import_items. app_boot (v8) bổ sung khóa (không bỏ khóa nào).
-- 3) resolve_scan (v8) dùng chung phần nhận diện mã với check_scan (v81_resolve): kết quả và câu thông báo giữ nguyên.
-- 4) Đợt vá 05/12/2026 (FIX_PLAN_v8): chặn tự đăng ký thành quản trị (handle_new_user, is_admin, is_active, RLS đọc),
--    RPC admin_create_user (tạo tài khoản phía máy chủ, TẮT tự đăng ký), item_sum bản 2 gọn hơn ~45 %,
--    his_page lọc phạm vi cho nhân viên, save_scans trả kèm ho, import_items chặn số quá lớn, anon hết EXECUTE hàm public.
--
-- CÁCH CHẠY: dán CẢ FILE vào SQL Editor, chạy một lần. File gồm HAI giao dịch:
--   (A) đổi cấu trúc / hàm / quyền — ngắn, vài giây;
--   (B) mục 14: nạp lại bảng tóm tắt item_sum CHỈ KHI cần (lần đầu, đổi cấu trúc, hoặc số dòng lệch).
--       Chạy lại file khi dữ liệu đã đúng: (B) không ghi gì. Khi phải nạp lại ở 200.000 chi tiết mất ~20–40 giây
--       và chặn ghi tiến độ trong lúc đó -> chạy ngoài giờ.
-- ============================================================================

do $$ begin
  if to_regclass('public.lsx_summary') is null or to_regprocedure('public.v8_steps(jsonb)') is null
     or to_regprocedure('public.save_scans(jsonb,text)') is null then
    raise exception 'Chưa chạy bản vá v8 (supabase_patch_sg_v8.sql). Hãy chạy v8 trước rồi chạy lại file này. Chưa có gì bị thay đổi.';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 1. Hàm phụ trợ (không security definer, immutable -> được gộp thẳng vào câu truy vấn)
-- ---------------------------------------------------------------------------
-- Khóa sắp xếp "số tự nhiên" (giống Intl.Collator numeric của app): bỏ dấu, chữ thường, mỗi cụm số = độ dài 2 chữ số + số (bỏ 0 đầu)
create or replace function public.v81_nat(t text) returns text
language sql immutable parallel safe as $$
  select coalesce(string_agg(case when r.m[1] ~ '^[0-9]' then lpad(length(y.x)::text, 2, '0') || y.x else r.m[1] end, '' order by r.o), '')
    from regexp_matches(public.v8_norm(t), '([0-9]+|[^0-9]+)', 'g') with ordinality r(m, o)
    cross join lateral (select coalesce(nullif(ltrim(r.m[1], '0'), ''), '0') as x) y
$$;

-- Khóa của cột Dày (số đầu tiên, dấu phẩy thập phân được hiểu): không có số -> '~' (xếp cuối, giống Infinity của app)
-- Số (×1000, làm tròn) ghi dạng "độ dài 3 chữ số + chữ số" (cùng thứ tự với đệm 0 tới 15 chữ số của bản 1, ngắn hơn ~7 ký tự)
create or replace function public.v81_thk(t text) returns text
language sql immutable parallel safe as $$
  select coalesce((select lpad(length(v)::text, 3, '0') || v
                     from (select round(substring(replace(coalesce(t, ''), ',', '.') from '[0-9]+(?:\.[0-9]+)?')::numeric * 1000)::text as v) z
                    where v is not null), '~')
$$;

-- Nội dung tem như app: bỏ | và xuống dòng, gộp khoảng trắng (qf)
create or replace function public.v81_qf(t text) returns text
language sql immutable parallel safe as $$
  select btrim(regexp_replace(regexp_replace(coalesce(t, ''), '[|\r\n\t]+', ' ', 'g'), '\s+', ' ', 'g'))
$$;

-- Trạng thái chi tiết tại một công đoạn từ item_sum.pn (mã gộp t + 1024·d + 1048576·đã bắt đầu) và pu (hạn); null -> 'na'
--   t = số lần đi qua công đoạn, d = số lần đã đủ SL/ĐH. Xong: d >= t; trễ: chưa xong và hạn < hôm nay; đang làm: đã bắt đầu.
drop function if exists public.v81_pst(jsonb, date);
create or replace function public.v81_pst(e int, u date, td date) returns text
language sql immutable parallel safe as $$
  select case when e is null then 'na'
              when (e / 1024) % 1024 >= e % 1024 then 'done'
              when u < td then 'late'
              when e >= 1048576 then 'doing' else 'todo' end
$$;
-- Trạng thái chi tiết tại công đoạn k (đọc mảng theo vị trí của k trong stg)
create or replace function public.v81_stk(stg text[], pn int[], pu date[], k text, td date) returns text
language sql immutable parallel safe as $$
  select public.v81_pst(pn[array_position(stg, k)], pu[array_position(stg, k)], td)
$$;

-- Trạng thái một bước
create or replace function public.v81_sst(cum numeric, req numeric, due date, td date) returns text
language sql immutable parallel safe as $$
  select case when cum >= req then 'done' when due < td then 'late' when cum > 0 then 'doing' else 'todo' end
$$;

-- Bước liền sau (stage, visit) trong trình tự của chi tiết; null nếu là bước cuối / không có
create or replace function public.v81_next(p_steps jsonb, p_stage text, p_visit int) returns jsonb
language sql stable as $$
  select jsonb_build_object('stage', z.ns, 'visit', z.nv)
    from (select s.stage, s.visit, lead(s.stage) over (order by s.k) as ns, lead(s.visit) over (order by s.k) as nv
            from public.v8_steps(p_steps) s) z
   where z.stage = p_stage and z.visit = p_visit and z.ns is not null
   limit 1
$$;

-- Mẫu LIKE cho ô tìm kiếm: bỏ dấu, chữ thường, thoát % _ \
create or replace function public.v81_pat(q text) returns text
language sql immutable parallel safe as $$
  select case when nullif(public.v8_trim(q), '') is not null then
    '%' || replace(replace(replace(public.v8_norm(public.v8_trim(q)), '\', '\\'), '%', '\%'), '_', '\_') || '%' end
$$;

-- Công đoạn Kho / Giao hàng (được lập BBGH), giống canBbStage của app
create or replace function public.v81_is_kho(s text) returns boolean
language sql immutable parallel safe as $$
  select public.v8_norm(s) like '%giao hang%' or public.v8_norm(s) ~ '(^|[^a-z])kho([^a-z]|$)'
$$;

-- Tên hiển thị người dùng
create or replace function public.v81_uname(p uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(nullif(pr.full_name, ''), split_part(pr.email, '@', 1)) from public.profiles pr where pr.id = p
$$;

-- Đọc con trỏ trang (chuỗi JSON do chính máy chủ trả ở "next")
create or replace function public.v81_cur(p text) returns jsonb
language plpgsql immutable as $$
begin
  if p is null or p = '' then return null; end if;
  begin
    return p::jsonb;
  exception when others then
    raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)';
  end;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Bảng tóm tắt theo chi tiết (chỉ trigger / hàm máy chủ ghi; tài khoản đăng nhập không đọc trực tiếp)
--    BẢN 2 (05/12/2026): bỏ ps jsonb / stp / od / oc / nst / updated_at, thay bằng mảng kiểu gọn (~45 % dung lượng bản 1).
--    stg  = công đoạn đi qua (thứ tự lần đầu đi qua)        sk  = mỗi bước (theo k): vị trí công đoạn của bước trong stg (từ 1)
--    stc  = mỗi bước: lũy kế                               pn  = mỗi công đoạn: t + 1024·d + 1048576·(đã bắt đầu)
--    pu   = mỗi công đoạn: hạn (null = không có hạn)         t = số lần đi qua (≤ 1023), d = số lần đủ SL/ĐH
--    q/r  = tổng lũy kế (chặn trên SL/ĐH) / tổng SL/ĐH của mọi bước.
--    due_open = hạn sớm nhất của công đoạn CHƯA xong (có hạn) -> "có công đoạn trễ" = due_open < hôm nay
--    doing_max / todo_max = hạn muộn nhất của công đoạn chưa xong đã / chưa bắt đầu ('infinity' = không có hạn)
--      -> "có công đoạn đang làm (chưa trễ)" = doing_max >= hôm nay; tương tự "chưa bắt đầu".
--    "Trễ" KHÔNG lưu (đổi theo ngày): lưu hạn và tính lúc đọc.
-- ---------------------------------------------------------------------------
-- Bảng bản 1 (cột ps jsonb) là dữ liệu dẫn xuất: xóa để tạo lại; nạp lại ở mục 14 (giao dịch riêng, sau commit).
-- Hàm nhận kiểu dòng item_sum bản 1 bị xóa theo (cascade) và được tạo lại ở dưới.
do $$ begin
  if to_regclass('public.item_sum') is not null
     and not exists (select 1 from pg_attribute where attrelid = to_regclass('public.item_sum') and attname = 'pn' and not attisdropped) then
    drop table public.item_sum cascade;
  end if;
end $$;
drop function if exists public.v81_dstp(text[], text[], numeric[], numeric, jsonb, boolean, date, date, date, text[], text, int, date);
drop function if exists public.v81_open(jsonb, numeric, uuid, text, int);
drop function if exists public.v81_late(date[], int[], date);
drop function if exists public.v81_nlate(int[], date[], date);

create table if not exists public.item_sum (
  item_id    uuid primary key references public.items(id) on delete cascade,
  due_open   date,
  doing_max  date,
  todo_max   date,
  done       boolean not null default false,
  started    boolean not null default false,
  last_full  boolean not null default false,
  any_done   boolean not null default false,
  lsx        text not null,
  req        numeric not null default 0,
  q          numeric not null default 0,
  r          numeric not null default 0,
  stg        text[] not null default '{}',
  sk         int2[] not null default '{}',
  stc        numeric[] not null default '{}',
  pn         int4[] not null default '{}',
  pu         date[] not null default '{}',
  srch       text not null default '',
  rkey       text collate "C" not null default '',
  dkey       text collate "C" not null default ''
) with (fillfactor = 90);
alter table public.item_sum set (fillfactor = 90);
create index if not exists item_sum_lsx_idx  on public.item_sum (lsx);
create index if not exists item_sum_rkey_idx on public.item_sum (rkey, item_id);
create index if not exists item_sum_dkey_idx on public.item_sum (dkey, item_id);
create index if not exists item_sum_stg_idx  on public.item_sum using gin (stg);
alter table public.item_sum enable row level security;
revoke all on public.item_sum from public, anon, authenticated;

-- 2a. Tính lại tóm tắt của các chi tiết (null = toàn bộ). Khóa theo chi tiết (thứ tự cố định) rồi mới đọc -> không ghi đè số mới.
--     Chỉ ghi dòng thật sự đổi (chạy lại khi dữ liệu đã đúng: 0 dòng được ghi, không phình bảng).
create or replace function public.isum_refresh(p_ids uuid[]) returns integer
language plpgsql security definer set search_path = public set jit = off as $$
declare n int := 0; x uuid;
begin
  if p_ids is null then
    lock table public.item_sum in share row exclusive mode;
    p_ids := array(select id from public.items order by 1);
  else
    -- chỉ chi tiết còn tồn tại (trigger của các dòng xóa dây chuyền có thể chạy sau khi chi tiết đã bị xóa)
    p_ids := array(select distinct u from unnest(p_ids) u where u is not null
                     and exists (select 1 from public.items i where i.id = u) order by 1);
    if cardinality(p_ids) = 0 then return 0; end if;
    if cardinality(p_ids) > 1000 then
      lock table public.item_sum in share row exclusive mode;
    else
      foreach x in array p_ids loop perform pg_advisory_xact_lock(780081, hashtext(x::text)); end loop;
    end if;
  end if;

  with it as materialized (
    select i.id, i.lsx, i.po, i.item_no, i.part_code, i.part_name, i.qty_required as req, i.steps, i.due_dates, i.delivery_date,
           i.material, i.dim_t
      from public.items i where i.id = any(p_ids)
  ), st as materialized (
    select it.id, s.stage, s.visit, s.k, it.req, coalesce(z.qty, 0) as cum,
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
         public.v81_nat(it.lsx) || chr(1) || public.v81_nat(it.item_no),
         (case when public.v8_norm(public.v8_trim(it.material)) = '' then '1' else '0' end) || public.v81_nat(public.v8_trim(it.material))
           || chr(1) || public.v81_thk(it.dim_t) || chr(1) || public.v81_nat(it.lsx) || chr(1) || public.v81_nat(it.po)
           || chr(1) || public.v81_nat(it.item_no)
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
end $$;
revoke all on function public.isum_refresh(uuid[]) from public, anon, authenticated;
-- 2b. Trigger trên items: trước câu lệnh bật cờ hoãn (trigger của item_stage_summary bỏ qua từng dòng),
--     sau câu lệnh tính lại một lần các chi tiết bị ảnh hưởng. Xóa chi tiết: item_sum xóa theo (FK cascade).
create or replace function public.isum_defer() returns trigger
language plpgsql security definer set search_path = public set jit = off as $$
begin perform set_config('app.isum_defer', '1', true); return null; end $$;

create or replace function public.isum_from_items() returns trigger
language plpgsql security definer set search_path = public set jit = off as $$
declare a uuid[];
begin
  perform set_config('app.isum_defer', '', true);
  if tg_op = 'INSERT' then
    select array_agg(n.id) into a from new_rows n;
  elsif tg_op = 'UPDATE' then
    select array_agg(n.id) into a
      from old_rows o join new_rows n on n.id = o.id
     where (o.lsx, o.po, o.item_no, o.part_code, o.part_name, o.qty_required, o.steps, o.due_dates, o.delivery_date, o.material, o.dim_t)
           is distinct from
           (n.lsx, n.po, n.item_no, n.part_code, n.part_name, n.qty_required, n.steps, n.due_dates, n.delivery_date, n.material, n.dim_t);
  end if;
  if a is not null then perform public.isum_refresh(a); end if;
  return null;
end $$;

drop trigger if exists trg_isum_items_before on public.items;
drop trigger if exists trg_isum_items_ins on public.items;
drop trigger if exists trg_isum_items_upd on public.items;
drop trigger if exists trg_isum_items_del on public.items;
create trigger trg_isum_items_before before insert or update or delete on public.items
  for each statement execute function public.isum_defer();
create trigger trg_isum_items_ins after insert on public.items
  referencing new table as new_rows for each statement execute function public.isum_from_items();
create trigger trg_isum_items_upd after update on public.items
  referencing old table as old_rows new table as new_rows for each statement execute function public.isum_from_items();
create trigger trg_isum_items_del after delete on public.items
  for each statement execute function public.isum_from_items();

-- 2c. Trigger trên item_stage_summary (lũy kế đổi do quét / xác nhận / trả lại / xóa tiến độ / đổi tên, xóa công đoạn)
create or replace function public.isum_from_iss() returns trigger
language plpgsql security definer set search_path = public set jit = off as $$
declare a uuid[];
begin
  if coalesce(current_setting('app.isum_defer', true), '') = '1' then return null; end if;   -- đang trong câu lệnh items
  if tg_op = 'INSERT' then
    select array_agg(distinct r.item_id) into a from new_rows r;
  elsif tg_op = 'DELETE' then
    select array_agg(distinct r.item_id) into a from old_rows r where exists (select 1 from public.items i where i.id = r.item_id);
  else
    select array_agg(distinct r.item_id) into a from (select item_id from old_rows union select item_id from new_rows) r
     where exists (select 1 from public.items i where i.id = r.item_id);
  end if;
  if a is not null then perform public.isum_refresh(a); end if;
  return null;
end $$;

drop trigger if exists trg_isum_iss_ins on public.item_stage_summary;
drop trigger if exists trg_isum_iss_upd on public.item_stage_summary;
drop trigger if exists trg_isum_iss_del on public.item_stage_summary;
create trigger trg_isum_iss_ins after insert on public.item_stage_summary
  referencing new table as new_rows for each statement execute function public.isum_from_iss();
create trigger trg_isum_iss_upd after update on public.item_stage_summary
  referencing old table as old_rows new table as new_rows for each statement execute function public.isum_from_iss();
create trigger trg_isum_iss_del after delete on public.item_stage_summary
  referencing old table as old_rows for each statement execute function public.isum_from_iss();

-- 2d. Thêm / đổi tên / xóa công đoạn: chi tiết có steps chứa tên đó đổi trình tự bước hợp lệ -> tính lại
create or replace function public.isum_from_stages() returns trigger
language plpgsql security definer set search_path = public set jit = off as $$
declare nm text[]; a uuid[];
begin
  if tg_op = 'INSERT' then
    select array_agg(n.name) into nm from new_rows n;
  elsif tg_op = 'DELETE' then
    select array_agg(o.name) into nm from old_rows o;
  else
    select array_agg(x) into nm from (select n.name as x from new_rows n union select o.name from old_rows o) z;
  end if;
  if nm is null then return null; end if;
  select array_agg(i.id) into a from public.items i where jsonb_typeof(i.steps) = 'array' and i.steps ?| nm;
  if a is not null then perform public.isum_refresh(a); end if;
  return null;
end $$;
drop trigger if exists trg_isum_stages_ins on public.stages;
drop trigger if exists trg_isum_stages_upd on public.stages;
drop trigger if exists trg_isum_stages_del on public.stages;
create trigger trg_isum_stages_ins after insert on public.stages
  referencing new table as new_rows for each statement execute function public.isum_from_stages();
create trigger trg_isum_stages_upd after update on public.stages
  referencing old table as old_rows new table as new_rows for each statement execute function public.isum_from_stages();
create trigger trg_isum_stages_del after delete on public.stages
  referencing old table as old_rows for each statement execute function public.isum_from_stages();

revoke all on function public.isum_defer(), public.isum_from_items(), public.isum_from_iss(), public.isum_from_stages()
  from public, anon, authenticated;

-- 2e. SỬA LỖI v7: đổi tên công đoạn làm lũy kế item_stage_summary bị cộng HAI lần
--     (progress.stage đổi theo khóa ngoại ON UPDATE CASCADE -> trigger iss_from_progress đã chuyển số lượng sang tên mới,
--      rồi iss_stage_rename đổi tên cả dòng cũ còn giữ số lượng). Cách sửa: chỉ chuyển cấu trúc bước (k) sang tên mới,
--     số lượng do trigger của progress chuyển -> đúng dù trigger nào chạy trước.
create or replace function public.iss_stage_rename() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.item_stage_summary (item_id, stage, visit, k, qty)
  select s.item_id, new.name, s.visit, s.k, 0 from public.item_stage_summary s where s.stage = old.name
  on conflict (item_id, stage, visit) do update set k = excluded.k;
  delete from public.item_stage_summary where stage = old.name;
  return null;
end $$;

-- ---------------------------------------------------------------------------
-- 3. Nhận diện mã quét (dùng chung cho resolve_scan và check_scan). Câu thông báo giữ nguyên như v8 / app cũ.
-- ---------------------------------------------------------------------------
create or replace function public.v81_resolve(p_code text, out iid uuid, out err text)
language plpgsql stable security definer set search_path = public set jit = off as $$
declare raw text; k text; pp text[]; c uuid[]; c2 uuid[]; lb text; lo uuid; hi uuid;
begin
  raw := public.v8_trim(p_code);
  k := lower(public.v8_trim(translate(regexp_replace(raw, '[\x01-\x1f]', '', 'g'), '｜│¦ǀ', '||||')));
  if k = '' then err := 'Mã trống'; return; end if;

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
          err := format('Tem %s trùng %s chi tiết, hãy kiểm tra dữ liệu', lb, cardinality(c)); return;
        end if;
        err := format('Tem không khớp chi tiết nào (%s). Có thể đã xóa hoặc đổi mã, hãy in lại tem', lb); return;
      end if;
    else
      err := format('Tem đọc thiếu hoặc sai định dạng (cần LSX | Mục | Mã CT | Tên chi tiết | SL/ĐH). Đã đọc: “%s”. Quét lại; nếu vẫn lỗi hãy in lại tem', left(raw, 60));
      return;
    end if;
  else
    if k ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then          -- tem cũ (UUID)
      select i.id into iid from public.items i where i.id = k::uuid;
    end if;
    if iid is null then                                                                       -- mã chi tiết duy nhất
      select array_agg(i.id) into c from public.items i where lower(i.part_code) = k;
      if cardinality(c) = 1 then iid := c[1];
      elsif cardinality(c) > 1 then err := format('Mã %s trùng %s chi tiết, hãy quét tem QR', raw, cardinality(c)); return;
      end if;
    end if;
    if iid is null then                                                                       -- LSX chỉ có 1 chi tiết
      select array_agg(i.id) into c from public.items i where public.v8_qk(i.lsx) = public.v8_qk(k) and lower(i.lsx) = k;
      if cardinality(c) = 1 then iid := c[1];
      elsif cardinality(c) > 1 then err := format('LSX %s có %s chi tiết, hãy quét tem QR', raw, cardinality(c)); return;
      end if;
    end if;
    if iid is null and k ~ '^[0-9a-f]{12}$' then                                            -- mã vạch: 12 ký tự hex đầu của id
      lo := (substr(k, 1, 8) || '-' || substr(k, 9, 4) || '-0000-0000-000000000000')::uuid;
      hi := (substr(k, 1, 8) || '-' || substr(k, 9, 4) || '-ffff-ffff-ffffffffffff')::uuid;
      select array_agg(i.id) into c from public.items i where i.id between lo and hi;
      if cardinality(c) = 1 then iid := c[1];
      elsif cardinality(c) > 1 then err := format('Mã barcode %s trùng %s chi tiết, hãy quét tem QR', raw, cardinality(c)); return;
      end if;
    end if;
    if iid is null then err := 'Mã không thuộc hệ thống: ' || left(raw, 40); end if;
  end if;
end $$;
revoke all on function public.v81_resolve(text) from public, anon, authenticated;

-- resolve_scan (v8): giữ nguyên chữ ký, thứ tự kiểm tra và kết quả; phần nhận diện mã chuyển sang v81_resolve
create or replace function public.resolve_scan(p_code text, p_stage text) returns jsonb
language plpgsql stable security definer set search_path = public set jit = off as $$
declare adm boolean; sc text[]; iid uuid; e text; it public.items; nm text; stg text; st record;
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
  if e is not null then return jsonb_build_object('ok', false, 'err', e); end if;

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
    -- Chống ghi trùng: kèm lần ghi gần nhất trong 30 ngày (ngày giờ VN · người ghi · số lượng)
    return jsonb_build_object('ok', false, 'dup', true, 'err', format('%s đã đủ số lượng ở công đoạn %s', nm, stg)
      || coalesce((select format(' · Đã ghi %s · %s · SL %s', to_char(p.created_at at time zone 'Asia/Ho_Chi_Minh', 'DD/MM/YYYY HH24:MI'),
                                 coalesce(nullif(pr.full_name, ''), split_part(pr.email, '@', 1), '?'), trim(to_char(p.qty, 'FM999999990.##')))
                     from public.progress p left join public.profiles pr on pr.id = p.user_id
                    where p.item_id = it.id and p.stage = stg and p.created_at > now() - interval '30 days'
                    order by p.created_at desc limit 1), ''));
  end if;
  return jsonb_build_object('ok', true,
    'item', jsonb_build_object('id', it.id, 'lsx', it.lsx, 'po', it.po, 'item_no', it.item_no, 'part_code', it.part_code,
                               'part_name', it.part_name, 'qty', it.qty_required, 'order_name', it.order_name, 'tech_note', it.tech_note),
    'step', jsonb_build_object('visit', st.visit, 'k', st.k, 'cum', st.cum, 'remaining', it.qty_required - st.cum),
    -- Công đoạn liền trước (kèm lũy kế) và liền sau theo trình tự của chi tiết
    'prev', (select jsonb_build_object('stage', x.stage, 'visit', x.visit,
                      'cum', coalesce((select z.qty from public.item_stage_summary z where z.item_id = it.id and z.stage = x.stage and z.visit = x.visit), 0))
               from public.v8_steps(it.steps) x where x.k = st.k - 1),
    'next', (select jsonb_build_object('stage', x.stage, 'visit', x.visit) from public.v8_steps(it.steps) x where x.k = st.k + 1),
    'suggest', it.qty_required - st.cum);
end $$;

-- ---------------------------------------------------------------------------
-- 4. Dữ liệu dùng chung cho các RPC
-- ---------------------------------------------------------------------------
-- Đối tượng CT đầy đủ
create or replace function public.v81_ct(i public.items) returns jsonb
language sql stable as $$
  select jsonb_build_object('id', i.id, 'lsx', i.lsx, 'po', i.po, 'item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
    'qty', i.qty_required, 'sp', i.qty_per_product, 'order_name', i.order_name, 'tech_note', i.tech_note, 'receiver', i.receiver,
    'material', i.material, 'dim_l', i.dim_l, 'dim_w', i.dim_w, 'dim_t', i.dim_t, 'shape', i.shape, 'dn', i.dn, 'dt', i.dt,
    'delivery_date', i.delivery_date,
    'due', coalesce(i.delivery_date, (select min(public.v8_date(e.value)) from jsonb_each_text(case when jsonb_typeof(i.due_dates) = 'object' then i.due_dates else '{}'::jsonb end) e)))
$$;

-- CT ngắn
create or replace function public.v81_ct1(i public.items) returns jsonb
language sql stable as $$
  select jsonb_build_object('id', i.id, 'lsx', i.lsx, 'po', i.po, 'item_no', i.item_no, 'part_code', i.part_code,
                            'part_name', i.part_name, 'qty', i.qty_required)
$$;

-- Các bước của chi tiết kèm lũy kế, trạng thái, hạn (p_only = chỉ các công đoạn này; null = mọi bước)
create or replace function public.v81_steps(i public.items, p_only text[], td date) returns jsonb
language sql stable as $$
  select coalesce(jsonb_agg(jsonb_build_object('stage', s.stage, 'visit', s.visit, 'k', s.k, 'cum', s.cum,
            'status', public.v81_sst(s.cum, i.qty_required, s.due, td), 'due', s.due) order by s.k), '[]'::jsonb)
    from (select x.stage, x.visit, x.k,
                 coalesce((select z.qty from public.item_stage_summary z where z.item_id = i.id and z.stage = x.stage and z.visit = x.visit), 0) as cum,
                 coalesce(case when i.due_dates ? x.stage then public.v8_date(i.due_dates ->> x.stage) end, i.delivery_date) as due
            from public.v8_steps(i.steps) x
           where p_only is null or x.stage = any(p_only)) s
$$;

-- Trạng thái LSX theo các công đoạn S (giống lsxSt(grp, stg) / ovw_page); null = LSX không có bước nào trong S
create or replace function public.v81_lsx_st(s public.lsx_summary, p_s text[], p_full boolean, td date) returns text
language sql immutable as $$
  select case when s.lsx is null then null
    when p_full then
      case when s.per_stage = '{}'::jsonb then null
           when s.n_items > 0 and s.n_done = s.n_items then 'done'
           when s.due_min_open < td then 'late'
           when s.n_started > 0 then 'doing' else 'todo' end
    else (select case when count(*) = 0 then null
                      when bool_and((v ->> 'd')::numeric >= (v ->> 't')::numeric) then 'done'
                      when min((v ->> 'm')::date) < td then 'late'
                      when sum((v ->> 'q')::numeric) > 0 then 'doing' else 'todo' end
            from (select s.per_stage -> k as v from unnest(p_s) k) z where v is not null) end
$$;

-- Chi tiết có ÍT NHẤT một công đoạn (trong S) mang trạng thái p_st
create or replace function public.v81_has_st(x public.item_sum, p_s text[], p_full boolean, p_st text, td date) returns boolean
language sql immutable as $$
  select case when p_full then
    case p_st when 'done' then x.any_done when 'late' then x.due_open < td
              when 'doing' then x.doing_max >= td when 'todo' then x.todo_max >= td else false end
  else exists (select 1 from unnest(x.stg, x.pn, x.pu) u(s, e, d) where u.s = any(p_s) and public.v81_pst(u.e, u.d, td) = p_st) end
$$;

-- Chi tiết chưa hoàn thành trong S (giống "undone" của Báo cáo tiến độ)
create or replace function public.v81_undone(x public.item_sum, p_s text[], p_full boolean) returns boolean
language sql immutable as $$
  select case when p_full then not x.done
  else exists (select 1 from unnest(x.stg, x.pn) u(s, e) where u.s = any(p_s) and (u.e / 1024) % 1024 < u.e % 1024) end
$$;

-- Phễu lọc theo cột: {"công đoạn": ["todo","late","na",…]}
create or replace function public.v81_cols_ok(x public.item_sum, p_cols jsonb, td date) returns boolean
language sql immutable as $$
  select p_cols is null or jsonb_typeof(p_cols) <> 'object'
      or not exists (select 1 from jsonb_each(p_cols) c
                      where jsonb_typeof(c.value) = 'array' and not (c.value ? public.v81_stk(x.stg, x.pn, x.pu, c.key, td)))
$$;

-- Các trạng thái của chi tiết tại (công đoạn sg, bước sn) trong phạm vi sc (giống dSteps + dStIs của tab Lệnh & In QR).
-- Nhận cột rời, viết bằng plpgsql: không dựng cả dòng item_sum cho mỗi lần gọi (nhanh ~4–20 lần ở 200.000 chi tiết).
create or replace function public.v81_dstp(stg text[], sk int2[], stc numeric[], req numeric, pn int[], pu date[], any_done boolean,
  due_open date, doing_max date, todo_max date, p_sc text[], p_sg text, p_sn int, td date) returns text[]
language plpgsql immutable parallel safe as $$
declare r text[] := '{}'; i int; v text;
begin
  if p_sn is not null then
    if p_sn between 1 and cardinality(sk) and stg[sk[p_sn]] = any(p_sc) and (p_sg is null or stg[sk[p_sn]] = p_sg) then
      return array[public.v81_sst(stc[p_sn], req, pu[sk[p_sn]], td)];
    end if;
    return r;
  end if;
  if p_sg is null and stg <@ p_sc then          -- mọi công đoạn của chi tiết đều trong phạm vi: đọc cột tóm tắt
    if any_done then r := r || 'done'::text; end if;
    if due_open < td then r := r || 'late'::text; end if;
    if doing_max >= td then r := r || 'doing'::text; end if;
    if todo_max >= td then r := r || 'todo'::text; end if;
    return r;
  end if;
  if p_sg is not null then
    i := array_position(stg, p_sg);
    if p_sg = any(p_sc) and i is not null then return array[public.v81_pst(pn[i], pu[i], td)]; end if;
    return r;
  end if;
  for i in 1 .. coalesce(cardinality(stg), 0) loop
    if stg[i] = any(p_sc) then v := public.v81_pst(pn[i], pu[i], td); if not v = any(r) then r := r || v; end if; end if;
  end loop;
  return r;
end $$;

-- Còn lại ở bước chưa xong đầu tiên trong phạm vi (remOf). p_sc null = mọi bước (quản trị).
create or replace function public.v81_rem(x public.item_sum, p_sc text[]) returns numeric
language sql immutable as $$
  select coalesce((select x.req - u.c from unnest(x.sk, x.stc) with ordinality u(s, c, o)
                    where (p_sc is null or x.stg[u.s] = any(p_sc)) and u.c < x.req order by u.o limit 1), 0)
$$;

-- Lũy kế của một bước (item, công đoạn, lần) — tham số vô hướng để được gộp thẳng vào câu truy vấn (nhanh hơn hàm nhận cả dòng)
create or replace function public.v81_cum(p_item uuid, p_stage text, p_visit int) returns numeric
language sql stable as $$
  select coalesce((select z.qty from public.item_stage_summary z where z.item_id = p_item and z.stage = p_stage and z.visit = p_visit), 0)
$$;
-- Dòng chuyển giao còn chờ có thể nhận: cap = min(pend, SL/ĐH − lũy kế bước nhận) (giống hoCap)
create or replace function public.v81_cap(p_pend numeric, p_req numeric, p_item uuid, p_stage text, p_visit int) returns numeric
language sql stable as $$
  select least(p_pend, p_req - public.v81_cum(p_item, p_stage, p_visit))
$$;
drop function if exists public.v81_ho_cap(public.handover, numeric);
-- Bước nhận (stage, visit) của chi tiết còn nhận được (lũy kế < SL/ĐH). Lần 1 đọc ngay từ item_sum (stc của lần đầu đi qua
-- công đoạn); lần ≥ 2 hoặc công đoạn không còn trong trình tự thì tra item_stage_summary. Tương đương cap > 0 khi pend > 0.
create or replace function public.v81_open(p_stg text[], p_sk int2[], p_stc numeric[], p_req numeric, p_item uuid, p_stage text, p_visit int)
returns boolean language sql stable as $$
  select case when p_visit = 1 and array_position(p_stg, p_stage) is not null
              then p_stc[array_position(p_sk, array_position(p_stg, p_stage)::int2)] < p_req
              else public.v81_cum(p_item, p_stage, p_visit) < p_req end
$$;
-- ---------------------------------------------------------------------------
-- 5. Chung + Nhập tiến độ (chuyển giao)
-- ---------------------------------------------------------------------------
create or replace function public.ho_counts() returns jsonb
language plpgsql stable security definer set search_path = public set jit = off as $$
declare adm boolean; sc text[];
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  adm := public.is_admin(); sc := coalesce(public.my_stages(), '{}');
  return jsonb_build_object(
    'in', (select count(*) from public.handover h cross join lateral (select y.stg, y.sk, y.stc, y.req, y.srch from public.item_sum y where y.item_id = h.item_id) x
            where h.pend > 0 and (adm or h.to_stage = any(sc)) and public.v81_open(x.stg, x.sk, x.stc, x.req, h.item_id, h.to_stage, h.to_visit)),
    'rcv', (select count(*) from public.handover h cross join lateral (select y.stg, y.sk, y.stc, y.req, y.srch from public.item_sum y where y.item_id = h.item_id) x
             where h.rcv_qty > 0 and (adm or h.to_stage = any(sc)) and public.v81_open(x.stg, x.sk, x.stc, x.req, h.item_id, h.to_stage, h.to_visit)),
    'ret', (select count(*) from public.handover h
             where h.ret_seen = false and (adm or h.from_stage = any(sc)) and exists (select 1 from public.items i where i.id = h.item_id)));
end $$;

-- app_boot (v8) + khóa mới: me.stage, me.direct_stages, me.perms, settings, ho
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
    'me', jsonb_build_object('id', p.id, 'full_name', p.full_name, 'email', p.email, 'role', p.role, 'stages', to_jsonb(sc),
                             'stage', p.stage, 'direct_stages', to_jsonb(coalesce(p.stages, '{}')), 'perms', p.perms),
    'stages', coalesce((select jsonb_agg(jsonb_build_object('name', s.name, 'seq', s.seq) order by s.seq, s.name) from public.stages s), '[]'::jsonb),
    'slogan', coalesce((select a.value ->> 'text' from public.app_settings a where a.key = 'slogan'), ''),
    'now', now(),
    'ver', v,
    'reminders', jsonb_build_object('stale_lsx', stale),
    'settings', jsonb_build_object(
                   'stage_groups', (select a.value from public.app_settings a where a.key = 'stage_groups'),
                   'units', (select a.value from public.app_settings a where a.key = 'units'),
                   'label', (select a.value from public.app_settings a where a.key = 'label'),
                   'bbgh', (select a.value from public.app_settings a where a.key = 'bbgh')),
    'ho', public.ho_counts());
end $$;

-- Danh sách chuyển giao: 'in' chờ xác nhận (theo lô), 'rcv' đã nhận chưa báo, 'ret' bị trả lại chưa xem
create or replace function public.ho_list(p_view text, p_q text default null, p_stage text default null, p_after text default null, p_limit int default 20)
returns jsonb language plpgsql stable security definer set search_path = public set jit = off as $$
declare adm boolean; sc text[]; pat text; lim int; cur jsonb; ct timestamptz; cb uuid; cid bigint; vstg text; res jsonb; tot int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_view is null or p_view not in ('in', 'rcv', 'ret') then
    raise exception 'Tham số không hợp lệ: p_view (chỉ nhận in, rcv, ret)';
  end if;
  adm := public.is_admin(); sc := coalesce(public.my_stages(), '{}');
  pat := public.v81_pat(p_q);
  vstg := nullif(public.v8_trim(p_stage), '');
  cur := public.v81_cur(p_after);
  begin
    ct := (cur ->> 't')::timestamptz; cb := (cur ->> 'b')::uuid; cid := (cur ->> 'id')::bigint;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)';
  end;

  if p_view = 'in' then
    lim := least(greatest(coalesce(p_limit, 20), 1), 100);
    -- bước 1: chỉ khóa (id, lô, thời điểm) của các dòng còn nhận được; bước 2: dựng JSON cho các lô thuộc trang
    with r as materialized (
      select h.id, h.batch_id, h.created_at
        from public.handover h cross join lateral (select y.stg, y.sk, y.stc, y.req, y.srch from public.item_sum y where y.item_id = h.item_id) x
       where h.pend > 0 and (adm or h.to_stage = any(sc)) and (vstg is null or h.to_stage = vstg)
         and (pat is null or x.srch like pat)
         and public.v81_open(x.stg, x.sk, x.stc, x.req, h.item_id, h.to_stage, h.to_visit)
    ), b as (
      select batch_id, max(created_at) as t from r group by batch_id
    ), bp as (
      select * from b where ct is null or (t, batch_id) < (ct, cb) order by t desc, batch_id desc limit lim + 1
    ), bn as materialized (select bp.*, row_number() over (order by t desc, batch_id desc) as rn from bp
    ), rr as materialized (
      select h.id, h.batch_id, h.from_stage, h.from_visit, h.to_stage, h.to_visit, h.qty, h.pend, h.created_by,
             public.v81_ct1(i) as item, i.steps, public.v81_cap(h.pend, i.qty_required, h.item_id, h.to_stage, h.to_visit) as cap
        from r join bn on bn.batch_id = r.batch_id and bn.rn <= lim
        join public.handover h on h.id = r.id join public.items i on i.id = h.item_id
    )
    select jsonb_build_object(
      'batches', coalesce((select jsonb_agg(jsonb_build_object(
          'batch_id', bn.batch_id, 'created_at', bn.t,
          'from_stage', (select min(rr.from_stage) from rr where rr.batch_id = bn.batch_id),
          'to_stage', (select min(rr.to_stage) from rr where rr.batch_id = bn.batch_id),
          'created_by', (select min(rr.created_by::text) from rr where rr.batch_id = bn.batch_id),
          'created_by_name', public.v81_uname((select min(rr.created_by::text) from rr where rr.batch_id = bn.batch_id)::uuid),
          'n', (select count(*) from rr where rr.batch_id = bn.batch_id),
          'qty_pend', (select sum(rr.pend) from rr where rr.batch_id = bn.batch_id),
          'rows', (select jsonb_agg(jsonb_build_object('id', rr.id, 'item', rr.item, 'from_stage', rr.from_stage, 'from_visit', rr.from_visit,
                     'to_stage', rr.to_stage, 'to_visit', rr.to_visit, 'qty', rr.qty, 'pend', rr.pend, 'cap', rr.cap,
                     'next', public.v81_next(rr.steps, rr.to_stage, rr.to_visit)) order by rr.item ->> 'lsx', rr.id)
                     from rr where rr.batch_id = bn.batch_id)) order by bn.rn)
          from bn where bn.rn <= lim), '[]'::jsonb),
      'next', (select jsonb_build_object('t', bn.t, 'b', bn.batch_id)::text from bn where bn.rn = lim and exists (select 1 from bn x where x.rn > lim)),
      'stages', coalesce((select jsonb_agg(distinct h.to_stage) from public.handover h where h.pend > 0 and (adm or h.to_stage = any(sc))), '[]'::jsonb),
      'total_rows', case when ct is null then (select count(*) from r) end)
    into res;
    return res;
  end if;

  lim := least(greatest(coalesce(p_limit, 50), 1), 500);
  if p_view = 'rcv' then
    with r as materialized (
      select h.id, coalesce(h.last_at, h.created_at) as t
        from public.handover h cross join lateral (select y.stg, y.sk, y.stc, y.req, y.srch from public.item_sum y where y.item_id = h.item_id) x
       where h.rcv_qty > 0 and (adm or h.to_stage = any(sc)) and (vstg is null or h.to_stage = vstg)
         and (pat is null or x.srch like pat)
         and public.v81_open(x.stg, x.sk, x.stc, x.req, h.item_id, h.to_stage, h.to_visit)
    ), pg as (
      select * from r where ct is null or (t, id) < (ct, cid) order by t desc, id desc limit lim + 1
    ), pn as materialized (
      select pg.t, h.id, public.v81_ct1(i) as item, h.from_stage, h.to_stage, h.to_visit, h.rcv_qty, h.bb_qty, h.last_at, i.steps,
             least(h.rcv_qty, i.qty_required - public.v81_cum(h.item_id, h.to_stage, h.to_visit)) as cap,
             row_number() over (order by pg.t desc, pg.id desc) as rn
        from pg join public.handover h on h.id = pg.id join public.items i on i.id = h.item_id
    )
    select jsonb_build_object(
      'rows', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'item', item, 'from_stage', from_stage, 'to_stage', to_stage,
                 'to_visit', to_visit, 'rcv_qty', rcv_qty, 'bb_qty', bb_qty, 'cap', cap, 'last_at', last_at,
                 'next', public.v81_next(steps, to_stage, to_visit)) order by rn) from pn where rn <= lim), '[]'::jsonb),
      'next', (select jsonb_build_object('t', t, 'id', id)::text from pn where rn = lim and exists (select 1 from pn x where x.rn > lim)),
      'stages', coalesce((select jsonb_agg(distinct h.to_stage) from public.handover h where h.rcv_qty > 0 and (adm or h.to_stage = any(sc))), '[]'::jsonb),
      'total', case when ct is null then (select count(*) from r) end)
    into res;
    return res;
  end if;

  -- ret
  with r as materialized (
    select h.id, coalesce(h.last_at, h.created_at) as t, public.v81_ct1(i) as item, h.from_stage, h.to_stage, h.ret_qty,
           h.last_note, h.last_at, h.last_by
      from public.handover h join public.items i on i.id = h.item_id
     where h.ret_seen = false and (adm or h.from_stage = any(sc)) and (vstg is null or h.from_stage = vstg)
       and (pat is null or public.v8_norm(concat_ws(E'\n', i.lsx, i.part_code, i.part_name, i.po)) like pat)
  ), pg as (
    select * from r where ct is null or (t, id) < (ct, cid) order by t desc, id desc limit lim + 1
  ), pn as (select pg.*, row_number() over (order by t desc, id desc) as rn from pg)
  select jsonb_build_object(
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'item', item, 'from_stage', from_stage, 'to_stage', to_stage,
               'ret_qty', ret_qty, 'last_note', last_note, 'last_at', last_at, 'last_by_name', public.v81_uname(last_by)) order by rn)
               from pn where rn <= lim), '[]'::jsonb),
    'next', (select jsonb_build_object('t', t, 'id', id)::text from pn where rn = lim and exists (select 1 from pn x where x.rn > lim)),
    'stages', coalesce((select jsonb_agg(distinct h.from_stage) from public.handover h where h.ret_seen = false and (adm or h.from_stage = any(sc))), '[]'::jsonb),
    'total', case when ct is null then (select count(*) from r) end)
  into res;
  return res;
end $$;

-- Hoàn tác một dòng tiến độ vừa báo (của chính mình, trong 10 phút), kèm lô chuyển giao sinh từ dòng đó
create or replace function public.undo_scan(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public set jit = off as $$
declare p public.progress;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into p from public.progress where id = p_id for update;
  if not found then raise exception 'Không tìm thấy dòng tiến độ (có thể đã hoàn tác)'; end if;
  if p.user_id is distinct from auth.uid() or p.created_at <= now() - interval '10 minutes' then
    raise exception 'Chỉ hoàn tác được dòng do chính bạn báo trong 10 phút';
  end if;
  perform 1 from public.handover where from_pid = p_id for update;
  if exists (select 1 from public.handover where from_pid = p_id and (conf_qty > 0 or ret_qty > 0 or rcv_qty > 0 or bb_qty > 0)) then
    raise exception 'Dòng này đã được công đoạn kế tiếp xử lý, không hoàn tác được';
  end if;
  delete from public.handover where from_pid = p_id;
  delete from public.progress where id = p_id;
  return jsonb_build_object('ok', true, 'item_id', p.item_id, 'stage', p.stage, 'visit', p.visit, 'qty', p.qty);
end $$;

-- ---------------------------------------------------------------------------
-- 6. Scan kiểm tra
-- ---------------------------------------------------------------------------
create or replace function public.check_scan(p_code text) returns jsonb
language plpgsql stable security definer set search_path = public set jit = off as $$
declare iid uuid; e text; it public.items; raw text; f text[]; rp text[]; bars int; stale jsonb; nm text[] := array['LSX','Mục','Mã CT','Tên chi tiết','SL/ĐH'];
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select r.iid, r.err into iid, e from public.v81_resolve(p_code) r;
  if e is not null then return jsonb_build_object('ok', false, 'err', e); end if;
  select * into it from public.items where id = iid;
  f := array[public.v81_qf(it.lsx), public.v81_qf(it.item_no), public.v81_qf(it.part_code), public.v81_qf(it.part_name),
             trim_scale(it.qty_required)::text];
  raw := translate(public.v8_trim(regexp_replace(coalesce(p_code, ''), '[\x01-\x1f]', '', 'g')), '｜│¦ǀ', '||||');
  if position('|' in raw) > 0 then
    select array_agg(public.v8_trim(x) order by o) into rp from unnest(string_to_array(raw, '|')) with ordinality u(x, o);
    bars := cardinality(rp) - 1;
    if bars = 4 then
      select coalesce(jsonb_agg(nm[k] order by k), '[]'::jsonb) into stale
        from generate_series(1, 5) k
       where case when k <> 4 then lower(rp[k]) <> lower(f[k])
                  else public.v8_norm(regexp_replace(rp[k], '\s+', ' ', 'g')) <> public.v8_norm(regexp_replace(f[k], '\s+', ' ', 'g')) end;
    end if;
  end if;
  return jsonb_build_object('ok', true, 'item', public.v81_ct(it), 'steps', public.v81_steps(it, null, public.v8_today()),
    'qr', jsonb_build_object('text', array_to_string(f, ' | '), 'fields', to_jsonb(f), 'bars', bars, 'stale', stale));
end $$;

-- ---------------------------------------------------------------------------
-- 7. Báo cáo tiến độ
-- ---------------------------------------------------------------------------
-- Đọc bộ lọc, trả phạm vi (dùng chung rep_page / rep_totals)
create or replace function public.v81_rep_ctx(p_f jsonb, out adm boolean, out sc text[], out s text[], out sgs boolean, out allv boolean,
  out fll boolean, out pat text, out st text, out rls text, out dl text, out lsx text, out undone boolean, out cols jsonb)
language plpgsql stable security definer set search_path = public as $$
declare want text[]; nall int;
begin
  if p_f is null then p_f := '{}'::jsonb; end if;
  if jsonb_typeof(p_f) <> 'object' then raise exception 'Tham số không hợp lệ: p_f (cần đối tượng bộ lọc)'; end if;
  adm := public.is_admin();
  sc := case when adm then (select coalesce(array_agg(name order by seq, name), '{}') from public.stages)
             else (select coalesce(array_agg(g.name order by g.seq, g.name), '{}') from public.stages g where g.name = any(coalesce(public.my_stages(), '{}'))) end;
  if jsonb_typeof(p_f -> 'stages') = 'array' then
    want := array(select jsonb_array_elements_text(p_f -> 'stages'));
  end if;
  s := array(select x from unnest(sc) x where want is null or cardinality(want) = 0 or x = any(want));
  sgs := want is not null and cardinality(want) > 0 and cardinality(s) > 0;
  if cardinality(s) = 0 then s := sc; sgs := false; end if;
  allv := adm and not sgs;
  select count(*) into nall from public.stages;
  fll := cardinality(s) >= nall;
  pat := public.v81_pat(p_f ->> 'q');
  st := nullif(p_f ->> 'st', '');
  if st is not null and st not in ('todo', 'doing', 'late', 'done') then raise exception 'Tham số không hợp lệ: st = % (chỉ nhận todo, doing, late, done)', st; end if;
  rls := nullif(p_f ->> 'lsx_status', '');
  if rls is not null and rls not in ('todo', 'doing', 'late', 'done', 'ship', 'cfm') then
    raise exception 'Tham số không hợp lệ: lsx_status = % (chỉ nhận done, doing, late, todo, ship, cfm)', rls;
  end if;
  dl := nullif(p_f ->> 'dl', '');
  if dl is not null and dl not in ('dl', 'wip', 'nw') then raise exception 'Tham số không hợp lệ: dl = % (chỉ nhận dl, wip, nw)', dl; end if;
  lsx := nullif(public.v8_trim(p_f ->> 'lsx'), '');
  undone := coalesce((p_f ->> 'undone')::boolean, false) and lsx is not null;
  cols := case when jsonb_typeof(p_f -> 'cols') = 'object' then p_f -> 'cols' end;
end $$;
revoke all on function public.v81_rep_ctx(jsonb) from public, anon, authenticated;

-- Tập LSX theo tag / trạng thái giao hàng (chỉ tính khi bộ lọc cần). Trả null = không lọc theo LSX.
create or replace function public.v81_rep_lsx(p_f jsonb, td date) returns text[]
language plpgsql stable security definer set search_path = public set jit = off as $$
declare c record; a text[]; b text[];
begin
  select * into c from public.v81_rep_ctx(p_f);
  if c.rls is null and c.dl is null then return null; end if;
  if c.rls in ('todo', 'doing', 'late', 'done') then
    select array_agg(s.lsx) into a from public.lsx_summary s
     where (c.adm or s.per_stage ?| c.sc) and public.v81_lsx_st(s, c.s, c.fll, td) = c.rls;
    a := coalesce(a, '{}');
  elsif c.rls = 'ship' then
    select array_agg(distinct x.lsx) into a
      from public.handover h join public.items i on i.id = h.item_id join public.item_sum x on x.item_id = h.item_id
     where h.pend > 0 and public.v81_open(x.stg, x.sk, x.stc, x.req, h.item_id, h.to_stage, h.to_visit)
       and (c.adm or x.stg && c.sc) and (c.allv or x.stg && c.s) and (c.pat is null or x.srch like c.pat)
       and (c.lsx is null or x.lsx = c.lsx) and (c.st is null or public.v81_has_st(x, c.s, c.fll, c.st, td));
    a := coalesce(a, '{}');
  end if;
  if c.rls = 'cfm' or c.dl is not null then
    with pend as materialized (select distinct h.item_id from public.handover h where h.pend > 0),
    g as (
      select x.lsx, bool_and(x.last_full) as alf, bool_or(x.started) as ast, bool_or(p.item_id is not null) as apd
        from public.item_sum x left join pend p on p.item_id = x.item_id
       where (c.adm or x.stg && c.sc) and (c.lsx is null or x.lsx = c.lsx)
         and (a is null or x.lsx = any(a))
       group by x.lsx)
    select array_agg(g.lsx) into b from g
     where (c.rls is distinct from 'cfm' or (g.alf and g.apd))
       and (c.dl is null or (case when g.alf and not g.apd then 'dl' when g.ast then 'wip' else 'nw' end) = c.dl);
    a := coalesce(b, '{}');
  end if;
  return a;
end $$;
revoke all on function public.v81_rep_lsx(jsonb, date) from public, anon, authenticated;

create or replace function public.rep_page(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 50)
returns jsonb language plpgsql stable security definer set search_path = public set jit = off as $$
declare c record; td date := public.v8_today(); lim int; cur jsonb; ck text; cid uuid; cand text[]; ids uuid[]; ks text[]; nxt text; res jsonb;
begin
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
             and (c.pat is null or x.srch like c.pat)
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
               'wait', s.wait, 'nx', s.nx) order by s.k), '[]'::jsonb) as steps,
             case when count(*) > 0 then round(100 * sum(least(s.cum, i.qty_required)) / (i.qty_required * count(*)))::int else 0 end as pct
        from (select x.stage, x.visit, x.k,
                     coalesce(z.qty, 0) as cum,
                     coalesce(case when i.due_dates ? x.stage then public.v8_date(i.due_dates ->> x.stage) end, i.delivery_date) as due,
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
                from (select v.*, lead(v.stage) over (order by v.k) as ns, lead(v.visit) over (order by v.k) as nv
                        from public.v8_steps(i.steps) v) x
                left join lateral (select y.qty from public.item_stage_summary y
                                    where y.item_id = i.id and y.stage = x.stage and y.visit = x.visit) z on true
               where x.stage = any(c.s)) s
    ) p;
  return jsonb_build_object('rows', res, 'next', nxt);
end $$;

create or replace function public.rep_totals(p_f jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security definer set search_path = public set jit = off as $$
declare c record; td date := public.v8_today(); res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into c from public.v81_rep_ctx(p_f);
  if not c.adm and cardinality(c.sc) = 0 then
    return jsonb_build_object('tags', jsonb_build_object('done', 0, 'doing', 0, 'late', 0, 'todo', 0, 'ship', 0, 'cfm', 0),
      'dl', jsonb_build_object('dl', 0, 'wip', 0, 'nw', 0),
      'kpi', jsonb_build_object('items', 0, 'items_all', 0, 'pct', 0, 'doing', 0, 'done', 0, 'late_steps', 0), 'cols_used', '[]'::jsonb);
  end if;
  with pend as materialized (         -- chi tiết còn dòng chuyển giao chờ; ship = còn nhận được (cap > 0)
    select h.item_id, bool_or(public.v81_open(x.stg, x.sk, x.stc, x.req, h.item_id, h.to_stage, h.to_visit)) as ship
      from public.handover h cross join lateral (select y.stg, y.sk, y.stc, y.req, y.srch from public.item_sum y where y.item_id = h.item_id) x where h.pend > 0 group by h.item_id
  ), v as materialized (              -- MỘT lượt qua các chi tiết nhìn thấy (visItems): cột hẹp + cờ lọc + số liệu KPI
    select x.item_id, x.lsx, x.stg, x.last_full, x.started,
           (c.allv or x.stg && c.s) and (c.pat is null or x.srch like c.pat) and (c.lsx is null or x.lsx = c.lsx)
             and (c.st is null or public.v81_has_st(x, c.s, c.fll, c.st, td)) as inb,
           (not c.undone or public.v81_undone(x, c.s, c.fll)) and (c.cols is null or public.v81_cols_ok(x, c.cols, td)) as ok2,
           case when c.fll then x.q else coalesce(a.sq, 0) end as sq,
           case when c.fll then x.r else x.req * coalesce(a.n, 0) end as sr,
           coalesce(b.nl, 0) as nl,
           case when c.fll then x.done else coalesce(b.n > 0 and b.nd = 0, false) end as dn,
           case when c.fll then x.started else coalesce(b.sd, false) end as sd
      from public.item_sum x
      -- chỉ khi xem một phần công đoạn (c.fll = false; điều kiện hằng -> bỏ qua hẳn khi xem đủ): theo bước / theo công đoạn trong S
      left join lateral (select sum(least(u.c, x.req)) as sq, count(*) as n from unnest(x.sk, x.stc) u(s, c)
                          where not c.fll and x.stg[u.s] = any(c.s)) a on true
      -- theo công đoạn: xem một phần -> mọi chi tiết (công đoạn trong S); xem đủ -> chỉ chi tiết có công đoạn trễ (đếm bước trễ)
      left join lateral (select count(*) as n, count(*) filter (where (u.e / 1024) % 1024 < u.e % 1024) as nd,
                                sum(u.e % 1024 - (u.e / 1024) % 1024) filter (where public.v81_pst(u.e, u.d, td) = 'late') as nl,
                                bool_or(u.e >= 1048576) as sd
                           from unnest(x.stg, x.pn, x.pu) u(s, e, d)
                          where (not c.fll or x.due_open < td) and (c.fll or u.s = any(c.s))) b on true
     where c.adm or x.stg && c.sc
  ), g as materialized (              -- theo LSX: có chi tiết khớp (base), đang giao, cờ giao hàng trên mọi chi tiết nhìn thấy
    select v.lsx, bool_or(v.inb and coalesce(p.ship, false)) as ship, bool_and(v.last_full) as alf, bool_or(v.started) as ast,
           bool_or(p.item_id is not null) as apd
      from v left join pend p on p.item_id = v.item_id
     group by v.lsx having bool_or(v.inb)
  ), lx as materialized (
    select g.lsx, g.ship, public.v81_lsx_st(s, c.s, c.fll, td) as st, g.alf and g.apd as cfm,
           case when g.alf and not g.apd then 'dl' when g.ast then 'wip' else 'nw' end as dlv
      from g left join public.lsx_summary s on s.lsx = g.lsx
  ), rows0 as materialized (
    select v.* from v join lx on lx.lsx = v.lsx
     where v.inb
       and (c.rls is null or (case c.rls when 'ship' then lx.ship when 'cfm' then lx.cfm else lx.st = c.rls end))
       and (c.dl is null or lx.dlv = c.dl)
  )
  select jsonb_build_object(
    'tags', (select jsonb_build_object('done', count(*) filter (where st = 'done'), 'doing', count(*) filter (where st = 'doing'),
                     'late', count(*) filter (where st = 'late'), 'todo', count(*) filter (where st = 'todo'),
                     'ship', count(*) filter (where ship), 'cfm', count(*) filter (where cfm)) from lx),
    'dl', (select jsonb_build_object('dl', count(*) filter (where dlv = 'dl'), 'wip', count(*) filter (where dlv = 'wip'),
                   'nw', count(*) filter (where dlv = 'nw')) from lx),
    'kpi', (select jsonb_build_object('items', count(*), 'items_all', (select count(*) from v),
                   'pct', coalesce(round(100 * sum(sq) / nullif(sum(sr), 0))::int, 0),
                   'doing', count(*) filter (where not dn and sd), 'done', count(*) filter (where dn),
                   'late_steps', coalesce(sum(nl), 0)) from rows0 where ok2),
    'cols_used', coalesce((select jsonb_agg(s order by o) from unnest(c.s) with ordinality u(s, o)
                            where exists (select 1 from rows0 w where s = any(w.stg))), '[]'::jsonb))
  into res;
  return res;
end $$;

-- ---------------------------------------------------------------------------
-- 8. Báo cáo đồng bộ (một LSX)
-- ---------------------------------------------------------------------------
create or replace function public.syn_lsx(p_lsx text, p_stage text default null, p_after text default null, p_limit int default 200)
returns jsonb language plpgsql stable security definer set search_path = public set jit = off as $$
declare adm boolean; sc text[]; s text[]; td date := public.v8_today(); lim int; cur jsonb; ck text; cid uuid; res jsonb; l text;
begin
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
  if not exists (select 1 from public.items where lsx = l) then raise exception 'Không tìm thấy LSX %', l; end if;

  with alli as materialized (
    select i.* from public.items i join public.item_sum x on x.item_id = i.id
     where i.lsx = l and (adm or x.stg && sc)
  ), st as materialized (
    select i.id, i.part_code, i.part_name, i.qty_required as req, greatest(i.qty_per_product, 1) as sp, v.stage, v.visit,
           coalesce(z.qty, 0) as cum,
           coalesce(case when i.due_dates ? v.stage then public.v8_date(i.due_dates ->> v.stage) end, i.delivery_date) as due
      from alli i cross join lateral public.v8_steps(i.steps) v
      left join lateral (select y.qty from public.item_stage_summary y where y.item_id = i.id and y.stage = v.stage and y.visit = v.visit) z on true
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
end $$;

-- ---------------------------------------------------------------------------
-- 9. Lịch sử: chi tiết một LSX + xuất Excel theo trang
-- ---------------------------------------------------------------------------
-- Chi tiết trong payload có đi qua công đoạn s không (payAp(it, s, strict=true) của app)
create or replace function public.v81_pay_ap(it jsonb, s text) returns boolean
language sql immutable parallel safe as $$
  select case when jsonb_typeof(it -> 'steps') = 'array' and jsonb_array_length(it -> 'steps') > 0 then (it -> 'steps') ? s
              when jsonb_typeof(it -> 'due_dates') = 'object' and (it -> 'due_dates') <> '{}'::jsonb then (it -> 'due_dates') ? s
              else coalesce((it -> 'cum' ->> s)::numeric, 0) > 0 end
$$;

create or replace function public.his_detail(p_id uuid, p_after int default null, p_limit int default 500)
returns jsonb language plpgsql stable security definer set search_path = public set jit = off as $$
declare adm boolean; ca text[]; h public.lsx_history; lim int; res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into h from public.lsx_history where id = p_id;
  if not found then raise exception 'Không tìm thấy LSX trong Lịch sử (có thể đã bị xóa)'; end if;
  adm := public.is_admin();
  ca := case when adm then (select coalesce(array_agg(name order by seq, name), '{}') from public.stages)
             else (select coalesce(array_agg(g.name order by g.seq, g.name), '{}') from public.stages g where g.name = any(coalesce(public.my_stages(), '{}'))) end;
  lim := least(greatest(coalesce(p_limit, 500), 1), 5000);
  with p as materialized (
    select e.value as it, e.o
      from jsonb_array_elements(case when jsonb_typeof(h.payload) = 'array' then h.payload else '[]'::jsonb end) with ordinality e(value, o)
     where adm or exists (select 1 from unnest(ca) s where public.v81_pay_ap(e.value, s))
  ), used as (
    select array_agg(s order by o) as u from unnest(ca) with ordinality x(s, o)
     where exists (select 1 from p where public.v81_pay_ap(p.it, x.s) or coalesce((p.it -> 'cum' ->> x.s)::numeric, 0) > 0)
  ), pg as (
    select * from p where p_after is null or p.o > p_after order by p.o limit lim + 1
  ), pn as (select pg.*, row_number() over (order by o) as n from pg)
  select jsonb_build_object('id', h.id, 'lsx', h.lsx, 'started_at', h.started_at, 'completed_at', h.completed_at,
    'total_items', h.total_items, 'total_qty', h.total_qty, 'cols_all', to_jsonb(ca),
    'cols_used', coalesce(to_jsonb((select u from used)), '[]'::jsonb), 'n', (select count(*) from p),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('po', it ->> 'po', 'item_no', it ->> 'item_no', 'part_code', it ->> 'part_code',
               'part_name', it ->> 'part_name', 'qty', (it ->> 'qty')::numeric,
               'cells', coalesce((select jsonb_object_agg(s, jsonb_build_object('cum', coalesce((it -> 'cum' ->> s)::numeric, 0),
                                   'done', coalesce((it -> 'cum' ->> s)::numeric, 0) >= coalesce((it ->> 'qty')::numeric, 0)))
                                   from unnest(ca) s where public.v81_pay_ap(it, s)), '{}'::jsonb)) order by o)
               from pn where n <= lim), '[]'::jsonb),
    'next', (select o from pn where n = lim and exists (select 1 from pn x where x.n > lim)))
  into res;
  return res;
end $$;

create or replace function public.his_export(p_q text default null, p_after text default null, p_limit int default 2000)
returns jsonb language plpgsql stable security definer set search_path = public set jit = off as $$
declare adm boolean; ca text[]; pat text; lim int; cur jsonb; ct timestamptz; cid uuid; res jsonb; q text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  adm := public.is_admin();
  ca := case when adm then (select coalesce(array_agg(name order by seq, name), '{}') from public.stages)
             else (select coalesce(array_agg(g.name order by g.seq, g.name), '{}') from public.stages g where g.name = any(coalesce(public.my_stages(), '{}'))) end;
  q := nullif(public.v8_trim(p_q), '');
  pat := case when q is not null then '%' || replace(replace(replace(q, '\', '\\'), '%', '\%'), '_', '\_') || '%' end;   -- như his_page
  lim := least(greatest(coalesce(p_limit, 2000), 1), 10000);
  cur := public.v81_cur(p_after);
  begin ct := (cur ->> 't')::timestamptz; cid := (cur ->> 'id')::uuid;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;

  with hs as (                            -- lấy LSX theo thứ tự cho tới khi đủ p_limit chi tiết (trọn LSX)
    select h.id, h.lsx, h.completed_at, h.total_items,
           sum(h.total_items) over (order by h.completed_at desc, h.id) - h.total_items as before
      from public.lsx_history h
     where (pat is null or h.lsx ilike pat)
       and (ct is null or h.completed_at < ct or (h.completed_at = ct and h.id > cid))
     order by h.completed_at desc, h.id
     limit 1000
  ), pk as (select * from hs where before < lim or before = 0
  ), more as (select exists (select 1 from hs where not (before < lim or before = 0)) as m)
  select jsonb_build_object(
    'rows', coalesce((select jsonb_agg(jsonb_build_object('lsx', h.lsx, 'completed_at', h.completed_at, 'po', e.value ->> 'po',
               'item_no', e.value ->> 'item_no', 'part_code', e.value ->> 'part_code', 'part_name', e.value ->> 'part_name',
               'qty', (e.value ->> 'qty')::numeric,
               'cum', coalesce((select jsonb_object_agg(s, coalesce((e.value -> 'cum' ->> s)::numeric, 0)) from unnest(ca) s
                                 where public.v81_pay_ap(e.value, s)), '{}'::jsonb))
               order by pk.completed_at desc, pk.id, e.o)
               from pk join public.lsx_history h on h.id = pk.id
               cross join lateral jsonb_array_elements(case when jsonb_typeof(h.payload) = 'array' then h.payload else '[]'::jsonb end) with ordinality e(value, o)
              where adm or exists (select 1 from unnest(ca) s where public.v81_pay_ap(e.value, s))), '[]'::jsonb),
    'next', case when (select m from more) or (select count(*) from hs) = 1000 then
              (select jsonb_build_object('t', completed_at, 'id', id)::text from pk order by completed_at, id desc limit 1) end)
  into res;
  return res;
end $$;

-- ---------------------------------------------------------------------------
-- 10. Tạo BBGH: dòng đã xác nhận tới Kho / Giao hàng còn lập được BBGH (theo lô)
-- ---------------------------------------------------------------------------
create or replace function public.bb_list(p_q text default null, p_after text default null, p_limit int default 20)
returns jsonb language plpgsql stable security definer set search_path = public set jit = off as $$
declare adm boolean; sc text[]; pat text; lim int; cur jsonb; ct timestamptz; cb uuid; res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  adm := public.is_admin(); sc := coalesce(public.my_stages(), '{}');
  pat := public.v81_pat(p_q);
  lim := least(greatest(coalesce(p_limit, 20), 1), 100);
  cur := public.v81_cur(p_after);
  begin ct := (cur ->> 't')::timestamptz; cb := (cur ->> 'b')::uuid;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;
  -- av = bb_avail(id) tính theo tập: phần công đoạn liền sau đã nhận trừ dần từ lô cũ nhất
  with k as materialized (
    select h.id, h.batch_id, h.item_id, h.from_stage, h.to_stage, h.to_visit, h.created_at, h.created_by, h.conf_qty + h.rcv_qty as conf,
           h.bb_qty, h.bbable,
           coalesce(sum(h.bbable) over (partition by h.item_id, h.to_stage, h.to_visit order by h.created_at, h.id
                                        rows between unbounded preceding and 1 preceding), 0) as before
      from public.handover h
     where h.bbable > 0 and public.v81_is_kho(h.to_stage) and (adm or h.to_stage = any(sc))
  ), r as materialized (
    select k.id, k.batch_id, k.from_stage, k.to_stage, k.created_at, k.created_by, k.conf, k.bb_qty, k.bbable,
           public.v81_ct1(i) || jsonb_build_object('receiver', i.receiver) as item,
           k.bbable - least(k.bbable, greatest(0, coalesce(d.down, 0) - k.before)) as av
      from k join public.items i on i.id = k.item_id
      left join lateral (select sum(x.conf_qty + x.rcv_qty) as down from public.handover x
                          where x.item_id = k.item_id and x.from_stage = k.to_stage and x.from_visit = k.to_visit) d on true
     where pat is null or public.v8_norm(concat_ws(E'\n', i.lsx, i.po, i.part_code, i.part_name, i.receiver)) like pat
  ), r2 as materialized (select * from r where av > 0
  ), b as (select batch_id, max(created_at) as t from r2 group by batch_id
  ), bp as (select * from b where ct is null or (t, batch_id) < (ct, cb) order by t desc, batch_id desc limit lim + 1
  ), bn as (select bp.*, row_number() over (order by t desc, batch_id desc) as rn from bp)
  select jsonb_build_object(
    'batches', coalesce((select jsonb_agg(jsonb_build_object('batch_id', bn.batch_id, 'created_at', bn.t,
        'from_stage', (select min(from_stage) from r2 where r2.batch_id = bn.batch_id),
        'to_stage', (select min(to_stage) from r2 where r2.batch_id = bn.batch_id),
        'created_by_name', public.v81_uname((select min(created_by::text) from r2 where r2.batch_id = bn.batch_id)::uuid),
        'n', (select count(*) from r2 where r2.batch_id = bn.batch_id),
        'qty_av', (select sum(av) from r2 where r2.batch_id = bn.batch_id),
        'rows', (select jsonb_agg(jsonb_build_object('id', id, 'item', item, 'conf', conf, 'bb_qty', bb_qty, 'down', bbable - av, 'av', av)
                   order by item ->> 'lsx', id) from r2 where r2.batch_id = bn.batch_id)) order by bn.rn)
        from bn where bn.rn <= lim), '[]'::jsonb),
    'next', (select jsonb_build_object('t', t, 'b', batch_id)::text from bn where rn = lim and exists (select 1 from bn x where x.rn > lim)),
    'total_rows', case when ct is null then (select count(*) from r2) end)
  into res;
  return res;
end $$;

-- ---------------------------------------------------------------------------
-- 11. Lệnh & In QR
-- ---------------------------------------------------------------------------
create or replace function public.v81_data_ctx(p_f jsonb, out adm boolean, out sc text[], out pats text[], out sg text, out sn int,
  out st text, out dl text)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_f is null then p_f := '{}'::jsonb; end if;
  if jsonb_typeof(p_f) <> 'object' then raise exception 'Tham số không hợp lệ: p_f (cần đối tượng bộ lọc)'; end if;
  adm := public.is_admin();
  sc := case when adm then (select coalesce(array_agg(name order by seq, name), '{}') from public.stages)
             else (select coalesce(array_agg(g.name order by g.seq, g.name), '{}') from public.stages g where g.name = any(coalesce(public.my_stages(), '{}'))) end;
  pats := array(select public.v81_pat(t) from regexp_split_to_table(coalesce(p_f ->> 'q', ''), '[,;\n]+') t where public.v8_trim(t) <> '');
  if cardinality(pats) = 0 then pats := null; end if;
  sg := nullif(public.v8_trim(p_f ->> 'stage'), '');
  begin sn := nullif(p_f ->> 'step_no', '')::int;
  exception when others then raise exception 'Tham số không hợp lệ: step_no (cần số bước từ 1)'; end;
  if sn is not null and sn < 1 then raise exception 'Tham số không hợp lệ: step_no (cần số bước từ 1)'; end if;
  st := nullif(p_f ->> 'st', '');
  if st is not null and st not in ('todo', 'doing', 'late', 'done') then raise exception 'Tham số không hợp lệ: st = % (chỉ nhận todo, doing, late, done)', st; end if;
  dl := nullif(p_f ->> 'dl', '');
  if dl is not null and dl not in ('dl', 'wip', 'nw') then raise exception 'Tham số không hợp lệ: dl = % (chỉ nhận dl, wip, nw)', dl; end if;
end $$;
revoke all on function public.v81_data_ctx(jsonb) from public, anon, authenticated;

-- Trạng thái giao hàng theo LSX (trên các chi tiết nhìn thấy): {lsx: 'dl'|'wip'|'nw'}
create or replace function public.v81_lsx_dl(p_adm boolean, p_sc text[], p_lsx text[]) returns table(lsx text, dlv text)
language sql stable security definer set search_path = public set jit = off as $$
  with pend as (select distinct h.item_id from public.handover h where h.pend > 0)
  select x.lsx, case when bool_and(x.last_full) and not bool_or(p.item_id is not null) then 'dl'
                     when bool_or(x.started) then 'wip' else 'nw' end
    from public.item_sum x left join pend p on p.item_id = x.item_id
   where (p_adm or x.stg && p_sc) and (p_lsx is null or x.lsx in (select unnest(p_lsx)))
   group by x.lsx
$$;
revoke all on function public.v81_lsx_dl(boolean, text[], text[]) from public, anon, authenticated;

-- Dòng kết quả của Lệnh & In QR (dùng chung data_page / items_get)
create or replace function public.v81_data_rows(p_ids uuid[], p_adm boolean, p_sc text[], td date) returns jsonb
language sql stable security definer set search_path = public set jit = off as $$
  select coalesce(jsonb_agg(public.v81_ct(i) || jsonb_build_object('steps', public.v81_steps(i, null, td),
           'rem', public.v81_rem(x, case when p_adm then null else p_sc end),
           'lbl_qty', coalesce(nullif(public.v81_rem(x, case when p_adm then null else p_sc end), 0), i.qty_required))
           order by x.dkey, x.item_id), '[]'::jsonb)
    from public.item_sum x join public.items i on i.id = x.item_id
   where x.item_id = any(p_ids)
$$;
revoke all on function public.v81_data_rows(uuid[], boolean, text[], date) from public, anon, authenticated;

create or replace function public.data_page(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 100)
returns jsonb language plpgsql stable security definer set search_path = public set jit = off as $$
declare c record; td date := public.v8_today(); lim int; cur jsonb; ck text; cid uuid; cand text[]; ids uuid[]; ks text[]; nxt text; tot jsonb; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into c from public.v81_data_ctx(p_f);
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

  select array_agg(z.item_id order by z.dkey, z.item_id), array_agg(z.dkey order by z.dkey, z.item_id) into ids, ks
    from (select x.item_id, x.dkey from public.item_sum x
           where (c.adm or x.stg && c.sc)
             and (c.pats is null or x.srch like any(c.pats))
             and ((c.sg is null and c.sn is null) or cardinality(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)) > 0)
             and (c.st is null or c.st = any(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)))
             and (cand is null or x.lsx in (select unnest(cand)))
             and (ck is null or (x.dkey, x.item_id) > (ck collate "C", cid))
           order by x.dkey, x.item_id limit lim + 1) z;
  n := coalesce(cardinality(ids), 0);
  if n > lim then nxt := jsonb_build_object('k', ks[lim], 'id', ids[lim])::text; ids := ids[1:lim]; end if;

  if ck is null then                     -- trang đầu: tổng + số đếm từng lựa chọn (như dFacets)
    with r as materialized (
      select y.item_id, y.lsx, y.sts from (
        select x.item_id, x.lsx, public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td) as sts from public.item_sum x
         where (c.adm or x.stg && c.sc)
           and (c.pats is null or x.srch like any(c.pats))) y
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
  return jsonb_build_object('rows', case when ids is null then '[]'::jsonb else public.v81_data_rows(ids, c.adm, c.sc, td) end, 'next', nxt)
         || coalesce(tot, '{}'::jsonb);
end $$;

create or replace function public.data_ids(p_f jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security definer set search_path = public set jit = off as $$
declare c record; td date := public.v8_today(); cand text[]; ids uuid[];
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into c from public.v81_data_ctx(p_f);
  if not c.adm and cardinality(c.sc) = 0 then return jsonb_build_object('ids', '[]'::jsonb, 'n', 0, 'capped', false); end if;
  if c.dl is not null then
    select array_agg(d.lsx) into cand from public.v81_lsx_dl(c.adm, c.sc, null) d where d.dlv = c.dl;
    cand := coalesce(cand, '{}');
  end if;
  select array_agg(z.item_id order by z.dkey, z.item_id) into ids
    from (select x.item_id, x.dkey from public.item_sum x
           where (c.adm or x.stg && c.sc)
             and (c.pats is null or x.srch like any(c.pats))
             and ((c.sg is null and c.sn is null) or cardinality(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)) > 0)
             and (c.st is null or c.st = any(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)))
             and (cand is null or x.lsx in (select unnest(cand)))
           order by x.dkey, x.item_id limit 5001) z;
  return jsonb_build_object('ids', to_jsonb(coalesce(ids[1:5000], '{}')), 'n', least(coalesce(cardinality(ids), 0), 5000),
                            'capped', coalesce(cardinality(ids), 0) > 5000);
end $$;

create or replace function public.items_get(p_ids uuid[])
returns jsonb language plpgsql stable security definer set search_path = public set jit = off as $$
declare adm boolean; sc text[]; ids uuid[];
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_ids is null then return jsonb_build_object('rows', '[]'::jsonb); end if;
  if cardinality(p_ids) > 1000 then raise exception 'Mỗi lần lấy tối đa 1.000 chi tiết (đang gửi % id)', cardinality(p_ids); end if;
  adm := public.is_admin();
  sc := case when adm then null else (select coalesce(array_agg(g.name order by g.seq, g.name), '{}') from public.stages g where g.name = any(coalesce(public.my_stages(), '{}'))) end;
  select array_agg(x.item_id) into ids from public.item_sum x where x.item_id = any(p_ids) and (adm or x.stg && sc);
  return jsonb_build_object('rows', case when ids is null then '[]'::jsonb else public.v81_data_rows(ids, adm, sc, public.v8_today()) end);
end $$;

-- Xóa các chi tiết đã chọn; LSX đã hoàn thành được lưu Lịch sử trước (như delItems + archive_completed_lsx)
create or replace function public.items_delete(p_ids uuid[], p_apply boolean default false)
returns jsonb language plpgsql security definer set search_path = public set jit = off as $$
declare n int; np int; ld text[]; l text; arch int := 0;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.has_perm('delete') then raise exception 'Bạn chưa được cấp quyền xóa lệnh sản xuất'; end if;
  if p_ids is null or cardinality(p_ids) = 0 then raise exception 'Chưa chọn chi tiết nào'; end if;
  if cardinality(p_ids) > 5000 then raise exception 'Mỗi lần xóa tối đa 5.000 chi tiết (đang chọn %)', cardinality(p_ids); end if;
  select count(*) into n from public.items where id = any(p_ids);
  select count(*) into np from public.item_stage_summary where item_id = any(p_ids) and qty > 0;
  select array_agg(s.lsx order by s.lsx) into ld from public.lsx_summary s
   where s.lsx in (select i.lsx from public.items i where i.id = any(p_ids)) and s.n_items > 0 and s.n_done = s.n_items;
  if p_apply then
    foreach l in array coalesce(ld, '{}') loop
      arch := arch + public.archive_completed_lsx(l);
    end loop;
    delete from public.items where id = any(p_ids);
    get diagnostics n = row_count;
  end if;
  return jsonb_build_object('n', n, 'prog_steps', np, 'lsx_done', to_jsonb(coalesce(ld, '{}')), 'applied', p_apply, 'archived', arch);
end $$;

-- Nhập lệnh sản xuất từ Excel: ≤ 1.000 dòng / lần, khóa (lsx, po, item_no, part_code)
create or replace function public.import_items(p_rows jsonb, p_mode text default 'update')
returns jsonb language plpgsql security definer set search_path = public set jit = off as $$
declare e jsonb; o int := 0; rown int; errs jsonb := '[]'::jsonb; m text; v text; bst text; nin int; nexist int; resj jsonb; ins int; upd int;
        k_lsx text; k_ino text; qv numeric; spv numeric;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.has_perm('import') then raise exception 'Bạn chưa được cấp quyền nhập lệnh sản xuất'; end if;
  if p_mode is null or p_mode not in ('check', 'update', 'skip') then raise exception 'Tham số không hợp lệ: p_mode (chỉ nhận check, update, skip)'; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' then raise exception 'Dữ liệu nhập không hợp lệ (cần danh sách dòng)'; end if;
  nin := jsonb_array_length(p_rows);
  if nin > 1000 then raise exception 'Mỗi lần nhập tối đa 1.000 dòng (đang gửi % dòng), hãy chia nhỏ', nin; end if;

  -- 1. Kiểm từng dòng (gom lỗi; chế độ ghi thì báo lỗi dòng đầu tiên và không ghi gì)
  for e in select x from jsonb_array_elements(p_rows) x loop
    o := o + 1; m := null;
    rown := case when e ->> '__row' ~ '^\d{1,9}$' then (e ->> '__row')::int else o end;
    if jsonb_typeof(e) <> 'object' then m := 'dữ liệu không hợp lệ';
    else
      k_lsx := public.v8_trim(e ->> 'lsx'); k_ino := public.v8_trim(e ->> 'item_no');
      v := e ->> 'qty_required';
      if k_lsx = '' then m := 'thiếu LSX';
      elsif k_ino = '' then m := 'thiếu Mục';
      elsif coalesce(v, '') !~ '^\s*\d{1,9}(\.\d+)?\s*$' or v::numeric <= 0 then m := 'SL/ĐH phải là số lớn hơn 0';
      elsif e ? 'qty_per_product' and e ->> 'qty_per_product' is not null
            and (coalesce(e ->> 'qty_per_product', '') !~ '^\s*\d{1,9}(\.\d+)?\s*$' or round((e ->> 'qty_per_product')::numeric) < 1) then
        m := 'SL/SP phải là số nguyên từ 1 trở lên';
      elsif jsonb_typeof(e -> 'steps') is distinct from 'array' or jsonb_array_length(e -> 'steps') = 0 then
        m := 'chưa ghi số thứ tự ở công đoạn nào';
      elsif exists (select 1 from jsonb_array_elements(e -> 'steps') t where jsonb_typeof(t) <> 'string') then
        m := 'trình tự công đoạn không hợp lệ';
      elsif e ? 'delivery_date' and nullif(e ->> 'delivery_date', '') is not null and public.v8_date(e ->> 'delivery_date') is null then
        m := 'Kế hoạch giao hàng không đúng ngày (YYYY-MM-DD)';
      elsif e ? 'due_dates' and jsonb_typeof(e -> 'due_dates') not in ('object', 'null') then
        m := 'hạn theo công đoạn không hợp lệ';
      else
        select t into bst from jsonb_array_elements_text(e -> 'steps') t
         where not exists (select 1 from public.stages g where g.name = t) limit 1;
        if bst is not null then m := format('công đoạn “%s” chưa có ở Thiết lập', bst); end if;
      end if;
    end if;
    if m is not null then
      if p_mode <> 'check' then raise exception 'Dòng %: %', rown, m; end if;
      errs := errs || jsonb_build_array(jsonb_build_object('row', rown, 'err', m));
    end if;
  end loop;

  -- 2. Dòng hợp lệ (trùng khóa trong lô: giữ dòng cuối). Chế độ ghi: mọi dòng đã hợp lệ (có lỗi thì đã dừng ở bước 1).
  if p_mode = 'check' then
    with src as (
      select distinct on (z.lsx, z.po, z.item_no, z.part_code) z.*
        from (select x.o::int as o, case when x.e ->> '__row' ~ '^\d{1,9}$' then (x.e ->> '__row')::int else x.o::int end as rn,
                     public.v8_trim(x.e ->> 'lsx') as lsx, public.v8_trim(x.e ->> 'po') as po, public.v8_trim(x.e ->> 'item_no') as item_no,
                     public.v8_trim(x.e ->> 'part_code') as part_code
                from jsonb_array_elements(p_rows) with ordinality x(e, o)) z
       where not exists (select 1 from jsonb_array_elements(errs) er where (er ->> 'row')::int = z.rn)
       order by z.lsx, z.po, z.item_no, z.part_code, z.o desc
    ), ex as (
      select s.* from src s where exists (select 1 from public.items i
                                           where i.lsx = s.lsx and i.po = s.po and i.item_no = s.item_no and i.part_code = s.part_code)
    )
    select jsonb_build_object('ok', true, 'mode', p_mode, 'n', nin, 'n_new', (select count(*) from src) - (select count(*) from ex),
             'n_existing', (select count(*) from ex),
             'existing', coalesce((select jsonb_agg(jsonb_build_object('row', rn, 'lsx', lsx, 'po', po, 'item_no', item_no, 'part_code', part_code) order by rn)
                                     from (select * from ex order by rn limit 200) y), '[]'::jsonb),
             'errors', errs)
      into resj;
    return resj;
  end if;

  -- 3. Ghi. Cột không có trong đối tượng dòng: giữ dữ liệu cũ khi cập nhật, lấy mặc định khi thêm mới (giống app cũ).
  with src as (
    select distinct on (z.lsx, z.po, z.item_no, z.part_code) z.*
      from (select x.o::int as o, public.v8_trim(x.e ->> 'lsx') as lsx, public.v8_trim(x.e ->> 'po') as po,
                   public.v8_trim(x.e ->> 'item_no') as item_no, public.v8_trim(x.e ->> 'part_code') as part_code, x.e
              from jsonb_array_elements(p_rows) with ordinality x(e, o)) z
     order by z.lsx, z.po, z.item_no, z.part_code, z.o desc
  ), u as (
    update public.items i set
      part_name       = case when s.e ? 'part_name' then coalesce(public.v8_trim(s.e ->> 'part_name'), '') else i.part_name end,
      qty_required    = (s.e ->> 'qty_required')::numeric,
      qty_per_product = case when s.e ? 'qty_per_product' then coalesce(round((s.e ->> 'qty_per_product')::numeric)::int, 1) else i.qty_per_product end,
      steps           = s.e -> 'steps',
      due_dates       = case when s.e ? 'due_dates' then coalesce(nullif(s.e -> 'due_dates', 'null'::jsonb), '{}'::jsonb) else i.due_dates end,
      delivery_date   = case when s.e ? 'delivery_date' then public.v8_date(s.e ->> 'delivery_date') else i.delivery_date end,
      receiver        = case when s.e ? 'receiver' then coalesce(public.v8_trim(s.e ->> 'receiver'), '') else i.receiver end,
      order_name      = case when s.e ? 'order_name' then coalesce(public.v8_trim(s.e ->> 'order_name'), '') else i.order_name end,
      tech_note       = case when s.e ? 'tech_note' then coalesce(public.v8_trim(s.e ->> 'tech_note'), '') else i.tech_note end,
      material        = case when s.e ? 'material' then nullif(public.v8_trim(s.e ->> 'material'), '') else i.material end,
      dim_l           = case when s.e ? 'dim_l' then nullif(public.v8_trim(s.e ->> 'dim_l'), '') else i.dim_l end,
      dim_w           = case when s.e ? 'dim_w' then nullif(public.v8_trim(s.e ->> 'dim_w'), '') else i.dim_w end,
      dim_t           = case when s.e ? 'dim_t' then nullif(public.v8_trim(s.e ->> 'dim_t'), '') else i.dim_t end,
      shape           = case when s.e ? 'shape' then nullif(public.v8_trim(s.e ->> 'shape'), '') else i.shape end,
      dn              = case when s.e ? 'dn' then nullif(public.v8_trim(s.e ->> 'dn'), '') else i.dn end,
      dt              = case when s.e ? 'dt' then nullif(public.v8_trim(s.e ->> 'dt'), '') else i.dt end
      from src s
     where p_mode = 'update' and i.lsx = s.lsx and i.po = s.po and i.item_no = s.item_no and i.part_code = s.part_code
    returning i.id
  ), n as (
    insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, qty_per_product, steps, due_dates, delivery_date,
                              receiver, order_name, tech_note, material, dim_l, dim_w, dim_t, shape, dn, dt)
    select s.lsx, s.po, s.item_no, s.part_code, coalesce(public.v8_trim(s.e ->> 'part_name'), ''),
           (s.e ->> 'qty_required')::numeric, coalesce(round((s.e ->> 'qty_per_product')::numeric)::int, 1), s.e -> 'steps',
           case when jsonb_typeof(s.e -> 'due_dates') = 'object' then s.e -> 'due_dates' else '{}'::jsonb end,
           public.v8_date(s.e ->> 'delivery_date'), coalesce(public.v8_trim(s.e ->> 'receiver'), ''),
           coalesce(public.v8_trim(s.e ->> 'order_name'), ''), coalesce(public.v8_trim(s.e ->> 'tech_note'), ''),
           nullif(public.v8_trim(s.e ->> 'material'), ''), nullif(public.v8_trim(s.e ->> 'dim_l'), ''), nullif(public.v8_trim(s.e ->> 'dim_w'), ''),
           nullif(public.v8_trim(s.e ->> 'dim_t'), ''), nullif(public.v8_trim(s.e ->> 'shape'), ''), nullif(public.v8_trim(s.e ->> 'dn'), ''),
           nullif(public.v8_trim(s.e ->> 'dt'), '')
      from src s
     where not exists (select 1 from public.items i where i.lsx = s.lsx and i.po = s.po and i.item_no = s.item_no and i.part_code = s.part_code)
     order by s.lsx, s.po, s.item_no, s.part_code
    on conflict (lsx, po, item_no, part_code) do nothing
    returning id
  )
  select (select count(*) from n), (select count(*) from u), (select count(*) from src) into ins, upd, nexist;
  return jsonb_build_object('ok', true, 'mode', p_mode, 'n', nin, 'inserted', ins, 'updated', upd, 'skipped', nexist - ins - upd);
end $$;

-- ---------------------------------------------------------------------------
-- 11b. Lịch sử: his_page (v8) — nhân viên chỉ thấy LSX có chi tiết đi qua công đoạn của mình (giống history_mine + hisItems
--      của app cũ): total_items = số chi tiết đi qua phạm vi, total_qty = tổng SL đã làm tại các công đoạn trong phạm vi.
--      Quản trị viên: như v8 (mọi LSX, tổng của bản lưu). Giữ chữ ký, khóa JSON, thứ tự, cách sang trang (con trỏ completed_at,
--      các dòng trùng completed_at với dòng cuối trả hết trong cùng trang).
-- ---------------------------------------------------------------------------
create or replace function public.his_page(p_q text default null, p_after timestamptz default null, p_limit int default 50)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare q text; pat text; lim int; cut timestamptz; cnt int; res jsonb := '[]'::jsonb; nxt timestamptz; ca text[]; r record; z record;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  lim := least(greatest(coalesce(p_limit, 50), 1), 500);
  q := nullif(public.v8_trim(p_q), '');
  pat := case when q is not null then '%' || replace(replace(replace(q, '\', '\\'), '%', '\%'), '_', '\_') || '%' end;

  if public.is_admin() then                      -- như v8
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
  end if;

  -- Nhân viên: phạm vi = công đoạn của mình (theo thứ tự danh mục), như his_detail
  ca := (select coalesce(array_agg(g.name order by g.seq, g.name), '{}') from public.stages g
          where g.name = any(coalesce(public.my_stages(), '{}')));
  if cardinality(ca) = 0 then return jsonb_build_object('rows', '[]'::jsonb, 'next', null); end if;
  cnt := 0;
  -- Duyệt theo completed_at giảm dần, chỉ đọc bản lưu tới khi đủ trang + gặp LSX khớp đầu tiên của trang sau
  for r in
    select h.id, h.lsx, h.started_at, h.completed_at, h.payload from public.lsx_history h
     where (p_after is null or h.completed_at < p_after) and (pat is null or h.lsx ilike pat)
     order by h.completed_at desc, h.id
  loop
    select count(*) filter (where y.ok) as n, coalesce(sum(y.qty), 0) as qty into z
      from (select exists (select 1 from unnest(ca) s where public.v81_pay_ap(e.value, s)) as ok,
                   (select sum(coalesce((e.value -> 'cum' ->> s)::numeric, 0)) from unnest(ca) s where public.v81_pay_ap(e.value, s)) as qty
              from jsonb_array_elements(case when jsonb_typeof(r.payload) = 'array' then r.payload else '[]'::jsonb end) e) y;
    continue when z.n = 0;
    if cnt >= lim and r.completed_at < cut then nxt := cut; exit; end if;   -- còn LSX khớp ở trang sau
    res := res || jsonb_build_array(jsonb_build_object('id', r.id, 'lsx', r.lsx, 'total_items', z.n, 'total_qty', z.qty,
                                                      'started_at', r.started_at, 'completed_at', r.completed_at));
    cnt := cnt + 1;
    cut := r.completed_at;
  end loop;
  return jsonb_build_object('rows', res, 'next', nxt);
end $$;

-- ---------------------------------------------------------------------------
-- 11c. save_scans (v8) trả kèm ho = ho_counts() (badge chuyển giao) để giao diện KHÔNG phải tải lại app_boot sau mỗi lần lưu.
--      Thân hàm giữ nguyên bản v8 (kiểm, khóa, chặn vượt SL/ĐH, ghi một câu lệnh, chống ghi trùng theo p_client_id).
-- ---------------------------------------------------------------------------
create or replace function public.save_scans(p_rows jsonb, p_client_id text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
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
      return coalesce(bt.result, jsonb_build_object('ok', true, 'n', 0, 'ids', '[]'::jsonb))
             || jsonb_build_object('dup', true, 'ho', public.ho_counts());
    end if;
    if random() < 0.02 then delete from public.scan_batches where created_at < now() - interval '7 days'; end if;
  end if;
  n := jsonb_array_length(p_rows);
  if n = 0 then
    res := jsonb_build_object('ok', true, 'n', 0, 'ids', '[]'::jsonb);
    if p_client_id is not null then update public.scan_batches set result = res where client_id = p_client_id; end if;
    return res || jsonb_build_object('ho', public.ho_counts());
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
  return res || jsonb_build_object('ho', public.ho_counts());
end $$;

-- ---------------------------------------------------------------------------
-- 11d. Tài khoản (C1): KHÔNG cho tự đăng ký thành quản trị viên; tài khoản tạo phía máy chủ bằng admin_create_user.
--      Sau khi chạy bản vá: TẮT "Allow new users to sign up" (Authentication › Sign In / Providers).
-- ---------------------------------------------------------------------------
-- Hồ sơ cho tài khoản mới (trigger on_auth_user_created trên auth.users): luôn role 'user'. Chỉ tài khoản do
-- admin_create_user tạo (cờ giao dịch app.admin_create = '1', hoặc raw_app_meta_data.created_by_admin = true) VÀ có
-- đuôi @nhanvien.vn mới mở khóa; mọi đường khác (tự đăng ký, tạo trong Dashboard) -> locked = true, quản trị viên mở khóa
-- trong tab Nhân sự nếu đúng người.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare by_admin boolean;
begin
  by_admin := coalesce(current_setting('app.admin_create', true), '') = '1'
              or coalesce(new.raw_app_meta_data ->> 'created_by_admin', '') = 'true';
  insert into public.profiles(id, email, full_name, role, locked)
  values (new.id, new.email, split_part(new.email, '@', 1), 'user',
          not (by_admin and lower(coalesce(new.email, '')) like '%@nhanvien.vn'))
  on conflict (id) do nothing;
  return new;
end $$;
revoke all on function public.handle_new_user() from public, anon, authenticated;

-- Quản trị viên: tài khoản bị khóa không còn quyền quản trị (JWT còn hạn tới 1 giờ vẫn bị chặn)
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists(select 1 from public.profiles where id = auth.uid() and role = 'admin' and not locked)
$$;

-- Tài khoản đang hoạt động: có hồ sơ và không bị khóa. Dùng trong chính sách RLS đọc (mục 13f).
create or replace function public.is_active() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists(select 1 from public.profiles where id = auth.uid() and not locked)
$$;

-- Tạo tài khoản đăng nhập (mã nhân viên + @nhanvien.vn) phía máy chủ. Chỉ quản trị viên (không bị khóa).
-- Ghi auth.users + auth.identities đúng mẫu GoTrue (các cột token = '' — để null GoTrue báo lỗi khi đăng nhập),
-- rồi ghi hồ sơ (họ tên, vai trò, phân quyền, công đoạn), mở khóa. Trả id tài khoản.
create or replace function public.admin_create_user(p_code text, p_pass text, p_full_name text default null, p_role text default 'user',
  p_perms jsonb default null, p_stages text[] default null, p_stage text default null) returns uuid
language plpgsql security definer set search_path = public, extensions, pg_temp set jit = off as $$
declare c text; em text; uid uuid := gen_random_uuid(); st text[]; s1 text; idd jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_admin() then raise exception 'Chỉ quản trị viên mới có quyền này'; end if;
  c := lower(public.v8_trim(p_code));
  if c = '' then raise exception 'Chưa nhập mã nhân viên'; end if;
  if c !~ '^[a-z0-9][a-z0-9._-]{0,63}$' then
    raise exception 'Mã nhân viên “%” không hợp lệ: chỉ dùng chữ cái không dấu, chữ số, dấu chấm, gạch ngang, gạch dưới (không có @ hay khoảng trắng)', left(p_code, 40);
  end if;
  if length(coalesce(p_pass, '')) < 6 then raise exception 'Mật khẩu tối thiểu 6 ký tự'; end if;
  if length(p_pass) > 72 then raise exception 'Mật khẩu tối đa 72 ký tự'; end if;
  if p_role is null or p_role not in ('admin', 'user') then raise exception 'Vai trò không hợp lệ (chỉ admin hoặc user)'; end if;
  if p_perms is not null and jsonb_typeof(p_perms) not in ('object', 'null') then raise exception 'Phân quyền không hợp lệ (cần đối tượng JSON)'; end if;
  em := c || '@nhanvien.vn';
  perform pg_advisory_xact_lock(hashtextextended(em, 780090));      -- hai quản trị viên tạo cùng mã cùng lúc
  if exists (select 1 from auth.users u where lower(u.email) = em) then
    raise exception 'Mã nhân viên % đã có tài khoản', c;
  end if;
  st := array(select x from (select distinct on (x) x, o from unnest(coalesce(p_stages, '{}')) with ordinality u(x, o)
                              where exists (select 1 from public.stages g where g.name = u.x) order by x, o) z order by o);
  s1 := case when p_stage is not null and exists (select 1 from public.stages g where g.name = p_stage) then p_stage else st[1] end;
  idd := jsonb_build_object('sub', uid::text, 'email', em, 'email_verified', true, 'phone_verified', false);

  perform set_config('app.admin_create', '1', true);
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                          confirmation_token, recovery_token, email_change_token_new, email_change, is_sso_user, is_anonymous)
  values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', em,
          extensions.crypt(p_pass, extensions.gen_salt('bf')), now(),
          '{"provider":"email","providers":["email"]}'::jsonb, idd, now(), now(),
          '', '', '', '', false, false);
  perform set_config('app.admin_create', '', true);
  insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (uid::text, uid, idd, 'email', now(), now(), now());

  insert into public.profiles (id, email, full_name, role, perms, stages, stage, locked)
  values (uid, em, coalesce(nullif(public.v8_trim(p_full_name), ''), c), p_role, nullif(p_perms, 'null'::jsonb), st, s1, false)
  on conflict (id) do update set full_name = excluded.full_name, role = excluded.role, perms = excluded.perms,
                                 stages = excluded.stages, stage = excluded.stage, locked = false;
  return uid;
end $$;
revoke all on function public.admin_create_user(text, text, text, text, jsonb, text[], text) from public, anon;
grant execute on function public.admin_create_user(text, text, text, text, jsonb, text[], text) to authenticated;
revoke all on function public.is_active() from public, anon;
grant execute on function public.is_active() to authenticated;
-- ---------------------------------------------------------------------------
-- 12. Quyền gọi: chỉ tài khoản đăng nhập; hàm nội bộ không cấp cho ai (xem thêm 13b)
-- ---------------------------------------------------------------------------
revoke all on function public.ho_counts(), public.ho_list(text, text, text, text, int), public.undo_scan(bigint), public.check_scan(text),
  public.rep_page(jsonb, text, int), public.rep_totals(jsonb), public.syn_lsx(text, text, text, int), public.his_detail(uuid, int, int),
  public.his_export(text, text, int), public.bb_list(text, text, int), public.data_page(jsonb, text, int), public.data_ids(jsonb),
  public.items_get(uuid[]), public.items_delete(uuid[], boolean), public.import_items(jsonb, text), public.app_boot(), public.resolve_scan(text, text)
  from public, anon;
grant execute on function public.ho_counts(), public.ho_list(text, text, text, text, int), public.undo_scan(bigint), public.check_scan(text),
  public.rep_page(jsonb, text, int), public.rep_totals(jsonb), public.syn_lsx(text, text, text, int), public.his_detail(uuid, int, int),
  public.his_export(text, text, int), public.bb_list(text, text, int), public.data_page(jsonb, text, int), public.data_ids(jsonb),
  public.items_get(uuid[]), public.items_delete(uuid[], boolean), public.import_items(jsonb, text), public.app_boot(), public.resolve_scan(text, text)
  to authenticated;
revoke all on function public.v81_uname(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 13. Dọn bảo mật / hiệu năng theo đối chiếu SG thật (04/12/2026). App cũ v7.1 vẫn chạy (không đổi tên cột, hàm, quyền nghiệp vụ).
-- ---------------------------------------------------------------------------
-- 13a. Hai view tiến độ đọc bảng lũy kế (như bản v7), không SUM trên progress. Giữ nguyên tên, thứ tự, kiểu cột.
create or replace view public.v_progress_step with (security_invoker = true) as
  select item_id, stage, visit, qty from public.item_stage_summary where qty > 0;
create or replace view public.v_progress with (security_invoker = true) as
  select item_id, stage, sum(qty) as qty from public.item_stage_summary where qty > 0 group by item_id, stage;
revoke all on public.v_progress_step, public.v_progress from anon;
grant select on public.v_progress_step, public.v_progress to authenticated;

-- 13b. Hàm SECURITY DEFINER trong public: thu hồi EXECUTE của PUBLIC và anon (vòng lặp theo danh mục, chạy lại an toàn).
--      Sau đó chỉ cấp lại cho authenticated các hàm app gọi hoặc chính sách RLS dùng (is_admin, has_perm, ho_can, my_stages).
--      Hàm trigger và hàm nội bộ không cấp cho ai. Không có hàm nào cần cho anon (đăng nhập đi qua Supabase Auth).
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.prosecdef and p.prokind = 'f'
  loop
    execute format('revoke execute on function %s from public, anon', f.sig);
  end loop;
  for f in
    select p.oid::regprocedure as sig from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
       and p.proname in (
         -- RLS + app v7.1
         'is_admin', 'has_perm', 'ho_can', 'my_stages', 'sync_state', 'history_mine', 'bb_avail',
         'confirm_handovers', 'return_handovers', 'ack_handovers', 'receive_handovers', 'report_received', 'make_bbgh',
         'delete_received', 'purge_hidden_handover', 'archive_lsx', 'archive_completed_lsx',
         'admin_delete_user', 'admin_reset_password', 'admin_set_lock',
         -- v8
         'app_boot', 'ovw_page', 'lsx_items', 'resolve_scan', 'save_scans', 'his_page', 'auto_archive_done', 'lsx_reminders', 'lsx_summary_rebuild',
         -- v8.1
         'ho_counts', 'ho_list', 'undo_scan', 'check_scan', 'rep_page', 'rep_totals', 'syn_lsx', 'his_detail', 'his_export', 'bb_list',
         'data_page', 'data_ids', 'items_get', 'items_delete', 'import_items',
         -- v8.1 đợt vá 05/12/2026
         'admin_create_user', 'is_active')
  loop
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;

-- 13c. Bảng / view public: thu hồi TRUNCATE, TRIGGER, REFERENCES của anon và authenticated (không ai dùng tới).
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;

-- 13d. Chính sách RLS gọi auth.uid() / is_admin() theo từng dòng -> (select …) chỉ tính một lần mỗi câu lệnh. Giữ nguyên logic.
drop policy if exists "insert own progress" on public.progress;
create policy "insert own progress" on public.progress for insert to authenticated
  with check (user_id = (select auth.uid()) and public.ho_can(stage));
drop policy if exists "undo own recent progress" on public.progress;
create policy "undo own recent progress" on public.progress for delete to authenticated
  using (user_id = (select auth.uid()) and created_at > now() - interval '10 minutes');
drop policy if exists "insert handover" on public.handover;
create policy "insert handover" on public.handover for insert to authenticated
  with check (created_by = (select auth.uid()));
drop policy if exists "delete handover" on public.handover;
create policy "delete handover" on public.handover for delete to authenticated
  using (created_by = (select auth.uid()) or (select public.is_admin()));
drop policy if exists "processes admin write" on public.processes;
create policy "processes admin write" on public.processes for all to authenticated
  using (exists (select 1 from public.profiles p where p.id = (select auth.uid()) and p.role = 'admin'))
  with check (exists (select 1 from public.profiles p where p.id = (select auth.uid()) and p.role = 'admin'));
-- stages: "admin stages" (ALL) và "stages admin update" (UPDATE) cùng nghĩa "chỉ quản trị viên" -> gộp một chính sách
drop policy if exists "stages admin update" on public.stages;
drop policy if exists "admin stages" on public.stages;
create policy "admin stages" on public.stages for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

-- 13e. lsx_done_list() (v7.1) không còn được dùng: v8 đã thay auto_archive_done / lsx_reminders bằng bảng lsx_summary; app không gọi.
drop function if exists public.lsx_done_list();

-- 13f. (C1) Chính sách ĐỌC đang mở cho mọi tài khoản đăng nhập (using true) -> chỉ tài khoản đang hoạt động (có hồ sơ, không khóa).
--      Riêng profiles: vẫn đọc được hồ sơ CỦA MÌNH khi bị khóa (để app báo "tài khoản đã bị khóa").
--      Đọc theo danh mục pg_policies -> áp cho mọi bảng hiện có; chạy lại an toàn (lần sau qual không còn là true).
do $$
declare p record;
begin
  for p in
    select tablename, policyname from pg_policies
     where schemaname = 'public' and cmd = 'SELECT' and qual = 'true'
  loop
    execute format('alter policy %I on public.%I using (%s)', p.policyname, p.tablename,
                   case when p.tablename = 'profiles' then '(select public.is_active()) or id = (select auth.uid())'
                        else '(select public.is_active())' end);
  end loop;
end $$;

-- 13g. (L7) Hàm KHÔNG security definer của ứng dụng trong public: Supabase cấp EXECUTE cho PUBLIC/anon theo mặc định.
--      Thu hồi của PUBLIC + anon, cấp lại cho authenticated và service_role (trigger / view / chính sách chạy bằng quyền người
--      gọi vẫn dùng được). Bỏ qua hàm thuộc extension (pg_trgm…). Hàm security definer đã xử lý ở 13b.
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig from pg_proc p
     where p.pronamespace = 'public'::regnamespace and not p.prosecdef and p.prokind = 'f'
       and p.proowner = (select oid from pg_roles where rolname = current_user)
       and not exists (select 1 from pg_depend d where d.classid = 'pg_proc'::regclass and d.objid = p.oid and d.deptype = 'e')
  loop
    execute format('revoke execute on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      execute format('grant execute on function %s to service_role', f.sig);
    end if;
  end loop;
end $$;

notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- 14. GIAO DỊCH RIÊNG (B): nạp bảng tóm tắt item_sum CHỈ KHI cần — lần đầu, vừa đổi cấu trúc (bảng mới rỗng),
--     hoặc số dòng lệch số chi tiết. Không nằm trong giao dịch (A) nên không giữ khóa progress / handover / stages.
--     Khi nạp: khóa item_sum (ghi tiến độ chờ tới khi xong; ~1 giây ở 2.000 chi tiết, ~20–40 giây ở 200.000) -> chạy ngoài giờ.
--     Nếu SQL Editor báo hết thời gian chờ: chạy riêng  select public.isum_refresh(null);
-- ---------------------------------------------------------------------------
do $$
declare n int;
begin
  if coalesce(obj_description('public.item_sum'::regclass, 'pg_class'), '') <> 'item_sum v2'
     or (select count(*) from public.item_sum) <> (select count(*) from public.items) then
    n := public.isum_refresh(null);
    -- nạp hàng loạt làm chỉ mục tách trang nhiều (~30 % dư) -> dựng lại cho gọn (vài giây, cùng khóa đang giữ)
    if n > 10000 then reindex table public.item_sum; end if;
    raise notice 'Đã nạp lại bảng tóm tắt item_sum: % dòng', n;
  end if;
  comment on table public.item_sum is 'item_sum v2';
end $$;

-- ---------------------------------------------------------------------------
-- KIỂM TRA SAU KHI CHẠY (tùy chọn, SQL Editor):
--   select count(*) from public.item_sum;   -- = select count(*) from public.items;
-- GỠ BẢN VÁ (quay về v8; dữ liệu nghiệp vụ không đổi):
--   drop trigger if exists trg_isum_items_before on public.items; drop trigger if exists trg_isum_items_ins on public.items;
--   drop trigger if exists trg_isum_items_upd on public.items;    drop trigger if exists trg_isum_items_del on public.items;
--   drop trigger if exists trg_isum_iss_ins on public.item_stage_summary; drop trigger if exists trg_isum_iss_upd on public.item_stage_summary;
--   drop trigger if exists trg_isum_iss_del on public.item_stage_summary;
--   drop trigger if exists trg_isum_stages_ins on public.stages; drop trigger if exists trg_isum_stages_upd on public.stages;
--   drop trigger if exists trg_isum_stages_del on public.stages;
--   drop table if exists public.item_sum;
--   (app_boot / resolve_scan v8.1 trả kết quả như v8 + khóa bổ sung, có thể giữ; muốn trả nguyên văn v8 thì chạy lại phần 5a, 5d của v8)
--   KHÔNG gỡ phần tài khoản (mục 11d, 13f): handle_new_user / is_admin / is_active / chính sách đọc — gỡ là mở lại lỗ tự đăng ký.
--   his_page / save_scans: muốn trả nguyên văn v8 thì chạy lại phần 5e, 5f của supabase_patch_sg_v8.sql.
-- ---------------------------------------------------------------------------

-- ============================================================================
-- 15. GIAO DỊCH RIÊNG (C) — bổ sung 05/12/2026 (người dùng duyệt 7 mục). Chạy lại an toàn. Không đổi tên / tham số cũ.
--   15a. Lệnh & In QR: data_page / data_ids nhận thêm p_f.sort ('item_asc' | 'item_desc': sắp theo Mục, số tự nhiên 2 < 10)
--        và p_f.qf (mảng trường tìm: 'lsx', 'name', 'item'; không gửi = tìm như cũ trên mọi trường). p_f.q: nhiều nội dung cách
--        nhau bằng dấu phẩy (HOẶC). LSX / Tên chi tiết: chứa chuỗi; Mục: khớp đúng. Không phân biệt dấu, hoa thường.
--   15b. Tổng quan: ovw_page thêm p_stage (lọc / tính trạng thái, tiến độ, số đếm theo MỘT công đoạn). Cách gọi cũ (4 tham số) vẫn chạy.
--        Dòng có thêm pv / nx = công đoạn liền trước / liền sau (theo trình tự từng chi tiết) khi xem theo công đoạn (nhân viên luôn có).
--   15c. Báo cáo tiến độ: mỗi bước trong rep_page có thêm pv / ns = bước liền trước / liền sau {stage, visit, cum, status} (chỉ đọc).
--   15d. Kho / Giao hàng: lập BBGH ngay cho số lượng vừa báo tiến độ (make_bbgh_scan), KHÔNG chờ xác nhận chuyển giao.
--        Chặn vượt (theo từng dòng tiến độ và theo tổng của bước) và lập trùng. make_bbgh (app cũ) giữ nguyên, chỉ thêm kiểm tra
--        chéo khi bước đã có BBGH lập theo cách mới. undo_scan: không hoàn tác dòng đã lập BBGH.
-- ============================================================================

-- 15a ------------------------------------------------------------------------
-- Khóa sắp theo Mục (số tự nhiên) rồi LSX: lấy từ rkey = nat(LSX) || chr(1) || nat(Mục)
create or replace function public.v81_ikey(rk text) returns text
language sql immutable parallel safe as $$
  select (split_part(rk, chr(1), 2) || chr(1) || split_part(rk, chr(1), 1)) collate "C"
$$;
create index if not exists item_sum_ikey_idx on public.item_sum (public.v81_ikey(rkey), item_id);

-- Khớp ô tìm theo trường: srch = norm(LSX \n PO \n Mục \n Mã CT \n Tên chi tiết)
create or replace function public.v81_qmatch(srch text, pats text[], terms text[], fl text[]) returns boolean
language sql immutable parallel safe as $$
  select pats is null
      or case when fl is null then srch like any(pats)
         else ('lsx' = any(fl) and split_part(srch, E'\n', 1) like any(pats))
           or ('name' = any(fl) and regexp_replace(srch, '^([^\n]*\n){4}', '') like any(pats))
           or ('item' = any(fl) and split_part(srch, E'\n', 3) = any(terms)) end
$$;

-- Đọc thêm sort / qf của bộ lọc Lệnh & In QR
create or replace function public.v81_data_x(p_f jsonb, out fl text[], out terms text[], out srt text)
language plpgsql immutable as $$
begin
  if p_f is null or jsonb_typeof(p_f) <> 'object' then return; end if;
  srt := nullif(p_f ->> 'sort', '');
  if srt is not null and srt not in ('item_asc', 'item_desc') then
    raise exception 'Tham số không hợp lệ: sort = % (chỉ nhận item_asc, item_desc)', srt;
  end if;
  if jsonb_typeof(p_f -> 'qf') = 'array' then
    fl := array(select distinct x from jsonb_array_elements_text(p_f -> 'qf') x);
    if exists (select 1 from unnest(fl) x where x not in ('lsx', 'name', 'item')) then
      raise exception 'Tham số không hợp lệ: qf (chỉ nhận lsx, name, item)';
    end if;
    if cardinality(fl) = 0 then fl := array['lsx', 'name', 'item']; end if;
  end if;
  terms := array(select public.v8_norm(public.v8_trim(t)) from regexp_split_to_table(coalesce(p_f ->> 'q', ''), '[,;\n]+') t
                  where public.v8_trim(t) <> '');
end $$;

-- Dòng kết quả theo đúng thứ tự id truyền vào
create or replace function public.v81_data_rows_o(p_ids uuid[], p_adm boolean, p_sc text[], td date) returns jsonb
language sql stable security definer set search_path = public, pg_temp set jit = off as $$
  select coalesce(jsonb_agg(public.v81_ct(i) || jsonb_build_object('steps', public.v81_steps(i, null, td),
           'rem', public.v81_rem(x, case when p_adm then null else p_sc end),
           'lbl_qty', coalesce(nullif(public.v81_rem(x, case when p_adm then null else p_sc end), 0), i.qty_required))
           order by o.o), '[]'::jsonb)
    from unnest(p_ids) with ordinality o(id, o)
    join public.item_sum x on x.item_id = o.id
    join public.items i on i.id = o.id
$$;
revoke all on function public.v81_ikey(text), public.v81_qmatch(text, text[], text[], text[]), public.v81_data_x(jsonb) from public, anon;
grant execute on function public.v81_ikey(text), public.v81_qmatch(text, text[], text[], text[]), public.v81_data_x(jsonb) to authenticated;
revoke all on function public.v81_data_rows_o(uuid[], boolean, text[], date) from public, anon, authenticated;

create or replace function public.data_page(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 100)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare c record; e record; td date := public.v8_today(); lim int; cur jsonb; ck text; cid uuid; cand text[]; ids uuid[]; ks text[]; nxt text; tot jsonb; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into c from public.v81_data_ctx(p_f);
  select * into e from public.v81_data_x(p_f);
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
           and public.v81_qmatch(x.srch, c.pats, e.terms, e.fl)) y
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
declare c record; e record; td date := public.v8_today(); cand text[]; ids uuid[];
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into c from public.v81_data_ctx(p_f);
  select * into e from public.v81_data_x(p_f);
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

-- 15b ------------------------------------------------------------------------
-- Công đoạn liền trước / liền sau của các công đoạn S trong một LSX (theo trình tự bước của từng chi tiết, bỏ công đoạn thuộc S)
create or replace function public.v81_adj(p_lsx text, p_s text[]) returns jsonb
language sql stable security definer set search_path = public, pg_temp set jit = off as $$
  select jsonb_build_object(
           'pv', coalesce(jsonb_agg(distinct z.pv) filter (where z.pv is not null and not (z.pv = any(p_s))), '[]'::jsonb),
           'nx', coalesce(jsonb_agg(distinct z.nx) filter (where z.nx is not null and not (z.nx = any(p_s))), '[]'::jsonb))
    from (select x.stg[u.s] as st,
                 x.stg[lag(u.s) over (partition by x.item_id order by u.o)] as pv,
                 x.stg[lead(u.s) over (partition by x.item_id order by u.o)] as nx
            from public.item_sum x cross join lateral unnest(x.sk) with ordinality u(s, o)
           where x.lsx = p_lsx) z          -- chỉ theo chỉ mục lsx (KHÔNG dùng GIN stg: sẽ quét mọi chi tiết của công đoạn)
   where z.st = any(p_s)
$$;
revoke all on function public.v81_adj(text, text[]) from public, anon, authenticated;

-- Bản 4 tham số (v8) bị thay bằng bản 5 tham số có mặc định: gọi theo tên như cũ vẫn chạy, không mơ hồ khi PostgREST chọn hàm.
drop function if exists public.ovw_page(text, text, text, int);
create or replace function public.ovw_page(p_q text default null, p_status text default null, p_after text default null, p_limit int default 50,
  p_stage text default null)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; sc text[]; ss text[]; q text; pat text; lim int; td date := public.v8_today(); res jsonb; stg text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_status is not null and p_status not in ('todo', 'doing', 'late', 'done') then
    raise exception 'Trạng thái lọc không hợp lệ: % (chỉ nhận todo, doing, late, done)', p_status;
  end if;
  adm := public.is_admin();
  sc := coalesce(public.my_stages(), '{}');
  stg := nullif(public.v8_trim(p_stage), '');
  if stg is not null then
    if not exists (select 1 from public.stages where name = stg) then
      raise exception 'Không tìm thấy công đoạn % (có thể đã đổi tên hoặc bị xóa). Tải lại trang rồi chọn lại.', stg;
    end if;
    if not adm and not (stg = any(sc)) then
      raise exception 'Bạn chưa được phân công đoạn %, nên chưa xem được Tổng quan theo công đoạn này. Chọn công đoạn của mình.', stg;
    end if;
  end if;
  lim := least(greatest(coalesce(p_limit, 50), 1), 500);
  q := nullif(public.v8_trim(p_q), '');
  pat := case when q is not null then '%' || replace(replace(replace(public.v8_norm(q), '\', '\\'), '%', '\%'), '_', '\_') || '%' end;

  if adm and stg is null then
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
    ss := case when stg is not null then array[stg] else sc end;   -- công đoạn tính trạng thái / tiến độ
    with base as (
      select s.* from public.lsx_summary s
       where s.per_stage ?| ss
         and (q is null or s.search like pat)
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
                         'stage', stg,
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
revoke all on function public.ovw_page(text, text, text, int, text) from public, anon;
grant execute on function public.ovw_page(text, text, text, int, text) to authenticated;

-- 15c ------------------------------------------------------------------------
create or replace function public.rep_page(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 50)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare c record; td date := public.v8_today(); lim int; cur jsonb; ck text; cid uuid; cand text[]; ids uuid[]; ks text[]; nxt text; res jsonb;
begin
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
             and (c.pat is null or x.srch like c.pat)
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
                       'status', public.v81_sst(s.ncum, i.qty_required, s.ndue, td)) end) order by s.k), '[]'::jsonb) as steps,
             case when count(*) > 0 then round(100 * sum(least(s.cum, i.qty_required)) / (i.qty_required * count(*)))::int else 0 end as pct
        from (select x.stage, x.visit, x.k, x.ns, x.nv, x.ps, x.pvv,
                     coalesce(z.qty, 0) as cum,
                     coalesce(case when i.due_dates ? x.stage then public.v8_date(i.due_dates ->> x.stage) end, i.delivery_date) as due,
                     case when x.ps is not null then coalesce((select y.qty from public.item_stage_summary y
                                    where y.item_id = i.id and y.stage = x.ps and y.visit = x.pvv), 0) end as pcum,
                     case when x.ps is not null then coalesce(case when i.due_dates ? x.ps then public.v8_date(i.due_dates ->> x.ps) end, i.delivery_date) end as pdue,
                     case when x.ns is not null then coalesce((select y.qty from public.item_stage_summary y
                                    where y.item_id = i.id and y.stage = x.ns and y.visit = x.nv), 0) end as ncum,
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
                             lag(v.stage) over (order by v.k) as ps, lag(v.visit) over (order by v.k) as pvv
                        from public.v8_steps(i.steps) v) x
                left join lateral (select y.qty from public.item_stage_summary y
                                    where y.item_id = i.id and y.stage = x.stage and y.visit = x.visit) z on true
               where x.stage = any(c.s)) s
    ) p;
  return jsonb_build_object('rows', res, 'next', nxt);
end $$;

-- 15d ------------------------------------------------------------------------
-- Số đã lập BBGH theo từng dòng tiến độ (lập ngay sau khi báo tiến độ ở Kho / Giao hàng). Chỉ hàm máy chủ đọc / ghi.
create table if not exists public.bb_scan (
  pid        bigint primary key,
  item_id    uuid not null references public.items(id) on delete cascade,
  stage      text not null,
  visit      int not null default 1,
  bb_qty     numeric not null default 0 check (bb_qty >= 0),
  log        jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists bb_scan_step_idx on public.bb_scan (item_id, stage, visit);
alter table public.bb_scan enable row level security;
revoke all on public.bb_scan from public, anon, authenticated;

-- Đổi tên công đoạn: giữ khớp tên trong bb_scan (như lũy kế)
create or replace function public.bb_scan_stage_rename() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.bb_scan set stage = new.name where stage = old.name;
  return null;
end $$;
revoke all on function public.bb_scan_stage_rename() from public, anon, authenticated;
drop trigger if exists trg_bb_scan_stage_rename on public.stages;
create trigger trg_bb_scan_stage_rename after update of name on public.stages
  for each row when (old.name is distinct from new.name) execute function public.bb_scan_stage_rename();

-- Tổng đã lập BBGH của một bước (cả hai cách: theo dòng chuyển giao và theo dòng tiến độ)
create or replace function public.v81_bb_used(p_item uuid, p_stage text, p_visit int) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select sum(b.bb_qty) from public.bb_scan b where b.item_id = p_item and b.stage = p_stage and b.visit = p_visit), 0)
       + coalesce((select sum(h.bb_qty) from public.handover h where h.item_id = p_item and h.to_stage = p_stage and h.to_visit = p_visit), 0)
$$;
revoke all on function public.v81_bb_used(uuid, text, int) from public, anon, authenticated;

-- Lập BBGH cho các dòng tiến độ vừa báo: p = [{"pid":123,"qty":5,"lsx":"…","code":"…"}], hdr = {"no","date","rcv"} -> id bbgh_log
create or replace function public.make_bbgh_scan(p jsonb, hdr jsonb) returns bigint
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare e jsonb; pr public.progress; q numeric; done numeric; cap numeric; used numeric; tot numeric := 0; n int := 0; o int := 0;
        rws jsonb := '[]'::jsonb; lid bigint; g record; nm text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if jsonb_typeof(p) is distinct from 'array' or jsonb_array_length(p) = 0 then
    raise exception 'Chưa có dòng nào để lập BBGH. Lưu tiến độ ở công đoạn Kho / Giao hàng trước rồi lập lại.';
  end if;
  if jsonb_array_length(p) > 500 then raise exception 'Mỗi BBGH tối đa 500 dòng (đang gửi % dòng)', jsonb_array_length(p); end if;
  if jsonb_typeof(hdr) is distinct from 'object' or nullif(public.v8_trim(hdr ->> 'no'), '') is null then
    raise exception 'Chưa có số BBGH. Nhập số biên bản rồi bấm lập lại.';
  end if;
  if exists (select 1 from jsonb_array_elements(p) x where jsonb_typeof(x) <> 'object' or coalesce(x ->> 'pid', '') !~ '^\d{1,18}$') then
    raise exception 'Dữ liệu BBGH không hợp lệ (thiếu mã dòng tiến độ). Tải lại trang rồi lập lại.';
  end if;
  -- khóa từng bước theo thứ tự cố định (cùng khóa với save_scans) -> không lập vượt khi hai máy cùng lập
  for g in select distinct pg.item_id, pg.stage, pg.visit from public.progress pg
            where pg.id in (select (x ->> 'pid')::bigint from jsonb_array_elements(p) x) order by 1, 2, 3 loop
    perform pg_advisory_xact_lock(hashtextextended(g.item_id::text || '|' || g.stage || '|' || g.visit, 780008));
  end loop;
  for e in select x from jsonb_array_elements(p) x loop
    o := o + 1;
    select * into pr from public.progress where id = (e ->> 'pid')::bigint for update;
    if not found then raise exception 'Dòng %: không tìm thấy dòng tiến độ (có thể đã hoàn tác). Tải lại trang rồi lập lại.', o; end if;
    if not public.v81_is_kho(pr.stage) then
      raise exception 'Dòng %: chỉ lập BBGH cho tiến độ ở công đoạn Kho / Giao hàng (dòng này ở %)', o, pr.stage;
    end if;
    if not public.ho_can(pr.stage) then raise exception 'Bạn không thuộc công đoạn % nên không lập BBGH được', pr.stage; end if;
    if coalesce(e ->> 'qty', '') !~ '^\s*[-+]?(\d+(\.\d*)?|\.\d+)\s*$' then raise exception 'Dòng %: số lượng BBGH không hợp lệ', o; end if;
    q := (e ->> 'qty')::numeric;
    if q <= 0 then raise exception 'Số lượng BBGH phải lớn hơn 0'; end if;
    insert into public.bb_scan (pid, item_id, stage, visit) values (pr.id, pr.item_id, pr.stage, pr.visit) on conflict (pid) do nothing;
    select b.bb_qty into done from public.bb_scan b where b.pid = pr.id for update;
    select coalesce(nullif(i.part_code, ''), nullif(i.part_name, ''), 'Mục ' || i.item_no) into nm from public.items i where i.id = pr.item_id;
    if done + q > pr.qty then
      raise exception 'Số lượng BBGH (%) vượt số còn lập được (%) của dòng tiến độ % · % (đã lập BBGH %). Không lập trùng.',
        trim_scale(q), trim_scale(greatest(pr.qty - done, 0)), nm, pr.stage, trim_scale(done);
    end if;
    used := public.v81_bb_used(pr.item_id, pr.stage, pr.visit);
    select coalesce((select z.qty from public.item_stage_summary z where z.item_id = pr.item_id and z.stage = pr.stage and z.visit = pr.visit), 0) into cap;
    if used + q > cap then
      raise exception 'Số lượng BBGH (%) vượt lũy kế đã báo tại % của % (lũy kế %, đã lập BBGH %)', trim_scale(q), pr.stage, nm, trim_scale(cap), trim_scale(used);
    end if;
    update public.bb_scan set bb_qty = bb_qty + q,
      log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'q', q, 'no', hdr ->> 'no'))
     where pid = pr.id;
    rws := rws || jsonb_build_array(jsonb_build_object('pid', pr.id, 'item_id', pr.item_id, 'qty', q, 'lsx', e ->> 'lsx', 'code', e ->> 'code'));
    tot := tot + q; n := n + 1;
  end loop;
  insert into public.bbgh_log (no, bb_date, rcv_name, n, total, rows)
  values (public.v8_trim(hdr ->> 'no'), nullif(hdr ->> 'date', '')::date, hdr ->> 'rcv', n, tot, rws) returning id into lid;
  return lid;
end $$;
revoke all on function public.make_bbgh_scan(jsonb, jsonb) from public, anon;
grant execute on function public.make_bbgh_scan(jsonb, jsonb) to authenticated;

-- make_bbgh (v7, app cũ vẫn gọi): giữ nguyên kiểm tra và câu thông báo; thêm kiểm tra chéo CHỈ khi bước đã có BBGH lập theo dòng tiến độ
create or replace function public.make_bbgh(p jsonb, hdr jsonb) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare e jsonb; h public.handover; q numeric; av numeric; tot numeric := 0; n int := 0; rows jsonb := '[]'::jsonb; lid bigint;
        req numeric; cum numeric; rcv numeric; used numeric;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  for e in select * from jsonb_array_elements(p) loop
    select * into h from public.handover where id = (e->>'id')::bigint for update;
    if not found then raise exception 'Không tìm thấy dòng chuyển giao #%', e->>'id'; end if;
    if not public.ho_can(h.to_stage) then raise exception 'Bạn không thuộc công đoạn % nên không lập BBGH được', h.to_stage; end if;
    q := (e->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'Số lượng BBGH phải lớn hơn 0'; end if;
    av := public.bb_avail(h.id);
    if q > av then raise exception 'Số lượng BBGH (%) vượt số còn lập được (%) của dòng #% (đã trừ phần công đoạn kế tiếp đã nhận)', q, av, h.id; end if;
    if exists (select 1 from public.bb_scan b where b.item_id = h.item_id and b.stage = h.to_stage and b.visit = h.to_visit and b.bb_qty > 0) then
      perform pg_advisory_xact_lock(hashtextextended(h.item_id::text || '|' || h.to_stage || '|' || h.to_visit, 780008));
      used := public.v81_bb_used(h.item_id, h.to_stage, h.to_visit);
      select qty_required into req from public.items where id = h.item_id;
      select coalesce((select z.qty from public.item_stage_summary z where z.item_id = h.item_id and z.stage = h.to_stage and z.visit = h.to_visit), 0) into cum;
      select coalesce(sum(x.rcv_qty), 0) into rcv from public.handover x where x.item_id = h.item_id and x.to_stage = h.to_stage and x.to_visit = h.to_visit;
      if used + q > least(req, cum + rcv) then
        raise exception 'Số lượng BBGH (%) vượt số còn lập được (%) của dòng #% (một phần đã lập BBGH ngay khi báo tiến độ ở %)',
          q, greatest(least(req, cum + rcv) - used, 0), h.id, h.to_stage;
      end if;
    end if;
    update public.handover set bb_qty = bb_qty + q, last_by = auth.uid(), last_at = now(),
      log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'bbgh', 'q', q, 'no', hdr->>'no')) where id = h.id;
    rows := rows || jsonb_build_array(jsonb_build_object('id', h.id, 'item_id', h.item_id, 'qty', q, 'lsx', e->>'lsx', 'code', e->>'code'));
    tot := tot + q; n := n + 1;
  end loop;
  insert into public.bbgh_log (no, bb_date, rcv_name, n, total, rows)
  values (coalesce(hdr->>'no', ''), nullif(hdr->>'date', '')::date, hdr->>'rcv', n, tot, rows) returning id into lid;
  return lid;
end $$;
revoke all on function public.make_bbgh(jsonb, jsonb) from public, anon;
grant execute on function public.make_bbgh(jsonb, jsonb) to authenticated;

-- undo_scan: thêm chặn dòng tiến độ đã lập BBGH
create or replace function public.undo_scan(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare p public.progress;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into p from public.progress where id = p_id for update;
  if not found then raise exception 'Không tìm thấy dòng tiến độ (có thể đã hoàn tác)'; end if;
  if p.user_id is distinct from auth.uid() or p.created_at <= now() - interval '10 minutes' then
    raise exception 'Chỉ hoàn tác được dòng do chính bạn báo trong 10 phút';
  end if;
  if exists (select 1 from public.bb_scan b where b.pid = p_id and b.bb_qty > 0) then
    raise exception 'Dòng này đã lập BBGH nên không hoàn tác được. Liên hệ quản trị viên nếu cần điều chỉnh.';
  end if;
  perform 1 from public.handover where from_pid = p_id for update;
  if exists (select 1 from public.handover where from_pid = p_id and (conf_qty > 0 or ret_qty > 0 or rcv_qty > 0 or bb_qty > 0)) then
    raise exception 'Dòng này đã được công đoạn kế tiếp xử lý, không hoàn tác được';
  end if;
  delete from public.bb_scan where pid = p_id;
  delete from public.handover where from_pid = p_id;
  delete from public.progress where id = p_id;
  return jsonb_build_object('ok', true, 'item_id', p.item_id, 'stage', p.stage, 'visit', p.visit, 'qty', p.qty);
end $$;
revoke all on function public.undo_scan(bigint) from public, anon;
grant execute on function public.undo_scan(bigint) to authenticated;

notify pgrst, 'reload schema';
$m0002$;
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
