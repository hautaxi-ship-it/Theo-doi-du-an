-- =====================================================================
-- 0030_tien_do_nhu_cu · Phần mềm kế hoạch khối 3 nhà máy · 23/12/2026. Chạy SAU 0029_tien_do_quet. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0029. Quy tắc: docs/quy-tac-nghiep-vu.md mục 6a (sửa sau khi duyệt Mốc 2).
-- Quy tắc tiến độ / chuyển giao GIỐNG HỆT hệ thống cũ (0021 PHẦN 2 "Bước trước tự hoàn thành theo bước sau", v81_open),
-- áp dụng cho mọi lần chuyển, kể cả khác nhà máy:
--   · Bỏ chặn nhảy cóc và chặn quét thẳng bước nhận hàng của 0029: save_scans, undo_scan trở về đúng bản cũ.
--     Lũy kế hiệu lực của bước k = lớn nhất (đã báo của bước k, của mọi bước sau k) — ecum_steps cũ, không đổi.
--     Vẫn chặn vượt SL/ĐH theo số đã báo thật và số ≤ 0. Hoàn tác bước sau thì bước trước tự trở về số của nó.
--   · Chuyển giao: mỗi lần ghi tạo dòng chờ nhận cho bước kế tiếp (trigger cũ); dòng tự đóng khi bước nhận đủ theo lũy kế hiệu lực.
--   · Nhà máy theo dõi chi tiết: app_settings 'tracked_plants' (mặc định THCK, NMK, TBCD), track_plants / track_plants_put;
--     bước của đơn vị không theo dõi (bên ngoài) tính vào nhà máy gửi đi (tdq_esteps). Dựng lại tdq_stages, scan_lookup,
--     cg_list (thêm p_plant), prog_log, bc_tien_do (thêm plant_real, ext, auto, n_auto), tq_nha_may (chỉ nhà máy theo dõi).
-- =====================================================================
do $mig$
declare v text := '0030'; nm text := 'tien_do_nhu_cu'; old record; ck text;
  b text := $m0030$
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0029' and m.name = 'tien_do_quet') then
    raise exception 'Thiếu 0029_tien_do_quet: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 1. Quét / hoàn tác: trở về ĐÚNG bản của hệ thống cũ (0002 + 0012 + 0020, lấy từ máy chủ — 0020 vá perm_need lúc chạy).
--    Không chặn nhảy cóc, không chặn quét thẳng bước nhận hàng; vẫn chặn vượt SL/ĐH theo số đã báo thật và số ≤ 0.
-- ---------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.save_scans(p_rows jsonb, p_client_id text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
 SET jit TO 'off'
AS $fn$
declare bt public.scan_batches; res jsonb;
        adm boolean; sc text[]; e jsonb; o int := 0; n int;
        a_item uuid[] := '{}'; a_stage text[] := '{}'; a_visit int[] := '{}'; a_qty numeric[] := '{}';
        v_item uuid; v_stage text; v_visit int; v_qty numeric; it public.items; nm text; g record; ids bigint[]; ls text[]; old_defer text;
begin
  perform public.perm_need('scan.t');   -- 0020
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
end $fn$;

CREATE OR REPLACE FUNCTION public.undo_scan(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
 SET jit TO 'off'
AS $fn$
declare p public.progress;
begin
  perform public.perm_need('scan.d');   -- 0020
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into p from public.progress where id = p_id for update;
  if not found then raise exception 'Không tìm thấy dòng tiến độ (có thể đã hoàn tác)'; end if;
  if p.user_id is distinct from auth.uid() or p.created_at <= now() - interval '10 minutes' then
    raise exception 'Chỉ hoàn tác được dòng do chính bạn báo trong 10 phút';
  end if;
  if exists (select 1 from public.bb_scan b where b.pid = p_id and b.bb_qty > 0) then
    raise exception 'Dòng này đã lập BBGH nên không hoàn tác được. Liên hệ quản trị viên nếu cần điều chỉnh.';
  end if;
  if exists (select 1 from public.qc_ticket q where q.item_id = p.item_id and q.stage = p.stage and q.visit = p.visit and q.status in ('open', 'scrap') and q.created_at >= p.created_at) then
    raise exception 'Bước này đã có phiếu lỗi QC sau khi báo nên không hoàn tác được. Nhờ Kiểm soát chất lượng xử lý phiếu trước.';
  end if;
  perform 1 from public.handover where from_pid = p_id for update;
  if exists (select 1 from public.handover where from_pid = p_id and (conf_qty > 0 or ret_qty > 0 or rcv_qty > 0 or bb_qty > 0)) then
    raise exception 'Dòng này đã được công đoạn kế tiếp xử lý, không hoàn tác được';
  end if;
  delete from public.bb_scan where pid = p_id;
  delete from public.handover where from_pid = p_id;
  delete from public.progress where id = p_id;
  return jsonb_build_object('ok', true, 'item_id', p.item_id, 'stage', p.stage, 'visit', p.visit, 'qty', p.qty);
end $fn$;

drop function if exists public.tdq_step_cap(uuid, text, int);

-- ---------------------------------------------------------------------------------------------------------------------
-- 2. Nhà máy theo dõi chi tiết (cấu hình app_settings 'tracked_plants', mặc định THCK, NMK, TBCD)
--    Đơn vị không theo dõi (bên ngoài): bước của nó tính vào nhà máy theo dõi gửi đi (bước theo dõi gần nhất phía trước;
--    không có thì bước theo dõi gần nhất phía sau; không có nữa thì 'NGOAI').
-- ---------------------------------------------------------------------------------------------------------------------
insert into public.app_settings (key, value) values ('tracked_plants', '["THCK", "NMK", "TBCD"]'::jsonb) on conflict (key) do nothing;

create or replace function public.track_plants() returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select array(select upper(btrim(x)) from jsonb_array_elements_text(s.value) x)
                     from public.app_settings s where s.key = 'tracked_plants' and jsonb_typeof(s.value) = 'array'),
                  array['THCK', 'NMK', 'TBCD'])
