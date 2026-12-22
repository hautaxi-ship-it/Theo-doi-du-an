-- =====================================================================
-- 0004_bbgh_lo · nguồn: sql/supabase_patch_bbgh_lo.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0004 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0004'; nm text := 'bbgh_lo'; old text;
  b text := $m0004$
-- =====================================================================
-- VÁ BỔ SUNG · BBGH THEO LÔ QUÉT (Kho / Giao hàng) · Baocaotiendo SG · 09/12/2026
-- Chạy SAU supabase_patch_sg_v8_1.sql. Chạy lại nhiều lần an toàn. Không đổi hàm cũ (save_scans, make_bbgh_scan giữ nguyên).
--
-- Vấn đề: một lần "Lưu tất cả" ở Kho / Giao hàng ghi cả lô vào progress, nhưng liên kết "lô → dòng tiến độ" chỉ nằm trong trình duyệt.
--   Bấm "Bỏ qua" hộp BBGH, tải lại trang, hoặc gửi lại sau khi mất mạng (dup) thì không còn cách lập BBGH cho lô đó.
-- Vá:
--   - bảng bb_lot: mỗi dòng tiến độ ở Kho / Giao hàng gắn với MỘT mã lô (mọi dòng chèn trong cùng một câu lệnh = một lô).
--     Trigger mức câu lệnh nên save_scans KHÔNG phải sửa. Dòng cũ được gán lô theo (người báo, thời điểm ghi).
--   - bb_pending(q, after, limit): các lô còn số lượng chưa lập BBGH (đã trừ BBGH đã lập, lũy kế và phần bước sau đã nhận),
--     cùng quy tắc chặn với make_bbgh_scan. Phân quyền: ho_can(công đoạn) như make_bbgh_scan.
--   - Lập BBGH vẫn dùng make_bbgh_scan (chặn vượt, chặn lập trùng, khóa theo bước).
-- =====================================================================

create table if not exists public.bb_lot (
  pid        bigint primary key references public.progress (id) on delete cascade,
  lot        uuid not null,
  user_id    uuid,
  created_at timestamptz not null default now()
);
create index if not exists bb_lot_lot_idx on public.bb_lot (lot);
alter table public.bb_lot enable row level security;
revoke all on public.bb_lot from public, anon, authenticated;

-- Mọi dòng Kho / Giao hàng chèn trong cùng một câu lệnh INSERT vào progress = một lô
create or replace function public.bb_lot_tg() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare l uuid := gen_random_uuid();
begin
  insert into public.bb_lot (pid, lot, user_id, created_at)
  select n.id, l, n.user_id, coalesce(n.created_at, now())
    from new_rows n
   where public.v81_is_kho(n.stage)
  on conflict (pid) do nothing;
  return null;
end $$;
revoke all on function public.bb_lot_tg() from public, anon, authenticated;
drop trigger if exists trg_progress_bb_lot on public.progress;
create trigger trg_progress_bb_lot after insert on public.progress
  referencing new table as new_rows for each statement execute function public.bb_lot_tg();

-- Gán lô cho dòng đã có (90 ngày gần nhất, còn số lượng chưa lập BBGH): cùng người báo + cùng thời điểm ghi = một lô
insert into public.bb_lot (pid, lot, user_id, created_at)
select pg.id, md5(coalesce(pg.user_id::text, '') || '|' || pg.created_at::text)::uuid, pg.user_id, pg.created_at
  from public.progress pg
 where pg.created_at > now() - interval '90 days'
   and public.v81_is_kho(pg.stage)
   and pg.qty > coalesce((select b.bb_qty from public.bb_scan b where b.pid = pg.id), 0)
on conflict (pid) do nothing;

