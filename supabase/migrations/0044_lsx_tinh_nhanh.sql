-- 0044 · Tính tiến độ LSX theo tập (một lượt cho mọi LSX) thay vì gọi lặp từng lệnh.
-- Đo với 2.000 LSX / 100.000 dòng tiến độ: lsx_bang 17 s, lsx_gantt 34 s (quá giới hạn 8 s của API).
-- Tính sẵn phần cộng tiến độ (lsx_cd_dem) có đánh dấu thay đổi nên vẫn không hiện số cũ. Công thức giữ nguyên như 0041 / 0042;
-- lsx_row, lsx_hm_tinh, lsx_lich_json giờ là trường hợp một mã của các hàm theo tập (một nguồn công thức).
-- Chạy lại được.

-- TÍNH SẴN phần đắt nhất: SL đã làm / cần làm theo LSX · hạng mục · công đoạn (chỉ phụ thuộc items + item_stage_summary).
-- Thay đổi nguồn thì trigger đánh dấu LSX vào lsx_cd_ban; LSX đang bị đánh dấu được tính trực tiếp nên không bao giờ hiện số cũ.
-- Làm mới bảng chỉ để nhanh (lsx_bang / lsx_gantt gọi), đúng sai không phụ thuộc việc làm mới.
create table if not exists public.lsx_cd_dem (lsx_code text not null, line_id bigint, stage text not null, q numeric not null, req numeric not null);
create index if not exists lsx_cd_dem_lsx on public.lsx_cd_dem (lsx_code);
create table if not exists public.lsx_cd_ban (lsx text not null);  -- chỉ thêm, không khóa duy nhất: người quét không chờ nhau
create index if not exists lsx_cd_ban_lsx on public.lsx_cd_ban (lsx);
alter table public.lsx_cd_dem enable row level security;
alter table public.lsx_cd_ban enable row level security;
revoke all on public.lsx_cd_dem, public.lsx_cd_ban from anon, authenticated;

create or replace function public.lsx_cd_song(p_codes text[])
returns table(lsx_code text, line_id bigint, stage text, q numeric, req numeric)
language sql stable security definer set search_path = public, pg_temp as $$
  select s.lsx, s.po_line_id, s.stage, sum(s.q), sum(s.req)
    from (select i.lsx, i.po_line_id, t.stage, i.qty_required as req,
                 least(i.qty_required, coalesce((select max(z.qty) from public.item_stage_summary z where z.item_id = i.id and z.k >= t.k), 0)) as q
            from public.items i cross join lateral public.v8_steps(i.steps) t
           where i.lsx = any(p_codes) and i.cancel_at is null and i.qty_required > 0) s
   group by 1, 2, 3
$$;

create or replace function public.lsx_cd_nhieu(p_codes text[])
returns table(lsx_code text, line_id bigint, stage text, q numeric, req numeric)
language sql stable security definer set search_path = public, pg_temp as $$
  with ban as materialized (select distinct b.lsx from public.lsx_cd_ban b where b.lsx = any(p_codes))
  select d.lsx_code, d.line_id, d.stage, d.q, d.req from public.lsx_cd_dem d
   where d.lsx_code = any(p_codes) and not exists (select 1 from ban where ban.lsx = d.lsx_code)
  union all
  select * from public.lsx_cd_song(array(select lsx from ban))
$$;

create or replace function public.lsx_cd_lam_moi() returns int
language plpgsql security definer set search_path = public, pg_temp as $$
declare ds text[];
begin
  if not pg_try_advisory_xact_lock(hashtext('lsx_cd_dem')) then return 0; end if;
  with lay as (delete from public.lsx_cd_ban where lsx is not null returning lsx) select array_agg(distinct lsx) into ds from lay;
  if ds is null then return 0; end if;
  delete from public.lsx_cd_dem where lsx_code = any(ds);
  insert into public.lsx_cd_dem select * from public.lsx_cd_song(ds);
  return cardinality(ds);
end $$;

