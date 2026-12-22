-- =====================================================================
-- 0018_bao_huy · Baocaotiendo SG · 19/12/2026. Chạy SAU 0017_qc_chi_phi. Một giao dịch, chạy lại an toàn.
-- A. Báo hủy 1 chi tiết / nhiều chi tiết / cả LSX (Lệnh & In QR), bắt buộc lý do, khôi phục được.
--    Quyền: người upload LSX (người import đầu tiên) được hủy / khôi phục MỌI chi tiết của LSX đó; quản trị viên: mọi LSX.
--    Chặn khi chi tiết đã có sản lượng, đang chờ giao nhận, đã vào BBGH hoặc còn phiếu lỗi QC mở: phải hoàn tác / xử lý xong trước.
--    Chi tiết đã hủy: ra khỏi item_sum / lsx_summary nên không còn trong Tổng quan, Báo cáo, Đồng bộ, Nesting, Nhập tiến độ;
--    chặn ở tầng bảng mọi ghi nhận tiến độ, chuyển giao, BBGH; quét tem báo “ĐÃ HỦY”. Nhật ký item_cancel_log giữ cả khi chi tiết đã xóa.
-- B. Danh sách, KPI, nhật ký: cancel_page, cancel_kpi, cancel_get; data_page_off = data_page kèm dòng đã hủy.
-- C. Tổng quan: ovw_stats (sản lượng 14 ngày, công đoạn chậm nhất). Sổ prog_day giữ sản lượng ngày cả khi LSX đã chuyển Lịch sử.
-- Hàm cũ chỉ thêm điều kiện bỏ qua / chặn chi tiết đã hủy (phần A3), cách tính cho chi tiết đang sản xuất giữ nguyên.
-- Lưu ý bản sau: data_page_off, v81_data_rows_c, isum_refresh_off dựng từ hàm gốc; sửa hàm gốc thì dựng lại 3 hàm này.
-- =====================================================================
do $mig$
declare v text := '0018'; nm text := 'bao_huy'; old record; ck text;
  b text := $m0018$
do $$ begin
  if to_regprocedure('public.nest_imp(text[])') is null or to_regprocedure('public.qc_resolve(bigint, text, text, numeric)') is null then
    raise exception 'Thiếu 0017_qc_chi_phi: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- A1. Cột, bảng
-- ---------------------------------------------------------------------------------------------------------------------
alter table public.items add column if not exists cancel_at   timestamptz;
alter table public.items add column if not exists cancel_by   uuid;
alter table public.items add column if not exists cancel_name text;
alter table public.items add column if not exists cancel_note text;
comment on column public.items.cancel_at is 'Thời điểm báo hủy. Null = đang sản xuất. Chỉ đổi qua item_cancel / item_restore.';
create index if not exists items_cancel_idx on public.items (id) where cancel_at is not null;

create table if not exists public.item_cancel_log (
  id           bigint generated always as identity primary key,
  batch        uuid not null,                        -- cùng một lần báo hủy
  item_id      uuid not null,                        -- không khóa ngoại: nhật ký còn lại khi chi tiết bị xóa / chuyển Lịch sử
  lsx          text not null,
  po           text,
  item_no      text,
  part_code    text,
  part_name    text,
  order_name   text,
  qty          numeric not null default 0,
  kl_dh        numeric,
  stg          text[] not null default '{}',
  srch         text not null default '',
  imp_by       uuid,
  imp_name     text,
  cancel_at    timestamptz not null default now(),
  cancel_by    uuid,
  cancel_name  text,
  reason       text not null,
  restore_at   timestamptz,
  restore_by   uuid,
  restore_name text,
  restore_note text,
  gone_at      timestamptz                           -- chi tiết rời hệ thống khi còn đang hủy (xóa hoặc LSX chuyển Lịch sử)
);
comment on table public.item_cancel_log is 'Nhật ký báo hủy / khôi phục chi tiết LSX. Chỉ đọc, ghi qua RPC.';
create unique index if not exists item_cancel_log_on_idx on public.item_cancel_log (item_id) where restore_at is null and gone_at is null;
create index if not exists item_cancel_log_new_idx  on public.item_cancel_log (cancel_at desc, id desc);
create index if not exists item_cancel_log_item_idx on public.item_cancel_log (item_id, id);
alter table public.item_cancel_log enable row level security;
revoke all on public.item_cancel_log from public, anon, authenticated;

-- Bảng tổng hợp của chi tiết đã hủy (cùng cột với item_sum): chỉ để hiện trong danh sách Lệnh & In QR khi bật “Hiện dòng đã hủy”
create table if not exists public.item_sum_off (like public.item_sum including all);
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'item_sum_off_item_id_fkey' and conrelid = 'public.item_sum_off'::regclass) then
    alter table public.item_sum_off add constraint item_sum_off_item_id_fkey foreign key (item_id) references public.items(id) on delete cascade;
  end if;
end $$;
alter table public.item_sum_off enable row level security;
revoke all on public.item_sum_off from public, anon, authenticated;
create or replace view public.item_sum_all as select s.*, false as off from public.item_sum s union all select o.*, true from public.item_sum_off o;
revoke all on public.item_sum_all from public, anon, authenticated;
create or replace view public.items_on as select * from public.items where cancel_at is null;
revoke all on public.items_on from public, anon, authenticated;

-- App đọc thẳng bảng items (kể cả app cũ /cu/) không thấy, không sửa được dòng đã hủy
drop policy if exists "hide cancelled items" on public.items;
create policy "hide cancelled items" on public.items as restrictive for select to public using (cancel_at is null);

-- Gọi thẳng API không được tự đặt / gỡ trạng thái hủy (bỏ qua lý do và nhật ký): chỉ item_cancel / item_restore
create or replace function public.item_off_col() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('anon', 'authenticated') and
     (tg_op = 'INSERT' and new.cancel_at is not null
      or tg_op = 'UPDATE' and (old.cancel_at, old.cancel_by, old.cancel_name, old.cancel_note) is distinct from (new.cancel_at, new.cancel_by, new.cancel_name, new.cancel_note)) then
    raise exception 'Báo hủy / khôi phục chi tiết thực hiện ở Lệnh & In QR';
  end if;
  return new;
end $$;
drop trigger if exists trg_item_off_col on public.items;
create trigger trg_item_off_col before insert or update on public.items for each row execute function public.item_off_col();

-- ---------------------------------------------------------------------------------------------------------------------
-- A2. Hàm phụ
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.item_off(p_id uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.items i where i.id = p_id and i.cancel_at is not null)
$$;

