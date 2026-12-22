-- =====================================================================
-- 0010_bbgh_snapshot · nguồn: sql/supabase_patch_bbgh_snapshot.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0010 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0010'; nm text := 'bbgh_snapshot'; old text;
  b text := $m0010$
-- =====================================================================
-- V15 · BẢN CHỤP BBGH + SỬA THÔNG TIN CHUNG + BADGE TỪNG TAB · Baocaotiendo SG · 14/12/2026
-- Chạy SAU supabase_patch_esign_dinh_kem.sql (V14, migration 0009). Một giao dịch, chạy lại nhiều lần an toàn.
-- KHÔNG đổi chữ ký hàm đang dùng (app cũ /cu/ vẫn gọi make_bbgh(p, hdr) như trước). KHÔNG sửa dữ liệu BBGH đã có.
--
--  1. bbgh_log thêm: doc jsonb (bản chụp đầy đủ của biên bản lúc lập), doc_ver int (0 = BBGH cũ chưa có bản chụp),
--     updated_at, updated_by. esign_req thêm doc_ver (bản chụp dùng dựng PDF trình ký).
--     doc = {v:1, no, date, place, author, form_code, company, address, phone, tax,
--            giver:{name,address,rep,phone}, rcv:{…}, drv:{name,phone,plate,trip,rack}, goods, note, signs:[…], stages:[…],
--            rows:[{tt, lsx, po, code, name, unit, qty, item, note}]}
--  2. make_bbgh / make_bbgh_scan: nhận thêm hdr.doc (giao diện V15 gửi đủ) → hợp lệ hóa, cắt độ dài, ≤ 1 MB, lưu vào doc.
--     Số lượng / mã dòng luôn lấy từ dòng máy chủ đã ghi nhận (không tin số lượng trong hdr.doc). hdr không có doc (app cũ) → doc null.
--  3. bbgh_edit_log: nhật ký sửa (ai, lúc nào, trường nào, trước / sau).
--  4. RPC bbgh_doc(p_id)   → bản chụp (BBGH cũ: dựng tạm từ dữ liệu sẵn có, legacy = true) + quyền sửa + hồ sơ ký + nhật ký sửa.
--     RPC bbgh_doc_update(p_id, p_doc_patch) → chỉ sửa A. Bên giao, B. Bên nhận, C. Vận chuyển, ghi chú chung, hàng hóa,
--         ghi chú dòng (theo LSX¦PO). KHÔNG sửa số / ngày / dòng / số lượng. Quyền: người lập, quản trị viên, hoặc có quyền
--         lập BBGH ở công đoạn của biên bản; Quản lý bị chặn. Hồ sơ ký Đang ký / Hoàn tất → chặn; hồ sơ Nháp → cho sửa,
--         PDF trình ký phải dựng lại (esign_send chặn tới khi esign_pdf_set ghi nhận PDF mới).
--     RPC bbgh_hist(p_q, p_after, p_limit) → danh sách BBGH đã lập (mới nhất trước, phân trang theo id).
--     RPC esign_pdf_set(p_id, p_doc_ver, p_pages) → người tạo ghi nhận PDF trình ký đã dựng từ bản chụp doc_ver.
--     esign_bbgh trả thêm doc / doc_ver / legacy / can_edit / edit_block.
--  5. notif_summary trả thêm tabs = {scan, scan_more, scan_ro, esign, his, his_new:[{id, at}]} cho badge từng tab.
-- =====================================================================

do $$ begin
  if to_regclass('public.esign_att') is null or to_regprocedure('public.notif_summary()') is null then
    raise exception 'Chưa chạy bản V14 (0008_notif, 0009_esign_dinh_kem). Chạy SG_migrate_v14.sql trước rồi chạy lại file này.';
  end if;
end $$;

-- 1. Cột + bảng ---------------------------------------------------------------------------------------------
alter table public.bbgh_log add column if not exists doc jsonb;
alter table public.bbgh_log add column if not exists doc_ver integer not null default 0;
alter table public.bbgh_log add column if not exists updated_at timestamptz;
alter table public.bbgh_log add column if not exists updated_by uuid;
alter table public.esign_req add column if not exists doc_ver integer;
create index if not exists esign_req_bbgh on public.esign_req (bbgh_id) where bbgh_id is not null;
create index if not exists lsx_history_created_idx on public.lsx_history (created_at desc);

create table if not exists public.bbgh_edit_log (
  id        bigint generated always as identity primary key,
  bbgh_id   bigint not null references public.bbgh_log(id) on delete cascade,
  at        timestamptz not null default now(),
  user_id   uuid,
  user_name text,
  fields    text[] not null default '{}',
  before    jsonb,
  after     jsonb
);
create index if not exists bbgh_edit_log_bb on public.bbgh_edit_log (bbgh_id, id desc);
alter table public.bbgh_edit_log enable row level security;
revoke all on public.bbgh_edit_log from public, anon, authenticated;