create or replace function public.lsx_cd_danh_dau() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if tg_table_name = 'items' then
    if tg_op <> 'DELETE' then insert into public.lsx_cd_ban select distinct lsx from moi where lsx is not null; end if;
    if tg_op <> 'INSERT' then insert into public.lsx_cd_ban select distinct lsx from cu where lsx is not null; end if;
  elsif tg_table_name = 'item_stage_summary' then
    if tg_op <> 'DELETE' then insert into public.lsx_cd_ban select distinct i.lsx from moi n join public.items i on i.id = n.item_id; end if;
    if tg_op <> 'INSERT' then insert into public.lsx_cd_ban select distinct i.lsx from cu n join public.items i on i.id = n.item_id; end if;
  else  -- danh mục công đoạn đổi (v8_steps lọc theo stages): tính lại tất cả
    insert into public.lsx_cd_ban select distinct lsx from public.items where lsx is not null;
  end if;
  return null;
end $$;

do $$
declare t text;
begin
  foreach t in array array['items', 'item_stage_summary'] loop
    execute format('drop trigger if exists zz_cd_ins on public.%I', t);
    execute format('drop trigger if exists zz_cd_upd on public.%I', t);
    execute format('drop trigger if exists zz_cd_del on public.%I', t);
    execute format('create trigger zz_cd_ins after insert on public.%I referencing new table as moi for each statement execute function public.lsx_cd_danh_dau()', t);
    execute format('create trigger zz_cd_upd after update on public.%I referencing old table as cu new table as moi for each statement execute function public.lsx_cd_danh_dau()', t);
    execute format('create trigger zz_cd_del after delete on public.%I referencing old table as cu for each statement execute function public.lsx_cd_danh_dau()', t);
  end loop;
end $$;
drop trigger if exists zz_cd_stages on public.stages;
create trigger zz_cd_stages after insert or update or delete on public.stages for each statement execute function public.lsx_cd_danh_dau();

-- nạp lần đầu (và khi chạy lại)
delete from public.lsx_cd_dem;
insert into public.lsx_cd_ban select distinct lsx from public.items where lsx is not null;
select public.lsx_cd_lam_moi();

-- Tiến độ từng hạng mục của nhiều LSX (quy tắc 12.10)
create or replace function public.lsx_tinh(p_codes text[])
returns table(lsx_code text, line_id bigint, qty numeric, due date, pct numeric, w numeric, co_bom boolean)
language sql stable security definer set search_path = public, pg_temp as $$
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
         -- còn chi tiết chưa gắn hạng mục: dùng % chung của LSX
         case when n.code is not null then coalesce(m.pct, 0) else r.pct end,
         case when bool_and(coalesce(r.gio, 0) > 0) over (partition by r.code) then r.qty * r.gio else r.req end,
         r.co_bom
    from r
    left join dong_nhat n on n.code = r.code
    left join public.lsx_summary m on m.lsx = r.code
$$;

create or replace function public.lsx_hm_tinh(p_code text)
returns table(line_id bigint, qty numeric, due date, pct numeric, w numeric, co_bom boolean)
language sql stable security definer set search_path = public, pg_temp as $$
  select t.line_id, t.qty, t.due, t.pct, t.w, t.co_bom from public.lsx_tinh(array[p_code]) t
$$;