$$;

-- Quản trị viên đổi danh sách (mã nhà máy nội bộ đang dùng trong bảng plant). Ví dụ: select track_plants_put('["THCK","NMK","TBCD"]')
create or replace function public.track_plants_put(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare a text[]; bad text;
begin
  perform public.perm_admin();
  if jsonb_typeof(p) is distinct from 'array' or jsonb_array_length(p) = 0 then raise exception 'Cần danh sách mã nhà máy, ví dụ ["THCK","NMK","TBCD"]'; end if;
  a := array(select distinct upper(btrim(x)) from jsonb_array_elements_text(p) x where btrim(x) <> '');
  select string_agg(c, ', ') into bad from unnest(a) c where not exists (select 1 from public.plant g where g.code = c and g.active and g.internal);
  if bad is not null then raise exception 'Không phải nhà máy nội bộ đang dùng: %', bad; end if;
  insert into public.app_settings (key, value, updated_at) values ('tracked_plants', to_jsonb(a), now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  return to_jsonb(a);
end $$;

-- Mọi bước của chi tiết: như ecum_steps (raw = đã báo thật, cum = lũy kế hiệu lực) + nhà máy thật và nhà máy tính tiến độ (tq)
create or replace function public.tdq_esteps(p_item uuid, p_steps jsonb)
returns table(stage text, visit int, k int, raw numeric, cum numeric, plant text, tq text, workshop_name text, skind text)
language sql stable set search_path = public, pg_temp as $$
  with tp as (select public.track_plants() as a),
  s as (select e.stage, e.visit, e.k, e.raw, e.cum, x.plant, x.workshop_name, x.kind, coalesce(x.plant = any(tp.a), false) as tr
          from public.ecum_steps(p_item, p_steps) e cross join tp cross join lateral public.stage_plant(e.stage) x)
  select a.stage, a.visit, a.k, a.raw, a.cum, a.plant,
         case when a.tr then a.plant
              else coalesce((select b.plant from s b where b.tr and b.k < a.k order by b.k desc limit 1),
                            (select b.plant from s b where b.tr and b.k > a.k order by b.k limit 1), 'NGOAI') end,
         a.workshop_name, a.kind
    from s a
$$;

-- Nhà máy (theo dõi) của một công đoạn; đơn vị không theo dõi = 'NGOAI'
create or replace function public.tdq_plant_of(p_stage text) returns text
language sql stable set search_path = public, pg_temp as $$
  select case when x.plant = any(public.track_plants()) then x.plant else 'NGOAI' end from public.stage_plant(p_stage) x
$$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 3. Hàm cho giao diện (dựng lại 0029)
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.tdq_stages() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare tp text[] := public.track_plants();
begin
  perform public.perm_need('ovw.x', 'scan.x', 'rep.x', 'his.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return jsonb_build_object(
    'stages', coalesce((select jsonb_agg(jsonb_build_object('name', s.name, 'seq', s.seq, 'plant', x.plant, 'internal', x.internal,
                 'workshop', x.workshop, 'workshop_name', x.workshop_name, 'kind', x.kind,
                 'tracked', coalesce(x.plant = any(tp), false)) order by s.seq, s.name)
               from public.stages s cross join lateral public.stage_plant(s.name) x), '[]'::jsonb),
    'mine', to_jsonb(case when public.is_admin() then array(select s.name from public.stages s order by s.seq, s.name)
                          else coalesce(public.my_stages(), '{}') end),
    'tracked', to_jsonb(array(select c from unnest(tp) with ordinality u(c, o) order by
                                (select g.seq from public.plant g where g.code = c), o)),
    'plants', coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'name', p.name, 'internal', p.internal,
                 'tracked', p.code = any(tp)) order by p.seq, p.code)
               from public.plant p where p.active), '[]'::jsonb));