-- 2. Hàm nội bộ ---------------------------------------------------------------------------------------------
-- Chuỗi từ jsonb: bỏ ký tự điều khiển, gộp xuống dòng (trừ khi p_multi), cắt còn p_n ký tự
create or replace function public.bb_txt(v jsonb, p_n int, p_multi boolean default false) returns text
language sql immutable parallel safe as $$
  select left(btrim(case when p_multi then regexp_replace(t, '[\x01-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g')
                         else regexp_replace(regexp_replace(t, '[\r\n\t]+', ' ', 'g'), '[\x01-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g') end), p_n)
    from (select case when jsonb_typeof(v) in ('string', 'number') then v #>> '{}' else '' end as t) z
$$;

create or replace function public.bb_party(v jsonb) returns jsonb
language sql immutable parallel safe as $$
  select jsonb_build_object('name', public.bb_txt(v -> 'name', 300), 'address', public.bb_txt(v -> 'address', 500),
                            'rep', public.bb_txt(v -> 'rep', 150), 'phone', public.bb_txt(v -> 'phone', 50))
$$;

create or replace function public.bb_drv(v jsonb) returns jsonb
language sql immutable parallel safe as $$
  select jsonb_build_object('name', public.bb_txt(v -> 'name', 150), 'phone', public.bb_txt(v -> 'phone', 50),
                            'plate', public.bb_txt(v -> 'plate', 30), 'trip', public.bb_txt(v -> 'trip', 20), 'rack', public.bb_txt(v -> 'rack', 50))
$$;

-- Bản chụp lúc lập: d = hdr.doc của giao diện; rws = dòng máy chủ đã ghi nhận [{item_id, qty, lsx, code, …}] (cùng thứ tự)
create or replace function public.bbgh_doc_mk(hdr jsonb, rws jsonb, p_stages text[], p_no text, p_date date) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare d jsonb := case when jsonb_typeof(hdr -> 'doc') = 'object' then hdr -> 'doc' end; r jsonb; doc jsonb;
begin
  if d is null then return null; end if;   -- app cũ: không gửi bản chụp
  select coalesce(jsonb_agg(jsonb_build_object(
           'tt', t.o,
           'lsx', coalesce(nullif(public.bb_txt(t.r -> 'lsx', 100), ''), i.lsx, ''),
           'po', coalesce(nullif(public.bb_txt(c.c -> 'po', 100), ''), i.po, ''),
           'code', coalesce(nullif(public.bb_txt(t.r -> 'code', 100), ''), i.part_code, ''),
           'name', coalesce(nullif(public.bb_txt(c.c -> 'name', 300), ''), i.part_name, ''),
           'unit', coalesce(nullif(public.bb_txt(c.c -> 'unit', 20), ''), nullif(public.bb_txt(d -> 'unit', 20), ''), 'CT'),
           'qty', (t.r ->> 'qty')::numeric,
           'item', coalesce(nullif(public.bb_txt(c.c -> 'item', 30), ''), i.item_no::text, ''),
           'note', public.bb_txt(c.c -> 'note', 500, true)) order by t.o), '[]'::jsonb)
    into r
    from jsonb_array_elements(rws) with ordinality t(r, o)
    left join public.items i on i.id::text = t.r ->> 'item_id'
    cross join lateral (select case when jsonb_typeof(d -> 'rows') = 'array' then d -> 'rows' -> (t.o::int - 1) end as c) c;
  doc := jsonb_build_object('v', 1, 'no', p_no, 'date', p_date, 'place', public.bb_txt(d -> 'place', 100), 'author', public.bb_txt(d -> 'author', 100),
    'form_code', public.bb_txt(d -> 'form_code', 60), 'company', public.bb_txt(d -> 'company', 300), 'address', public.bb_txt(d -> 'address', 500),
    'phone', public.bb_txt(d -> 'phone', 50), 'tax', public.bb_txt(d -> 'tax', 30),
    'giver', public.bb_party(d -> 'giver'), 'rcv', public.bb_party(d -> 'rcv'), 'drv', public.bb_drv(d -> 'drv'),
    'goods', public.bb_txt(d -> 'goods', 500, true), 'note', public.bb_txt(d -> 'note', 1000, true),
    'signs', coalesce((select jsonb_agg(public.bb_txt(s, 60) order by o) from jsonb_array_elements(case when jsonb_typeof(d -> 'signs') = 'array' then d -> 'signs' else '[]' end) with ordinality x(s, o) where o <= 12), '[]'::jsonb),
    'stages', to_jsonb(coalesce(p_stages, '{}')), 'rows', r);
  if octet_length(doc::text) > 1048576 then
    raise exception 'Thông tin biên bản quá dài (quá 1 MB). Rút gọn ghi chú / tên chi tiết rồi lập lại.';
  end if;
  return doc;
end $$;

-- Công đoạn của BBGH: theo bản chụp; BBGH cũ: theo dòng chuyển giao (id) / dòng tiến độ (pid) còn tồn tại
create or replace function public.bbgh_stages(b public.bbgh_log) returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select case when jsonb_typeof(b.doc -> 'stages') = 'array' and jsonb_array_length(b.doc -> 'stages') > 0
              then array(select jsonb_array_elements_text(b.doc -> 'stages'))
              else array(select distinct s from (
                     select h.to_stage as s from jsonb_array_elements(case when jsonb_typeof(b.rows) = 'array' then b.rows else '[]' end) e
                       join public.handover h on e ? 'id' and h.id::text = e ->> 'id'
                     union all
                     select p.stage from jsonb_array_elements(case when jsonb_typeof(b.rows) = 'array' then b.rows else '[]' end) e
                       join public.progress p on e ? 'pid' and p.id::text = e ->> 'pid') z) end
$$;

-- BBGH cũ (chưa có bản chụp): dựng tạm từ dòng + chi tiết + cấu hình BBGH hiện tại (bên giao mặc định, bên nhận khớp tên)
create or replace function public.bbgh_doc_legacy(b public.bbgh_log) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare cfg jsonb; un jsonb; rv jsonb; nm text := public.v8_trim(b.rcv_name);
begin
  select a.value into cfg from public.app_settings a where a.key = 'bbgh';
  select a.value -> 'list' into un from public.app_settings a where a.key = 'units';
  cfg := case when jsonb_typeof(cfg) = 'object' then cfg else '{}' end;
  select r into rv from jsonb_array_elements(case when jsonb_typeof(cfg -> 'receivers') = 'array' then cfg -> 'receivers' else '[]' end) r
   where nm <> '' and (public.v8_trim(r ->> 'name') = nm or public.v8_trim(r ->> 'code') = nm) limit 1;
  if rv is null then
    select jsonb_build_object('name', u ->> 'name', 'address', u ->> 'address') into rv
      from jsonb_array_elements(case when jsonb_typeof(un) = 'array' then un else '[]' end) u
     where nm <> '' and (public.v8_trim(u ->> 'name') = nm or public.v8_trim(u ->> 'short') = nm) limit 1;
  end if;
  return jsonb_build_object('v', 1, 'legacy', true, 'no', b.no, 'date', coalesce(b.bb_date, (b.created_at at time zone 'Asia/Ho_Chi_Minh')::date),
    'place', public.bb_txt(cfg -> 'place', 100), 'author', coalesce(public.esign_name(b.created_by), ''),
    'form_code', public.bb_txt(cfg -> 'formCode', 60), 'company', public.bb_txt(cfg -> 'company', 300), 'address', public.bb_txt(cfg -> 'address', 500),
    'phone', public.bb_txt(cfg -> 'phone', 50), 'tax', public.bb_txt(cfg -> 'tax', 30),
    'giver', public.bb_party(cfg -> 'giver'),
    'rcv', public.bb_party(coalesce(rv, '{}') || jsonb_build_object('name', coalesce(nullif(rv ->> 'name', ''), nm))),
    'drv', public.bb_drv('{}'), 'goods', public.bb_txt(cfg -> 'goods', 500, true), 'note', public.bb_txt(cfg -> 'note', 1000, true),
    'signs', case when jsonb_typeof(cfg -> 'signs') = 'array' then cfg -> 'signs' else '[]' end,
    'stages', to_jsonb(public.bbgh_stages(b)),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('tt', t.o, 'lsx', coalesce(i.lsx, t.e ->> 'lsx', ''), 'po', coalesce(i.po, ''),
        'code', coalesce(i.part_code, t.e ->> 'code', ''), 'name', coalesce(i.part_name, ''),
        'unit', coalesce(nullif(public.bb_txt(cfg -> 'unit', 20), ''), 'CT'), 'qty', (t.e ->> 'qty')::numeric,
        'item', coalesce(i.item_no::text, ''), 'note', '') order by t.o)
      from jsonb_array_elements(case when jsonb_typeof(b.rows) = 'array' then b.rows else '[]'::jsonb end) with ordinality t(e, o)
      left join public.items i on i.id::text = t.e ->> 'item_id'), '[]'::jsonb));