-- %, trạng thái và trễ của nhiều LSX: MỘT nguồn công thức cho danh sách, tổng quan, Gantt
create or replace function public.lsx_gon(p_codes text[])
returns table(code text, pct numeric, n_items int, tt text, delay text, n_tre int, hm jsonb)
language sql stable security definer set search_path = public, pg_temp set jit = off as $$
  with x as (select * from public.lsx_plan where lsx_plan.code = any(p_codes)),
  h as materialized (select * from public.lsx_tinh(p_codes)),
  -- còn chi tiết chưa gắn hạng mục thì lấy % chung của LSX
  dong_nhat as (select distinct i.lsx as code from public.items i
                 where i.lsx = any(p_codes) and i.cancel_at is null and i.po_line_id is null),
  p as (select h.lsx_code as code,
               least(case when min(h.pct) < 100 then 99 else 100 end, round(coalesce(sum(h.w * h.pct) / nullif(sum(h.w), 0), 0), 1)) as pct
          from h group by 1),
  t as materialized (
    select x.code, z.pct, m.n_items, public.lsx_tt(x, z.pct) as tt,
           x.due_date, coalesce(x.start_date, x.created_at::date) as bd
      from x
      left join dong_nhat n on n.code = x.code
      left join p on p.code = x.code
      left join public.lsx_summary m on m.lsx = x.code
      cross join lateral (select coalesce(case when n.code is null then p.pct end, m.pct, 0) as pct) z),
  h0 as materialized (
    select h.lsx_code as code, h.line_id, h.qty, h.due, h.pct, h.co_bom, t.bd,
           t.tt not in ('HUY', 'NHAP', 'CHO_DUYET') and h.due is not null as xet
      from h join t on t.code = h.lsx_code),
  -- dh_delay đọc thiết lập mỗi lần gọi: chỉ tính một lần cho mỗi bộ tham số
  tre as materialized (
    select a.due, a.bd, a.pct, public.dh_delay(a.due, a.bd, a.pct >= 100, a.pct) as d
      from (select h0.due, h0.bd, h0.pct from h0 where h0.xet
            union select t.due_date, t.bd, t.pct from t where t.due_date is not null) a),
  hm as (select h.code, count(*)::int as n_hm,
                count(*) filter (where tre.d = 'TRE') as n_tre, count(*) filter (where tre.d = 'NGUY_CO') as n_nguy,
                jsonb_agg(jsonb_build_object('line_id', h.line_id, 'qty', h.qty, 'due', h.due, 'pct', h.pct, 'co_bom', h.co_bom, 'delay', tre.d)) as j
           from h0 h left join tre on h.xet and tre.due = h.due and tre.bd = h.bd and tre.pct = h.pct group by 1)
  select t.code, t.pct, coalesce(t.n_items, 0), t.tt,
         case when t.tt in ('HUY', 'NHAP', 'CHO_DUYET') or t.due_date is null then null
              -- không có hạng mục: so hạn của LSX; xong rồi thì luôn HOAN_THANH
              when hm.n_hm is null then case when t.tt = 'HOAN_THANH' then 'HOAN_THANH'
                   else (select tre.d from tre where tre.due = t.due_date and tre.bd = t.bd and tre.pct = t.pct) end
              when t.tt = 'HOAN_THANH' then 'HOAN_THANH'
              when hm.n_tre > 0 then 'TRE' when hm.n_nguy > 0 then 'NGUY_CO' else 'DUNG' end,
         coalesce(hm.n_tre, 0)::int, coalesce(hm.j, '[]'::jsonb)
    from t left join hm on hm.code = t.code
$$;

