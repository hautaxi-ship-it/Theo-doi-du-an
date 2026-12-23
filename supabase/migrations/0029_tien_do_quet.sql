-- =====================================================================
-- 0029_tien_do_quet · Phần mềm kế hoạch khối 3 nhà máy · 23/12/2026. Chạy SAU 0028_chan_tu_duyet_de_xuat. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0028. Quy tắc: docs/quy-tac-nghiep-vu.md mục 6a (Mốc 2).
-- Dùng lại toàn bộ cơ chế quét / chuyển giao / hoàn tác của hệ thống cũ (progress, handover, save_scans, confirm_handovers,
-- report_received, return_handovers, undo_scan, resolve_scan, ho_list, rep_page, ovw_stats). Chỉ thêm:
--   · Nhãn QR cũ: mã LSX trên tem là mã cũ (items.lsx_old) → đổi sang mã mới rồi tra như tem mới (scan_code_new, dựng lại v81_resolve).
--   · Không nhảy cóc công đoạn khi quét trực tiếp (dựng lại save_scans): số báo ở một bước không vượt số đã làm ở bước liền trước.
--     Giữ 2 ngoại lệ của hệ thống cũ (lũy kế hiệu lực 0021): bước sau đã báo nhiều hơn (dữ liệu cũ / nhập Excel) và cụm cha đã báo đủ
--     thì bước trước được báo bù tới mức đó.
--   · Bước nhận hàng từ NHÀ MÁY KHÁC, BƯỚC BÊN NGOÀI hoặc giữa THCK ↔ Xưởng Dân dụng (khác xưởng) không quét trực tiếp được:
--     phải nhận qua Chuyển giao (confirm_handovers / report_received) để ghi bên giao, bên nhận, số lượng, thời gian.
--     cg_kind() phân loại: NHA_MAY (khác nhà máy nội bộ — tính là chuyển nhà máy), BEN_NGOAI, XUONG (cùng nhà máy khác xưởng,
--     KHÔNG tính là chuyển nhà máy), CUNG (cùng xưởng).
--   · Hoàn tác (dựng lại undo_scan, giữ nguyên quy tắc cũ: chỉ dòng của chính mình trong 10 phút, quyền scan.d, chưa bị công đoạn
--     sau xử lý / chưa lập BBGH / chưa có phiếu QC): thêm chặn khi hoàn tác làm công đoạn trước ít hơn công đoạn sau đã báo.
--   · confirm_handovers / report_received: thêm khóa theo bước nhận như save_scans để hai người nhận cùng lúc không vượt SL/ĐH.
--   · Hàm mới cho giao diện: tdq_stages, scan_lookup, cg_list, prog_log, bc_tien_do, tq_nha_may.
-- =====================================================================
do $mig$
declare v text := '0029'; nm text := 'tien_do_quet'; old record; ck text;
  b text := $m0029$
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0028' and m.name = 'chan_tu_duyet_de_xuat') then
    raise exception 'Thiếu 0028_chan_tu_duyet_de_xuat: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
  if to_regprocedure('public.save_scans(jsonb, text)') is null or to_regprocedure('public.undo_scan(bigint)') is null
     or to_regprocedure('public.confirm_handovers(jsonb)') is null or to_regprocedure('public.report_received(jsonb)') is null
     or to_regprocedure('public.v81_resolve_on(text)') is null or to_regprocedure('public.ecum_pf(uuid)') is null then
    raise exception 'Thiếu hàm quét / chuyển giao của hệ thống cũ (save_scans, undo_scan, confirm_handovers, report_received, v81_resolve_on, ecum_pf)';
  end if;
end $$;

create index if not exists progress_created_idx on public.progress (created_at desc, id desc);

