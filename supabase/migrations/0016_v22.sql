-- =====================================================================
-- 0016_v22 · Baocaotiendo SG · V22 (18/12/2026). Chạy SAU 0015_qc_scan_ok. Một giao dịch, chạy lại an toàn.
-- Gồm toàn bộ phần bổ sung sau V20 (theo thứ tự chạy):
--   A. V21: cú pháp và chống trùng LSX (Hạng mục LSX), Import theo BOM, Ghi đạt theo lần qua công đoạn.
--   B. KL/ĐH (kg) + Mô tả kỹ thuật vật tư trên chi tiết (BOM cột AX, AA).
--   C. Giữ tương thích 0015_qc_scan_ok, chỉ mục khóa ngoại còn thiếu.
--   D. Tab Nesting: lọc chi tiết theo công đoạn (công đoạn trước / sau), quyền xem / xuất Excel.
--   E. In công nghệ máy: trả thêm Mô tả kỹ thuật vật tư, Dn, Dt.
--   F. Tab Nesting dạng Thống kê LSX theo xưởng, hộp Xuất Excel.
-- Đã có version 0016 trong public.app_migrations và đủ các hàm của bản này -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- Kiểm tra sau khi chạy: sql/kiem_tra.sql (mọi dòng OK).
-- =====================================================================
do $mig$
declare v text := '0016'; nm text := 'v22'; old text;
  b text := $v22$
-- #####################################################################################################################
-- A. (trước đây 0016_v21.sql)
-- 0016_v21 · nguồn: sql/supabase_patch_v21.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0016 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- #####################################################################################################################
-- =====================================================================
-- V21 · Baocaotiendo SG · 16/12/2026 — migration 0016 (chạy SAU 0015_qc_scan_ok). Một giao dịch, chạy lại an toàn.
-- A. Cú pháp LSX = <Hạng mục>.<STT>/<Tháng> (ví dụ THUNG.12/12; STT số nguyên dương; tháng 1–12, nhận 6 hoặc 06; hạng mục không
--    phân biệt hoa thường, LƯU CHỮ HOA). Dạng chuẩn = lsx_norm(): HẠNG_MỤC.STT/TT (STT bỏ số 0 đầu, tháng 2 chữ số).
--    Danh mục Hạng mục LSX = app_settings['lsx_cats'] = {list:[{code, name}]} (Thiết lập › Hạng mục LSX; khởi tạo từ tiền tố LSX
--    đang có trong items + lsx_history). DANH MỤC TRỐNG = CHƯA BẬT KIỂM TRA (giữ nguyên hành vi cũ).
--    • import_items (Import theo mẫu): thêm kiểm cú pháp + hạng mục từng dòng (LSX đã có sẵn trong items — kể cả dạng cũ — vẫn nhận,
--      để thêm / cập nhật chi tiết của LSX đang chạy). KHÔNG chặn trùng LSX.
--    • Trigger items (thêm chi tiết / sửa LSX — cả đường PostgREST "Thêm chi tiết"): LSX mới phải đúng cú pháp + hạng mục; tự đổi về
--      cách viết đang có trong hệ thống (hoặc dạng chuẩn).
--    • import_bom (Import theo BOM): một LSX / lần, đúng cú pháp + hạng mục, CHẶN nếu LSX đã có trong items hoặc lsx_history
--      (báo đã upload lúc nào, bởi ai). Ghi qua import_items (cùng kiểm tra, cùng một giao dịch).
-- B. QC · Scan kiểm tra › "Ghi đạt": qc_item_ok(chi tiết, công đoạn, lần, ghi chú) = xác nhận đạt các LÔ CHỜ KIỂM chứa chi tiết đó
--    ở công đoạn / lần đó (ghi qc_lot như "Xác nhận đạt" ở Lô chờ kiểm, src = 'chk'). qc_item trả thêm n_wait / ok_at / ok_name.
--    qc_lot_json / qc_lot_get: thêm nguồn xác nhận.
-- =====================================================================

do $$ begin
  if to_regclass('public.qc_lot') is null or to_regprocedure('public.import_items(jsonb, text)') is null
     or to_regprocedure('public.perm_at(text, text)') is null then
    raise exception 'Chưa chạy các bản vá trước (0013 / 0014). Chạy lần lượt các file trong migrations theo số thứ tự.';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- A. LSX
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.lsx_norm(p text) returns text
language sql immutable parallel safe as $$
  select case when m is null or m[2]::numeric < 1 or m[3]::int not between 1 and 12 then null
              else upper(m[1]) || '.' || (m[2]::numeric)::text || '/' || lpad(m[3]::int::text, 2, '0') end
    from (select pg_catalog.regexp_match(coalesce(p, ''), '^\s*([A-Za-z][A-Za-z0-9]{0,19})\s*\.\s*(\d{1,9})\s*/\s*(\d{1,2})\s*$') as m) x
$$;
comment on function public.lsx_norm(text) is 'V21: dạng chuẩn LSX HẠNG_MỤC.STT/TT; null = sai cú pháp <Hạng mục>.<STT>/<Tháng>';

create index if not exists items_lsx_norm_idx on public.items (public.lsx_norm(lsx));
create index if not exists lsx_history_lsx_norm_idx on public.lsx_history (public.lsx_norm(lsx));

-- Mã hạng mục trong danh mục (chữ hoa). Rỗng = chưa bật kiểm tra.
create or replace function public.lsx_cats() returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(array_agg(distinct upper(btrim(e ->> 'code'))) filter (where coalesce(btrim(e ->> 'code'), '') <> ''), '{}')
    from public.app_settings s,
         jsonb_array_elements(case when jsonb_typeof(s.value -> 'list') = 'array' then s.value -> 'list' else '[]'::jsonb end) e
   where s.key = 'lsx_cats'
$$;

-- Lỗi LSX (null = hợp lệ). p_strict: bỏ ngoại lệ "LSX đã có trong hệ thống" (Import theo BOM).
create or replace function public.lsx_bad(p text, p_strict boolean default false) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare l text := public.v8_trim(p); c text; cats text[] := public.lsx_cats();
begin
  if l = '' then return 'thiếu LSX'; end if;
  if cardinality(cats) = 0 and not p_strict then return null; end if;
  if not p_strict and exists (select 1 from public.items i where i.lsx = l) then return null; end if;   -- LSX đang chạy (kể cả dạng cũ)
  c := public.lsx_norm(l);
  if c is null then
    return format('LSX “%s” sai cú pháp — đúng dạng <Hạng mục>.<STT>/<Tháng>, ví dụ THUNG.12/12 (STT là số nguyên dương, tháng 1–12)', l);
  end if;
  if cardinality(cats) = 0 then
    return 'Chưa có danh mục Hạng mục LSX — quản trị viên thêm ở Thiết lập › Hạng mục LSX rồi import lại';
  end if;
  if not (split_part(c, '.', 1) = any(cats)) then
    return format('Hạng mục “%s” của LSX %s chưa có trong danh mục Hạng mục LSX (Thiết lập › Hạng mục LSX) — kiểm tra lại LSX hoặc nhờ quản trị viên thêm hạng mục',
                  split_part(c, '.', 1), l);
  end if;
  return null;