end $$;

create or replace function public.bbgh_doc_of(b public.bbgh_log) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(b.doc, public.bbgh_doc_legacy(b))
$$;

-- Lý do không sửa được (null = sửa được)
create or replace function public.bbgh_edit_block(b public.bbgh_log) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare me uuid := auth.uid(); r record;
begin
  if me is null then return 'Chưa đăng nhập'; end if;
  if public.is_manager() then return 'Vai trò Quản lý chỉ được xem: không sửa được thông tin BBGH'; end if;
  if not (b.created_by = me or public.is_admin()
          or (public.has_perm('bbgh') and exists (select 1 from unnest(public.bbgh_stages(b)) s where public.ho_can(s)))) then
    return 'Bạn không có quyền sửa BBGH này. Chỉ người lập, quản trị viên hoặc người có quyền lập BBGH ở công đoạn của biên bản mới sửa được';
  end if;
  select x.id, x.status into r from public.esign_req x where x.bbgh_id = b.id and x.status in ('dang_ky', 'hoan_tat')
   order by (x.status = 'dang_ky') desc, x.id desc limit 1;
  if found then
    return case when r.status = 'dang_ky'
      then 'BBGH đang có hồ sơ trình ký #' || r.id || ' ở trạng thái Đang ký. Hủy hồ sơ ký trước (tab Ký E-Sign) rồi mới sửa thông tin chung'
      else 'BBGH đã có hồ sơ trình ký #' || r.id || ' Hoàn tất (đủ chữ ký) nên không sửa được nữa. Cần thay đổi thì lập biên bản mới' end;
  end if;
  return null;
end $$;