-- ---------------------------------------------------------------------------------------------------------------------
-- 1. Nhãn QR cũ
-- ---------------------------------------------------------------------------------------------------------------------
-- Tem "LSX | Mục | Mã CT | Tên | SL/ĐH" (hoặc mã LSX trơn) mang mã LSX CŨ → thay bằng mã mới của đúng chi tiết đó.
-- Không khớp mã cũ nào (hoặc mã đã là mã mới) thì trả nguyên chuỗi.
create or replace function public.scan_code_new(p_code text) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare raw text := public.v8_trim(p_code); k text; pp text[]; n text[];
begin
  k := public.v8_trim(translate(regexp_replace(raw, '[\x01-\x1f]', '', 'g'), '｜│¦ǀ', '||||'));
  if k = '' then return raw; end if;
  if position('|' in k) > 0 then
    select array_agg(public.v8_trim(x) order by o) into pp from unnest(string_to_array(k, '|')) with ordinality u(x, o);
    if cardinality(pp) < 3 or public.v8_qk(pp[1]) = '' then return raw; end if;
    if exists (select 1 from public.items i where public.v8_qk(i.lsx) = public.v8_qk(pp[1])) then return raw; end if;
    select array_agg(distinct i.lsx) into n from public.items i
     where i.lsx_old is not null and public.v8_qk(i.lsx_old) = public.v8_qk(pp[1])
       and public.v8_qk(i.item_no) = public.v8_qk(pp[2]) and public.v8_qk(i.part_code) = public.v8_qk(pp[3]);
    if cardinality(n) = 1 then pp[1] := n[1]; return array_to_string(pp, ' | '); end if;
    return raw;
  end if;
  if not exists (select 1 from public.items i where lower(i.lsx) = lower(k)) then
    select array_agg(distinct i.lsx) into n from public.items i where i.lsx_old is not null and lower(i.lsx_old) = lower(k);
    if cardinality(n) = 1 then return n[1]; end if;
  end if;
  return raw;
end $$;

-- Dựng lại (0018): giữ nguyên, chỉ đổi mã cũ → mã mới trước khi tra
create or replace function public.v81_resolve(p_code text, out iid uuid, out err text) returns record
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare x uuid; e2 text; i public.items; c text := public.scan_code_new(p_code);   -- 0029
begin
  select r.iid, r.err into iid, err from public.v81_resolve_on(c) r;
  if err is null or not exists (select 1 from public.items where cancel_at is not null) then return; end if;
  select r.iid, r.err into x, e2 from public.v81_resolve_all(c) r;
  if e2 is null and x is not null then
    select * into i from public.items where id = x;
    if i.cancel_at is not null then iid := null; err := public.item_off_msg(i); end if;
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 2. Loại chuyển giao và giới hạn theo trình tự
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.cg_kind(p_from text, p_to text) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select case
    when p_from is null or p_to is null or a.plant is null or b.plant is null then 'CUNG'
    when a.plant <> b.plant then case when coalesce(a.internal, false) and coalesce(b.internal, false) then 'NHA_MAY' else 'BEN_NGOAI' end
    when coalesce(a.workshop, '') <> coalesce(b.workshop, '') then 'XUONG'
    else 'CUNG' end
  from public.stage_plant(p_from) a, public.stage_plant(p_to) b
$$;
comment on function public.cg_kind(text, text) is '0029: NHA_MAY = khác nhà máy nội bộ (tính chuyển nhà máy); BEN_NGOAI = có bước bên ngoài; XUONG = cùng nhà máy khác xưởng (THCK ↔ Xưởng Dân dụng, không tính chuyển nhà máy); CUNG = cùng xưởng';

create or replace function public.cg_kind_label(p_kind text) returns text
language sql immutable as $$
  select case p_kind when 'NHA_MAY' then 'chuyển nhà máy' when 'BEN_NGOAI' then 'bước bên ngoài'
                     when 'XUONG' then 'THCK ↔ Xưởng Dân dụng, cùng nhà máy' else 'cùng xưởng' end
$$;