end $$;

-- Trigger: chi tiết mới / đổi LSX → kiểm + đưa về cách viết đang có (hoặc dạng chuẩn)
create or replace function public.items_lsx_chk() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare m text; c text;
begin
  if tg_op = 'UPDATE' and new.lsx is not distinct from old.lsx then return new; end if;
  new.lsx := public.v8_trim(new.lsx);
  if cardinality(public.lsx_cats()) = 0 then return new; end if;
  if exists (select 1 from public.items i where i.lsx = new.lsx) then return new; end if;
  m := public.lsx_bad(new.lsx);
  if m is not null then raise exception '%', m using errcode = 'P0001'; end if;
  c := public.lsx_norm(new.lsx);
  new.lsx := coalesce((select i.lsx from public.items i where public.lsx_norm(i.lsx) = c limit 1), c);
  return new;
end $$;
revoke all on function public.items_lsx_chk() from public, anon, authenticated;
drop trigger if exists trg_items_lsx_chk on public.items;
create trigger trg_items_lsx_chk before insert or update of lsx on public.items for each row execute function public.items_lsx_chk();

-- import_items: kiểm cú pháp + hạng mục từng dòng (sửa đúng đoạn trong định nghĩa hiện hành, như 0012 / 0013)
do $$ declare d text; o text := $o$      elsif k_ino = '' then m := 'thiếu Mục';$o$;
  nw text := $n$      elsif public.lsx_bad(k_lsx) is not null then m := public.lsx_bad(k_lsx);
      elsif k_ino = '' then m := 'thiếu Mục';$n$;
begin
  d := pg_get_functiondef(to_regprocedure('public.import_items(jsonb, text)'));
  if strpos(d, 'public.lsx_bad(k_lsx)') > 0 then return; end if;
  if strpos(d, o) = 0 then raise exception 'Không tìm thấy đoạn cần sửa trong import_items'; end if;
  execute replace(d, o, nw);
end $$;

-- Import theo BOM: p_rows như import_items (≤ 5.000 dòng, MỘT LSX), p_mode 'check' | 'skip'
create or replace function public.import_bom(p_rows jsonb, p_mode text default 'check') returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare ls text[]; l text; c text; m text; n int; k int := 0; r jsonb; rows2 jsonb;
        acc jsonb := jsonb_build_object('n_new', 0, 'n_existing', 0, 'existing', '[]'::jsonb, 'errors', '[]'::jsonb, 'locked', '[]'::jsonb);
        ins int := 0; upd int := 0; skp int := 0; h record;
begin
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
  c := public.lsx_norm(l);
  perform pg_advisory_xact_lock(hashtextextended('import_bom|' || c, 0));
  select i.lsx, coalesce(i.imp_at, i.created_at) as at, coalesce(nullif(i.imp_name, ''), '') as who into h
    from public.items i where public.lsx_norm(i.lsx) = c order by coalesce(i.imp_at, i.created_at) nulls last limit 1;
  if found then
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
  return jsonb_build_object('ok', true, 'mode', p_mode, 'n', n, 'lsx', c, 'inserted', ins, 'updated', upd, 'skipped', skp);
end $$;
revoke all on function public.lsx_cats(), public.lsx_bad(text, boolean), public.import_bom(jsonb, text) from public, anon;
grant execute on function public.lsx_bad(text, boolean), public.import_bom(jsonb, text) to authenticated;
revoke all on function public.lsx_norm(text) from public, anon;
grant execute on function public.lsx_norm(text) to authenticated;

-- Khởi tạo danh mục từ tiền tố LSX đang có (chỉ khi chưa có khóa lsx_cats)
do $$ declare v jsonb; begin
  if exists (select 1 from public.app_settings where key = 'lsx_cats') then return; end if;
  select coalesce(jsonb_agg(jsonb_build_object('code', z.code, 'name', '') order by z.code), '[]'::jsonb) into v
    from (select distinct split_part(public.lsx_norm(x.lsx), '.', 1) as code
            from (select lsx from public.items union select lsx from public.lsx_history) x
           where public.lsx_norm(x.lsx) is not null) z;
  if jsonb_array_length(v) > 0 then
    insert into public.app_settings (key, value) values ('lsx_cats', jsonb_build_object('list', v));
    raise notice 'Đã khởi tạo danh mục Hạng mục LSX: % hạng mục', jsonb_array_length(v);
  else
    raise notice 'Không có LSX đúng cú pháp trong dữ liệu: danh mục Hạng mục LSX để trống (chưa bật kiểm tra LSX)';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- B. QC · Ghi đạt ở Scan kiểm tra
-- ---------------------------------------------------------------------------------------------------------------------
alter table public.qc_lot add column if not exists src text;
comment on column public.qc_lot.src is 'V21: nguồn xác nhận đạt — null = Lô chờ kiểm, chk = Scan kiểm tra (Ghi đạt)';
create index if not exists progress_item_stage_idx on public.progress (item_id, stage, visit) where qty > 0;

create or replace function public.qc_lot_json(r public.qc_lot_r) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('stage', r.stage, 'uid', r.uid, 'at', r.at, 'n', r.n, 'qty', r.qty, 'ok', r.ok,
    'by_name', (select coalesce(nullif(p.full_name, ''), split_part(p.email, '@', 1)) from public.profiles p where p.id = r.uid),
    'lsx', to_jsonb(array(select distinct i.lsx from public.items i where i.id = any(r.items) order by 1 limit 4)),
    'n_lsx', (select count(distinct i.lsx) from public.items i where i.id = any(r.items)),
    'ok_at', l.ok_at, 'ok_name', l.ok_name, 'ok_src', l.src, 'ok_note', l.note,
    'n_tk', (select count(*) from public.qc_ticket t where t.item_id = any(r.items) and t.stage = r.stage and t.created_at >= r.at and t.status <> 'deleted'),
    'can_ok', public.qc_can_edit(r.stage))
  from (select 1) d left join public.qc_lot l on l.stage = r.stage and l.uid = r.uid and l.at = r.at
$$;

do $$ declare d text; o text := $o$coalesce(nullif(l.note, ''), 'QC xác nhận đạt')$o$;
  nw text := $n$coalesce(nullif(l.note, ''), 'QC xác nhận đạt') || case when l.src = 'chk' then ' · nguồn Scan kiểm tra' else '' end$n$;