create or replace function public.item_off_msg(i public.items) returns text
language sql stable set search_path = public, pg_temp as $$
  select format('ĐÃ HỦY: %s · LSX %s · Mục %s — báo hủy lúc %s bởi %s. Lý do: %s. Không ghi nhận tiến độ cho chi tiết này.',
    coalesce(nullif(i.part_code, ''), nullif(i.part_name, ''), 'chi tiết'), i.lsx, coalesce(nullif(i.item_no, ''), '(trống)'),
    to_char(i.cancel_at at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM/YYYY'), coalesce(nullif(i.cancel_name, ''), '(không rõ)'),
    coalesce(nullif(i.cancel_note, ''), '(không ghi)'))
$$;

create or replace function public.item_off_chk(p_id uuid) returns void
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare i public.items;
begin
  select * into i from public.items where id = p_id and cancel_at is not null;
  if found then raise exception '%', public.item_off_msg(i); end if;
end $$;

create or replace function public.item_off_js(i public.items) returns jsonb
language sql immutable as $$
  select case when i.cancel_at is null then '{}'::jsonb
              else jsonb_build_object('off', jsonb_build_object('at', i.cancel_at, 'by', i.cancel_name, 'note', i.cancel_note)) end
$$;

-- Người upload LSX = người import đầu tiên trong các chi tiết hiện có của LSX (null = dữ liệu cũ không rõ người upload: chỉ quản trị viên)
create or replace function public.lsx_up(p_lsx text, out uid uuid, out who text) returns record
language sql stable security definer set search_path = public, pg_temp as $$
  select i.imp_by, i.imp_name from public.items i where i.lsx = p_lsx order by coalesce(i.imp_at, i.created_at), i.created_at, i.id limit 1
$$;
create or replace function public.lsx_mine(p_lsx text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or coalesce((select u.uid = auth.uid() from public.lsx_up(p_lsx) u), false)
$$;

-- Vì sao chưa hủy được: prog = có sản lượng, ho = chờ giao nhận, bb = đã vào BBGH, qc = phiếu lỗi đang mở. Rỗng = hủy được
create or replace function public.item_busy(p_id uuid) returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select array_remove(array[
    case when exists (select 1 from public.item_stage_summary z where z.item_id = p_id and z.qty > 0) then 'prog' end,
    case when exists (select 1 from public.handover h where h.item_id = p_id and (h.pend > 0 or h.rcv_qty > 0)) then 'ho' end,
    case when exists (select 1 from public.handover h where h.item_id = p_id and h.bb_qty > 0)
           or exists (select 1 from public.bb_scan b where b.item_id = p_id and b.bb_qty > 0) then 'bb' end,
    case when exists (select 1 from public.qc_ticket q where q.item_id = p_id and q.status = 'open') then 'qc' end], null)
$$;

-- Thông báo lỗi theo khóa dòng của file import. p_po null = import tiến độ (Mã CT có thể trống)
create or replace function public.item_off_key(p_lsx text, p_ino text, p_code text, p_po text default null) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select format('chi tiết đã báo hủy lúc %s bởi %s (%s) — khôi phục ở Lệnh & In QR › Chi tiết hủy nếu cần',
                to_char(i.cancel_at at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM/YYYY'), coalesce(nullif(i.cancel_name, ''), '?'), i.cancel_note)
    from public.items i
   where i.cancel_at is not null and i.lsx = p_lsx and i.item_no = p_ino
     and case when p_po is null then p_code = '' or lower(i.part_code) = lower(p_code) else i.part_code = p_code and i.po = p_po end
   limit 1
$$;

-- Chặn ở tầng bảng: mọi đường ghi (app mới, app cũ, gọi thẳng API) đều bị từ chối khi chi tiết đã hủy
create or replace function public.item_off_guard() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare i public.items;
begin
  if tg_op = 'INSERT' and tg_table_name = 'progress' then
    select * into i from public.items where id = new.item_id for share;      -- chờ lệnh báo hủy đang chạy song song
  elsif tg_op = 'DELETE' then
    select * into i from public.items where id = old.item_id;                 -- xóa dây chuyền: chi tiết không còn -> cho qua
  else
    select * into i from public.items where id = new.item_id;
  end if;
  if i.cancel_at is not null then raise exception '%', public.item_off_msg(i); end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
drop trigger if exists trg_item_off on public.progress;
create trigger trg_item_off before insert or delete or update of qty on public.progress
  for each row execute function public.item_off_guard();
drop trigger if exists trg_item_off on public.handover;
create trigger trg_item_off before insert or delete on public.handover
  for each row execute function public.item_off_guard();
drop trigger if exists trg_item_off_upd on public.handover;
create trigger trg_item_off_upd before update on public.handover
  for each row when ((old.qty, old.conf_qty, old.rcv_qty, old.ret_qty, old.bb_qty) is distinct from (new.qty, new.conf_qty, new.rcv_qty, new.ret_qty, new.bb_qty))
  execute function public.item_off_guard();
drop trigger if exists trg_item_off on public.bb_scan;
create trigger trg_item_off before insert or delete or update of bb_qty on public.bb_scan
  for each row execute function public.item_off_guard();

-- ---------------------------------------------------------------------------------------------------------------------
-- C1. Sổ sản lượng theo ngày (ghi thêm, không sửa): còn lại khi LSX chuyển Lịch sử; hoàn tác / xóa thì ghi trừ
-- ---------------------------------------------------------------------------------------------------------------------
create table if not exists public.prog_day (
  id    bigint generated always as identity primary key,
  d     date not null,
  stage text not null,
  q     numeric not null
);
create index if not exists prog_day_d_idx on public.prog_day (d);
alter table public.prog_day enable row level security;
revoke all on public.prog_day from public, anon, authenticated;
insert into public.prog_day (d, stage, q)
select (p.created_at at time zone 'Asia/Ho_Chi_Minh')::date, p.stage, sum(p.qty) from public.progress p
 where p.created_at >= now() - interval '60 days' and not exists (select 1 from public.prog_day) group by 1, 2;

create or replace function public.prog_day_tg() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    insert into public.prog_day (d, stage, q)
    select (coalesce(n.created_at, now()) at time zone 'Asia/Ho_Chi_Minh')::date, n.stage, sum(n.qty) from new_rows n group by 1, 2;
    if random() < 0.005 then delete from public.prog_day where d < public.v8_today() - 60; end if;
  else                                     -- chi tiết còn = hoàn tác; chi tiết không còn = chuyển Lịch sử / xóa (xem items_delete)
    insert into public.prog_day (d, stage, q)
    select (o.created_at at time zone 'Asia/Ho_Chi_Minh')::date, o.stage, -sum(o.qty) from old_rows o
     where exists (select 1 from public.items i where i.id = o.item_id) group by 1, 2;
  end if;
  return null;
end $$;
drop trigger if exists trg_prog_day_ins on public.progress;
create trigger trg_prog_day_ins after insert on public.progress referencing new table as new_rows
  for each statement execute function public.prog_day_tg();
drop trigger if exists trg_prog_day_del on public.progress;
create trigger trg_prog_day_del after delete on public.progress referencing old table as old_rows
  for each statement execute function public.prog_day_tg();

create or replace function public.prog_day_rename() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin update public.prog_day set stage = new.name where stage = old.name; return null; end $$;
drop trigger if exists trg_prog_day_rename on public.stages;
create trigger trg_prog_day_rename after update of name on public.stages
  for each row when (old.name is distinct from new.name) execute function public.prog_day_rename();

-- p_sign = -1: bỏ sản lượng của các chi tiết khỏi sổ (khi xóa chi tiết)
create or replace function public.prog_day_move(p_ids uuid[], p_sign int) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.prog_day (d, stage, q)
  select (p.created_at at time zone 'Asia/Ho_Chi_Minh')::date, p.stage, p_sign * sum(p.qty) from public.progress p
   where p.item_id = any(p_ids) and p.created_at >= now() - interval '60 days' group by 1, 2
$$;

-- ---------------------------------------------------------------------------------------------------------------------
-- A3. Sửa các hàm đang chạy: bỏ chi tiết đã hủy (thay chuỗi trong định nghĩa hiện hành, thiếu đoạn cần sửa thì dừng)
-- ---------------------------------------------------------------------------------------------------------------------
do $$ declare d text; r record;
begin
  for r in select * from (values
    -- tổng hợp
    (2, 'public.isum_refresh(uuid[])', 'if p_ids is null then', 'delete from public.item_sum s using public.items i where i.id = s.item_id and i.cancel_at is not null and (p_ids is null or s.item_id = any(p_ids));' || chr(10) || '  if p_ids is null then'),
    (3, 'public.isum_refresh(uuid[])', 'array(select id from public.items order by 1)', 'array(select id from public.items where cancel_at is null order by 1)'),
    (4, 'public.isum_refresh(uuid[])', 'where i.id = u)', 'where i.id = u and i.cancel_at is null)'),
    (5, 'public.isum_from_items()', '(o.lsx, o.po,', '(o.cancel_at is null, o.lsx, o.po,'),
    (6, 'public.isum_from_items()', '(n.lsx, n.po,', '(n.cancel_at is null, n.lsx, n.po,'),
    (7, 'public.lsx_summary_from_items()', '(o.lsx, o.qty_required,', '(o.cancel_at is null, o.lsx, o.qty_required,'),
    (8, 'public.lsx_summary_from_items()', '(n.lsx, n.qty_required,', '(n.cancel_at is null, n.lsx, n.qty_required,'),
    (9, 'public.lsx_summary_refresh(text[])', 'array(select distinct lsx from public.items order by 1)', 'array(select distinct lsx from public.items where cancel_at is null order by 1)'),
    (10, 'public.lsx_summary_refresh(text[])', 'where i.lsx = s.lsx)', 'where i.lsx = s.lsx and i.cancel_at is null)'),
    (11, 'public.lsx_summary_refresh(text[])', 'from public.items i where i.lsx = any(p_lsx)', 'from public.items i where i.lsx = any(p_lsx) and i.cancel_at is null'),
    -- hủy nốt phần chưa xong thì LSX tính xong từ lúc hủy (không chuyển Lịch sử ngay trong đêm đó)
    (12, 'public.lsx_summary_refresh(text[])', 'coalesce((select max(p.created_at) from public.progress p join public.items x on x.id = p.item_id where x.lsx = pl.lsx), now())',
         'coalesce(greatest((select max(p.created_at) from public.progress p join public.items x on x.id = p.item_id where x.lsx = pl.lsx and x.cancel_at is null), (select max(x.cancel_at) from public.items x where x.lsx = pl.lsx)), now())'),
    -- Lịch sử: chỉ chi tiết không hủy
    (13, 'public.archive_lsx_core(text, boolean, boolean, uuid)', 'where p_lsx is null or lsx = p_lsx) x', 'where (p_lsx is null or lsx = p_lsx) and cancel_at is null) x'),
    (14, 'public.archive_lsx_core(text, boolean, boolean, uuid)', 'where i.lsx = x.lsx and (', 'where i.lsx = x.lsx and i.cancel_at is null and ('),
    (15, 'public.archive_lsx_core(text, boolean, boolean, uuid)', 'where x.lsx = l)', 'where x.lsx = l and x.cancel_at is null)'),
    (16, 'public.archive_lsx_core(text, boolean, boolean, uuid)', 'where i.lsx = l group by i.lsx', 'where i.lsx = l and i.cancel_at is null group by i.lsx'),
    (17, 'public.archive_completed_lsx(text)', 'where x.lsx = i.lsx)', 'where x.lsx = i.lsx and x.cancel_at is null)'),
    (18, 'public.archive_completed_lsx(text)', 'where (p_lsx is null or i.lsx = p_lsx)', 'where (p_lsx is null or i.lsx = p_lsx) and i.cancel_at is null'),
    (19, 'public.archive_completed_lsx(text)', 'where j.lsx = i.lsx and (', 'where j.lsx = i.lsx and j.cancel_at is null and ('),
    (20, 'public.items_delete(uuid[], boolean)', 'delete from public.items where id = any(p_ids);', 'perform public.prog_day_move(array(select id from public.items where id = any(p_ids)), -1);' || chr(10) || '    delete from public.items where id = any(p_ids);'),
    -- chuyển giao, BBGH, chuông
    (21, 'public.ho_list(text, text, text, text, int)', 'where h.ret_seen = false and (adm or h.from_stage = any(sc)) and (vstg', 'where h.ret_seen = false and i.cancel_at is null and (adm or h.from_stage = any(sc)) and (vstg'),
    (22, 'public.ho_counts()', 'where i.id = h.item_id)', 'where i.id = h.item_id and i.cancel_at is null)'),
    (23, 'public.notif_summary()', 'where i.id = h.item_id)', 'where i.id = h.item_id and i.cancel_at is null)'),
    (24, 'public.notif_summary()', 'q.status = ''open''', 'q.status = ''open'' and not public.item_off(q.item_id)'),
    (25, 'public.bb_pending(text, text, int)', 'from w join public.items i on i.id = w.item_id', 'from w join public.items i on i.id = w.item_id and i.cancel_at is null'),
    (26, 'public.bb_list(text, text, int)', 'from k join public.items i on i.id = k.item_id', 'from k join public.items i on i.id = k.item_id and i.cancel_at is null'),
    (27, 'public.v8_bb_pending(text)', 'where i.lsx = p_lsx and h.bbable > 0', 'where i.lsx = p_lsx and i.cancel_at is null and h.bbable > 0'),
    (28, 'public.purge_hidden_handover(boolean)', 'from public.items where id = h.item_id;', 'from public.items where id = h.item_id and cancel_at is null;'),
    -- danh sách đọc thẳng bảng chi tiết
    (29, 'public.cn_items(text[], text[])', 'where i.lsx = any(p_lsx)', 'where i.cancel_at is null and i.lsx = any(p_lsx)'),
    (30, 'public.cn_lsx_list()', 'from public.items i group by i.lsx', 'from public.items i where i.cancel_at is null group by i.lsx'),
    (31, 'public.nest_imp(text[])', 'where i.lsx = any(p_lsx)', 'where i.cancel_at is null and i.lsx = any(p_lsx)'),
    (32, 'public.lsx_items(text)', 'where i.lsx = p_lsx and (adm', 'where i.lsx = p_lsx and i.cancel_at is null and (adm'),
    (33, 'public.syn_lsx(text, text, text, int)', 'from public.items where lsx = l)', 'from public.items where lsx = l and cancel_at is null)'),
    (34, 'public.prog_tpl(text, text[], int)', 'where i.lsx = any(array(', 'where i.cancel_at is null and i.lsx = any(array('),
    -- import
    (35, 'public.prog_imp_check(text, jsonb)', 'where i.lsx = l and i.item_no = ino and', 'where i.cancel_at is null and i.lsx = l and i.item_no = ino and'),
    (36, 'public.prog_imp_check(text, jsonb)', 'if cnt = 0 then m := format(', 'if cnt = 0 and public.item_off_key(l, ino, pc) is not null then m := public.item_off_key(l, ino, pc);' || chr(10) || '      elsif cnt = 0 then m := format('),
    (37, 'public.import_items(jsonb, text)', 'if m is not null then', 'if m is null and p_mode <> ''skip'' then m := public.item_off_key(k_lsx, k_ino, public.v8_trim(e ->> ''part_code''), public.v8_trim(e ->> ''po'')); end if;' || chr(10) || '    if m is not null then'),
    (38, 'public.import_bom(jsonb, text)', 'raise exception ''%'', format(''LSX %s đã có trong hệ thống (đã upload', 'if not exists (select 1 from public.items i where i.lsx = h.lsx and i.cancel_at is null) then raise exception ''LSX % đã báo hủy toàn bộ — không import trùng. Cần chạy lại thì khôi phục ở Lệnh & In QR › Chi tiết hủy.'', h.lsx; end if;' || chr(10) || '    raise exception ''%'', format(''LSX %s đã có trong hệ thống (đã upload'),
    -- quét tem
    (39, 'public.resolve_scan(text, text)', 'jsonb_build_object(''ok'', false, ''err'', e);', 'jsonb_build_object(''ok'', false, ''err'', e) || case when e like ''ĐÃ HỦY%'' then ''{"off": true}''::jsonb else ''{}''::jsonb end;'),
    (40, 'public.check_scan(text)', 'jsonb_build_object(''ok'', false, ''err'', e);', 'jsonb_build_object(''ok'', false, ''err'', e) || case when e like ''ĐÃ HỦY%'' then ''{"off": true}''::jsonb else ''{}''::jsonb end;'),
    -- kiểm soát chất lượng: phiếu đang mở / lô chờ kiểm của chi tiết đã hủy được đóng băng (ẩn, không xử lý), khôi phục thì hiện lại
    (41, 'public.qc_match(public.qc_ticket, public.qc_flt)', 'select (f.allv or t.stage = any(f.sc))', 'select not (t.status = ''open'' and public.item_off(t.item_id)) and (f.allv or t.stage = any(f.sc))'),
    (42, 'public.qc_kpi(jsonb)', 'and t.status <> ''deleted''', 'and t.status <> ''deleted'' and not (t.status = ''open'' and public.item_off(t.item_id))'),
    (43, 'public.qc_lock(bigint)', 'return t;', 'perform public.item_off_chk(t.item_id);' || chr(10) || '  return t;'),
    (44, 'public.qc_lot_rows(text[], timestamptz, timestamptz)', 'where p.qty > 0 and p.created_at >= p_from', 'where p.qty > 0 and not exists (select 1 from public.items c where c.id = p.item_id and c.cancel_at is not null) and p.created_at >= p_from'),
    (45, 'public.qc_lot_get(jsonb)', 'join public.items i on i.id = pg.item_id', 'join public.items i on i.id = pg.item_id and i.cancel_at is null'),
    (46, 'public.qc_item(uuid)', 'select * into i from public.items where id = p_item;', 'perform public.item_off_chk(p_item);' || chr(10) || '  select * into i from public.items where id = p_item;'),
    (47, 'public.qc_item_ok(uuid, text, int, text)', 'select * into i from public.items where id = p_item;', 'perform public.item_off_chk(p_item);' || chr(10) || '  select * into i from public.items where id = p_item;'),
    (48, 'public.qc_create(jsonb)', 'begin vi := coalesce(', 'perform public.item_off_chk(i.id);' || chr(10) || '  begin vi := coalesce('),
    (49, 'public.qc_lot_ok_item(uuid, text, text)', 'if not public.qc_can_edit(p_stage) then', 'perform public.item_off_chk(p_item);' || chr(10) || '  if not public.qc_can_edit(p_stage) then'),
    -- vai trò Quản lý / KSCL: báo hủy đi cùng quyền “Nhập lệnh sản xuất”
    (50, 'public.rr_ctx_key()', 'when f = ''items_delete'' then ''delete''', 'when f in (''item_cancel'', ''item_restore'') then ''import''' || chr(10) || '      when f = ''items_delete'' then ''delete''')
  ) z(o, f, a, b) order by z.o loop
    if to_regprocedure(r.f) is null then raise exception 'Thiếu hàm %', r.f; end if;
    d := pg_get_functiondef(to_regprocedure(r.f));
    if strpos(d, r.b) > 0 then continue; end if;
    if strpos(d, r.a) = 0 then raise exception 'Không tìm thấy đoạn cần sửa trong % (%)', r.f, r.a; end if;
    execute replace(d, r.a, r.b);
  end loop;

  -- isum_refresh_off: bản soi gương của isum_refresh cho chi tiết đã hủy; isum_refresh gọi nó trước
  d := pg_get_functiondef('public.isum_refresh(uuid[])'::regprocedure);
  if strpos(d, 'isum_refresh_off') = 0 then
    execute replace(replace(replace(replace(replace(d, 'public.isum_refresh(', 'public.isum_refresh_off('), 'public.item_sum', 'public.item_sum_off'),
      'cancel_at is not null', 'cancel_at is @@'), 'cancel_at is null', 'cancel_at is not null'), 'cancel_at is @@', 'cancel_at is null');
    execute replace(d, 'delete from public.item_sum s using', 'perform public.isum_refresh_off(p_ids);' || chr(10) || '  delete from public.item_sum s using');
  end if;

  -- data_page_off = data_page + dòng đã hủy (kèm khóa "off")
  d := pg_get_functiondef('public.v81_data_rows_o(uuid[], boolean, text[], date)'::regprocedure);
  if strpos(d, 'public.v81_rem(x,') = 0 or strpos(d, 'public.v19_imp(i) ||') = 0 then raise exception 'v81_data_rows_o khác bản 0013'; end if;
  execute replace(replace(replace(replace(d, 'public.v81_data_rows_o(', 'public.v81_data_rows_c('), 'public.item_sum x', '(select * from public.item_sum union all select * from public.item_sum_off) x'),
    'public.v81_rem(x,', 'public.v81_rem(row(x.*)::public.item_sum,'), 'public.v19_imp(i) ||', 'public.v19_imp(i) || public.item_off_js(i) || jsonb_build_object(''cx'', public.lsx_mine(i.lsx)) ||');
  d := pg_get_functiondef('public.data_page(jsonb, text, int)'::regprocedure);
  if strpos(d, 'public.item_sum x') = 0 or strpos(d, 'public.v81_data_rows_o(') = 0 then raise exception 'data_page khác bản 0013'; end if;
  if strpos(d, 'select y.item_id, y.lsx, y.sts from (') = 0 or strpos(d, 'select x.item_id, x.lsx, public.v81_dstp(') = 0 or strpos(d, 'from rd where c.dl is null or dlv = c.dl)') = 0
     or strpos(d, 'from rd where c.st is null or c.st = any(sts)) z)') = 0 or strpos(d, '''total'', (select count(*) from rd where (c.st') = 0 then raise exception 'data_page khác bản 0013'; end if;
  d := replace(replace(replace(d, 'public.data_page(', 'public.data_page_off('), 'public.item_sum x', 'public.item_sum_all x'),
    'public.v81_data_rows_o(', 'public.v81_data_rows_c(');
  -- bộ đếm trạng thái chỉ tính chi tiết đang sản xuất; n_off = số dòng đã hủy trong kết quả
  d := replace(replace(d, 'select y.item_id, y.lsx, y.sts from (', 'select y.item_id, y.lsx, y.sts, y.off from ('), 'select x.item_id, x.lsx, public.v81_dstp(', 'select x.item_id, x.lsx, x.off, public.v81_dstp(');
  d := replace(d, 'from rd where c.dl is null or dlv = c.dl)', 'from rd where not off and (c.dl is null or dlv = c.dl))');
  d := replace(d, 'from rd where c.st is null or c.st = any(sts)) z)', 'from rd where not off and (c.st is null or c.st = any(sts))) z)');
  -- bộ lọc dòng hủy: p_f.off = hide (ẩn) / only (chỉ dòng hủy); bỏ trống = hiện tại chỗ
  if strpos(d, 'fi text[]; td date') = 0 or strpos(d, 'fi := public.v19_fimp(p_f);') = 0 or strpos(d, 'where (c.adm or x.stg && c.sc)') = 0 then raise exception 'data_page khác bản 0013'; end if;
  d := replace(d, 'fi text[]; td date', 'fi text[]; om text := nullif(p_f ->> ''off'', ''''); td date');
  d := replace(d, 'fi := public.v19_fimp(p_f);', 'fi := public.v19_fimp(p_f);' || chr(10) || '  if om not in (''hide'', ''only'') then raise exception ''Tham số không hợp lệ: off = % (chỉ nhận hide, only)'', om; end if;');
  d := replace(d, 'where (c.adm or x.stg && c.sc)', 'where (om is null or x.off = (om = ''only'')) and (c.adm or x.stg && c.sc)');
  execute replace(d, '''total'', (select count(*) from rd where (c.st', '''n_off'', (select count(*) from rd where off and (c.st is null or c.st = any(sts)) and (c.dl is null or dlv = c.dl)), ''total'', (select count(*) from rd where (c.st');

  -- v81_resolve: tìm trong chi tiết đang sản xuất trước; không có mới xét chi tiết đã hủy để báo đúng lý do
  if to_regprocedure('public.v81_resolve_on(text)') is null then
    d := pg_get_functiondef('public.v81_resolve(text)'::regprocedure);
    if strpos(d, 'public.items i') = 0 then raise exception 'v81_resolve khác bản 0002'; end if;
    execute replace(d, 'public.v81_resolve(', 'public.v81_resolve_all(');
    execute replace(replace(d, 'public.v81_resolve(', 'public.v81_resolve_on('), 'public.items i', 'public.items_on i');
  end if;
end $$;

create or replace function public.v81_resolve(p_code text, out iid uuid, out err text) returns record
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare x uuid; e2 text; i public.items;
begin
  select r.iid, r.err into iid, err from public.v81_resolve_on(p_code) r;
  if err is null or not exists (select 1 from public.items where cancel_at is not null) then return; end if;
  select r.iid, r.err into x, e2 from public.v81_resolve_all(p_code) r;
  if e2 is null and x is not null then
    select * into i from public.items where id = x;
    if i.cancel_at is not null then iid := null; err := public.item_off_msg(i); end if;
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- A4. Báo hủy / khôi phục
-- ---------------------------------------------------------------------------------------------------------------------
-- p_ids: chi tiết; p_lsx: mọi chi tiết đang sản xuất của LSX. p_apply = false: chỉ xem trước (không cần lý do).
-- Trả về: n = số hủy được, ids = các chi tiết đó, busy = số bị chặn vì đã phát sinh (why = lý do), locked = số thuộc LSX người khác upload,
--         rows = tối đa 500 dòng để xem (dòng bị chặn trước), lsx = từng LSX: n hủy / all đang sản xuất.
create or replace function public.item_cancel(p_ids uuid[] default null, p_lsx text[] default null, p_reason text default null, p_apply boolean default false)
returns jsonb language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare rs text := public.v8_trim(p_reason); cand uuid[]; mine text[]; lk uuid[]; bz jsonb; ids uuid[]; n int; res jsonb; who text; bt uuid := gen_random_uuid(); t timestamptz := now();
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  if coalesce(cardinality(p_ids), 0) = 0 and coalesce(cardinality(p_lsx), 0) = 0 then raise exception 'Chưa chọn chi tiết hoặc LSX để báo hủy'; end if;
  if coalesce(cardinality(p_ids), 0) > 5000 or coalesce(cardinality(p_lsx), 0) > 200 then raise exception 'Mỗi lần báo hủy tối đa 5.000 chi tiết hoặc 200 LSX'; end if;
  if p_apply then
    if length(coalesce(rs, '')) < 3 then raise exception 'Nhập lý do hủy (ít nhất 3 ký tự)'; end if;
    if length(rs) > 500 then raise exception 'Lý do hủy tối đa 500 ký tự'; end if;
    -- khóa dòng: lượt quét đang lưu phải xong trước, lượt đến sau bị trigger chặn
    perform 1 from public.items i where (i.id = any(p_ids) or i.lsx = any(p_lsx)) and i.cancel_at is null order by i.id for update;
  end if;
  cand := array(select i.id from public.items i where (i.id = any(p_ids) or i.lsx = any(p_lsx)) and i.cancel_at is null);
  if cardinality(cand) > 5000 then raise exception 'Mỗi lần báo hủy tối đa 5.000 chi tiết (đang chọn %)', cardinality(cand); end if;
  mine := array(select l.lsx from (select distinct i.lsx from public.items i where i.id = any(cand)) l where public.lsx_mine(l.lsx));
  lk   := array(select i.id from public.items i where i.id = any(cand) and not (i.lsx = any(mine)));
  select coalesce(jsonb_object_agg(z.id, to_jsonb(z.w)), '{}'::jsonb) into bz
    from (select u.id, public.item_busy(u.id) as w from unnest(cand) u(id) where not (u.id = any(lk))) z where cardinality(z.w) > 0;
  ids := array(select u.id from unnest(cand) u(id) where not (u.id = any(lk)) and not (bz ? u.id::text));
  n := cardinality(ids);
  select jsonb_build_object('n', n, 'applied', p_apply and n > 0, 'locked', cardinality(lk), 'busy', (select count(*) from jsonb_object_keys(bz)),
    'why', (select coalesce(jsonb_object_agg(z.w, z.c), '{}'::jsonb) from (select w.value as w, count(*) as c from jsonb_each(bz) e cross join lateral jsonb_array_elements_text(e.value) w group by 1) z),
    'ids', to_jsonb(ids),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', y.id, 'lsx', y.lsx, 'item_no', y.item_no, 'part_code', y.part_code, 'part_name', y.part_name, 'qty', y.qty_required,
                      'why', coalesce(bz -> y.id::text, '[]'::jsonb), 'lock', y.id = any(lk)) order by y.o), '[]'::jsonb)
               from (select i.*, row_number() over (order by (i.id = any(ids)), public.v81_nat(i.lsx), public.v81_nat(i.item_no), i.id) as o from public.items i where i.id = any(cand)) y where y.o <= 500),
    'lsx', (select coalesce(jsonb_agg(jsonb_build_object('lsx', g.lsx, 'n', g.n, 'all', g.a, 'up', (select u.who from public.lsx_up(g.lsx) u), 'own', g.lsx = any(mine)) order by public.v81_nat(g.lsx)), '[]'::jsonb)
              from (select i.lsx, count(*) filter (where i.id = any(ids)) as n, count(*) as a from public.items i
                     where i.cancel_at is null and i.lsx in (select distinct y.lsx from public.items y where y.id = any(cand)) group by i.lsx) g))
    into res;
  if not p_apply then return res; end if;
  res := res - 'ids' - 'rows';
  if n = 0 then return res; end if;

  who := public.v81_uname(auth.uid());
  insert into public.item_cancel_log (batch, item_id, lsx, po, item_no, part_code, part_name, order_name, qty, kl_dh, stg, srch, imp_by, imp_name, cancel_at, cancel_by, cancel_name, reason)
  select bt, i.id, i.lsx, i.po, i.item_no, i.part_code, i.part_name, i.order_name, i.qty_required, i.kl_dh, coalesce(x.stg, '{}'), coalesce(x.srch, ''), i.imp_by, i.imp_name, t, auth.uid(), who, rs
    from public.items i left join public.item_sum x on x.item_id = i.id where i.id = any(ids) order by i.lsx, public.v81_nat(i.item_no), i.id;
  update public.items set cancel_at = t, cancel_by = auth.uid(), cancel_name = who, cancel_note = rs where id = any(ids);
  insert into public.sync_deleted (tbl, id) select 'items', u::text from unnest(ids) u;     -- app cũ bỏ dòng khỏi bộ nhớ đệm
  return res || jsonb_build_object('batch', bt);
end $$;

-- Các LSX mình được báo hủy (còn chi tiết đang sản xuất), tối đa 50; p_q tìm theo số LSX / đơn hàng, không phân biệt dấu
create or replace function public.cancel_lsx(p_q text default '') returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare k text := public.v8_norm(public.v8_trim(p_q)); adm boolean := public.is_admin(); me text[]; res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not adm then me := array(select distinct i.lsx from public.items i where i.imp_by = auth.uid()); end if;
  select coalesce(jsonb_agg(jsonb_build_object('lsx', y.lsx, 'n', y.n_items, 'order_name', y.order_name) order by public.v81_nat(y.lsx)), '[]'::jsonb) into res
    from (select z.lsx, z.n_items, z.order_name from public.lsx_summary z
           where (coalesce(k, '') = '' or strpos(public.v8_norm(z.lsx || ' ' || coalesce(z.order_name, '')), k) > 0)
             and (adm or z.lsx = any(me) and public.lsx_mine(z.lsx))
           order by public.v81_nat(z.lsx) limit 50) y;
  return res;
end $$;

-- Khôi phục: người upload LSX hoặc quản trị viên
create or replace function public.item_restore(p_ids uuid[], p_reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare rs text := public.v8_trim(p_reason); cand uuid[]; mine text[]; ids uuid[]; n int; t timestamptz := now();
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  if coalesce(cardinality(p_ids), 0) = 0 then raise exception 'Chưa chọn chi tiết để khôi phục'; end if;
  if cardinality(p_ids) > 5000 then raise exception 'Mỗi lần khôi phục tối đa 5.000 chi tiết'; end if;
  if length(coalesce(rs, '')) < 3 then raise exception 'Nhập lý do khôi phục (ít nhất 3 ký tự)'; end if;
  if length(rs) > 500 then raise exception 'Lý do khôi phục tối đa 500 ký tự'; end if;
  perform 1 from public.items i where i.id = any(p_ids) and i.cancel_at is not null order by i.id for update;
  cand := array(select i.id from public.items i where i.id = any(p_ids) and i.cancel_at is not null);
  mine := array(select l.lsx from (select distinct i.lsx from public.items i where i.id = any(cand)) l where public.lsx_mine(l.lsx));
  ids  := array(select i.id from public.items i where i.id = any(cand) and i.lsx = any(mine)); n := cardinality(ids);
  if n > 0 then
    update public.items set cancel_at = null, cancel_by = null, cancel_name = null, cancel_note = null where id = any(ids);
    update public.item_cancel_log set restore_at = t, restore_by = auth.uid(), restore_name = public.v81_uname(auth.uid()), restore_note = rs
     where item_id = any(ids) and restore_at is null and gone_at is null;
    delete from public.sync_deleted where tbl = 'items' and id = any(array(select u::text from unnest(ids) u));
  end if;
  return jsonb_build_object('n', n, 'locked', cardinality(cand) - n);
end $$;

-- Chi tiết đang hủy bị xóa hoặc LSX chuyển Lịch sử: đóng dòng nhật ký (không khôi phục được nữa)
create or replace function public.item_cancel_gone() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.item_cancel_log l set gone_at = now() from old_rows o
   where o.cancel_at is not null and l.item_id = o.id and l.restore_at is null and l.gone_at is null;
  return null;
end $$;
drop trigger if exists trg_item_cancel_gone on public.items;
create trigger trg_item_cancel_gone after delete on public.items referencing old table as old_rows
  for each statement execute function public.item_cancel_gone();

-- ---------------------------------------------------------------------------------------------------------------------
-- B. Danh sách, KPI, nhật ký. Phạm vi xem: quản trị viên / chi tiết có công đoạn của mình / LSX do mình upload / chi tiết do mình import hoặc báo hủy
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.cancel_rows(p_f jsonb) returns setof public.item_cancel_log
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare f jsonb := coalesce(p_f, '{}'::jsonb); adm boolean := public.is_admin(); sc text[] := coalesce(public.my_stages(), '{}'); me uuid := auth.uid();
        ml text[]; pats text[]; st text; d1 timestamptz; d2 timestamptz;
begin
  if me is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  if jsonb_typeof(f) <> 'object' then raise exception 'Tham số không hợp lệ: p_f (cần đối tượng bộ lọc)'; end if;
  st := coalesce(nullif(f ->> 'st', ''), 'all');
  if st not in ('on', 'restored', 'gone', 'all') then raise exception 'Tham số không hợp lệ: st (on, restored, gone, all)'; end if;
  pats := nullif(array(select public.v81_pat(x) from regexp_split_to_table(coalesce(f ->> 'q', ''), '[,;\n]+') x where public.v8_trim(x) <> ''), '{}');
  begin
    d1 := (nullif(f ->> 'from', '')::date)::timestamp at time zone 'Asia/Ho_Chi_Minh';
    d2 := ((nullif(f ->> 'to', '')::date) + 1)::timestamp at time zone 'Asia/Ho_Chi_Minh';
  exception when others then raise exception 'Tham số không hợp lệ: from / to (YYYY-MM-DD)'; end;
  if not adm then ml := array(select z.lsx from (select distinct x.lsx from public.item_cancel_log x) z where public.lsx_mine(z.lsx)); end if;
  return query select l.* from public.item_cancel_log l
    where (adm or l.stg && sc or l.imp_by = me or l.cancel_by = me or l.lsx = any(ml))
      and case st when 'on' then l.restore_at is null and l.gone_at is null when 'restored' then l.restore_at is not null
                  when 'gone' then l.gone_at is not null else true end
      and (d1 is null or l.cancel_at >= d1) and (d2 is null or l.cancel_at < d2)
      and (nullif(f ->> 'lsx', '') is null or l.lsx = f ->> 'lsx')
      and (pats is null or l.srch like any(pats) or public.v8_norm(concat_ws(E'\n', l.reason, l.cancel_name)) like any(pats));
end $$;

create or replace function public.cancel_js(l public.item_cancel_log) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', l.id, 'batch', l.batch, 'item_id', l.item_id, 'lsx', l.lsx, 'po', l.po, 'item_no', l.item_no, 'part_code', l.part_code,
    'part_name', l.part_name, 'order_name', l.order_name, 'qty', l.qty, 'kl_dh', l.kl_dh,
    'imp_name', l.imp_name, 'cancel_at', l.cancel_at, 'cancel_name', l.cancel_name, 'reason', l.reason,
    'restore_at', l.restore_at, 'restore_name', l.restore_name, 'restore_note', l.restore_note, 'gone_at', l.gone_at,
    'his', l.gone_at is not null and exists (select 1 from public.lsx_history h where h.lsx = l.lsx),
    'st', case when l.restore_at is not null then 'restored' when l.gone_at is not null then 'gone' else 'on' end,
    'own', l.restore_at is null and l.gone_at is null and public.lsx_mine(l.lsx))
$$;

create or replace function public.cancel_page(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 50) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare lim int := least(greatest(coalesce(p_limit, 50), 1), 1000); cur jsonb := public.v81_cur(p_after); ct timestamptz; cid bigint; res jsonb; nxt text; tot int; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  begin ct := (cur ->> 't')::timestamptz; cid := (cur ->> 'i')::bigint;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;
  with r as materialized (
    select l as x, row_number() over (order by l.cancel_at desc, l.id desc) as rn from public.cancel_rows(p_f) l
     where ct is null or (l.cancel_at, l.id) < (ct, cid) order by l.cancel_at desc, l.id desc limit lim + 1)
  select coalesce(jsonb_agg(public.cancel_js(r.x) order by r.rn) filter (where r.rn <= lim), '[]'::jsonb), count(*),
         max(jsonb_build_object('t', (r.x).cancel_at, 'i', (r.x).id)::text) filter (where r.rn = lim)
    into res, n, nxt from r;
  if ct is null then select count(*) into tot from public.cancel_rows(p_f); end if;
  return jsonb_build_object('rows', res, 'next', case when n > lim then nxt end) || case when tot is null then '{}'::jsonb else jsonb_build_object('total', tot) end;
end $$;

create or replace function public.cancel_kpi(p_f jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare d1 date; d2 date; adm boolean := public.is_admin(); sc text[] := coalesce(public.my_stages(), '{}'); me uuid := auth.uid(); act int; res jsonb;
begin
  if me is null then raise exception 'Chưa đăng nhập'; end if;
  begin d2 := coalesce(nullif(p_f ->> 'to', '')::date, public.v8_today()); d1 := coalesce(nullif(p_f ->> 'from', '')::date, d2 - 29);
  exception when others then raise exception 'Tham số không hợp lệ: from / to (YYYY-MM-DD)'; end;
  if d1 > d2 then raise exception 'Từ ngày phải trước Đến ngày'; end if;
  if d2 - d1 > 366 then raise exception 'Khoảng thời gian tối đa 366 ngày — thu hẹp Từ ngày / Đến ngày'; end if;
  select count(*) into act from public.item_sum x where adm or x.stg && sc or exists (select 1 from public.items i where i.id = x.item_id and i.imp_by = me);
  with v as materialized (select * from public.cancel_rows('{}'::jsonb)
  ), o as materialized (select * from v where restore_at is null and gone_at is null
  ), p as materialized (select *, (cancel_at at time zone 'Asia/Ho_Chi_Minh')::date as d from v
                         where cancel_at >= d1::timestamp at time zone 'Asia/Ho_Chi_Minh' and cancel_at < (d2 + 1)::timestamp at time zone 'Asia/Ho_Chi_Minh'
  ), q as materialized (select (restore_at at time zone 'Asia/Ho_Chi_Minh')::date as d from v
                         where restore_at >= d1::timestamp at time zone 'Asia/Ho_Chi_Minh' and restore_at < (d2 + 1)::timestamp at time zone 'Asia/Ho_Chi_Minh')
  select jsonb_build_object('from', d1, 'to', d2,
    'on', (select count(*) from o), 'on_qty', (select coalesce(sum(qty), 0) from o), 'on_kl', (select coalesce(sum(kl_dh), 0) from o),
    'on_lsx', (select count(distinct lsx) from o),
    'on_full', (select count(*) from (select distinct lsx from o) z where not exists (select 1 from public.items i where i.lsx = z.lsx and i.cancel_at is null)),
    'rate', (select case when count(*) + act > 0 then round(100.0 * count(*) / (count(*) + act), 1) end from o),
    'n', (select count(*) from p), 'n_lsx', (select count(distinct lsx) from p), 'n_batch', (select count(distinct batch) from p),
    'restored', (select count(*) from q),
    'days', (select jsonb_agg(jsonb_build_object('d', g::date, 'n', (select count(*) from p where p.d = g::date), 'r', (select count(*) from q where q.d = g::date)) order by g)
               from generate_series(d1::timestamp, d2::timestamp, interval '1 day') g),
    'top_lsx', coalesce((select jsonb_agg(jsonb_build_object('k', lsx, 'n', n) order by n desc, lsx) from (select lsx, count(*) as n from p group by lsx order by 2 desc, 1 limit 5) z), '[]'::jsonb),
    'top_reason', coalesce((select jsonb_agg(jsonb_build_object('k', k, 'n', n) order by n desc, k)
                              from (select min(reason) as k, count(*) as n from p group by public.v8_norm(reason) order by 2 desc, 1 limit 5) z), '[]'::jsonb),
    'top_who', coalesce((select jsonb_agg(jsonb_build_object('k', k, 'n', n) order by n desc, k)
                           from (select coalesce(nullif(cancel_name, ''), '?') as k, count(*) as n from p group by 1 order by 2 desc, 1 limit 5) z), '[]'::jsonb))
    into res;
  return res;
end $$;

-- Nhật ký một chi tiết: import, các lần báo hủy / khôi phục, rời hệ thống
create or replace function public.cancel_get(p_item uuid) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare l public.item_cancel_log; res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select x.* into l from public.cancel_rows('{}'::jsonb) x where x.item_id = p_item order by x.id desc limit 1;
  if not found then raise exception 'Không có nhật ký báo hủy của chi tiết này, hoặc chi tiết ngoài phạm vi của bạn'; end if;
  select public.cancel_js(l) || jsonb_build_object(
    'batch_n', (select count(*) from public.item_cancel_log b where b.batch = l.batch),
    'log', (select jsonb_agg(z.j order by z.at, z.o) from (
       select coalesce(i.imp_at, i.created_at) as at, 0 as o, jsonb_build_object('a', 'import', 'at', coalesce(i.imp_at, i.created_at), 'by', i.imp_name) as j
         from public.items i where i.id = p_item
       union all
       select b.cancel_at, 1, jsonb_build_object('a', 'cancel', 'at', b.cancel_at, 'by', b.cancel_name, 'note', b.reason)
         from public.item_cancel_log b where b.item_id = p_item
       union all
       select b.restore_at, 2, jsonb_build_object('a', 'restore', 'at', b.restore_at, 'by', b.restore_name, 'note', b.restore_note)
         from public.item_cancel_log b where b.item_id = p_item and b.restore_at is not null
       union all
       select b.gone_at, 3, jsonb_build_object('a', 'gone', 'at', b.gone_at, 'his', exists (select 1 from public.lsx_history h where h.lsx = b.lsx))
         from public.item_cancel_log b where b.item_id = p_item and b.gone_at is not null) z))
    into res;
  return res;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- C2. Tổng quan: sản lượng 14 ngày, 5 công đoạn chậm nhất (trong phạm vi công đoạn được xem)
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.ovw_stats(p_stage text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; ss text[]; stg text := nullif(public.v8_trim(p_stage), ''); td date := public.v8_today();
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  adm := public.is_admin();
  ss := case when adm then array(select name from public.stages) else coalesce(public.my_stages(), '{}') end;
  if stg is not null then
    if not (stg = any(ss)) then raise exception 'Bạn chưa được phân công đoạn %', stg; end if;
    ss := array[stg];
  end if;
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
-- Quyền gọi
-- ---------------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['item_off(uuid)', 'item_off_msg(public.items)', 'item_off_chk(uuid)', 'item_off_js(public.items)', 'item_off_key(text, text, text, text)',
    'item_off_guard()', 'item_off_col()', 'lsx_up(text)', 'lsx_mine(text)', 'item_busy(uuid)', 'prog_day_tg()', 'prog_day_rename()', 'prog_day_move(uuid[], int)', 'isum_refresh_off(uuid[])', 'v81_data_rows_c(uuid[], boolean, text[], date)',
    'v81_resolve(text)', 'v81_resolve_on(text)', 'v81_resolve_all(text)', 'item_cancel_gone()', 'cancel_rows(jsonb)', 'cancel_js(public.item_cancel_log)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['item_cancel(uuid[], text[], text, boolean)', 'item_restore(uuid[], text)', 'cancel_page(jsonb, text, int)', 'cancel_kpi(jsonb)',
    'cancel_get(uuid)', 'cancel_lsx(text)', 'data_page_off(jsonb, text, int)', 'ovw_stats(text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0018$;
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
