-- =====================================================================
-- 0057: Tổng quan sản xuất theo 3 tầng.
--  · sx_tong_quan(): đơn vị chính là LSX (khối lượng / giờ công chuẩn / lượt công đoạn) + tồn đọng theo công đoạn.
--  · sx_can_tien_do(mã): "Chi tiết cản tiến độ" của một LSX (chỉ ngoại lệ).
--  · sx_rules_get / put: số ngày "chờ nhận quá lâu" (Thiết lập).
-- Chạy lại được.
-- =====================================================================

insert into public.app_settings (key, value, updated_at) values ('sx_rules', '{"cho_nhan_ngay": 2}', now()) on conflict (key) do nothing;

create or replace function public.sx_rules_get() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Chưa đăng nhập'; end if;
  return jsonb_build_object('cho_nhan_ngay', coalesce((select (value ->> 'cho_nhan_ngay')::int from public.app_settings where key = 'sx_rules'), 2));
end $$;

create or replace function public.sx_rules_put(p_cho_nhan int) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_admin();
  if p_cho_nhan is null or p_cho_nhan not between 0 and 90 then raise exception 'Số ngày chờ nhận phải từ 0 đến 90'; end if;
  update public.app_settings set value = jsonb_set(value, '{cho_nhan_ngay}', to_jsonb(p_cho_nhan)), updated_at = now() where key = 'sx_rules';
end $$;

-- Giai đoạn (kh_gd) của một điểm quét: điểm cũ khai riêng, không thì theo cột BOM đang nối; kho thì không thuộc giai đoạn nào
create or replace function public.sx_gd(p_stage text) returns int
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select d.gd from public.diem_quet d where d.stage = p_stage),
                  (select c.gd from public.bom_cd c where c.stage = p_stage and c.gd is not null order by c.tt limit 1))
$$;

-- Mọi bước công đoạn của các chi tiết còn hiệu lực: số cần, lũy kế hiệu lực, lũy kế bước trước, nhà máy tính tiến độ
-- (bước của đơn vị bên ngoài tính cho nhà máy gửi đi, như tdq_esteps), giai đoạn, giờ công chuẩn.
create or replace function public.sx_buoc(p_codes text[])
returns table(lsx_code text, item_id uuid, k int, stage text, visit int, req numeric, cum numeric, prev numeric,
              plant text, gd int, kl numeric, h numeric)
language sql stable security definer set search_path = public, pg_temp set jit = off as $$
  with tp as (select public.track_plants() as a),
  st as materialized (select s.name, x.plant, public.sx_gd(s.name) as gd, coalesce(x.plant = any(tp.a), false) as tr
                        from public.stages s cross join tp cross join lateral public.stage_plant(s.name) x),
  b as (select i.lsx, i.id, t.k::int as k, t.stage, t.visit::int as visit, i.qty_required as req, nullif(i.kl_dh, 0) as kl, x.plant as lead, x.line,
               least(i.qty_required, coalesce((select max(z.qty) from public.item_stage_summary z where z.item_id = i.id and z.k >= t.k), 0)) as cum
          from public.items i
          join public.lsx_plan x on x.code = i.lsx
          cross join lateral public.v8_steps(i.steps) t
         where i.lsx = any(p_codes) and i.cancel_at is null and i.qty_required > 0),
  c as (select b.*, st.plant as that, st.gd, st.tr,
               coalesce(lag(b.cum) over w, b.req) as prev,
               -- số bước thuộc nhà máy theo dõi đã đi qua: bước bên ngoài lấy nhà máy của bước theo dõi gần nhất
               count(*) filter (where st.tr) over (w rows between unbounded preceding and current row) as nhom
          from b join st on st.name = b.stage
        window w as (partition by b.id order by b.k)),
  d as (select c.*, max(c.that) filter (where c.tr) over (partition by c.id, c.nhom) as truoc,
               max(c.that) filter (where c.tr and c.nhom = 1) over (partition by c.id) as dau
          from c)
  select d.lsx, d.id, d.k, d.stage, d.visit, d.req, d.cum, d.prev, coalesce(d.truoc, d.dau, d.lead), d.gd, d.kl, s.hours_unit
    from d left join public.stage_std s on s.stage = d.stage and s.line = d.line