begin
  d := pg_get_functiondef(to_regprocedure('public.qc_lot_get(jsonb)'));
  if strpos(d, 'nguồn Scan kiểm tra') > 0 then return; end if;
  if strpos(d, o) = 0 then raise exception 'Không tìm thấy đoạn cần sửa trong qc_lot_get'; end if;
  execute replace(d, o, nw);
end $$;

-- Lô (người + thời điểm lưu) có chi tiết p_item ở công đoạn / lần — bỏ dòng do QC khôi phục (như qc_lot_rows)
create or replace function public.qc_item_lots(p_item uuid, p_stage text, p_visit int)
returns table (uid uuid, at timestamptz, ok boolean, ok_at timestamptz, ok_name text)
language sql stable security definer set search_path = public, pg_temp as $$
  select z.user_id, z.created_at, l.stage is not null, l.ok_at, l.ok_name
    from (select distinct p.user_id, p.created_at from public.progress p
           where p.item_id = p_item and p.stage = p_stage and p.visit = p_visit and p.qty > 0 and p.user_id is not null
             and not exists (select 1 from public.qc_log g where g.at = p.created_at and g.by = p.user_id)) z
    left join public.qc_lot l on l.stage = p_stage and l.uid = z.user_id and l.at = z.created_at
$$;
revoke all on function public.qc_item_lots(uuid, text, int) from public, anon, authenticated;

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
               'n_open', coalesce(o.n, 0), 'q_open', coalesce(o.q, 0),
               'n_lot', w.n_lot, 'n_wait', w.n_wait, 'ok_at', w.ok_at, 'ok_name', w.ok_name) order by s.k)
             from public.v8_steps(i.steps) s
             left join lateral (select count(*)::int as n, sum(t.qty) as q from public.qc_ticket t
                                 where t.item_id = i.id and t.stage = s.stage and t.visit = s.visit and t.status = 'open') o on true
             left join lateral (select count(*)::int as n_lot, (count(*) filter (where not x.ok))::int as n_wait, max(x.ok_at) as ok_at,
                                       (array_agg(x.ok_name order by x.ok_at desc) filter (where x.ok))[1] as ok_name
                                  from public.qc_item_lots(i.id, s.stage, s.visit) x) w on true), '[]'::jsonb),
    'write', to_jsonb(array(select g.name from public.stages g where public.qc_can_edit(g.name) order by g.seq, g.name)),
    'types', public.qc_types(),
    'qc', public.is_qc() or public.is_admin());
end $$;

-- Ghi đạt: xác nhận đạt các lô chờ kiểm có chi tiết này ở công đoạn / lần. Không đổi số lượng, không chặn chuyển giao.
create or replace function public.qc_item_ok(p_item uuid, p_stage text, p_visit int default 1, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare i public.items; s text := public.v8_trim(p_stage); v int := coalesce(p_visit, 1); nm text; n int; tot int; no int; pr record;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if length(coalesce(p_note, '')) > 500 then raise exception 'Ghi chú tối đa 500 ký tự'; end if;
  if s = '' or not public.qc_can_edit(s) then
    raise exception 'Bạn chưa được giao kiểm soát chất lượng công đoạn % — chỉ QC được gán công đoạn đó (hoặc quản trị viên) ghi đạt', coalesce(nullif(s, ''), '?');
  end if;
  select * into i from public.items where id = p_item;
  if not found then raise exception 'Không tìm thấy chi tiết (có thể đã chuyển vào Lịch sử) — quét lại tem'; end if;
  if not exists (select 1 from public.v8_steps(i.steps) x where x.stage = s and x.visit = v) then
    raise exception 'Chi tiết không đi qua công đoạn % (lần %)', s, v;
  end if;
  select count(*)::int into no from public.qc_ticket t where t.item_id = i.id and t.stage = s and t.visit = v and t.status = 'open';
  if no > 0 then
    raise exception 'Còn % phiếu lỗi đang mở ở % — xử lý phiếu (Đã sửa / Hủy bỏ) ở Kiểm soát chất lượng trước khi ghi đạt', no, s;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('qc_item_ok|' || i.id || '|' || s || '|' || v, 0));
  select count(*)::int into tot from public.qc_item_lots(i.id, s, v);
  if tot = 0 then raise exception '% chưa báo tiến độ chi tiết này — chưa có lô để xác nhận đạt', s; end if;
  nm := (select coalesce(nullif(full_name, ''), split_part(email, '@', 1)) from public.profiles where id = auth.uid());
  insert into public.qc_lot (stage, uid, at, ok_by, ok_name, note, src)
  select s, x.uid, x.at, auth.uid(), nm, nullif(public.v8_trim(p_note), ''), 'chk' from public.qc_item_lots(i.id, s, v) x where not x.ok
  on conflict do nothing;
  get diagnostics n = row_count;
  if n = 0 then
    select x.ok_at, x.ok_name into pr from public.qc_item_lots(i.id, s, v) x order by x.ok_at desc nulls last limit 1;
    return jsonb_build_object('ok', true, 'n', 0, 'lots', tot, 'prev_at', pr.ok_at, 'prev_name', pr.ok_name);
  end if;
  return jsonb_build_object('ok', true, 'n', n, 'lots', tot, 'at', now(), 'by', nm);
end $$;
revoke all on function public.qc_item_ok(uuid, text, int, text) from public, anon;
grant execute on function public.qc_item_ok(uuid, text, int, text) to authenticated;

notify pgrst, 'reload schema';

-- Kiểm tra sau khi chạy:
--   select version, name from public.app_migrations order by version;                  -- có 0016 v21
--   select value from public.app_settings where key = 'lsx_cats';                      -- danh mục Hạng mục LSX đã khởi tạo
--   select lsx from public.items where public.lsx_norm(lsx) is null group by 1 limit 50; -- LSX dạng cũ (vẫn chạy bình thường)

-- #####################################################################################################################
-- B. (trước đây 0017_kl_vat_tu.sql)
-- 0017_kl_vat_tu · items: KL/ĐH (kg) + Mô tả kỹ thuật vật tư (BOM cột AX, AA). Chạy SAU 0016_v21. Chạy lại an toàn.
-- #####################################################################################################################
do $$ begin
  if to_regprocedure('public.import_bom(jsonb, text)') is null then raise exception 'Thiếu 0016_v21: chạy lần lượt các file trong migrations theo số thứ tự'; end if;
end $$;

alter table public.items add column if not exists mat_desc text;
alter table public.items add column if not exists kl_dh numeric(14,3);
comment on column public.items.mat_desc is 'Mô tả thông tin kỹ thuật vật tư (BOM cột AA)';
comment on column public.items.kl_dh is 'Khối lượng trên đơn hàng, kg (BOM cột AX)';

