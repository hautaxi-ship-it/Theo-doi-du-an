-- =====================================================================
-- 0012_qc · nguồn: sql/supabase_patch_qc.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0012 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0012'; nm text := 'qc'; old text;
  b text := $m0012$
-- =====================================================================
-- V18 · KIỂM SOÁT CHẤT LƯỢNG (QC) + QUYỀN THAO TÁC CHO VAI TRÒ HẠN CHẾ · Baocaotiendo SG · 15/12/2026
-- Chạy SAU 0011 (cn_v16) — migration 0012. Một giao dịch, chạy lại an toàn (migration bỏ qua khi đã chạy).
--
-- A. Vai trò hạn chế (Quản lý 'manager', Kiểm soát chất lượng 'qc'): trigger mức câu lệnh mgr_block (0006) nay áp dụng cho CẢ HAI
--    và bỏ chặn ĐÚNG thao tác được quản trị tích ở Nhân sự › Phân quyền › "Được thực hiện" (profiles.perms.acts, chỉ giá trị true
--    tường minh; Quản lý: print mặc định có như cũ). Thao tác được nhận ra theo HÀM RPC ngoài cùng đang chạy (PG_CONTEXT):
--      import  : import_items + ghi trực tiếp bảng items (thêm / sửa chi tiết, sửa hàng loạt — PostgREST)
--      delete  : items_delete          bbgh : make_bbgh, make_bbgh_scan, bbgh_doc_update
--      ho      : receive_handovers, confirm_handovers, return_handovers, report_received, ack_handovers
--      scan    : save_scans, undo_scan    print / cn : không ghi gì (chỉ giao diện / cn_can)
--      qc      : các hàm qc_* (tự kiểm quyền bên trong)
--    Mọi đường khác (Nhân sự, Thiết lập: stages / processes / app_settings, cấu hình công nghệ máy cn_config, Lịch sử…) LUÔN chặn.
--    bbgh_edit_block / bbgh_doc_update: Quản lý được sửa thông tin BBGH khi có quyền bbgh. cn_cfg_can: không bao giờ cho vai trò hạn chế.
-- B. Vai trò 'qc': công đoạn gán như nhân viên (my_stages = công đoạn được gán / nhóm). Mặc định: Tổng quan, Scan kiểm tra (ghi lỗi),
--    Ký E-Sign (chỉ ký hồ sơ được giao — không tạo / hủy), tab Kiểm soát chất lượng. Không quét tiến độ / sửa lệnh trừ khi được tích.
-- C. Phiếu lỗi qc_ticket + nhật ký qc_log + Storage riêng tư 'qc' (t/<id phiếu>/<uuid>.<jpg|png|webp|pdf>, ≤ 5 MB, ≤ 3 tệp / phiếu).
--    GHI LỖI q ở bước (X, lần v): q ≤ lũy kế X. Trừ tiến độ X bằng MỘT dòng progress âm (−q) — các trigger sẵn có tự cập nhật
--    item_stage_summary → item_sum / lsx_summary (như "Trả lại" của app cũ). Phần thu hồi theo thứ tự:
--      1. phần CHƯA CHUYỂN của X = lũy kế − Σ(qty − ret_qty) các lô chuyển giao từ X − số đã lập BBGH ở X
--      2. lô chuyển giao từ X đang CHỜ XÁC NHẬN (mới nhất trước): ret_qty += t (ret_seen giữ nguyên, nhật ký 'qc')
--      3. phần ĐÃ NHẬN CHƯA BÁO ở công đoạn sau (trừ phần đã lập BBGH): rcv_qty −= t, ret_qty += t
--      còn thiếu → CHẶN: công đoạn sau đã báo tiến độ trên số đó ("cần ghi lỗi ở công đoạn <sau>") hoặc đã lập BBGH.
--    ĐÃ SỬA ĐẠT: cộng lại đúng q cho X (dòng progress dương, không tự sinh lô); phần từng thu hồi từ lô chuyển giao được chuyển
--      lại thành LÔ MỚI chờ công đoạn sau xác nhận (không khôi phục lô cũ). Chặn nếu X đã báo bù làm vượt SL/ĐH.
--    LOẠI BỎ (phế): giữ số đã trừ — công đoạn X làm bù. XÓA (chỉ phiếu đang mở): khôi phục như Đã sửa. HOÀN TÁC: Đã sửa / Loại bỏ →
--      Đang mở (Đã sửa: trừ lại q theo đúng thứ tự thu hồi). Sửa phiếu đang mở: đổi SL thì trừ / cộng phần chênh.
--    Bắt buộc lý do: sửa đạt / loại bỏ / xóa / hoàn tác. Nhật ký: thời gian, người, hành động, trước / sau, từng phần thu hồi.
-- D. Quyền: GHI / XỬ LÝ = quản trị hoặc QC được gán công đoạn bị lỗi. XEM = quản trị, mọi QC, tài khoản có công đoạn đó trong
--    phạm vi (Quản lý: mọi công đoạn). Nhãn ĐẠT / LỖI ở Scan kiểm tra: mọi người (qc_item).
-- E. App cũ /cu/ KHÔNG biết vai trò 'qc' (coi như nhân viên): máy chủ vẫn chặn mọi ghi ngoài quyền — QC chỉ nên dùng bản mới.
-- =====================================================================

do $$ begin
  if to_regprocedure('public.is_manager()') is null or to_regprocedure('public.my_stages_base()') is null then
    raise exception 'Chưa chạy bản vá vai trò Quản lý (0006). Chạy SG_migrate_v18.sql đầy đủ.';
  end if;
  if to_regclass('public.esign_req') is null or to_regprocedure('public.bbgh_edit_block(public.bbgh_log)') is null then
    raise exception 'Chưa chạy bản vá E-Sign / bản chụp BBGH (0007, 0010). Chạy SG_migrate_v18.sql đầy đủ.';
  end if;
  if to_regclass('storage.objects') is null or to_regclass('storage.buckets') is null then
    raise exception 'Chưa có Supabase Storage (storage.objects / storage.buckets). Bật Storage cho project rồi chạy lại.';
  end if;
end $$;

-- 1. Vai trò 'qc' ---------------------------------------------------------------------------------------------------
do $$ declare c record;
begin
  for c in select con.conname from pg_constraint con
            where con.conrelid = 'public.profiles'::regclass and con.contype = 'c'
              and pg_get_constraintdef(con.oid) ilike '%role%'
  loop execute format('alter table public.profiles drop constraint %I', c.conname); end loop;
  alter table public.profiles add constraint profiles_role_check check (role in ('admin', 'user', 'manager', 'qc'));
end $$;

