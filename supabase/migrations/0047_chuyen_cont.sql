-- =====================================================================
-- 0047 · Chuyến cont: xuất hàng gộp nhiều PO (Mốc 5C, quy tắc mục 13). BBGH vẫn lập theo từng PO.
-- Trạng thái lưu: DU_KIEN → DA_DONG → DA_XUAT; "Đủ hàng" tính từ thành phẩm (không lưu). Chạy lại an toàn.
-- =====================================================================
create table if not exists public.chuyen (
  id bigint generated always as identity primary key,
  so text not null unique,
  customer_id bigint not null references public.customer(id),
  plant text not null check (plant in ('THCK', 'NMK', 'TBCD')),
  loai text not null default '40' check (loai in ('20', '40')),
  ngay_dong date not null,
  etd date,
  status text not null default 'DU_KIEN' check (status in ('DU_KIEN', 'DA_DONG', 'DA_XUAT')),
  note text,
  created_by uuid,
  created_name text,
  created_at timestamptz not null default now(),
  is_demo boolean not null default false
);
create table if not exists public.chuyen_line (
  chuyen_id bigint not null references public.chuyen(id) on delete cascade,
  po_line_id bigint not null references public.po_line(id),
  qty numeric not null check (qty > 0),
  primary key (chuyen_id, po_line_id)
);
create index if not exists chuyen_line_po_idx on public.chuyen_line (po_line_id);
alter table public.bb_note add column if not exists chuyen_id bigint references public.chuyen(id) on delete set null;
alter table public.chuyen enable row level security;
alter table public.chuyen_line enable row level security;
revoke all on public.chuyen, public.chuyen_line from anon, authenticated;

-- Đã giao ngoài các chuyến cont (BBGH lập tay)
create or replace function public.bb_ngoai_cont(p_line bigint) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(sum(l.qty), 0) from public.bb_note_line l join public.bb_note n on n.id = l.note_id
   where l.po_line_id = p_line and n.status = 'DA_DUYET' and n.chuyen_id is null
$$;