-- Sửa đúng đoạn trong định nghĩa hiện hành (như 0012 / 0013 / 0016)
do $$ declare d text; pair text[]; f regprocedure;
begin
  foreach pair slice 1 in array array[
    ['public.v81_ct(public.items)', $o$'material', i.material,$o$, $n$'mat_desc', i.mat_desc, 'kl_dh', i.kl_dh, 'material', i.material,$n$],
    ['public.import_items(jsonb, text)', $o$else i.dt end$o$, $n$else i.dt end,
      mat_desc        = case when s.e ? 'mat_desc' then nullif(public.v8_trim(s.e ->> 'mat_desc'), '') else i.mat_desc end,
      kl_dh           = case when s.e ? 'kl_dh' then nullif(public.v8_trim(s.e ->> 'kl_dh'), '')::numeric else i.kl_dh end$n$],
    ['public.import_items(jsonb, text)', $o$receiver, order_name, tech_note, material,$o$, $n$receiver, order_name, tech_note, mat_desc, kl_dh, material,$n$],
    ['public.import_items(jsonb, text)', $o$coalesce(public.v8_trim(s.e ->> 'tech_note'), ''),$o$,
     $n$coalesce(public.v8_trim(s.e ->> 'tech_note'), ''),
           nullif(public.v8_trim(s.e ->> 'mat_desc'), ''), nullif(public.v8_trim(s.e ->> 'kl_dh'), '')::numeric,$n$],
    ['public.import_items(jsonb, text)', $o$      elsif jsonb_typeof(e -> 'steps') is distinct from 'array'$o$,
     $n$      elsif coalesce(e ->> 'kl_dh', '') !~ '^\s*(\d{1,9}(\.\d+)?)?\s*$' then m := 'KL/ĐH phải là số kg từ 0 trở lên';
      elsif jsonb_typeof(e -> 'steps') is distinct from 'array'$n$]
  ] loop
    f := to_regprocedure(pair[1]);
    d := pg_get_functiondef(f);
    if strpos(d, pair[3]) > 0 then continue; end if;
    if (length(d) - length(replace(d, pair[2], ''))) / length(pair[2]) <> 1 then
      raise exception 'Không xác định được đoạn cần sửa trong % (%)', pair[1], left(pair[2], 60);
    end if;
    execute replace(d, pair[2], pair[3]);
  end loop;
end $$;

-- Chuyển danh mục hạng mục nhập theo bản 0015_qc_scan_ok (lsx_categories, giữ nguyên) sang lsx_cats
insert into public.app_settings (key, value)
select 'lsx_cats', jsonb_build_object('list', jsonb_agg(jsonb_build_object('code', z.code, 'name', '') order by z.code))
  from (select distinct upper(btrim(x)) as code from public.app_settings s,
               jsonb_array_elements_text(case when jsonb_typeof(s.value -> 'list') = 'array' then s.value -> 'list' else '[]'::jsonb end) x
         where s.key = 'lsx_categories' and btrim(x) ~ '^[A-Za-z][A-Za-z0-9]{0,19}$'
           and upper(btrim(x)) <> all (public.lsx_cats())) z
having count(*) > 0
on conflict (key) do update set value = jsonb_set(public.app_settings.value, '{list}',
  coalesce(public.app_settings.value -> 'list', '[]'::jsonb) || (excluded.value -> 'list'));

notify pgrst, 'reload schema';

-- #####################################################################################################################
-- C. (trước đây 0018_bo_sung.sql)
-- 0018_bo_sung · Giữ tương thích 0015_qc_scan_ok + chỉ mục khóa ngoại còn thiếu. Chạy SAU 0017. Chạy lại an toàn.
-- #####################################################################################################################
do $$ begin
  if to_regprocedure('public.qc_item_ok(uuid, text, integer, text)') is null
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'items' and column_name = 'kl_dh') then
    raise exception 'Thiếu 0016 / 0017: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- Giữ tương thích 0015_qc_scan_ok: database thiếu hàm / khóa cấu hình của bản đó thì tạo lại (có rồi thì không đụng tới)
do $$ begin
  if to_regprocedure('public.qc_lot_ok_item(uuid, text, text)') is null then
    execute $fn$
create or replace function public.qc_lot_ok_item(p_item uuid, p_stage text, p_note text default null)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $f$
declare v_uid uuid; v_at timestamptz; v_result jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_item is null or nullif(public.v8_trim(p_stage), '') is null then raise exception 'Thiếu chi tiết hoặc công đoạn'; end if;
  if not public.qc_can_edit(p_stage) then
    raise exception 'Chỉ QC được phân công công đoạn % hoặc quản trị viên mới được ghi đạt', p_stage;
  end if;

  select p.user_id, p.created_at into v_uid, v_at
    from public.progress p
   where p.item_id = p_item and p.stage = p_stage and p.qty > 0 and p.user_id is not null
     and not exists (select 1 from public.qc_log g where g.at = p.created_at and g.by = p.user_id)
     and not exists (select 1 from public.qc_lot l where l.stage = p.stage and l.uid = p.user_id and l.at = p.created_at)
   order by p.created_at desc, p.id desc
   limit 1;

  if not found then
    if exists (
      select 1 from public.progress p join public.qc_lot l
        on l.stage = p.stage and l.uid = p.user_id and l.at = p.created_at
       where p.item_id = p_item and p.stage = p_stage and p.qty > 0
    ) then
      return jsonb_build_object('ok', true, 'already', true, 'n', 0, 'dup', 1);
    end if;
    raise exception 'Không có lô chờ kiểm cho chi tiết này ở công đoạn %', p_stage;
  end if;

  v_result := public.qc_lot_ok(
    jsonb_build_array(jsonb_build_object('stage', p_stage, 'uid', v_uid, 'at', v_at)),
    coalesce(p_note, 'Scan kiểm tra')
  );
  return v_result || jsonb_build_object('already', coalesce((v_result ->> 'dup')::int, 0) > 0);
end $f$

$fn$;
    revoke all on function public.qc_lot_ok_item(uuid, text, text) from public, anon;
    grant execute on function public.qc_lot_ok_item(uuid, text, text) to authenticated;
  end if;
end $$;
insert into public.app_settings (key, value, updated_at)
values ('lsx_categories', jsonb_build_object('list', '[]'::jsonb), now())
on conflict (key) do nothing;

-- Khóa ngoại chưa có chỉ mục: đổi tên / xóa công đoạn, quy trình phải quét cả bảng
create index if not exists progress_stage_idx on public.progress (stage);
create index if not exists items_process_id_idx on public.items (process_id) where process_id is not null;

notify pgrst, 'reload schema';