create or replace function public.is_qc() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists(select 1 from public.profiles where id = auth.uid() and role = 'qc' and not locked)
$$;
-- vai trò hạn chế (Quản lý hoặc QC)
create or replace function public.is_ro() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists(select 1 from public.profiles where id = auth.uid() and role in ('manager', 'qc') and not locked)
$$;
-- vai trò hạn chế đã được quản trị tích quyền thao tác k (chỉ true tường minh; Quản lý: In QR mặc định có). cncfg: không bao giờ.
create or replace function public.rr_perm(k text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((
    select k <> 'cncfg' and coalesce(case when jsonb_typeof(p.perms -> 'acts' -> k) = 'boolean' then (p.perms -> 'acts' ->> k)::boolean end,
                                     p.role = 'manager' and k = 'print')
      from public.profiles p where p.id = auth.uid() and p.role in ('manager', 'qc') and not p.locked), false)
$$;
revoke all on function public.is_qc(), public.is_ro(), public.rr_perm(text) from public, anon;
grant execute on function public.is_qc(), public.is_ro(), public.rr_perm(text) to authenticated;

-- Thao tác của hàm RPC ngoài cùng đang chạy: null = câu lệnh trực tiếp (PostgREST), '-' = hàm không thuộc thao tác cấp được
create or replace function public.rr_ctx_key() returns text
language plpgsql stable set search_path = public, pg_temp as $$
declare s text; m text[]; f text; k text;
begin
  get diagnostics s = pg_context;
  for m in select regexp_matches(s, '(?:^|\n)(?:PL/pgSQL function (?:public\.)?([a-z0-9_]+)\(|SQL function "([a-z0-9_]+)")', 'g') loop
    f := coalesce(m[1], m[2]);
    if f in ('rr_ctx_key', 'mgr_block') then continue; end if;
    k := case
      when f = 'import_items' then 'import'
      when f = 'items_delete' then 'delete'
      when f in ('make_bbgh', 'make_bbgh_scan', 'bbgh_doc_update') then 'bbgh'
      when f in ('receive_handovers', 'confirm_handovers', 'return_handovers', 'report_received', 'ack_handovers') then 'ho'
      when f in ('save_scans', 'undo_scan') then 'scan'
      when f in ('qc_create', 'qc_update', 'qc_resolve', 'qc_delete', 'qc_undo', 'qc_att_add', 'qc_att_del') then 'qc'
      else '-' end;                                   -- dòng sau = hàm ngoài hơn: giữ khóa của hàm ngoài cùng
  end loop;
  return k;
end $$;
revoke all on function public.rr_ctx_key() from public, anon, authenticated;

create or replace function public.rr_act_label(k text) returns text
language sql immutable as $$
  select case k when 'import' then 'Nhập lệnh sản xuất' when 'delete' then 'Xóa lệnh đã chọn' when 'bbgh' then 'Tạo BBGH'
                when 'ho' then 'Xác nhận / trả lại chuyển giao' when 'scan' then 'Báo tiến độ (quét tem)' when 'print' then 'In nhãn QR'
                when 'cn' then 'In công nghệ máy' else null end
$$;

-- Chặn ghi cho vai trò hạn chế, trừ thao tác đã được tích (thay bản 0006)
create or replace function public.mgr_block() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare r text; k text;
begin
  select p.role into r from public.profiles p where p.id = auth.uid() and p.role in ('manager', 'qc') and not p.locked;
  if r is null then return null; end if;
  k := public.rr_ctx_key();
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
revoke all on function public.mgr_block() from public, anon, authenticated;

-- 2. Sửa các kiểm tra "is_manager()" sẵn có (thay chuỗi trong định nghĩa hiện hành — đúng bản mới nhất đang chạy) -----
do $$ declare d text; d2 text; f text; pair text[];
begin
  -- [hàm, chuỗi cũ, chuỗi mới]
  foreach pair slice 1 in array array[
    ['public.bbgh_edit_block(public.bbgh_log)', 'if public.is_manager() then', 'if public.is_manager() and not public.rr_perm(''bbgh'') then'],
    ['public.bbgh_doc_update(bigint, jsonb)',   'if public.is_manager() then', 'if public.is_manager() and not public.rr_perm(''bbgh'') then'],
    ['public.esign_can_create()',               'public.is_manager()', 'public.is_ro()'],
    ['public.esign_create(jsonb)',              'if public.is_manager() then raise exception ''Vai trò Quản lý', 'if public.is_ro() then raise exception ''Vai trò Quản lý / Kiểm soát chất lượng'],
    ['public.esign_cancel(bigint, text)',       'if public.is_manager() then raise exception ''Vai trò Quản lý', 'if public.is_ro() then raise exception ''Vai trò Quản lý / Kiểm soát chất lượng'],
    ['public.esign_get(bigint)',                'and not public.is_manager()', 'and not public.is_ro()'],
    ['public.esign_tab(uuid)',                  'else p.role = ''manager'' end', 'else p.role in (''manager'', ''qc'') end'],
    ['public.esign_tab(uuid)',                  '(p.role = ''manager'' or jsonb_typeof', '(p.role in (''manager'', ''qc'') or jsonb_typeof'],
    ['public.esign_tab(uuid)',                  'or (p.role <> ''manager'' and jsonb_typeof', 'or (p.role not in (''manager'', ''qc'') and jsonb_typeof'],
    ['public.admin_create_user(text, text, text, text, jsonb, text[], text)', 'not in (''admin'', ''user'', ''manager'')', 'not in (''admin'', ''user'', ''manager'', ''qc'')'],
    ['public.admin_create_user(text, text, text, text, jsonb, text[], text)', '(chỉ admin, manager hoặc user)', '(chỉ admin, manager, qc hoặc user)']
  ] loop
    f := pair[1];
    if to_regprocedure(f) is null then raise exception 'Thiếu hàm %', f; end if;
    d := pg_get_functiondef(to_regprocedure(f));
    if strpos(d, pair[3]) > 0 then continue; end if;                     -- đã sửa
    if strpos(d, pair[2]) = 0 then raise exception 'Không tìm thấy đoạn cần sửa trong % (%)', f, pair[2]; end if;
    d2 := replace(d, pair[2], pair[3]);
    execute d2;
  end loop;
end $$;

create or replace function public.cn_cfg_can() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or (not public.is_ro() and public.has_perm('cncfg'))
$$;

-- 3. Phiếu lỗi ------------------------------------------------------------------------------------------------------
create table if not exists public.qc_ticket (
  id           bigint generated always as identity primary key,
  client_id    text unique,
  item_id      uuid references public.items(id) on delete set null,
  lsx          text not null,
  po           text,
  item_no      text,
  part_code    text,
  part_name    text,
  req          numeric not null default 0,
  stage        text not null,
  visit        int not null default 1,
  qty          numeric not null check (qty > 0),
  q_free       numeric not null default 0 check (q_free >= 0),
  q_ho         numeric not null default 0 check (q_ho >= 0),
  dtype        text not null check (length(dtype) between 1 and 120),
  note         text check (note is null or length(note) <= 2000),
  status       text not null default 'open' check (status in ('open', 'fixed', 'scrap', 'deleted')),
  files        jsonb not null default '[]'::jsonb,
  srch         text not null default '',   -- v8_norm(LSX \n PO \n Mục \n Mã CT \n Tên \n Loại lỗi)
  ikey         text collate "C" not null default '',
  created_by   uuid default auth.uid(),
  created_name text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz,
  closed_by    uuid,
  closed_name  text,
  closed_at    timestamptz,
  close_note   text
);
comment on table public.qc_ticket is 'Phiếu lỗi QC (V18). q_free + q_ho = số đang trừ khỏi tiến độ công đoạn (khi open / scrap).';
create index if not exists qc_ticket_new_idx   on public.qc_ticket (created_at desc, id desc);
create index if not exists qc_ticket_ikey_idx  on public.qc_ticket (ikey, id);
create index if not exists qc_ticket_stage_idx on public.qc_ticket (stage, status, created_at desc);
create index if not exists qc_ticket_step_idx  on public.qc_ticket (item_id, stage, visit) where status = 'open';
create index if not exists qc_ticket_closed_idx on public.qc_ticket (closed_at) where closed_at is not null;
alter table public.qc_ticket enable row level security;
revoke all on public.qc_ticket from public, anon, authenticated;

create table if not exists public.qc_log (
  id        bigint generated always as identity primary key,
  ticket_id bigint not null references public.qc_ticket(id) on delete cascade,
  at        timestamptz not null default now(),
  by        uuid default auth.uid(),
  by_name   text,
  action    text not null,
  note      text,
  before    jsonb,
  after     jsonb,
  moves     jsonb
);
create index if not exists qc_log_ticket_idx on public.qc_log (ticket_id, id);
alter table public.qc_log enable row level security;
revoke all on public.qc_log from public, anon, authenticated;

-- tiến độ theo thời điểm (mẫu số Tỉ lệ lỗi theo kỳ)
create index if not exists progress_created_pos_idx on public.progress (created_at) include (stage, qty) where qty > 0;

-- danh mục loại lỗi mặc định (quản trị sửa ở Thiết lập; "Khác" luôn có ở giao diện)
insert into public.app_settings (key, value, updated_at)
values ('qc', jsonb_build_object('types', jsonb_build_array('Sai kích thước', 'Bavia / sắc cạnh', 'Trầy xước / móp méo', 'Lỗi hàn (rỗ, nứt, thiếu)',
        'Lỗi sơn (bong, chảy, thiếu)', 'Sai vật liệu', 'Thiếu lỗ / sai vị trí lỗ')), now())
on conflict (key) do nothing;

-- 4. Trigger chặn ghi: áp dụng lại cho mọi bảng nghiệp vụ (+ bảng mới) --------------------------------------------
do $$ declare t text; ev text;
begin
  foreach t in array array['items','progress','handover','stages','processes','app_settings','lsx_history','lsx_history_backup',
                           'scan_batches','bb_scan','bb_lot','bbgh_log','cn_config','bbgh_edit_log','qc_ticket','qc_log'] loop
    if to_regclass('public.' || t) is not null and (select c.relkind from pg_class c where c.oid = to_regclass('public.' || t)) = 'r' then
      foreach ev in array array['insert','update','delete'] loop
        execute format('drop trigger if exists %I on public.%I', 'trg_mgr_block_' || ev, t);
        execute format('create trigger %I before %s on public.%I for each statement execute function public.mgr_block()', 'trg_mgr_block_' || ev, ev, t);
      end loop;
    end if;
  end loop;
end $$;

-- 5. Hàm nội bộ ------------------------------------------------------------------------------------------------------
create or replace function public.qc_can_edit(p_stage text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or (public.is_qc() and p_stage = any(coalesce(public.my_stages(), '{}')))
$$;
create or replace function public.qc_can_view(p_stage text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or public.is_qc() or (public.is_active() and p_stage = any(coalesce(public.my_stages(), '{}')))
$$;
create or replace function public.qc_st_text(s text) returns text
language sql immutable as $$
  select case s when 'open' then 'Đang mở' when 'fixed' then 'Đã sửa đạt' when 'scrap' then 'Loại bỏ (phế)' when 'deleted' then 'Đã xóa' else s end
$$;
create or replace function public.qc_n(x numeric) returns text
language sql immutable as $$ select trim_scale(coalesce(x, 0))::text $$;

create or replace function public.qc_snap(t public.qc_ticket) returns jsonb
language sql stable as $$
  select jsonb_build_object('status', t.status, 'qty', t.qty, 'q_free', t.q_free, 'q_ho', t.q_ho, 'dtype', t.dtype, 'note', t.note,
                            'files', jsonb_array_length(t.files))
$$;

create or replace function public.qc_log_add(p_tid bigint, p_action text, p_note text, p_before jsonb, p_after jsonb, p_moves jsonb)
returns void language sql security definer set search_path = public, pg_temp as $$
  insert into public.qc_log (ticket_id, by, by_name, action, note, before, after, moves)
  values (p_tid, auth.uid(), public.v81_uname(auth.uid()), p_action, nullif(public.v8_trim(p_note), ''), p_before, p_after, p_moves)
$$;

-- Bước kế tiếp của (công đoạn, lần) theo items.steps
create or replace function public.qc_next(p_item uuid, p_stage text, p_visit int, out ns text, out nv int)
language sql stable security definer set search_path = public, pg_temp as $$
  select x.ns, x.nv from (
    select v.stage, v.visit, lead(v.stage) over (order by v.k) as ns, lead(v.visit) over (order by v.k) as nv
      from public.items i cross join lateral public.v8_steps(i.steps) v where i.id = p_item) x
   where x.stage = p_stage and x.visit = p_visit
   limit 1
$$;

-- Trừ q khỏi tiến độ bước (X, v) theo thứ tự thu hồi. Trả {free, ho, moves}. Thiếu → raise (không ghi gì).
create or replace function public.qc_take(p_item uuid, p_stage text, p_visit int, p_q numeric, p_tid bigint)
returns jsonb language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare cum numeric; ho_net numeric; bbx numeric; free numeric; rem numeric := p_q; a numeric; t numeric; h record;
        mv jsonb := '[]'::jsonb; q_ho numeric := 0; conf_st text; conf_q numeric; nm text;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_item::text || '|' || p_stage || '|' || p_visit, 780008));
  perform 1 from public.handover where item_id = p_item and from_stage = p_stage and from_visit = p_visit for update;
  select coalesce((select z.qty from public.item_stage_summary z where z.item_id = p_item and z.stage = p_stage and z.visit = p_visit), 0) into cum;
  if p_q > cum then
    raise exception 'Số lượng lỗi (%) vượt lũy kế đã báo ở công đoạn % (lần %): %', public.qc_n(p_q), p_stage, p_visit, public.qc_n(cum);
  end if;
  select coalesce(sum(h2.qty - h2.ret_qty), 0) into ho_net from public.handover h2
   where h2.item_id = p_item and h2.from_stage = p_stage and h2.from_visit = p_visit;
  bbx := coalesce((select sum(b.bb_qty) from public.bb_scan b where b.item_id = p_item and b.stage = p_stage and b.visit = p_visit), 0)
       + coalesce((select sum(greatest(h3.bb_qty - h3.rcv_qty, 0)) from public.handover h3
                    where h3.item_id = p_item and h3.to_stage = p_stage and h3.to_visit = p_visit), 0);
  free := greatest(cum - ho_net - bbx, 0);
  a := least(rem, free);
  if a > 0 then
    mv := mv || jsonb_build_object('kind', 'free', 'q', a);
    rem := rem - a;
  end if;
  -- lô đang chờ xác nhận (mới nhất trước)
  if rem > 0 then
    for h in select * from public.handover where item_id = p_item and from_stage = p_stage and from_visit = p_visit and pend > 0
              order by created_at desc, id desc loop
      t := least(h.pend, rem);
      update public.handover set ret_qty = ret_qty + t, last_by = auth.uid(), last_at = now(),
        log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'qc', 'q', t, 'qc', p_tid, 'from', 'pend'))
       where id = h.id;
      mv := mv || jsonb_build_object('kind', 'pend', 'ho', h.id, 'to_stage', h.to_stage, 'to_visit', h.to_visit, 'q', t);
      rem := rem - t; q_ho := q_ho + t;
      exit when rem <= 0;
    end loop;
  end if;
  -- đã nhận chưa báo ở công đoạn sau (trừ phần đã lập BBGH)
  if rem > 0 then
    for h in select x.*, x.rcv_qty - greatest(x.bb_qty - x.conf_qty, 0) as av from public.handover x
              where x.item_id = p_item and x.from_stage = p_stage and x.from_visit = p_visit and x.rcv_qty > 0
              order by coalesce(x.last_at, x.created_at) desc, x.id desc loop
      continue when h.av <= 0;
      t := least(h.av, rem);
      update public.handover set rcv_qty = rcv_qty - t, ret_qty = ret_qty + t, last_by = auth.uid(), last_at = now(),
        log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'qc', 'q', t, 'qc', p_tid, 'from', 'rcv'))
       where id = h.id;
      mv := mv || jsonb_build_object('kind', 'rcv', 'ho', h.id, 'to_stage', h.to_stage, 'to_visit', h.to_visit, 'q', t);
      rem := rem - t; q_ho := q_ho + t;
      exit when rem <= 0;
    end loop;
  end if;
  if rem > 0 then
    select string_agg(distinct x.to_stage, ', '), coalesce(sum(x.conf_qty), 0) into conf_st, conf_q from public.handover x
     where x.item_id = p_item and x.from_stage = p_stage and x.from_visit = p_visit and x.conf_qty > 0;
    if conf_q > 0 then
      raise exception 'Không ghi lỗi được %: chỉ thu hồi được % ở công đoạn % (phần chưa chuyển, lô chờ xác nhận, phần đã nhận chưa báo). % đã được công đoạn % nhận và báo tiến độ — cần ghi lỗi ở công đoạn % (hệ thống không tự lùi nhiều công đoạn).',
        public.qc_n(p_q), public.qc_n(p_q - rem), p_stage, public.qc_n(conf_q), conf_st, conf_st;
    end if;
    raise exception 'Không ghi lỗi được %: chỉ thu hồi được % ở công đoạn %; phần còn lại đã lập BBGH (đã lập % tại công đoạn này / công đoạn nhận). Không thu hồi số đã lập BBGH.',
      public.qc_n(p_q), public.qc_n(p_q - rem), p_stage, public.qc_n(bbx + coalesce((select sum(x.bb_qty) from public.handover x where x.item_id = p_item and x.from_stage = p_stage and x.from_visit = p_visit), 0));
  end if;
  insert into public.progress (item_id, stage, qty, visit) values (p_item, p_stage, -p_q, p_visit);
  return jsonb_build_object('free', p_q - q_ho, 'ho', q_ho, 'moves', mv);
