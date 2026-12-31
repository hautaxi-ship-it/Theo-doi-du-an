-- =====================================================================
-- 0058 · Cây khách hàng (kh_tree) nhanh hơn
--  Trước: gọi po_row (dựng cả hồ sơ PO) cho từng PO rồi quét lại danh sách ở từng nút (~3–4 giây với 43 PO).
--  Nay: một truy vấn gộp; mỗi PO chỉ lấy khách, giá trị, cờ trễ; số của nút cộng một lần qua bảng nút cha - nút con.
--  Cờ trễ giữ đúng nghĩa cũ (po_row.delay = 'TRE'): PO không bị tạm dừng tay và có đợt giao quá hạn chưa giao đủ.
-- =====================================================================
do $mig$
declare v text := '0058'; nm text := 'kh_tree_nhanh'; old record; ck text;
  b text := $m0058$
create index if not exists po_customer_idx on public.po (customer_id);
create index if not exists po_delivery_po_idx on public.po_delivery (po_id);
create index if not exists po_delivery_line_dl_idx on public.po_delivery_line (delivery_id);
create index if not exists bb_note_line_line_idx on public.bb_note_line (po_line_id);
create index if not exists customer_node_parent_idx on public.customer_node (parent_id);

create or replace function public.kh_tree() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare g boolean; ds text[]; td date := public.v8_today();
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  ds := public.nm_duoc();
  return (
    with recursive p as (
      select x.id, x.customer_id, x.status_manual, x.value_usd, x.value_vnd
        from public.po x where x.status_manual is distinct from 'HUY' and x.plant = any(ds)
    ), gia as (  -- giá trị: theo PO, không nhập thì cộng theo hạng mục
      select l.po_id, sum(l.qty * l.price_usd) as usd, sum(l.qty * l.price_vnd) as vnd
        from public.po_line l join p on p.id = l.po_id group by l.po_id
    ), giao as (
      select l.po_line_id, n.delivery_id, sum(l.qty) as q
        from public.bb_note_line l join public.bb_note n on n.id = l.note_id
       where n.status = 'DA_DUYET' group by l.po_line_id, n.delivery_id
    ), tre as (
      select distinct d.po_id
        from public.po_delivery d
        join p on p.id = d.po_id and p.status_manual is null
        join public.po_delivery_line dl on dl.delivery_id = d.id
        left join giao on giao.po_line_id = dl.line_id and giao.delivery_id = d.id
       where d.due < td and dl.qty > coalesce(giao.q, 0)
    ), m as (
      select p.customer_id as cus, k.node_id as node, (t.po_id is not null) as tre,
             case when g then coalesce(p.value_usd, gia.usd) end as usd,
             case when g then coalesce(p.value_vnd, gia.vnd) end as vnd
        from p join public.customer k on k.id = p.customer_id
        left join gia on gia.po_id = p.id
        left join tre t on t.po_id = p.id
    ), cay as (  -- (nút gốc, nút thuộc nhánh)
      select n.id as goc, n.id as nut from public.customer_node n
      union
      select c.goc, n.id from cay c join public.customer_node n on n.parent_id = c.nut
    ), theo_nut as (  -- tính sẵn theo nút chứa khách
      select m.node, count(*) as n, count(*) filter (where m.tre) as late, sum(m.usd) as usd, sum(m.vnd) as vnd from m group by m.node
    ), tong as (
      select c.goc, coalesce(sum(t.n), 0) as n, coalesce(sum(t.late), 0) as late, sum(t.usd) as usd, sum(t.vnd) as vnd
        from cay c left join theo_nut t on t.node = c.nut group by c.goc
    ), theo_khach as (
      select m.cus, count(*) as n from m group by m.cus
    )
    select jsonb_build_object('can_gia', g,
      'nodes', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'parent_id', n.parent_id, 'name', n.name, 'tag', n.tag, 'sort', n.sort,
                   'n_po', a.n, 'n_late', a.late, 'usd', a.usd, 'vnd', a.vnd) order by n.sort, n.id)
                 from public.customer_node n join tong a on a.goc = n.id), '[]'::jsonb),
      'customers', coalesce((select jsonb_agg(to_jsonb(k) || jsonb_build_object('attrs', public.kh_attrs(k.node_id),
                   'n_po', coalesce(t.n, 0)) order by k.name)
                 from public.customer k left join theo_khach t on t.cus = k.id), '[]'::jsonb)));
end $$;
  $m0058$;
begin
  if exists (select 1 from public.app_migrations where version = v) then raise notice '% đã chạy, chạy lại phần định nghĩa', v; end if;
  execute b;
  insert into public.app_migrations (version, name) values (v, nm) on conflict do nothing;
end
$mig$;
notify pgrst, 'reload schema';