-- #####################################################################################################################
-- D. (trước đây 0019_nesting.sql)
-- 0019_nesting · Tab Nesting: lọc chi tiết theo công đoạn được chọn (công đoạn trước / sau), xuất Excel. Chạy SAU 0018. Chạy lại an toàn.
-- Chỉ ĐỌC dữ liệu đã có trong items; không tạo bảng, không ghi sản lượng.
-- Quyền: tab "nest" = được xem; thao tác "nest" = được xuất Excel (Nhân sự › Phân quyền). Quản trị có đủ; Quản lý chưa phân quyền tab được xem.
-- #####################################################################################################################
do $$ begin
  if to_regprocedure('public.rr_perm(text)') is null
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'items' and column_name = 'kl_dh') then
    raise exception 'Thiếu bản vá trước 0019: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- A. Quyền ------------------------------------------------------------------------------------------------------------
-- Được mở tab Nesting (giống permsOf của giao diện)
create or replace function public.nest_tab() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((
    select case
      when coalesce(p.locked, false) then false
      when p.role = 'admin' then true
      when p.role in ('manager', 'qc') then
        case when jsonb_typeof(p.perms -> 'tabs') = 'array' then (p.perms -> 'tabs') ? 'nest' else p.role = 'manager' end
      else (
        jsonb_typeof(p.perms -> 'tabs') = 'array' and (p.perms -> 'tabs') ? 'nest'
        and (jsonb_typeof(p.perms -> 'groups') is distinct from 'object'
             or not exists (select 1 from jsonb_each(p.perms -> 'groups'))
             or cardinality(coalesce(p.stages, '{}')) > 0 or nullif(p.stage, '') is not null)
      ) or (jsonb_typeof(p.perms -> 'groups') = 'object'
            and exists (select 1 from jsonb_each(p.perms -> 'groups') g where jsonb_typeof(g.value -> 'tabs') = 'array' and (g.value -> 'tabs') ? 'nest'))
    end
    from public.profiles p where p.id = auth.uid()), false)
$$;

-- Được xuất Excel Nesting
create or replace function public.nest_exp() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.nest_tab() and (public.is_admin() or case when public.is_ro() then public.rr_perm('nest') else public.has_perm('nest') end)
$$;

-- B. Trợ giúp ---------------------------------------------------------------------------------------------------------
-- Công đoạn trước | số thứ tự | công đoạn sau của st trong trình tự; đi qua nhiều lần thì nối " | " (số thứ tự nối ", ")
create or replace function public.nest_seq(p_steps jsonb, st text, out prv text, out nos text, out nxt text)
language sql stable set search_path = public, pg_temp as $$
  select string_agg(coalesce(z.p, '—'), ' | ' order by z.k), string_agg((z.k + 1)::text, ', ' order by z.k), string_agg(coalesce(z.x, '—'), ' | ' order by z.k)
    from (select s.stage, s.k, lag(s.stage) over (order by s.k) as p, lead(s.stage) over (order by s.k) as x from public.v8_steps(p_steps) s) z
   where z.stage = st
$$;

-- Cụm lắp ráp (không phải phôi): thiếu vật liệu, hoặc thiếu cả Dài, Rộng, Hình/Hộp, Dn
create or replace function public.nest_asm(i public.items) returns boolean
language sql immutable set search_path = public, pg_temp as $$
  select coalesce(btrim(i.material), '') = ''
      or (coalesce(btrim(i.dim_l), '') = '' and coalesce(btrim(i.dim_w), '') = '' and coalesce(btrim(i.shape), '') = '' and coalesce(btrim(i.dn), '') = '')
$$;

-- Ô tìm: nhiều nội dung cách nhau dấu phẩy, không phân biệt dấu / hoa thường; Mục khớp đúng số (như Lệnh & In QR), thêm Mã CT, Vật liệu
create or replace function public.nest_match(srch text, mat text, pats text[], terms text[], fl text[]) returns boolean
language sql immutable parallel safe set search_path = public, pg_temp as $$
  select pats is null
      or ('lsx'  = any(fl) and split_part(srch, E'\n', 1) like any(pats))
      or ('code' = any(fl) and split_part(srch, E'\n', 4) like any(pats))
      or ('name' = any(fl) and regexp_replace(srch, '^([^\n]*\n){4}', '') like any(pats))
      or ('item' = any(fl) and split_part(srch, E'\n', 3) = any(terms))
      or ('mat'  = any(fl) and public.v8_norm(mat) like any(pats))
$$;

create or replace function public.nest_arr(p_f jsonb, k text) returns text[]
language plpgsql immutable set search_path = public, pg_temp as $$
declare r text[];
begin
  if jsonb_typeof(p_f -> k) is null or jsonb_typeof(p_f -> k) = 'null' then return null; end if;
  if jsonb_typeof(p_f -> k) <> 'array' then raise exception 'Tham số không hợp lệ: % (cần mảng giá trị)', k; end if;
  r := array(select public.v8_trim(x) from jsonb_array_elements_text(p_f -> k) x);
  if cardinality(r) > 500 then raise exception 'Tham số không hợp lệ: mỗi bộ lọc cột tối đa 500 giá trị'; end if;
  return nullif(r, '{}');
end $$;

-- Công đoạn người dùng được xem (quản trị: tất cả; còn lại: my_stages)
create or replace function public.nest_scope() returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(array_agg(g.name order by g.seq, g.name), '{}') from public.stages g
   where public.is_admin() or g.name = any(coalesce(public.my_stages(), '{}'))
$$;

-- C. Danh sách giá trị để chọn: stage | lsx | mat | thk -----------------------------------------------------------
create or replace function public.nest_opts(p_col text, p_q text default null, p_stages text[] default null, p_limit int default 200)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare sc text[]; ss text[]; qn text; lim int := least(greatest(coalesce(p_limit, 200), 1), 1000); res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_tab() then raise exception 'Bạn chưa được cấp quyền mở tab Nesting. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if p_col is null or p_col not in ('stage', 'lsx', 'mat', 'thk') then
    raise exception 'Tham số không hợp lệ: p_col (chỉ nhận stage, lsx, mat, thk)'; end if;
  sc := public.nest_scope();
  qn := nullif(public.v8_norm(public.v8_trim(p_q)), '');
  if p_col = 'stage' then
    select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('v', g.name, 'n', coalesce(c.n, 0)) order by g.seq, g.name), '[]'::jsonb), 'more', false) into res
      from public.stages g
      left join (select u.s, count(*) as n from public.item_sum x cross join lateral unnest(x.stg) u(s) where u.s = any(sc) group by 1) c on c.s = g.name
     where g.name = any(sc) and (qn is null or strpos(public.v8_norm(g.name), qn) > 0);
    return res;
  end if;
  ss := array(select s from unnest(sc) s where s = any(coalesce(p_stages, sc)));
  with w as (
    select coalesce(public.v8_trim(case p_col when 'lsx' then x.lsx when 'mat' then i.material else i.dim_t end), '') as val, count(*) as n
      from public.item_sum x join public.items i on i.id = x.item_id
     where x.stg && ss
     group by 1
  ), f as (select val, n from w where qn is null or strpos(public.v8_norm(val), qn) > 0
  ), t as (select val, n, case when p_col = 'thk' then public.v81_thk(val) else public.v81_nat(val) end as k from f order by 3, 1 limit lim + 1)
  select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('v', val, 'n', n) order by k, val) filter (where rn <= lim), '[]'::jsonb), 'more', count(*) > lim)
    into res from (select t.*, row_number() over (order by k, val) rn from t) z;
  return res;
