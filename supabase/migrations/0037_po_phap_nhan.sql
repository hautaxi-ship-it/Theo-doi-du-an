-- =====================================================================
-- 0037 · PO "NM đầu mối chỉ đứng pháp nhân, không sản xuất"; sửa cách đếm "PO có tham gia" (quy tắc mục 10.18, 11.2)
-- =====================================================================
do $mig$
declare v text := '0037'; nm text := 'po_chi_dung_phap_nhan'; old record; ck text;
  b text := $m0037$
alter table public.po add column if not exists chi_phap_nhan boolean not null default false;
comment on column public.po.chi_phap_nhan is '0037: nhà máy đầu mối chỉ đứng pháp nhân, không sản xuất';

create or replace function public.po_row(p public.po, p_gia boolean) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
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
          from public.lsx_plan z where z.po_id = p.id and z.status <> 'HUY'),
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
    'lsx_n', jsonb_build_object('n', x.n, 'l', x.l, 'm', x.m, 'f', x.f),
    'n_risk_open', (select count(*) from public.po_risk r where r.po_id = p.id and r.status <> 'XONG'))
    from l, u, s, x, a, c
$$;
create or replace function public.po_write(p jsonb, p_gia boolean) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id bigint := (p ->> 'id')::bigint; old public.po; cus bigint := (p ->> 'customer_id')::bigint;
  v_no text := public.v8_trim(p ->> 'po_no'); d date; pl text := upper(public.v8_trim(p ->> 'plant'));
  e jsonb; el jsonb; i int := 0; lid bigint; ids bigint[] := '{}'; keep bigint[] := '{}'; bid bigint; bkeep bigint[] := '{}';
  q numeric; due_ date; pu numeric; pv numeric; vu numeric; vv numeric; ol public.po_line; has_lsx boolean;
  chg text[] := '{}'; mch text[] := '{}'; due_old text; due_new text; batches jsonb; bno int;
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
  return v_id;
end $$;
create or replace function public.po_import(p_rows jsonb, p_dry boolean default true, p_skip boolean default false) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare g boolean; e jsonb; errs jsonb := '{}'::jsonb; good jsonb := '[]'::jsonb; h jsonb; rn text; msg text;
  cus bigint; q numeric; bq numeric; due_ date; pod date; grp record; ln record; lines jsonb; batches jsonb; idx int;
  n_po int := 0; n_row int := 0; v_id bigint; bad_lines text[]; kd text; kh_ text; su uuid; pu_ uuid; nhan date; han date; pn text;