end $$;

-- Tra mã quét: resolve_scan của hệ thống cũ (bước chọn theo lũy kế hiệu lực; bước đã tự xong theo công đoạn sau báo "đã đủ"),
-- thêm: nhãn cũ, số đã báo thật (raw), số tối đa được ghi (SL/ĐH − raw, đúng như chặn ở save_scans), loại chuyển giao, các bước.
create or replace function public.scan_lookup(p_code text, p_stage text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare r jsonb; c text := public.scan_code_new(p_code); iid uuid; stg text := public.v8_trim(p_stage); vis int; raw numeric; req numeric;
begin
  perform public.perm_need('scan.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  r := public.resolve_scan(p_code, p_stage);
  if c is distinct from public.v8_trim(p_code) then
    r := r || jsonb_build_object('old_label', true, 'code_new', c);
  end if;
  if not coalesce((r ->> 'ok')::boolean, false) then return r; end if;
  iid := (r -> 'item' ->> 'id')::uuid; vis := (r -> 'step' ->> 'visit')::int; req := (r -> 'item' ->> 'qty')::numeric;
  raw := public.v81_cum(iid, stg, vis);
  return r || jsonb_build_object('raw', raw, 'max', greatest(req - raw, 0),
                                 'kind', case when r -> 'prev' ->> 'stage' is not null then public.cg_kind(r -> 'prev' ->> 'stage', stg) end,
                                 'steps', (select public.v81_steps(i, null, public.v8_today()) from public.items i where i.id = iid));
end $$;

-- Chuyển giao (dùng lại ho_list): thêm loại chuyển giao và nhà máy (của bước nhận; tab Bị trả lại: của bước giao) cho từng dòng,
-- lọc theo nhà máy (p_plant: mã nhà máy theo dõi, hoặc 'NGOAI').
drop function if exists public.cg_list(text, text, text, text, int);
create or replace function public.cg_list(p_view text, p_q text default null, p_stage text default null, p_after text default null,
                                          p_limit int default 20, p_plant text default null)
returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare r jsonb; pl text := nullif(upper(public.v8_trim(p_plant)), ''); side text := case when p_view = 'ret' then 'from_stage' else 'to_stage' end;
begin
  perform public.perm_need('scan.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  r := public.ho_list(p_view, p_q, p_stage, p_after, p_limit);
  if p_view = 'in' then
    return jsonb_set(r, '{batches}', coalesce((select jsonb_agg(bt || jsonb_build_object('rows', z.rows) order by bo)
             from jsonb_array_elements(r -> 'batches') with ordinality w(bt, bo)
             cross join lateral (select jsonb_agg(y.x order by y.o) as rows
                                   from (select x || jsonb_build_object('kind', public.cg_kind(x ->> 'from_stage', x ->> 'to_stage'),
                                                                        'plant', public.tdq_plant_of(x ->> side)) as x, o
                                           from jsonb_array_elements(bt -> 'rows') with ordinality u(x, o)) y
                                  where pl is null or y.x ->> 'plant' = pl) z
            where z.rows is not null), '[]'::jsonb));
  end if;
  return jsonb_set(r, '{rows}', coalesce((select jsonb_agg(y.x order by y.o)
           from (select x || jsonb_build_object('kind', public.cg_kind(x ->> 'from_stage', x ->> 'to_stage'),
                                                'plant', public.tdq_plant_of(x ->> side)) as x, o
                   from jsonb_array_elements(r -> 'rows') with ordinality u(x, o)) y
          where pl is null or y.x ->> 'plant' = pl), '[]'::jsonb));
end $$;

-- Lịch sử: như 0029, lọc nhà máy nhận thêm 'NGOAI' (mọi đơn vị không theo dõi); số lượng là số báo thật (không tự bù)
create or replace function public.prog_log(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 50) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare tp text[] := public.track_plants(); adm boolean; sc text[]; lim int; cur jsonb; ct timestamptz; cid bigint; q text; stg text; pl text; mine boolean; d1 date; d2 date;
        res jsonb; nxt text; me uuid := auth.uid();
begin
  perform public.perm_need('his.x');
  if me is null then raise exception 'Chưa đăng nhập'; end if;
  if p_f is null then p_f := '{}'::jsonb; end if;
  if jsonb_typeof(p_f) <> 'object' then raise exception 'Tham số không hợp lệ: p_f (cần đối tượng bộ lọc)'; end if;
  adm := public.is_admin(); sc := coalesce(public.my_stages(), '{}');
  lim := least(greatest(coalesce(p_limit, 50), 1), 500);
  cur := public.v81_cur(p_after);
  begin ct := (cur ->> 't')::timestamptz; cid := (cur ->> 'id')::bigint;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;
  q := nullif(lower(public.v8_trim(p_f ->> 'q')), '');
  stg := nullif(public.v8_trim(p_f ->> 'stage'), '');
  pl := nullif(upper(public.v8_trim(p_f ->> 'plant')), '');
  mine := coalesce((p_f ->> 'mine')::boolean, false);
  begin d1 := nullif(p_f ->> 'from', '')::date; d2 := nullif(p_f ->> 'to', '')::date;
  exception when others then raise exception 'Ngày lọc không hợp lệ (dạng YYYY-MM-DD)'; end;
  with r as (
    select p.id, p.created_at, p.stage, p.visit, p.qty, p.user_id, p.item_id
      from public.progress p
     where (adm or p.stage = any(sc))
       and (stg is null or p.stage = stg)
       and (not mine or p.user_id = me)
       and (d1 is null or p.created_at >= (d1::timestamp at time zone 'Asia/Ho_Chi_Minh'))
       and (d2 is null or p.created_at < ((d2 + 1)::timestamp at time zone 'Asia/Ho_Chi_Minh'))
       and (ct is null or (p.created_at, p.id) < (ct, cid))
       and (pl is null or case when pl = 'NGOAI' then not coalesce((select x.plant from public.stage_plant(p.stage) x) = any(tp), false)
                               else (select x.plant from public.stage_plant(p.stage) x) = pl end)   -- 0030: 'NGOAI' = mọi đơn vị không theo dõi
       and (q is null or exists (select 1 from public.items i where i.id = p.item_id
                                  and lower(concat_ws(' ', i.lsx, i.lsx_old, i.po, i.part_code, i.part_name)) like '%' || q || '%'))
     order by p.created_at desc, p.id desc
     limit lim + 1
  ), rn as (select r.*, row_number() over (order by r.created_at desc, r.id desc) as n from r)
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', rn.id, 'at', rn.created_at, 'stage', rn.stage, 'visit', rn.visit, 'qty', rn.qty,
           'plant', (select x.plant from public.stage_plant(rn.stage) x),
           'ext', not coalesce((select x.plant from public.stage_plant(rn.stage) x) = any(tp), false),
           'user_msnv', public.msnv_of(pr.email), 'user_name', pr.full_name, 'mine', rn.user_id = me,
           'kind', case when rn.qty < 0 then 'TRA_LAI'
                        when exists (select 1 from public.handover h where h.item_id = rn.item_id and h.to_stage = rn.stage
                                       and h.to_visit = rn.visit and h.conf_qty > 0
                                       and (h.log @> jsonb_build_array(jsonb_build_object('by', rn.user_id, 'a', 'confirm'))
                                            or h.log @> jsonb_build_array(jsonb_build_object('by', rn.user_id, 'a', 'report')))) then 'NHAN' else 'QUET' end,
           'can_undo', rn.user_id = me and rn.qty > 0 and rn.created_at > now() - interval '10 minutes'
                       and not exists (select 1 from public.handover h where h.from_pid = rn.id and (h.conf_qty > 0 or h.ret_qty > 0 or h.rcv_qty > 0 or h.bb_qty > 0)),
           'item', jsonb_build_object('id', i.id, 'lsx', i.lsx, 'lsx_old', i.lsx_old, 'item_no', i.item_no, 'part_code', i.part_code,
                                      'part_name', i.part_name, 'qty', i.qty_required, 'cancelled', i.cancel_at is not null))
           order by rn.n), '[]'::jsonb),
         (select jsonb_build_object('t', x.created_at, 'id', x.id)::text from rn x where x.n = lim and exists (select 1 from rn y where y.n > lim))
    into res, nxt
    from rn
    left join public.profiles pr on pr.id = rn.user_id
    left join public.items i on i.id = rn.item_id
   where rn.n <= lim;
  return jsonb_build_object('rows', res, 'next', nxt);
