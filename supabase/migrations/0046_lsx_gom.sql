-- =====================================================================
-- 0046 · LSX gom nhiều PO theo tuần (Mốc 5C, quy tắc mục 13).
-- LSX gom: cùng khách hàng, cùng mã sản phẩm, cùng nhà máy đầu mối. lsx_plan.qty là SL sản xuất của tuần (một BOM chung);
-- lsx_po_line chỉ là phân bổ thành phẩm cho các dòng PO (theo hạn giao). qty − đã phân bổ = "Chưa phân bổ / Tồn chờ PO".
-- Chạy lại an toàn.
-- =====================================================================
alter table public.lsx_plan add column if not exists gom boolean not null default false;
alter table public.lsx_plan add column if not exists sp_code text references public.san_pham(code) on update cascade;
alter table public.lsx_plan add column if not exists customer_id bigint references public.customer(id);
alter table public.lsx_plan add column if not exists tuan date;
create index if not exists lsx_plan_gom_idx on public.lsx_plan (customer_id, sp_code, plant, tuan) where gom;
alter table public.lsx_plan drop constraint if exists lsx_plan_src_chk;
alter table public.lsx_plan add constraint lsx_plan_src_chk check (src in ('PO', 'PHIEU', 'BLD', 'DU_BAO'));
alter table public.lsx_plan drop constraint if exists lsx_plan_src_ok;
alter table public.lsx_plan add constraint lsx_plan_src_ok check (case src
  when 'PO' then gom or btrim(po) <> ''
  when 'DU_BAO' then gom
  when 'PHIEU' then btrim(coalesce(req_no, '')) <> '' and btrim(coalesce(req_approver, '')) <> '' and req_date is not null
  when 'BLD' then btrim(coalesce(purpose, '')) <> ''
  else false end);
alter table public.lsx_plan drop constraint if exists lsx_plan_gom_ok;
alter table public.lsx_plan add constraint lsx_plan_gom_ok check (not gom or (kind = 'L' and sp_code is not null and customer_id is not null and tuan is not null and qty > 0 and po_id is null));
alter table public.lsx_request drop constraint if exists lsx_request_kind_check;
alter table public.lsx_request add constraint lsx_request_kind_check check (kind in ('DUNG', 'TIEP_TUC', 'HUY', 'DOI_HAN', 'DOI_KH'));

-- Mọi LSX (không tính riêng hủy) có dính tới một PO: lệnh thường theo po_id, lệnh gom theo phân bổ
create or replace function public.po_lsx_codes(p_po bigint) returns setof text
language sql stable security definer set search_path = public, pg_temp as $$
  select code from public.lsx_plan where po_id = p_po
  union
  select k.lsx_code from public.po_line l join public.lsx_po_line k on k.line_id = l.id where l.po_id = p_po
$$;

-- Thành phẩm của một LSX dành cho một dòng PO. Lệnh gom: chia theo hạn giao (sớm trước; cùng ngày thì PO nhận trước).
create or replace function public.lsx_hm_co(p_code text, p_line bigint) returns numeric
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; xong numeric; truoc numeric; q numeric;
begin
  select * into x from public.lsx_plan where code = p_code;
  if not x.gom then
    return coalesce((select floor(k.qty * public.lsx_hm_ready(p_code, p_line)) from public.lsx_po_line k where k.lsx_code = p_code and k.line_id = p_line), 0);
  end if;
  xong := floor(x.qty * public.lsx_ready_ratio(p_code) + 0.000001);
  select z.truoc, z.qty into truoc, q from (
    select k.line_id, k.qty, coalesce(sum(k.qty) over (order by coalesce(k.due, l.due), o.received_date, o.id, l.seq
             rows between unbounded preceding and 1 preceding), 0) as truoc
      from public.lsx_po_line k join public.po_line l on l.id = k.line_id join public.po o on o.id = l.po_id
     where k.lsx_code = p_code) z where z.line_id = p_line;
  return greatest(0, least(coalesce(q, 0), xong - coalesce(truoc, 0)));
end $$;

-- Thành phẩm đã có của một dòng PO (mọi LSX), tính cả phần đã giao
create or replace function public.po_line_co(p_line bigint) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  select greatest(public.bb_done(p_line), least((select qty from public.po_line where id = p_line),
    coalesce((select sum(public.lsx_hm_co(k.lsx_code, p_line)) from public.lsx_po_line k
      join public.lsx_plan z on z.code = k.lsx_code where k.line_id = p_line and z.status <> 'HUY' and z.kind <> 'F'), 0)))
$$;