begin
  perform public.dh_need('po.t');
  if not public.can_do('po.xl') then raise exception 'Bạn chưa được cấp quyền “Đơn hàng · Nhập / xuất Excel”.'; end if;
  g := public.can_do('po.gia');
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'File không có dòng dữ liệu'; end if;
  if jsonb_array_length(p_rows) > 2000 then raise exception 'Mỗi lần nhập tối đa 2.000 dòng'; end if;

  -- Bước 1: kiểm từng dòng
  for e in select x from jsonb_array_elements(p_rows) x loop
    rn := e ->> 'r';
    begin
      if public.v8_trim(e ->> 'po_no') = '' then raise exception 'Thiếu số PO'; end if;
      if public.v8_trim(e ->> 'customer_code') = '' then raise exception 'Thiếu mã khách hàng'; end if;
      select id into cus from public.customer where upper(btrim(code)) = upper(public.v8_trim(e ->> 'customer_code')) and active;
      if not found then raise exception 'Khách hàng “%” không có trong danh mục', e ->> 'customer_code'; end if;
      pod := public.dh_date(e ->> 'po_date', 'Ngày đặt hàng');
      if pod is null then raise exception 'Thiếu ngày đặt hàng'; end if;
      nhan := public.dh_date(e ->> 'received_date', 'Ngày nhận PO');
      han := public.dh_date(e ->> 'contract_due', 'Hạn giao theo hợp đồng');
      -- NV kinh doanh: MSNV có trong Nhân sự thì gắn tài khoản, chữ thì ghi tên
      kd := public.v8_trim(e ->> 'sales'); su := null;
      if kd <> '' then
        select id into su from public.profiles where public.msnv_of(email) = kd;
        if su is null and kd ~ '^[0-9]+$' then raise exception 'NV kinh doanh: không có MSNV “%” trong Nhân sự', kd; end if;
        if su is null and length(kd) > 100 then raise exception 'Tên NV kinh doanh tối đa 100 ký tự'; end if;
      end if;
      kh_ := public.v8_trim(e ->> 'planner'); pu_ := null;
      if kh_ <> '' then
        select id into pu_ from public.profiles where public.msnv_of(email) = kh_ and (perms ->> 'cv' = 'khdh' or id = auth.uid());
        if pu_ is null then raise exception 'CV kế hoạch: MSNV “%” không có chức danh “CV kế hoạch quản trị đơn hàng”', kh_; end if;
      end if;
      if length(public.v8_trim(e ->> 'directive')) > 1000 then raise exception 'Chỉ đạo tối đa 1.000 ký tự'; end if;
      pn := lower(public.v8_trim(e ->> 'legal_only'));
      if pn not in ('', 'x', 'có', 'co', '1', 'true', 'không', 'khong', '0', 'false') then raise exception 'Cột “chỉ đứng pháp nhân”: ghi x hoặc để trống'; end if;
      if upper(public.v8_trim(e ->> 'plant')) not in ('THCK', 'NMK', 'TBCD') then raise exception 'Nhà máy đầu mối phải là THCK, NMK hoặc TBCD'; end if;
      if public.v8_trim(e ->> 'line_no') !~ '^\d{1,4}$' then raise exception 'STT hạng mục phải là số nguyên'; end if;
      if public.v8_trim(e ->> 'name') = '' then raise exception 'Thiếu tên hạng mục'; end if;
      q := public.dh_num(e ->> 'qty', 'Số lượng');
      if q is null or q <= 0 then raise exception 'Số lượng phải lớn hơn 0'; end if;
      if public.v8_trim(e ->> 'unit') = '' then raise exception 'Thiếu ĐVT'; end if;
      perform public.dh_num(e ->> 'price_usd', 'Đơn giá USD'), public.dh_num(e ->> 'price_vnd', 'Đơn giá VNĐ');
      due_ := public.dh_date(e ->> 'due', 'Hạn giao');
      if due_ is null then raise exception 'Thiếu hạn giao'; end if;
      perform public.dh_num(e ->> 'batch_qty', 'Số lượng đợt');
      if public.v8_trim(e ->> 'batch_no') <> '' and public.v8_trim(e ->> 'batch_no') !~ '^\d{1,3}$' then raise exception 'Đợt giao phải là số nguyên'; end if;
      if exists (select 1 from public.po x where x.customer_id = cus and lower(btrim(x.po_no)) = lower(public.v8_trim(e ->> 'po_no'))) then
        raise exception 'Số PO “%” đã có của khách hàng này', e ->> 'po_no';
      end if;
      good := good || (e || jsonb_build_object('cus', cus, 'po_key', lower(public.v8_trim(e ->> 'po_no')), 'po_date', pod::text, 'due', due_::text, 'received_date', coalesce(nhan::text, ''), 'contract_due', coalesce(han::text, ''),
                        'chi_phap_nhan', pn in ('x', 'có', 'co', '1', 'true'),
                        'sales_user', coalesce(su::text, ''), 'sales_name', case when su is null then kd else '' end, 'planner_user', coalesce(pu_::text, ''),
                        'plant', upper(public.v8_trim(e ->> 'plant')), 'line_no', (e ->> 'line_no')::int));
    exception when raise_exception then errs := errs || jsonb_build_object(rn, sqlerrm);
    end;
  end loop;

  -- Bước 2: kiểm chéo giữa các dòng của cùng PO / hạng mục
  for grp in select x ->> 'cus' as cus, x ->> 'po_key' as k, jsonb_agg(x order by (x ->> 'r')::int) as rows from jsonb_array_elements(good) x group by 1, 2 loop
    h := grp.rows -> 0;
    for e in select x from jsonb_array_elements(grp.rows) x loop
      if (e ->> 'po_date', e ->> 'plant', public.v8_trim(e ->> 'project'), e ->> 'received_date', e ->> 'contract_due', e ->> 'sales_user', e ->> 'sales_name', e ->> 'planner_user', public.v8_trim(e ->> 'directive'), e ->> 'chi_phap_nhan')
         is distinct from (h ->> 'po_date', h ->> 'plant', public.v8_trim(h ->> 'project'), h ->> 'received_date', h ->> 'contract_due', h ->> 'sales_user', h ->> 'sales_name', h ->> 'planner_user', public.v8_trim(h ->> 'directive'), h ->> 'chi_phap_nhan') then
        errs := errs || jsonb_build_object(e ->> 'r', 'Ngày / nhà máy / dự án / người phụ trách / chỉ đạo khác dòng ' || (h ->> 'r') || ' của cùng PO');
      end if;
    end loop;
    for ln in select x ->> 'line_no' as no, count(*) as n, jsonb_agg(x order by (x ->> 'r')::int) as rows from jsonb_array_elements(grp.rows) x
               where not errs ? (x ->> 'r') group by 1 loop
      h := ln.rows -> 0; msg := null;
      if (select count(distinct (public.v8_trim(x ->> 'name'), (x ->> 'qty')::numeric, public.v8_trim(x ->> 'unit'), x ->> 'price_usd', x ->> 'price_vnd'))
            from jsonb_array_elements(ln.rows) x) > 1 then
        msg := 'Cùng STT hạng mục nhưng tên / số lượng / ĐVT / đơn giá khác nhau';
      elsif ln.n > 1 and exists (select 1 from jsonb_array_elements(ln.rows) x where coalesce(public.dh_num(x ->> 'batch_qty', 'SL đợt'), 0) <= 0) then
        msg := 'Hạng mục chia nhiều đợt phải ghi số lượng từng đợt';
      elsif (ln.n > 1 or coalesce(h ->> 'batch_qty', '') <> '')
            and (select sum(public.dh_num(x ->> 'batch_qty', 'SL đợt')) from jsonb_array_elements(ln.rows) x) is distinct from (h ->> 'qty')::numeric then
        msg := 'Tổng số lượng các đợt khác số lượng hạng mục';
      end if;
      if msg is not null then
        for e in select x from jsonb_array_elements(ln.rows) x loop errs := errs || jsonb_build_object(e ->> 'r', msg); end loop;
      end if;
    end loop;
  end loop;
  select coalesce(jsonb_agg(x), '[]'::jsonb) into good from jsonb_array_elements(good) x where not errs ? (x ->> 'r');

  if not p_dry and (errs = '{}'::jsonb or p_skip) then
    for grp in select x ->> 'cus' as cus, x ->> 'po_key' as k, jsonb_agg(x order by (x ->> 'line_no')::int, (x ->> 'r')::int) as rows
                 from jsonb_array_elements(good) x group by 1, 2 loop
      h := grp.rows -> 0;
      select jsonb_agg(l.j order by l.no), array_agg(l.no::text order by l.no) into lines, bad_lines from (
        select distinct on ((x ->> 'line_no')::int) (x ->> 'line_no')::int as no,
               jsonb_build_object('name', x ->> 'name', 'code', x ->> 'code', 'qty', x ->> 'qty', 'unit', x ->> 'unit',
                                  'price_usd', x ->> 'price_usd', 'price_vnd', x ->> 'price_vnd', 'due', x ->> 'due') as j
          from jsonb_array_elements(grp.rows) x order by (x ->> 'line_no')::int, x ->> 'due') l;
      select jsonb_agg(jsonb_build_object('due', b.due, 'lines', b.lines) order by b.due, b.bkey) into batches from (
        select coalesce(nullif(x ->> 'batch_no', ''), x ->> 'due') as bkey, min(x ->> 'due') as due,
               jsonb_agg(jsonb_build_object('idx', array_position(bad_lines, x ->> 'line_no') - 1, 'qty', coalesce(nullif(x ->> 'batch_qty', ''), x ->> 'qty'))) as lines
          from jsonb_array_elements(grp.rows) x group by 1) b;
      v_id := public.po_write(jsonb_build_object('customer_id', grp.cus::bigint, 'po_no', h ->> 'po_no', 'po_date', h ->> 'po_date', 'plant', h ->> 'plant',
                'project', h ->> 'project', 'lines', lines, 'batches', batches,
                'received_date', h ->> 'received_date', 'contract_due', h ->> 'contract_due', 'sales_user', h ->> 'sales_user',
                'sales_name', h ->> 'sales_name', 'planner_user', h ->> 'planner_user', 'directive', h ->> 'directive', 'chi_phap_nhan', (h ->> 'chi_phap_nhan')::boolean), g);
      perform public.dh_log_add('po', v_id, 'Nhập từ Excel', 'Dòng ' || (select string_agg(x ->> 'r', ', ' order by (x ->> 'r')::int) from jsonb_array_elements(grp.rows) x));
      n_po := n_po + 1; n_row := n_row + jsonb_array_length(grp.rows);
    end loop;
  end if;
  return jsonb_build_object('total', jsonb_array_length(p_rows), 'ok', jsonb_array_length(good), 'errors', errs,
                            'saved_rows', n_row, 'saved_po', n_po, 'can_gia', g);