create or replace function public.chuyen_row(h public.chuyen) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare ds jsonb; kien numeric; lap numeric; thieu boolean; du boolean; nay date := public.v8_today(); cb text[] := '{}';
begin
  select coalesce(jsonb_agg(z.j order by z.due, z.po_no, z.seq), '[]'::jsonb),
         sum(z.kien), sum(z.kien / z.suc), bool_or(z.kien is null or z.suc is null), bool_and(z.co >= z.qty)
    into ds, kien, lap, thieu, du
  from (
    select o.po_no, l.seq, l.due, c.qty, ceil(c.qty / s.bo_kien) as kien, case h.loai when '20' then s.kien_20 else s.kien_40 end as suc,
           q.co,
           jsonb_build_object('line_id', l.id, 'po_id', o.id, 'po_no', o.po_no, 'sp_code', upper(btrim(l.code)), 'name', l.name, 'unit', l.unit,
             'qty', c.qty, 'po_qty', l.qty, 'due', l.due, 'bo_kien', s.bo_kien, 'kien', ceil(c.qty / s.bo_kien), 'co', q.co,
             'bbgh', (select jsonb_agg(jsonb_build_object('id', n.id, 'doc_no', n.doc_no, 'status', n.status) order by n.id)
                        from public.bb_note n join public.bb_note_line bl on bl.note_id = n.id
                       where n.chuyen_id = h.id and bl.po_line_id = l.id and n.status <> 'HUY')) as j
      from public.chuyen_line c
      join public.po_line l on l.id = c.po_line_id
      join public.po o on o.id = l.po_id
      left join public.san_pham s on s.code = upper(btrim(l.code))
      cross join lateral (
        -- thành phẩm dành cho chuyến này: trừ phần giao lẻ và phần các chuyến đóng trước
        select greatest(0, least(c.qty, public.po_line_co(l.id) - public.bb_ngoai_cont(l.id)
                 - coalesce((select sum(c2.qty) from public.chuyen_line c2 join public.chuyen h2 on h2.id = c2.chuyen_id
                              where c2.po_line_id = l.id and (h2.ngay_dong, h2.id) < (h.ngay_dong, h.id)), 0))) as co) q
     where c.chuyen_id = h.id) z;
  if h.status = 'DU_KIEN' then
    if not coalesce(du, false) and h.ngay_dong - nay <= 2 then cb := cb || 'Có PO chưa đủ hàng trước ngày đóng cont'::text; end if;
    if not coalesce(thieu, true) and lap < 0.9 and h.ngay_dong - nay <= 2 then cb := cb || 'Cont chưa đầy'::text; end if;
  end if;
  if coalesce(lap, 0) > 1 and not coalesce(thieu, true) then cb := cb || 'Vượt sức chứa cont'::text; end if;
  return jsonb_build_object('id', h.id, 'so', h.so, 'customer_id', h.customer_id, 'customer', (select name from public.customer where id = h.customer_id),
    'plant', h.plant, 'loai', h.loai, 'ngay_dong', h.ngay_dong, 'etd', h.etd, 'status', h.status,
    'tt', case when h.status = 'DU_KIEN' and coalesce(du, false) then 'DU_HANG' else h.status end,
    'note', h.note, 'created_name', h.created_name, 'kien', kien, 'lap_day', case when not coalesce(thieu, true) then round(100 * lap, 1) end,
    'du_hang', coalesce(du, false), 'canh_bao', to_jsonb(cb), 'lines', ds,
    -- giai đoạn đóng kiện của LSX phải xong trước ngày đóng cont
    'tre_dong_kien', coalesce((select jsonb_agg(distinct s.lsx_code) from public.chuyen_line c
        join public.lsx_po_line k on k.line_id = c.po_line_id
        join public.lsx_lich s on s.lsx_code = k.lsx_code and s.stage ilike 'Đóng kiện%' and s.end_date >= h.ngay_dong
       where c.chuyen_id = h.id and h.status = 'DU_KIEN'), '[]'::jsonb));
end $$;

create or replace function public.chuyen_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare nm text[];
begin
  perform public.dh_need('po.x');
  nm := public.nm_duoc();
  return jsonb_build_object('today', public.v8_today(), 'can_sua', public.can_do('bbgh.lap', 'po.s'), 'can_bbgh', public.can_do('bbgh.lap'),
    'ds', coalesce((select jsonb_agg(public.chuyen_row(h) order by (h.status = 'DA_XUAT'), h.ngay_dong, h.id) from public.chuyen h where h.plant = any(nm)), '[]'::jsonb),
    -- khách + nhà máy còn dòng PO có mã sản phẩm chưa giao hết
    'khach', coalesce((select jsonb_agg(z order by z.customer, z.plant) from (
        select distinct o.customer_id, k.name as customer, o.plant from public.po o join public.customer k on k.id = o.customer_id
          join public.po_line l on l.po_id = o.id
         where o.plant = any(nm) and o.status_manual is null and l.qty > public.bb_done(l.id)
           and exists (select 1 from public.san_pham s where s.code = upper(btrim(l.code)))) z), '[]'::jsonb));
end $$;

