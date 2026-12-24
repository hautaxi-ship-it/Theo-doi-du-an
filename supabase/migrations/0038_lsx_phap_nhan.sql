-- =====================================================================
-- 0038_lsx_phap_nhan.sql · PO "NM đầu mối chỉ đứng pháp nhân" và LSX (quy tắc mục 10.19)
--  - LSX của PO này không mang mã nhà máy pháp nhân; bắt buộc chọn nhà máy sản xuất.
--  - Một hạng mục PO chỉ do LSX của MỘT nhà máy sản xuất; nhà máy cùng làm nhận IO gia công.
--  - LSX nguồn PO không chọn nhà máy thì mang mã nhà máy chủ trì PO.
--  - lsx_plan_list trả thêm cho_io; po_chuoi(p_id): nhà máy cùng làm theo từng LSX.
-- Chạy lại được nhiều lần.
-- =====================================================================
do $m0038$
begin
if not exists (select 1 from public.app_migrations where version = '0037') then raise exception 'Chạy 0037 trước'; end if;
end $m0038$;

create or replace function public.lsx_create(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r jsonb; pon text; n int; w jsonb; src_ text; kd text; x_ public.po;
begin
  perform public.perm_need('data.t');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if not public.has_perm('import') then raise exception 'Bạn chưa được cấp quyền tạo / nhập lệnh sản xuất'; end if;
  src_ := coalesce(nullif(upper(public.v8_trim(p ->> 'src')), ''), 'PO');
  kd := upper(public.v8_trim(p ->> 'kind'));
  if src_ = 'PO' and kd <> 'F' then
    if jsonb_typeof(p -> 'lines') is distinct from 'array' or jsonb_array_length(p -> 'lines') = 0 then
      raise exception 'Nguồn PO khách hàng: bắt buộc nhập số PO bằng cách chọn PO đã nhập và các hạng mục của PO đó';
    end if;
    select count(distinct l.po_id), max(x.po_no) into n, pon
      from jsonb_array_elements(p -> 'lines') e join public.po_line l on l.id = (e ->> 'line_id')::bigint join public.po x on x.id = l.po_id;
    if n <> 1 then raise exception 'Chọn hạng mục của đúng một PO'; end if;
    if public.v8_trim(p ->> 'po') <> '' and lower(public.v8_trim(p ->> 'po')) <> lower(btrim(pon)) then
      raise exception 'Số PO nhập vào không khớp với hạng mục đã chọn (PO %)', pon;
    end if;
    select x.* into x_ from public.po_line l join public.po x on x.id = l.po_id where l.id = (p -> 'lines' -> 0 ->> 'line_id')::bigint;
    if public.v8_trim(p ->> 'plant') = '' then                            -- mặc định mang mã nhà máy chủ trì PO
      if x_.chi_phap_nhan then
        raise exception 'PO %: % chỉ đứng pháp nhân, hãy chọn nhà máy sản xuất cho LSX', x_.po_no, x_.plant;
      end if;
      p := p || jsonb_build_object('plant', x_.plant);
    end if;
    r := public.lsx_issue(p || jsonb_build_object('po', pon), null, auth.uid(), public.cfg_me());
    update public.lsx_plan set po_id = (select po_id from public.po_line where id = (p -> 'lines' -> 0 ->> 'line_id')::bigint) where code = r ->> 'code';
    w := public.lsx_lines_write(r ->> 'code', p -> 'lines');
    return r || jsonb_build_object('warnings', w -> 'warnings');
  end if;
  return public.lsx_issue(p, null, auth.uid(), public.cfg_me());
end $$;

create or replace function public.lsx_plan_list(p_q text default null, p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare q text := '%' || lower(public.v8_trim(p_q)) || '%';
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.yyyymm desc, z.seq desc) from (
    select x.code, x.yyyymm, x.seq, x.plant, x.line, x.kind, x.po, x.order_name, x.origin_code, x.status, x.created_at, x.created_name,
           x.src, x.req_no, x.req_approver, x.req_date, x.req_file, x.purpose, x.note,
           pr.decided_name as approved_name, pr.decided_at as approved_at,
           -- PO "chỉ đứng pháp nhân": LSX chờ IO của nhà máy pháp nhân (tới khi có phân hệ IO)
           (select o.plant from public.po o where o.id = x.po_id and o.chi_phap_nhan and x.status <> 'HUY' and x.kind <> 'F') as cho_io,
           (select count(*) from public.lsx_src_log l where l.lsx_code = x.code and l.action = 'GAN_PO') as n_po_changes,
           (select count(*) from public.items i where i.lsx = x.code and i.cancel_at is null) as n_items,
           (select s.pct from public.lsx_summary s where s.lsx = x.code) as pct
      from public.lsx_plan x
      left join public.lsx_proposal pr on pr.id = x.proposal_id
     where p_q is null or public.v8_trim(p_q) = ''
        or lower(x.code || ' ' || x.po || ' ' || x.order_name || ' ' || coalesce(x.req_no, '') || ' ' || coalesce(x.purpose, '')) like q
     order by x.yyyymm desc, x.seq desc
     limit least(greatest(coalesce(p_limit, 200), 1), 500)) z), '[]'::jsonb);