-- 3. Lập BBGH: như V8.1 + lưu bản chụp ----------------------------------------------------------------------
create or replace function public.make_bbgh_scan(p jsonb, hdr jsonb) returns bigint
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare e jsonb; pr public.progress; q numeric; done numeric; cap numeric; used numeric; tot numeric := 0; n int := 0; o int := 0;
        rws jsonb := '[]'::jsonb; lid bigint; g record; nm text; sts text[] := '{}'; dno text; ddt date; dc jsonb;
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
    if not pr.stage = any(sts) then sts := sts || pr.stage; end if;
    tot := tot + q; n := n + 1;
  end loop;
  dno := public.v8_trim(hdr ->> 'no'); ddt := nullif(hdr ->> 'date', '')::date;
  dc := public.bbgh_doc_mk(hdr, rws, sts, dno, ddt);
  insert into public.bbgh_log (no, bb_date, rcv_name, n, total, rows, doc, doc_ver)
  values (dno, ddt, hdr ->> 'rcv', n, tot, rws, dc, case when dc is null then 0 else 1 end) returning id into lid;
  return lid;
end $$;
revoke all on function public.make_bbgh_scan(jsonb, jsonb) from public, anon;
grant execute on function public.make_bbgh_scan(jsonb, jsonb) to authenticated;

create or replace function public.make_bbgh(p jsonb, hdr jsonb) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare e jsonb; h public.handover; q numeric; av numeric; tot numeric := 0; n int := 0; rows jsonb := '[]'::jsonb; lid bigint;
        req numeric; cum numeric; rcv numeric; used numeric; sts text[] := '{}'; dno text; ddt date; dc jsonb;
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
    if not h.to_stage = any(sts) then sts := sts || h.to_stage; end if;
    tot := tot + q; n := n + 1;
  end loop;
  dno := coalesce(hdr->>'no', ''); ddt := nullif(hdr->>'date', '')::date;
  dc := public.bbgh_doc_mk(hdr, rows, sts, dno, ddt);
  insert into public.bbgh_log (no, bb_date, rcv_name, n, total, rows, doc, doc_ver)
  values (dno, ddt, hdr->>'rcv', n, tot, rows, dc, case when dc is null then 0 else 1 end) returning id into lid;
  return lid;
end $$;
revoke all on function public.make_bbgh(jsonb, jsonb) from public, anon;
grant execute on function public.make_bbgh(jsonb, jsonb) to authenticated;

-- 4. Đọc / sửa bản chụp -------------------------------------------------------------------------------------
create or replace function public.bbgh_doc(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare b public.bbgh_log; why text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into b from public.bbgh_log where id = p_id;
  if not found then raise exception 'Không tìm thấy BBGH (có thể đã bị xóa). Tải lại danh sách'; end if;
  why := public.bbgh_edit_block(b);
  return jsonb_build_object('id', b.id, 'no', b.no, 'bb_date', b.bb_date, 'rcv_name', b.rcv_name, 'n', b.n, 'total', b.total,
    'created_at', b.created_at, 'by_name', public.esign_name(b.created_by),
    'doc', public.bbgh_doc_of(b), 'doc_ver', b.doc_ver, 'legacy', b.doc is null,
    'updated_at', b.updated_at, 'updated_name', case when b.updated_by is not null then public.esign_name(b.updated_by) end,
    'can_edit', why is null, 'edit_block', why,
    'esign', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'title', r.title, 'status', r.status, 'status_text', public.esign_status_text(r.status),
                 'doc_ver', coalesce(r.doc_ver, 0), 'stale', r.status = 'nhap' and coalesce(r.doc_ver, 0) < b.doc_ver) order by r.id desc)
               from public.esign_req r where r.bbgh_id = b.id and r.status <> 'da_huy'), '[]'::jsonb),
    'log', coalesce((select jsonb_agg(jsonb_build_object('at', l.at, 'by', l.user_name, 'fields', to_jsonb(l.fields), 'before', l.before, 'after', l.after) order by l.id desc)
               from (select * from public.bbgh_edit_log x where x.bbgh_id = b.id order by x.id desc limit 30) l), '[]'::jsonb));
end $$;

create or replace function public.bbgh_hist(p_q text default null, p_after bigint default null, p_limit int default 20) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare q text := public.v8_norm(public.v8_trim(p_q)); lim int := least(greatest(coalesce(p_limit, 20), 1), 100); res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select coalesce(jsonb_agg(x order by (x ->> 'id')::bigint desc), '[]'::jsonb) into res from (
    select jsonb_build_object('id', b.id, 'no', b.no, 'bb_date', b.bb_date, 'rcv_name', b.rcv_name, 'n', b.n, 'total', b.total,
             'created_at', b.created_at, 'by_name', public.esign_name(b.created_by), 'legacy', b.doc is null, 'doc_ver', b.doc_ver,
             'updated_at', b.updated_at, 'updated_name', case when b.updated_by is not null then public.esign_name(b.updated_by) end,
             'es', (select jsonb_build_object('id', r.id, 'status', r.status, 'status_text', public.esign_status_text(r.status))
                      from public.esign_req r where r.bbgh_id = b.id and r.status <> 'da_huy' order by r.id desc limit 1),
             'can_edit', public.bbgh_edit_block(b) is null) x
      from public.bbgh_log b
     where (p_after is null or b.id < p_after)
       and (q = '' or public.v8_norm(coalesce(b.no, '') || ' ' || coalesce(b.rcv_name, '')) like '%' || replace(replace(q, '%', '\%'), '_', '\_') || '%')
     order by b.id desc limit lim) z;
  return jsonb_build_object('items', res, 'next', case when jsonb_array_length(res) = lim then res -> (lim - 1) ->> 'id' end);