-- Dòng danh sách đầy đủ của nhiều LSX (thay lsx_row gọi lặp)
create or replace function public.lsx_rows(p_codes text[])
returns table(code text, j jsonb)
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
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
  hm as (select g.code, jsonb_agg(jsonb_build_object('line_id', h.line_id, 'name', l.name, 'code', l.code, 'unit', l.unit, 'qty', h.qty, 'due', h.due,
                   'po_due', l.due, 'po_qty', l.qty, 'vuot', coalesce(least(v.qty, greatest(v.cong_don - l.qty, 0)), 0), 'tong_l', v.tong,
                   'pct', h.pct, 'co_bom', h.co_bom, 'delay', h.delay) order by l.seq) as hm
           from g cross join lateral jsonb_to_recordset(g.hm) as h(line_id bigint, qty numeric, due date, pct numeric, co_bom boolean, delay text)
           join public.po_line l on l.id = h.line_id
           left join v on v.code = g.code and v.line_id = h.line_id
          group by 1),
  han as (select k.lsx_code as code, min(l.due) as han
            from public.lsx_po_line k join public.po_line l on l.id = k.line_id where k.lsx_code = any(p_codes) group by 1)
  select x.code, jsonb_build_object('code', x.code, 'seq', x.seq, 'yyyymm', x.yyyymm, 'plant', x.plant, 'line', x.line, 'kind', x.kind,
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
    left join public.customer c on c.id = o.customer_id;
end $$;

create or replace function public.lsx_row(x public.lsx_plan) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select r.j from public.lsx_rows(array[x.code]) r
$$;

-- Lịch công đoạn kèm % của nhiều LSX
create or replace function public.lsx_lich_nhieu(p_codes text[])
returns table(code text, j jsonb)
language sql stable security definer set search_path = public, pg_temp set jit = off as $$
  with lich as materialized (select * from public.lsx_lich where lsx_code = any(p_codes)),
  cd as materialized (select d.lsx_code as code, d.line_id as lid, d.stage, d.q, d.req
                        from public.lsx_cd_nhieu(array(select distinct lsx_code from lich)) d),
  chua as (select distinct i.lsx as code from public.items i
            where i.lsx in (select distinct lsx_code from lich) and i.cancel_at is null and i.po_line_id is null),
  theo_hm as (select cd.code, cd.lid, cd.stage, cd.q, cd.req from cd),
  theo_lsx as (select cd.code, cd.stage, round(100 * sum(cd.q) / nullif(sum(cd.req), 0), 1) as pct from cd group by 1, 2),
  -- hạng mục 0 hoặc LSX còn chi tiết chưa gắn hạng mục: tính theo cả LSX
  sp as materialized (select d.stage, p.plant, p.workshop_name
                        from (select distinct stage from lich) d left join lateral public.stage_plant(d.stage) p on true)
  select s.lsx_code, jsonb_agg(jsonb_build_object('line_id', s.line_id, 'stage', s.stage, 'start_date', s.start_date, 'end_date', s.end_date,
           'manual', s.manual, 'plant', sp.plant, 'workshop', sp.workshop_name,
           'pct', coalesce(case when s.line_id = 0 or n.code is not null then a.pct else round(100 * b.q / nullif(b.req, 0), 1) end, 0))
         order by l.seq nulls first, s.seq)
    from lich s
    left join chua n on n.code = s.lsx_code
    left join theo_hm b on b.code = s.lsx_code and b.lid = s.line_id and b.stage = s.stage
    left join theo_lsx a on a.code = s.lsx_code and a.stage = s.stage
    left join public.po_line l on l.id = s.line_id
    left join sp on sp.stage = s.stage
   group by 1
$$;

create or replace function public.lsx_lich_json(p_code text) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select r.j from public.lsx_lich_nhieu(array[p_code]) r), '[]'::jsonb)
$$;

create or replace function public.lsx_bang() returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare nm text[];
begin
  perform public.lsx_need('lsx.x');
  perform public.lsx_cd_lam_moi();
  nm := public.nm_duoc();
  return jsonb_build_object('today', public.v8_today(), 'allowed', to_jsonb(nm),
    'lsx', coalesce((select jsonb_agg(r.j order by x.yyyymm desc, x.seq desc)
        from public.lsx_rows(array(select code from public.lsx_plan where plant = any(nm))) r
        join public.lsx_plan x on x.code = r.code), '[]'::jsonb),
    'de_xuat', coalesce((select jsonb_agg(to_jsonb(d) - 'created_by' - 'decided_by' || jsonb_build_object(
          'mine', d.created_by is not distinct from auth.uid(),
          'can_duyet', d.status = 'CHO_DUYET' and public.lsx_is_tpkh(d.plant) and (d.created_by is distinct from auth.uid() or public.qtv_duyet())) order by d.created_at desc)
        from public.lsx_proposal d where d.plant = any(nm)), '[]'::jsonb),
    'de_nghi', coalesce((select jsonb_agg(public.lsx_req_row(q) order by q.requested_at desc)
        from public.lsx_request q join public.lsx_plan x on x.code = q.lsx_code where x.plant = any(nm)), '[]'::jsonb));
end $$;

