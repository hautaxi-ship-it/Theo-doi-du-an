-- =====================================================================
-- 0017_qc_chi_phi · Baocaotiendo SG · 18/12/2026. Chạy SAU 0016_v22. Một giao dịch, chạy lại an toàn.
-- A. Kiểm soát chất lượng: Chi phí (vnđ) khi Xác nhận đã sửa đạt / Loại bỏ (phế), không bắt buộc. Hoàn tác thì xóa chi phí.
--    qc_ticket.cost; qc_resolve thêm p_cost; qc_row / qc_snap / qc_export trả cost; qc_kpi thêm c_fixed, c_scrap, c_total, n_cost
--    (theo ngày xử lý trong kỳ, như số phiếu Đã sửa đạt / Loại bỏ).
-- B. Nesting: nest_imp(lsx[]) = thời điểm import chi tiết gần nhất của từng LSX (nhãn “Mới” ở tab Nesting).
-- =====================================================================
do $mig$
declare v text := '0017'; nm text := 'qc_chi_phi'; old text;
  b text := $m0017$
do $$ begin
  if to_regprocedure('public.nest_xrows(text[], text[], text, int)') is null
     or to_regprocedure('public.qc_resolve(bigint, text, text)') is null and to_regprocedure('public.qc_resolve(bigint, text, text, numeric)') is null then
    raise exception 'Thiếu 0016_v22: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- A. Chi phí xử lý phiếu lỗi
-- ---------------------------------------------------------------------------------------------------------------------
alter table public.qc_ticket add column if not exists cost numeric(15,0);
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'qc_ticket_cost_chk' and conrelid = 'public.qc_ticket'::regclass) then
    alter table public.qc_ticket add constraint qc_ticket_cost_chk check (cost is null or cost between 0 and 999999999999);
  end if;
end $$;
comment on column public.qc_ticket.cost is 'Chi phí xử lý (vnđ): sửa (fixed) hoặc phế (scrap). Null = không nhập. Hoàn tác thì xóa.';

create or replace function public.qc_snap(t public.qc_ticket) returns jsonb
language sql stable as $$
  select jsonb_build_object('status', t.status, 'qty', t.qty, 'q_free', t.q_free, 'q_ho', t.q_ho, 'dtype', t.dtype, 'note', t.note,
                            'files', jsonb_array_length(t.files), 'cost', t.cost)
$$;

create or replace function public.qc_row(t public.qc_ticket) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', t.id, 'lsx', t.lsx, 'po', t.po, 'item_no', t.item_no, 'part_code', t.part_code, 'part_name', t.part_name,
    'req', t.req, 'item_id', t.item_id, 'stage', t.stage, 'visit', t.visit, 'qty', t.qty, 'q_free', t.q_free, 'q_ho', t.q_ho,
    'dtype', t.dtype, 'note', t.note, 'status', t.status, 'status_text', public.qc_st_text(t.status), 'n_files', jsonb_array_length(t.files),
    'created_name', t.created_name, 'created_at', t.created_at, 'closed_name', t.closed_name, 'closed_at', t.closed_at, 'close_note', t.close_note,
    'cost', t.cost, 'can_edit', public.qc_can_edit(t.stage))
$$;

-- Chi phí nhập: null / '' = không nhập; số nguyên vnđ từ 0 đến 999.999.999.999
create or replace function public.qc_cost(p numeric) returns numeric
language plpgsql immutable as $$
begin
  if p is null then return null; end if;
  if p < 0 then raise exception 'Chi phí không được âm'; end if;
  if p > 999999999999 then raise exception 'Chi phí quá lớn (tối đa 999.999.999.999 vnđ)'; end if;
  return round(p);
end $$;