end $$;

-- Cộng lại d = p_free + p_ho cho bước (X, v). Phần p_ho thành lô chuyển giao MỚI chờ công đoạn sau xác nhận.
create or replace function public.qc_give(p_item uuid, p_stage text, p_visit int, p_free numeric, p_ho numeric, p_tid bigint)
returns jsonb language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare d numeric := p_free + p_ho; cum numeric; req numeric; pid bigint; nxs text; nxv int; hid bigint; mv jsonb := '[]'::jsonb; fr numeric := p_free; hq numeric := p_ho;
begin
  if d <= 0 then return jsonb_build_object('moves', mv); end if;
  perform pg_advisory_xact_lock(hashtextextended(p_item::text || '|' || p_stage || '|' || p_visit, 780008));
  select i.qty_required into req from public.items i where i.id = p_item;
  if not found then raise exception 'Chi tiết đã bị xóa hoặc đã chuyển vào Lịch sử: phiếu chỉ còn xem, không khôi phục số lượng được'; end if;
  select coalesce((select z.qty from public.item_stage_summary z where z.item_id = p_item and z.stage = p_stage and z.visit = p_visit), 0) into cum;
  if cum + d > req then
    raise exception 'Không khôi phục được %: công đoạn % đã báo bù (lũy kế hiện % + % vượt SL/ĐH %). Dùng “Loại bỏ (phế)” nếu đã làm bù.',
      public.qc_n(d), p_stage, public.qc_n(cum), public.qc_n(d), public.qc_n(req);
  end if;
  perform set_config('app.ho_skip', '1', true);
  insert into public.progress (item_id, stage, qty, visit) values (p_item, p_stage, d, p_visit) returning id into pid;
  perform set_config('app.ho_skip', '', true);
  select x.ns, x.nv into nxs, nxv from public.qc_next(p_item, p_stage, p_visit) x;
  if hq > 0 and nxs is null then fr := fr + hq; hq := 0; end if;      -- quy trình đổi, không còn bước sau
  if fr > 0 then mv := mv || jsonb_build_object('kind', 'restore', 'q', fr, 'pid', pid); end if;
  if hq > 0 then
    insert into public.handover (item_id, from_stage, from_visit, to_stage, to_visit, qty, from_pid, log)
    values (p_item, p_stage, p_visit, nxs, nxv, hq, pid,
            jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'qc_resend', 'q', hq, 'qc', p_tid)))
    returning id into hid;
    mv := mv || jsonb_build_object('kind', 'resend', 'q', hq, 'pid', pid, 'ho', hid, 'to_stage', nxs, 'to_visit', nxv);
  end if;
  return jsonb_build_object('moves', mv, 'free', fr, 'ho', hq);
end $$;

create or replace function public.qc_types() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select case when jsonb_typeof(s.value -> 'types') = 'array' then s.value -> 'types' end
                     from public.app_settings s where s.key = 'qc'), '[]'::jsonb)