end $$;

-- Hợp lệ hóa một khối bên (A / B) khi sửa: chỉ khóa name/address/rep/phone; báo lỗi rõ thay vì cắt
create or replace function public.bbgh_chk_party(v jsonb, p_lbl text, p_old jsonb) returns jsonb
language plpgsql immutable set search_path = public, pg_temp as $$
declare k text; out jsonb := coalesce(p_old, '{}'); t text; lim int;
begin
  if jsonb_typeof(v) is distinct from 'object' then raise exception 'Dữ liệu % không hợp lệ', p_lbl; end if;
  for k in select jsonb_object_keys(v) loop
    if k not in ('name', 'address', 'rep', 'phone') then raise exception 'Trường "%" của % không sửa được', k, p_lbl; end if;
    if jsonb_typeof(v -> k) not in ('string', 'null') then raise exception '% · % phải là chữ', p_lbl, k; end if;
    t := public.v8_trim(regexp_replace(coalesce(v ->> k, ''), '[\r\n\t]+', ' ', 'g'));
    lim := case k when 'name' then 300 when 'address' then 500 when 'rep' then 150 else 50 end;
    if length(t) > lim then raise exception '% · % tối đa % ký tự', p_lbl, case k when 'name' then 'tên' when 'address' then 'địa chỉ' when 'rep' then 'đại diện' else 'điện thoại' end, lim; end if;
    if k = 'phone' and t !~ '^[0-9 +().\-/]*$' then raise exception '% · số điện thoại chỉ gồm chữ số, dấu cách và + ( ) . - /', p_lbl; end if;
    out := out || jsonb_build_object(k, t);
  end loop;
  if public.v8_trim(out ->> 'name') = '' then raise exception 'Nhập tên %', p_lbl; end if;
  return out;
end $$;