-- Danh sách lô chưa lập BBGH (phân trang theo (thời điểm, mã lô) giảm dần)
create or replace function public.bb_pending(p_q text default null, p_after text default null, p_limit int default 20)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare pat text; lim int; cur jsonb; ct timestamptz; cb uuid; res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  pat := public.v81_pat(p_q);
  lim := least(greatest(coalesce(p_limit, 20), 1), 100);
  cur := public.v81_cur(p_after);
  begin ct := (cur ->> 't')::timestamptz; cb := (cur ->> 'b')::uuid;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;

  with k as materialized (
    select l.lot, l.pid, l.created_at as lat, l.user_id as luid, pg.item_id, pg.stage, pg.visit, pg.qty as pqty,
           coalesce(b.bb_qty, 0) as done, greatest(pg.qty - coalesce(b.bb_qty, 0), 0) as row_av,
           greatest(coalesce((select z.qty from public.item_stage_summary z where z.item_id = pg.item_id and z.stage = pg.stage and z.visit = pg.visit), 0)
                    - public.v81_bb_used(pg.item_id, pg.stage, pg.visit), 0) as step_av
      from public.bb_lot l
      join public.progress pg on pg.id = l.pid
      left join public.bb_scan b on b.pid = l.pid
     where public.ho_can(pg.stage)
  ), w as materialized (
    -- nước chảy từ dòng cũ đến mới trong cùng một bước: tổng số lập được không vượt phần còn lại của bước
    select k.*, coalesce(sum(k.row_av) over (partition by k.item_id, k.stage, k.visit order by k.pid
                                             rows between unbounded preceding and 1 preceding), 0) as before
      from k
     where k.row_av > 0
  ), r as materialized (
    select w.lot, w.pid, w.lat, w.luid, w.stage, w.visit, w.pqty, w.done,
           least(w.row_av, greatest(w.step_av - w.before, 0)) as av,
           jsonb_build_object('lsx', i.lsx, 'po', i.po, 'item_no', i.item_no, 'part_code', i.part_code,
                              'part_name', i.part_name, 'receiver', i.receiver) as item
      from w join public.items i on i.id = w.item_id
     where pat is null or public.v8_norm(concat_ws(E'\n', i.lsx, i.po, i.part_code, i.part_name, i.receiver)) like pat
  ), r2 as materialized (select * from r where av > 0
  ), b as (select lot, max(lat) as t from r2 group by lot
  ), bp as (select * from b where ct is null or (t, lot) < (ct, cb) order by t desc, lot desc limit lim + 1
  ), bn as (select bp.*, row_number() over (order by t desc, lot desc) as rn from bp)
  select jsonb_build_object(
    'lots', coalesce((select jsonb_agg(jsonb_build_object(
        'lot', bn.lot, 'created_at', bn.t,
        'stage', (select min(r2.stage) from r2 where r2.lot = bn.lot),
        'created_by_name', public.v81_uname((select min(r2.luid::text) from r2 where r2.lot = bn.lot)::uuid),
        'n', (select count(*) from r2 where r2.lot = bn.lot),
        'qty_av', (select sum(r2.av) from r2 where r2.lot = bn.lot),
        'rows', (select jsonb_agg(jsonb_build_object('pid', r2.pid, 'stage', r2.stage, 'visit', r2.visit, 'qty', r2.pqty,
                                                     'done', r2.done, 'av', r2.av, 'item', r2.item)
                                 order by r2.item ->> 'lsx', r2.pid) from r2 where r2.lot = bn.lot))
        order by bn.rn) from bn where bn.rn <= lim), '[]'::jsonb),
    'next', (select jsonb_build_object('t', t, 'b', lot)::text from bn where rn = lim and exists (select 1 from bn x where x.rn > lim)))
    into res;
  return res;
end $$;

-- Cấu hình BBGH dùng chung (đọc app_settings: bbgh, units) cho giao diện lập BBGH theo lô
create or replace function public.bb_settings() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  return jsonb_build_object(
    'bbgh', (select a.value from public.app_settings a where a.key = 'bbgh'),
    'units', (select a.value from public.app_settings a where a.key = 'units'));
end $$;

revoke execute on function public.bb_pending(text, text, int), public.bb_settings() from public, anon;
grant execute on function public.bb_pending(text, text, int), public.bb_settings() to authenticated;

notify pgrst, 'reload schema';

-- KIỂM TRA SAU KHI CHẠY (chỉ đọc):
--   select to_regclass('public.bb_lot');                          -- bb_lot
--   select count(*) from public.bb_lot;                           -- số dòng Kho đã gán lô (gồm dòng cũ 90 ngày)
--   select count(*) from pg_proc where proname in ('bb_pending','bb_settings');   -- 2
$m0004$;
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