$$;

create or replace function public.qc_row(t public.qc_ticket) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', t.id, 'lsx', t.lsx, 'po', t.po, 'item_no', t.item_no, 'part_code', t.part_code, 'part_name', t.part_name,
    'req', t.req, 'item_id', t.item_id, 'stage', t.stage, 'visit', t.visit, 'qty', t.qty, 'q_free', t.q_free, 'q_ho', t.q_ho,
    'dtype', t.dtype, 'note', t.note, 'status', t.status, 'status_text', public.qc_st_text(t.status), 'n_files', jsonb_array_length(t.files),
    'created_name', t.created_name, 'created_at', t.created_at, 'closed_name', t.closed_name, 'closed_at', t.closed_at, 'close_note', t.close_note,
    'can_edit', public.qc_can_edit(t.stage))
$$;

-- 6. RPC ------------------------------------------------------------------------------------------------------------
-- Trạng thái chất lượng của một chi tiết (Scan kiểm tra): phiếu đang mở theo bước + công đoạn tôi được ghi lỗi + danh mục loại lỗi
create or replace function public.qc_item(p_item uuid) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare i public.items;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  select * into i from public.items where id = p_item;
  if not found then raise exception 'Không tìm thấy chi tiết (có thể đã chuyển vào Lịch sử)'; end if;
  return jsonb_build_object(
    'steps', coalesce((select jsonb_agg(jsonb_build_object('stage', s.stage, 'visit', s.visit, 'k', s.k,
               'cum', coalesce((select z.qty from public.item_stage_summary z where z.item_id = i.id and z.stage = s.stage and z.visit = s.visit), 0),
               'n_open', coalesce(o.n, 0), 'q_open', coalesce(o.q, 0)) order by s.k)
             from public.v8_steps(i.steps) s
             left join lateral (select count(*)::int as n, sum(t.qty) as q from public.qc_ticket t
                                 where t.item_id = i.id and t.stage = s.stage and t.visit = s.visit and t.status = 'open') o on true), '[]'::jsonb),
    'write', to_jsonb(array(select g.name from public.stages g where public.qc_can_edit(g.name) order by g.seq, g.name)),
    'types', public.qc_types(),
    'qc', public.is_qc() or public.is_admin());
end $$;