create or replace function public.bbgh_doc_update(p_id bigint, p_doc_patch jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare b public.bbgh_log; why text; old jsonb; nw jsonb; k text; v jsonb; t text; f text[] := '{}'; bef jsonb := '{}'; aft jsonb := '{}';
        dv jsonb; rws jsonb; gk text[];
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if public.is_manager() then raise exception 'Vai trò Quản lý chỉ được xem: không sửa được thông tin BBGH'; end if;
  select * into b from public.bbgh_log where id = p_id for update;
  if not found then raise exception 'Không tìm thấy BBGH (có thể đã bị xóa). Tải lại danh sách'; end if;
  perform 1 from public.esign_req r where r.bbgh_id = p_id for update;   -- không để hồ sơ ký đổi trạng thái giữa chừng
  why := public.bbgh_edit_block(b);
  if why is not null then raise exception '%', why; end if;
  if jsonb_typeof(p_doc_patch) is distinct from 'object' then raise exception 'Dữ liệu sửa không hợp lệ'; end if;
  for k in select jsonb_object_keys(p_doc_patch) loop
    if k not in ('giver', 'rcv', 'drv', 'note', 'goods', 'notes', 'ver', 'head') then
      raise exception 'Chỉ sửa được thông tin chung (A. Bên giao, B. Bên nhận, C. Vận chuyển) và ghi chú. Số, ngày, dòng hàng và số lượng không sửa được — cần thay đổi thì lập BBGH mới';
    end if;
  end loop;
  if p_doc_patch ? 'ver' and (p_doc_patch ->> 'ver') is distinct from b.doc_ver::text then
    raise exception 'BBGH này vừa được người khác sửa. Đóng hộp sửa, mở lại để xem thông tin mới nhất rồi sửa tiếp';
  end if;
  old := public.bbgh_doc_of(b);
  nw := old;
  -- Khung công ty / mẫu biên bản: chỉ khi bổ sung BBGH cũ (chưa có bản chụp) — ghi đúng khung đã in
  if p_doc_patch ? 'head' then
    if b.doc is not null then
      raise exception 'Khung công ty và mẫu biên bản đã lưu khi lập nên không sửa được. Chỉ sửa A, B, C và ghi chú';
    end if;
    v := p_doc_patch -> 'head';
    if jsonb_typeof(v) is distinct from 'object' then raise exception 'Dữ liệu khung công ty không hợp lệ'; end if;
    for k in select jsonb_object_keys(v) loop
      if k not in ('form_code', 'company', 'address', 'phone', 'tax', 'place', 'signs') then raise exception 'Trường "%" của khung công ty không sửa được', k; end if;
      nw := nw || jsonb_build_object(k, case when k = 'signs' then
          coalesce((select jsonb_agg(public.bb_txt(x, 60) order by o) from jsonb_array_elements(case when jsonb_typeof(v -> 'signs') = 'array' then v -> 'signs' else '[]' end) with ordinality z(x, o) where o <= 12), '[]'::jsonb)
        else to_jsonb(public.bb_txt(v -> k, case k when 'company' then 300 when 'address' then 500 when 'form_code' then 60 when 'place' then 100 when 'tax' then 30 else 50 end)) end);
    end loop;
  end if;
  if p_doc_patch ? 'giver' then nw := jsonb_set(nw, '{giver}', public.bbgh_chk_party(p_doc_patch -> 'giver', 'A. Bên giao', old -> 'giver')); end if;
  if p_doc_patch ? 'rcv' then nw := jsonb_set(nw, '{rcv}', public.bbgh_chk_party(p_doc_patch -> 'rcv', 'B. Bên nhận', old -> 'rcv')); end if;
  if p_doc_patch ? 'drv' then
    v := p_doc_patch -> 'drv';
    if jsonb_typeof(v) is distinct from 'object' then raise exception 'Dữ liệu C. Vận chuyển không hợp lệ'; end if;
    dv := coalesce(old -> 'drv', '{}');
    for k in select jsonb_object_keys(v) loop
      if k not in ('name', 'phone', 'plate', 'trip', 'rack') then raise exception 'Trường "%" của C. Vận chuyển không sửa được', k; end if;
      if jsonb_typeof(v -> k) not in ('string', 'number', 'null') then raise exception 'C. Vận chuyển · % phải là chữ', k; end if;
      t := public.v8_trim(regexp_replace(coalesce(v ->> k, ''), '[\r\n\t]+', ' ', 'g'));
      if length(t) > (case k when 'name' then 150 when 'phone' then 50 when 'plate' then 30 when 'trip' then 20 else 50 end) then
        raise exception 'C. Vận chuyển · % quá dài', case k when 'name' then 'tên tài xế' when 'phone' then 'điện thoại' when 'plate' then 'biển số xe' when 'trip' then 'số chuyến' else 'số kệ' end;
      end if;
      if k = 'phone' and t !~ '^[0-9 +().\-/]*$' then raise exception 'C. Vận chuyển · số điện thoại chỉ gồm chữ số, dấu cách và + ( ) . - /'; end if;
      if k = 'trip' and t !~ '^[0-9]{0,4}$' then raise exception 'C. Vận chuyển · số chuyến là số nguyên dương (tối đa 4 chữ số)'; end if;
      dv := dv || jsonb_build_object(k, t);
    end loop;
    nw := jsonb_set(nw, '{drv}', dv);
  end if;
  foreach k in array array['note', 'goods'] loop
    if p_doc_patch ? k then
      if jsonb_typeof(p_doc_patch -> k) not in ('string', 'null') then raise exception 'Ghi chú phải là chữ'; end if;
      t := public.v8_trim(regexp_replace(coalesce(p_doc_patch ->> k, ''), '[\x01-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g'));
      if length(t) > (case k when 'note' then 1000 else 500 end) then
        raise exception '% tối đa % ký tự', case k when 'note' then 'Ghi chú chung' else 'Mô tả hàng hóa' end, case k when 'note' then 1000 else 500 end;
      end if;
      nw := jsonb_set(nw, array[k], to_jsonb(t));
    end if;
  end loop;
  if p_doc_patch ? 'notes' then
    v := p_doc_patch -> 'notes';
    if jsonb_typeof(v) is distinct from 'object' then raise exception 'Ghi chú dòng không hợp lệ'; end if;
    gk := array(select distinct (r ->> 'lsx') || '¦' || coalesce(r ->> 'po', '') from jsonb_array_elements(nw -> 'rows') r);
    for k in select jsonb_object_keys(v) loop
      if not k = any(gk) then raise exception 'Ghi chú dòng "%" không khớp LSX / PO nào của biên bản. Tải lại rồi sửa', replace(k, '¦', ' · '); end if;
      if jsonb_typeof(v -> k) not in ('string', 'null') then raise exception 'Ghi chú dòng phải là chữ'; end if;
      if length(public.v8_trim(v ->> k)) > 500 then raise exception 'Ghi chú dòng % tối đa 500 ký tự', replace(k, '¦', ' · '); end if;
    end loop;
    select jsonb_agg(case when v ? ((r ->> 'lsx') || '¦' || coalesce(r ->> 'po', ''))
                          then jsonb_set(r, '{note}', to_jsonb(public.v8_trim(regexp_replace(coalesce(v ->> ((r ->> 'lsx') || '¦' || coalesce(r ->> 'po', '')), ''), '[\x01-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g'))))
                          else r end order by o)
      into rws from jsonb_array_elements(nw -> 'rows') with ordinality t(r, o);
    nw := jsonb_set(nw, '{rows}', coalesce(rws, '[]'));
  end if;
  foreach k in array array['giver', 'rcv', 'drv', 'note', 'goods'] loop
    if old -> k is distinct from nw -> k then f := f || k; bef := bef || jsonb_build_object(k, old -> k); aft := aft || jsonb_build_object(k, nw -> k); end if;
  end loop;
  if old -> 'rows' is distinct from nw -> 'rows' then
    f := f || 'notes'::text;
    bef := bef || jsonb_build_object('notes', (select jsonb_object_agg(z.k, z.n) from (select distinct on (k) (r ->> 'lsx') || '¦' || coalesce(r ->> 'po', '') k, r ->> 'note' n
                                              from jsonb_array_elements(old -> 'rows') r) z));
    aft := aft || jsonb_build_object('notes', (select jsonb_object_agg(z.k, z.n) from (select distinct on (k) (r ->> 'lsx') || '¦' || coalesce(r ->> 'po', '') k, r ->> 'note' n
                                              from jsonb_array_elements(nw -> 'rows') r) z));
  end if;
  if cardinality(f) = 0 and b.doc is not null then return public.bbgh_doc(p_id); end if;   -- không có gì thay đổi
  nw := (nw - 'legacy') || case when b.doc is null then jsonb_build_object('src', 'bo_sung') else '{}' end;
  if octet_length(nw::text) > 1048576 then raise exception 'Thông tin biên bản quá dài (quá 1 MB). Rút gọn ghi chú rồi lưu lại'; end if;
  update public.bbgh_log set doc = nw, doc_ver = doc_ver + 1, updated_at = now(), updated_by = auth.uid(),
         rcv_name = coalesce(nullif(nw #>> '{rcv,name}', ''), rcv_name)
   where id = p_id;
  insert into public.bbgh_edit_log (bbgh_id, user_id, user_name, fields, before, after)
  values (p_id, auth.uid(), public.esign_name(auth.uid()), case when cardinality(f) = 0 then array['bo_sung'] else f end, bef, aft);
  insert into public.esign_log (req_id, user_id, user_name, action, detail)
  select r.id, auth.uid(), public.esign_name(auth.uid()), 'sua_bbgh', 'Thông tin chung BBGH đã sửa — PDF trình ký cần dựng lại trước khi gửi'
    from public.esign_req r where r.bbgh_id = p_id and r.status = 'nhap';
  return public.bbgh_doc(p_id);
end $$;

-- 5. E-Sign dùng bản chụp -----------------------------------------------------------------------------------
create or replace function public.esign_req_docver() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.doc_ver is null and new.bbgh_id is not null then
    select b.doc_ver into new.doc_ver from public.bbgh_log b where b.id = new.bbgh_id;
  end if;
  return new;
end $$;
revoke all on function public.esign_req_docver() from public, anon, authenticated;
drop trigger if exists trg_esign_req_docver on public.esign_req;
create trigger trg_esign_req_docver before insert on public.esign_req for each row execute function public.esign_req_docver();

create or replace function public.esign_bbgh(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare b public.bbgh_log; ok boolean; why text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  ok := public.esign_can_create() or exists (select 1 from public.esign_req r where r.bbgh_id = p_id and public.esign_can_read(r.id));
  if not ok then raise exception 'Bạn không có quyền xem biên bản này'; end if;
  select * into b from public.bbgh_log where id = p_id;
  if not found then raise exception 'Không tìm thấy BBGH (có thể đã bị xóa)'; end if;
  why := public.bbgh_edit_block(b);
  return jsonb_build_object('id', b.id, 'no', b.no, 'bb_date', b.bb_date, 'rcv_name', b.rcv_name, 'n', b.n, 'total', b.total,
    'created_at', b.created_at, 'by_name', public.esign_name(b.created_by),
    'doc', public.bbgh_doc_of(b), 'doc_ver', b.doc_ver, 'legacy', b.doc is null, 'can_edit', why is null, 'edit_block', why,
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'lsx', coalesce(i.lsx, e ->> 'lsx', ''), 'po', coalesce(i.po, ''), 'code', coalesce(i.part_code, e ->> 'code', ''),
        'name', coalesce(i.part_name, ''), 'item', coalesce(i.item_no::text, ''), 'qty', (e ->> 'qty')::numeric) order by o)
      from jsonb_array_elements(case when jsonb_typeof(b.rows) = 'array' then b.rows else '[]'::jsonb end) with ordinality t(e, o)
      left join public.items i on i.id::text = e ->> 'item_id'), '[]'::jsonb));
