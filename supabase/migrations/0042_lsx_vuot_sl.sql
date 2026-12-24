-- 0042: cho phép tổng SL các LSX vượt SL đơn hàng, có lý do và TP kế hoạch duyệt (quy tắc 12.11). Chạy lại được.
-- Chỉ lệnh L trừ vào SL đơn hàng; M và F hiện riêng; LSX hủy trả lại SL, LSX dừng vẫn tính.

alter table public.lsx_plan add column if not exists vuot_ly_do text check (vuot_ly_do in ('HAO_HUT', 'DU_PHONG', 'CHO_PO', 'KHAC'));
alter table public.lsx_plan add column if not exists vuot_ghi_chu text;
alter table public.lsx_plan add column if not exists vuot_truoc jsonb;       -- SL / đợt trước khi tăng, để khôi phục khi không duyệt
-- thời điểm một LSX nhận (thêm) SL của từng hạng mục: lệnh nhận sau cùng là lệnh mang phần vượt của hạng mục đó
alter table public.lsx_po_line add column if not exists xep_at timestamptz;
do $$ begin
  if exists (select 1 from public.lsx_po_line where xep_at is null) then
    alter table public.lsx_po_line disable trigger user;          -- dữ liệu cũ: chỉ điền thời điểm
    update public.lsx_po_line k set xep_at = z.created_at from public.lsx_plan z where z.code = k.lsx_code and k.xep_at is null;
    alter table public.lsx_po_line enable trigger user;
  end if;
end $$;
alter table public.lsx_po_line alter column xep_at set default clock_timestamp();

-- phần vượt SL ĐH của một LSX, theo từng hạng mục
create or replace function public.lsx_vuot(p_code text) returns table (line_id bigint, name text, po_qty numeric, tong numeric, vuot numeric)
language sql stable security definer set search_path = public, pg_temp as $$
  select l.id, l.name, l.qty, t.tong, least(k.qty, greatest(t.cong_don - l.qty, 0))
    from public.lsx_plan x
    join public.lsx_po_line k on k.lsx_code = x.code
    join public.po_line l on l.id = k.line_id
    cross join lateral (
      select sum(k2.qty) as tong, coalesce(sum(k2.qty) filter (where (k2.xep_at, y.code) <= (k.xep_at, x.code)), 0) as cong_don
        from public.lsx_po_line k2 join public.lsx_plan y on y.code = k2.lsx_code
       where k2.line_id = k.line_id and y.kind = 'L' and y.status <> 'HUY') t
   where x.code = p_code and x.kind = 'L' and x.status <> 'HUY'
$$;

-- SL đã lập của một hạng mục PO (trừ LSX đang sửa): L trừ vào đơn hàng, M / F hiện riêng
create or replace function public.lsx_line_sl(p_line bigint, p_tru text default null) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
      'da', coalesce(sum(k.qty) filter (where y.kind = 'L'), 0),
      'mau', coalesce(sum(k.qty) filter (where y.kind = 'M'), 0),
      'lai', coalesce(sum(k.qty) filter (where y.kind = 'F'), 0),
      'ds', coalesce(jsonb_agg(jsonb_build_object('code', y.code, 'kind', y.kind, 'plant', y.plant, 'status', y.status, 'duyet', y.duyet, 'qty', k.qty)
               order by k.xep_at, y.code), '[]'::jsonb))
    from public.lsx_po_line k join public.lsx_plan y on y.code = k.lsx_code
   where k.line_id = p_line and y.status <> 'HUY' and y.code is distinct from p_tru
$$;

create or replace function public.lsx_vuot_chan(p_code text) returns void
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare r record; x public.lsx_plan;
begin
  select * into x from public.lsx_plan where code = p_code;
  select * into r from public.lsx_vuot(p_code) v where v.vuot > 0 limit 1;
  if found and (x.vuot_ly_do is null or coalesce(btrim(x.vuot_ghi_chu), '') = '') then
    raise exception 'Hạng mục “%”: tổng LSX % > SL ĐH % (vượt %). Phải chọn lý do và ghi chú, rồi TP kế hoạch duyệt',
      r.name, trim_scale(r.tong), trim_scale(r.po_qty), trim_scale(r.tong - r.po_qty);
  end if;