-- Xử lý: 'fixed' (Đã sửa đạt: khôi phục số đã trừ) | 'scrap' (Loại bỏ: giữ số đã trừ). p_cost: chi phí (vnđ), không bắt buộc.
drop function if exists public.qc_resolve(bigint, text, text);
create or replace function public.qc_resolve(p_id bigint, p_action text, p_reason text, p_cost numeric default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare t public.qc_ticket; b jsonb; rs text; r jsonb; mv jsonb := null; c numeric;
begin
  if p_action not in ('fixed', 'scrap') then raise exception 'Thao tác không hợp lệ (chỉ fixed hoặc scrap)'; end if;
  t := public.qc_lock(p_id);
  rs := public.qc_need_reason(p_reason);
  c := public.qc_cost(p_cost);
  if t.status <> 'open' then raise exception 'Phiếu đã %: không xử lý lại được (hoàn tác trước nếu cần)', lower(public.qc_st_text(t.status)); end if;
  b := public.qc_snap(t);
  if p_action = 'fixed' then
    if t.item_id is null then raise exception 'Chi tiết đã bị xóa hoặc đã chuyển vào Lịch sử: không khôi phục số lượng được. Dùng “Loại bỏ (phế)”.'; end if;
    r := public.qc_give(t.item_id, t.stage, t.visit, t.q_free, t.q_ho, t.id);
    mv := r -> 'moves';
  end if;
  update public.qc_ticket set status = p_action, closed_by = auth.uid(), closed_name = public.v81_uname(auth.uid()), closed_at = now(),
         close_note = rs, cost = c, updated_at = now() where id = t.id returning * into t;
  perform public.qc_log_add(t.id, p_action, rs, b, public.qc_snap(t), mv);
  return jsonb_build_object('ticket', public.qc_row(t), 'moves', mv);
end $$;
revoke all on function public.qc_resolve(bigint, text, text, numeric) from public, anon;
grant execute on function public.qc_resolve(bigint, text, text, numeric) to authenticated;
revoke all on function public.qc_cost(numeric) from public, anon, authenticated;

-- Hoàn tác: Đã sửa đạt / Loại bỏ → Đang mở, xóa chi phí
create or replace function public.qc_undo(p_id bigint, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare t public.qc_ticket; b jsonb; rs text; r jsonb; mv jsonb := null; prev text;
begin
  t := public.qc_lock(p_id);
  rs := public.qc_need_reason(p_reason);
  if t.status not in ('fixed', 'scrap') then raise exception 'Chỉ hoàn tác được phiếu Đã sửa đạt hoặc Loại bỏ (phiếu này: %)', public.qc_st_text(t.status); end if;
  b := public.qc_snap(t); prev := t.status;
  if t.status = 'fixed' then
    if t.item_id is null then raise exception 'Chi tiết đã bị xóa hoặc đã chuyển vào Lịch sử: không trừ lại số lượng được'; end if;
    r := public.qc_take(t.item_id, t.stage, t.visit, t.qty, t.id);
    t.q_free := (r ->> 'free')::numeric; t.q_ho := (r ->> 'ho')::numeric; mv := r -> 'moves';
  end if;
  update public.qc_ticket set status = 'open', q_free = t.q_free, q_ho = t.q_ho, closed_by = null, closed_name = null, closed_at = null,
         close_note = null, cost = null, updated_at = now() where id = t.id returning * into t;
  perform public.qc_log_add(t.id, 'undo', rs, b || jsonb_build_object('undo', prev), public.qc_snap(t), mv);
  return jsonb_build_object('ticket', public.qc_row(t), 'moves', mv);
end $$;

-- KPI theo kỳ: thêm chi phí sửa / phế (theo ngày xử lý trong kỳ)
create or replace function public.qc_kpi(p_f jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare f public.qc_flt; a timestamptz; b timestamptz; res jsonb; outq numeric; defq numeric;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  f := public.qc_f(coalesce(p_f, '{}'::jsonb) - 'st' - 'f_lsx' - 'q');
  a := coalesce(f.d1, now() - interval '30 days'); b := coalesce(f.d2, now() + interval '1 minute');
  select coalesce(sum(p.qty), 0) into outq from public.progress p
   where p.qty > 0 and p.created_at >= a and p.created_at < b
     and (f.allv or p.stage = any(f.sc)) and (f.stg is null or p.stage = any(f.stg));
  with v as materialized (
    select t.* from public.qc_ticket t where (f.allv or t.stage = any(f.sc)) and (f.stg is null or t.stage = any(f.stg)) and t.status <> 'deleted'
  ), p as materialized (select * from v where v.created_at >= a and v.created_at < b),
     c as materialized (select * from v where v.status in ('fixed', 'scrap') and v.closed_at >= a and v.closed_at < b)
  select jsonb_build_object(
    'open', (select count(*) from v where status = 'open'),
    'q_open', (select coalesce(sum(qty), 0) from v where status = 'open'),
    'fixed', (select count(*) from c where status = 'fixed'),
    'q_fixed', (select coalesce(sum(qty), 0) from c where status = 'fixed'),
    'scrap', (select count(*) from c where status = 'scrap'),
    'q_scrap', (select coalesce(sum(qty), 0) from c where status = 'scrap'),
    'c_fixed', (select coalesce(sum(cost), 0) from c where status = 'fixed'),
    'c_scrap', (select coalesce(sum(cost), 0) from c where status = 'scrap'),
    'c_total', (select coalesce(sum(cost), 0) from c),
    'n_cost', (select count(*) from c where cost is not null),
    'n_period', (select count(*) from p), 'q_period', (select coalesce(sum(qty), 0) from p),
    'top_stage', coalesce((select jsonb_agg(jsonb_build_object('k', stage, 'n', n, 'q', q) order by q desc, n desc, stage)
                             from (select stage, count(*) as n, sum(qty) as q from p group by stage order by 3 desc, 2 desc, 1 limit 5) z), '[]'::jsonb),
    'top_type', coalesce((select jsonb_agg(jsonb_build_object('k', dtype, 'n', n, 'q', q) order by q desc, n desc, dtype)
                            from (select dtype, count(*) as n, sum(qty) as q from p group by dtype order by 3 desc, 2 desc, 1 limit 5) z), '[]'::jsonb))
    into res;
  defq := (res ->> 'q_period')::numeric;
  return res || jsonb_build_object('out_qty', outq, 'rate', case when outq > 0 then round(defq * 100 / outq, 2) end,
                                   'from', a, 'to', b);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- B. Nesting: thời điểm import gần nhất theo LSX (trong công đoạn được xem)
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.nest_imp(p_lsx text[]) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare sc text[]; r jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_tab() then raise exception 'Bạn chưa được cấp quyền mở tab Nesting. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if p_lsx is null or cardinality(p_lsx) = 0 then return '{}'::jsonb; end if;
  if cardinality(p_lsx) > 1000 then raise exception 'Mỗi lần tối đa 1.000 LSX (đang gửi % LSX)', cardinality(p_lsx); end if;
  sc := public.nest_scope();
  select coalesce(jsonb_object_agg(z.lsx, jsonb_build_object('at', z.at, 'who', z.who, 'n', z.n)), '{}'::jsonb) into r
    from (select distinct on (i.lsx) i.lsx, coalesce(i.imp_at, i.created_at) as at, coalesce(nullif(i.imp_name, ''), '') as who,
                 count(*) over (partition by i.lsx) as n
            from public.items i
           where i.lsx = any(p_lsx)
             and exists (select 1 from public.v8_steps(i.steps) x where x.stage = any(sc))
           order by i.lsx, coalesce(i.imp_at, i.created_at) desc nulls last) z;
  return r;
end $$;
revoke all on function public.nest_imp(text[]) from public, anon;
grant execute on function public.nest_imp(text[]) to authenticated;

notify pgrst, 'reload schema';
$m0017$;
begin
  if to_regclass('public.app_migrations') is null then raise exception 'Chưa có bảng app_migrations: chạy 0000_baseline.sql trước'; end if;
  perform pg_advisory_xact_lock(hashtext('public.app_migrations'));
  select m.checksum into old from public.app_migrations m where m.version = v;
  if found then
    raise notice 'Bỏ qua % (%): đã chạy%', v, nm,
      case when old is distinct from md5(b) and old <> 'baseline' then ' — LƯU Ý: nội dung khác bản đã chạy' else '' end;
    return;
  end if;
  execute b;
  insert into public.app_migrations (version, name, checksum) values (v, nm, md5(b));
  raise notice 'Đã chạy % (%)', v, nm;
end $mig$;