end $$;

-- Báo cáo tiến độ LSX × nhà máy × công đoạn theo lũy kế hiệu lực (như Báo cáo tiến độ cũ).
-- plant = nhà máy tính tiến độ (bước bên ngoài tính vào nhà máy gửi đi), plant_real = đơn vị thật của công đoạn, ext = bước bên ngoài.
-- auto = phần tự bù theo công đoạn sau / cụm (cum − raw), n_auto = số lượt có tự bù (bước có thể đã quên quét).
-- n_late = số LƯỢT công đoạn trễ hạn (một chi tiết ở một công đoạn). p_f: {f_lsx[], plant ('NGOAI' = bước bên ngoài), stage, q}
create or replace function public.bc_tien_do(p_f jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; sc text[]; td date := public.v8_today(); fl text[]; pl text; stg text; q text; res jsonb;
begin
  perform public.perm_need('rep.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_f is null then p_f := '{}'::jsonb; end if;
  if jsonb_typeof(p_f) <> 'object' then raise exception 'Tham số không hợp lệ: p_f (cần đối tượng bộ lọc)'; end if;
  adm := public.is_admin(); sc := coalesce(public.my_stages(), '{}');
  if jsonb_typeof(p_f -> 'f_lsx') = 'array' and jsonb_array_length(p_f -> 'f_lsx') > 0 then
    fl := array(select public.lsx_norm(x) from jsonb_array_elements_text(p_f -> 'f_lsx') x);
  end if;
  pl := nullif(upper(public.v8_trim(p_f ->> 'plant')), '');
  stg := nullif(public.v8_trim(p_f ->> 'stage'), '');
  q := nullif(lower(public.v8_trim(p_f ->> 'q')), '');
  with s as (
    select i.id, i.lsx, i.qty_required as req, e.stage, e.raw, e.cum, g.seq, e.tq as plant, coalesce(e.plant, '?') as plant_real,
           e.plant is distinct from e.tq as ext, e.workshop_name, e.skind as kind,
           coalesce(case when i.due_dates ? e.stage then public.v8_date(i.due_dates ->> e.stage) end, i.delivery_date) as due
      from public.items i
      cross join lateral public.tdq_esteps(i.id, i.steps) e
      join public.stages g on g.name = e.stage
     where i.cancel_at is null
       and (fl is null or i.lsx = any(fl))
       and (q is null or lower(concat_ws(' ', i.lsx, i.lsx_old, i.po, i.order_name, i.part_code, i.part_name)) like '%' || q || '%')
       and (adm or e.stage = any(sc))
       and (stg is null or e.stage = stg)
  ), f as (
    select * from s where pl is null or (pl = 'NGOAI' and s.ext) or (pl <> 'NGOAI' and s.plant = pl)
  )
  select jsonb_build_object(
    'rows', coalesce((select jsonb_agg(to_jsonb(z) order by z.lsx desc, z.seq, z.stage) from (
        select f.lsx, f.plant, f.plant_real, f.ext, f.workshop_name, f.stage, f.kind, min(f.seq) as seq,
               count(distinct f.id) as n_items, sum(f.req) as req, sum(least(f.cum, f.req)) as done,
               coalesce(round(100 * sum(least(f.cum, f.req)) / nullif(sum(f.req), 0))::int, 0) as pct,
               sum(least(f.cum, f.req) - least(f.raw, f.req)) as auto,
               count(*) filter (where f.cum > f.raw) as n_auto,
               count(*) filter (where f.cum >= f.req) as n_done,
               count(*) filter (where f.cum > 0 and f.cum < f.req) as n_doing,
               count(*) filter (where f.cum <= 0) as n_todo,
               count(*) filter (where f.cum < f.req and f.due < td) as n_late
          from f group by f.lsx, f.plant, f.plant_real, f.ext, f.workshop_name, f.stage, f.kind) z), '[]'::jsonb),
    'lsx', coalesce((select jsonb_agg(jsonb_build_object('code', x.code, 'plant', x.plant, 'kind', x.kind, 'order_name', x.order_name, 'po', x.po) order by x.code desc)
             from public.lsx_plan x where x.code in (select distinct f.lsx from f)), '[]'::jsonb),
    'tracked', to_jsonb(public.track_plants()),
    'today', td)
  into res;
  return res;
end $$;

-- Tổng quan theo nhà máy: CHỈ các nhà máy theo dõi (track_plants). Đếm CHI TIẾT (mỗi chi tiết một lần ở mỗi nhà máy nó đi qua,
-- theo các bước của nhà máy đó, bước bên ngoài tính vào nhà máy gửi đi): xong / đang làm / trễ hạn / chưa làm.
-- Hàng chờ nhận: dòng chuyển giao còn mở theo lũy kế hiệu lực (như v81_open), theo nhà máy nhận ('NGOAI' = đang gửi ra bên ngoài).
create or replace function public.tq_nha_may() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; sc text[]; td date := public.v8_today(); tp text[] := public.track_plants(); res jsonb;
begin
  perform public.perm_need('ovw.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  adm := public.is_admin(); sc := coalesce(public.my_stages(), '{}');
  with s as (
    select i.id, i.qty_required as req, e.cum, e.tq as plant,
           coalesce(case when i.due_dates ? e.stage then public.v8_date(i.due_dates ->> e.stage) end, i.delivery_date) as due
      from public.items i cross join lateral public.tdq_esteps(i.id, i.steps) e
     where i.cancel_at is null and (adm or e.stage = any(sc))
  ), ip as (
    select s.plant, s.id, bool_and(s.cum >= s.req) as done, bool_or(s.cum > 0) as started, bool_or(s.cum < s.req and s.due < td) as late
      from s where s.plant = any(tp) group by s.plant, s.id
  ), it as (
    select s.id, bool_and(s.cum >= s.req) as done, bool_or(s.cum > 0) as started, bool_or(s.cum < s.req and s.due < td) as late
      from s group by s.id
  ), ho as (
    select public.tdq_plant_of(h.to_stage) as plant, public.cg_kind(h.from_stage, h.to_stage) as kind, count(*) as n, sum(h.pend) as qty
      from public.handover h join public.items i on i.id = h.item_id and i.cancel_at is null
     where h.pend > 0 and public.ecum_step(h.item_id, h.to_stage, h.to_visit) < i.qty_required
       and (adm or h.to_stage = any(sc))
     group by 1, 2
  )
  select jsonb_build_object(
    'plants', coalesce((select jsonb_agg(jsonb_build_object('plant', c, 'name', p.name, 'internal', p.internal,
                 'total', coalesce(z.total, 0), 'done', coalesce(z.done, 0), 'doing', coalesce(z.doing, 0), 'late', coalesce(z.late, 0),
                 'todo', coalesce(z.todo, 0),
                 'ho_wait', coalesce((select sum(ho.n) from ho where ho.plant = c and ho.kind in ('NHA_MAY', 'BEN_NGOAI', 'XUONG')), 0))
                 order by coalesce(p.seq, 999), c)
               from unnest(tp) c left join public.plant p on p.code = c
               left join (select ip.plant, count(*) as total, count(*) filter (where ip.done) as done,
                                 count(*) filter (where not ip.done and ip.started) as doing, count(*) filter (where ip.late) as late,
                                 count(*) filter (where not ip.started) as todo
                            from ip group by ip.plant) z on z.plant = c), '[]'::jsonb),
    'items', (select jsonb_build_object('total', count(*), 'done', count(*) filter (where it.done),
                     'doing', count(*) filter (where not it.done and it.started), 'late', count(*) filter (where it.late),
                     'todo', count(*) filter (where not it.started)) from it),
    'handover', coalesce((select jsonb_agg(jsonb_build_object('plant', ho.plant, 'kind', ho.kind, 'n', ho.n, 'qty', ho.qty)
                 order by ho.plant = 'NGOAI', ho.plant, ho.kind) from ho), '[]'::jsonb),
    'tracked', to_jsonb(tp),
    'today', td)
  into res;
  return res;
end $$;

do $$ declare f text; begin
  foreach f in array array['save_scans(jsonb, text)', 'undo_scan(bigint)', 'track_plants()', 'track_plants_put(jsonb)',
                           'tdq_esteps(uuid, jsonb)', 'tdq_plant_of(text)', 'tdq_stages()', 'scan_lookup(text, text)',
                           'cg_list(text, text, text, text, int, text)', 'prog_log(jsonb, text, int)', 'bc_tien_do(jsonb)', 'tq_nha_may()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0030$;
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