end $$;

-- Người tạo ghi nhận PDF trình ký đã dựng lại từ bản chụp doc_ver (hồ sơ Nháp)
create or replace function public.esign_pdf_set(p_id bigint, p_doc_ver int, p_pages int) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare r public.esign_req; cur int; mx int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into r from public.esign_req where id = p_id for update;
  if not found or r.created_by <> auth.uid() then raise exception 'Chỉ người tạo hồ sơ mới cập nhật PDF trình ký được'; end if;
  if r.status <> 'nhap' then raise exception 'Hồ sơ đã gửi (%), không đổi PDF trình ký được nữa', public.esign_status_text(r.status); end if;
  select b.doc_ver into cur from public.bbgh_log b where b.id = r.bbgh_id;
  if p_doc_ver is distinct from coalesce(cur, 0) then raise exception 'Thông tin BBGH vừa được sửa thêm lần nữa. Bấm lại để dựng PDF mới nhất'; end if;
  if p_pages is null or p_pages not between 1 and 200 then raise exception 'Số trang PDF không hợp lệ'; end if;
  select max(x.page) into mx from public.esign_box x where x.req_id = p_id;
  if mx > p_pages then
    raise exception 'PDF dựng lại chỉ còn % trang nhưng ô ký đặt ở trang %. Hủy hồ sơ này và tạo hồ sơ trình ký mới', p_pages, mx;
  end if;
  update public.esign_req set doc_ver = p_doc_ver, pdf_pages = p_pages where id = p_id;
  if r.doc_ver is distinct from p_doc_ver then perform public.esign_log_add(p_id, 'dung_lai_pdf', 'Dựng lại PDF trình ký theo thông tin BBGH mới'); end if;
  return public.esign_get(p_id);
end $$;