-- Dòng PO còn ghép được vào chuyến (p_skip: chuyến đang sửa), hàng sẵn trước, rồi theo hạn giao
create or replace function public.chuyen_goi_y(p_cus bigint, p_plant text, p_skip bigint default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
begin
  perform public.dh_need('po.x');
  if not public.nm_ok(p_plant) then raise exception 'Bạn không có quyền với nhà máy %', p_plant; end if;
  return coalesce((select jsonb_agg(z order by (z.san <= 0), z.due, z.po_id, z.seq) from (
      select l.id as line_id, l.seq, o.id as po_id, o.po_no, upper(btrim(l.code)) as sp_code, l.name, l.unit, l.due, l.qty as po_qty,
             s.bo_kien, s.kien_20, s.kien_40,
             l.qty - public.bb_ngoai_cont(l.id) - v.da as con,
             greatest(0, public.po_line_co(l.id) - public.bb_ngoai_cont(l.id) - v.da) as san
        from public.po_line l join public.po o on o.id = l.po_id
        join public.san_pham s on s.code = upper(btrim(l.code))
        cross join lateral (select coalesce(sum(c.qty), 0) as da from public.chuyen_line c where c.po_line_id = l.id and c.chuyen_id is distinct from p_skip) v
       where o.customer_id = p_cus and o.plant = p_plant and o.status_manual is null) z
     where z.con > 0), '[]'::jsonb);
end $$;

create or replace function public.chuyen_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare h public.chuyen; v_id bigint := (p ->> 'id')::bigint; cus bigint := (p ->> 'customer_id')::bigint; pl text := upper(public.v8_trim(p ->> 'plant'));
  no_ text := public.v8_trim(p ->> 'so'); nd date; etd_ date; lo text := coalesce(nullif(p ->> 'loai', ''), '40'); e jsonb; r record; q numeric; con numeric;
begin
  perform public.dh_need('bbgh.lap', 'po.s');
  if v_id is not null then
    select * into h from public.chuyen where id = v_id for update;
    if not found or not public.nm_ok(h.plant) then raise exception 'Không tìm thấy chuyến cont'; end if;
    if h.status <> 'DU_KIEN' then raise exception 'Chuyến % đã đóng cont, không sửa được', h.so; end if;
    cus := h.customer_id; pl := h.plant;
  end if;
  if not exists (select 1 from public.customer where id = cus) then raise exception 'Chưa chọn khách hàng'; end if;
  if pl not in ('THCK', 'NMK', 'TBCD') or not public.nm_ok(pl) then raise exception 'Chọn nhà máy trong phạm vi của bạn'; end if;
  nd := public.dh_date(p ->> 'ngay_dong', 'Ngày đóng cont');
  if nd is null then raise exception 'Chưa nhập ngày đóng cont'; end if;
  etd_ := public.dh_date(p ->> 'etd', 'Ngày tàu chạy');
  if etd_ < nd then raise exception 'Ngày tàu chạy phải từ ngày đóng cont trở đi'; end if;
  if lo not in ('20', '40') then raise exception 'Loại cont: 20ft hoặc 40ft'; end if;
  if jsonb_typeof(p -> 'lines') is distinct from 'array' or jsonb_array_length(p -> 'lines') = 0 then raise exception 'Chuyến cont chưa có dòng PO nào'; end if;
  if no_ = '' then
    perform pg_advisory_xact_lock(hashtext('chuyen_so'));
    select 'CONT-' || to_char(nd, 'YYYY') || '-' || lpad((count(*) + 1)::text, 3, '0') into no_ from public.chuyen where to_char(ngay_dong, 'YYYY') = to_char(nd, 'YYYY');
  end if;
  if exists (select 1 from public.chuyen x where lower(x.so) = lower(no_) and x.id is distinct from v_id) then raise exception 'Số chuyến “%” đã có', no_; end if;
  if v_id is null then
    insert into public.chuyen (so, customer_id, plant, loai, ngay_dong, etd, note, created_by, created_name)
    values (no_, cus, pl, lo, nd, etd_, nullif(public.v8_trim(p ->> 'note'), ''), auth.uid(), public.cfg_me()) returning id into v_id;
  else
    update public.chuyen set so = no_, loai = lo, ngay_dong = nd, etd = etd_, note = nullif(public.v8_trim(p ->> 'note'), '') where id = v_id;
    delete from public.chuyen_line where chuyen_id = v_id;
  end if;
  perform public.lsx_khoa_dong(array(select (z ->> 'line_id')::bigint from jsonb_array_elements(p -> 'lines') z));   -- hai người ghép cùng dòng: lần lượt
  for e in select z from jsonb_array_elements(p -> 'lines') z loop
    q := public.dh_num(e ->> 'qty', 'Số lượng trong chuyến');
    continue when q is null or q = 0;
    select l.id, l.qty, o.po_no, o.customer_id, o.plant, o.status_manual into r from public.po_line l join public.po o on o.id = l.po_id where l.id = (e ->> 'line_id')::bigint;
    if not found or r.customer_id <> cus or r.plant <> pl then raise exception 'Chuyến cont chỉ gồm PO cùng khách hàng, cùng nhà máy'; end if;
    if r.status_manual is not null then raise exception 'PO % đang tạm dừng hoặc đã hủy', r.po_no; end if;
    if q < 0 then raise exception 'Số lượng không được âm'; end if;
    con := r.qty - public.bb_ngoai_cont(r.id) - coalesce((select sum(c.qty) from public.chuyen_line c where c.po_line_id = r.id), 0);
    if q > con then raise exception 'PO %: số lượng % vượt số còn phải giao chưa ghép chuyến (%)', r.po_no, trim_scale(q), trim_scale(greatest(con, 0)); end if;
    insert into public.chuyen_line (chuyen_id, po_line_id, qty) values (v_id, r.id, q);
  end loop;
  if not exists (select 1 from public.chuyen_line where chuyen_id = v_id) then raise exception 'Chuyến cont chưa có dòng PO nào'; end if;
  return jsonb_build_object('id', v_id, 'so', no_);
end $$;

create or replace function public.chuyen_status(p_id bigint, p_status text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare h public.chuyen;
begin
  perform public.dh_need('bbgh.lap', 'po.s');
  select * into h from public.chuyen where id = p_id for update;
  if not found or not public.nm_ok(h.plant) then raise exception 'Không tìm thấy chuyến cont'; end if;
  if p_status = 'DA_DONG' and h.status = 'DU_KIEN' then
    if not (public.chuyen_row(h) ->> 'du_hang')::boolean then raise exception 'Chuyến % chưa đủ hàng, chưa đóng cont được', h.so; end if;
  elsif p_status = 'DU_KIEN' and h.status = 'DA_DONG' then null;   -- mở lại
  elsif p_status = 'DA_XUAT' and h.status = 'DA_DONG' then null;
  elsif p_status = 'XOA' and h.status = 'DU_KIEN' then
    if exists (select 1 from public.bb_note where chuyen_id = h.id and status <> 'HUY') then raise exception 'Chuyến đã lập BBGH, không xóa được'; end if;
    delete from public.chuyen where id = h.id; return;
  else raise exception 'Không chuyển được trạng thái chuyến %', h.so;
  end if;
  update public.chuyen set status = p_status where id = h.id;
end $$;

-- Mỗi PO một BBGH (lưu nháp) cùng số chuyến; số lượng rải vào đợt giao theo hạn (PO nhiều đợt: mỗi đợt một biên bản)
create or replace function public.chuyen_bbgh(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare h public.chuyen; o record; d record; k record; con jsonb; lines jsonb; lay numeric; so_ text; r jsonb; kq jsonb := '[]'::jsonb; n int;
begin
  perform public.dh_need('bbgh.lap');
  select * into h from public.chuyen where id = p_id for update;
  if not found or not public.nm_ok(h.plant) then raise exception 'Không tìm thấy chuyến cont'; end if;
  for o in select distinct x.id, x.po_no from public.chuyen_line c join public.po_line l on l.id = c.po_line_id join public.po x on x.id = l.po_id
            where c.chuyen_id = h.id order by x.po_no loop
    continue when exists (select 1 from public.bb_note b where b.chuyen_id = h.id and b.po_id = o.id and b.status <> 'HUY');
    select jsonb_object_agg(c.po_line_id, c.qty) into con from public.chuyen_line c join public.po_line l on l.id = c.po_line_id where c.chuyen_id = h.id and l.po_id = o.id;
    n := 0;
    for d in select id, no from public.po_delivery where po_id = o.id order by due, no loop
      lines := '[]'::jsonb;
      for k in select key::bigint as line_id, value::numeric as q from jsonb_each_text(con) loop
        select least(k.q, coalesce(sum(dl.qty), 0) - public.bb_noted(k.line_id, d.id)) into lay from public.po_delivery_line dl where dl.delivery_id = d.id and dl.line_id = k.line_id;
        continue when lay is null or lay <= 0;
        lines := lines || jsonb_build_object('line_id', k.line_id, 'qty', lay);
        con := jsonb_set(con, array[k.line_id::text], to_jsonb(k.q - lay));
      end loop;
      continue when jsonb_array_length(lines) = 0;
      n := n + 1;
      so_ := h.so || '-' || o.po_no || case when n > 1 then '-' || n else '' end;
      r := public.bbgh_save(jsonb_build_object('delivery_id', d.id, 'doc_no', so_, 'deliver_date', least(public.v8_today(), h.ngay_dong),
             'note', 'Chuyến cont ' || h.so, 'draft', true, 'lines', lines));
      update public.bb_note set chuyen_id = h.id where id = (r ->> 'id')::bigint;
      kq := kq || jsonb_build_object('id', r -> 'id', 'doc_no', so_, 'po_no', o.po_no);
    end loop;
    if exists (select 1 from jsonb_each_text(con) z where z.value::numeric > 0) then
      raise exception 'PO %: số lượng trong chuyến vượt số còn lại của các đợt giao', o.po_no;
    end if;
  end loop;
  if jsonb_array_length(kq) = 0 then raise exception 'Các PO trong chuyến đã có BBGH'; end if;
  return kq;
end $$;

-- Xóa dữ liệu demo: thêm chuyến cont, lệnh gom, dự báo, sản phẩm demo (phải xóa trước khách)
create or replace function public.demo_purge() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r jsonb; tep jsonb; cus bigint[]; codes text[];
begin
  tep := coalesce((select jsonb_agg(f.path) from public.lsx_file f join public.lsx_plan x on x.code = f.lsx_code where x.is_demo), '[]'::jsonb);
  cus := array(select id from public.customer where is_demo);
  delete from public.chuyen where is_demo or customer_id = any(cus);
  codes := array(select code from public.lsx_plan where gom and (is_demo or customer_id = any(cus)));
  delete from public.bb_scan where pid in (select p.id from public.progress p join public.items i on i.id = p.item_id where i.lsx = any(codes));
  delete from public.handover where item_id in (select id from public.items where lsx = any(codes));
  delete from public.items where lsx = any(codes);
  delete from public.lsx_summary s where s.lsx = any(codes);
  delete from public.lsx_po_line where lsx_code = any(codes);
  delete from public.lsx_plan where code = any(codes);
  delete from public.du_bao where is_demo or customer_id = any(cus);
  r := public.demo_purge_0034();
  delete from public.san_pham s where s.is_demo and not exists (select 1 from public.du_bao_sl d where d.sp_code = s.code)
     and not exists (select 1 from public.du_bao_gia g where g.sp_code = s.code) and not exists (select 1 from public.lsx_plan z where z.sp_code = s.code);
  delete from public.stage_std where is_demo;
  delete from public.stage_cap where is_demo;
  return r || jsonb_build_object('files', coalesce(r -> 'files', '[]'::jsonb) || tep);
end $$;

revoke all on function public.bb_ngoai_cont(bigint), public.chuyen_row(public.chuyen), public.demo_purge() from public, anon, authenticated;
revoke all on function public.chuyen_list(), public.chuyen_goi_y(bigint, text, bigint), public.chuyen_save(jsonb), public.chuyen_status(bigint, text), public.chuyen_bbgh(bigint) from public, anon;
grant execute on function public.chuyen_list(), public.chuyen_goi_y(bigint, text, bigint), public.chuyen_save(jsonb), public.chuyen_status(bigint, text), public.chuyen_bbgh(bigint) to authenticated;

insert into public.app_migrations (version, name) values ('0047', 'chuyen_cont') on conflict (version) do nothing;
notify pgrst, 'reload schema';