end $$;

-- D. Một trang chi tiết của công đoạn p_f.stage -------------------------------------------------------------------------
-- p_f: stages[] (công đoạn đã chọn), stage (đang xem), q, qf[] (lsx, code, name, item, mat), f_lsx[], f_mat[], f_thk[],
--      st (open | todo | doing | late | done, xét tại công đoạn), noasm (bỏ cụm), sort (lsx | mat)
-- Trang đầu kèm tabs = số chi tiết, số LSX, tổng SL/ĐH, KL/ĐH của TỪNG công đoạn đã chọn. Quá 200 dòng / trang: cần quyền xuất Excel.
create or replace function public.nest_page(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 50)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare td date := public.v8_today(); lim int := least(greatest(coalesce(p_limit, 50), 1), 1000);
  sc text[]; ss text[]; cs text; pats text[]; terms text[]; fl text[]; fx text[]; fm text[]; ft text[]; sst text; srt text; na boolean;
  cur jsonb; ck text; cid uuid; ids uuid[]; ks text[]; nxt text; rws jsonb; tabs jsonb; nl int;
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
  cur := public.v81_cur(p_after);
  begin ck := cur ->> 'k'; cid := (cur ->> 'id')::uuid;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;

  select array_agg(z.item_id order by z.o), array_agg(z.k order by z.o) into ids, ks
    from (select y.*, row_number() over () as o from (
            select x.item_id, case when srt = 'lsx' then x.rkey else x.dkey end as k
              from public.item_sum x join public.items i on i.id = x.item_id
             where x.stg @> array[cs]
               and public.nest_match(x.srch, i.material, pats, terms, fl)
               and (fx is null or public.v8_trim(x.lsx) = any(fx))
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

  if ck is null then
    with r as materialized (
      select u.s, x.lsx, i.qty_required as qty, i.kl_dh as kl
        from public.item_sum x join public.items i on i.id = x.item_id
        cross join lateral (select distinct g.s from unnest(x.stg) g(s) where g.s = any(ss)) u
       where x.stg && ss
         and public.nest_match(x.srch, i.material, pats, terms, fl)
         and (fx is null or public.v8_trim(x.lsx) = any(fx))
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

revoke all on function public.nest_tab(), public.nest_exp(), public.nest_scope(), public.nest_seq(jsonb, text), public.nest_asm(public.items),
  public.nest_match(text, text, text[], text[], text[]), public.nest_arr(jsonb, text) from public, anon, authenticated;
revoke all on function public.nest_opts(text, text, text[], int), public.nest_page(jsonb, text, int) from public, anon;
grant execute on function public.nest_opts(text, text, text[], int), public.nest_page(jsonb, text, int) to authenticated;

notify pgrst, 'reload schema';

-- #####################################################################################################################
-- E. (trước đây 0020_cn_cot.sql)
-- 0020_cn_cot · In công nghệ máy: trả thêm Mô tả kỹ thuật vật tư, Dn, Dt để ẩn / hiện cột khi xem trước, in, xuất. Chạy SAU 0019. Chạy lại an toàn.
-- #####################################################################################################################
create or replace function public.cn_items(p_lsx text[], p_stages text[] default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare r jsonb; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.cn_can() then raise exception 'Bạn chưa được cấp quyền "In công nghệ máy". Nhờ quản trị cấp ở Nhân sự › Phân quyền.'; end if;
  if p_lsx is null or cardinality(p_lsx) = 0 then return jsonb_build_object('rows', '[]'::jsonb); end if;
  if cardinality(p_lsx) > 100 then raise exception 'Mỗi lần chọn tối đa 100 LSX (đang chọn % LSX)', cardinality(p_lsx); end if;
  select count(*) into n from public.items i
   where i.lsx = any(p_lsx)
     and (p_stages is null or cardinality(p_stages) = 0
          or exists (select 1 from public.v8_steps(i.steps) x where x.stage = any(p_stages)));
  if n > 20000 then raise exception 'Quá nhiều chi tiết (% dòng, tối đa 20.000). Hãy chọn ít LSX hơn.', n; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', i.id, 'lsx', i.lsx, 'po', i.po, 'item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
           'qty', i.qty_required, 'material', i.material, 'dim_l', i.dim_l, 'dim_w', i.dim_w, 'dim_t', i.dim_t,
           'shape', i.shape, 'dn', i.dn, 'dt', i.dt, 'mat_desc', i.mat_desc, 'order_name', i.order_name, 'tech_note', i.tech_note,
           'steps', (select coalesce(jsonb_agg(x.stage order by x.k), '[]'::jsonb) from public.v8_steps(i.steps) x),
           'chain', (select coalesce(jsonb_agg(case when x.visit > 1 then x.stage || ' (lần ' || x.visit || ')' else x.stage end order by x.k), '[]'::jsonb)
                       from public.v8_steps(i.steps) x))
         order by i.lsx, public.v81_nat(i.item_no), i.part_code), '[]'::jsonb)
    into r
    from public.items i
   where i.lsx = any(p_lsx)
     and (p_stages is null or cardinality(p_stages) = 0
          or exists (select 1 from public.v8_steps(i.steps) x where x.stage = any(p_stages)));
  return jsonb_build_object('rows', r);
end $$;
revoke all on function public.cn_items(text[], text[]) from public, anon;
grant execute on function public.cn_items(text[], text[]) to authenticated;

notify pgrst, 'reload schema';

-- #####################################################################################################################
-- F. (trước đây 0021_nesting_tk.sql)
-- 0021_nesting_tk · Tab Nesting dạng Thống kê LSX: bảng LSX × công đoạn (Số món / SL/ĐH / KL/ĐH), nhóm cột theo xưởng;
-- hộp Xuất Excel (Chi tiết công đoạn / Công đoạn trước, sau / Theo xưởng, kèm 3 sheet thống kê). Chạy SAU 0020. Chạy lại an toàn.
-- Chỉ ĐỌC dữ liệu; không tạo bảng. Quyền dùng lại của 0019: tab "nest" = xem; thao tác "nest" = xuất / ghi Excel.
-- Xưởng của công đoạn = Nhóm công đoạn ở Thiết lập (app_settings 'stage_groups'); chưa gán nhóm thì lấy Nhà máy; không có thì để trống.
-- #####################################################################################################################
do $$ begin
  if to_regprocedure('public.nest_scope()') is null or to_regprocedure('public.nest_exp()') is null then
    raise exception 'Thiếu bản vá trước 0021: chạy lần lượt các file trong migrations theo số thứ tự (cần 0019_nesting)';
  end if;
end $$;

-- A. Trợ giúp ---------------------------------------------------------------------------------------------------------
-- Tên xưởng (nhóm công đoạn) của st theo cấu hình stage_groups
create or replace function public.nest_grp(sg jsonb, st text) returns text
language sql immutable parallel safe set search_path = public, pg_temp as $$
  select coalesce(
    (select nullif(btrim(x ->> 'n'), '')
       from jsonb_array_elements(case when jsonb_typeof(sg -> 'sub') = 'array' then sg -> 'sub' else '[]'::jsonb end) x
      where jsonb_typeof(x) = 'object'
        and x ->> 'id' = (case when jsonb_typeof(sg -> 'smap') = 'object' then sg -> 'smap' ->> st end)
      limit 1),
    (select nullif(btrim(sg -> 'map' ->> st), '')
      where jsonb_typeof(sg -> 'map') = 'object' and jsonb_typeof(sg -> 'list') = 'array' and (sg -> 'list') ? (sg -> 'map' ->> st)),
    '')
$$;

-- LSX khớp ô tìm (LSX, tên đơn hàng; nhiều nội dung cách nhau dấu phẩy) và trạng thái (open = chưa xong, done = đã xong),
-- chỉ LSX có chi tiết thuộc công đoạn sc. k = khóa sắp xếp tự nhiên (BUS.2 trước BUS.10).
create or replace function public.nest_lsxf(p_q text, p_st text, sc text[])
returns table(lsx text, name text, k text)
language sql stable set search_path = public, pg_temp as $$
  with p as (select nullif(array(select public.v81_pat(t) from regexp_split_to_table(coalesce(p_q, ''), '[,;\n]+') t
                                   where public.v8_trim(t) <> ''), '{}') as pats)
  select s.lsx, coalesce(s.order_name, ''), public.v81_nat(s.lsx)
    from public.lsx_summary s, p
   where (coalesce(p_st, '') = '' or (p_st = 'open' and s.done_at is null) or (p_st = 'done' and s.done_at is not null))
     and (p.pats is null or public.v8_norm(s.lsx || ' ' || coalesce(s.order_name, '')) like any(p.pats))
     and exists (select 1 from public.item_sum x where x.lsx = s.lsx and x.stg && sc)
$$;

-- B. Cột công đoạn (theo thứ tự Thiết lập) kèm xưởng; n = số chi tiết của các LSX p_lsx có công đoạn đó (p_lsx null = mọi LSX)
create or replace function public.nest_cols(p_lsx text[] default null)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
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
    left join (select u.s, count(*) as n
                 from public.item_sum x
                cross join lateral (select distinct z.s from unnest(x.stg) z(s) where z.s = any(sc)) u
                where x.stg && sc and (p_lsx is null or x.lsx = any(p_lsx))
                group by 1) c on c.s = g.name
   where g.name = any(sc);
  return r;
end $$;

-- C. Danh sách LSX để chọn (hộp Xuất Excel / Ghi thống kê): {rows:[{lsx, name, n}], more}
create or replace function public.nest_lsx(p_q text default null, p_st text default 'open', p_limit int default 500)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare sc text[]; lim int := least(greatest(coalesce(p_limit, 500), 1), 1000); r jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_tab() then raise exception 'Bạn chưa được cấp quyền mở tab Nesting. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if coalesce(p_st, '') not in ('', 'open', 'done') then raise exception 'Tham số không hợp lệ: p_st (chỉ nhận open, done hoặc để trống)'; end if;
  sc := public.nest_scope();
  with l as (select f.lsx, f.name, f.k from public.nest_lsxf(p_q, p_st, sc) f order by f.k, f.lsx limit lim + 1),
       n as (select l.*, row_number() over (order by l.k, l.lsx) as o,
                    (select count(*) from public.item_sum x where x.lsx = l.lsx and x.stg && sc) as c from l)
  select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('lsx', n.lsx, 'name', n.name, 'n', n.c) order by n.o) filter (where n.o <= lim), '[]'::jsonb),
                            'more', count(*) > lim)
    into r from n;
  return r;
