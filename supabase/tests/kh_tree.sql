-- Kiểm thử 0058: kh_tree cho cùng kết quả với cách tính theo po_row; đo thời gian với nhiều PO. Mọi thay đổi đều rollback.
begin;
do $$
declare u record; k bigint; po_ bigint; ln bigint; dv bigint; t0 timestamptz; ms numeric; a jsonb; b jsonb; n_user int := 0;
begin
  -- thêm một PO trễ (đợt giao quá hạn chưa giao) để so được cả cờ trễ
  select id into k from customer where not is_node order by id limit 1;
  insert into po (customer_id, po_no, po_date, plant, value_usd) values (k, 'TEST-KHTREE', current_date - 60, 'THCK', 100) returning id into po_;
  insert into po_line (po_id, seq, name, qty, unit, due) values (po_, 1, 'Thử', 10, 'cái', current_date - 10) returning id into ln;
  insert into po_delivery (po_id, no, due) values (po_, 1, current_date - 10) returning id into dv;
  insert into po_delivery_line (delivery_id, line_id, qty) values (dv, ln, 10);

  -- một tài khoản thường chỉ xem THCK, không có quyền giá
  update profiles set perms = jsonb_build_object('r', jsonb_build_array('po.x')), xem_nm = array['THCK'], locked = false, must_change_pw = false
   where id = (select id from profiles where role <> 'admin' order by id limit 1);

  -- ĐẠT 1: trùng cách tính cũ với từng tài khoản đang dùng được có quyền po.x
  for u in select id from profiles where not locked and not must_change_pw loop
    perform set_config('request.jwt.claims', json_build_object('sub', u.id, 'role', 'authenticated')::text, true);
    if not can_do('po.x') then continue; end if;
    n_user := n_user + 1;
    with r as (select po_row(p, can_do('po.gia')) as j from po p where p.status_manual is distinct from 'HUY' and nm_ok(p.plant)),
    m as (select (j ->> 'node_id')::bigint as node, (j ->> 'value_usd')::numeric as usd, (j ->> 'value_vnd')::numeric as vnd, j ->> 'delay' as delay from r)
    select jsonb_agg(jsonb_build_array(n.id, x.n, x.late, x.usd, x.vnd) order by n.id) into a
      from customer_node n cross join lateral (
        select count(*) as n, count(*) filter (where m.delay = 'TRE') as late, sum(m.usd) as usd, sum(m.vnd) as vnd
          from m where m.node in (select kh_sub(n.id))) x;
    select jsonb_agg(jsonb_build_array(x -> 'id', x -> 'n_po', x -> 'n_late', x -> 'usd', x -> 'vnd') order by (x ->> 'id')::bigint) into b
      from jsonb_array_elements(kh_tree() -> 'nodes') x;
    if a is distinct from b then raise exception 'HỎNG 1: số theo nút khác nhau (user %): % / %', u.id, a, b; end if;
    if not exists (select 1 from jsonb_array_elements(b) x where (x ->> 2)::int > 0)
       and exists (select 1 from profiles p where p.id = u.id and p.role = 'admin') then raise exception 'HỎNG 1: không thấy PO trễ thử'; end if;
  end loop;
  if n_user = 0 then raise exception 'HỎNG 1: không có tài khoản nào để thử'; end if;
  raise notice 'ĐẠT 1: số PO, PO trễ, giá trị theo nút trùng cách cũ (% tài khoản)', n_user;

  -- ĐẠT 2: thêm 2.000 PO, mỗi PO 3 hạng mục và 1 đợt giao; phải dưới 1 giây
  perform set_config('request.jwt.claims', json_build_object('sub', (select id from profiles where role = 'admin' and not locked limit 1), 'role', 'authenticated')::text, true);
  insert into po (customer_id, po_no, po_date, plant)
    select c.id, 'TEST-KHTREE-' || g, current_date - 30, (array['THCK','NMK','TBCD'])[1 + g % 3]
      from generate_series(1, 2000) g join (select id, row_number() over (order by id) - 1 as r, count(*) over () as n from customer where not is_node) c on c.r = g % c.n;
  insert into po_line (po_id, seq, name, qty, unit, due)
    select p.id, s, 'Thử', 10, 'cái', current_date - 20 + (p.id % 40)::int from po p cross join generate_series(1, 3) s where p.po_no like 'TEST-KHTREE-%';
  insert into po_delivery (po_id, no, due) select p.id, 1, current_date - 20 + (p.id % 40)::int from po p where p.po_no like 'TEST-KHTREE-%';
  insert into po_delivery_line (delivery_id, line_id, qty)
    select d.id, l.id, l.qty from po_delivery d join po_line l on l.po_id = d.po_id join po p on p.id = d.po_id where p.po_no like 'TEST-KHTREE-%';
  t0 := clock_timestamp();
  b := kh_tree();
  ms := round(extract(epoch from clock_timestamp() - t0) * 1000);
  if ms > 1000 then raise exception 'HỎNG 2: kh_tree mất % ms', ms; end if;
  raise notice 'ĐẠT 2: kh_tree với % PO: % ms', (select count(*) from po), ms;
end $$;
rollback;