$$;

create or replace function public.sx_tong_quan() returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare nm text[]; ma text[]; res jsonb;
begin
  perform public.perm_need('ovw.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  perform public.lsx_cd_lam_moi();
  nm := public.nm_duoc();
  -- lệnh đang mở: đã phát hành hoặc được sản xuất trước, kể cả đang dừng
  ma := array(select x.code from public.lsx_plan x
               where x.status = 'TAM_DUNG' or (x.status = 'DANG_CHAY' and (x.duyet = 'PHAT_HANH' or x.sx_truoc)));

  with b as materialized (select * from public.sx_buoc(ma)),
  -- theo LSX · chi tiết · nhà máy (plant null = toàn lệnh, mỗi chi tiết đếm một lần)
  it as (
    select b.lsx_code as code, b.plant, b.item_id, max(b.kl) as kl, sum(b.cum) as cum, sum(b.req) as req,
           sum(b.h * b.cum) as gx, sum(b.h * b.req) as g, count(*) filter (where b.h is null) as thieu_h,
           min(b.gd) filter (where b.cum < b.req and b.gd between 5 and 13) as gd
      from b group by grouping sets ((b.lsx_code, b.plant, b.item_id), (b.lsx_code, b.item_id))),
  s as (
    select it.code, it.plant, count(*) as n, min(it.gd) as gd,
           coalesce(sum(it.kl), 0) as kg, coalesce(round(sum(it.kl * it.cum / nullif(it.req, 0)), 3), 0) as kg_xong,
           count(*) filter (where it.kl is null) as thieu_kg,
           coalesce(sum(it.g), 0) as gio, coalesce(sum(it.gx), 0) as gio_xong, sum(it.thieu_h) as thieu_gio,
           sum(it.req) as luot, sum(it.cum) as luot_xong
      from it group by it.code, it.plant),
  j as (
    select s.code, s.plant, s.n, s.gd, jsonb_build_object('kg', s.kg, 'kg_xong', s.kg_xong, 'thieu_kg', s.thieu_kg,
             'gio', s.gio, 'gio_xong', s.gio_xong, 'thieu_gio', s.thieu_gio, 'luot', s.luot, 'luot_xong', s.luot_xong, 'gd', s.gd) as so
      from s),
  x as (
    select p.code, p.plant, p.order_name, p.line, p.kind, p.due_date, g.pct, g.delay, g.tt,
           array(select distinct u from unnest(array[p.plant] || array(select j.plant from j where j.code = p.code and j.plant is not null)) u) as nms
      from public.lsx_plan p join public.lsx_gon(ma) g on g.code = p.code
     where g.tt <> 'HOAN_THANH'),
  cho as (
    select h.item_id, h.to_stage, h.to_visit, sum(h.pend) as pend from public.handover h where h.pend > 0 group by 1, 2, 3),
  t as (
    select b.stage, b.plant, b.gd, b.kl, b.req, b.h,
           least(coalesce(c.pend, 0), greatest(b.req - b.cum, 0)) as nhan,
           greatest(b.prev - b.cum - coalesce(c.pend, 0), 0) as cho
      from b
      join x on x.code = b.lsx_code and x.tt <> 'DUNG'
      left join cho c on c.item_id = b.item_id and c.to_stage = b.stage and c.to_visit = b.visit
     where b.cum < b.req and b.plant = any(nm)),
  q as (
    select t.stage, t.plant, max(t.gd) as gd,
           count(*) filter (where t.cho > 0) as cho_luot, coalesce(round(sum(t.kl * t.cho / t.req), 3), 0) as cho_kg,
           count(*) filter (where t.cho > 0 and t.kl is null) as cho_thieu_kg,
           count(*) filter (where t.nhan > 0) as nhan_luot, coalesce(round(sum(t.kl * t.nhan / t.req), 3), 0) as nhan_kg,
           count(*) filter (where t.nhan > 0 and t.kl is null) as nhan_thieu_kg,
           coalesce(sum(t.h * (t.cho + t.nhan)), 0) as gio,
           count(*) filter (where t.cho + t.nhan > 0 and t.h is null) as thieu_gio
      from t group by t.stage, t.plant
    having count(*) filter (where t.cho > 0 or t.nhan > 0) > 0)
  select jsonb_build_object(
    'today', public.v8_today(),
    'ds', coalesce((select jsonb_agg(jsonb_build_object(
              'code', x.code, 'plant', x.plant, 'order_name', x.order_name, 'kind', x.kind,
              'tt', case when x.tt = 'DUNG' then 'DUNG' else 'CHAY' end, 'delay', x.delay, 'due', x.due_date, 'pct_kh', x.pct,
              'xem', x.plant = any(nm),
              'n_items', coalesce(a.n, 0), 'tong', a.so,
              'nm', coalesce((select jsonb_object_agg(u.p, coalesce(j.so, '{}'::jsonb))
                        from unnest(x.nms) u(p) left join j on j.code = x.code and j.plant = u.p where u.p = any(nm)), '{}'::jsonb))
            order by x.delay = 'TRE' desc nulls last, x.due_date nulls last, x.code)
          from x left join j a on a.code = x.code and a.plant is null
         where x.plant = any(nm) or x.nms && nm), '[]'::jsonb),
    'buoc', coalesce((select jsonb_agg(jsonb_build_object(
              'stage', q.stage, 'plant', q.plant, 'xuong', public.dq_xuong(q.stage), 'gd', q.gd,
              'cho_luot', q.cho_luot, 'cho_kg', q.cho_kg, 'cho_thieu_kg', q.cho_thieu_kg,
              'nhan_luot', q.nhan_luot, 'nhan_kg', q.nhan_kg, 'nhan_thieu_kg', q.nhan_thieu_kg,
              'gio', q.gio, 'thieu_gio', q.thieu_gio, 'nang_luc', c.hours_week)
            order by q.plant, coalesce(q.gd, 99), q.stage)
          from q left join public.stage_cap c on c.stage = q.stage), '[]'::jsonb),
    'gd', (select jsonb_agg(jsonb_build_object('id', k.id, 'ten', k.ten) order by k.id) from public.kh_gd k where not k.chuan_bi))
  into res;
  return res;
end $$;

-- "Chi tiết cản tiến độ" của một LSX: chỉ các ngoại lệ, chi tiết chạy bình thường không liệt kê
create or replace function public.sx_can_tien_do(p_code text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare x public.lsx_plan; td date := public.v8_today(); n int; res jsonb; dong boolean; han date;
begin
  perform public.lsx_need('lsx.x');
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code);
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy LSX %', p_code; end if;
  n := coalesce((select (value ->> 'cho_nhan_ngay')::int from public.app_settings where key = 'sx_rules'), 2);
  dong := x.status in ('HUY', 'HOAN_THANH');
  han := x.due_date;

  with b as materialized (select * from public.sx_buoc(array[x.code]) where not dong),
  i as materialized (
    select i.id, i.item_no, i.part_code, i.part_name, i.parent_id, i.due_dates,
           coalesce(i.delivery_date, (select k.due from public.lsx_po_line k where k.lsx_code = x.code and k.line_id = i.po_line_id), han) as due
      from public.items i where i.lsx = x.code and i.cancel_at is null and i.qty_required > 0 and not dong),
  -- công đoạn trễ đầu tiên của từng chi tiết
  tre as (
    select distinct on (b.item_id) b.item_id, b.stage, b.req - b.cum as thieu, b.req,
           coalesce(case when i.due_dates ? b.stage then public.v8_date(i.due_dates ->> b.stage) end, i.due) as due
      from b join i on i.id = b.item_id
     where b.cum < b.req and coalesce(case when i.due_dates ? b.stage then public.v8_date(i.due_dates ->> b.stage) end, i.due) < td
     order by b.item_id, b.k),
  -- chi tiết xong để ghép: mọi bước thuộc giai đoạn sản xuất đã đủ (bước kho không tính)
  xong as (
    select i.id, not exists (select 1 from b where b.item_id = i.id and b.gd is not null and b.cum < b.req) as ok from i),
  -- cụm có bước Hàn / Lắp ráp chưa xong
  cum as (
    select distinct on (b.item_id) b.item_id, b.stage, b.cum as da_lam
      from b where b.gd in (8, 11) and b.cum < b.req order by b.item_id, b.k),
  -- cụm đang đứng: còn chi tiết con chưa xong, và (đã có con xong đang chờ, hoặc đã làm dở, hoặc đã tới ngày bắt đầu / quá hạn)
  chan as (
    select c.item_id, c.stage from cum c join i p on p.id = c.item_id
     where exists (select 1 from i k join xong z on z.id = k.id where k.parent_id = c.item_id and not z.ok)
       and (exists (select 1 from i k join xong z on z.id = k.id where k.parent_id = c.item_id and z.ok)
            or c.da_lam > 0 or p.due < td
            or exists (select 1 from public.lsx_lich l where l.lsx_code = x.code and l.stage = c.stage and l.start_date <= td)))
  select jsonb_build_object(
    'ngay_cho_nhan', n,
    'tre', coalesce((select jsonb_agg(jsonb_build_object('item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
              'stage', tre.stage, 'thieu', tre.thieu, 'req', tre.req, 'due', tre.due, 'ngay_tre', td - tre.due) order by tre.due, i.item_no)
            from tre join i on i.id = tre.item_id), '[]'::jsonb),
    'chan', coalesce((select jsonb_agg(jsonb_build_object('item_no', p.item_no, 'part_code', p.part_code, 'part_name', p.part_name, 'stage', chan.stage,
              'thieu', (select jsonb_agg(jsonb_build_object('item_no', k.item_no, 'part_code', k.part_code, 'part_name', k.part_name,
                          'stage', s.stage, 'con', s.req - s.cum) order by k.item_no)
                        from i k
                        cross join lateral (select b.stage, b.req, b.cum from b where b.item_id = k.id and b.gd is not null and b.cum < b.req
                                             order by b.k limit 1) s
                        where k.parent_id = chan.item_id)) order by p.item_no)
            from chan join i p on p.id = chan.item_id), '[]'::jsonb),
    'cho_nhan', coalesce((select jsonb_agg(jsonb_build_object('item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
              'from', h.from_stage, 'to', h.to_stage, 'qty', h.pend, 'ngay', td - (h.created_at at time zone 'Asia/Ho_Chi_Minh')::date)
              order by h.created_at, i.item_no)
            from public.handover h join i on i.id = h.item_id
           where h.pend > 0 and td - (h.created_at at time zone 'Asia/Ho_Chi_Minh')::date > n
             and exists (select 1 from b where b.item_id = h.item_id and b.stage = h.to_stage and b.visit = h.to_visit and b.cum < b.req)), '[]'::jsonb),
    'f', coalesce((select jsonb_agg(jsonb_build_object('code', f.lsx_code, 'item_no', f.item_no, 'part_code', f.part_code, 'part_name', f.part_name,
              'qty', f.qty, 'stage', f.stage_gay, 'cach', f.cach, 'ngay_can', f.ngay_can) order by f.ngay_can nulls last, f.lsx_code)
            from public.lsx_f f join public.lsx_plan y on y.code = f.lsx_code
           where f.origin_code = x.code and f.bu_at is null and y.status not in ('HUY', 'HOAN_THANH')), '[]'::jsonb))
  into res;
  return res;
end $$;

revoke all on function public.sx_buoc(text[]), public.sx_gd(text) from public, anon, authenticated;
revoke all on function public.sx_tong_quan(), public.sx_can_tien_do(text), public.sx_rules_get(), public.sx_rules_put(int) from public, anon;
grant execute on function public.sx_tong_quan(), public.sx_can_tien_do(text), public.sx_rules_get(), public.sx_rules_put(int) to authenticated;

insert into public.app_migrations (version, name) values ('0057', 'Tổng quan sản xuất 3 tầng') on conflict (version) do nothing;
notify pgrst, 'reload schema';