end $$;

-- D. Bảng thống kê: mỗi dòng 1 LSX, v = {công đoạn: [số món, SL/ĐH, KL/ĐH]}
-- p_f: q (tìm LSX / tên đơn hàng), st (open | done | trống = tất cả), lsx[] (chỉ các LSX này; tối đa 500)
-- p_after = vị trí trang trước trả về ("next"). Trang đầu kèm cols = [{s, g, t:[tổng số món, SL/ĐH, KL/ĐH]}] và total = số LSX.
-- Quá 200 LSX / lần: cần quyền "Xuất Excel Nesting" (dùng khi ghi thống kê vào Excel).
create or replace function public.nest_stat(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 50)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare lim int := least(greatest(coalesce(p_limit, 50), 1), 500); sc text[]; sg jsonb; sst text; lx text[]; off int;
  pg text[]; nxt text; rws jsonb; cols jsonb; tot int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_tab() then raise exception 'Bạn chưa được cấp quyền mở tab Nesting. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if lim > 200 and not public.nest_exp() then raise exception 'Bạn chưa được cấp quyền “Xuất Excel Nesting”. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  p_f := coalesce(p_f, '{}'::jsonb);
  if jsonb_typeof(p_f) <> 'object' then raise exception 'Tham số không hợp lệ: p_f (cần đối tượng bộ lọc)'; end if;
  sst := nullif(p_f ->> 'st', '');
  if sst is not null and sst not in ('open', 'done') then raise exception 'Tham số không hợp lệ: st (chỉ nhận open, done hoặc để trống)'; end if;
  lx := public.nest_arr(p_f, 'lsx');
  begin off := coalesce(nullif(p_after, '')::int, 0);
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;
  if off < 0 then raise exception 'Tham số không hợp lệ: p_after'; end if;
  sc := public.nest_scope();

  select array_agg(f.lsx order by f.k, f.lsx) into pg
    from (select l.lsx, l.k from public.nest_lsxf(p_f ->> 'q', sst, sc) l
           where lx is null or l.lsx = any(lx)
           order by l.k, l.lsx offset off limit lim + 1) f;
  if coalesce(cardinality(pg), 0) > lim then nxt := (off + lim)::text; pg := pg[1:lim]; end if;

  with v as (
    select x.lsx, u.s, count(*) as n, coalesce(sum(i.qty_required), 0) as q, coalesce(sum(i.kl_dh), 0) as k
      from public.item_sum x join public.items i on i.id = x.item_id
     cross join lateral (select distinct z.s from unnest(x.stg) z(s) where z.s = any(sc)) u
     where x.lsx = any(coalesce(pg, '{}')) and x.stg && sc
     group by 1, 2)
  select coalesce(jsonb_agg(jsonb_build_object('lsx', o.l, 'name', coalesce(s.order_name, ''),
           'v', coalesce((select jsonb_object_agg(v.s, jsonb_build_array(v.n, round(v.q, 3), round(v.k, 3))) from v where v.lsx = o.l), '{}'::jsonb))
           order by o.o), '[]'::jsonb)
    into rws
    from unnest(coalesce(pg, '{}')) with ordinality o(l, o)
    left join public.lsx_summary s on s.lsx = o.l;

  if off > 0 then return jsonb_build_object('rows', rws, 'next', nxt); end if;

  select a.value into sg from public.app_settings a where a.key = 'stage_groups';
  with f as materialized (select l.lsx from public.nest_lsxf(p_f ->> 'q', sst, sc) l where lx is null or l.lsx = any(lx)),
       t as (select u.s, count(*) as n, coalesce(sum(i.qty_required), 0) as q, coalesce(sum(i.kl_dh), 0) as k
               from f join public.item_sum x on x.lsx = f.lsx join public.items i on i.id = x.item_id
              cross join lateral (select distinct z.s from unnest(x.stg) z(s) where z.s = any(sc)) u
              where x.stg && sc
              group by 1)
  select coalesce(jsonb_agg(jsonb_build_object('s', g.name, 'g', public.nest_grp(sg, g.name),
           't', jsonb_build_array(coalesce(t.n, 0), round(coalesce(t.q, 0), 3), round(coalesce(t.k, 0), 3))) order by g.seq, g.name), '[]'::jsonb),
         (select count(*) from f)
    into cols, tot
    from public.stages g left join t on t.s = g.name
   where g.name = any(sc);
  return jsonb_build_object('rows', rws, 'next', nxt, 'cols', cols, 'total', tot);
