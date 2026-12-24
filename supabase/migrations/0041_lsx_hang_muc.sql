-- =====================================================================
-- 0041_lsx_hang_muc.sql · LSX nhiều hạng mục của một PO (docs/quy-tac-nghiep-vu.md mục 12.10)
--  1. Mỗi hạng mục của LSX có SL phân bổ, hạn hoàn thành, BOM (items.po_line_id), lịch công đoạn riêng
--  2. SL LSX = SL hạng mục duy nhất (nhiều hạng mục: để trống); hạn LSX = hạn sớm nhất của các hạng mục
--  3. Chi tiết cần làm = SL hạng mục × định mức; % theo giờ công chuẩn; cảnh báo trễ theo hạng mục
--  4. Đợt sản xuất ghi SL theo hạng mục; Gantt LSX → hạng mục → công đoạn
-- Chạy lại được nhiều lần. Không sửa file 0000–0040. Không đổi cách quét tiến độ.
-- =====================================================================
do $m$
begin
if not exists (select 1 from public.app_migrations where version = '0040') then raise exception 'Chạy 0040 trước'; end if;
end $m$;

-- 1. Bảng -------------------------------------------------------------------------------------------------------------
alter table public.lsx_po_line add column if not exists due date;
alter table public.items add column if not exists po_line_id bigint references public.po_line(id) on delete set null;
create index if not exists items_po_line_idx on public.items (lsx, po_line_id) where po_line_id is not null;
alter table public.lsx_lich add column if not exists line_id bigint not null default 0;   -- 0 = LSX không có hạng mục PO
do $$ begin
  if (select count(*) from pg_index i join pg_attribute a on a.attrelid = i.indrelid and a.attnum = any(i.indkey)
       where i.indrelid = 'public.lsx_lich'::regclass and i.indisprimary) < 3 then
    alter table public.lsx_lich drop constraint lsx_lich_pkey;
    alter table public.lsx_lich add primary key (lsx_code, line_id, stage);
  end if;
end $$;
alter table public.lsx_dot alter column qty drop not null;                                 -- nhiều hạng mục: không cộng SL
create table if not exists public.lsx_dot_line (
  lsx_code text not null,
  no       int not null,
  line_id  bigint not null references public.po_line(id) on delete cascade,
  qty      numeric not null check (qty > 0),
  primary key (lsx_code, no, line_id),
  foreign key (lsx_code, no) references public.lsx_dot (lsx_code, no) on update cascade on delete cascade
);
alter table public.lsx_dot_line enable row level security;
revoke all on public.lsx_dot_line from anon, authenticated;

alter table public.lsx_po_line enable trigger user;

-- 2. Hạn của dòng mặc định là hạn giao PO ------------------------------------------------------------------------------
create or replace function public.lsx_po_line_due() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.due is null then select l.due into new.due from public.po_line l where l.id = new.line_id; end if;
  return new;
end $$;
drop trigger if exists aa_lsx_po_line_due on public.lsx_po_line;
create trigger aa_lsx_po_line_due before insert or update on public.lsx_po_line for each row execute function public.lsx_po_line_due();

-- 3. Chi tiết (BOM) của hạng mục: SL cần = SL hạng mục × định mức; "Mục" không trùng giữa các hạng mục (nhãn QR ghi đúng Mục)
create or replace function public.lsx_item_hm() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare q numeric; n int;
begin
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
end $$;
drop trigger if exists aa_lsx_item_hm on public.items;
create trigger aa_lsx_item_hm before insert or update of po_line_id, item_no, lsx on public.items for each row execute function public.lsx_item_hm();