create or replace function public.esign_send(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare r public.esign_req; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into r from public.esign_req where id = p_id for update;
  if not found or r.created_by <> auth.uid() then raise exception 'Chỉ người tạo hồ sơ mới gửi trình ký được'; end if;
  if r.status <> 'nhap' then return public.esign_get(p_id); end if;   -- gửi lặp (rớt mạng): coi như đã gửi
  if exists (select 1 from public.bbgh_log b where b.id = r.bbgh_id and b.doc_ver > coalesce(r.doc_ver, 0)) then
    raise exception 'Thông tin chung của BBGH đã sửa sau khi tạo hồ sơ nên PDF trình ký cần dựng lại. Mở hồ sơ (Nháp) rồi bấm "Dựng lại PDF & gửi"';
  end if;
  if not public.esign_obj_exists(r.pdf_path) then raise exception 'Chưa tải được PDF lên máy chủ. Bấm "Tải PDF lên & gửi" để thử lại'; end if;
  select count(*) into n from public.esign_signer where req_id = p_id;
  update public.esign_req set status = 'dang_ky', sent_at = now() where id = p_id;
  perform public.esign_log_add(p_id, 'gui', 'Gửi trình ký tới ' || n || ' người');
  return public.esign_get(p_id);
end $$;

-- 6. Chuông + badge từng tab ---------------------------------------------------------------------------------
create or replace function public.notif_summary() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare me uuid := auth.uid(); p public.profiles; adm boolean; mgr boolean; sc text[]; dm date; es boolean;
        res jsonb := '[]'::jsonb; hr record; n int; n2 int; t timestamptz; x text; y text; rid bigint;
        t_in int := 0; t_ret int := 0; t_es int := 0; t_his int := 0; his_new jsonb := '[]'::jsonb;
begin
  if me is null then raise exception 'Chưa đăng nhập'; end if;
  select * into p from public.profiles where id = me;
  if not found then raise exception 'Không tìm thấy hồ sơ tài khoản, liên hệ quản trị viên'; end if;
  if p.locked then raise exception 'Tài khoản đã bị khóa'; end if;
  adm := p.role = 'admin';
  mgr := not adm and p.role = 'manager';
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

  -- 2. Chuyển giao (cùng điều kiện ho_counts). Quản lý: chỉ đếm cho badge tab (xem, không xác nhận được) — không có mục chuông.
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
  if n > 0 and not mgr then
    res := res || jsonb_build_object('key', 'ho_in', 'cat', 'ho', 'count', n, 'more', n >= 100, 'at', t, 'link', '#/scan/cho-xac-nhan',
      'title', case when n >= 100 then 'Hơn 99' else n::text end || ' dòng hàng chờ xác nhận',
      'detail', 'Công đoạn trước đã giao. Xác nhận nhận hàng hoặc trả lại.');
  end if;
  select count(*), max(coalesce(h.last_at, h.created_at)) into n, t
    from public.handover h
   where h.ret_seen = false and (adm or mgr or h.from_stage = any(sc)) and exists (select 1 from public.items i where i.id = h.item_id);
  t_ret := n;
  if n > 0 and not mgr then
    res := res || jsonb_build_object('key', 'ho_ret', 'cat', 'ho', 'count', n, 'at', t, 'link', '#/scan/bi-tra-lai',
      'title', n || ' dòng hàng bị trả lại', 'detail', 'Công đoạn sau trả về. Xem lý do và xử lý lại.');
  end if;
  if not mgr then
    n := 0; t := null;
    for hr in select h.item_id, h.to_stage, h.to_visit, coalesce(h.last_at, h.created_at) as at from public.handover h
               where h.rcv_qty > 0 and (adm or h.to_stage = any(sc)) order by 4 desc loop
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
    -- LSX thuộc công đoạn của tôi vừa chuyển vào Lịch sử trong 24 giờ (giao diện tự trừ LSX đã xem, cờ lưu ở máy)
    select coalesce(jsonb_agg(jsonb_build_object('id', h.id, 'at', h.created_at) order by h.created_at desc), '[]'::jsonb) into his_new
      from (select h.id, h.created_at, h.payload from public.lsx_history h
             where h.created_at > now() - interval '24 hours' order by h.created_at desc limit 200) h
     where mgr or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(h.payload) = 'array' then h.payload else '[]' end) e
                           cross join lateral public.v8_steps(e -> 'steps') st where st.stage = any(sc));
  end if;

  return jsonb_build_object('items', res, 'now', now(),
    'tabs', jsonb_build_object('scan', t_in + t_ret, 'scan_more', t_in >= 100, 'scan_ro', mgr,
                               'esign', t_es, 'his', t_his, 'his_new', his_new));
end $$;

-- 7. Quyền -----------------------------------------------------------------------------------------------------
do $$ declare f text;
begin
  foreach f in array array['bb_txt(jsonb, integer, boolean)', 'bb_party(jsonb)', 'bb_drv(jsonb)', 'bbgh_doc_mk(jsonb, jsonb, text[], text, date)', 'bbgh_stages(public.bbgh_log)', 'bbgh_doc_legacy(public.bbgh_log)',
                           'bbgh_doc_of(public.bbgh_log)', 'bbgh_edit_block(public.bbgh_log)', 'bbgh_chk_party(jsonb, text, jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['bbgh_doc(bigint)', 'bbgh_hist(text, bigint, integer)', 'bbgh_doc_update(bigint, jsonb)', 'esign_pdf_set(bigint, integer, integer)',
                           'esign_bbgh(bigint)', 'esign_send(bigint)', 'notif_summary()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
$m0010$;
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