end $$;

-- ghi lý do sau khi lưu SL; hết vượt thì xóa lý do
create or replace function public.lsx_vuot_ghi(p_code text, p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare ly text := upper(public.v8_trim(p ->> 'vuot_ly_do')); gc text := public.v8_trim(p ->> 'vuot_ghi_chu'); ds text;
begin
  select string_agg(v.name || ' +' || trim_scale(v.vuot), ', ') into ds from public.lsx_vuot(p_code) v where v.vuot > 0;
  if ds is null then
    update public.lsx_plan set vuot_ly_do = null, vuot_ghi_chu = null where code = p_code and vuot_ly_do is not null;
    return;
  end if;
  if ly <> '' then
    if ly not in ('HAO_HUT', 'DU_PHONG', 'CHO_PO', 'KHAC') then raise exception 'Lý do vượt SL không hợp lệ'; end if;
    update public.lsx_plan set vuot_ly_do = ly, vuot_ghi_chu = nullif(gc, '') where code = p_code;
  end if;
  perform public.lsx_vuot_chan(p_code);
  perform public.lsx_log_add(p_code, 'VUOT_SL', 'Vượt SL ĐH: ' || ds || coalesce(' · ' || nullif(gc, ''), ''));
end $$;

-- chốt cuối: không trình / phát hành LSX vượt mà thiếu lý do (việc duyệt do lsx_duyet: TP kế hoạch hoặc quản trị viên duyệt thay)
create or replace function public.lsx_vuot_phat_hanh() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.duyet is distinct from old.duyet and new.duyet in ('CHO_DUYET', 'PHAT_HANH') then perform public.lsx_vuot_chan(new.code); end if;
  return null;
end $$;
drop trigger if exists zz_lsx_vuot on public.lsx_plan;
create trigger zz_lsx_vuot after update of duyet on public.lsx_plan for each row execute function public.lsx_vuot_phat_hanh();

-- bỏ chặn cứng phân bổ vượt (0039); vẫn giữ kiểm tra phạm vi nhà máy
create or replace function public.lsx_po_line_max() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare y public.lsx_plan; o public.po;
begin
  select * into y from public.lsx_plan where code = new.lsx_code;
  select p.* into o from public.po p join public.po_line l on l.po_id = p.id where l.id = new.line_id;
  if not (public.nm_ok(o.plant) or (o.chi_phap_nhan and public.nm_ok(y.plant))) then
    raise exception 'Bạn không có quyền với dữ liệu của nhà máy %', o.plant;
  end if;
  return new;
end $$;

-- ảnh chụp SL + đợt để khôi phục khi không duyệt phần tăng
create or replace function public.lsx_sl_chup(p_code text) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('ly_do', x.vuot_ly_do, 'ghi_chu', x.vuot_ghi_chu,
    'xep', (select jsonb_object_agg(k.line_id, k.xep_at) from public.lsx_po_line k where k.lsx_code = x.code),
    'lines', (select jsonb_object_agg(k.line_id, k.qty) from public.lsx_po_line k where k.lsx_code = x.code),
    'dots', coalesce((select jsonb_agg(to_jsonb(d)) from public.lsx_dot d where d.lsx_code = x.code), '[]'::jsonb),
    'dot_lines', coalesce((select jsonb_agg(to_jsonb(d)) from public.lsx_dot_line d where d.lsx_code = x.code), '[]'::jsonb))
    from public.lsx_plan x where x.code = p_code
$$;

create or replace function public.lsx_sl_khoi_phuc(p_code text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare s jsonb; r record;
begin
  select vuot_truoc into s from public.lsx_plan where code = p_code;
  for r in select k.line_id, k.qty, (s -> 'lines' ->> k.line_id::text)::numeric as cu from public.lsx_po_line k where k.lsx_code = p_code loop
    if r.cu is not null and r.cu <> r.qty then
      update public.lsx_po_line set qty = r.cu, xep_at = (s -> 'xep' ->> r.line_id::text)::timestamptz where lsx_code = p_code and line_id = r.line_id;
      perform public.lsx_hm_bom(p_code, r.line_id, r.cu);
    end if;
  end loop;
  delete from public.lsx_dot where lsx_code = p_code;
  delete from public.lsx_dot_line where lsx_code = p_code;
  insert into public.lsx_dot select * from jsonb_populate_recordset(null::public.lsx_dot, s -> 'dots');
  insert into public.lsx_dot_line select * from jsonb_populate_recordset(null::public.lsx_dot_line, s -> 'dot_lines');
  update public.lsx_plan set vuot_ly_do = s ->> 'ly_do', vuot_ghi_chu = s ->> 'ghi_chu', vuot_truoc = null where code = p_code;
  perform public.lsx_hm_dong_bo(p_code);
end $$;

CREATE OR REPLACE FUNCTION public.lsx_lines_write(p_code text, p_lines jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; e jsonb; l public.po_line; q numeric; poid bigint; pon text; warn jsonb; cu jsonb; r record; han date;
begin
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code) for update;
  if not found then raise exception 'Không tìm thấy LSX %', p_code; end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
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

CREATE OR REPLACE FUNCTION public.lsx_lines_set(p_code text, p_lines jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare cu jsonb; r jsonb; c text;
begin
  perform public.dh_need('po.s', 'data.t');
  if not public.can_do('po.x') then raise exception 'Bạn chưa được cấp quyền “Đơn hàng · Xem”.'; end if;
  c := public.lsx_norm(p_code);
  select coalesce(jsonb_object_agg(line_id, qty), '{}'::jsonb) into cu from public.lsx_po_line where lsx_code = c;
  r := public.lsx_lines_write(p_code, p_lines);
  if exists (select 1 from public.lsx_plan x where x.code = c and x.duyet = 'PHAT_HANH')
     and exists (select 1 from public.lsx_vuot(c) v join public.lsx_po_line k on k.lsx_code = c and k.line_id = v.line_id
                  where v.vuot > 0 and k.qty > coalesce((cu ->> k.line_id::text)::numeric, 0)) then
    raise exception 'LSX % đã phát hành: tăng số lượng làm vượt đơn hàng phải làm ở trang LSX (Sửa kế hoạch) để ghi lý do và TP kế hoạch duyệt', c;
  end if;
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_ke_hoach_ghi(p_code text, p jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; e jsonb; f jsonb; n int := 0; tong numeric := 0; q numeric; s date; d date; co int; r record; dq numeric; dmin date;
begin
  select * into x from public.lsx_plan where code = p_code;
  select count(*), min(due) into co, dmin from public.lsx_po_line where lsx_code = x.code;
  q := case when p ? 'qty' then public.dh_num(p ->> 'qty', 'Số lượng LSX') else x.qty end;
  s := case when p ? 'start_date' then public.dh_date(p ->> 'start_date', 'Ngày bắt đầu') else x.start_date end;
  d := case when p ? 'due_date' then public.dh_date(p ->> 'due_date', 'Hạn hoàn thành') else x.due_date end;
  if co > 0 then
    update public.lsx_plan set start_date = s,
      order_name = case when p ? 'order_name' then public.v8_trim(p ->> 'order_name') else order_name end,
      note = case when p ? 'note' and src <> 'BLD' then nullif(public.v8_trim(p ->> 'note'), '') else note end
     where code = x.code;
    if jsonb_typeof(p -> 'lines') = 'array' then
      for e in select z from jsonb_array_elements(p -> 'lines') z loop
        select k.line_id, k.qty, k.due, l.name into r from public.lsx_po_line k join public.po_line l on l.id = k.line_id
         where k.lsx_code = x.code and k.line_id = (e ->> 'line_id')::bigint;
        if not found then raise exception 'Hạng mục không thuộc LSX %', x.code; end if;
        dq := coalesce(public.dh_num(e ->> 'qty', 'Số lượng hạng mục ' || r.name), r.qty);
        if dq <= 0 then raise exception 'Số lượng của hạng mục “%” phải lớn hơn 0', r.name; end if;
        update public.lsx_po_line set qty = dq, due = coalesce(public.dh_date(e ->> 'due', 'Hạn hạng mục ' || r.name), due)
         where lsx_code = x.code and line_id = r.line_id;
        if dq > r.qty then update public.lsx_po_line set xep_at = clock_timestamp() where lsx_code = x.code and line_id = r.line_id; end if;
        if dq <> r.qty then perform public.lsx_hm_bom(x.code, r.line_id, dq); end if;
      end loop;
    else
      if co = 1 and p ? 'qty' and q is not null and q <> x.qty then
        update public.lsx_po_line set qty = q where lsx_code = x.code;
        if q > x.qty then update public.lsx_po_line set xep_at = clock_timestamp() where lsx_code = x.code; end if;
        perform public.lsx_hm_bom(x.code, (select line_id from public.lsx_po_line where lsx_code = x.code), q);
      end if;
      if p ? 'due_date' and d is not null and d is distinct from x.due_date then   -- đổi hạn LSX = đổi hạn sớm nhất
        update public.lsx_po_line set due = d where lsx_code = x.code and (due < d or due = dmin);
      end if;
    end if;
    perform public.lsx_hm_dong_bo(x.code);
  else
    if q is not null and q <= 0 then raise exception 'Số lượng LSX phải lớn hơn 0'; end if;
    if s is not null and d is not null and d < s then raise exception 'Hạn hoàn thành phải sau ngày bắt đầu'; end if;
    update public.lsx_plan set qty = q, start_date = s, due_date = d,
      order_name = case when p ? 'order_name' then public.v8_trim(p ->> 'order_name') else order_name end,
      note = case when p ? 'note' and src <> 'BLD' then nullif(public.v8_trim(p ->> 'note'), '') else note end
     where code = x.code;
  end if;
  select * into x from public.lsx_plan where code = p_code;

  if jsonb_typeof(p -> 'dots') = 'array' then
    delete from public.lsx_dot where lsx_code = x.code;
    for e in select z from jsonb_array_elements(p -> 'dots') z loop
      n := n + 1;
      s := public.dh_date(e ->> 'start_date', 'Ngày bắt đầu đợt ' || n);
      d := public.dh_date(e ->> 'due_date', 'Hạn đợt ' || n);
      if s is null or d is null then raise exception 'Đợt %: nhập đủ số lượng, ngày bắt đầu và hạn hoàn thành', n; end if;
      if d < s then raise exception 'Đợt %: hạn phải sau ngày bắt đầu', n; end if;
      dq := case when co <= 1 then public.dh_num(e ->> 'qty', 'Số lượng đợt ' || n) end;
      if co = 0 then
        if dq is null then raise exception 'Đợt %: nhập đủ số lượng, ngày bắt đầu và hạn hoàn thành', n; end if;
        if x.due_date is not null and d > x.due_date then raise exception 'Đợt %: hạn của đợt vượt hạn hoàn thành của LSX', n; end if;
      end if;
      insert into public.lsx_dot (lsx_code, no, qty, start_date, due_date) values (x.code, n, dq, s, d);
      if co > 0 then
        tong := 0;
        for f in select z from jsonb_array_elements(case when jsonb_typeof(e -> 'lines') = 'array' then e -> 'lines'
                   when co = 1 then jsonb_build_array(jsonb_build_object('line_id', (select line_id from public.lsx_po_line where lsx_code = x.code), 'qty', e -> 'qty'))
                   else '[]'::jsonb end) z loop
          dq := public.dh_num(f ->> 'qty', 'Số lượng đợt ' || n);
          continue when dq is null or dq = 0;
          select k.line_id, k.due, l.name into r from public.lsx_po_line k join public.po_line l on l.id = k.line_id
           where k.lsx_code = x.code and k.line_id = (f ->> 'line_id')::bigint;
          if not found then raise exception 'Đợt %: hạng mục không thuộc LSX', n; end if;
          if d > r.due then raise exception 'Đợt %: hạn của đợt vượt hạn của hạng mục “%”', n, r.name; end if;
          insert into public.lsx_dot_line (lsx_code, no, line_id, qty) values (x.code, n, r.line_id, dq);
          tong := tong + dq;
        end loop;
        if tong = 0 then raise exception 'Đợt %: nhập số lượng cho ít nhất một hạng mục', n; end if;
        if co = 1 then update public.lsx_dot set qty = tong where lsx_code = x.code and no = n; end if;
      end if;
    end loop;
  end if;

  if exists (select 1 from public.lsx_dot where lsx_code = x.code) then
    if co = 0 then
      select sum(k.qty) into tong from public.lsx_dot k where k.lsx_code = x.code;
      if x.qty is null or tong <> x.qty then raise exception 'Tổng số lượng các đợt (%) phải bằng số lượng LSX (%)', trim_scale(tong), coalesce(trim_scale(x.qty)::text, 'chưa nhập'); end if;
    else
      select l.name, k.qty, coalesce((select sum(dl.qty) from public.lsx_dot_line dl where dl.lsx_code = x.code and dl.line_id = k.line_id), 0) as da into r
        from public.lsx_po_line k join public.po_line l on l.id = k.line_id
       where k.lsx_code = x.code and k.qty <> coalesce((select sum(dl.qty) from public.lsx_dot_line dl where dl.lsx_code = x.code and dl.line_id = k.line_id), 0)
       order by l.seq limit 1;
      if found then raise exception 'Tổng SL các đợt của hạng mục “%” (%) phải bằng SL hạng mục (%)', r.name, trim_scale(r.da), trim_scale(r.qty); end if;
    end if;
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
  x := public.lsx_lay(p_code);
  if x.status in ('HUY', 'HOAN_THANH') then raise exception 'LSX % đã đóng', x.code; end if;
  if x.duyet = 'CHO_DUYET' then raise exception 'LSX % đang chờ duyệt, không sửa được', x.code; end if;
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

CREATE OR REPLACE FUNCTION public.lsx_tao(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare r jsonb; src_ text := upper(public.v8_trim(p ->> 'src')); cd text[]; c text; q numeric; co boolean;
begin
  perform public.lsx_need('lsx.tao');
  if src_ = 'BLD' then
    return public.lsx_proposal_create(p) || jsonb_build_object('de_xuat', true);
  end if;
  co := jsonb_typeof(p -> 'lines') = 'array' and jsonb_array_length(p -> 'lines') > 0;
  if co is true then
    -- hạn chung (nếu gửi) làm hạn cho hạng mục chưa ghi hạn riêng
    if public.v8_trim(p ->> 'due_date') <> '' then
      p := jsonb_set(p, '{lines}', (select jsonb_agg(case when public.v8_trim(e ->> 'due') = '' then e || jsonb_build_object('due', p ->> 'due_date') else e end)
                                      from jsonb_array_elements(p -> 'lines') e));
    end if;
  else
    if public.dh_date(p ->> 'due_date', 'Hạn hoàn thành') is null then raise exception 'Chưa nhập hạn hoàn thành'; end if;
    q := public.dh_num(p ->> 'qty', 'Số lượng LSX');
    if q is null or q <= 0 then raise exception 'Số lượng LSX phải lớn hơn 0'; end if;
  end if;
  r := public.lsx_create(p);
  c := r ->> 'code';
  perform public.lsx_ke_hoach_ghi(c, case when exists (select 1 from public.lsx_po_line where lsx_code = c) then p - 'qty' - 'due_date' - 'lines' else p end);
  cd := array(select public.v8_trim(t) from jsonb_array_elements_text(coalesce(p -> 'stages', '[]'::jsonb)) t);
  if cardinality(cd) > 0 then perform public.lsx_xep_ghi(c, cd); end if;
  perform public.lsx_vuot_ghi(c, p);
  perform public.lsx_log_add(c, 'TAO', 'Tạo LSX (nháp)');
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_chuyen_l(p_code text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; r jsonb; c text; q numeric; d date; cd text[]; co boolean; dong jsonb;
begin
  perform public.lsx_need('lsx.tao');
  x := public.lsx_lay(p_code);
  if x.kind <> 'M' then raise exception 'Chỉ chuyển được lệnh mẫu (M)'; end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
  if exists (select 1 from public.lsx_plan where origin_code = x.code and kind = 'L' and status <> 'HUY') then
    raise exception 'Lệnh mẫu % đã được chuyển thành lệnh L', x.code;
  end if;
  co := exists (select 1 from public.lsx_po_line where lsx_code = x.code);
  q := public.dh_num(p ->> 'qty', 'Số lượng lệnh L');
  d := public.dh_date(p ->> 'due_date', 'Hạn hoàn thành');
  dong := case when jsonb_typeof(p -> 'lines') = 'array' then p -> 'lines' else '[]'::jsonb end;
  if co then
    if jsonb_array_length(dong) = 0 then raise exception 'Nhập số lượng của ít nhất một hạng mục cho lệnh L'; end if;
    if d is not null then
      dong := (select jsonb_agg(case when public.v8_trim(e ->> 'due') = '' then e || jsonb_build_object('due', d) else e end) from jsonb_array_elements(dong) e);
    end if;
  elsif q is null or q <= 0 or d is null then raise exception 'Nhập số lượng và hạn hoàn thành của lệnh L';
  end if;
  r := public.lsx_issue(jsonb_build_object('plant', x.plant, 'line', x.line, 'kind', 'L', 'src', x.src, 'po', x.po, 'order_name', x.order_name,
         'req_no', x.req_no, 'req_approver', x.req_approver, 'req_date', x.req_date, 'req_file', x.req_file, 'purpose', x.purpose),
         x.proposal_id, auth.uid(), public.cfg_me());
  c := r ->> 'code';
  -- lệnh L vẫn phải qua duyệt
  update public.lsx_plan set origin_code = x.code, po_id = x.po_id, duyet = 'NHAP', approved_by = null, approved_name = null, approved_at = null where code = c;
  if jsonb_array_length(dong) > 0 then perform public.lsx_lines_write(c, dong); end if;
  if not co then perform public.lsx_ke_hoach_ghi(c, jsonb_build_object('qty', q, 'due_date', d)); end if;
  -- chép chi tiết + công đoạn (BOM): mỗi LSX khóa một bản riêng
  insert into public.items (lsx, po, po_line_id, receiver, item_no, part_code, qty_required, due_dates, part_name, process_id, qty_per_product, steps, delivery_date,
                            material, dim_l, dim_w, dim_t, shape, dn, dt, order_name, tech_note, imp_by, imp_name, imp_at, mat_desc, kl_dh, lvl, bom_origin)
  select c, i.po, i.po_line_id, i.receiver, i.item_no, i.part_code,
         case when coalesce(i.qty_per_product, 0) > 0 and q > 0 then i.qty_per_product * q else i.qty_required end, i.due_dates, i.part_name, i.process_id,
         i.qty_per_product, i.steps, coalesce((select k.due from public.lsx_po_line k where k.lsx_code = c and k.line_id = i.po_line_id), d), i.material, i.dim_l, i.dim_w, i.dim_t, i.shape, i.dn, i.dt, i.order_name, i.tech_note,
         auth.uid(), public.cfg_me(), now(), i.mat_desc, i.kl_dh, i.lvl, i.bom_origin
    from public.items i where i.lsx = x.code and i.cancel_at is null
     and (i.po_line_id is null or exists (select 1 from public.lsx_po_line k where k.lsx_code = c and k.line_id = i.po_line_id));
  update public.items n set parent_id = pn.id
    from public.items o join public.items po_ on po_.id = o.parent_id
    join public.items pn on pn.lsx = c and pn.po = po_.po and pn.item_no = po_.item_no and pn.part_code = po_.part_code
   where n.lsx = c and o.lsx = x.code and n.po = o.po and n.item_no = o.item_no and n.part_code = o.part_code;
  cd := array(select s.stage from public.lsx_lich s where s.lsx_code = x.code group by s.stage order by min(s.seq), s.stage);
  if cardinality(cd) > 0 then perform public.lsx_xep_ghi(c, cd); end if;
  perform public.lsx_vuot_ghi(c, p);
  perform public.lsx_log_add(c, 'TAO', 'Chuyển từ lệnh mẫu ' || x.code);
  perform public.lsx_log_add(x.code, 'CHUYEN_L', 'Đã tạo lệnh ' || c);
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_duyet(p_code text, p_ok boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x public.lsx_plan; why text := public.v8_trim(p_reason);
begin
  perform public.lsx_need('lsx.duyet');
  x := public.lsx_lay(p_code);
  if x.duyet <> 'CHO_DUYET' or x.status <> 'DANG_CHAY' then raise exception 'LSX % không ở trạng thái chờ duyệt', x.code; end if;
  if not public.lsx_is_tpkh(x.plant) then raise exception 'Chỉ TP kế hoạch của nhà máy đầu mối % được duyệt LSX này', x.plant; end if;
  if (auth.uid() is not distinct from x.submitted_by or auth.uid() is not distinct from x.created_by) and not public.qtv_duyet() then
    raise exception 'Không được tự duyệt LSX do chính mình lập hoặc trình';
  end if;
  if p_ok then
    update public.lsx_plan set duyet = 'PHAT_HANH', vuot_truoc = null, approved_by = auth.uid(), approved_name = public.duyet_ten(), approved_at = now() where code = x.code;
    perform public.lsx_log_add(x.code, 'DUYET', 'Duyệt phát hành' || public.duyet_ghi() || coalesce(': ' || nullif(why, ''), ''));
  else
    if why = '' then raise exception 'Từ chối thì bắt buộc ghi lý do'; end if;
    if x.vuot_truoc is not null then   -- không duyệt phần tăng: trả về SL cũ, LSX chạy tiếp
      perform public.lsx_sl_khoi_phuc(x.code);
      update public.lsx_plan set duyet = 'PHAT_HANH', reject_reason = why, approved_by = auth.uid(), approved_name = public.duyet_ten(), approved_at = now() where code = x.code;
    else
      update public.lsx_plan set duyet = 'NHAP', reject_reason = why where code = x.code;
    end if;
    perform public.lsx_log_add(x.code, 'TU_CHOI', why || public.duyet_ghi());
  end if;
  return jsonb_build_object('code', x.code);
end $function$;

CREATE OR REPLACE FUNCTION public.lsx_row(x lsx_plan)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare pct numeric; tt text; n int; o public.po; kh text; han date; hm jsonb; n_hm int; n_tre int; n_nguy int; tre text;
begin
  select s.n_items into n from public.lsx_summary s where s.lsx = x.code;
  pct := public.lsx_pct(x.code);
  tt := public.lsx_tt(x, pct);
  if x.po_id is not null then
    select * into o from public.po where id = x.po_id;
    select c.name into kh from public.customer c where c.id = o.customer_id;
  end if;
  han := public.lsx_han_po(x.code);
  -- cảnh báo theo từng hạng mục (chỉ LSX đã vào sản xuất)
  select coalesce(jsonb_agg(z.j order by z.seq), '[]'::jsonb), count(*), count(*) filter (where z.d = 'TRE'), count(*) filter (where z.d = 'NGUY_CO')
    into hm, n_hm, n_tre, n_nguy from (
    select l.seq, q.d, jsonb_build_object('line_id', h.line_id, 'name', l.name, 'code', l.code, 'unit', l.unit, 'qty', h.qty, 'due', h.due,
             'po_due', l.due, 'po_qty', l.qty, 'vuot', coalesce(v.vuot, 0), 'tong_l', v.tong, 'pct', h.pct, 'co_bom', h.co_bom, 'delay', q.d) as j
      from public.lsx_hm_tinh(x.code) h join public.po_line l on l.id = h.line_id
      left join public.lsx_vuot(x.code) v on v.line_id = h.line_id
      cross join lateral (select case when tt in ('HUY', 'NHAP', 'CHO_DUYET') or h.due is null then null
                                      else public.dh_delay(h.due, coalesce(x.start_date, x.created_at::date), h.pct >= 100, h.pct) end as d) q) z;
  tre := case when tt in ('HUY', 'NHAP', 'CHO_DUYET') or x.due_date is null then null
              when n_hm = 0 then public.dh_delay(x.due_date, coalesce(x.start_date, x.created_at::date), tt = 'HOAN_THANH', pct)
              when tt = 'HOAN_THANH' then 'HOAN_THANH'
              when n_tre > 0 then 'TRE' when n_nguy > 0 then 'NGUY_CO' else 'DUNG' end;
  return jsonb_build_object('code', x.code, 'seq', x.seq, 'yyyymm', x.yyyymm, 'plant', x.plant, 'line', x.line, 'kind', x.kind,
    'src', x.src, 'po', x.po, 'po_id', x.po_id, 'customer', kh, 'order_name', x.order_name, 'origin_code', x.origin_code, 'note', x.note,
    'vuot_ly_do', x.vuot_ly_do, 'vuot_ghi_chu', x.vuot_ghi_chu, 'duyet_lai', x.vuot_truoc is not null,
    'status', x.status, 'duyet', x.duyet, 'tt', tt, 'qty', x.qty, 'start_date', x.start_date, 'due_date', x.due_date, 'han_po', han,
    'pct', pct, 'n_items', coalesce(n, 0), 'hm', hm, 'n_tre', n_tre, 'delay', tre,
    'cho_io', case when o.chi_phap_nhan and x.status <> 'HUY' and x.kind <> 'F' then o.plant end,
    'created_at', x.created_at, 'created_name', x.created_name, 'submitted_name', x.submitted_name, 'submitted_at', x.submitted_at,
    'approved_name', x.approved_name, 'approved_at', x.approved_at, 'reject_reason', x.reject_reason,
    'req_no', x.req_no, 'req_approver', x.req_approver, 'req_date', x.req_date, 'req_file', x.req_file, 'purpose', x.purpose,
    'mine', x.created_by is not distinct from auth.uid() or x.submitted_by is not distinct from auth.uid(),
    'can_duyet', x.duyet = 'CHO_DUYET' and x.status = 'DANG_CHAY' and public.can_do('lsx.duyet') and public.lsx_is_tpkh(x.plant)
                 and ((x.created_by is distinct from auth.uid() and x.submitted_by is distinct from auth.uid()) or public.qtv_duyet()),
    'sx_truoc', x.sx_truoc, 'sx_truoc_name', x.sx_truoc_name, 'sx_truoc_at', x.sx_truoc_at,
    'can_sx_truoc', x.duyet <> 'PHAT_HANH' and x.status = 'DANG_CHAY' and public.can_do('lsx.duyet') and public.lsx_is_tpkh(x.plant)
                    and ((x.created_by is distinct from auth.uid() and x.submitted_by is distinct from auth.uid()) or public.qtv_duyet()),
    'co_l', x.kind = 'M' and exists (select 1 from public.lsx_plan z where z.origin_code = x.code and z.kind = 'L' and z.status <> 'HUY'));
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
    'lines', coalesce((select jsonb_agg(e || jsonb_build_object('po_no', o.po_no, 'sl', public.lsx_line_sl((e ->> 'line_id')::bigint, x.code))) from jsonb_array_elements(r -> 'hm') e cross join public.po o where o.id = x.po_id), '[]'::jsonb),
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

CREATE OR REPLACE FUNCTION public.lsx_po_chon(p_plant text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.lsx_need('lsx.tao');
  if not public.nm_ok(p_plant) then raise exception 'Bạn không lập được LSX của nhà máy %', p_plant; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'po_no', o.po_no, 'po_date', o.po_date, 'plant', o.plant,
      'project', o.project, 'chi_phap_nhan', o.chi_phap_nhan, 'customer', c.name,
      'lines', (select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name, 'code', l.code, 'qty', l.qty, 'unit', l.unit, 'due', l.due, 'sl', public.lsx_line_sl(l.id),
          'allocated', coalesce((select sum(k.qty) from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code
                                   where k.line_id = l.id and z.status <> 'HUY' and z.kind <> 'F'), 0)) order by l.seq)
          from public.po_line l where l.po_id = o.id)) order by o.po_date desc, o.id desc)
    from public.po o join public.customer c on c.id = o.customer_id
   where o.status_manual is distinct from 'HUY' and o.stage_manual is distinct from 'HOAN_THANH'
     and case when o.chi_phap_nhan then p_plant <> o.plant and p_plant in ('THCK', 'NMK') else public.nm_ok(o.plant) end), '[]'::jsonb);
end $function$;

revoke all on function public.lsx_vuot(text), public.lsx_line_sl(bigint, text), public.lsx_vuot_chan(text), public.lsx_vuot_ghi(text, jsonb),
  public.lsx_vuot_phat_hanh(), public.lsx_sl_chup(text), public.lsx_sl_khoi_phuc(text) from public, anon, authenticated;

insert into public.app_migrations (version, name) values ('0042', 'lsx_vuot_sl') on conflict (version) do nothing;
notify pgrst, 'reload schema';