end $$;
create or replace function public.dh_tong_quan(p jsonb default '{}') returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare g boolean; nm text[]; td date := public.v8_today(); ky text; tu date; den date; moc date; ptu date; pden date; pmoc date;
        lui interval; loai_ text; rows_ jsonb; cur_ jsonb; prev_ jsonb; months_ jsonb;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  nm := public.nm_duoc();
  ky := coalesce(nullif(p ->> 'ky', ''), 'thang');
  if ky not in ('thang', 'quy', 'nam', 'tuy') then raise exception 'Kỳ không hợp lệ'; end if;
  loai_ := coalesce(p ->> 'loai', '');
  if ky = 'tuy' then
    tu := public.dh_date(p ->> 'tu', 'Từ ngày'); den := public.dh_date(p ->> 'den', 'Đến ngày');
    if tu is null or den is null then raise exception 'Chưa chọn khoảng ngày'; end if;
    if den < tu then raise exception 'Đến ngày phải sau từ ngày'; end if;
    moc := least(den, td);
    pden := tu - 1; ptu := tu - (den - tu + 1); pmoc := pden;
  else
    lui := case ky when 'thang' then interval '1 month' when 'quy' then interval '3 months' else interval '1 year' end;
    tu := date_trunc(case ky when 'thang' then 'month' when 'quy' then 'quarter' else 'year' end, td)::date;
    den := (tu + lui)::date - 1;
    moc := td;
    -- kỳ trước: cùng khoảng đã trôi qua (đến cùng ngày của kỳ trước)
    ptu := (tu - lui)::date; pden := least((td - lui)::date, tu - 1); pmoc := pden;
  end if;

  -- mỗi PO (không tính hủy) một dòng, kèm nhà máy tham gia
  rows_ := coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'plant', x.plant, 'pn', x.chi_phap_nhan, 'nhan', coalesce(x.received_date, x.po_date),
        'usd', (r.j ->> 'value_usd')::numeric, 'vnd', (r.j ->> 'value_vnd')::numeric, 'nguy', r.j ->> 'delay' = 'NGUY_CO',
        'dung', x.status_manual is not null,
        'dong_tay', case when x.stage_manual = 'HOAN_THANH' then (x.stage_at at time zone 'Asia/Ho_Chi_Minh')::date end,
        'loai', case when (r.j -> 'attrs' ->> 'thaco')::boolean then 'THACO' else 'NGOAI' end,
        'co', (select coalesce(jsonb_agg(distinct sp.plant), '[]'::jsonb) from public.lsx_plan y join public.items i on i.lsx = y.code
                 cross join lateral jsonb_array_elements_text(case when jsonb_typeof(i.steps) = 'array' then i.steps else '[]'::jsonb end) t(stage)
                 cross join lateral public.stage_plant(t.stage) sp
                where y.po_id = x.id and y.status <> 'HUY' and i.cancel_at is null and sp.plant in ('THCK', 'NMK', 'TBCD'))))
      from public.po x cross join lateral (select public.po_row(x, g) as j) r
     where x.status_manual is distinct from 'HUY'), '[]'::jsonb);

  with r as (
    select * from jsonb_to_recordset(rows_) as z(id bigint, plant text, nhan date, usd numeric, vnd numeric, nguy boolean, dung boolean, dong_tay date, loai text, co jsonb, pn boolean)
  ), dot as (
    select r.id, r.plant, r.loai, (b ->> 'done_date')::date as xong, (b ->> 'on_time')::boolean as dung_han
      from r cross join lateral jsonb_array_elements(public.po_batches(r.id)) b
  ), k as (
    select 'cur' as k, moc as moc, tu as a, moc as b union all select 'prev', pmoc, ptu, pden
  ), t as (  -- trạng thái từng PO tại ngày mốc
    select k.k, k.moc, r.*, q.con, q.tre,
           (q.mo and (r.dong_tay is null or r.dong_tay > k.moc)) as mo
      from k cross join r cross join lateral (
        select coalesce(sum(greatest(l.qty - coalesce(d.q, 0), 0)), 0) as con,
               count(l.id) = 0 or bool_or(coalesce(d.q, 0) < l.qty) as mo,
               exists (select 1 from public.po_delivery dv join public.po_delivery_line dl on dl.delivery_id = dv.id
                        where dv.po_id = r.id and dv.due < k.moc
                          and dl.qty > coalesce((select sum(bl.qty) from public.bb_note_line bl join public.bb_note n on n.id = bl.note_id
                                   where n.delivery_id = dv.id and bl.po_line_id = dl.line_id and n.status = 'DA_DUYET' and n.deliver_date <= k.moc), 0)) as tre
          from public.po_line l left join lateral (
                 select sum(bl.qty) as q from public.bb_note_line bl join public.bb_note n on n.id = bl.note_id
                  where bl.po_line_id = l.id and n.status = 'DA_DUYET' and n.deliver_date <= k.moc) d on true
         where l.po_id = r.id) q
     where r.nhan <= k.moc and (loai_ = '' or r.loai = loai_)
  ), pv as (  -- phạm vi: từng nhà máy được xem, và Toàn khối khi được xem đủ 3
    select x as pv, array[x] as ds from unnest(nm) x
    union all select 'TONG', nm where cardinality(nm) = 3
  ), m as (
    select k.k, pv.pv, jsonb_build_object(
      'open', a.open, 'usd', case when g then a.usd end, 'vnd', case when g then a.vnd end, 'remain', a.remain, 'late', a.late,
      'risk', case when k.moc = td then a.risk end,
      'join', case when pv.pv <> 'TONG' then (select count(*) from t where t.k = k.k and t.mo and ((t.plant = pv.pv and not t.pn) or t.co ? pv.pv)) end,
      'dh_done', (select count(*) from dot where dot.plant = any(pv.ds) and (loai_ = '' or dot.loai = loai_) and dot.xong between k.a and k.b),
      'dh_ok', (select count(*) from dot where dot.plant = any(pv.ds) and (loai_ = '' or dot.loai = loai_) and dot.xong between k.a and k.b and dot.dung_han),
      'bb', (select count(*) from public.bb_note n join r on r.id = n.po_id
              where r.plant = any(pv.ds) and (loai_ = '' or r.loai = loai_) and n.kind = 'KHACH'
                and (n.created_at at time zone 'Asia/Ho_Chi_Minh')::date <= k.moc
                and (n.status in ('CHO_KT', 'CHO_DUYET') or (n.status = 'DA_DUYET' and (n.approved_at at time zone 'Asia/Ho_Chi_Minh')::date > k.moc))),
      'rr', (select count(*) from public.po_risk rk join r on r.id = rk.po_id
              where r.plant = any(pv.ds) and (loai_ = '' or r.loai = loai_) and (rk.created_at at time zone 'Asia/Ho_Chi_Minh')::date <= k.moc
                and (rk.status <> 'XONG' or (rk.updated_at at time zone 'Asia/Ho_Chi_Minh')::date > k.moc))) as j
      from k cross join pv cross join lateral (
        select count(*) as open, coalesce(sum(t.usd), 0) as usd, coalesce(sum(t.vnd), 0) as vnd, coalesce(sum(t.con), 0) as remain,
               count(*) filter (where t.tre and not t.dung) as late, count(*) filter (where t.nguy and not t.tre) as risk
          from t where t.k = k.k and t.mo and t.plant = any(pv.ds)) a
  )
  select (select coalesce(jsonb_object_agg(m.pv, m.j), '{}') from m where m.k = 'cur'),
         (select coalesce(jsonb_object_agg(m.pv, m.j), '{}') from m where m.k = 'prev'),
         -- 12 tháng đến tháng của ngày mốc: PO nhận và đợt giao đủ, theo nhà máy × loại khách
         (select coalesce(jsonb_agg(jsonb_build_object('ym', z.ym, 'plant', z.plant, 'loai', z.loai, 'n', z.n,
                    'usd', case when g then z.usd end, 'vnd', case when g then z.vnd end, 'done', z.done, 'ok', z.ok) order by z.ym, z.plant, z.loai), '[]')
            from (select u.ym, u.plant, u.loai, sum(u.n)::int as n, sum(u.usd) as usd, sum(u.vnd) as vnd, sum(u.done)::int as done, sum(u.ok)::int as ok
                    from (select to_char(r.nhan, 'YYYY-MM') as ym, r.plant, r.loai, 1 as n, coalesce(r.usd, 0) as usd, coalesce(r.vnd, 0) as vnd, 0 as done, 0 as ok
                            from r where r.plant = any(nm) and r.nhan > (date_trunc('month', moc) - interval '11 months')::date - 1 and r.nhan <= moc
                          union all
                          select to_char(dot.xong, 'YYYY-MM'), dot.plant, dot.loai, 0, 0, 0, 1, dot.dung_han::int
                            from dot where dot.plant = any(nm) and dot.xong >= (date_trunc('month', moc) - interval '11 months')::date and dot.xong <= moc) u
                   group by u.ym, u.plant, u.loai) z)
    into cur_, prev_, months_;

  return jsonb_build_object('can_gia', g, 'allowed', to_jsonb(nm), 'today', td, 'tu', tu, 'den', den, 'moc', moc,
    'ptu', ptu, 'pden', pden, 'pmoc', pmoc, 'cur', cur_, 'prev', prev_, 'months', months_);
end $$;

notify pgrst, 'reload schema';
$m0037$;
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