-- SL hạng mục đổi: tính lại chi tiết cần làm (không cho thấp hơn số đã làm)
create or replace function public.lsx_hm_bom(p_code text, p_line bigint, p_qty numeric) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare r record;
begin
  select i.item_no, i.part_code into r from public.items i
   where i.lsx = p_code and i.po_line_id = p_line and i.cancel_at is null and i.qty_per_product > 0
     and exists (select 1 from public.item_stage_summary s where s.item_id = i.id and s.qty > p_qty * i.qty_per_product) limit 1;
  if found then raise exception 'Không giảm được SL hạng mục: chi tiết Mục % (%) đã làm nhiều hơn số cần mới', r.item_no, r.part_code; end if;
  update public.items set qty_required = p_qty * qty_per_product where lsx = p_code and po_line_id = p_line and qty_per_product > 0;
end $$;

-- 4. Đồng bộ LSX theo hạng mục: chi tiết, lịch, đợt, hạn (sớm nhất), số lượng ------------------------------------------
create or replace function public.lsx_hm_dong_bo(p_code text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare n int; one bigint; sl numeric; han date;
begin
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
end $$;

create or replace function public.lsx_lines_write(p_code text, p_lines jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; e jsonb; l public.po_line; q numeric; poid bigint; pon text; warn jsonb; cu jsonb; r record; han date;
begin
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code) for update;
  if not found then raise exception 'Không tìm thấy LSX %', p_code; end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
  if jsonb_typeof(p_lines) is distinct from 'array' then raise exception 'Tham số hạng mục không hợp lệ'; end if;
  select coalesce(jsonb_object_agg(line_id, jsonb_build_object('qty', qty, 'due', due)), '{}'::jsonb) into cu from public.lsx_po_line where lsx_code = x.code;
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
    insert into public.lsx_po_line (lsx_code, line_id, qty, due) values (x.code, l.id, q, han);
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
  select coalesce(jsonb_agg(format('%s: các LSX L cộng %s, vượt số lượng PO %s', z.name, z.tong, z.qty)), '[]'::jsonb) into warn from (
    select l2.name, l2.qty, sum(k.qty) as tong
      from public.po_line l2 join public.lsx_po_line k on k.line_id = l2.id join public.lsx_plan y on y.code = k.lsx_code
     where y.kind = 'L' and y.status <> 'HUY' and l2.po_id = poid
     group by l2.id, l2.name, l2.qty having sum(k.qty) > l2.qty) z;
  return jsonb_build_object('code', x.code, 'warnings', warn);
end $$;

-- 5. Tiến độ từng hạng mục và % LSX -------------------------------------------------------------------------------------
-- % hạng mục: bình quân % công đoạn theo giờ công chuẩn; công đoạn nào chưa khai giờ chuẩn thì tính theo số chi tiết.
-- % LSX: trọng số = SL hạng mục × giờ chuẩn; có hạng mục chưa tính được giờ thì trọng số theo số chi tiết.
-- LSX nhiều hạng mục còn chi tiết chưa gắn hạng mục: mọi hạng mục lấy % chung của LSX (như trước 0041).
create or replace function public.lsx_hm_tinh(p_code text) returns table(line_id bigint, qty numeric, due date, pct numeric, w numeric, co_bom boolean)
language sql stable security definer set search_path = public, pg_temp as $$
  with k as (select k.line_id, k.qty, k.due from public.lsx_po_line k where k.lsx_code = p_code),
  dong_nhat as (select exists (select 1 from public.items i where i.lsx = p_code and i.cancel_at is null and i.po_line_id is null) and (select count(*) from k) > 0 as chua_gan),
  s as (select i.po_line_id as lid, t.stage, i.qty_required as req,
               least(i.qty_required, coalesce((select max(z.qty) from public.item_stage_summary z where z.item_id = i.id and z.k >= t.k), 0)) as q
          from public.items i cross join lateral public.v8_steps(i.steps) t
         where i.lsx = p_code and i.cancel_at is null and i.qty_required > 0),
  cd as (select s.lid, s.stage, sum(s.q) as q, sum(s.req) as req from s group by 1, 2),
  ds as (select cd.lid, cd.stage from cd
         union select z.line_id, z.stage from public.lsx_lich z where z.lsx_code = p_code and not exists (select 1 from cd where cd.lid = z.line_id)),
  h as (select ds.lid, ds.stage, st.hours_unit from ds
          left join public.stage_std st on st.stage = ds.stage and st.line = (select x.line from public.lsx_plan x where x.code = p_code)),
  gio as (select h.lid, case when bool_and(h.hours_unit is not null) then sum(h.hours_unit) end as gio from h group by h.lid),
  t as (select cd.lid, sum(cd.q) as q, sum(cd.req) as req,
               sum(h.hours_unit * cd.q / nullif(cd.req, 0)) as theo_gio
          from cd join h on h.lid = cd.lid and h.stage = cd.stage group by cd.lid),
  r as (select k.line_id, k.qty, k.due, t.lid is not null as co_bom, coalesce(t.req, 0) as req, g.gio,
               case when t.lid is null then 0
                    else least(case when t.q < t.req then 99 else 100 end,
                               round(100 * case when g.gio > 0 then t.theo_gio / g.gio else t.q / nullif(t.req, 0) end, 1)) end as pct
          from k left join t on t.lid = k.line_id left join gio g on g.lid = k.line_id)
  select r.line_id, r.qty, r.due,
         case when (select chua_gan from dong_nhat) then coalesce((select m.pct from public.lsx_summary m where m.lsx = p_code), 0) else r.pct end,
         case when bool_and(coalesce(r.gio, 0) > 0) over () then r.qty * r.gio else r.req end,
         r.co_bom
    from r
$$;

create or replace function public.lsx_pct(p_code text) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(
    (select case when exists (select 1 from public.items i where i.lsx = p_code and i.cancel_at is null and i.po_line_id is null)
                 then null
                 else least(case when min(h.pct) < 100 then 99 else 100 end, round(coalesce(sum(h.w * h.pct) / nullif(sum(h.w), 0), 0), 1)) end
       from public.lsx_hm_tinh(p_code) h having count(*) > 0),
    (select m.pct from public.lsx_summary m where m.lsx = p_code), 0)
$$;

-- % từng công đoạn của một hạng mục (0 = cả LSX; còn chi tiết chưa gắn hạng mục thì lấy chung)
create or replace function public.lsx_cd_pct_hm(p_code text, p_line bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with s as (
    select t.stage, i.qty_required as req,
           least(i.qty_required, coalesce((select max(z.qty) from public.item_stage_summary z where z.item_id = i.id and z.k >= t.k), 0)) as q
      from public.items i cross join lateral public.v8_steps(i.steps) t
     where i.lsx = p_code and i.cancel_at is null and i.qty_required > 0
       and (p_line = 0 or i.po_line_id = p_line
            or exists (select 1 from public.items u where u.lsx = p_code and u.cancel_at is null and u.po_line_id is null)))
  select coalesce(jsonb_object_agg(a.stage, a.pct), '{}'::jsonb)
    from (select stage, round(100 * sum(q) / nullif(sum(req), 0), 1) as pct from s group by stage) a
$$;

-- PO: tiến độ / số sẵn sàng giao của hạng mục lấy đúng hạng mục trong LSX
create or replace function public.po_line_prod(p_line bigint) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  with k as (
    select x.kind, k.qty, coalesce((select h.pct from public.lsx_hm_tinh(x.code) h where h.line_id = p_line), 0) as pct
      from public.lsx_po_line k join public.lsx_plan x on x.code = k.lsx_code
     where k.line_id = p_line and x.status <> 'HUY' and x.kind <> 'F'),
  u as (select * from k where kind = 'L' or not exists (select 1 from k where kind = 'L'))
  -- coalesce ĐẶT TRONG least: least(100, null) trong PostgreSQL trả 100, hạng mục chưa có LSX sẽ thành 100%
  select least(100, coalesce(round(sum(u.qty * u.pct) / nullif((select l.qty from public.po_line l where l.id = p_line), 0), 1), 0)) from u
$$;

create or replace function public.lsx_hm_ready(p_code text, p_line bigint) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  select case
    when exists (select 1 from public.items u where u.lsx = p_code and u.cancel_at is null and u.po_line_id is null) then public.lsx_ready_ratio(p_code)
    else coalesce((select min(least(1, coalesce((select sum(s.qty) from public.item_stage_summary s
                     where s.item_id = i.id and s.k = jsonb_array_length(i.steps) - 1), 0) / nullif(i.qty_required, 0)))
           from public.items i
          where i.lsx = p_code and i.po_line_id = p_line and i.cancel_at is null and i.qty_required > 0
            and jsonb_typeof(i.steps) = 'array' and jsonb_array_length(i.steps) > 0), 0) end
$$;

create or replace function public.po_line_ready(p_line bigint) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  select greatest(0, least((select qty from public.po_line where id = p_line),
    coalesce((select sum(floor(k.qty * public.lsx_hm_ready(k.lsx_code, p_line))) from public.lsx_po_line k
      join public.lsx_plan z on z.code = k.lsx_code where k.line_id = p_line and z.status <> 'HUY' and z.kind <> 'F'), 0)) - public.bb_noted(p_line))
$$;

-- Trang PO và Lệnh & In QR hiện cùng một % với phân hệ Kế hoạch (vá tại chỗ, chạy lại không đổi thêm)
do $p$
declare r record; d text; m text;
begin
  for r in select * from (values ('po_get', 'coalesce(s.pct, 0), ''n_items''', 'public.lsx_pct(z.code), ''n_items'''),
                                 ('lsx_plan_list', '(select s.pct from public.lsx_summary s where s.lsx = x.code) as pct', 'public.lsx_pct(x.code) as pct')) v(f, cu, moi) loop
    select pg_get_functiondef(p.oid) into d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.f;
    if position(r.moi in d) > 0 then continue; end if;
    if position(r.cu in d) = 0 then raise exception 'Không vá được hàm %', r.f; end if;
    execute replace(d, r.cu, r.moi);
  end loop;
end $p$;

-- 6. Lịch công đoạn: mỗi hạng mục lùi từ hạn của nó; hạng mục đã có BOM thì theo công đoạn của BOM ----------------------
create or replace function public.lsx_xep_ghi(p_code text, p_stages text[]) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; u record; i int; st text; h numeric; w int; cap numeric; dur int; e date; s date; first_ date; cd text[]; chung text[];
begin
  select * into x from public.lsx_plan where code = p_code;
  if x.due_date is null then raise exception 'LSX % chưa có hạn hoàn thành', x.code; end if;
  chung := array(select t from unnest(coalesce(p_stages, '{}')) with ordinality z(t, o) group by t order by min(o));
  if cardinality(chung) = 0 then raise exception 'Chưa chọn công đoạn để xếp lịch'; end if;
  delete from public.lsx_lich where lsx_code = x.code;
  for u in select k.line_id, k.qty, k.due from public.lsx_po_line k where k.lsx_code = x.code
           union all select 0, x.qty, x.due_date where not exists (select 1 from public.lsx_po_line k where k.lsx_code = x.code) loop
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
end $$;

-- 7. Kế hoạch: LSX có hạng mục PO thì nhập SL + hạn theo hạng mục, đợt ghi SL theo hạng mục ----------------------------
create or replace function public.lsx_ke_hoach_ghi(p_code text, p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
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
        if dq <> r.qty then perform public.lsx_hm_bom(x.code, r.line_id, dq); end if;
      end loop;
    else
      if co = 1 and p ? 'qty' and q is not null and q <> x.qty then
        update public.lsx_po_line set qty = q where lsx_code = x.code;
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
end $$;

create or replace function public.lsx_ke_hoach_put(p_code text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; cu jsonb; r record;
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
    if p ? 'qty' and x.qty is not null and public.dh_num(p ->> 'qty', 'Số lượng') is distinct from x.qty then
      raise exception 'LSX đã phát hành: không đổi số lượng ở đây';
    end if;
  end if;
  perform public.lsx_ke_hoach_ghi(x.code, p);
  if x.duyet <> 'NHAP' then
    for r in select k.line_id, k.qty, k.due, l.due as po_due, l.name from public.lsx_po_line k join public.po_line l on l.id = k.line_id where k.lsx_code = x.code loop
      if r.qty <> (cu -> r.line_id::text ->> 'qty')::numeric then raise exception 'LSX đã phát hành: không đổi số lượng ở đây'; end if;
      if r.due > r.po_due and r.due > (cu -> r.line_id::text ->> 'due')::date then
        raise exception 'Hạn mới trễ hạn giao PO (%): hãy lập đề nghị đổi hạn để TP kế hoạch duyệt', to_char(r.po_due, 'DD/MM/YYYY');
      end if;
    end loop;
  end if;
  perform public.lsx_log_add(x.code, 'SUA_KE_HOACH', 'Sửa kế hoạch (số lượng, ngày, đợt)');
  return jsonb_build_object('code', x.code);
end $$;

create or replace function public.lsx_tao(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
  perform public.lsx_log_add(c, 'TAO', 'Tạo LSX (nháp)');
  return r;
end $$;

create or replace function public.lsx_trinh(p_code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan;
begin
  perform public.lsx_need('lsx.tao');
  x := public.lsx_lay(p_code);
  if x.duyet <> 'NHAP' or x.status <> 'DANG_CHAY' then raise exception 'Chỉ trình duyệt được LSX đang ở Nháp'; end if;
  if x.due_date is null or (x.qty is null and not exists (select 1 from public.lsx_po_line where lsx_code = x.code)) then
    raise exception 'LSX % chưa có số lượng hoặc hạn hoàn thành', x.code;
  end if;
  update public.lsx_plan set duyet = 'CHO_DUYET', submitted_by = auth.uid(), submitted_name = public.cfg_me(), submitted_at = now(), reject_reason = null
   where code = x.code;
  perform public.lsx_log_add(x.code, 'TRINH', 'Trình TP kế hoạch duyệt');
  return jsonb_build_object('code', x.code);
end $$;

-- 8. Gantt: target = 'LSX' | 'HM:<hạng mục>' | 'CD:<hạng mục>:<công đoạn>' (0 = LSX không có hạng mục) | 'DOT:<số>' ---------
create or replace function public.lsx_dich(p_target text, out loai text, out line bigint, out stage text, out no int)
language plpgsql immutable as $$
begin
  loai := split_part(p_target, ':', 1);
  if loai = 'HM' then line := split_part(p_target, ':', 2)::bigint;
  elsif loai = 'DOT' then no := split_part(p_target, ':', 2)::int;
  elsif loai = 'CD' then
    stage := substr(p_target, 4);
    if stage ~ '^\d+:' then line := split_part(stage, ':', 1)::bigint; stage := substr(stage, position(':' in stage) + 1); end if;
  elsif loai <> 'LSX' then raise exception 'Đối tượng không hợp lệ';
  end if;
end $$;

-- hạng mục bị đẩy hạn khi thanh p_target kết thúc ở p_end
create or replace function public.lsx_dich_dong(p_code text, p_target text, p_end date) returns table(line_id bigint, due date, po_due date)
language sql stable security definer set search_path = public, pg_temp as $$
  select k.line_id, k.due, l.due from public.lsx_po_line k join public.po_line l on l.id = k.line_id, public.lsx_dich(p_target) t
   where k.lsx_code = p_code and case t.loai
     when 'LSX' then k.due < p_end or k.due = (select min(z.due) from public.lsx_po_line z where z.lsx_code = p_code)
     when 'HM' then k.line_id = t.line
     when 'CD' then k.due < p_end and (t.line is null or t.line = 0 or k.line_id = t.line)
     else k.due < p_end and exists (select 1 from public.lsx_dot_line d where d.lsx_code = p_code and d.no = t.no and d.line_id = k.line_id) end
$$;

create or replace function public.lsx_thanh_ghi(p_code text, p_target text, p_start date, p_end date) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare t record; co boolean := exists (select 1 from public.lsx_po_line where lsx_code = p_code); dong bigint[];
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
end $$;

create or replace function public.lsx_keo(p_code text, p_target text, p_start date, p_end date, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; han date; r jsonb; ten text;
begin
  perform public.lsx_need('lsx.dieu_do');
  x := public.lsx_lay(p_code);
  if x.status in ('HUY', 'HOAN_THANH') then raise exception 'LSX % đã đóng', x.code; end if;
  if x.duyet = 'CHO_DUYET' then raise exception 'LSX % đang chờ duyệt, không sửa được', x.code; end if;
  if p_start is null or p_end is null or p_end < p_start then raise exception 'Khoảng ngày không hợp lệ'; end if;
  select min(z.po_due) into han from public.lsx_dich_dong(x.code, p_target, p_end) z where p_end > z.po_due and p_end > z.due;
  if han is not null then
    r := public.lsx_de_nghi(x.code, 'DOI_HAN', coalesce(nullif(public.v8_trim(p_reason), ''), 'Kéo trên Gantt: trễ hạn giao PO ' || to_char(han, 'DD/MM/YYYY')),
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
end $$;

-- 9. Lệnh mẫu M → L: chọn SL theo hạng mục; BOM chép theo hạng mục (SL = SL mới × định mức) ----------------------------
create or replace function public.lsx_chuyen_l(p_code text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
  perform public.lsx_log_add(c, 'TAO', 'Chuyển từ lệnh mẫu ' || x.code);
  perform public.lsx_log_add(x.code, 'CHUYEN_L', 'Đã tạo lệnh ' || c);
  return r;
end $$;

-- 10. Đọc ----------------------------------------------------------------------------------------------------------------
create or replace function public.lsx_row(x public.lsx_plan) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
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
             'po_due', l.due, 'po_qty', l.qty, 'pct', h.pct, 'co_bom', h.co_bom, 'delay', q.d) as j
      from public.lsx_hm_tinh(x.code) h join public.po_line l on l.id = h.line_id
      cross join lateral (select case when tt in ('HUY', 'NHAP', 'CHO_DUYET') or h.due is null then null
                                      else public.dh_delay(h.due, coalesce(x.start_date, x.created_at::date), h.pct >= 100, h.pct) end as d) q) z;
  tre := case when tt in ('HUY', 'NHAP', 'CHO_DUYET') or x.due_date is null then null
              when n_hm = 0 then public.dh_delay(x.due_date, coalesce(x.start_date, x.created_at::date), tt = 'HOAN_THANH', pct)
              when tt = 'HOAN_THANH' then 'HOAN_THANH'
              when n_tre > 0 then 'TRE' when n_nguy > 0 then 'NGUY_CO' else 'DUNG' end;
  return jsonb_build_object('code', x.code, 'seq', x.seq, 'yyyymm', x.yyyymm, 'plant', x.plant, 'line', x.line, 'kind', x.kind,
    'src', x.src, 'po', x.po, 'po_id', x.po_id, 'customer', kh, 'order_name', x.order_name, 'origin_code', x.origin_code, 'note', x.note,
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
end $$;

-- lịch công đoạn kèm % theo hạng mục; đợt kèm SL theo hạng mục
create or replace function public.lsx_lich_json(p_code text) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with p as (select d.line_id, public.lsx_cd_pct_hm(p_code, d.line_id) as j from (select distinct line_id from public.lsx_lich where lsx_code = p_code) d)
  select coalesce(jsonb_agg(jsonb_build_object('line_id', s.line_id, 'stage', s.stage, 'start_date', s.start_date, 'end_date', s.end_date, 'manual', s.manual,
           'plant', sp.plant, 'workshop', sp.workshop_name, 'pct', coalesce((p.j ->> s.stage)::numeric, 0)) order by l.seq nulls first, s.seq), '[]'::jsonb)
    from public.lsx_lich s join p on p.line_id = s.line_id left join public.po_line l on l.id = s.line_id
    left join lateral public.stage_plant(s.stage) sp on true
   where s.lsx_code = p_code
$$;
create or replace function public.lsx_dot_json(p_code text) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('no', d.no, 'qty', d.qty, 'start_date', d.start_date, 'due_date', d.due_date,
           'lines', coalesce((select jsonb_agg(jsonb_build_object('line_id', k.line_id, 'qty', k.qty) order by l.seq)
                                from public.lsx_dot_line k join public.po_line l on l.id = k.line_id where k.lsx_code = d.lsx_code and k.no = d.no), '[]'::jsonb))
           order by d.no), '[]'::jsonb)
    from public.lsx_dot d where d.lsx_code = p_code
$$;

create or replace function public.lsx_gantt() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare nm text[];
begin
  perform public.lsx_need('lsx.x');
  nm := public.nm_duoc();
  return jsonb_build_object('today', public.v8_today(), 'can_keo', public.can_do('lsx.dieu_do'),
    'lsx', coalesce((select jsonb_agg(public.lsx_row(x) || jsonb_build_object(
        'dots', public.lsx_dot_json(x.code), 'stages', public.lsx_lich_json(x.code),
        'cho', coalesce((select jsonb_agg(q.payload) from public.lsx_request q where q.lsx_code = x.code and q.status = 'CHO_DUYET' and q.kind = 'DOI_HAN'), '[]'::jsonb))
        order by x.yyyymm, x.seq)
      from public.lsx_plan x
     where x.plant = any(nm) and x.status <> 'HUY' and x.start_date is not null and x.due_date is not null), '[]'::jsonb));
end $$;

create or replace function public.lsx_chi_tiet(p_code text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; r jsonb;
begin
  perform public.lsx_need('lsx.x');
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code);
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy LSX % trong phạm vi nhà máy của bạn', p_code; end if;
  r := public.lsx_row(x);
  return jsonb_build_object('lsx', r,
    'lines', coalesce((select jsonb_agg(e || jsonb_build_object('po_no', o.po_no)) from jsonb_array_elements(r -> 'hm') e cross join public.po o where o.id = x.po_id), '[]'::jsonb),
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
end $$;

-- Cân tải: giờ công = SL hạng mục × giờ chuẩn, rải theo lịch của từng hạng mục
create or replace function public.lsx_can_tai(p_tu date default null, p_tuan int default 8) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare w0 date; n int := least(greatest(coalesce(p_tuan, 8), 1), 26); nm text[];
begin
  perform public.lsx_need('lsx.x');
  nm := public.nm_duoc();
  w0 := date_trunc('week', coalesce(p_tu, public.v8_today()))::date;
  return jsonb_build_object('tu', w0, 'tuan', n, 'today', public.v8_today(),
    'rows', coalesce((
      with ngay as (
        select s.lsx_code, s.stage, d::date as d,
               coalesce(case when s.line_id = 0 then x.qty else k.qty end, 0) * coalesce(t.hours_unit, 0)
                 / nullif(count(*) over (partition by s.lsx_code, s.line_id, s.stage), 0) as h
          from public.lsx_lich s join public.lsx_plan x on x.code = s.lsx_code
          left join public.lsx_po_line k on k.lsx_code = s.lsx_code and k.line_id = s.line_id
          left join public.stage_std t on t.stage = s.stage and t.line = x.line
          cross join lateral generate_series(s.start_date, s.end_date, interval '1 day') d
          left join public.lsx_summary m on m.lsx = x.code
         where x.duyet = 'PHAT_HANH' and x.status = 'DANG_CHAY' and coalesce(m.pct, 0) < 100 and extract(isodow from d) <> 7),
      tuan as (
        select stage, lsx_code, ((d - w0) / 7) as w, round(sum(h), 1) as h from ngay where d >= w0 and d < w0 + n * 7 group by 1, 2, 3 having sum(h) > 0)
      select jsonb_agg(jsonb_build_object('stage', g.name, 'plant', sp.plant, 'workshop', sp.workshop_name, 'cap', c.hours_week,
               'cells', coalesce((select jsonb_agg(jsonb_build_object('w', t.w, 'lsx', t.lsx_code, 'h', t.h) order by t.w, t.h desc)
                                    from tuan t where t.stage = g.name), '[]'::jsonb)) order by sp.plant, g.name)
        from public.stages g left join lateral public.stage_plant(g.name) sp on true left join public.stage_cap c on c.stage = g.name
       where sp.plant = any(nm) and (c.stage is not null or exists (select 1 from tuan t where t.stage = g.name))), '[]'::jsonb));
end $$;

-- 11. Thiết lập: ngưỡng cảnh báo hạn giao các hạng mục cách nhau (form Tạo LSX) ------------------------------------------
insert into public.app_settings (key, value, updated_at) values ('lsx_form', '{"lech_ngay": 30}'::jsonb, now()) on conflict (key) do nothing;
create or replace function public.lsx_cfg_get() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not (public.can_do('lsx.x') or public.is_admin()) then raise exception 'Bạn không có quyền'; end if;
  return jsonb_build_object('lech_ngay', coalesce((select (value ->> 'lech_ngay')::int from public.app_settings where key = 'lsx_form'), 30));
end $$;
create or replace function public.lsx_cfg_put(p_lech int) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Chỉ quản trị viên được đổi thiết lập này'; end if;
  if p_lech is null or p_lech < 1 or p_lech > 365 then raise exception 'Số ngày phải từ 1 đến 365'; end if;
  insert into public.app_settings (key, value, updated_at) values ('lsx_form', jsonb_build_object('lech_ngay', p_lech), now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
end $$;

-- 12. Dữ liệu có sẵn ------------------------------------------------------------------------------------------------------
do $$
declare r record;
begin
  if exists (select 1 from public.app_migrations where version = '0041') then return; end if;
  -- hạn của hạng mục: giữ nguyên hạn LSX đang có (không trễ hơn hạn giao PO của hạng mục)
  alter table public.lsx_po_line disable trigger user;          -- dữ liệu cũ: bỏ kiểm tra phạm vi / phân bổ khi điền hạn
  update public.lsx_po_line k set due = least(coalesce(x.due_date, l.due), l.due)
    from public.lsx_plan x, public.po_line l where x.code = k.lsx_code and l.id = k.line_id;
  alter table public.lsx_po_line enable trigger user;
  for r in select distinct lsx_code as code from public.lsx_po_line loop
    perform public.lsx_hm_dong_bo(r.code);
  end loop;
end $$;

-- 13. Cấp quyền gọi --------------------------------------------------------------------------------------------------------
do $g$
declare f regprocedure;
  noi_bo text[] := array['lsx_po_line_due', 'lsx_item_hm', 'lsx_hm_bom', 'lsx_hm_dong_bo', 'lsx_lines_write', 'lsx_hm_tinh', 'lsx_pct', 'lsx_cd_pct_hm',
                         'po_line_prod', 'lsx_hm_ready', 'po_line_ready', 'lsx_xep_ghi', 'lsx_ke_hoach_ghi', 'lsx_dich', 'lsx_dich_dong', 'lsx_thanh_ghi',
                         'lsx_row', 'lsx_lich_json', 'lsx_dot_json'];
  goi text[] := array['lsx_ke_hoach_put', 'lsx_tao', 'lsx_trinh', 'lsx_keo', 'lsx_chuyen_l', 'lsx_gantt', 'lsx_chi_tiet', 'lsx_can_tai', 'lsx_cfg_get', 'lsx_cfg_put'];
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(noi_bo || goi) loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(goi) loop
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;

insert into public.app_migrations (version, name) values ('0041', 'lsx_hang_muc') on conflict (version) do nothing;
notify pgrst, 'reload schema';