-- Ghi lỗi. p = {client_id, item_id, stage, visit, qty, dtype, note}
create or replace function public.qc_create(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare i public.items; t public.qc_ticket; st text; vi int; q numeric; dt text; nt text; cid text; r jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Dữ liệu phiếu lỗi không hợp lệ'; end if;
  cid := nullif(left(public.v8_trim(p ->> 'client_id'), 80), '');
  if cid is not null then
    select * into t from public.qc_ticket where client_id = cid;
    if found then return jsonb_build_object('ticket', public.qc_row(t), 'dup', true); end if;
  end if;
  st := public.v8_trim(p ->> 'stage');
  if not public.qc_can_edit(st) then
    raise exception 'Chỉ Kiểm soát chất lượng được gán công đoạn % (hoặc quản trị viên) mới ghi lỗi được', coalesce(st, '?');
  end if;
  begin
    select * into i from public.items where id = (p ->> 'item_id')::uuid for share;
  exception when others then raise exception 'Mã chi tiết không hợp lệ'; end;
  if i.id is null then raise exception 'Không tìm thấy chi tiết (có thể đã chuyển vào Lịch sử). Quét lại tem.'; end if;
  begin vi := coalesce(nullif(p ->> 'visit', '')::int, 1); exception when others then raise exception 'Lần đi qua công đoạn không hợp lệ'; end;
  if not exists (select 1 from public.v8_steps(i.steps) s where s.stage = st and s.visit = vi) then
    raise exception 'Chi tiết này không đi qua công đoạn % (lần %)', st, vi;
  end if;
  if coalesce(p ->> 'qty', '') !~ '^\s*(\d+(\.\d*)?|\.\d+)\s*$' then raise exception 'Số lượng lỗi không hợp lệ'; end if;
  q := (p ->> 'qty')::numeric;
  if q <= 0 then raise exception 'Số lượng lỗi phải lớn hơn 0'; end if;
  dt := left(public.v8_trim(p ->> 'dtype'), 120);
  if coalesce(dt, '') = '' then raise exception 'Chưa chọn loại lỗi'; end if;
  nt := nullif(left(public.v8_trim(p ->> 'note'), 2000), '');
  if dt = 'Khác' and nt is null then raise exception 'Loại lỗi “Khác”: nhập mô tả / lý do'; end if;
  insert into public.qc_ticket (client_id, item_id, lsx, po, item_no, part_code, part_name, req, stage, visit, qty, dtype, note,
                                srch, ikey, created_by, created_name)
  values (cid, i.id, i.lsx, i.po, i.item_no, i.part_code, i.part_name, i.qty_required, st, vi, q, dt, nt,
          public.v8_norm(concat_ws(E'\n', i.lsx, i.po, i.item_no, i.part_code, i.part_name, dt)),
          public.v81_nat(i.item_no) || chr(1) || public.v81_nat(i.lsx), auth.uid(), public.v81_uname(auth.uid()))
  returning * into t;
  r := public.qc_take(i.id, st, vi, q, t.id);
  update public.qc_ticket set q_free = (r ->> 'free')::numeric, q_ho = (r ->> 'ho')::numeric where id = t.id returning * into t;
  perform public.qc_log_add(t.id, 'create', nt, null, public.qc_snap(t), r -> 'moves');
  return jsonb_build_object('ticket', public.qc_row(t), 'moves', r -> 'moves', 'dup', false);
end $$;

-- Khóa phiếu + kiểm quyền xử lý
create or replace function public.qc_lock(p_id bigint) returns public.qc_ticket
language plpgsql security definer set search_path = public, pg_temp as $$
declare t public.qc_ticket;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into t from public.qc_ticket where id = p_id for update;
  if not found or t.status = 'deleted' and not public.qc_can_view(t.stage) then raise exception 'Không tìm thấy phiếu lỗi #%', p_id; end if;
  if not public.qc_can_edit(t.stage) then
    raise exception 'Chỉ Kiểm soát chất lượng được gán công đoạn % (hoặc quản trị viên) mới xử lý được phiếu này', t.stage;
  end if;
  return t;
end $$;

create or replace function public.qc_need_reason(p_reason text) returns text
language plpgsql immutable as $$
declare r text := nullif(left(btrim(coalesce(p_reason, '')), 1000), '');
begin
  if r is null then raise exception 'Cần nhập lý do'; end if;
  return r;
end $$;

-- Sửa phiếu đang mở. p = {qty?, dtype?, note?}
create or replace function public.qc_update(p_id bigint, p jsonb, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare t public.qc_ticket; b jsonb; q numeric; d numeric; r jsonb; dh numeric; mv jsonb := null; dt text; nt text;
begin
  t := public.qc_lock(p_id);
  if t.status <> 'open' then raise exception 'Phiếu đã %: chỉ sửa được phiếu đang mở (hoàn tác trước nếu cần)', lower(public.qc_st_text(t.status)); end if;
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Dữ liệu sửa phiếu không hợp lệ'; end if;
  b := public.qc_snap(t);
  dt := case when p ? 'dtype' then left(public.v8_trim(p ->> 'dtype'), 120) else t.dtype end;
  if coalesce(dt, '') = '' then raise exception 'Chưa chọn loại lỗi'; end if;
  nt := case when p ? 'note' then nullif(left(public.v8_trim(p ->> 'note'), 2000), '') else t.note end;
  if dt = 'Khác' and nt is null then raise exception 'Loại lỗi “Khác”: nhập mô tả / lý do'; end if;
  q := t.qty;
  if p ? 'qty' then
    if coalesce(p ->> 'qty', '') !~ '^\s*(\d+(\.\d*)?|\.\d+)\s*$' then raise exception 'Số lượng lỗi không hợp lệ'; end if;
    q := (p ->> 'qty')::numeric;
    if q <= 0 then raise exception 'Số lượng lỗi phải lớn hơn 0'; end if;
  end if;
  d := q - t.qty;
  if d <> 0 and t.item_id is null then raise exception 'Chi tiết đã bị xóa hoặc đã chuyển vào Lịch sử: không đổi số lượng được'; end if;
  if d > 0 then
    r := public.qc_take(t.item_id, t.stage, t.visit, d, t.id);
    t.q_free := t.q_free + (r ->> 'free')::numeric; t.q_ho := t.q_ho + (r ->> 'ho')::numeric; mv := r -> 'moves';
  elsif d < 0 then
    dh := least(-d, t.q_ho);
    r := public.qc_give(t.item_id, t.stage, t.visit, -d - dh, dh, t.id);
    t.q_ho := t.q_ho - dh; t.q_free := t.q_free - (-d - dh); mv := r -> 'moves';
  end if;
  update public.qc_ticket set qty = q, q_free = t.q_free, q_ho = t.q_ho, dtype = dt, note = nt, updated_at = now(),
         srch = public.v8_norm(concat_ws(E'\n', t.lsx, t.po, t.item_no, t.part_code, t.part_name, dt)) where id = t.id returning * into t;
  perform public.qc_log_add(t.id, 'edit', p_reason, b, public.qc_snap(t), mv);
  return jsonb_build_object('ticket', public.qc_row(t), 'moves', mv);
end $$;

-- Xử lý: 'fixed' (Đã sửa đạt: khôi phục số đã trừ) | 'scrap' (Loại bỏ: giữ số đã trừ)
create or replace function public.qc_resolve(p_id bigint, p_action text, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare t public.qc_ticket; b jsonb; rs text; r jsonb; mv jsonb := null;
begin
  if p_action not in ('fixed', 'scrap') then raise exception 'Thao tác không hợp lệ (chỉ fixed hoặc scrap)'; end if;
  t := public.qc_lock(p_id);
  rs := public.qc_need_reason(p_reason);
  if t.status <> 'open' then raise exception 'Phiếu đã %: không xử lý lại được (hoàn tác trước nếu cần)', lower(public.qc_st_text(t.status)); end if;
  b := public.qc_snap(t);
  if p_action = 'fixed' then
    if t.item_id is null then raise exception 'Chi tiết đã bị xóa hoặc đã chuyển vào Lịch sử: không khôi phục số lượng được. Dùng “Loại bỏ (phế)”.'; end if;
    r := public.qc_give(t.item_id, t.stage, t.visit, t.q_free, t.q_ho, t.id);
    mv := r -> 'moves';
  end if;
  update public.qc_ticket set status = p_action, closed_by = auth.uid(), closed_name = public.v81_uname(auth.uid()), closed_at = now(),
         close_note = rs, updated_at = now() where id = t.id returning * into t;
  perform public.qc_log_add(t.id, p_action, rs, b, public.qc_snap(t), mv);
  return jsonb_build_object('ticket', public.qc_row(t), 'moves', mv);
end $$;

-- Xóa phiếu đang mở (khôi phục số lượng). Giữ bản ghi (trạng thái 'deleted') để tra nhật ký.
create or replace function public.qc_delete(p_id bigint, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare t public.qc_ticket; b jsonb; rs text; r jsonb; mv jsonb := null;
begin
  t := public.qc_lock(p_id);
  rs := public.qc_need_reason(p_reason);
  if t.status <> 'open' then raise exception 'Chỉ xóa được phiếu đang mở (phiếu này đã %)', lower(public.qc_st_text(t.status)); end if;
  b := public.qc_snap(t);
  if t.item_id is not null then
    r := public.qc_give(t.item_id, t.stage, t.visit, t.q_free, t.q_ho, t.id);
    mv := r -> 'moves';
  end if;
  update public.qc_ticket set status = 'deleted', closed_by = auth.uid(), closed_name = public.v81_uname(auth.uid()), closed_at = now(),
         close_note = rs, updated_at = now() where id = t.id returning * into t;
  perform public.qc_log_add(t.id, 'delete', rs, b, public.qc_snap(t), mv);
  return jsonb_build_object('ticket', public.qc_row(t), 'moves', mv);
end $$;

-- Hoàn tác thao tác gần nhất: Đã sửa đạt / Loại bỏ → Đang mở
create or replace function public.qc_undo(p_id bigint, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare t public.qc_ticket; b jsonb; rs text; r jsonb; mv jsonb := null; prev text;
begin
  t := public.qc_lock(p_id);
  rs := public.qc_need_reason(p_reason);
  if t.status not in ('fixed', 'scrap') then raise exception 'Chỉ hoàn tác được phiếu Đã sửa đạt hoặc Loại bỏ (phiếu này: %)', public.qc_st_text(t.status); end if;
  b := public.qc_snap(t); prev := t.status;
  if t.status = 'fixed' then
    if t.item_id is null then raise exception 'Chi tiết đã bị xóa hoặc đã chuyển vào Lịch sử: không trừ lại số lượng được'; end if;
    r := public.qc_take(t.item_id, t.stage, t.visit, t.qty, t.id);
    t.q_free := (r ->> 'free')::numeric; t.q_ho := (r ->> 'ho')::numeric; mv := r -> 'moves';
  end if;
  update public.qc_ticket set status = 'open', q_free = t.q_free, q_ho = t.q_ho, closed_by = null, closed_name = null, closed_at = null,
         close_note = null, updated_at = now() where id = t.id returning * into t;
  perform public.qc_log_add(t.id, 'undo', rs, b || jsonb_build_object('undo', prev), public.qc_snap(t), mv);
  return jsonb_build_object('ticket', public.qc_row(t), 'moves', mv);
end $$;

-- Tệp đính kèm: t/<id>/<uuid>.<jpg|png|webp|pdf>
create or replace function public.qc_path_ok(p_name text) returns boolean
language sql immutable set search_path = public, pg_temp as $$
  select coalesce(p_name ~ '^t/\d{1,18}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(pdf|png|jpg|webp)$', false)
$$;
create or replace function public.qc_obj_read(p_name text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.qc_path_ok(p_name) and exists (select 1 from public.qc_ticket t where t.id = split_part(p_name, '/', 2)::bigint
                                                 and public.qc_can_view(t.stage) and (t.status <> 'deleted' or public.is_admin() or public.is_qc()))
$$;
create or replace function public.qc_obj_write(p_name text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.qc_path_ok(p_name)
     and exists (select 1 from public.qc_ticket t where t.id = split_part(p_name, '/', 2)::bigint and t.status = 'open' and public.qc_can_edit(t.stage))
     and (select count(*) from storage.objects o where o.bucket_id = 'qc' and o.name like 't/' || split_part(p_name, '/', 2) || '/%' and o.name <> p_name) < 3
$$;
create or replace function public.qc_obj_del(p_name text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.qc_path_ok(p_name)
     and exists (select 1 from public.qc_ticket t where t.id = split_part(p_name, '/', 2)::bigint and t.status = 'open' and public.qc_can_edit(t.stage))
$$;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('qc', 'qc', false, 5242880, array['application/pdf', 'image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do update set public = false, file_size_limit = 5242880, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "qc doc" on storage.objects;
drop policy if exists "qc them" on storage.objects;
drop policy if exists "qc xoa" on storage.objects;
create policy "qc doc" on storage.objects for select to authenticated using (bucket_id = 'qc' and public.qc_obj_read(name));
create policy "qc them" on storage.objects for insert to authenticated with check (bucket_id = 'qc' and public.qc_obj_write(name));
create policy "qc xoa" on storage.objects for delete to authenticated using (bucket_id = 'qc' and public.qc_obj_del(name));

-- Ghi nhận tệp SAU KHI tải lên Storage. p = {path, name, mime, size}
create or replace function public.qc_att_add(p_id bigint, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare t public.qc_ticket; pth text; nm text; mt text; sz bigint; osz bigint;
begin
  t := public.qc_lock(p_id);
  if t.status <> 'open' then raise exception 'Chỉ thêm tệp cho phiếu đang mở'; end if;
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Thông tin tệp không hợp lệ'; end if;
  pth := p ->> 'path';
  if not public.qc_path_ok(pth) or split_part(pth, '/', 2) <> p_id::text then raise exception 'Đường dẫn tệp không hợp lệ'; end if;
  if exists (select 1 from jsonb_array_elements(t.files) f where f ->> 'path' = pth) then
    return jsonb_build_object('files', t.files, 'dup', true);
  end if;
  nm := left(public.v8_trim(p ->> 'name'), 200);
  if coalesce(nm, '') = '' then raise exception 'Tên tệp trống'; end if;
  mt := lower(coalesce(p ->> 'mime', ''));
  if mt not in ('application/pdf', 'image/png', 'image/jpeg', 'image/webp') then
    raise exception 'Tệp “%” không đúng loại cho phép (chỉ ảnh JPG, PNG, WEBP hoặc PDF)', nm;
  end if;
  begin sz := (p ->> 'size')::bigint; exception when others then sz := null; end;
  select (o.metadata ->> 'size')::bigint into osz from storage.objects o where o.bucket_id = 'qc' and o.name = pth;
  if not found then raise exception 'Chưa tải được tệp “%” lên máy chủ. Kiểm tra mạng rồi thử lại', nm; end if;
  sz := coalesce(osz, sz);
  if sz is null or sz <= 0 then raise exception 'Dung lượng tệp “%” không hợp lệ', nm; end if;
  if sz > 5242880 then raise exception 'Tệp “%” vượt 5 MB, hãy chụp lại độ phân giải thấp hơn hoặc nén', nm; end if;
  if jsonb_array_length(t.files) >= 3 then raise exception 'Mỗi phiếu lỗi tối đa 3 tệp đính kèm'; end if;
  update public.qc_ticket set files = files || jsonb_build_array(jsonb_build_object('path', pth, 'name', nm, 'mime', mt, 'size', sz, 'at', now())),
         updated_at = now() where id = t.id returning * into t;
  perform public.qc_log_add(t.id, 'att_add', nm || ' (' || round(sz / 1024.0)::text || ' KB)', null, null, null);
  return jsonb_build_object('files', t.files, 'dup', false);
end $$;

create or replace function public.qc_att_del(p_id bigint, p_path text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare t public.qc_ticket; nm text;
begin
  t := public.qc_lock(p_id);
  if t.status <> 'open' then raise exception 'Chỉ gỡ tệp của phiếu đang mở'; end if;
  select f ->> 'name' into nm from jsonb_array_elements(t.files) f where f ->> 'path' = p_path;
  if nm is null then return jsonb_build_object('files', t.files); end if;
  update public.qc_ticket set files = coalesce((select jsonb_agg(f) from jsonb_array_elements(t.files) f where f ->> 'path' <> p_path), '[]'::jsonb),
         updated_at = now() where id = t.id returning * into t;
  perform public.qc_log_add(t.id, 'att_del', nm, null, null, null);
  return jsonb_build_object('files', t.files);
end $$;

-- Chi tiết phiếu + nhật ký + quyền
create or replace function public.qc_get(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare t public.qc_ticket; ed boolean; cum numeric;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into t from public.qc_ticket where id = p_id;
  if not found or not public.qc_can_view(t.stage) or (t.status = 'deleted' and not (public.is_admin() or public.is_qc())) then
    raise exception 'Không tìm thấy phiếu lỗi #% hoặc bạn không được xem phiếu của công đoạn này', p_id;
  end if;
  ed := public.qc_can_edit(t.stage);
  select z.qty into cum from public.item_stage_summary z where z.item_id = t.item_id and z.stage = t.stage and z.visit = t.visit;
  return jsonb_build_object('ticket', public.qc_row(t), 'files', t.files, 'cum', cum, 'item_gone', t.item_id is null,
    'log', coalesce((select jsonb_agg(jsonb_build_object('at', l.at, 'by', l.by_name, 'action', l.action, 'note', l.note,
                     'before', l.before, 'after', l.after, 'moves', l.moves) order by l.id) from public.qc_log l where l.ticket_id = t.id), '[]'::jsonb),
    'types', public.qc_types(),
    'can', jsonb_build_object('edit', ed and t.status = 'open', 'resolve', ed and t.status = 'open', 'delete', ed and t.status = 'open',
                              'undo', ed and t.status in ('fixed', 'scrap'), 'att', ed and t.status = 'open' and jsonb_array_length(t.files) < 3));
end $$;

-- Bộ lọc chung: p_f = {q, stage | stages[], st ('open'|'fixed'|'scrap'|'closed'|'deleted'|'all'), f_lsx[], from, to, sort}
do $$ begin
  if to_regtype('public.qc_flt') is null then
    create type public.qc_flt as (pats text[], stg text[], st text, f_lsx text[], d1 timestamptz, d2 timestamptz,
                                  srt text, allv boolean, sc text[], seedel boolean);
  end if;
end $$;
create or replace function public.qc_f(p_f jsonb) returns public.qc_flt
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare pats text[]; stg text[]; st text; f_lsx text[]; d1 timestamptz; d2 timestamptz; srt text; allv boolean; sc text[]; seedel boolean;
begin
  if p_f is null then p_f := '{}'::jsonb; end if;
  if jsonb_typeof(p_f) <> 'object' then raise exception 'Tham số không hợp lệ: p_f (cần đối tượng bộ lọc)'; end if;
  pats := array(select public.v81_pat(x) from regexp_split_to_table(coalesce(p_f ->> 'q', ''), '[,;\n]+') x where public.v8_trim(x) <> '');
  if cardinality(pats) = 0 then pats := null; end if;
  if jsonb_typeof(p_f -> 'stages') = 'array' then stg := array(select public.v8_trim(x) from jsonb_array_elements_text(p_f -> 'stages') x);
  elsif nullif(public.v8_trim(p_f ->> 'stage'), '') is not null then stg := array[public.v8_trim(p_f ->> 'stage')]; end if;
  if cardinality(stg) = 0 then stg := null; end if;
  st := coalesce(nullif(p_f ->> 'st', ''), 'active');
  if st not in ('active', 'open', 'fixed', 'scrap', 'closed', 'deleted', 'all') then
    raise exception 'Tham số không hợp lệ: st (open, fixed, scrap, closed, deleted, all)';
  end if;
  if jsonb_typeof(p_f -> 'f_lsx') = 'array' then f_lsx := array(select public.v8_trim(x) from jsonb_array_elements_text(p_f -> 'f_lsx') x); end if;
  if cardinality(f_lsx) > 500 then raise exception 'Tham số không hợp lệ: bộ lọc LSX tối đa 500 giá trị'; end if;
  begin
    d1 := (nullif(p_f ->> 'from', '')::date)::timestamp at time zone 'Asia/Ho_Chi_Minh';
    d2 := ((nullif(p_f ->> 'to', '')::date) + 1)::timestamp at time zone 'Asia/Ho_Chi_Minh';
  exception when others then raise exception 'Tham số không hợp lệ: from / to (YYYY-MM-DD)'; end;
  srt := coalesce(nullif(p_f ->> 'sort', ''), 'new');
  if srt not in ('new', 'item_asc', 'item_desc') then raise exception 'Tham số không hợp lệ: sort (new, item_asc, item_desc)'; end if;
  allv := public.is_admin() or public.is_qc();
  sc := coalesce(public.my_stages(), '{}');
  seedel := allv;
  if st in ('deleted', 'all') and not seedel then st := 'active'; end if;
  return row(pats, stg, st, f_lsx, d1, d2, srt, allv, sc, seedel)::public.qc_flt;
end $$;

create or replace function public.qc_match(t public.qc_ticket, f public.qc_flt) returns boolean
language sql stable as $$
  select (f.allv or t.stage = any(f.sc))
     and (f.stg is null or t.stage = any(f.stg))
     and case f.st when 'active' then t.status <> 'deleted' when 'closed' then t.status in ('fixed', 'scrap') when 'all' then true else t.status = f.st end
     and (f.f_lsx is null or public.v8_trim(t.lsx) = any(f.f_lsx))
     and (f.d1 is null or t.created_at >= f.d1) and (f.d2 is null or t.created_at < f.d2)
     and (f.pats is null or t.srch like any(f.pats))
$$;

-- Danh sách phiếu (phân trang con trỏ). Trang đầu kèm totals.
create or replace function public.qc_page(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 50)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare f public.qc_flt; lim int := least(greatest(coalesce(p_limit, 50), 1), 200); cur jsonb; ct timestamptz; ck text; cid bigint;
        arr public.qc_ticket[]; rows jsonb; nxt text; tot jsonb; ob text; cw text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  f := public.qc_f(p_f);
  cur := public.v81_cur(p_after);
  begin
    ct := (cur ->> 't')::timestamptz; ck := cur ->> 'k'; cid := (cur ->> 'i')::bigint;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;
  -- thứ tự cố định theo chỉ mục (created_at, id) / (ikey, id): đọc theo chỉ mục, dừng khi đủ trang
  ob := case f.srt when 'new' then 't.created_at desc, t.id desc' when 'item_asc' then 't.ikey asc, t.id asc' else 't.ikey desc, t.id desc' end;
  cw := case when cur is null then 'true' when f.srt = 'new' then '(t.created_at, t.id) < ($3, $5)'
             when f.srt = 'item_asc' then '(t.ikey, t.id) > ($4 collate "C", $5)' else '(t.ikey, t.id) < ($4 collate "C", $5)' end;
  execute format('select array(select t from public.qc_ticket t where public.qc_match(t, $1) and %s order by %s limit $2 + 1)', cw, ob)
    into arr using f, lim, ct, ck, cid;
  select coalesce(jsonb_agg(public.qc_row(arr[i]) order by i), '[]'::jsonb) into rows from generate_subscripts(arr, 1) i where i <= lim;
  if cardinality(arr) > lim then
    nxt := jsonb_build_object('t', arr[lim].created_at, 'k', arr[lim].ikey, 'i', arr[lim].id)::text;
  end if;
  if cur is null then
    select jsonb_build_object('n', count(*), 'qty', coalesce(sum(t.qty), 0), 'open', count(*) filter (where t.status = 'open'),
                              'q_open', coalesce(sum(t.qty) filter (where t.status = 'open'), 0))
      into tot from public.qc_ticket t where public.qc_match(t, f);
  end if;
  return jsonb_build_object('rows', rows, 'next', nxt, 'totals', tot);
end $$;

-- KPI theo kỳ (from / to theo ngày tạo phiếu; mặc định 30 ngày) trong phạm vi được xem + lọc công đoạn
create or replace function public.qc_kpi(p_f jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare f public.qc_flt; a timestamptz; b timestamptz; res jsonb; outq numeric; defq numeric;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  f := public.qc_f(coalesce(p_f, '{}'::jsonb) - 'st' - 'f_lsx' - 'q');
  a := coalesce(f.d1, now() - interval '30 days'); b := coalesce(f.d2, now() + interval '1 minute');
  select coalesce(sum(p.qty), 0) into outq from public.progress p
   where p.qty > 0 and p.created_at >= a and p.created_at < b
     and (f.allv or p.stage = any(f.sc)) and (f.stg is null or p.stage = any(f.stg));
  with v as materialized (
    select t.* from public.qc_ticket t where (f.allv or t.stage = any(f.sc)) and (f.stg is null or t.stage = any(f.stg)) and t.status <> 'deleted'
  ), p as materialized (select * from v where v.created_at >= a and v.created_at < b)
  select jsonb_build_object(
    'open', (select count(*) from v where status = 'open'),
    'q_open', (select coalesce(sum(qty), 0) from v where status = 'open'),
    'fixed', (select count(*) from v where status = 'fixed' and closed_at >= a and closed_at < b),
    'q_fixed', (select coalesce(sum(qty), 0) from v where status = 'fixed' and closed_at >= a and closed_at < b),
    'scrap', (select count(*) from v where status = 'scrap' and closed_at >= a and closed_at < b),
    'q_scrap', (select coalesce(sum(qty), 0) from v where status = 'scrap' and closed_at >= a and closed_at < b),
    'n_period', (select count(*) from p), 'q_period', (select coalesce(sum(qty), 0) from p),
    'top_stage', coalesce((select jsonb_agg(jsonb_build_object('k', stage, 'n', n, 'q', q) order by q desc, n desc, stage)
                             from (select stage, count(*) as n, sum(qty) as q from p group by stage order by 3 desc, 2 desc, 1 limit 5) z), '[]'::jsonb),
    'top_type', coalesce((select jsonb_agg(jsonb_build_object('k', dtype, 'n', n, 'q', q) order by q desc, n desc, dtype)
                            from (select dtype, count(*) as n, sum(qty) as q from p group by dtype order by 3 desc, 2 desc, 1 limit 5) z), '[]'::jsonb))
    into res;
  defq := (res ->> 'q_period')::numeric;
  return res || jsonb_build_object('out_qty', outq, 'rate', case when outq > 0 then round(defq * 100 / outq, 2) end,
                                   'from', a, 'to', b);
end $$;

-- Giá trị cột LSX cho bộ lọc cột
create or replace function public.qc_col_opts(p_q text default null, p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare f public.qc_flt; qn text := nullif(public.v8_norm(public.v8_trim(p_q)), ''); lim int := least(greatest(coalesce(p_limit, 200), 1), 1000); res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  f := public.qc_f('{"st":"all"}'::jsonb);
  with v as (select public.v8_trim(t.lsx) as val, count(*) as n from public.qc_ticket t
              where (f.allv or t.stage = any(f.sc)) and (f.seedel or t.status <> 'deleted') group by 1),
       w as (select val, n, public.v81_nat(val) as k from v where qn is null or strpos(public.v8_norm(val), qn) > 0 order by 3 limit lim + 1)
  select jsonb_build_object('rows', coalesce((select jsonb_agg(jsonb_build_object('v', val, 'n', n) order by k) from (select * from w order by k limit lim) z), '[]'::jsonb),
                            'more', (select count(*) from w) > lim) into res;
  return res;
end $$;

-- Xuất Excel theo bộ lọc (tối đa 10.000 dòng)
create or replace function public.qc_export(p_f jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare f public.qc_flt; rows jsonb; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  f := public.qc_f(p_f);
  select count(*) into n from public.qc_ticket t where public.qc_match(t, f);
  if n > 10000 then raise exception 'Có % phiếu theo bộ lọc, vượt 10.000 dòng mỗi lần xuất. Thu hẹp kỳ / công đoạn rồi xuất lại.', n; end if;
  select coalesce(jsonb_agg(public.qc_row(t) order by
           case when f.srt = 'new' then t.created_at end desc, case when f.srt = 'item_asc' then t.ikey end asc,
           case when f.srt = 'item_desc' then t.ikey end desc, t.id desc), '[]'::jsonb)
    into rows from public.qc_ticket t where public.qc_match(t, f);
  return jsonb_build_object('rows', rows, 'n', n);
end $$;

-- 7. undo_scan: không hoàn tác dòng tiến độ khi bước đang có phiếu lỗi trừ phần chưa chuyển (tránh lũy kế âm)
do $$ declare d text; pat text := 'perform 1 from public.handover where from_pid = p_id for update;';
begin
  d := pg_get_functiondef('public.undo_scan(bigint)'::regprocedure);
  if strpos(d, 'qc_ticket') = 0 then
    if strpos(d, pat) = 0 then raise exception 'Không tìm thấy đoạn cần sửa trong undo_scan'; end if;
    d := replace(d, pat, 'if exists (select 1 from public.qc_ticket q where q.item_id = p.item_id and q.stage = p.stage and q.visit = p.visit'
                         || ' and q.status in (''open'', ''scrap'') and q.created_at >= p.created_at) then' || E'\n'
                         || '    raise exception ''Bước này đã có phiếu lỗi QC sau khi báo nên không hoàn tác được. Nhờ Kiểm soát chất lượng xử lý phiếu trước.'';' || E'\n'
                         || '  end if;' || E'\n  ' || pat);
    execute d;
  end if;
end $$;

-- 8. Chuông / badge: thay notif_summary (bản 0010) — Quản lý / QC có quyền 'ho' thấy mục chuyển giao; thêm mục QC + tabs.qc
create or replace function public.notif_summary() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare me uuid := auth.uid(); p public.profiles; adm boolean; mgr boolean; qc boolean; ro boolean; sc text[]; dm date; es boolean;
        res jsonb := '[]'::jsonb; hr record; n int; n2 int; t timestamptz; x text; y text; rid bigint;
        t_in int := 0; t_ret int := 0; t_es int := 0; t_his int := 0; t_qc int := 0; his_new jsonb := '[]'::jsonb;
begin
  if me is null then raise exception 'Chưa đăng nhập'; end if;
  select * into p from public.profiles where id = me;
  if not found then raise exception 'Không tìm thấy hồ sơ tài khoản, liên hệ quản trị viên'; end if;
  if p.locked then raise exception 'Tài khoản đã bị khóa'; end if;
  adm := p.role = 'admin';
  mgr := not adm and p.role = 'manager';
  qc := not adm and p.role = 'qc';
  ro := (mgr or qc) and not public.rr_perm('ho');          -- vai trò hạn chế chưa được tích "Xác nhận chuyển giao"
  sc := coalesce(public.my_stages(), '{}');
  es := public.esign_tab(me);

  -- 1. E-Sign
  if es then
    select count(*), max(greatest(r.sent_at, (select max(z.signed_at) from public.esign_signer z where z.req_id = r.id and z.status = 'da_ky'))),
           min(r.id), min(r.title)
      into n, t, rid, x
      from public.esign_signer s join public.esign_req r on r.id = s.req_id
     where s.user_id = me and s.status = 'cho' and r.status = 'dang_ky'
       and (r.mode = 'par' or s.ord = (select min(s2.ord) from public.esign_signer s2 where s2.req_id = r.id and s2.status = 'cho'));
    t_es := n;
    if n > 0 then
      res := res || jsonb_build_object('key', 'es_turn', 'cat', 'esign', 'count', n, 'at', t,
        'title', case when n = 1 then 'Hồ sơ chờ bạn ký' else n || ' hồ sơ chờ bạn ký' end,
        'detail', case when n = 1 then x else 'Đã đến lượt bạn ký. Mở để xem và ký từng hồ sơ.' end,
        'link', case when n = 1 then '#/esign/hs-' || rid else '#/esign' end);
    end if;
    select count(*), max(r.done_at), min(r.id), min(r.title) into n, t, rid, x
      from public.esign_req r where r.created_by = me and r.status = 'hoan_tat' and r.done_at > now() - interval '7 days';
    if n > 0 then
      res := res || jsonb_build_object('key', 'es_done', 'cat', 'esign', 'count', n, 'at', t, 'fyi', true,
        'title', case when n = 1 then 'Hồ sơ đã ký xong' else n || ' hồ sơ đã ký xong' end,
        'detail', case when n = 1 then x || ' · đủ chữ ký, tải được PDF đã ký' else 'Hồ sơ bạn tạo đã đủ chữ ký trong 7 ngày qua.' end,
        'link', case when n = 1 then '#/esign/hs-' || rid else '#/esign/toi-tao' end);
    end if;
    select count(*), max(r.done_at), min(r.id), min(r.title), min(r.reason) into n, t, rid, x, y
      from public.esign_req r where r.created_by = me and r.status = 'tu_choi' and r.done_at > now() - interval '7 days';
    t_es := t_es + n;
    if n > 0 then
      res := res || jsonb_build_object('key', 'es_refuse', 'cat', 'esign', 'count', n, 'at', t,
        'title', case when n = 1 then 'Hồ sơ bị từ chối ký' else n || ' hồ sơ bị từ chối ký' end,
        'detail', case when n = 1 then x || coalesce(' · Lý do: ' || y, '') else 'Xem lý do rồi lập hồ sơ mới nếu cần.' end,
        'link', case when n = 1 then '#/esign/hs-' || rid else '#/esign/toi-tao' end);
    end if;
  end if;

  -- 2. Chuyển giao (cùng điều kiện ho_counts). Vai trò hạn chế chưa có quyền 'ho': chỉ đếm cho badge tab — không có mục chuông.
  n := 0; t := null;
  for hr in select h.item_id, h.to_stage, h.to_visit, h.created_at as at from public.handover h
             where h.pend > 0 and (adm or mgr or h.to_stage = any(sc)) order by h.created_at desc loop
    if exists (select 1 from public.item_sum z where z.item_id = hr.item_id
                and public.v81_open(z.stg, z.sk, z.stc, z.req, hr.item_id, hr.to_stage, hr.to_visit)) then
      n := n + 1; t := coalesce(t, hr.at);
      exit when n >= 100;
    end if;
  end loop;
  t_in := n;
  if n > 0 and not ro then
    res := res || jsonb_build_object('key', 'ho_in', 'cat', 'ho', 'count', n, 'more', n >= 100, 'at', t, 'link', '#/scan/cho-xac-nhan',
      'title', case when n >= 100 then 'Hơn 99' else n::text end || ' dòng hàng chờ xác nhận',
      'detail', 'Công đoạn trước đã giao. Xác nhận nhận hàng hoặc trả lại.');
  end if;
  select count(*), max(coalesce(h.last_at, h.created_at)) into n, t
    from public.handover h
   where h.ret_seen = false and (adm or mgr or h.from_stage = any(sc)) and exists (select 1 from public.items i where i.id = h.item_id);
  t_ret := n;
  if n > 0 and not ro then
    res := res || jsonb_build_object('key', 'ho_ret', 'cat', 'ho', 'count', n, 'at', t, 'link', '#/scan/bi-tra-lai',
      'title', n || ' dòng hàng bị trả lại', 'detail', 'Công đoạn sau trả về. Xem lý do và xử lý lại.');
  end if;
  if not ro then
    n := 0; t := null;
    for hr in select h.item_id, h.to_stage, h.to_visit, coalesce(h.last_at, h.created_at) as at from public.handover h
               where h.rcv_qty > 0 and (adm or mgr or h.to_stage = any(sc)) order by 4 desc loop
      if exists (select 1 from public.item_sum z where z.item_id = hr.item_id
                  and public.v81_open(z.stg, z.sk, z.stc, z.req, hr.item_id, hr.to_stage, hr.to_visit)) then
        n := n + 1; t := coalesce(t, hr.at);
        exit when n >= 100;
      end if;
    end loop;
    if n > 0 then
      res := res || jsonb_build_object('key', 'ho_rcv', 'cat', 'ho', 'count', n, 'more', n >= 100, 'at', t, 'link', '#/scan/da-nhan',
        'title', case when n >= 100 then 'Hơn 99' else n::text end || ' dòng đã nhận, chưa báo tiến độ',
        'detail', 'Đã xác nhận nhận hàng. Báo tiến độ khi làm xong.');
    end if;
  end if;

  -- 2b. Kiểm soát chất lượng: QC = phiếu đang mở ở công đoạn của mình; tài khoản khác = phiếu lỗi mới (7 ngày) ở công đoạn của mình
  if qc then
    select count(*), max(q.created_at), min(q.stage) into n, t, x from public.qc_ticket q where q.status = 'open' and q.stage = any(sc);
    t_qc := n;
    if n > 0 then
      res := res || jsonb_build_object('key', 'qc_open', 'cat', 'qc', 'count', n, 'at', t, 'link', '#/qc',
        'title', n || ' phiếu lỗi đang mở', 'detail', 'Ở công đoạn bạn phụ trách. Kiểm tra lại rồi xác nhận “Đã sửa đạt” hoặc “Loại bỏ”.');
    end if;
  elsif adm then
    select count(*) into t_qc from public.qc_ticket q where q.status = 'open';
  else
    select count(*), max(q.created_at), min(q.stage), min(q.lsx) into n, t, x, y from public.qc_ticket q
     where q.status = 'open' and q.stage = any(sc) and q.created_at > now() - interval '7 days';
    t_qc := n;
    if n > 0 then
      res := res || jsonb_build_object('key', 'qc_new', 'cat', 'qc', 'count', n, 'at', t, 'link', '#/qc',
        'title', case when n = 1 then 'Phiếu lỗi mới ở ' || x else n || ' phiếu lỗi mới ở công đoạn của bạn' end,
        'detail', case when n = 1 then 'LSX ' || y || ' · số lỗi đã trừ khỏi tiến độ, cần làm bù hoặc chờ sửa đạt.'
                       else 'Số lỗi đã trừ khỏi tiến độ. Mở để xem chi tiết và ảnh lỗi.' end);
    end if;
  end if;

  -- 3. Hệ thống
  if adm or mgr then
    select count(*), max(s.due_min_open), min(s.lsx) into n, dm, x
      from public.lsx_summary s where s.due_min_open < public.v8_today();
  else
    select count(*), max(z.m), min(s.lsx) into n, dm, x
      from public.lsx_summary s
      cross join lateral (select min((s.per_stage -> k ->> 'm')::date) as m from unnest(sc) k) z
     where s.per_stage ?| sc and z.m < public.v8_today();
  end if;
  if n > 0 then
    res := res || jsonb_build_object('key', 'lsx_late', 'cat', 'sys', 'count', n, 'at', public.notif_vn_day(dm + 1), 'link', '#/ovw/tre-han',
      'title', case when n = 1 then 'LSX ' || x || ' trễ hạn' else n || ' LSX trễ hạn' end,
      'detail', case when adm or mgr then 'Có bước quá hạn mà chưa xong. Mở Tổng quan, lọc "Trễ".'
                     else 'Có bước quá hạn chưa xong ở công đoạn của bạn. Mở Tổng quan, lọc "Trễ".' end);
  end if;
  select count(*), max(s.done_at), min(s.lsx) into n, t, x
    from public.lsx_summary s where s.done_at < now() - interval '7 days' and (adm or mgr or s.per_stage ?| sc);
  if n > 0 then
    res := res || jsonb_build_object('key', 'lsx_stale', 'cat', 'sys', 'count', n, 'at', t + interval '7 days', 'link', '#/his',
      'title', case when n = 1 then 'LSX ' || x || ' chờ chuyển Lịch sử' else n || ' LSX chờ chuyển Lịch sử' end,
      'detail', 'Đã hoàn thành hơn 7 ngày. Thường do còn BBGH chưa lập.');
  end if;
  if adm then
    t_his := n;
  else
    select coalesce(jsonb_agg(jsonb_build_object('id', h.id, 'at', h.created_at) order by h.created_at desc), '[]'::jsonb) into his_new
      from (select h.id, h.created_at, h.payload from public.lsx_history h
             where h.created_at > now() - interval '24 hours' order by h.created_at desc limit 200) h
     where mgr or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(h.payload) = 'array' then h.payload else '[]' end) e
                           cross join lateral public.v8_steps(e -> 'steps') st where st.stage = any(sc));
  end if;

  return jsonb_build_object('items', res, 'now', now(),
    'tabs', jsonb_build_object('scan', t_in + t_ret, 'scan_more', t_in >= 100, 'scan_ro', ro,
                               'esign', t_es, 'his', t_his, 'his_new', his_new, 'qc', t_qc));
end $$;

-- 9. Quyền gọi ------------------------------------------------------------------------------------------------------
do $$ declare f text;
begin
  foreach f in array array['qc_can_edit(text)', 'qc_can_view(text)', 'qc_st_text(text)', 'qc_n(numeric)', 'qc_snap(public.qc_ticket)',
                           'qc_log_add(bigint, text, text, jsonb, jsonb, jsonb)', 'qc_next(uuid, text, integer)',
                           'qc_take(uuid, text, integer, numeric, bigint)', 'qc_give(uuid, text, integer, numeric, numeric, bigint)',
                           'qc_types()', 'qc_row(public.qc_ticket)', 'qc_lock(bigint)', 'qc_need_reason(text)', 'qc_f(jsonb)',
                           'qc_match(public.qc_ticket, public.qc_flt)', 'rr_act_label(text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  -- hàm dùng trong chính sách Storage: cấp cho authenticated
  foreach f in array array['qc_path_ok(text)', 'qc_obj_read(text)', 'qc_obj_write(text)', 'qc_obj_del(text)',
                           'qc_item(uuid)', 'qc_create(jsonb)', 'qc_update(bigint, jsonb, text)', 'qc_resolve(bigint, text, text)',
                           'qc_delete(bigint, text)', 'qc_undo(bigint, text)', 'qc_att_add(bigint, jsonb)', 'qc_att_del(bigint, text)',
                           'qc_get(bigint)', 'qc_page(jsonb, text, integer)', 'qc_kpi(jsonb)', 'qc_col_opts(text, integer)', 'qc_export(jsonb)',
                           'notif_summary()', 'cn_cfg_can()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';

-- KIỂM TRA SAU KHI CHẠY (chỉ đọc):
--   select pg_get_constraintdef(oid) from pg_constraint where conname = 'profiles_role_check';           -- có 'qc'
--   select id, public, file_size_limit from storage.buckets where id = 'qc';                              -- false, 5242880
--   select tgrelid::regclass, count(*) from pg_trigger where tgname like 'trg_mgr_block_%' group by 1 order by 1;
--   select value from app_settings where key = 'qc';                                                      -- danh mục loại lỗi
$m0012$;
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
