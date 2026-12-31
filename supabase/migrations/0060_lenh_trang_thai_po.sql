-- =====================================================================
-- 0060 · Trang Tiến độ SX dùng trạng thái và cột PO như Kế hoạch & LSX
--  - lsx_po_nhan: chữ ở cột PO (“Gom n PO”, “Theo dự báo”, số PO) kèm danh sách PO
--  - lsx_in_chan: lý do chưa được in nhãn (cùng điều kiện chặn quét 0040: chưa phát hành và chưa cho sản xuất trước)
--  - lsx_plan_list trả trạng thái mới (lsx_tt qua lsx_gon), PO, lý do chặn; lọc theo phạm vi nhà máy
--  - qr_log_add từ chối LSX chưa phát hành; bc_tien_do ghi cột PO theo cùng cách
-- =====================================================================
do $mig$
declare v text := '0060'; nm text := 'lenh_trang_thai_po'; old record; ck text; def text;
  b text := $m0060$
create or replace function public.lsx_po_nhan(x public.lsx_plan) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with p as (
    select distinct o.po_no from public.lsx_po_line k join public.po_line l on l.id = k.line_id join public.po o on o.id = l.po_id
     where k.lsx_code = x.code)
  select jsonb_build_object(
    'pos', coalesce(jsonb_agg(p.po_no order by p.po_no), '[]'::jsonb),
    'po_nhan', case when x.src = 'DU_BAO' then 'Theo dự báo'
                    when x.gom and count(p.po_no) > 0 then 'Gom ' || count(p.po_no) || ' PO'
                    when x.gom then 'Chưa phân bổ'
                    else coalesce(nullif(x.po, ''), min(p.po_no), 'Chưa gắn PO') end)
    from p
$$;

create or replace function public.lsx_in_chan(x public.lsx_plan) returns text
language sql immutable as $$
  select case when x.duyet = 'PHAT_HANH' or x.sx_truoc then null
              else 'LSX ' || x.code || case when x.duyet = 'NHAP' then ' đang ở Nháp' else ' đang chờ duyệt' end
                   || ', chưa phát hành (cần TP kế hoạch duyệt hoặc “Cho phép sản xuất trước”)' end
$$;

-- thông tin theo mã cho danh sách chi tiết (trạng thái, cột PO, lý do chặn in)
create or replace function public.lsx_in_tt(p_codes text[]) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return coalesce((select jsonb_object_agg(x.code, public.lsx_po_nhan(x) || jsonb_build_object('tt', g.tt, 'chan', public.lsx_in_chan(x)))
                     from public.lsx_plan x join public.lsx_gon(p_codes) g on g.code = x.code
                    where public.nm_ok(x.plant)), '{}'::jsonb);
end $$;

create or replace function public.lsx_plan_list(p_q text default null, p_limit integer default 200) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare q text := '%' || lower(public.v8_trim(p_q)) || '%'; ds text[]; nms text[]; res jsonb;
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  nms := public.nm_duoc();
  ds := array(
    select x.code from public.lsx_plan x
     where x.plant = any(nms)
       and (p_q is null or public.v8_trim(p_q) = ''
            or lower(x.code || ' ' || x.po || ' ' || x.order_name || ' ' || coalesce(x.req_no, '') || ' ' || coalesce(x.purpose, '')) like q
            or exists (select 1 from public.lsx_po_line k join public.po_line l on l.id = k.line_id join public.po o on o.id = l.po_id
                        where k.lsx_code = x.code and lower(o.po_no) like q))
     order by x.yyyymm desc, x.seq desc
     limit least(greatest(coalesce(p_limit, 200), 1), 500));
  select coalesce(jsonb_agg(to_jsonb(z) order by z.yyyymm desc, z.seq desc), '[]'::jsonb) into res from (
    select x.code, x.yyyymm, x.seq, x.plant, x.line, x.kind, x.po, x.order_name, x.origin_code, x.status, x.created_at, x.created_name,
           x.src, x.req_no, x.req_approver, x.req_date, x.req_file, x.purpose, x.note,
           pr.decided_name as approved_name, pr.decided_at as approved_at,
           (select o.plant from public.po o where o.id = x.po_id and o.chi_phap_nhan and x.status <> 'HUY' and x.kind <> 'F') as cho_io,
           (select count(*) from public.lsx_src_log l where l.lsx_code = x.code and l.action = 'GAN_PO') as n_po_changes,
           g.n_items, g.pct, g.tt, x.gom, x.sx_truoc, public.lsx_in_chan(x) as chan,
           j.n ->> 'po_nhan' as po_nhan, j.n -> 'pos' as pos
      from public.lsx_plan x
      join public.lsx_gon(ds) g on g.code = x.code
      cross join lateral (select public.lsx_po_nhan(x) as n) j
      left join public.lsx_proposal pr on pr.id = x.proposal_id) z;
  return res;
end $$;

revoke all on function public.lsx_po_nhan(public.lsx_plan), public.lsx_in_chan(public.lsx_plan) from public, anon, authenticated;
revoke all on function public.lsx_in_tt(text[]), public.lsx_plan_list(text, integer) from public, anon;
grant execute on function public.lsx_in_tt(text[]), public.lsx_plan_list(text, integer) to authenticated;
  $m0060$;
begin
  if exists (select 1 from public.app_migrations where version = v) then raise notice '% đã chạy, chạy lại phần định nghĩa', v; end if;
  execute b;

  -- vá qr_log_add: từ chối cả lượt in nếu có chi tiết thuộc LSX chưa phát hành
  def := pg_get_functiondef('public.qr_log_add(jsonb)'::regprocedure);
  if position('lsx_in_chan' in def) = 0 then
    ck := '  insert into public.qr_print_log';
    if position(ck in def) = 0 then raise exception 'qr_log_add khác bản mong đợi'; end if;
    def := replace(def, ck, E'  declare c text; begin\n    select public.lsx_in_chan(y) into c from jsonb_array_elements(p_rows) z(x)\n      join public.items i on i.id::text = z.x ->> ''id'' join public.lsx_plan y on y.code = i.lsx\n     where public.lsx_in_chan(y) is not null limit 1;\n    if c is not null then raise exception ''Không in được nhãn: %'', c; end if;\n  end;\n' || ck);
    execute def;
  end if;

  -- vá bc_tien_do: cột PO
  def := pg_get_functiondef('public.bc_tien_do(jsonb)'::regprocedure);
  if position('lsx_po_nhan' in def) = 0 then
    ck := '''po'', x.po)';
    if position(ck in def) = 0 then raise exception 'bc_tien_do khác bản mong đợi'; end if;
    execute replace(def, ck, '''po'', public.lsx_po_nhan(x) ->> ''po_nhan'')');
  end if;

  insert into public.app_migrations (version, name) values (v, nm) on conflict do nothing;
end
$mig$;
notify pgrst, 'reload schema';