end $$;

create or replace function public.lsx_phap_nhan_chk() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.po;
begin
  if new.status <> 'HUY' and new.po_id is not null then
    select * into x from public.po where id = new.po_id;
    if x.chi_phap_nhan and new.plant = x.plant then
      raise exception 'PO %: % chỉ đứng pháp nhân, LSX phải mở tại nhà máy sản xuất (không phải %)', x.po_no, x.plant, x.plant;
    end if;
  end if;
  return new;
end $$;
-- tên "zz_" để chạy sau lsx_plan_po_match (trigger cùng thời điểm chạy theo thứ tự tên)
drop trigger if exists zz_lsx_phap_nhan on public.lsx_plan;
create trigger zz_lsx_phap_nhan before insert or update of po, po_id, plant, status on public.lsx_plan
  for each row execute function public.lsx_phap_nhan_chk();

create or replace function public.lsx_po_line_nm_chk() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare y public.lsx_plan; khac text; ten text;
begin
  select * into y from public.lsx_plan where code = new.lsx_code;
  if y.kind = 'F' or not exists (select 1 from public.po_line l join public.po x on x.id = l.po_id where l.id = new.line_id and x.chi_phap_nhan) then
    return new;
  end if;
  select z.plant into khac from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code
   where k.line_id = new.line_id and z.status <> 'HUY' and z.kind <> 'F' and z.plant <> y.plant limit 1;
  if khac is not null then
    select name into ten from public.po_line where id = new.line_id;
    raise exception 'Hạng mục “%” đã có LSX của %: mỗi hạng mục do một nhà máy sản xuất chính, nhà máy cùng làm nhận IO gia công', ten, khac;
  end if;
  return new;
end $$;
drop trigger if exists zz_lsx_po_line_nm on public.lsx_po_line;
create trigger zz_lsx_po_line_nm before insert or update on public.lsx_po_line for each row execute function public.lsx_po_line_nm_chk();

-- đánh dấu "chỉ đứng pháp nhân" cho PO đã có LSX trái quy tắc thì từ chối
create or replace function public.po_phap_nhan_chk() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare c text;
begin
  if not new.chi_phap_nhan then return new; end if;
  select code into c from public.lsx_plan where po_id = new.id and status <> 'HUY' and plant = new.plant limit 1;
  if c is not null then
    raise exception 'Không đánh dấu “chỉ đứng pháp nhân” được: PO đã có LSX % mang mã %', c, new.plant;
  end if;
  if exists (select 1 from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code join public.po_line l on l.id = k.line_id
              where l.po_id = new.id and z.status <> 'HUY' and z.kind <> 'F' group by k.line_id having count(distinct z.plant) > 1) then
    raise exception 'Không đánh dấu “chỉ đứng pháp nhân” được: có hạng mục đang có LSX ở nhiều nhà máy';
  end if;
  return new;
end $$;
drop trigger if exists zz_po_phap_nhan on public.po;
create trigger zz_po_phap_nhan before update of chi_phap_nhan, plant on public.po for each row execute function public.po_phap_nhan_chk();

create or replace function public.po_chuoi(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare x public.po;
begin
  perform public.dh_need('po.x');
  select * into x from public.po where id = p_id;
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy PO'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('code', y.code,
      'co', coalesce((select jsonb_agg(distinct sp.plant) from public.items i
                 cross join lateral jsonb_array_elements_text(case when jsonb_typeof(i.steps) = 'array' then i.steps else '[]'::jsonb end) t(stage)
                 cross join lateral public.stage_plant(t.stage) sp
                where i.lsx = y.code and i.cancel_at is null and sp.plant is not null and sp.plant <> y.plant), '[]'::jsonb))
      order by y.yyyymm, y.seq) from public.lsx_plan y where y.po_id = p_id and y.status <> 'HUY' and y.kind <> 'F'), '[]'::jsonb);
end $$;

do $g$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
            and p.proname in ('lsx_create', 'lsx_plan_list', 'po_chuoi', 'lsx_phap_nhan_chk', 'lsx_po_line_nm_chk', 'po_phap_nhan_chk') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('lsx_create', 'lsx_plan_list', 'po_chuoi') loop
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;

insert into public.app_migrations (version, name) values ('0038', 'lsx_po_phap_nhan') on conflict (version) do nothing;
notify pgrst, 'reload schema';