end $$;

-- E. Chi tiết để xuất Excel: chi tiết của các LSX p_lsx có ít nhất 1 công đoạn trong p_stages (null / rỗng = mọi công đoạn được xem),
-- theo thứ tự BOM. chain = toàn bộ trình tự công đoạn của chi tiết (để tính Công đoạn, CĐ trước / sau, số thứ tự từng công đoạn).
create or replace function public.nest_xrows(p_lsx text[], p_stages text[] default null, p_after text default null, p_limit int default 1000)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare lim int := least(greatest(coalesce(p_limit, 1000), 1), 2000); sc text[]; ss text[]; cur jsonb; ck text; cid uuid;
  ids uuid[]; ks text[]; nxt text; rws jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_exp() then raise exception 'Bạn chưa được cấp quyền “Xuất Excel Nesting”. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if p_lsx is null or cardinality(p_lsx) = 0 then return jsonb_build_object('rows', '[]'::jsonb, 'next', null); end if;
  if cardinality(p_lsx) > 500 then raise exception 'Mỗi lần xuất tối đa 500 LSX (đang chọn % LSX)', cardinality(p_lsx); end if;
  sc := public.nest_scope();
  ss := case when p_stages is null or cardinality(p_stages) = 0 then sc else array(select s from unnest(sc) s where s = any(p_stages)) end;
  if cardinality(ss) = 0 then return jsonb_build_object('rows', '[]'::jsonb, 'next', null); end if;
  cur := public.v81_cur(p_after);
  begin ck := cur ->> 'k'; cid := (cur ->> 'id')::uuid;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;

  select array_agg(z.item_id order by z.rkey, z.item_id), array_agg(z.rkey order by z.rkey, z.item_id) into ids, ks
    from (select x.item_id, x.rkey from public.item_sum x
           where x.lsx = any(p_lsx) and x.stg && ss
             and (ck is null or (x.rkey, x.item_id) > (ck collate "C", cid))
           order by x.rkey, x.item_id limit lim + 1) z;
  if coalesce(cardinality(ids), 0) > lim then nxt := jsonb_build_object('k', ks[lim], 'id', ids[lim])::text; ids := ids[1:lim]; end if;

  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'lsx', i.lsx, 'order_name', i.order_name, 'item_no', i.item_no,
           'part_code', i.part_code, 'part_name', i.part_name, 'material', i.material, 'dim_l', i.dim_l, 'dim_w', i.dim_w, 'dim_t', i.dim_t,
           'shape', i.shape, 'dn', i.dn, 'dt', i.dt, 'sp', i.qty_per_product, 'qty', i.qty_required, 'kl_dh', i.kl_dh, 'tech_note', i.tech_note,
           'chain', (select coalesce(jsonb_agg(s.stage order by s.k), '[]'::jsonb) from public.v8_steps(i.steps) s)) order by o.o), '[]'::jsonb)
    into rws
    from unnest(coalesce(ids, '{}')) with ordinality o(id, o)
    join public.items i on i.id = o.id;
  return jsonb_build_object('rows', rws, 'next', nxt);
end $$;

revoke all on function public.nest_grp(jsonb, text), public.nest_lsxf(text, text, text[]) from public, anon, authenticated;
revoke all on function public.nest_cols(text[]), public.nest_lsx(text, text, int), public.nest_stat(jsonb, text, int),
  public.nest_xrows(text[], text[], text, int) from public, anon;
grant execute on function public.nest_cols(text[]), public.nest_lsx(text, text, int), public.nest_stat(jsonb, text, int),
  public.nest_xrows(text[], text[], text, int) to authenticated;

notify pgrst, 'reload schema';
$v22$;
begin
  if to_regclass('public.app_migrations') is null then raise exception 'Chưa có bảng app_migrations: chạy 0000_baseline.sql trước'; end if;
  perform pg_advisory_xact_lock(hashtext('public.app_migrations'));
  select m.checksum into old from public.app_migrations m where m.version = v;
  -- Chỉ bỏ qua khi phần cuối của bản này thật sự đã có (số 0016 từng được dùng thử cho bản khác)
  if found and to_regprocedure('public.nest_xrows(text[], text[], text, int)') is not null then
    raise notice 'Bỏ qua % (%): đã chạy%', v, nm,
      case when old is distinct from md5(b) and old <> 'baseline' then ' — LƯU Ý: nội dung khác bản đã chạy' else '' end;
    return;
  end if;
  execute b;
  insert into public.app_migrations (version, name, checksum) values (v, nm, md5(b))
    on conflict (version) do update set name = excluded.name, checksum = excluded.checksum, applied_at = now();
  raise notice 'Đã chạy % (%)', v, nm;
end $mig$;