-- Giới hạn lũy kế của một bước theo trình tự: bước đầu = SL/ĐH; bước sau = min(SL/ĐH, max(bước liền trước,
-- bước sau nhất đã báo, cụm cha)). need_ho: bước nhận từ nhà máy / bước bên ngoài / xưởng khác → phải nhận qua Chuyển giao.
create or replace function public.tdq_step_cap(p_item uuid, p_stage text, p_visit int,
  out step_k int, out raw_qty numeric, out req_qty numeric, out cap_qty numeric,
  out prev_stage text, out prev_visit int, out prev_qty numeric, out kind text, out need_ho boolean)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare st jsonb; later numeric; pf numeric;
begin
  select i.steps, i.qty_required into st, req_qty from public.items i where i.id = p_item;
  if not found then return; end if;
  select x.k into step_k from public.v8_steps(st) x where x.stage = p_stage and x.visit = p_visit;
  if step_k is null then return; end if;
  raw_qty := public.v81_cum(p_item, p_stage, p_visit);
  need_ho := false; kind := 'CUNG';
  if step_k = 0 then cap_qty := req_qty; return; end if;
  select x.stage, x.visit into prev_stage, prev_visit from public.v8_steps(st) x where x.k = step_k - 1;
  prev_qty := public.v81_cum(p_item, prev_stage, prev_visit);
  select coalesce(max(public.v81_cum(p_item, x.stage, x.visit)), 0) into later from public.v8_steps(st) x where x.k > step_k;
  pf := coalesce(public.ecum_pf(p_item), 0);
  cap_qty := least(req_qty, greatest(prev_qty, later, pf));
  kind := public.cg_kind(prev_stage, p_stage);
  need_ho := kind in ('NHA_MAY', 'BEN_NGOAI', 'XUONG');
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 3. Dựng lại save_scans (0002 + 0020): giữ nguyên từng bước cũ, thêm khóa bước liền trước và kiểm trình tự sau khi ghi
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.save_scans(p_rows jsonb, p_client_id text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare bt public.scan_batches; res jsonb;
        adm boolean; sc text[]; e jsonb; o int := 0; n int;
        a_item uuid[] := '{}'; a_stage text[] := '{}'; a_visit int[] := '{}'; a_qty numeric[] := '{}';
        v_item uuid; v_stage text; v_visit int; v_qty numeric; it public.items; nm text; g record; ids bigint[]; ls text[]; old_defer text;
        cp record;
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
  --    0029: khóa cả bước liền trước (để không ai hoàn tác bước trước trong lúc kiểm trình tự)
  for g in
    select distinct z.key from (
      select u.i::text || '|' || u.s || '|' || u.v as key from unnest(a_item, a_stage, a_visit) u(i, s, v)
      union
      select u.i::text || '|' || pv.stage || '|' || pv.visit
        from unnest(a_item, a_stage, a_visit) u(i, s, v)
        join public.items it3 on it3.id = u.i
        cross join lateral (select x.stage, x.visit from public.v8_steps(it3.steps) x
                             join public.v8_steps(it3.steps) y on y.k = x.k + 1 where y.stage = u.s and y.visit = u.v) pv) z
     order by z.key
  loop
    perform pg_advisory_xact_lock(hashtextextended(g.key, 780008));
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

  -- 0029: kiểm trình tự SAU khi ghi (tính cả các dòng của bước trước trong cùng lần lưu); sai thì cả lần lưu hoàn tác
  for g in select distinct u.i, u.s, u.v from unnest(a_item, a_stage, a_visit) u(i, s, v) order by 1, 2, 3 loop
    select * into cp from public.tdq_step_cap(g.i, g.s, g.v);
    select coalesce(nullif(x.part_code, ''), nullif(x.part_name, ''), 'Mục ' || x.item_no), x.lsx into nm, v_stage from public.items x where x.id = g.i;
    if cp.need_ho then
      raise exception 'Công đoạn % nhận hàng từ % (%): chi tiết % (LSX %) phải nhận ở Chuyển giao › Chờ nhận, không quét trực tiếp',
        g.s, cp.prev_stage, public.cg_kind_label(cp.kind), nm, v_stage;
    end if;
    if cp.raw_qty > cp.cap_qty then
      raise exception 'Không nhảy cóc công đoạn: chi tiết % (LSX %) — công đoạn trước % mới làm xong %, công đoạn % không được vượt (sẽ thành %)',
        nm, v_stage, cp.prev_stage, trim_scale(cp.prev_qty), g.s, trim_scale(cp.raw_qty);
    end if;
  end loop;

  select array_agg(distinct i.lsx) into ls from public.items i where i.id = any(a_item);
  perform public.lsx_summary_refresh(ls);
  res := jsonb_build_object('ok', true, 'n', cardinality(ids), 'ids', to_jsonb(ids));
  if p_client_id is not null then update public.scan_batches set result = res where client_id = p_client_id; end if;
  return res || jsonb_build_object('ho', public.ho_counts());
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 4. Dựng lại undo_scan (0002 + 0012 + 0020): giữ nguyên quy tắc cũ, thêm chặn làm công đoạn trước ít hơn công đoạn sau
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.undo_scan(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare p public.progress; st jsonb; ns text; nv int; b0 record; b1 record; k text;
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
  -- 0029: khóa bước này và bước liền sau (thứ tự cố định như save_scans), ghi nhớ giới hạn của bước sau trước khi xóa
  select i.steps into st from public.items i where i.id = p.item_id;
  select y.stage, y.visit into ns, nv from public.v8_steps(st) x join public.v8_steps(st) y on y.k = x.k + 1
   where x.stage = p.stage and x.visit = coalesce(p.visit, 1);
  for k in select z from unnest(array[p.item_id::text || '|' || p.stage || '|' || coalesce(p.visit, 1),
                                      case when ns is not null then p.item_id::text || '|' || ns || '|' || nv end]) z
            where z is not null order by z loop
    perform pg_advisory_xact_lock(hashtextextended(k, 780008));
  end loop;
  if ns is not null then select * into b0 from public.tdq_step_cap(p.item_id, ns, nv); end if;
  delete from public.bb_scan where pid = p_id;
  delete from public.handover where from_pid = p_id;
  delete from public.progress where id = p_id;
  if ns is not null then
    select * into b1 from public.tdq_step_cap(p.item_id, ns, nv);
    if b1.raw_qty > b1.cap_qty and b0.raw_qty <= b0.cap_qty then
      raise exception 'Không hoàn tác được: công đoạn sau % đã báo %, hoàn tác thì công đoạn % chỉ còn % (ít hơn công đoạn sau). Hoàn tác ở công đoạn sau trước.',
        ns, trim_scale(b1.raw_qty), p.stage, trim_scale(public.v81_cum(p.item_id, p.stage, coalesce(p.visit, 1)));
    end if;
  end if;
  return jsonb_build_object('ok', true, 'item_id', p.item_id, 'stage', p.stage, 'visit', p.visit, 'qty', p.qty);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 5. Dựng lại confirm_handovers / report_received (0002 + 0020): thêm khóa theo bước nhận trước khi đọc lũy kế
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.confirm_handovers(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e jsonb; h public.handover; q numeric; pid bigint; req numeric; cur numeric; n int := 0; b uuid := gen_random_uuid();
begin
  perform public.perm_need('scan.cg');   -- 0020
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  perform set_config('app.ho_skip', '1', true);
  for e in select * from jsonb_array_elements(p) loop
    select * into h from public.handover where id = (e->>'id')::bigint for update;
    if not found then raise exception 'Không tìm thấy dòng chuyển giao #%', e->>'id'; end if;
    if not public.ho_can(h.to_stage) then raise exception 'Bạn không thuộc công đoạn % nên không xác nhận được', h.to_stage; end if;
    q := (e->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'Số lượng xác nhận phải lớn hơn 0'; end if;
    if q > h.pend then raise exception 'Số lượng xác nhận (%) vượt số đang chờ (%) của dòng #%', q, h.pend, h.id; end if;
    perform pg_advisory_xact_lock(hashtextextended(h.item_id::text || '|' || h.to_stage || '|' || h.to_visit, 780008));   -- 0029
    select qty_required into req from public.items where id = h.item_id;
    select coalesce(sum(qty), 0) into cur from public.progress where item_id = h.item_id and stage = h.to_stage and visit = h.to_visit;
    if cur + q > req then raise exception 'Vượt SL/ĐH tại công đoạn %: đã % + % > %', h.to_stage, cur, q, req; end if;
    insert into public.progress (item_id, stage, qty, visit) values (h.item_id, h.to_stage, q, h.to_visit) returning id into pid;
    update public.handover set conf_qty = conf_qty + q, last_by = auth.uid(), last_at = now(),
      log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'confirm', 'q', q))
      where id = h.id;
    if nullif(e->>'ns', '') is not null then
      insert into public.handover (batch_id, item_id, from_stage, from_visit, to_stage, to_visit, qty, from_pid)
      values (b, h.item_id, h.to_stage, h.to_visit, e->>'ns', coalesce((e->>'nv')::int, 1), q, pid);
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('n', n);
end $$;

create or replace function public.report_received(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e jsonb; h public.handover; q numeric; pid bigint; req numeric; cur numeric; n int := 0; b uuid := gen_random_uuid();
begin
  perform public.perm_need('scan.t');   -- 0020
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  perform set_config('app.ho_skip', '1', true);
  for e in select * from jsonb_array_elements(p) loop
    select * into h from public.handover where id = (e->>'id')::bigint for update;
    if not found then raise exception 'Không tìm thấy dòng chuyển giao #%', e->>'id'; end if;
    if not public.ho_can(h.to_stage) then raise exception 'Bạn không thuộc công đoạn % nên không báo tiến độ được', h.to_stage; end if;
    q := (e->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'Số lượng phải lớn hơn 0'; end if;
    if q > h.rcv_qty then raise exception 'Số lượng (%) vượt số đã nhận chưa báo (%) của dòng #%', q, h.rcv_qty, h.id; end if;
    perform pg_advisory_xact_lock(hashtextextended(h.item_id::text || '|' || h.to_stage || '|' || h.to_visit, 780008));   -- 0029
    select qty_required into req from public.items where id = h.item_id;
    select coalesce(sum(qty), 0) into cur from public.progress where item_id = h.item_id and stage = h.to_stage and visit = h.to_visit;
    if cur + q > req then raise exception 'Vượt SL/ĐH tại công đoạn %: đã % + % > %', h.to_stage, cur, q, req; end if;
    insert into public.progress (item_id, stage, qty, visit) values (h.item_id, h.to_stage, q, h.to_visit) returning id into pid;
    update public.handover set rcv_qty = rcv_qty - q, conf_qty = conf_qty + q, last_by = auth.uid(), last_at = now(),
      log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'report', 'q', q)) where id = h.id;
    if nullif(e->>'ns', '') is not null then
      insert into public.handover (batch_id, item_id, from_stage, from_visit, to_stage, to_visit, qty, from_pid)
      values (b, h.item_id, h.to_stage, h.to_visit, e->>'ns', coalesce((e->>'nv')::int, 1), q, pid);
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('n', n);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 6. Hàm cho giao diện
-- ---------------------------------------------------------------------------------------------------------------------
-- Danh sách công đoạn kèm nhà máy / xưởng / loại; mine = công đoạn người dùng được quét
create or replace function public.tdq_stages() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_need('ovw.x', 'scan.x', 'rep.x', 'his.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return jsonb_build_object(
    'stages', coalesce((select jsonb_agg(jsonb_build_object('name', s.name, 'seq', s.seq, 'plant', x.plant, 'internal', x.internal,
                 'workshop', x.workshop, 'workshop_name', x.workshop_name, 'kind', x.kind) order by s.seq, s.name)
               from public.stages s cross join lateral public.stage_plant(s.name) x), '[]'::jsonb),
    'mine', to_jsonb(case when public.is_admin() then array(select s.name from public.stages s order by s.seq, s.name)
                          else coalesce(public.my_stages(), '{}') end),
    'plants', coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'name', p.name, 'internal', p.internal) order by p.seq, p.code)
               from public.plant p where p.active), '[]'::jsonb));