-- Đợt sản xuất của lệnh gom bám theo hạn giao các PO; hạn LSX = hạn sớm nhất (chưa có PO: cuối tuần sản xuất)
create or replace function public.lsx_gom_sau(p_code text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; han date; r record; n int := 0; bd date;
begin
  select * into x from public.lsx_plan where code = p_code;
  select min(due) into han from public.lsx_po_line where lsx_code = p_code;
  update public.lsx_plan set due_date = coalesce(han, x.tuan + 6) where code = p_code;
  delete from public.lsx_dot_line where lsx_code = p_code;
  delete from public.lsx_dot where lsx_code = p_code;
  bd := coalesce(x.start_date, x.tuan);
  for r in select due, sum(qty) as q from public.lsx_po_line where lsx_code = p_code group by due order by due loop
    n := n + 1;
    insert into public.lsx_dot (lsx_code, no, qty, start_date, due_date) values (p_code, n, r.q, least(bd, r.due), r.due);
    insert into public.lsx_dot_line (lsx_code, no, line_id, qty) select p_code, n, line_id, qty from public.lsx_po_line where lsx_code = p_code and due = r.due;
  end loop;
end $$;

-- Ghi phân bổ của lệnh gom: p_lines [{line_id, qty}] là TOÀN BỘ phân bổ mới. Khóa dòng PO trước (0043).
create or replace function public.lsx_gom_ghi(p_code text, p_lines jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; e jsonb; r record; q numeric; con numeric; tong numeric := 0; cu jsonb; ids bigint[] := '{}';
begin
  perform public.lsx_khoa_lsx(p_code, p_lines);
  select * into x from public.lsx_plan where code = p_code for update;
  if not found or not x.gom then raise exception 'LSX % không phải lệnh gom PO', p_code; end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
  select coalesce(jsonb_object_agg(line_id, jsonb_build_object('qty', qty, 'xep_at', xep_at)), '{}'::jsonb) into cu from public.lsx_po_line where lsx_code = x.code;
  delete from public.lsx_po_line where lsx_code = x.code;
  for e in select z from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) z loop
    q := public.dh_num(e ->> 'qty', 'Số lượng phân bổ');
    continue when q is null or q = 0;
    select l.id, l.name, l.qty, l.due, l.code, o.po_no, o.plant, o.customer_id, o.chi_phap_nhan, o.status_manual into r
      from public.po_line l join public.po o on o.id = l.po_id where l.id = (e ->> 'line_id')::bigint;
    if not found then raise exception 'Không tìm thấy hạng mục PO'; end if;
    if q < 0 then raise exception 'Số lượng phân bổ không được âm'; end if;
    if r.customer_id <> x.customer_id then raise exception 'PO % khác khách hàng: lệnh gom chỉ gồm PO cùng khách hàng', r.po_no; end if;
    if upper(btrim(coalesce(r.code, ''))) <> x.sp_code then raise exception 'PO % khác sản phẩm: lệnh gom chỉ gồm sản phẩm %', r.po_no, x.sp_code; end if;
    if r.plant <> x.plant then raise exception 'PO % khác nhà máy đầu mối (%)', r.po_no, r.plant; end if;
    if r.chi_phap_nhan then raise exception 'PO %: chỉ đứng pháp nhân, không gom vào lệnh này', r.po_no; end if;
    if r.status_manual = 'HUY' then raise exception 'PO % đã hủy', r.po_no; end if;
    if r.id = any(ids) then raise exception 'Hạng mục bị lặp'; end if;
    select r.qty - coalesce(sum(k.qty), 0) into con from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code
     where k.line_id = r.id and z.kind = 'L' and z.status <> 'HUY';
    if q > con then raise exception 'PO %: phân bổ % vượt số còn chưa lập LSX (%)', r.po_no, trim_scale(q), trim_scale(greatest(con, 0)); end if;
    insert into public.lsx_po_line (lsx_code, line_id, qty, due, xep_at) values (x.code, r.id, q, r.due,
      coalesce((cu -> r.id::text ->> 'xep_at')::timestamptz, clock_timestamp()));
    ids := ids || r.id; tong := tong + q;
  end loop;
  if tong > x.qty then raise exception 'Tổng phân bổ cho PO (%) vượt số lượng của LSX (%)', trim_scale(tong), trim_scale(x.qty); end if;
  perform public.lsx_gom_sau(x.code);
end $$;

-- Phần còn dư của các lệnh gom tự phân bổ cho dòng PO mới cùng khách × sản phẩm × nhà máy (tuần sớm trước)
create or replace function public.lsx_gom_tu_pb(p_po bigint) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare o public.po; l record; z record; con numeric; lay numeric; n int;
begin
  select * into o from public.po where id = p_po;
  if not found or o.chi_phap_nhan or o.status_manual is not null then return; end if;
  if not exists (select 1 from public.lsx_plan where gom and customer_id = o.customer_id and plant = o.plant and status <> 'HUY') then return; end if;
  perform public.lsx_khoa_dong(array(select id from public.po_line where po_id = p_po));
  for l in select * from public.po_line where po_id = p_po and btrim(coalesce(code, '')) <> '' order by due, seq loop
    select l.qty - coalesce(sum(k.qty), 0) into con from public.lsx_po_line k join public.lsx_plan y on y.code = k.lsx_code
     where k.line_id = l.id and y.kind = 'L' and y.status <> 'HUY';
    for z in select code, qty from public.lsx_plan where gom and customer_id = o.customer_id and plant = o.plant and status <> 'HUY'
              and sp_code = upper(btrim(l.code)) order by tuan, code for update loop
      exit when con <= 0;
      select least(con, z.qty - coalesce(sum(qty), 0)) into lay from public.lsx_po_line where lsx_code = z.code;
      continue when lay <= 0;
      insert into public.lsx_po_line (lsx_code, line_id, qty, due, xep_at) values (z.code, l.id, lay, l.due, clock_timestamp())
      on conflict (lsx_code, line_id) do update set qty = public.lsx_po_line.qty + excluded.qty;
      con := con - lay;
      perform public.lsx_gom_sau(z.code);
      perform public.lsx_log_add(z.code, 'PHAN_BO', format('Tự phân bổ %s cho PO %s (%s)', trim_scale(lay), o.po_no, l.name));
    end loop;
  end loop;
end $$;

-- Trả lại phân bổ cũ sau khi sửa PO: đúng lệnh cũ, không quá số còn lại của dòng và của lệnh
create or replace function public.lsx_gom_hoi(p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare e jsonb; l public.po_line; z public.lsx_plan; q numeric;
begin
  for e in select v from jsonb_array_elements(coalesce(p, '[]'::jsonb)) v loop
    select * into l from public.po_line where id = (e ->> 'l')::bigint;
    continue when not found;
    select * into z from public.lsx_plan where code = e ->> 'c' for update;
    continue when not exists (select 1 from public.po o where o.id = l.po_id and o.customer_id = z.customer_id and o.plant = z.plant
                                and not o.chi_phap_nhan and upper(btrim(l.code)) = z.sp_code);
    q := least((e ->> 'q')::numeric,
               l.qty - coalesce((select sum(k.qty) from public.lsx_po_line k join public.lsx_plan y on y.code = k.lsx_code
                                  where k.line_id = l.id and y.kind = 'L' and y.status <> 'HUY'), 0),
               z.qty - coalesce((select sum(k.qty) from public.lsx_po_line k where k.lsx_code = z.code), 0));
    continue when q <= 0;
    insert into public.lsx_po_line (lsx_code, line_id, qty, due, xep_at) values (z.code, l.id, q, l.due, coalesce((e ->> 'x')::timestamptz, clock_timestamp()));
  end loop;
  perform public.lsx_gom_sau(c) from (select distinct v ->> 'c' as c from jsonb_array_elements(coalesce(p, '[]'::jsonb)) v) t;
end $$;

-- Đổi SL / ngày bắt đầu của lệnh gom (đã kiểm quyền và vùng khóa ở nơi gọi)
create or replace function public.lsx_gom_ap(p_code text, p_qty numeric, p_start date) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; pb numeric; r record; cd text[];
begin
  select * into x from public.lsx_plan where code = p_code for update;
  select coalesce(sum(qty), 0) into pb from public.lsx_po_line where lsx_code = x.code;
  if p_qty is null or p_qty <= 0 then raise exception 'Số lượng LSX phải lớn hơn 0'; end if;
  if p_qty < pb then raise exception 'Số lượng LSX không được nhỏ hơn số đã phân bổ cho PO (%)', trim_scale(pb); end if;
  select i.item_no, i.part_code into r from public.items i
   where i.lsx = x.code and i.cancel_at is null and i.qty_per_product > 0
     and exists (select 1 from public.item_stage_summary s where s.item_id = i.id and s.qty > p_qty * i.qty_per_product) limit 1;
  if found then raise exception 'Không giảm được SL: chi tiết Mục % (%) đã làm nhiều hơn số cần mới', r.item_no, r.part_code; end if;
  update public.lsx_plan set qty = p_qty, start_date = coalesce(p_start, start_date) where code = x.code;
  if p_qty <> x.qty then update public.items set qty_required = p_qty * qty_per_product where lsx = x.code and qty_per_product > 0 and cancel_at is null; end if;
  perform public.lsx_gom_sau(x.code);
  cd := array(select stage from public.lsx_lich where lsx_code = x.code group by stage order by min(seq));
  if (p_qty <> x.qty) and cardinality(cd) > 0 then perform public.lsx_xep_ghi(x.code, cd); end if;
end $$;

-- Sửa kế hoạch lệnh gom (gọi từ lsx_ke_hoach_put)
create or replace function public.lsx_gom_ke_hoach(x public.lsx_plan, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare q numeric; s date; pb numeric;
begin
  perform public.lsx_need(case when x.duyet = 'NHAP' then 'lsx.tao' else 'lsx.dieu_do' end);
  q := coalesce(case when p ? 'qty' then public.dh_num(p ->> 'qty', 'Số lượng LSX') end, x.qty);
  s := coalesce(case when p ? 'start_date' then public.dh_date(p ->> 'start_date', 'Ngày bắt đầu') end, x.start_date);
  select coalesce(sum(qty), 0) into pb from public.lsx_po_line where lsx_code = x.code;
  if x.duyet = 'PHAT_HANH' and (q <> x.qty or s is distinct from x.start_date) then
    if public.lsx_vung(x.tuan) = 'DONG_BANG' then
      raise exception 'Tuần sản xuất đang ĐÓNG BĂNG: đổi số lượng / ngày phải lập đề nghị để TP kế hoạch duyệt';
    end if;
    if q > greatest(x.qty, pb) then raise exception 'Tăng số lượng LSX đã phát hành vượt số đã có PO: lập đề nghị để TP kế hoạch duyệt'; end if;
  end if;
  update public.lsx_plan set order_name = case when p ? 'order_name' then public.v8_trim(p ->> 'order_name') else order_name end,
         note = case when p ? 'note' then nullif(public.v8_trim(p ->> 'note'), '') else note end,
         vuot_ly_do = coalesce(nullif(upper(public.v8_trim(p ->> 'vuot_ly_do')), ''), vuot_ly_do),
         vuot_ghi_chu = coalesce(nullif(public.v8_trim(p ->> 'vuot_ghi_chu'), ''), vuot_ghi_chu)
   where code = x.code;
  if q <> x.qty or s is distinct from x.start_date then
    perform public.lsx_gom_ap(x.code, q, s);
    perform public.lsx_log_add(x.code, 'SUA_KE_HOACH', format('Số lượng %s → %s, bắt đầu %s', trim_scale(x.qty), trim_scale(q), coalesce(to_char(s, 'DD/MM/YYYY'), '—')));
  end if;
  return jsonb_build_object('code', x.code, 'cho_duyet', false);
end $$;

create or replace function public.lsx_gom_de_nghi(p_code text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; q numeric; s date; why text := public.v8_trim(p ->> 'reason');
begin
  perform public.lsx_need('lsx.tao');
  x := public.lsx_lay(p_code);
  if not x.gom or x.status <> 'DANG_CHAY' or x.duyet <> 'PHAT_HANH' then raise exception 'Chỉ đề nghị đổi kế hoạch cho LSX gom đã phát hành, đang chạy'; end if;
  if why = '' then raise exception 'Ghi lý do đề nghị'; end if;
  q := coalesce(public.dh_num(p ->> 'qty', 'Số lượng LSX'), x.qty);
  s := coalesce(public.dh_date(p ->> 'start_date', 'Ngày bắt đầu'), x.start_date);
  if q = x.qty and s is not distinct from x.start_date then raise exception 'Chưa đổi gì so với kế hoạch hiện tại'; end if;
  if exists (select 1 from public.lsx_request where lsx_code = x.code and kind = 'DOI_KH' and status = 'CHO_DUYET') then
    raise exception 'LSX % đã có đề nghị đổi kế hoạch đang chờ duyệt', x.code;
  end if;
  insert into public.lsx_request (lsx_code, kind, reason, payload, status, requested_by, requested_name)
  values (x.code, 'DOI_KH', why, jsonb_build_object('qty', q, 'start', s, 'qty_cu', x.qty, 'start_cu', x.start_date), 'CHO_DUYET', auth.uid(), public.cfg_me());
  perform public.lsx_log_add(x.code, 'DE_NGHI_DOI_KH', why);
  return jsonb_build_object('code', x.code);
end $$;

-- Phân bổ lại PO cho lệnh gom (gắn PO mới vào phần còn dư, bỏ / đổi số phân bổ)
create or replace function public.lsx_gom_gan(p_code text, p_lines jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan;
begin
  perform public.lsx_need('lsx.tao');
  perform public.lsx_khoa_lsx(p_code, p_lines);
  x := public.lsx_lay(p_code);
  if x.duyet = 'CHO_DUYET' then raise exception 'LSX % đang chờ duyệt, không sửa được', x.code; end if;
  perform public.lsx_gom_ghi(x.code, p_lines);
  perform public.lsx_log_add(x.code, 'PHAN_BO', 'Sửa phân bổ PO');
  return jsonb_build_object('code', x.code);
end $$;

-- Khách × sản phẩm gom được của một nhà máy (có PO còn phải lập hoặc có dự báo)
create or replace function public.lsx_gom_chon(p_plant text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('lsx.tao');
  if not public.nm_ok(p_plant) then raise exception 'Bạn không lập được LSX của nhà máy %', p_plant; end if;
  return coalesce((
    with po as (select o.customer_id as cus, upper(btrim(l.code)) as sp, sum(greatest(0, l.qty - coalesce((select sum(k.qty)
                    from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code where k.line_id = l.id and z.kind = 'L' and z.status <> 'HUY'), 0))) as con
                  from public.po_line l join public.po o on o.id = l.po_id
                 where o.plant = p_plant and not o.chi_phap_nhan and o.status_manual is null
                   and exists (select 1 from public.san_pham s where s.code = upper(btrim(l.code))) group by 1, 2),
    fc as (select distinct d.customer_id as cus, s.sp_code as sp from public.du_bao d
             join lateral (select id from public.du_bao_ban b where b.du_bao_id = d.id order by ver desc limit 1) b on true
             join public.du_bao_sl s on s.ban_id = b.id and s.thang >= date_trunc('month', public.v8_today())
            where d.plant = p_plant),
    k as (select cus, sp from po where con > 0 union select cus, sp from fc)
    select jsonb_agg(jsonb_build_object('customer_id', k.cus, 'customer', c.name, 'sp_code', k.sp, 'sp_name', s.name, 'line', s.line, 'unit', s.unit,
             'con_po', coalesce(po.con, 0), 'co_du_bao', fc.sp is not null) order by c.name, k.sp)
      from k join public.customer c on c.id = k.cus join public.san_pham s on s.code = k.sp
      left join po using (cus, sp) left join fc using (cus, sp)), '[]'::jsonb);
end $$;

-- Dữ liệu cho bước lập lệnh tuần: p {plant, customer_id, sp_code, tuan}
create or replace function public.lsx_gom_ung(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare pl text := p ->> 'plant'; cus bigint := (p ->> 'customer_id')::bigint; sp text := p ->> 'sp_code'; t date; c jsonb := public.gom_cfg();
  den date; m date; fc numeric; n int;
begin
  perform public.lsx_need('lsx.tao');
  if not public.nm_ok(pl) then raise exception 'Bạn không lập được LSX của nhà máy %', pl; end if;
  t := public.tuan_dau(coalesce(nullif(p ->> 'tuan', '')::date, public.v8_today() + 7));
  den := t + 6 + (c ->> 'cua_so_ngay')::int + (c ->> 'dong_kien_ngay')::int;
  m := public.tuan_thang(t); n := public.thang_so_tuan(m);
  fc := public.du_bao_thang(cus, pl, sp, m);
  return jsonb_build_object('tuan', t, 'cua_so_den', den, 'vung', public.lsx_vung(t), 'thang', m, 'du_bao_thang', fc, 'so_tuan', n,
    'du_bao_tuan', ceil(fc / n),
    'da_lap_tuan', coalesce((select sum(qty) from public.lsx_plan where gom and customer_id = cus and plant = pl and sp_code = sp and tuan = t and status <> 'HUY'), 0),
    'lsx_tuan', coalesce((select jsonb_agg(jsonb_build_object('code', z.code, 'qty', z.qty, 'tuan', z.tuan,
          'con', z.qty - coalesce((select sum(k.qty) from public.lsx_po_line k where k.lsx_code = z.code), 0)) order by z.tuan, z.code)
        from public.lsx_plan z where z.gom and z.customer_id = cus and z.plant = pl and z.sp_code = sp and z.status <> 'HUY' and z.tuan between t - 14 and t + 14), '[]'::jsonb),
    'lines', coalesce((select jsonb_agg(z order by z.due, z.po_nhan, z.po_id, z.seq) from (
        select l.id as line_id, l.seq, o.id as po_id, o.po_no, o.received_date as po_nhan, l.due, l.qty, l.unit,
               l.qty - coalesce((select sum(k.qty) from public.lsx_po_line k join public.lsx_plan y on y.code = k.lsx_code
                                  where k.line_id = l.id and y.kind = 'L' and y.status <> 'HUY'), 0) as con
          from public.po_line l join public.po o on o.id = l.po_id
         where o.customer_id = cus and o.plant = pl and not o.chi_phap_nhan and o.status_manual is null and upper(btrim(l.code)) = sp) z
       where z.con > 0), '[]'::jsonb));
end $$;

-- p {nguon: PO|DU_BAO, plant, customer_id, sp_code, tuan, line?, qty, lines:[{line_id, qty}], order_name?, note?, start_date?, stages[], vuot_ly_do?, vuot_ghi_chu?}
create or replace function public.lsx_gom_tao(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare src_ text := upper(public.v8_trim(p ->> 'nguon')); pl text := upper(public.v8_trim(p ->> 'plant')); cus bigint := (p ->> 'customer_id')::bigint;
  sp public.san_pham; t date; q numeric; pb numeric; dong text; ym text := public.lsx_ym(); n int; c text; ten text; cd text[]; bd date; ids bigint[];
begin
  perform public.lsx_need('lsx.tao');
  if src_ not in ('PO', 'DU_BAO') then raise exception 'Nguồn lệnh gom không hợp lệ'; end if;
  if not public.nm_ok(pl) then raise exception 'Bạn không lập được LSX của nhà máy %', pl; end if;
  if not exists (select 1 from public.customer where id = cus) then raise exception 'Chưa chọn khách hàng'; end if;
  select * into sp from public.san_pham where code = upper(public.v8_trim(p ->> 'sp_code'));
  if not found then raise exception 'Chưa chọn sản phẩm trong danh mục'; end if;
  dong := coalesce(nullif(upper(public.v8_trim(p ->> 'line')), ''), sp.line);
  if dong is null or dong !~ '^[A-Z0-9]{4}$' then raise exception 'Chưa chọn dòng sản phẩm'; end if;
  t := public.dh_date(p ->> 'tuan', 'Tuần sản xuất');
  if t is null then raise exception 'Chưa chọn tuần sản xuất'; end if;
  t := public.tuan_dau(t);
  if t < public.tuan_dau(public.v8_today()) then raise exception 'Không lập lệnh cho tuần đã qua'; end if;
  ids := array(select (e ->> 'line_id')::bigint from jsonb_array_elements(coalesce(p -> 'lines', '[]'::jsonb)) e);
  select coalesce(sum(public.dh_num(e ->> 'qty', 'Số lượng phân bổ')), 0) into pb from jsonb_array_elements(coalesce(p -> 'lines', '[]'::jsonb)) e;
  if src_ = 'PO' and pb <= 0 then raise exception 'Chọn ít nhất một dòng PO'; end if;
  q := coalesce(public.dh_num(p ->> 'qty', 'Số lượng LSX'), pb);
  if q <= 0 then raise exception 'Số lượng LSX phải lớn hơn 0'; end if;
  if q < pb then raise exception 'Số lượng LSX (%) nhỏ hơn tổng phân bổ cho PO (%)', trim_scale(q), trim_scale(pb); end if;
  if src_ = 'PO' and q > pb and (public.v8_trim(p ->> 'vuot_ly_do') = '' or public.v8_trim(p ->> 'vuot_ghi_chu') = '') then
    raise exception 'LSX làm dư % so với PO đã chọn: phải chọn lý do và ghi chú', trim_scale(q - pb);
  end if;
  bd := coalesce(public.dh_date(p ->> 'start_date', 'Ngày bắt đầu'), greatest(t, public.v8_today()));
  ten := coalesce(nullif(public.v8_trim(p ->> 'order_name'), ''), sp.name || ' · Tuần ' || to_char(t, 'IW/IYYY'));
  perform public.lsx_khoa_dong(ids);                                                    -- thứ tự khóa: dòng PO → lsx_plan → lsx_seq
  insert into public.lsx_seq as s (yyyymm, last, updated_at) values (ym, 1, now())
  on conflict (yyyymm) do update set last = s.last + 1, updated_at = now()
  returning s.last into n;
  if n > 9999 then raise exception 'Tháng % đã dùng hết 9.999 số LSX', ym; end if;
  c := pl || '-' || dong || '-' || ym || '-' || lpad(n::text, 4, '0') || '-L';
  insert into public.lsx_plan (code, yyyymm, seq, plant, line, kind, po, order_name, note, created_by, created_name, src, gom, sp_code, customer_id, tuan,
                               qty, start_date, due_date, vuot_ly_do, vuot_ghi_chu)
  values (c, ym, n, pl, dong, 'L', '', ten, nullif(public.v8_trim(p ->> 'note'), ''), auth.uid(), public.cfg_me(), src_, true, sp.code, cus, t,
          q, bd, t + 6, nullif(upper(public.v8_trim(p ->> 'vuot_ly_do')), ''), nullif(public.v8_trim(p ->> 'vuot_ghi_chu'), ''));
  insert into public.lsx_src_log (lsx_code, action, new_val, by_id, by_name)
  values (c, 'TAO', jsonb_build_object('src', src_, 'gom', true, 'sp', sp.code, 'tuan', t), auth.uid(), public.cfg_me());
  perform public.lsx_gom_ghi(c, p -> 'lines');
  cd := array(select public.v8_trim(x) from jsonb_array_elements_text(coalesce(p -> 'stages', '[]'::jsonb)) x);
  if cardinality(cd) > 0 then perform public.lsx_xep_ghi(c, cd); end if;
  perform public.lsx_log_add(c, 'TAO', 'Tạo LSX gom (nháp)');
  return jsonb_build_object('code', c);
end $$;

-- Dự báo đổi (B.6): lệnh còn Nháp theo dự báo ở vùng Dự kiến thì sửa luôn; còn lại tạo đề nghị chờ TP KH. Vùng Đóng băng không đụng.
create or replace function public.lsx_du_bao_doi(p_id bigint, p_cu bigint, p_moi bigint) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare d public.du_bao; r record; w date; z public.lsx_plan; delta numeric; pb numeric; moi numeric; kq jsonb := '[]'::jsonb; why text; ver_ int;
begin
  select * into d from public.du_bao where id = p_id;
  select ver into ver_ from public.du_bao_ban where id = p_moi;
  for r in
    select coalesce(a.sp_code, b.sp_code) as sp, coalesce(a.thang, b.thang) as m, coalesce(a.qty, 0) as cu, coalesce(b.qty, 0) as mn
      from (select * from public.du_bao_sl where ban_id = p_cu) a
      full join (select * from public.du_bao_sl where ban_id = p_moi) b on a.sp_code = b.sp_code and a.thang = b.thang
     where coalesce(a.qty, 0) <> coalesce(b.qty, 0)
  loop
    delta := ceil(r.mn / public.thang_so_tuan(r.m)) - ceil(r.cu / public.thang_so_tuan(r.m));
    continue when delta = 0;
    for w in select g::date from generate_series(public.tuan_dau(r.m - 3), r.m + 34, interval '7 day') g loop
      continue when public.tuan_thang(w) <> r.m or w < public.tuan_dau(public.v8_today()) or public.lsx_vung(w) = 'DONG_BANG';
      select * into z from public.lsx_plan y where y.gom and y.customer_id = d.customer_id and y.plant = d.plant and y.sp_code = r.sp
          and y.tuan = w and y.status = 'DANG_CHAY' and (delta > 0 or y.src = 'DU_BAO')
        order by (y.src = 'DU_BAO') desc, y.code limit 1 for update;
      continue when not found;
      select coalesce(sum(qty), 0) into pb from public.lsx_po_line where lsx_code = z.code;
      moi := greatest(pb, z.qty + delta, 1);
      continue when moi = z.qty or (delta < 0 and moi > z.qty);
      why := format('Dự báo v%s: %s tháng %s từ %s → %s (%s)', ver_, r.sp, to_char(r.m, 'MM/YYYY'), trim_scale(r.cu), trim_scale(r.mn),
                    case when delta > 0 then 'đề xuất tăng' else 'có thể dư, đề xuất giảm' end);
      if z.duyet = 'NHAP' and z.src = 'DU_BAO' and public.lsx_vung(w) = 'DU_KIEN' then
        perform public.lsx_gom_ap(z.code, moi, null);
        perform public.lsx_log_add(z.code, 'SUA_KE_HOACH', why || format(': tự cập nhật SL %s → %s', trim_scale(z.qty), trim_scale(moi)));
        kq := kq || jsonb_build_object('code', z.code, 'cu', z.qty, 'moi', moi, 'kieu', 'DA_SUA');
      else
        update public.lsx_request set status = 'TU_CHOI', decided_at = now(), decide_note = 'Thay bằng đề nghị theo dự báo mới'
         where lsx_code = z.code and kind = 'DOI_KH' and status = 'CHO_DUYET';
        insert into public.lsx_request (lsx_code, kind, reason, payload, status, requested_by, requested_name)
        values (z.code, 'DOI_KH', why, jsonb_build_object('qty', moi, 'start', z.start_date, 'qty_cu', z.qty, 'start_cu', z.start_date), 'CHO_DUYET', auth.uid(), public.cfg_me());
        perform public.lsx_log_add(z.code, 'DE_NGHI_DOI_KH', why);
        kq := kq || jsonb_build_object('code', z.code, 'cu', z.qty, 'moi', moi, 'kieu', 'DE_NGHI');
      end if;
    end loop;
  end loop;
  return kq;
end $$;

-- Lưới Sản phẩm × Tuần: p {nm, tu (tuần đầu), so_tuan}
create or replace function public.lsx_tuan_bang(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare nm text[]; t0 date; n int; c jsonb := public.gom_cfg(); cua int; loc text := nullif(p ->> 'nm', '');
begin
  perform public.lsx_need('lsx.x');
  nm := public.nm_duoc();
  if loc is not null then nm := array(select x from unnest(nm) x where x = loc); end if;
  t0 := public.tuan_dau(coalesce(nullif(p ->> 'tu', '')::date, public.v8_today()));
  n := least(greatest(coalesce((p ->> 'so_tuan')::int, 8), 1), 16);
  cua := (c ->> 'cua_so_ngay')::int;
  return jsonb_build_object('tu', t0, 'so_tuan', n, 'today', public.v8_today(), 'can_tao', public.can_do('lsx.tao'),
    'tuan', (select jsonb_agg(jsonb_build_object('tuan', t0 + i * 7, 'vung', public.lsx_vung(t0 + i * 7)) order by i) from generate_series(0, n - 1) i),
    'rows', coalesce((
      with w as (select t0 + i * 7 as t from generate_series(0, n - 1) i),
      fc as (select d.customer_id as cus, d.plant, s.sp_code as sp, w.t, ceil(s.qty / public.thang_so_tuan(s.thang)) as q
               from public.du_bao d
               join lateral (select id from public.du_bao_ban b where b.du_bao_id = d.id order by ver desc limit 1) b on true
               join public.du_bao_sl s on s.ban_id = b.id join w on public.tuan_thang(w.t) = s.thang
              where d.plant = any(nm)),
      -- PO xếp vào tuần sản xuất = tuần chứa (hạn giao − số ngày cửa sổ)
      po as (select o.customer_id as cus, o.plant, upper(btrim(l.code)) as sp, public.tuan_dau(l.due - cua) as t, sum(l.qty) as q
               from public.po_line l join public.po o on o.id = l.po_id
              where o.plant = any(nm) and o.status_manual is distinct from 'HUY' and not o.chi_phap_nhan
                and public.tuan_dau(l.due - cua) between t0 and t0 + (n - 1) * 7
                and exists (select 1 from public.san_pham s where s.code = upper(btrim(l.code)))
              group by 1, 2, 3, 4),
      ls as (select customer_id as cus, plant, sp_code as sp, tuan as t, sum(qty) as q,
                    jsonb_agg(jsonb_build_object('code', code, 'qty', qty, 'duyet', duyet, 'src', src) order by code) as ds
               from public.lsx_plan where gom and status <> 'HUY' and plant = any(nm) and tuan between t0 and t0 + (n - 1) * 7
              group by 1, 2, 3, 4),
      o as (select cus, plant, sp, t from fc union select cus, plant, sp, t from po union select cus, plant, sp, t from ls),
      g as (select cus, plant, sp, jsonb_object_agg(o.t, jsonb_build_object('du_bao', coalesce(fc.q, 0), 'po', coalesce(po.q, 0),
                     'lsx', coalesce(ls.q, 0), 'ds', coalesce(ls.ds, '[]'::jsonb))) as o
              from o left join fc using (cus, plant, sp, t) left join po using (cus, plant, sp, t) left join ls using (cus, plant, sp, t)
             group by 1, 2, 3)
      select jsonb_agg(jsonb_build_object('customer_id', g.cus, 'customer', k.name, 'plant', g.plant, 'sp_code', g.sp, 'sp_name', s.name, 'o', g.o)
               order by k.name, g.plant, g.sp)
        from g join public.customer k on k.id = g.cus join public.san_pham s on s.code = g.sp), '[]'::jsonb));
end $$;

-- Tab "PO trong lệnh" của lệnh gom
create or replace function public.lsx_gom_chi_tiet(p_code text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; pb numeric; c jsonb := public.gom_cfg();
begin
  perform public.lsx_need('lsx.x');
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code);
  if not found or not public.nm_ok(x.plant) or not x.gom then raise exception 'Không tìm thấy LSX gom %', p_code; end if;
  select coalesce(sum(qty), 0) into pb from public.lsx_po_line where lsx_code = x.code;
  return jsonb_build_object('code', x.code, 'gom', true, 'src', x.src, 'tuan', x.tuan, 'vung', public.lsx_vung(x.tuan), 'qty', x.qty, 'phan_bo', pb,
    'chua_pb', x.qty - pb, 'xong', floor(x.qty * public.lsx_ready_ratio(x.code) + 0.000001),
    'sp', (select to_jsonb(s) from public.san_pham s where s.code = x.sp_code),
    'customer_id', x.customer_id, 'customer', (select name from public.customer where id = x.customer_id),
    'cfg', c,
    'lines', coalesce((select jsonb_agg(jsonb_build_object('line_id', k.line_id, 'po_id', o.id, 'po_no', o.po_no, 'due', k.due, 'qty', k.qty, 'po_qty', l.qty,
          'unit', l.unit, 'co', public.lsx_hm_co(x.code, k.line_id), 'giao', public.bb_done(k.line_id),
          'cont', coalesce((select jsonb_agg(jsonb_build_object('id', h.id, 'so', h.so, 'ngay_dong', h.ngay_dong, 'qty', cl.qty) order by h.ngay_dong)
                              from public.chuyen_line cl join public.chuyen h on h.id = cl.chuyen_id where cl.po_line_id = k.line_id), '[]'::jsonb))
        order by k.due, o.received_date, o.id, l.seq)
        from public.lsx_po_line k join public.po_line l on l.id = k.line_id join public.po o on o.id = l.po_id where k.lsx_code = x.code), '[]'::jsonb),
    -- ngày đóng cont sớm nhất của các PO trong lệnh và công đoạn đóng kiện
    'dong_cont', (select min(h.ngay_dong) from public.lsx_po_line k join public.chuyen_line cl on cl.po_line_id = k.line_id
                    join public.chuyen h on h.id = cl.chuyen_id where k.lsx_code = x.code and h.status in ('DU_KIEN')),
    'dong_kien_xong', (select max(end_date) from public.lsx_lich where lsx_code = x.code and stage ilike 'Đóng kiện%'),
    'de_nghi_cho', exists (select 1 from public.lsx_request where lsx_code = x.code and kind = 'DOI_KH' and status = 'CHO_DUYET'));
end $$;

revoke all on function public.po_lsx_codes(bigint), public.lsx_hm_co(text, bigint), public.po_line_co(bigint), public.lsx_gom_sau(text), public.lsx_gom_ghi(text, jsonb),
  public.lsx_gom_tu_pb(bigint), public.lsx_gom_ap(text, numeric, date), public.lsx_gom_ke_hoach(public.lsx_plan, jsonb), public.lsx_du_bao_doi(bigint, bigint, bigint), public.lsx_gom_hoi(jsonb)
  from public, anon, authenticated;
revoke all on function public.lsx_gom_de_nghi(text, jsonb), public.lsx_gom_gan(text, jsonb), public.lsx_gom_chon(text), public.lsx_gom_ung(jsonb),
  public.lsx_gom_tao(jsonb), public.lsx_tuan_bang(jsonb), public.lsx_gom_chi_tiet(text) from public, anon;
grant execute on function public.lsx_gom_de_nghi(text, jsonb), public.lsx_gom_gan(text, jsonb), public.lsx_gom_chon(text), public.lsx_gom_ung(jsonb),
  public.lsx_gom_tao(jsonb), public.lsx_tuan_bang(jsonb), public.lsx_gom_chi_tiet(text) to authenticated;

-- ---------- Hàm cũ được vá cho lệnh gom ----------
CREATE OR REPLACE FUNCTION public.lsx_hm_dong_bo(p_code text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare n int; one bigint; sl numeric; han date;
begin
  if exists (select 1 from public.lsx_plan where code = p_code and gom) then perform public.lsx_gom_sau(p_code); return; end if;
  select count(*), min(line_id), min(qty), min(due) into n, one, sl, han from public.lsx_po_line where lsx_code = p_code;
  delete from public.lsx_dot_line d where d.lsx_code = p_code and not exists (select 1 from public.lsx_po_line k where k.lsx_code = p_code and k.line_id = d.line_id);
  if n = 0 then return; end if;
  if n = 1 then
    update public.items set po_line_id = one where lsx = p_code and po_line_id is null;
    insert into public.lsx_dot_line (lsx_code, no, line_id, qty)
    select d.lsx_code, d.no, one, d.qty from public.lsx_dot d where d.lsx_code = p_code and d.qty > 0 on conflict (lsx_code, no, line_id) do update set qty = excluded.qty;
  end if;
  -- lịch: hạng mục chưa có lịch thì chép từ lịch chung / lịch của hạng mục khác; bỏ lịch của hạng mục không còn
  insert into public.lsx_lich (lsx_code, line_id, stage, seq, start_date, end_date, manual)
  select distinct on (k.line_id, s.stage) p_code, k.line_id, s.stage, s.seq, s.start_date, s.end_date, s.manual
    from public.lsx_po_line k cross join public.lsx_lich s
   where k.lsx_code = p_code and s.lsx_code = p_code
     and not exists (select 1 from public.lsx_lich z where z.lsx_code = p_code and z.line_id = k.line_id)
   order by k.line_id, s.stage, s.line_id
  on conflict do nothing;
  delete from public.lsx_lich s where s.lsx_code = p_code and not exists (select 1 from public.lsx_po_line k where k.lsx_code = p_code and k.line_id = s.line_id);
  update public.lsx_plan set due_date = han, qty = case when n = 1 then sl end where code = p_code;
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_item_hm()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare q numeric; n int;
begin
  if exists (select 1 from public.lsx_plan where code = new.lsx and gom) then   -- lệnh gom: một BOM chung cho cả lệnh
    new.po_line_id := null;
    select qty into q from public.lsx_plan where code = new.lsx;
    if tg_op = 'INSERT' and coalesce(new.qty_per_product, 0) > 0 then new.qty_required := q * new.qty_per_product; end if;
    return new;
  end if;
  if new.po_line_id is null then
    select count(*), min(k.line_id) into n, new.po_line_id from public.lsx_po_line k where k.lsx_code = new.lsx;
    if n <> 1 then new.po_line_id := null; end if;                       -- tự gắn khi LSX chỉ có một hạng mục
    return new;
  end if;
  select k.qty into q from public.lsx_po_line k where k.lsx_code = new.lsx and k.line_id = new.po_line_id;
  if not found then raise exception 'Hạng mục không thuộc LSX %', new.lsx; end if;
  if exists (select 1 from public.items i where i.lsx = new.lsx and i.id is distinct from new.id and i.cancel_at is null
               and upper(btrim(i.item_no)) = upper(btrim(new.item_no)) and i.po_line_id is distinct from new.po_line_id and i.po_line_id is not null) then
    raise exception 'Mục “%” đã dùng cho hạng mục khác của LSX %: mỗi hạng mục đánh Mục riêng (ví dụ 1.1, 2.1)', new.item_no, new.lsx;
  end if;
  if tg_op = 'INSERT' and coalesce(new.qty_per_product, 0) > 0 then new.qty_required := q * new.qty_per_product; end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_xep_ghi(p_code text, p_stages text[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; u record; i int; st text; h numeric; w int; cap numeric; dur int; e date; s date; first_ date; cd text[]; chung text[];
begin
  select * into x from public.lsx_plan where code = p_code;
  if x.due_date is null then raise exception 'LSX % chưa có hạn hoàn thành', x.code; end if;
  chung := array(select t from unnest(coalesce(p_stages, '{}')) with ordinality z(t, o) group by t order by min(o));
  if cardinality(chung) = 0 then raise exception 'Chưa chọn công đoạn để xếp lịch'; end if;
  delete from public.lsx_lich where lsx_code = x.code;
  for u in select k.line_id, k.qty, k.due from public.lsx_po_line k where k.lsx_code = x.code and not x.gom
           union all select 0, x.qty, x.due_date where x.gom or not exists (select 1 from public.lsx_po_line k where k.lsx_code = x.code) loop
    cd := chung;
    if u.line_id > 0 and exists (select 1 from public.items i where i.lsx = x.code and i.po_line_id = u.line_id and i.cancel_at is null) then
      cd := array(select t.stage from public.items i cross join lateral public.v8_steps(i.steps) t
                   where i.lsx = x.code and i.po_line_id = u.line_id and i.cancel_at is null
                   group by t.stage order by coalesce(array_position(chung, t.stage), 1000), avg(t.k), t.stage);
      if cardinality(cd) = 0 then cd := chung; end if;
    end if;
    e := u.due;
    for i in reverse cardinality(cd) .. 1 loop
      st := cd[i];
      if not exists (select 1 from public.stages where name = st) then raise exception 'Công đoạn “%” không có trong danh mục', st; end if;
      h := null; w := 0; cap := null;
      select t.hours_unit, t.wait_days into h, w from public.stage_std t where t.stage = st and t.line = x.line;
      select c.hours_week into cap from public.stage_cap c where c.stage = st;
      dur := greatest(1, ceil(coalesce(h, 0) * coalesce(u.qty, 0) / coalesce(nullif(cap, 0) / 6, 8)))::int;
      e := public.lsx_ngay(e, -coalesce(w, 0));
      s := public.lsx_ngay(e, -(dur - 1));
      insert into public.lsx_lich (lsx_code, line_id, stage, seq, start_date, end_date) values (x.code, u.line_id, st, i, s, e) on conflict do nothing;
      first_ := least(coalesce(first_, s), s);
      e := public.lsx_ngay(s, -1);
    end loop;
  end loop;
  update public.lsx_plan set start_date = least(coalesce(start_date, first_), first_) where code = x.code;
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_po_line_chk()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare p_po bigint; l_po bigint; x public.lsx_plan;
begin
  select po_id into p_po from public.po_line where id = new.line_id;
  select * into x from public.lsx_plan where code = new.lsx_code for update;
  if x.gom then                                              -- lệnh gom: cùng khách, cùng sản phẩm, cùng đầu mối
    if not exists (select 1 from public.po_line l join public.po o on o.id = l.po_id where l.id = new.line_id
          and o.customer_id = x.customer_id and o.plant = x.plant and upper(btrim(l.code)) = x.sp_code) then
      raise exception 'LSX %: chỉ gom PO cùng khách hàng, cùng sản phẩm, cùng nhà máy đầu mối', x.code;
    end if;
    return new;
  end if;
  select l.po_id into l_po from public.lsx_po_line k join public.po_line l on l.id = k.line_id
   where k.lsx_code = new.lsx_code and k.line_id <> new.line_id limit 1;
  if (x.po_id is not null and x.po_id <> p_po) or (l_po is not null and l_po <> p_po) then
    raise exception 'LSX % thuộc PO khác: một LSX chỉ gồm hạng mục của cùng một PO', new.lsx_code;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_lines_write(p_code text, p_lines jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; e jsonb; l public.po_line; q numeric; poid bigint; pon text; warn jsonb; cu jsonb; r record; han date;
begin
  perform public.lsx_khoa_lsx(p_code, p_lines);
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code) for update;
  if not found then raise exception 'Không tìm thấy LSX %', p_code; end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
  if x.gom then raise exception 'LSX % là lệnh gom: sửa phân bổ ở tab "PO trong lệnh"', x.code; end if;
  if jsonb_typeof(p_lines) is distinct from 'array' then raise exception 'Tham số hạng mục không hợp lệ'; end if;
  select coalesce(jsonb_object_agg(line_id, jsonb_build_object('qty', qty, 'due', due, 'xep_at', xep_at)), '{}'::jsonb) into cu from public.lsx_po_line where lsx_code = x.code;
  -- bỏ một hạng mục đã có BOM: còn đúng một hạng mục thì chuyển BOM sang, chưa làm gì thì gỡ, đã làm thì chặn
  for r in select k.line_id, pl.name from public.lsx_po_line k join public.po_line pl on pl.id = k.line_id
            where k.lsx_code = x.code and not exists (select 1 from jsonb_array_elements(p_lines) z where (z ->> 'line_id')::bigint = k.line_id) loop
    if exists (select 1 from public.items i join public.item_stage_summary s on s.item_id = i.id
                where i.lsx = x.code and i.po_line_id = r.line_id and s.qty > 0) and jsonb_array_length(p_lines) <> 1 then
      raise exception 'Hạng mục “%” đã có tiến độ trên chi tiết, không bỏ khỏi LSX được', r.name;
    end if;
    update public.items set po_line_id = null where lsx = x.code and po_line_id = r.line_id;
  end loop;
  delete from public.lsx_po_line where lsx_code = x.code;
  for e in select z from jsonb_array_elements(p_lines) z loop
    select * into l from public.po_line where id = (e ->> 'line_id')::bigint;
    if not found then raise exception 'Không tìm thấy hạng mục PO'; end if;
    q := public.dh_num(e ->> 'qty', 'Số lượng cho hạng mục ' || l.name);
    if q is null or q <= 0 then raise exception 'Số lượng của hạng mục “%” phải lớn hơn 0', l.name; end if;
    if poid is not null and poid <> l.po_id then raise exception 'Một LSX chỉ gồm hạng mục của cùng một PO'; end if;
    poid := l.po_id;
    han := coalesce(public.dh_date(e ->> 'due', 'Hạn của hạng mục ' || l.name), (cu -> l.id::text ->> 'due')::date, l.due);
    insert into public.lsx_po_line (lsx_code, line_id, qty, due, xep_at) values (x.code, l.id, q, han,
      case when q > coalesce((cu -> l.id::text ->> 'qty')::numeric, 0) then clock_timestamp() else (cu -> l.id::text ->> 'xep_at')::timestamptz end);
    if cu ? l.id::text and (cu -> l.id::text ->> 'qty')::numeric <> q then perform public.lsx_hm_bom(x.code, l.id, q); end if;
  end loop;
  if poid is not null then
    select po_no into pon from public.po where id = poid;
    if (select status_manual from public.po where id = poid) = 'HUY' then raise exception 'PO % đã hủy', pon; end if;
    if x.po_id is not null and x.po_id <> poid then raise exception 'LSX % thuộc PO khác', x.code; end if;
    if btrim(x.po) = '' then
      update public.lsx_plan set po = pon, po_id = poid where code = x.code;
      insert into public.lsx_src_log (lsx_code, action, old_val, new_val, note, by_id, by_name)
      values (x.code, 'GAN_PO', jsonb_build_object('src', x.src, 'po', null), jsonb_build_object('src', x.src, 'po', pon), 'Nối hạng mục PO', auth.uid(), public.cfg_me());
    elsif lower(btrim(x.po)) <> lower(btrim(pon)) then
      raise exception 'LSX % đang ghi PO %, không nối được hạng mục của PO %', x.code, x.po, pon;
    else
      update public.lsx_plan set po_id = poid where code = x.code;
    end if;
    perform public.dh_log_add('po', poid, 'Nối LSX', x.code);
  end if;
  perform public.lsx_hm_dong_bo(x.code);
  select coalesce(jsonb_agg(format('%s: tổng LSX %s > SL ĐH %s (vượt %s), cần lý do và TP kế hoạch duyệt', z.name, trim_scale(z.tong), trim_scale(z.qty), trim_scale(z.tong - z.qty))), '[]'::jsonb) into warn from (
    select l2.name, l2.qty, sum(k.qty) as tong
      from public.po_line l2 join public.lsx_po_line k on k.line_id = l2.id join public.lsx_plan y on y.code = k.lsx_code
     where y.kind = 'L' and y.status <> 'HUY' and l2.po_id = poid
     group by l2.id, l2.name, l2.qty having sum(k.qty) > l2.qty) z;
  return jsonb_build_object('code', x.code, 'warnings', warn);
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_vuot_chan(p_code text)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare r record; x public.lsx_plan;
begin
  select * into x from public.lsx_plan where code = p_code;
  if x.gom and x.src = 'PO' and (x.vuot_ly_do is null or coalesce(btrim(x.vuot_ghi_chu), '') = '')
     and x.qty > coalesce((select sum(qty) from public.lsx_po_line where lsx_code = x.code), 0) then
    raise exception 'LSX % làm dư so với PO đã phân bổ: phải chọn lý do và ghi chú', x.code;
  end if;
  select * into r from public.lsx_vuot(p_code) v where v.vuot > 0 limit 1;
  if found and (x.vuot_ly_do is null or coalesce(btrim(x.vuot_ghi_chu), '') = '') then
    raise exception 'Hạng mục “%”: tổng LSX % > SL ĐH % (vượt %). Phải chọn lý do và ghi chú, rồi TP kế hoạch duyệt',
      r.name, trim_scale(r.tong), trim_scale(r.po_qty), trim_scale(r.tong - r.po_qty);
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_ke_hoach_put(p_code text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; cu jsonb; r record; chup jsonb; tang_vuot boolean := false;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  perform public.lsx_khoa_lsx(p_code);
  x := public.lsx_lay(p_code);
  if x.status in ('HUY', 'HOAN_THANH') then raise exception 'LSX % đã đóng', x.code; end if;
  if x.duyet = 'CHO_DUYET' then raise exception 'LSX % đang chờ duyệt, không sửa được', x.code; end if;
  if x.gom then return public.lsx_gom_ke_hoach(x, p); end if;
  select coalesce(jsonb_object_agg(line_id, jsonb_build_object('qty', qty, 'due', due)), '{}'::jsonb) into cu from public.lsx_po_line where lsx_code = x.code;
  if x.duyet = 'NHAP' then
    perform public.lsx_need('lsx.tao');
  else
    perform public.lsx_need('lsx.dieu_do');
    if p ? 'qty' and x.qty is not null and not exists (select 1 from public.lsx_po_line where lsx_code = x.code)
       and public.dh_num(p ->> 'qty', 'Số lượng') is distinct from x.qty then
      raise exception 'LSX đã phát hành: không đổi số lượng ở đây';
    end if;
  end if;
  chup := public.lsx_sl_chup(x.code);
  perform public.lsx_ke_hoach_ghi(x.code, p);
  if x.duyet <> 'NHAP' then
    for r in select k.line_id, k.qty, k.due, l.due as po_due, l.name from public.lsx_po_line k join public.po_line l on l.id = k.line_id where k.lsx_code = x.code loop
      if r.qty < (cu -> r.line_id::text ->> 'qty')::numeric then raise exception 'LSX đã phát hành: giảm số lượng phải đi qua Dừng / hủy LSX'; end if;
      if r.qty > (cu -> r.line_id::text ->> 'qty')::numeric and exists (select 1 from public.lsx_vuot(x.code) v where v.line_id = r.line_id and v.vuot > 0) then tang_vuot := true; end if;
      if r.due > r.po_due and r.due > (cu -> r.line_id::text ->> 'due')::date then
        raise exception 'Hạn mới trễ hạn giao PO (%): hãy lập đề nghị đổi hạn để TP kế hoạch duyệt', to_char(r.po_due, 'DD/MM/YYYY');
      end if;
    end loop;
  end if;
  if x.duyet = 'NHAP' or tang_vuot then perform public.lsx_vuot_ghi(x.code, p); end if;
  if tang_vuot then   -- tăng SL làm vượt đơn hàng: quay về chờ duyệt
    update public.lsx_plan set duyet = 'CHO_DUYET', vuot_truoc = chup, approved_by = null, approved_name = null, approved_at = null,
      submitted_by = auth.uid(), submitted_name = public.cfg_me(), submitted_at = now(), reject_reason = null where code = x.code;
    perform public.lsx_log_add(x.code, 'TRINH', 'Tăng SL vượt đơn hàng: chờ TP kế hoạch duyệt lại');
  end if;
  perform public.lsx_log_add(x.code, 'SUA_KE_HOACH', 'Sửa kế hoạch (số lượng, ngày, đợt)');
  return jsonb_build_object('code', x.code, 'cho_duyet', tang_vuot);
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_keo(p_code text, p_target text, p_start date, p_end date, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; han date; r jsonb; ten text;
begin
  perform public.lsx_need('lsx.dieu_do');
  x := public.lsx_lay(p_code);
  if x.status in ('HUY', 'HOAN_THANH') then raise exception 'LSX % đã đóng', x.code; end if;
  if x.duyet = 'CHO_DUYET' then raise exception 'LSX % đang chờ duyệt, không sửa được', x.code; end if;
  if p_start is null or p_end is null or p_end < p_start then raise exception 'Khoảng ngày không hợp lệ'; end if;
  select min(z.po_due) into han from public.lsx_dich_dong(x.code, p_target, p_end) z where p_end > z.po_due and p_end > z.due;
  if han is not null or (x.gom and x.duyet = 'PHAT_HANH' and public.lsx_vung(x.tuan) = 'DONG_BANG') then
    r := public.lsx_de_nghi(x.code, 'DOI_HAN', coalesce(nullif(public.v8_trim(p_reason), ''), coalesce('Kéo trên Gantt: trễ hạn giao PO ' || to_char(han, 'DD/MM/YYYY'), 'Kéo trên Gantt trong tuần đóng băng')),
                            jsonb_build_object('target', p_target, 'start', p_start, 'end', p_end, 'han_po', han));
    return r || jsonb_build_object('cho_duyet', true, 'han_po', han);
  end if;
  perform public.lsx_thanh_ghi(x.code, p_target, p_start, p_end);
  select l.name into ten from public.lsx_dich(p_target) t join public.po_line l on l.id = t.line;
  perform public.lsx_log_add(x.code, 'KEO_LICH', format('%s: %s → %s',
    case split_part(p_target, ':', 1) when 'HM' then 'Hạng mục ' || coalesce(ten, '')
         when 'CD' then 'Công đoạn ' || (select t.stage from public.lsx_dich(p_target) t) || coalesce(' · ' || ten, '')
         when 'DOT' then 'Đợt ' || split_part(p_target, ':', 2) else 'LSX' end,
    to_char(p_start, 'DD/MM'), to_char(p_end, 'DD/MM/YYYY')));
  return jsonb_build_object('cho_duyet', false);
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_de_nghi_duyet(p_id bigint, p_ok boolean, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare q public.lsx_request; x public.lsx_plan; why text := public.v8_trim(p_note);
begin
  perform public.lsx_need('lsx.duyet');
  select * into q from public.lsx_request where id = p_id for update;
  if not found then raise exception 'Không tìm thấy đề nghị'; end if;
  x := public.lsx_lay(q.lsx_code);
  if not public.lsx_is_tpkh(x.plant) then raise exception 'Chỉ TP kế hoạch của nhà máy đầu mối % được duyệt', x.plant; end if;
  if q.status <> 'CHO_DUYET' then raise exception 'Đề nghị này đã xử lý'; end if;
  if q.requested_by is not distinct from auth.uid() and not public.qtv_duyet() then raise exception 'Không được tự duyệt đề nghị do chính mình lập'; end if;
  if not p_ok and why = '' then raise exception 'Từ chối thì bắt buộc ghi lý do'; end if;
  if p_ok then
    if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
    if q.kind = 'DUNG' then update public.lsx_plan set status = 'TAM_DUNG' where code = x.code;
    elsif q.kind = 'TIEP_TUC' then update public.lsx_plan set status = 'DANG_CHAY' where code = x.code;
    elsif q.kind = 'HUY' then update public.lsx_plan set status = 'HUY' where code = x.code;
    elsif q.kind = 'DOI_KH' then
      perform public.lsx_gom_ap(x.code, (q.payload ->> 'qty')::numeric, (q.payload ->> 'start')::date);
    else
      perform public.lsx_thanh_ghi(x.code, q.payload ->> 'target', (q.payload ->> 'start')::date, (q.payload ->> 'end')::date);
    end if;
  end if;
  update public.lsx_request set status = case when p_ok then 'DA_DUYET' else 'TU_CHOI' end, decided_by = auth.uid(),
         decided_name = public.duyet_ten(), decided_at = now(), decide_note = nullif(why, '') where id = p_id;
  perform public.lsx_log_add(x.code, case when p_ok then 'DUYET_' else 'TU_CHOI_' end || q.kind, why || public.duyet_ghi());
  return jsonb_build_object('code', x.code);
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_tinh(p_codes text[])
 RETURNS TABLE(lsx_code text, line_id bigint, qty numeric, due date, pct numeric, w numeric, co_bom boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with k as (select k.lsx_code as code, k.line_id, k.qty, k.due from public.lsx_po_line k where k.lsx_code = any(p_codes)),
  dong_nhat as (select distinct i.lsx as code from public.items i
                 where i.lsx = any(p_codes) and i.cancel_at is null and i.po_line_id is null),
  cd as materialized (select d.lsx_code as code, d.line_id as lid, d.stage, d.q, d.req from public.lsx_cd_nhieu(p_codes) d),
  co as (select distinct cd.code, cd.lid from cd),
  ds as (select cd.code, cd.lid, cd.stage from cd
         union
         select z.lsx_code, z.line_id, z.stage from public.lsx_lich z
          where z.lsx_code = any(p_codes) and not exists (select 1 from co where co.code = z.lsx_code and co.lid = z.line_id)),
  h as (select ds.code, ds.lid, ds.stage, st.hours_unit from ds
          join public.lsx_plan x on x.code = ds.code
          left join public.stage_std st on st.stage = ds.stage and st.line = x.line),
  gio as (select h.code, h.lid, case when bool_and(h.hours_unit is not null) then sum(h.hours_unit) end as gio from h group by 1, 2),
  t as (select cd.code, cd.lid, sum(cd.q) as q, sum(cd.req) as req, sum(h.hours_unit * cd.q / nullif(cd.req, 0)) as theo_gio
          from cd join h on h.code = cd.code and h.lid = cd.lid and h.stage = cd.stage group by 1, 2),
  r as (select k.code, k.line_id, k.qty, k.due, t.lid is not null as co_bom, coalesce(t.req, 0) as req, g.gio,
               case when t.lid is null then 0
                    else least(case when t.q < t.req then 99 else 100 end,
                               round(100 * case when g.gio > 0 then t.theo_gio / g.gio else t.q / nullif(t.req, 0) end, 1)) end as pct
          from k left join t on t.code = k.code and t.lid = k.line_id left join gio g on g.code = k.code and g.lid = k.line_id)
  select r.code, r.line_id, r.qty, r.due,
         -- lệnh gom: dòng đã đủ thành phẩm = 100%, còn lại theo % chung của lệnh
         case when g2.gom then case when public.lsx_hm_co(r.code, r.line_id) >= r.qty then 100 else least(coalesce(m.pct, 0), 99) end else
         -- còn chi tiết chưa gắn hạng mục: dùng % chung của LSX
         case when n.code is not null then coalesce(m.pct, 0) else r.pct end end,
         case when bool_and(coalesce(r.gio, 0) > 0) over (partition by r.code) then r.qty * r.gio else r.req end,
         case when g2.gom then n.code is not null else r.co_bom end
    from r
    left join dong_nhat n on n.code = r.code
    left join public.lsx_summary m on m.lsx = r.code
    left join public.lsx_plan g2 on g2.code = r.code
$function$;

CREATE OR REPLACE FUNCTION public.lsx_rows(p_codes text[])
 RETURNS TABLE(code text, j jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
 SET jit TO 'off'
AS $function$
#variable_conflict use_column
declare duyet_q boolean; qtv boolean; tp text[]; toi uuid := auth.uid();
begin
  duyet_q := public.can_do('lsx.duyet');
  qtv := public.qtv_duyet();
  tp := array(select d.plant from (select distinct plant from public.lsx_plan where code = any(p_codes)) d where public.lsx_is_tpkh(d.plant));
  return query
  with x as (select * from public.lsx_plan where code = any(p_codes)),
  g as materialized (select * from public.lsx_gon(p_codes)),
  -- phần vượt SL đơn hàng theo thứ tự lấy SL (quy tắc 12.11)
  lines as (select distinct line_id from public.lsx_po_line where lsx_code = any(p_codes)),
  v as (select k2.lsx_code as code, k2.line_id,
               sum(k2.qty) over (partition by k2.line_id) as tong,
               case when k2.xep_at is null then 0
                    else sum(k2.qty) filter (where k2.xep_at is not null) over (partition by k2.line_id order by k2.xep_at, y.code) end as cong_don,
               k2.qty
          from lines join public.lsx_po_line k2 on k2.line_id = lines.line_id
          join public.lsx_plan y on y.code = k2.lsx_code
         where y.kind = 'L' and y.status <> 'HUY'),
  hm as (select g.code, jsonb_agg(jsonb_build_object('line_id', h.line_id, 'name', l.name, 'code', l.code, 'unit', l.unit, 'po_id', z.id, 'po_no', z.po_no, 'qty', h.qty, 'due', h.due,
                   'po_due', l.due, 'po_qty', l.qty, 'vuot', coalesce(least(v.qty, greatest(v.cong_don - l.qty, 0)), 0), 'tong_l', v.tong,
                   'pct', h.pct, 'co_bom', h.co_bom, 'delay', h.delay) order by l.seq) as hm
           from g cross join lateral jsonb_to_recordset(g.hm) as h(line_id bigint, qty numeric, due date, pct numeric, co_bom boolean, delay text)
           join public.po_line l on l.id = h.line_id
           join public.po z on z.id = l.po_id
           left join v on v.code = g.code and v.line_id = h.line_id
          group by 1),
  han as (select k.lsx_code as code, min(l.due) as han
            from public.lsx_po_line k join public.po_line l on l.id = k.line_id where k.lsx_code = any(p_codes) group by 1)
  select x.code, jsonb_build_object('gom', x.gom, 'sp_code', x.sp_code, 'tuan', x.tuan, 'vung', public.lsx_vung(x.tuan)) || jsonb_build_object('code', x.code, 'seq', x.seq, 'yyyymm', x.yyyymm, 'plant', x.plant, 'line', x.line, 'kind', x.kind,
    'src', x.src, 'po', x.po, 'po_id', x.po_id, 'customer', c.name, 'order_name', x.order_name, 'origin_code', x.origin_code, 'note', x.note,
    'vuot_ly_do', x.vuot_ly_do, 'vuot_ghi_chu', x.vuot_ghi_chu, 'duyet_lai', x.vuot_truoc is not null,
    'status', x.status, 'duyet', x.duyet, 'tt', g.tt, 'qty', x.qty, 'start_date', x.start_date, 'due_date', x.due_date, 'han_po', han.han,
    'pct', g.pct, 'n_items', g.n_items, 'hm', coalesce(hm.hm, '[]'::jsonb), 'n_tre', g.n_tre, 'delay', g.delay,
    'cho_io', case when o.chi_phap_nhan and x.status <> 'HUY' and x.kind <> 'F' then o.plant end,
    'created_at', x.created_at, 'created_name', x.created_name, 'submitted_name', x.submitted_name, 'submitted_at', x.submitted_at,
    'approved_name', x.approved_name, 'approved_at', x.approved_at, 'reject_reason', x.reject_reason,
    'req_no', x.req_no, 'req_approver', x.req_approver, 'req_date', x.req_date, 'req_file', x.req_file, 'purpose', x.purpose,
    'mine', x.created_by is not distinct from toi or x.submitted_by is not distinct from toi,
    'can_duyet', x.duyet = 'CHO_DUYET' and x.status = 'DANG_CHAY' and duyet_q and x.plant = any(tp)
                 and ((x.created_by is distinct from toi and x.submitted_by is distinct from toi) or qtv),
    'sx_truoc', x.sx_truoc, 'sx_truoc_name', x.sx_truoc_name, 'sx_truoc_at', x.sx_truoc_at,
    'can_sx_truoc', x.duyet <> 'PHAT_HANH' and x.status = 'DANG_CHAY' and duyet_q and x.plant = any(tp)
                    and ((x.created_by is distinct from toi and x.submitted_by is distinct from toi) or qtv),
    'co_l', x.kind = 'M' and exists (select 1 from public.lsx_plan z where z.origin_code = x.code and z.kind = 'L' and z.status <> 'HUY'))
    from x
    join g on g.code = x.code
    left join hm on hm.code = x.code
    left join han on han.code = x.code
    left join public.po o on o.id = x.po_id
    left join public.customer c on c.id = coalesce(o.customer_id, x.customer_id);
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_ds(p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
 SET jit TO 'off'
AS $function$
declare nm text[]; codes text[]; ds text[]; kq jsonb; loc_nm text := nullif(p ->> 'nm', ''); tim text := lower(btrim(coalesce(p ->> 'q', '')));
  co int := least(greatest(coalesce((p ->> 'co')::int, 25), 1), 200); trang int := greatest(coalesce((p ->> 'trang')::int, 0), 0);
  tat boolean := coalesce((p ->> 'tat_ca')::boolean, false); cot text := coalesce(p ->> 'sort', ''); giam boolean := coalesce((p ->> 'desc')::boolean, false);
  f_tt text := coalesce(p ->> 'tt', ''); f_loai text := coalesce(p ->> 'loai', ''); f_nguon text := coalesce(p ->> 'nguon', '');
  f_dong text := coalesce(p ->> 'dong', ''); f_cb boolean := coalesce(p ->> 'cb', '') <> '';
  f_tu date := nullif(p ->> 'tu', '')::date; f_den date := nullif(p ->> 'den', '')::date;
begin
  perform public.lsx_need('lsx.x');
  perform public.lsx_cd_lam_moi();
  nm := public.nm_duoc();
  codes := array(select code from public.lsx_plan where plant = any(nm));
  with a as materialized (
    select x.code, x.plant, x.line, x.kind, x.src, x.yyyymm, x.seq, x.qty, x.start_date, x.due_date, x.created_name, x.po, x.req_no, x.order_name,
           c.name as khach, g.tt, g.pct, coalesce(g.delay in ('TRE', 'NGUY_CO'), false) and g.tt not in ('DUNG', 'HOAN_THANH') as cb
      from public.lsx_plan x join public.lsx_gon(codes) g on g.code = x.code
      left join public.po o on o.id = x.po_id left join public.customer c on c.id = coalesce(o.customer_id, x.customer_id)),
  dem as (select a.plant, jsonb_build_object('chay', count(*) filter (where a.tt in ('PHAT_HANH', 'DANG_SX')),
            'cho', count(*) filter (where a.tt = 'CHO_DUYET'), 'tre', count(*) filter (where a.cb), 'dung', count(*) filter (where a.tt = 'DUNG')) as j
           from a group by 1),
  f as (
    select a.*, case cot
             when 'nm' then a.plant
             when 'po' then coalesce(nullif(a.po, ''), a.req_no, case a.src when 'PO' then 'PO khách hàng' when 'PHIEU' then 'Phiếu BLĐ duyệt' else 'Chỉ đạo BLĐ' end)
             when 'tt' then array_position(array['CHO_DUYET', 'PHAT_HANH', 'DUNG', 'DANG_SX', 'HUY', 'HOAN_THANH', 'NHAP'], a.tt)::text
             when 'loai' then a.kind when 'dong' then a.line when 'lap' then a.created_name
             when 'han' then a.due_date::text when 'bd' then a.start_date::text
             when 'code' then a.code end as s_chu,
           case cot when 'pct' then a.pct when 'qty' then a.qty end as s_so
      from a
     where (loc_nm is null or a.plant = loc_nm)
       and (tim = '' or strpos(lower(concat_ws(' ', a.code, a.order_name, a.po, a.khach, a.req_no)), tim) > 0)
       and (f_tt = '' or case when f_tt = 'CHAY' then a.tt in ('PHAT_HANH', 'DANG_SX') else a.tt = f_tt end)
       and (f_loai = '' or a.kind = f_loai) and (f_nguon = '' or a.src = f_nguon) and (f_dong = '' or a.line = f_dong)
       and (not f_cb or a.cb)
       and (f_tu is null or a.due_date >= f_tu) and (f_den is null or a.due_date <= f_den)),
  o as (select f.code, row_number() over (order by
            case when not giam then f.s_so end asc nulls last, case when giam then f.s_so end desc nulls last,
            case when not giam then f.s_chu end asc nulls last, case when giam then f.s_chu end desc nulls last,
            f.yyyymm desc, f.seq desc) as rn from f)
  select array(select o.code from o where tat or (o.rn > trang * co and o.rn <= (trang + 1) * co) order by o.rn),
         jsonb_build_object('today', public.v8_today(), 'allowed', to_jsonb(nm), 'co', co,
           'tong', (select count(*) from o),
           'dem', coalesce((select jsonb_object_agg(dem.plant, dem.j) from dem), '{}'::jsonb),
           'dong', coalesce((select jsonb_agg(d.line order by d.line) from (select distinct a.line from a where loc_nm is null or a.plant = loc_nm) d), '[]'::jsonb))
    into ds, kq;
  return kq || jsonb_build_object('lsx', coalesce((select jsonb_agg(r.j order by k.rn)
      from unnest(ds) with ordinality as k(code, rn) join public.lsx_rows(ds) r on r.code = k.code), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_chi_tiet(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; r jsonb;
begin
  perform public.lsx_need('lsx.x');
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code);
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy LSX % trong phạm vi nhà máy của bạn', p_code; end if;
  r := public.lsx_row(x);
  return jsonb_build_object('lsx', r,
    'lines', coalesce((select jsonb_agg(e || jsonb_build_object('po_no', o.po_no, 'sl', public.lsx_line_sl((e ->> 'line_id')::bigint, x.code))) from jsonb_array_elements(r -> 'hm') e join public.po o on o.id = (e ->> 'po_id')::bigint), '[]'::jsonb),
    'dots', public.lsx_dot_json(x.code),
    'stages', public.lsx_lich_json(x.code),
    'files', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'path', f.path, 'name', f.name, 'size', f.size, 'at', f.created_at,
          'by_name', f.created_name, 'xoa', public.lsx_file_xoa_duoc(f, x)) order by f.id) from public.lsx_file f where f.lsx_code = x.code), '[]'::jsonb),
    'them_file', x.src = 'PHIEU' and x.status <> 'HUY' and public.can_do('lsx.tao'),
    'goi_y', public.lsx_cd_goi_y(x.code, x.line),
    'items', coalesce((select jsonb_agg(z) from (
        select i.po_line_id, i.item_no, i.part_code, i.part_name, i.qty_required, i.qty_per_product, i.steps from public.items i
          left join public.po_line l on l.id = i.po_line_id
         where i.lsx = x.code and i.cancel_at is null order by l.seq nulls last, i.item_no, i.part_code limit 300) z), '[]'::jsonb),
    'de_nghi', coalesce((select jsonb_agg(public.lsx_req_row(q) order by q.requested_at desc) from public.lsx_request q where q.lsx_code = x.code), '[]'::jsonb),
    'log', coalesce((select jsonb_agg(jsonb_build_object('action', g.action, 'detail', g.detail, 'by_name', g.by_name, 'at', g.at) order by g.at desc, g.id desc)
        from public.lsx_log g where g.lsx_code = x.code), '[]'::jsonb),
    'lien_quan', coalesce((select jsonb_agg(jsonb_build_object('code', z.code, 'kind', z.kind, 'status', z.status)) from public.lsx_plan z
        where z.origin_code = x.code or z.code = x.origin_code), '[]'::jsonb),
    'quyen', jsonb_build_object('tao', public.can_do('lsx.tao'), 'dieu_do', public.can_do('lsx.dieu_do')));
end $function$;

CREATE OR REPLACE FUNCTION public.po_line_ready(p_line bigint)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select greatest(0, least((select qty from public.po_line where id = p_line),
    coalesce((select sum(public.lsx_hm_co(k.lsx_code, p_line)) from public.lsx_po_line k
      join public.lsx_plan z on z.code = k.lsx_code where k.line_id = p_line and z.status <> 'HUY' and z.kind <> 'F'), 0)) - public.bb_noted(p_line))
$function$;

CREATE OR REPLACE FUNCTION public.po_row(p po, p_gia boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with l as (
    select count(*) as n, coalesce(sum(x.qty), 0) as qty, coalesce(sum(least(x.qty, public.bb_done(x.id))), 0) as done,
           coalesce(sum(x.qty * greatest(public.po_line_prod(x.id), 100 * least(x.qty, public.bb_done(x.id)) / x.qty)) / nullif(sum(x.qty), 0), 0) as pct,
           sum(x.qty * x.price_usd) as usd, sum(x.qty * x.price_vnd) as vnd, min(x.due) as due_min, max(x.due) as due_max,
           (array_agg(x.name order by x.seq))[1] as main_line
      from public.po_line x where x.po_id = p.id),
  u as (select coalesce(jsonb_agg(jsonb_build_object('unit', g.unit, 'qty', g.q) order by g.q desc), '[]'::jsonb) as units
          from (select x.unit, sum(x.qty) as q from public.po_line x where x.po_id = p.id group by x.unit) g),
  b as (select jsonb_array_elements(public.po_batches(p.id)) as j),
  s as (
    select count(*) as n_batch,
           count(*) filter (where (j ->> 'done')::boolean) as n_done,
           count(*) filter (where (j ->> 'on_time')::boolean) as n_on_time,
           count(*) filter (where j ->> 'delay' = 'TRE') as n_late,
           count(*) filter (where j ->> 'delay' = 'NGUY_CO') as n_risk,
           min((j ->> 'due')::date) filter (where not (j ->> 'done')::boolean) as next_due
      from b),
  x as (select count(*) as n, count(*) filter (where z.kind = 'L') as l, count(*) filter (where z.kind = 'M') as m, count(*) filter (where z.kind = 'F') as f
          from public.lsx_plan z where z.code in (select public.po_lsx_codes(p.id)) and z.status <> 'HUY'),
  a as (select public.po_stage_auto(p.id) as auto),
  c as (select k.id, k.code, k.name, k.node_id from public.customer k where k.id = p.customer_id)
  select jsonb_build_object('id', p.id, 'po_no', p.po_no, 'po_date', p.po_date, 'plant', p.plant, 'project', p.project,
    'customer_id', c.id, 'customer_code', c.code, 'customer_name', c.name, 'node_id', c.node_id, 'attrs', public.kh_attrs(c.node_id),
    'status', coalesce(p.status_manual, p.stage_manual, a.auto), 'status_reason', p.status_reason,
    'stage', coalesce(p.stage_manual, a.auto), 'stage_auto', a.auto, 'stage_manual', p.stage_manual,
    'delay', case when p.status_manual is not null then null when s.n_late > 0 then 'TRE' when s.n_risk > 0 then 'NGUY_CO'
                  when s.n_batch > 0 and s.n_done = s.n_batch then 'HOAN_THANH' else 'DUNG' end,
    'n_lines', l.n, 'qty', l.qty, 'delivered', l.done, 'pct', round(l.pct), 'due_min', l.due_min, 'due_max', l.due_max, 'next_due', s.next_due,
    'units', u.units, 'main_line', l.main_line,
    'n_batch', s.n_batch, 'n_done', s.n_done, 'n_on_time', s.n_on_time,
    'value_usd', case when p_gia then coalesce(p.value_usd, l.usd) end,
    'value_vnd', case when p_gia then coalesce(p.value_vnd, l.vnd) end)
  || jsonb_build_object('received_date', p.received_date, 'contract_due', p.contract_due, 'due', coalesce(p.contract_due, l.due_max),
    'done_date', case when l.n > 0 and l.done >= l.qty then
        (select max(n.deliver_date) from public.bb_note n where n.po_id = p.id and n.status = 'DA_DUYET') end,
    'sales', public.dh_nguoi(p.sales_user, p.sales_name), 'planner', public.dh_nguoi(p.planner_user), 'directive', p.directive, 'chi_phap_nhan', p.chi_phap_nhan,
    'n_du_hang', (select count(*) from public.po_line y where y.po_id = p.id and public.po_line_co(y.id) >= y.qty),
    'lsx_n', jsonb_build_object('n', x.n, 'l', x.l, 'm', x.m, 'f', x.f),
    'n_risk_open', (select count(*) from public.po_risk r where r.po_id = p.id and r.status <> 'XONG'))
    from l, u, s, x, a, c
$function$;

CREATE OR REPLACE FUNCTION public.po_stage_auto(p_po bigint)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with l as (select count(*) as n, coalesce(sum(x.qty), 0) as qty, coalesce(sum(least(x.qty, public.bb_done(x.id))), 0) as done
               from public.po_line x where x.po_id = p_po),
  lx as (select z.code from public.lsx_plan z where z.code in (select public.po_lsx_codes(p_po)) and z.status <> 'HUY'),
  it as (
    select i.lsx, i.qty_required as need,
           coalesce((select sum(s.qty) from public.item_stage_summary s where s.item_id = i.id and s.k = jsonb_array_length(i.steps) - 1), 0) as fin,
           exists (select 1 from public.item_stage_summary s where s.item_id = i.id and s.qty > 0) as started
      from public.items i
     where i.lsx in (select code from lx) and i.cancel_at is null and i.qty_required > 0
       and jsonb_typeof(i.steps) = 'array' and jsonb_array_length(i.steps) > 0)
  select case
    when l.n > 0 and l.done >= l.qty then 'HOAN_THANH'
    when l.done > 0 then 'GIAO_HANG'
    when exists (select 1 from lx)
         and not exists (select 1 from lx where not exists (select 1 from it where it.lsx = lx.code))
         and not exists (select 1 from it where it.fin < it.need) then 'NGHIEM_THU'
    when exists (select 1 from it where it.started) then 'SAN_XUAT'
    when exists (select 1 from lx) then 'CHUAN_BI'
    else 'TIEP_NHAN' end
  from l
$function$;

CREATE OR REPLACE FUNCTION public.po_get(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare g boolean; x public.po; r jsonb; auto text; full_ boolean;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  select * into x from public.po where id = p_id;
  if not found then raise exception 'Không tìm thấy PO'; end if;
  if not public.nm_ok(x.plant) then raise exception 'Bạn không có quyền xem PO của nhà máy %', x.plant; end if;
  r := public.po_row(x, g);
  auto := r ->> 'stage_auto';
  full_ := r ->> 'done_date' is not null;
  return r || jsonb_build_object('can_gia', g, 'note', x.note, 'created_name', x.created_name, 'created_at', x.created_at,
    'input_usd', case when g then x.value_usd end, 'input_vnd', case when g then x.value_vnd end,
    'stage_reason', x.stage_reason, 'stage_at', x.stage_at, 'stage_by_name', x.stage_by_name,
    -- gợi ý quay về tự tính khi dữ liệu đã thay đổi so với lúc chỉnh tay
    'stage_suggest', x.stage_manual is not null and auto <> x.stage_manual and auto is distinct from x.stage_auto_at_set,
    'stage_dates', jsonb_strip_nulls(jsonb_build_object(
      'TIEP_NHAN', x.received_date,
      'CHUAN_BI', (select (min(z.created_at) at time zone 'Asia/Ho_Chi_Minh')::date from public.lsx_plan z where z.code in (select public.po_lsx_codes(p_id)) and z.status <> 'HUY'),
      'SAN_XUAT', (select (min(pr.created_at) at time zone 'Asia/Ho_Chi_Minh')::date from public.progress pr join public.items i on i.id = pr.item_id
                     join public.lsx_plan z on z.code = i.lsx where z.code in (select public.po_lsx_codes(p_id)) and z.status <> 'HUY'),
      'NGHIEM_THU', case when auto in ('NGHIEM_THU', 'GIAO_HANG', 'HOAN_THANH') and not exists (
                        select 1 from public.items i join public.lsx_plan z on z.code = i.lsx
                         where z.code in (select public.po_lsx_codes(p_id)) and z.status <> 'HUY' and i.cancel_at is null and i.qty_required > 0
                           and jsonb_typeof(i.steps) = 'array' and jsonb_array_length(i.steps) > 0
                           and coalesce((select sum(s.qty) from public.item_stage_summary s where s.item_id = i.id and s.k = jsonb_array_length(i.steps) - 1), 0) < i.qty_required)
                      then (select (max(pr.created_at) at time zone 'Asia/Ho_Chi_Minh')::date from public.progress pr join public.items i on i.id = pr.item_id
                              join public.lsx_plan z on z.code = i.lsx where z.code in (select public.po_lsx_codes(p_id)) and z.status <> 'HUY') end,
      'GIAO_HANG', (select min(n.deliver_date) from public.bb_note n where n.po_id = p_id and n.status = 'DA_DUYET'),
      'HOAN_THANH', case when full_ then r ->> 'done_date' end))
      || case when x.stage_manual is not null then jsonb_build_object(x.stage_manual, (x.stage_at at time zone 'Asia/Ho_Chi_Minh')::date) else '{}'::jsonb end,
    'co_plants', coalesce((select jsonb_agg(z.plant order by z.plant) from (
        select distinct sp.plant from public.lsx_plan y join public.items i on i.lsx = y.code
          cross join lateral jsonb_array_elements_text(case when jsonb_typeof(i.steps) = 'array' then i.steps else '[]'::jsonb end) t(stage)
          cross join lateral public.stage_plant(t.stage) sp
         where y.code in (select public.po_lsx_codes(p_id)) and y.status <> 'HUY' and i.cancel_at is null and sp.plant is not null and sp.plant <> x.plant) z), '[]'::jsonb),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'seq', l.seq, 'name', l.name, 'code', l.code, 'qty', l.qty, 'unit', l.unit,
        'due', l.due, 'price_usd', case when g then l.price_usd end, 'price_vnd', case when g then l.price_vnd end,
        'delivered', public.bb_done(l.id), 'noted', public.bb_noted(l.id), 'prod', public.po_line_prod(l.id),
        'ready', public.po_line_ready(l.id), 'co', public.po_line_co(l.id),
        'qty_l', coalesce((select sum(k.qty) from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code
                    where k.line_id = l.id and z.kind = 'L' and z.status <> 'HUY'), 0)) order by l.seq)
      from public.po_line l where l.po_id = p_id), '[]'::jsonb),
    'batches', public.po_batches(p_id),
    'lsx', coalesce((select jsonb_agg(jsonb_build_object('code', z.code, 'kind', z.kind, 'src', z.src, 'status', z.status,
        'order_name', z.order_name, 'plant', z.plant, 'pct', public.lsx_pct(z.code), 'n_items', coalesce(s.n_items, 0),
        'late', coalesce(s.due_min_open < public.v8_today(), false) and z.status <> 'HUY',
        'lines', coalesce((select jsonb_agg(jsonb_build_object('line_id', k.line_id, 'qty', k.qty)) from public.lsx_po_line k where k.lsx_code = z.code), '[]'::jsonb))
        order by z.yyyymm, z.seq) from public.lsx_plan z left join public.lsx_summary s on s.lsx = z.code where z.code in (select public.po_lsx_codes(p_id))), '[]'::jsonb),
    'notes', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'doc_no', n.doc_no, 'status', n.status, 'deliver_date', n.deliver_date,
        'qty', (select sum(bl.qty) from public.bb_note_line bl where bl.note_id = n.id), 'created_name', n.created_name) order by n.id)
        from public.bb_note n where n.po_id = p_id), '[]'::jsonb),
    'risks', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'content', k.content, 'level', k.level,
        'owner', public.dh_nguoi(k.owner_user, k.owner_name), 'due', k.due, 'status', k.status, 'note', k.note, 'at', k.created_at, 'by_name', k.created_name)
        order by (k.status = 'XONG'), case k.level when 'CAO' then 0 when 'TB' then 1 else 2 end, k.due nulls last, k.id) from public.po_risk k where k.po_id = p_id), '[]'::jsonb),
    'comms', coalesce((select jsonb_agg(to_jsonb(c) order by c.id desc) from public.po_comm c where c.po_id = p_id), '[]'::jsonb),
    'files', public.dh_files('po', p_id),
    'logs', public.dh_logs('po', p_id, g));
end $function$;

CREATE OR REPLACE FUNCTION public.po_chuoi(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.po;
begin
  perform public.dh_need('po.x');
  select * into x from public.po where id = p_id;
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy PO'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('code', y.code,
      'co', coalesce((select jsonb_agg(distinct sp.plant) from public.items i
                 cross join lateral jsonb_array_elements_text(case when jsonb_typeof(i.steps) = 'array' then i.steps else '[]'::jsonb end) t(stage)
                 cross join lateral public.stage_plant(t.stage) sp
                where i.lsx = y.code and i.cancel_at is null and sp.plant is not null and sp.plant <> y.plant), '[]'::jsonb))
      order by y.yyyymm, y.seq) from public.lsx_plan y where y.code in (select public.po_lsx_codes(p_id)) and y.status <> 'HUY' and y.kind <> 'F'), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_for_po(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.dh_need('po.x');
  return coalesce((select jsonb_agg(jsonb_build_object('code', x.code, 'kind', x.kind, 'order_name', x.order_name) order by x.yyyymm desc, x.seq desc)
    from public.lsx_plan x join public.po p on p.id = p_id
   where x.status <> 'HUY' and not x.gom and public.nm_ok(p.plant) and (x.po_id = p_id or (x.po_id is null and (btrim(x.po) = '' or lower(btrim(x.po)) = lower(btrim(p.po_no)))))), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.po_set_status(p_id bigint, p_status text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare s text := nullif(upper(public.v8_trim(p_status)), ''); why text := public.v8_trim(p_reason); x public.po;
begin
  perform public.dh_need('po.s');
  select * into x from public.po where id = p_id for update;
  if not found then raise exception 'Không tìm thấy PO'; end if;
  if s is not null and s not in ('TAM_DUNG', 'HUY') then raise exception 'Trạng thái không hợp lệ'; end if;
  if x.status_manual = 'HUY' then raise exception 'PO đã hủy'; end if;
  if s is not null and why = '' then raise exception 'Tạm dừng / hủy PO phải ghi lý do'; end if;
  if s = 'HUY' then
    if exists (select 1 from public.lsx_plan z where z.po_id = p_id and z.status <> 'HUY') then
      raise exception 'PO đã có LSX: hủy PO phải đi qua Dừng / hủy LSX trước (phân hệ Kế hoạch)';
    end if;
    if exists (select 1 from public.bb_note n where n.po_id = p_id and n.status <> 'HUY') then raise exception 'PO đã có BBGH, không hủy được'; end if;
  end if;
  if s = 'HUY' then   -- trả phần đã phân bổ về lệnh gom
    delete from public.lsx_po_line k using public.po_line l, public.lsx_plan z where l.id = k.line_id and l.po_id = p_id and z.code = k.lsx_code and z.gom;
    perform public.lsx_gom_sau(z.code) from public.lsx_plan z where z.gom and z.customer_id = x.customer_id and z.status <> 'HUY';
  end if;
  update public.po set status_manual = s, status_reason = case when s is null then null else why end where id = p_id;
  perform public.dh_log_add('po', p_id, case s when 'HUY' then 'Hủy PO' when 'TAM_DUNG' then 'Tạm dừng PO' else 'Tiếp tục PO' end, why);
end $function$;

CREATE OR REPLACE FUNCTION public.po_write(p jsonb, p_gia boolean)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_id bigint := (p ->> 'id')::bigint; old public.po; cus bigint := (p ->> 'customer_id')::bigint;
  v_no text := public.v8_trim(p ->> 'po_no'); d date; pl text := upper(public.v8_trim(p ->> 'plant'));
  e jsonb; el jsonb; i int := 0; lid bigint; ids bigint[] := '{}'; keep bigint[] := '{}'; bid bigint; bkeep bigint[] := '{}';
  q numeric; due_ date; pu numeric; pv numeric; vu numeric; vv numeric; ol public.po_line; has_lsx boolean;
  gom_cu jsonb; chg text[] := '{}'; mch text[] := '{}'; due_old text; due_new text; batches jsonb; bno int;
  nhan date; han date; su uuid; sn text; pu_ uuid; cd text; pn boolean;
begin
  if not exists (select 1 from public.customer where id = cus) then raise exception 'Chưa chọn khách hàng'; end if;
  if v_no = '' then raise exception 'Chưa nhập số PO'; end if;
  if length(v_no) > 100 then raise exception 'Số PO tối đa 100 ký tự'; end if;
  d := public.dh_date(p ->> 'po_date', 'Ngày đặt hàng');
  if d is null then raise exception 'Chưa nhập ngày đặt hàng'; end if;
  if pl not in ('THCK', 'NMK', 'TBCD') then raise exception 'Chưa chọn nhà máy đầu mối (THCK, NMK, TBCD)'; end if;
  if exists (select 1 from public.po x where x.customer_id = cus and lower(btrim(x.po_no)) = lower(v_no) and x.id is distinct from v_id) then
    raise exception 'Số PO “%” đã có của khách hàng này', v_no;
  end if;
  if jsonb_typeof(p -> 'lines') is distinct from 'array' or jsonb_array_length(p -> 'lines') = 0 then raise exception 'PO phải có ít nhất một hạng mục'; end if;

  -- Trường không gửi lên thì giữ nguyên giá trị cũ
  if v_id is not null then select * into old from public.po where id = v_id; end if;
  nhan := case when p ? 'received_date' then public.dh_date(p ->> 'received_date', 'Ngày nhận PO') else old.received_date end;
  nhan := coalesce(nhan, old.received_date, public.v8_today());
  han := case when p ? 'contract_due' then public.dh_date(p ->> 'contract_due', 'Hạn giao theo hợp đồng') else old.contract_due end;
  su := case when p ? 'sales_user' then nullif(p ->> 'sales_user', '')::uuid else old.sales_user end;
  sn := case when p ? 'sales_name' then nullif(public.v8_trim(p ->> 'sales_name'), '') else old.sales_name end;
  if su is not null then
    if not exists (select 1 from public.profiles where id = su) then raise exception 'NV kinh doanh không có trong Nhân sự'; end if;
    sn := null;
  end if;
  if length(coalesce(sn, '')) > 100 then raise exception 'Tên NV kinh doanh tối đa 100 ký tự'; end if;
  pu_ := case when p ? 'planner_user' then nullif(p ->> 'planner_user', '')::uuid else old.planner_user end;
  if v_id is null then pu_ := coalesce(pu_, auth.uid()); end if;
  if pu_ is not null and pu_ is distinct from old.planner_user and pu_ is distinct from auth.uid()
     and not exists (select 1 from public.profiles where id = pu_ and perms ->> 'cv' = 'khdh') then
    raise exception 'CV kế hoạch phụ trách phải có chức danh “CV kế hoạch quản trị đơn hàng”';
  end if;
  cd := case when p ? 'directive' then nullif(public.v8_trim(p ->> 'directive'), '') else old.directive end;
  if length(coalesce(cd, '')) > 1000 then raise exception 'Chỉ đạo tối đa 1.000 ký tự'; end if;

  pn := coalesce(case when p ? 'chi_phap_nhan' then (p ->> 'chi_phap_nhan')::boolean else old.chi_phap_nhan end, false);

  if v_id is null then
    vu := case when p_gia then public.dh_num(p ->> 'value_usd', 'Giá trị USD') end;
    vv := case when p_gia then public.dh_num(p ->> 'value_vnd', 'Giá trị VNĐ') end;
    insert into public.po (customer_id, po_no, po_date, plant, project, note, value_usd, value_vnd, quote_id, created_by, created_name,
                           received_date, contract_due, sales_user, sales_name, planner_user, directive, chi_phap_nhan)
    values (cus, v_no, d, pl, public.v8_trim(p ->> 'project'), nullif(public.v8_trim(p ->> 'note'), ''), vu, vv,
            (p ->> 'quote_id')::bigint, auth.uid(), public.cfg_me(), nhan, han, su, sn, pu_, cd, pn)
    returning id into v_id;
  else
    select * into old from public.po where id = v_id for update;
    if not found then raise exception 'Không tìm thấy PO'; end if;
    if old.status_manual = 'HUY' then raise exception 'PO đã hủy, không sửa được'; end if;
    has_lsx := exists (select 1 from public.lsx_plan x where x.po_id = v_id and x.status <> 'HUY');
    if old.customer_id <> cus and (has_lsx or exists (select 1 from public.bb_note where po_id = v_id and status <> 'HUY')) then
      raise exception 'PO đã có LSX hoặc BBGH, không đổi khách hàng';
    end if;
    vu := case when p_gia then public.dh_num(p ->> 'value_usd', 'Giá trị USD') else old.value_usd end;
    vv := case when p_gia then public.dh_num(p ->> 'value_vnd', 'Giá trị VNĐ') else old.value_vnd end;
    if old.po_no <> v_no then chg := chg || ('Số PO: ' || old.po_no || ' → ' || v_no); end if;
    if old.po_date <> d then chg := chg || ('Ngày đặt hàng: ' || old.po_date || ' → ' || d); end if;
    if old.plant <> pl then chg := chg || ('Đầu mối: ' || old.plant || ' → ' || pl); end if;
    if old.customer_id <> cus then chg := chg || 'Đổi khách hàng'::text; end if;
    if old.project <> public.v8_trim(p ->> 'project') then chg := chg || ('Dự án: ' || public.v8_trim(p ->> 'project')); end if;
    if old.value_usd is distinct from vu then mch := mch || ('Giá trị USD: ' || coalesce(old.value_usd::text, '—') || ' → ' || coalesce(vu::text, '—')); end if;
    if old.value_vnd is distinct from vv then mch := mch || ('Giá trị VNĐ: ' || coalesce(old.value_vnd::text, '—') || ' → ' || coalesce(vv::text, '—')); end if;
    if old.received_date <> nhan then chg := chg || ('Ngày nhận PO: ' || old.received_date || ' → ' || nhan); end if;
    if old.contract_due is distinct from han then chg := chg || ('Hạn hợp đồng: ' || coalesce(old.contract_due::text, '—') || ' → ' || coalesce(han::text, '—')); end if;
    if (old.sales_user, old.sales_name) is distinct from (su, sn) then
      chg := chg || ('NV kinh doanh: ' || coalesce(public.dh_nguoi(old.sales_user, old.sales_name) ->> 'name', '—') || ' → ' || coalesce(public.dh_nguoi(su, sn) ->> 'name', '—'));
    end if;
    if old.planner_user is distinct from pu_ then
      chg := chg || ('CV kế hoạch: ' || coalesce(public.dh_nguoi(old.planner_user) ->> 'name', '—') || ' → ' || coalesce(public.dh_nguoi(pu_) ->> 'name', '—'));
    end if;
    if old.chi_phap_nhan <> pn then chg := chg || (case when pn then 'Đánh dấu' else 'Bỏ đánh dấu' end || ' “chỉ đứng pháp nhân, không sản xuất”'); end if;
    if old.directive is distinct from cd then chg := chg || ('Chỉ đạo: ' || coalesce(cd, '—')); end if;
    due_old := (select string_agg(no || ':' || due, ', ' order by due, no) from public.po_delivery where po_id = v_id);
    update public.po set customer_id = cus, po_no = v_no, po_date = d, plant = pl, project = public.v8_trim(p ->> 'project'),
           note = nullif(public.v8_trim(p ->> 'note'), ''), value_usd = vu, value_vnd = vv,
           received_date = nhan, contract_due = han, sales_user = su, sales_name = sn, planner_user = pu_, directive = cd, chi_phap_nhan = pn where id = v_id;
    if old.po_no <> v_no then update public.lsx_plan set po = v_no where po_id = v_id and po = old.po_no; end if;
  end if;

  -- Phân bổ của lệnh gom: trả lại trước, phân bổ lại ở cuối theo số mới
  if old.id is not null then
    perform public.lsx_khoa_dong(array(select id from public.po_line where po_id = v_id));
    with xoa as (delete from public.lsx_po_line k using public.po_line l, public.lsx_plan z
                  where l.id = k.line_id and l.po_id = v_id and z.code = k.lsx_code and z.gom returning k.lsx_code, k.line_id, k.qty, k.xep_at)
    select jsonb_agg(jsonb_build_object('c', lsx_code, 'l', line_id, 'q', qty, 'x', xep_at)) into gom_cu from xoa;
  end if;

  -- Hạng mục
  for e in select x from jsonb_array_elements(p -> 'lines') x loop
    i := i + 1;
    q := public.dh_num(e ->> 'qty', 'Hạng mục ' || i || ': số lượng');
    due_ := public.dh_date(e ->> 'due', 'Hạng mục ' || i || ': hạn giao');
    if public.v8_trim(e ->> 'name') = '' then raise exception 'Hạng mục %: chưa nhập tên', i; end if;
    if q is null or q <= 0 then raise exception 'Hạng mục %: số lượng phải lớn hơn 0', i; end if;
    if public.v8_trim(e ->> 'unit') = '' then raise exception 'Hạng mục %: chưa nhập ĐVT', i; end if;
    if due_ is null then raise exception 'Hạng mục %: chưa nhập hạn giao', i; end if;
    lid := (e ->> 'id')::bigint; ol := null;
    if lid is not null then
      select * into ol from public.po_line where id = lid and po_id = v_id for update;
      if not found then raise exception 'Hạng mục % không thuộc PO này', i; end if;
    end if;
    pu := case when p_gia then public.dh_num(e ->> 'price_usd', 'Hạng mục ' || i || ': đơn giá USD') else ol.price_usd end;
    pv := case when p_gia then public.dh_num(e ->> 'price_vnd', 'Hạng mục ' || i || ': đơn giá VNĐ') else ol.price_vnd end;
    if lid is null then
      insert into public.po_line (po_id, seq, name, code, qty, unit, price_usd, price_vnd, due)
      values (v_id, i, public.v8_trim(e ->> 'name'), nullif(public.v8_trim(e ->> 'code'), ''), q, public.v8_trim(e ->> 'unit'), pu, pv, due_)
      returning id into lid;
      if old.id is not null then chg := chg || ('Thêm hạng mục ' || public.v8_trim(e ->> 'name') || ' × ' || q); end if;
    else
      if q < ol.qty and exists (select 1 from public.lsx_po_line k join public.lsx_plan x on x.code = k.lsx_code where k.line_id = lid and x.status <> 'HUY') then
        raise exception 'Hạng mục “%” đã có LSX: giảm số lượng phải đi qua Dừng / hủy LSX (phân hệ Kế hoạch)', ol.name;
      end if;
      if q < public.bb_noted(lid) then raise exception 'Hạng mục “%”: số lượng không được nhỏ hơn số đã lập BBGH (%)', ol.name, public.bb_noted(lid); end if;
      if ol.qty <> q then chg := chg || ('SL ' || ol.name || ': ' || ol.qty || ' → ' || q); end if;
      if ol.due <> due_ then chg := chg || ('Hạn ' || ol.name || ': ' || ol.due || ' → ' || due_); end if;
      if ol.name <> public.v8_trim(e ->> 'name') then chg := chg || ('Tên hạng mục: ' || ol.name || ' → ' || public.v8_trim(e ->> 'name')); end if;
      if ol.price_usd is distinct from pu then mch := mch || ('Đơn giá USD ' || ol.name || ': ' || coalesce(ol.price_usd::text, '—') || ' → ' || coalesce(pu::text, '—')); end if;
      if ol.price_vnd is distinct from pv then mch := mch || ('Đơn giá VNĐ ' || ol.name || ': ' || coalesce(ol.price_vnd::text, '—') || ' → ' || coalesce(pv::text, '—')); end if;
      update public.po_line set seq = i, name = public.v8_trim(e ->> 'name'), code = nullif(public.v8_trim(e ->> 'code'), ''), qty = q,
             unit = public.v8_trim(e ->> 'unit'), price_usd = pu, price_vnd = pv, due = due_ where id = lid;
    end if;
    ids := ids || lid; keep := keep || lid;
  end loop;
  for ol in select * from public.po_line where po_id = v_id and not (id = any(keep)) loop
    if exists (select 1 from public.lsx_po_line where line_id = ol.id) then
      raise exception 'Hạng mục “%” đã nối LSX: bỏ hạng mục phải đi qua Dừng / hủy LSX', ol.name;
    end if;
    if exists (select 1 from public.bb_note_line where po_line_id = ol.id) then raise exception 'Hạng mục “%” đã có BBGH, không xóa được', ol.name; end if;
    delete from public.po_line where id = ol.id;
    chg := chg || ('Bỏ hạng mục ' || ol.name);
  end loop;

  -- Đợt giao: p.batches = [{id?, due, note?, lines: [{idx (vị trí hạng mục, từ 0), qty}]}]; không gửi = chia theo hạn của hạng mục
  batches := p -> 'batches';
  if jsonb_typeof(batches) is distinct from 'array' or jsonb_array_length(batches) = 0 then
    select jsonb_agg(jsonb_build_object('due', g.due, 'id', (select z.id from public.po_delivery z where z.po_id = v_id and z.due = g.due order by z.no limit 1),
             'lines', g.lines) order by g.due) into batches
      from (select l.due, jsonb_agg(jsonb_build_object('idx', array_position(ids, l.id) - 1, 'qty', l.qty)) as lines
              from public.po_line l where l.po_id = v_id group by l.due) g;
  end if;
  bno := 0;
  for e in select x from jsonb_array_elements(batches) x loop
    bno := bno + 1;
    due_ := public.dh_date(e ->> 'due', 'Đợt ' || bno || ': hạn giao');
    if due_ is null then raise exception 'Đợt %: chưa nhập hạn giao', bno; end if;
    bid := (e ->> 'id')::bigint;
    if bid is null then
      insert into public.po_delivery (po_id, no, due, note) values (v_id, bno, due_, nullif(public.v8_trim(e ->> 'note'), '')) returning id into bid;
    else
      update public.po_delivery set no = bno, due = due_, note = nullif(public.v8_trim(e ->> 'note'), '') where id = bid and po_id = v_id;
      if not found then raise exception 'Đợt % không thuộc PO này', bno; end if;
      delete from public.po_delivery_line where delivery_id = bid;
    end if;
    for el in select x from jsonb_array_elements(coalesce(e -> 'lines', '[]'::jsonb)) x loop
      q := public.dh_num(el ->> 'qty', 'Đợt ' || bno || ': số lượng');
      lid := ids[(el ->> 'idx')::int + 1];
      if lid is null then raise exception 'Đợt %: hạng mục không hợp lệ', bno; end if;
      if q is null or q = 0 then continue; end if;
      insert into public.po_delivery_line (delivery_id, line_id, qty) values (bid, lid, q);
    end loop;
    if not exists (select 1 from public.po_delivery_line where delivery_id = bid) then raise exception 'Đợt % không có hạng mục nào', bno; end if;
    bkeep := bkeep || bid;
  end loop;
  if exists (select 1 from public.po_delivery z where z.po_id = v_id and not (z.id = any(bkeep)) and exists (select 1 from public.bb_note n where n.delivery_id = z.id)) then
    raise exception 'Không bỏ / đổi hạn được đợt giao đã có BBGH (sửa hạn ở phần chia đợt)';
  end if;
  delete from public.po_delivery z where z.po_id = v_id and not (z.id = any(bkeep));
  select l.name into ol.name from public.po_line l
   where l.po_id = v_id and l.qty <> coalesce((select sum(dl.qty) from public.po_delivery_line dl where dl.line_id = l.id), 0) limit 1;
  if found then raise exception 'Hạng mục “%”: tổng số lượng các đợt giao phải bằng số lượng PO', ol.name; end if;
  if exists (select 1 from public.po_delivery_line dl join public.po_delivery z on z.id = dl.delivery_id
              where z.po_id = v_id and dl.qty < public.bb_noted(dl.line_id, z.id))
     or exists (select 1 from public.bb_note_line bl join public.bb_note n on n.id = bl.note_id
                 where n.po_id = v_id and n.status in ('CHO_KT', 'CHO_DUYET', 'DA_DUYET')
                   and not exists (select 1 from public.po_delivery_line dl where dl.delivery_id = n.delivery_id and dl.line_id = bl.po_line_id)) then
    raise exception 'Đợt giao không được nhỏ hơn số đã lập BBGH của đợt đó';
  end if;

  if old.id is null then
    perform public.dh_log_add('po', v_id, 'Tạo PO', v_no);
    -- LSX cũ chỉ có số PO: tự ghép theo số PO (khi số PO chỉ có ở một PO)
    if (select count(*) from public.po x where lower(btrim(x.po_no)) = lower(v_no)) = 1 then
      update public.lsx_plan set po_id = v_id where po_id is null and lower(btrim(po)) = lower(v_no);
    end if;
  else
    due_new := (select string_agg(no || ':' || due, ', ' order by due, no) from public.po_delivery where po_id = v_id);
    if due_old is distinct from due_new then
      chg := chg || ('Đợt giao: ' || coalesce(due_old, '—') || ' → ' || coalesce(due_new, '—'));
      insert into public.dh_notice (user_id, title, body, po_id)
      select distinct x.created_by, 'PO ' || v_no || ' đổi hạn giao', 'LSX bạn phụ trách thuộc PO này. Đợt giao mới: ' || coalesce(due_new, '—'), v_id
        from public.lsx_plan x where x.po_id = v_id and x.status <> 'HUY' and x.created_by is not null;
    end if;
    if cardinality(chg) > 0 or cardinality(mch) > 0 then
      perform public.dh_log_add('po', v_id, 'Sửa PO', array_to_string(chg, '; '), nullif(array_to_string(mch, '; '), ''));
    end if;
  end if;
  perform public.lsx_gom_hoi(gom_cu);
  perform public.lsx_gom_tu_pb(v_id);
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_thanh_ghi(p_code text, p_target text, p_start date, p_end date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare t record; co boolean := exists (select 1 from public.lsx_po_line where lsx_code = p_code)
  and not exists (select 1 from public.lsx_plan where code = p_code and gom); dong bigint[];   -- lệnh gom: không đổi hạn dòng PO
begin
  select * into t from public.lsx_dich(p_target);
  dong := array(select z.line_id from public.lsx_dich_dong(p_code, p_target, p_end) z);
  if t.loai = 'LSX' then
    update public.lsx_plan set start_date = p_start, due_date = case when co then due_date else p_end end where code = p_code;
  elsif t.loai = 'HM' then
    if not (t.line = any(dong)) then raise exception 'LSX % không có hạng mục này', p_code; end if;
    update public.lsx_plan set start_date = least(start_date, p_start) where code = p_code;
  elsif t.loai = 'CD' then
    update public.lsx_lich set start_date = p_start, end_date = p_end, manual = true
     where lsx_code = p_code and stage = t.stage and (t.line is null or line_id = t.line);
    if not found then raise exception 'LSX % không có công đoạn %', p_code, t.stage; end if;
    update public.lsx_plan set due_date = case when co then due_date else greatest(due_date, p_end) end, start_date = least(start_date, p_start) where code = p_code;
  else
    update public.lsx_dot set start_date = p_start, due_date = p_end where lsx_code = p_code and no = t.no;
    if not found then raise exception 'LSX % không có đợt này', p_code; end if;
    update public.lsx_plan set due_date = case when co then due_date else greatest(due_date, p_end) end, start_date = least(start_date, p_start) where code = p_code;
  end if;
  if co then
    update public.lsx_po_line k set due = p_end where k.lsx_code = p_code and k.line_id = any(dong);
    perform public.lsx_hm_dong_bo(p_code);
  end if;
  if exists (select 1 from public.lsx_plan where code = p_code and gom) then perform public.lsx_gom_sau(p_code); end if;
end $function$;

insert into public.app_migrations (version, name) values ('0046', 'lsx_gom') on conflict (version) do nothing;
notify pgrst, 'reload schema';