drop function if exists public.lsx_gantt();
-- Gantt theo trang: p {nm, q, che, trang (từ 0), co (mặc định 50)}
create or replace function public.lsx_gantt(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare nm text[]; ds text[]; loc_nm text := nullif(p ->> 'nm', ''); tim text := lower(btrim(coalesce(p ->> 'q', '')));
  co int := least(greatest(coalesce((p ->> 'co')::int, 50), 1), 200); trang int := greatest(coalesce((p ->> 'trang')::int, 0), 0); tong int;
begin
  perform public.lsx_need('lsx.x');
  perform public.lsx_cd_lam_moi();
  nm := public.nm_duoc();
  with f as (
    select x.code, row_number() over (order by case when p ->> 'che' = 'po' then x.po end, x.yyyymm desc, x.seq desc) as rn
      from public.lsx_plan x
     where x.plant = any(nm) and (loc_nm is null or x.plant = loc_nm) and x.status <> 'HUY'
       and x.start_date is not null and x.due_date is not null
       and (tim = '' or strpos(lower(concat_ws(' ', x.code, x.order_name, x.po)), tim) > 0))
  select count(*)::int, array(select f.code from f where f.rn > trang * co and f.rn <= (trang + 1) * co order by f.rn) into tong, ds from f;
  return jsonb_build_object('today', public.v8_today(), 'can_keo', public.can_do('lsx.dieu_do'), 'tong', tong, 'co', co,
    'lsx', coalesce((select jsonb_agg(r.j || jsonb_build_object(
        'dots', case when d.code is null then '[]'::jsonb else public.lsx_dot_json(k.code) end,
        'stages', coalesce(l.j, '[]'::jsonb),
        'cho', coalesce(c.cho, '[]'::jsonb)) order by k.rn)
      from unnest(ds) with ordinality as k(code, rn)
      join public.lsx_rows(ds) r on r.code = k.code
      left join public.lsx_lich_nhieu(ds) l on l.code = k.code
      left join (select distinct lsx_code as code from public.lsx_dot where lsx_code = any(ds)) d on d.code = k.code
      left join (select q.lsx_code as code, jsonb_agg(q.payload) as cho from public.lsx_request q
                  where q.lsx_code = any(ds) and q.status = 'CHO_DUYET' and q.kind = 'DOI_HAN' group by 1) c on c.code = k.code
      ), '[]'::jsonb));
end $$;

-- Danh sách Lệnh sản xuất theo trang: lọc, sắp xếp, đếm thẻ KPI ở máy chủ; chỉ dựng dòng đầy đủ cho trang đang xem.
-- p {nm, q, tt, loai, nguon, dong, cb, tu, den, sort, desc, trang, co, tat_ca (xuất Excel)}
create or replace function public.lsx_ds(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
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
      left join public.po o on o.id = x.po_id left join public.customer c on c.id = o.customer_id),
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
end $$;

-- Tổng quan kế hoạch: chỉ trả số đếm theo nhà máy
create or replace function public.lsx_tq() returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare nm text[]; toi uuid := auth.uid(); duyet_q boolean; qtv boolean; tp text[];
begin
  perform public.lsx_need('lsx.x');
  perform public.lsx_cd_lam_moi();
  nm := public.nm_duoc();
  duyet_q := public.can_do('lsx.duyet');
  qtv := public.qtv_duyet();
  tp := array(select d from unnest(nm) d where public.lsx_is_tpkh(d));
  return (
    with a as materialized (
      select x.plant, x.yyyymm, x.status, x.due_date, g.tt,
             coalesce(g.delay in ('TRE', 'NGUY_CO'), false) and g.tt not in ('DUNG', 'HOAN_THANH') as cb,
             x.created_by is not distinct from toi or x.submitted_by is not distinct from toi as mine,
             x.duyet = 'CHO_DUYET' and x.status = 'DANG_CHAY' and duyet_q and x.plant = any(tp)
               and ((x.created_by is distinct from toi and x.submitted_by is distinct from toi) or qtv) as cd
        from public.lsx_plan x
        join public.lsx_gon(array(select code from public.lsx_plan where plant = any(nm))) g on g.code = x.code),
    dem as (select a.plant, count(*) filter (where a.tt in ('PHAT_HANH', 'DANG_SX')) as chay, count(*) filter (where a.tt = 'CHO_DUYET') as cho,
              count(*) filter (where a.cb) as tre, count(*) filter (where a.tt = 'DUNG') as dung, count(*) filter (where a.tt = 'HOAN_THANH') as xong,
              count(*) filter (where a.cd) as cho_toi, count(*) filter (where a.tt = 'NHAP' and a.mine) as nhap,
              count(*) filter (where a.tt in ('PHAT_HANH', 'DANG_SX') and a.due_date is null) as khong_lich
             from a group by 1),
    thang as (select z.plant, jsonb_object_agg(z.yyyymm, z.n) as j
                from (select a.plant, a.yyyymm, count(*) as n from a where a.status <> 'HUY' group by 1, 2) z group by 1),
    dx as (select d.plant, count(*) as n from public.lsx_proposal d
            where d.plant = any(tp) and d.status = 'CHO_DUYET' and (d.created_by is distinct from toi or qtv) group by 1),
    dn as (select x.plant, count(*) as n from public.lsx_request q join public.lsx_plan x on x.code = q.lsx_code
            where x.plant = any(tp) and q.status = 'CHO_DUYET' and (q.requested_by is distinct from toi or qtv) group by 1)
    select jsonb_build_object('today', public.v8_today(),
      'plants', coalesce((select jsonb_object_agg(e.plant, jsonb_build_object(
          'chay', coalesce(dem.chay, 0), 'cho', coalesce(dem.cho, 0), 'tre', coalesce(dem.tre, 0), 'dung', coalesce(dem.dung, 0),
          'xong', coalesce(dem.xong, 0), 'cho_toi', coalesce(dem.cho_toi, 0) + coalesce(dx.n, 0), 'de_nghi', coalesce(dn.n, 0),
          'nhap', coalesce(dem.nhap, 0), 'khong_lich', coalesce(dem.khong_lich, 0), 'thang', coalesce(thang.j, '{}'::jsonb)))
        from unnest(nm) as e(plant)
        left join dem on dem.plant = e.plant left join thang on thang.plant = e.plant
        left join dx on dx.plant = e.plant left join dn on dn.plant = e.plant), '{}'::jsonb)));
end $$;

-- Cân tải: chỉ rải ngày cho lịch giao với kỳ đang xem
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
         where s.end_date >= w0 and s.start_date < w0 + n * 7 and x.duyet = 'PHAT_HANH' and x.status = 'DANG_CHAY' and coalesce(m.pct, 0) < 100 and extract(isodow from d) <> 7),
      tuan as (
        select stage, lsx_code, ((d - w0) / 7) as w, round(sum(h), 1) as h from ngay where d >= w0 and d < w0 + n * 7 group by 1, 2, 3 having sum(h) > 0)
      select jsonb_agg(jsonb_build_object('stage', g.name, 'plant', sp.plant, 'workshop', sp.workshop_name, 'cap', c.hours_week,
               'cells', coalesce((select jsonb_agg(jsonb_build_object('w', t.w, 'lsx', t.lsx_code, 'h', t.h) order by t.w, t.h desc)
                                    from tuan t where t.stage = g.name), '[]'::jsonb)) order by sp.plant, g.name)
        from public.stages g left join lateral public.stage_plant(g.name) sp on true left join public.stage_cap c on c.stage = g.name
       where sp.plant = any(nm) and (c.stage is not null or exists (select 1 from tuan t where t.stage = g.name))), '[]'::jsonb));
end $$;

-- Hàm nội bộ: không gọi thẳng từ API
revoke all on function public.lsx_tinh(text[]), public.lsx_rows(text[]), public.lsx_lich_nhieu(text[]),
  public.lsx_hm_tinh(text), public.lsx_row(public.lsx_plan), public.lsx_lich_json(text),
  public.lsx_gon(text[]), public.lsx_cd_song(text[]), public.lsx_cd_nhieu(text[]), public.lsx_cd_lam_moi(), public.lsx_cd_danh_dau() from public, anon, authenticated;

grant execute on function public.lsx_ds(jsonb), public.lsx_tq(), public.lsx_gantt(jsonb) to authenticated;
revoke all on function public.lsx_ds(jsonb), public.lsx_tq(), public.lsx_gantt(jsonb) from public, anon;

insert into public.app_migrations (version, name) values ('0044', 'lsx_tinh_nhanh') on conflict (version) do nothing;
notify pgrst, 'reload schema';