end $$;

-- Tra một mã quét ở công đoạn: như resolve_scan (dùng lại), thêm số tối đa được báo theo trình tự, cờ nhận qua Chuyển giao, nhãn cũ
create or replace function public.scan_lookup(p_code text, p_stage text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare r jsonb; cp record; c text := public.scan_code_new(p_code); mx numeric; blk text;
begin
  perform public.perm_need('scan.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  r := public.resolve_scan(p_code, p_stage);
  if c is distinct from public.v8_trim(p_code) then
    r := r || jsonb_build_object('old_label', true, 'code_new', c);
  end if;
  if not coalesce((r ->> 'ok')::boolean, false) then return r; end if;
  select * into cp from public.tdq_step_cap((r -> 'item' ->> 'id')::uuid, public.v8_trim(p_stage), (r -> 'step' ->> 'visit')::int);
  mx := greatest(least(cp.cap_qty, cp.req_qty) - cp.raw_qty, 0);
  if cp.need_ho then
    blk := format('Công đoạn %s nhận hàng từ %s (%s): nhận ở Chuyển giao › Chờ nhận, không quét trực tiếp', public.v8_trim(p_stage),
                  cp.prev_stage, public.cg_kind_label(cp.kind));
  elsif mx <= 0 then
    blk := format('Chưa báo được: công đoạn trước %s mới làm xong %s/%s (không nhảy cóc công đoạn)', cp.prev_stage,
                  trim_scale(coalesce(cp.prev_qty, 0)), trim_scale(cp.req_qty));
  end if;
  return r || jsonb_build_object('max', mx, 'raw', cp.raw_qty, 'need_ho', cp.need_ho, 'kind', cp.kind,
                                 'prev_qty', cp.prev_qty, 'prev_stage', cp.prev_stage, 'block', blk,
                                 'steps', (select public.v81_steps(i, null, public.v8_today()) from public.items i where i.id = (r -> 'item' ->> 'id')::uuid));
end $$;

-- Chuyển giao (dùng lại ho_list), thêm loại chuyển giao cho từng dòng
create or replace function public.cg_list(p_view text, p_q text default null, p_stage text default null, p_after text default null, p_limit int default 20)
returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare r jsonb;
begin
  perform public.perm_need('scan.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  r := public.ho_list(p_view, p_q, p_stage, p_after, p_limit);
  if p_view = 'in' then
    return jsonb_set(r, '{batches}', coalesce((select jsonb_agg(bt || jsonb_build_object('rows',
              coalesce((select jsonb_agg(x || jsonb_build_object('kind', public.cg_kind(x ->> 'from_stage', x ->> 'to_stage')) order by o)
                          from jsonb_array_elements(bt -> 'rows') with ordinality u(x, o)), '[]'::jsonb)) order by bo)
             from jsonb_array_elements(r -> 'batches') with ordinality w(bt, bo)), '[]'::jsonb));
  end if;
  return jsonb_set(r, '{rows}', coalesce((select jsonb_agg(x || jsonb_build_object('kind', public.cg_kind(x ->> 'from_stage', x ->> 'to_stage')) order by o)
           from jsonb_array_elements(r -> 'rows') with ordinality u(x, o)), '[]'::jsonb));
end $$;

-- Lịch sử quét / ghi tiến độ: ai, lúc nào, công đoạn nào, bao nhiêu. p_f: {q, stage, plant, mine, from, to (YYYY-MM-DD giờ VN)}
create or replace function public.prog_log(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 50) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare adm boolean; sc text[]; lim int; cur jsonb; ct timestamptz; cid bigint; q text; stg text; pl text; mine boolean; d1 date; d2 date;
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
       and (pl is null or (select x.plant from public.stage_plant(p.stage) x) = pl)
       and (q is null or exists (select 1 from public.items i where i.id = p.item_id
                                  and lower(concat_ws(' ', i.lsx, i.lsx_old, i.po, i.part_code, i.part_name)) like '%' || q || '%'))
     order by p.created_at desc, p.id desc
     limit lim + 1
  ), rn as (select r.*, row_number() over (order by r.created_at desc, r.id desc) as n from r)
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', rn.id, 'at', rn.created_at, 'stage', rn.stage, 'visit', rn.visit, 'qty', rn.qty,
           'plant', (select x.plant from public.stage_plant(rn.stage) x),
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

-- Báo cáo tiến độ gộp theo LSX × nhà máy × công đoạn (lũy kế hiệu lực như Báo cáo tiến độ cũ). p_f: {f_lsx[], plant, stage, q}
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
  with sp as materialized (
    select g.name, g.seq, x.plant, x.workshop_name, x.kind from public.stages g cross join lateral public.stage_plant(g.name) x
  ), s as (
    select i.id, i.lsx, i.qty_required as req, e.stage, e.cum, sp.seq, sp.plant, sp.workshop_name, sp.kind,
           coalesce(case when i.due_dates ? e.stage then public.v8_date(i.due_dates ->> e.stage) end, i.delivery_date) as due
      from public.items i
      cross join lateral public.ecum_steps(i.id, i.steps) e
      join sp on sp.name = e.stage
     where i.cancel_at is null
       and (fl is null or i.lsx = any(fl))
       and (q is null or lower(concat_ws(' ', i.lsx, i.po, i.order_name, i.part_code, i.part_name)) like '%' || q || '%')
       and (adm or e.stage = any(sc))
       and (stg is null or e.stage = stg)
       and (pl is null or sp.plant = pl)
  )
  select jsonb_build_object(
    'rows', coalesce((select jsonb_agg(to_jsonb(z) order by z.lsx desc, z.seq, z.stage) from (
        select s.lsx, s.plant, s.workshop_name, s.stage, s.kind, min(s.seq) as seq,
               count(distinct s.id) as n_items, sum(s.req) as req, sum(least(s.cum, s.req)) as done,
               coalesce(round(100 * sum(least(s.cum, s.req)) / nullif(sum(s.req), 0))::int, 0) as pct,
               count(*) filter (where s.cum >= s.req) as n_done,
               count(*) filter (where s.cum > 0 and s.cum < s.req) as n_doing,
               count(*) filter (where s.cum <= 0) as n_todo,
               count(*) filter (where s.cum < s.req and s.due < td) as n_late
          from s group by s.lsx, s.plant, s.workshop_name, s.stage, s.kind) z), '[]'::jsonb),
    'lsx', coalesce((select jsonb_agg(jsonb_build_object('code', x.code, 'plant', x.plant, 'kind', x.kind, 'order_name', x.order_name, 'po', x.po) order by x.code desc)
             from public.lsx_plan x where x.code in (select distinct s.lsx from s)), '[]'::jsonb),
    'today', td)
  into res;
  return res;
end $$;

-- Tổng quan sản xuất theo nhà máy: số chi tiết đang làm / trễ hạn / hoàn thành / chưa làm (theo các bước thuộc nhà máy đó),
-- và số dòng chuyển giao giữa nhà máy (xưởng) đang chờ nhận theo nhà máy nhận
create or replace function public.tq_nha_may() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; sc text[]; td date := public.v8_today(); res jsonb;
begin
  perform public.perm_need('ovw.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  adm := public.is_admin(); sc := coalesce(public.my_stages(), '{}');
  with sp as materialized (
    select g.name, x.plant from public.stages g cross join lateral public.stage_plant(g.name) x
  ), s as (
    select i.id, i.lsx, i.qty_required as req, e.cum, coalesce(sp.plant, '?') as plant,
           coalesce(case when i.due_dates ? e.stage then public.v8_date(i.due_dates ->> e.stage) end, i.delivery_date) as due
      from public.items i cross join lateral public.ecum_steps(i.id, i.steps) e left join sp on sp.name = e.stage
     where i.cancel_at is null and (adm or e.stage = any(sc))
  ), ip as (
    select s.plant, s.id, bool_and(s.cum >= s.req) as done, bool_or(s.cum > 0) as started,
           bool_or(s.cum < s.req and s.due < td) as late
      from s group by s.plant, s.id
  ), it as (
    select s.id, bool_and(s.cum >= s.req) as done, bool_or(s.cum > 0) as started, bool_or(s.cum < s.req and s.due < td) as late
      from s group by s.id
  ), ho as (
    select coalesce((select x.plant from public.stage_plant(h.to_stage) x), '?') as plant, public.cg_kind(h.from_stage, h.to_stage) as kind,
           count(*) as n, sum(h.pend) as qty
      from public.handover h join public.items i on i.id = h.item_id and i.cancel_at is null
     where h.pend > 0 and public.v81_cap(h.pend, i.qty_required, h.item_id, h.to_stage, h.to_visit) > 0
       and (adm or h.to_stage = any(sc))
     group by 1, 2
  )
  select jsonb_build_object(
    'plants', coalesce((select jsonb_agg(jsonb_build_object('plant', z.plant, 'name', p.name, 'internal', p.internal,
                 'total', z.total, 'done', z.done, 'doing', z.doing, 'late', z.late, 'todo', z.todo,
                 'ho_wait', coalesce((select sum(ho.n) from ho where ho.plant = z.plant and ho.kind in ('NHA_MAY', 'BEN_NGOAI', 'XUONG')), 0))
                 order by coalesce(p.seq, 999), z.plant)
               from (select ip.plant, count(*) as total, count(*) filter (where ip.done) as done,
                            count(*) filter (where not ip.done and ip.started) as doing, count(*) filter (where ip.late) as late,
                            count(*) filter (where not ip.started) as todo
                       from ip group by ip.plant) z left join public.plant p on p.code = z.plant), '[]'::jsonb),
    'items', (select jsonb_build_object('total', count(*), 'done', count(*) filter (where it.done),
                     'doing', count(*) filter (where not it.done and it.started), 'late', count(*) filter (where it.late),
                     'todo', count(*) filter (where not it.started)) from it),
    'handover', coalesce((select jsonb_agg(jsonb_build_object('plant', ho.plant, 'kind', ho.kind, 'n', ho.n, 'qty', ho.qty) order by ho.plant, ho.kind) from ho), '[]'::jsonb),
    'today', td)
  into res;
  return res;
end $$;

do $$ declare f text; begin
  foreach f in array array['scan_code_new(text)', 'cg_kind(text, text)', 'cg_kind_label(text)', 'tdq_step_cap(uuid, text, int)', 'tdq_stages()',
                           'scan_lookup(text, text)', 'cg_list(text, text, text, text, int)', 'prog_log(jsonb, text, int)', 'bc_tien_do(jsonb)',
                           'tq_nha_may()', 'save_scans(jsonb, text)', 'undo_scan(bigint)', 'confirm_handovers(jsonb)', 'report_received(jsonb)',
                           'v81_resolve(text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0029$;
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
