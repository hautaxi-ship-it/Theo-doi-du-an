-- =====================================================================
-- 0039_ke_hoach_lsx.sql · Mốc 5: Kế hoạch & lệnh sản xuất (docs/quy-tac-nghiep-vu.md mục 12)
--  1. Kế hoạch trên LSX: số lượng, ngày bắt đầu, hạn; duyệt phát hành (Nháp → Chờ duyệt → Đã phát hành)
--  2. Đợt sản xuất, lịch công đoạn, thời gian chuẩn, năng lực, đề nghị dừng / tiếp tục / hủy / đổi hạn, nhật ký
--  3. Chặn: phân bổ vượt hạng mục PO; quét tiến độ LSX đang dừng / đã hủy; PO ngoài phạm vi
--  4. Hàm cho màn hình: lsx_bang, lsx_chi_tiet, lsx_po_chon, lsx_tao, lsx_can_tai…
-- Chạy lại được nhiều lần. Không sửa file 0000–0038.
-- =====================================================================
do $m$
begin
if not exists (select 1 from public.app_migrations where version = '0038') then raise exception 'Chạy 0038 trước'; end if;
end $m$;

-- 1. Cột kế hoạch trên lsx_plan ---------------------------------------------------------------------------------------
-- LSX có sẵn trước 0039 coi như đã phát hành; LSX tạo từ nay bắt đầu ở Nháp
alter table public.lsx_plan add column if not exists duyet text not null default 'PHAT_HANH';
alter table public.lsx_plan alter column duyet set default 'NHAP';
alter table public.lsx_plan drop constraint if exists lsx_plan_duyet_chk;
alter table public.lsx_plan add constraint lsx_plan_duyet_chk check (duyet in ('NHAP', 'CHO_DUYET', 'PHAT_HANH'));
alter table public.lsx_plan add column if not exists qty numeric;
alter table public.lsx_plan add column if not exists start_date date;
alter table public.lsx_plan add column if not exists due_date date;
alter table public.lsx_plan add column if not exists submitted_by uuid;
alter table public.lsx_plan add column if not exists submitted_name text;
alter table public.lsx_plan add column if not exists submitted_at timestamptz;
alter table public.lsx_plan add column if not exists approved_by uuid;
alter table public.lsx_plan add column if not exists approved_name text;
alter table public.lsx_plan add column if not exists approved_at timestamptz;
alter table public.lsx_plan add column if not exists reject_reason text;
alter table public.lsx_plan add column if not exists is_demo boolean not null default false;
-- lệnh L chuyển từ lệnh M cũng ghi origin_code; lệnh F vẫn bắt buộc có, lệnh M không có
alter table public.lsx_plan drop constraint if exists lsx_plan_f_origin;
alter table public.lsx_plan add constraint lsx_plan_f_origin check ((kind <> 'F' or origin_code is not null) and (kind <> 'M' or origin_code is null));

-- 2. Bảng mới: chỉ đọc / ghi qua hàm (bật RLS, không policy, không cấp quyền) ------------------------------------------
create table if not exists public.lsx_dot (
  lsx_code   text not null references public.lsx_plan(code) on update cascade on delete cascade,
  no         int not null check (no > 0),
  qty        numeric not null check (qty > 0),
  start_date date not null,
  due_date   date not null,
  primary key (lsx_code, no),
  check (due_date >= start_date)
);
create table if not exists public.lsx_lich (
  lsx_code   text not null references public.lsx_plan(code) on update cascade on delete cascade,
  stage      text not null,
  seq        int not null,
  start_date date not null,
  end_date   date not null,
  manual     boolean not null default false,
  primary key (lsx_code, stage),
  check (end_date >= start_date)
);
create table if not exists public.stage_std (
  stage      text not null,
  line       text not null,
  hours_unit numeric not null check (hours_unit >= 0),
  wait_days  int not null default 0 check (wait_days between 0 and 90),
  updated_at timestamptz not null default now(),
  updated_name text,
  is_demo    boolean not null default false,
  primary key (stage, line)
);
create table if not exists public.stage_cap (
  stage      text primary key,
  hours_week numeric not null check (hours_week >= 0),
  updated_at timestamptz not null default now(),
  updated_name text,
  is_demo    boolean not null default false
);
create table if not exists public.lsx_request (
  id           bigint generated always as identity primary key,
  lsx_code     text not null references public.lsx_plan(code) on update cascade on delete cascade,
  kind         text not null check (kind in ('DUNG', 'TIEP_TUC', 'HUY', 'DOI_HAN')),
  reason       text not null check (btrim(reason) <> ''),
  payload      jsonb not null default '{}',
  status       text not null default 'CHO_DUYET' check (status in ('CHO_DUYET', 'DA_DUYET', 'TU_CHOI')),
  requested_by uuid,
  requested_name text,
  requested_at timestamptz not null default now(),
  decided_by   uuid,
  decided_name text,
  decided_at   timestamptz,
  decide_note  text
);
create index if not exists lsx_request_i on public.lsx_request (lsx_code, status);
create table if not exists public.lsx_log (
  id       bigint generated always as identity primary key,
  lsx_code text not null references public.lsx_plan(code) on update cascade on delete cascade,
  action   text not null,
  detail   text,
  by_id    uuid,
  by_name  text,
  at       timestamptz not null default now()
);
create index if not exists lsx_log_i on public.lsx_log (lsx_code, at);
do $$ declare t text; begin
  foreach t in array array['lsx_dot', 'lsx_lich', 'stage_std', 'stage_cap', 'lsx_request', 'lsx_log'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- 3. Quyền ------------------------------------------------------------------------------------------------------------
-- Mã "xem" của mỗi nhóm phải là <nhóm>.x (perm_eff của hệ thống cũ bỏ quyền nhóm không có .x)
create or replace function public.perm_codes() returns table (o int, code text, label text)
language sql immutable set search_path = public, pg_temp as $$
  select row_number() over ()::int, c, l from (values
    ('ovw.x', 'Tổng quan · Xem'),
    ('rep.x', 'Báo cáo tiến độ · Xem'), ('rep.xl', 'Báo cáo tiến độ · Xuất Excel'),
    ('syn.x', 'Báo cáo đồng bộ · Xem'), ('syn.xl', 'Báo cáo đồng bộ · Xuất Excel'),
    ('his.x', 'Lịch sử · Xem'), ('his.xl', 'Lịch sử · Xuất Excel'),
    ('scan.x', 'Nhập tiến độ · Xem'), ('scan.t', 'Nhập tiến độ · Báo tiến độ'), ('scan.d', 'Nhập tiến độ · Hoàn tác lần báo của mình'),
    ('scan.cg', 'Nhập tiến độ · Nhận / trả chuyển giao'),
    ('data.x', 'Lệnh & In QR · Xem'), ('data.t', 'Lệnh & In QR · Import lệnh'), ('data.s', 'Lệnh & In QR · Sửa chi tiết'), ('data.d', 'Lệnh & In QR · Xóa chi tiết'),
    ('data.huy', 'Lệnh & In QR · Báo hủy / khôi phục'), ('data.qr', 'Lệnh & In QR · In nhãn QR'), ('data.cn', 'Lệnh & In QR · In công nghệ máy'),
    ('data.cfg', 'Lệnh & In QR · Cấu hình công nghệ máy'), ('data.xl', 'Lệnh & In QR · Xuất Excel'),
    ('nest.x', 'Nesting · Xem'), ('nest.xl', 'Nesting · Xuất Excel'),
    ('bom.x', 'Kiểm tra BOM · Xem'),
    ('bb.x', 'Tạo BBGH · Xem'), ('bb.t', 'Tạo BBGH · Lập biên bản'), ('bb.s', 'Tạo BBGH · Sửa biên bản'), ('bb.in', 'Tạo BBGH · In biên bản'),
    ('esign.x', 'Ký E-Sign · Xem'), ('esign.t', 'Ký E-Sign · Tạo hồ sơ'), ('esign.d', 'Ký E-Sign · Hủy hồ sơ'), ('esign.ky', 'Ký E-Sign · Ký / từ chối'),
    ('chk.x', 'Scan kiểm tra · Xem'), ('chk.loi', 'Scan kiểm tra · Ghi lỗi'), ('chk.dat', 'Scan kiểm tra · Ghi đạt'),
    ('qc.x', 'Kiểm soát chất lượng · Xem'), ('qc.t', 'Kiểm soát chất lượng · Ghi lỗi từ lô'), ('qc.s', 'Kiểm soát chất lượng · Sửa phiếu'),
    ('qc.d', 'Kiểm soát chất lượng · Xóa phiếu'), ('qc.xp', 'Kiểm soát chất lượng · Xử lý phiếu'), ('qc.lo', 'Kiểm soát chất lượng · Xác nhận lô đạt'),
    ('qc.ht', 'Kiểm soát chất lượng · Hoàn tác xử lý'), ('qc.xl', 'Kiểm soát chất lượng · Xuất Excel'),
    ('qcat.x', 'Danh mục chất lượng · Xem'), ('qcat.t', 'Danh mục chất lượng · Thêm'), ('qcat.s', 'Danh mục chất lượng · Sửa'), ('qcat.d', 'Danh mục chất lượng · Xóa'),
    ('cat.x', 'Danh mục sản xuất · Xem'), ('cat.t', 'Danh mục sản xuất · Thêm'), ('cat.s', 'Danh mục sản xuất · Sửa'), ('cat.d', 'Danh mục sản xuất · Xóa'),
    ('cat.xl', 'Danh mục sản xuất · Nhập / xuất Excel'),
    ('po.x', 'Đơn hàng · Xem'), ('po.t', 'Đơn hàng · Thêm PO, báo giá, khách hàng'), ('po.s', 'Đơn hàng · Sửa, tạm dừng, hủy, nối LSX'),
    ('po.gia', 'Đơn hàng · Xem giá trị tiền'), ('po.xl', 'Đơn hàng · Nhập / xuất Excel'),
    ('bbgh.x', 'BBGH giao khách · Xem'), ('bbgh.lap', 'BBGH giao khách · Lập'), ('bbgh.kt', 'BBGH giao khách · Kiểm tra'),
    ('bbgh.duyet', 'BBGH giao khách · Duyệt'),
    ('lsx.x', 'Lệnh sản xuất · Xem'), ('lsx.tao', 'Lệnh sản xuất · Tạo, sửa nháp, đề nghị dừng / hủy'),
    ('lsx.duyet', 'Lệnh sản xuất · Duyệt (TP kế hoạch)'), ('lsx.dieu_do', 'Lệnh sản xuất · Điều độ (kéo Gantt, sửa lịch)'),
    ('danhmuc.x', 'Thời gian chuẩn & năng lực · Xem'), ('danhmuc.thoi_gian_chuan', 'Thời gian chuẩn & năng lực · Sửa')) v(c, l)
$$;

-- chỉ cấp lần đầu (để chạy lại không ghi đè chỉnh sửa của quản trị viên)
do $$ declare k text; them text[]; cu text[]; begin
  if exists (select 1 from public.app_migrations where version = '0039') then return; end if;
  update public.role_rights set r = array(select c.code from public.perm_codes() c order by c.o) where cv = 'qt';
  for k, them in select * from (values
      ('kh', '{lsx.x,lsx.tao,lsx.duyet,lsx.dieu_do,danhmuc.x,danhmuc.thoi_gian_chuan}'),
      ('ql', '{lsx.x,lsx.duyet,danhmuc.x}'), ('khdh', '{lsx.x}'), ('kt', '{lsx.x,danhmuc.x}'), ('cn', '{lsx.x,danhmuc.x}')) v(a, b) loop
    select g.r into cu from public.role_rights g where g.cv = k;
    if cu is not null then perform public.perm_role_put(k, cu || them); end if;
  end loop;
end $$;

-- Kiểm quyền chặt
create or replace function public.lsx_need(p_k text) returns void
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  perform public.perm_need(p_k);
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if not public.can_do(p_k) then raise exception 'Bạn chưa được cấp quyền “%”.', public.perm_label(p_k); end if;
end $$;

create or replace function public.lsx_log_add(p_code text, p_action text, p_detail text) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.lsx_log (lsx_code, action, detail, by_id, by_name) values (p_code, p_action, p_detail, auth.uid(), public.cfg_me())
$$;

-- LSX trong phạm vi nhà máy của người dùng (khóa dòng để sửa)
create or replace function public.lsx_lay(p_code text) returns public.lsx_plan
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan;
begin
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code) for update;
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy LSX % trong phạm vi nhà máy của bạn', p_code; end if;
  return x;
end $$;

-- 4. Trigger ----------------------------------------------------------------------------------------------------------
-- Người lập chỉ lập cho nhà máy trong phạm vi; LSX cấp số lúc duyệt đề xuất thì đã phát hành
create or replace function public.lsx_tao_chk() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.nm_ok(new.plant) then raise exception 'Bạn không lập được LSX của nhà máy %', new.plant; end if;
  if new.proposal_id is not null then
    new.duyet := 'PHAT_HANH'; new.approved_by := auth.uid(); new.approved_name := public.cfg_me(); new.approved_at := now();
  end if;
  return new;
end $$;
drop trigger if exists zz_lsx_tao on public.lsx_plan;
create trigger zz_lsx_tao before insert on public.lsx_plan for each row execute function public.lsx_tao_chk();

-- A.3: không phân bổ vượt số lượng hạng mục (mọi LSX chưa hủy, trừ lệnh F); PO ngoài phạm vi chỉ mở cho PO chỉ đứng pháp nhân
create or replace function public.lsx_po_line_max() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare y public.lsx_plan; l public.po_line; o public.po; da numeric;
begin
  select * into y from public.lsx_plan where code = new.lsx_code;
  select * into l from public.po_line where id = new.line_id for update;
  select * into o from public.po where id = l.po_id;
  if not (public.nm_ok(o.plant) or (o.chi_phap_nhan and public.nm_ok(y.plant))) then
    raise exception 'Bạn không có quyền với dữ liệu của nhà máy %', o.plant;
  end if;
  if y.kind = 'F' or y.status = 'HUY' then return new; end if;
  select coalesce(sum(k.qty), 0) into da from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code
   where k.line_id = new.line_id and k.lsx_code <> new.lsx_code and z.status <> 'HUY' and z.kind <> 'F';
  if da + new.qty > l.qty then
    raise exception 'Hạng mục “%”: phân bổ % vượt số lượng còn lại % (PO %, đã có LSX %)', l.name, trim_scale(new.qty), trim_scale(greatest(l.qty - da, 0)), trim_scale(l.qty), trim_scale(da);
  end if;
  return new;
end $$;
drop trigger if exists zz_lsx_po_line_max on public.lsx_po_line;
drop trigger if exists zz_lsx_po_line_vuot on public.lsx_po_line;
create trigger zz_lsx_po_line_vuot before insert or update on public.lsx_po_line for each row execute function public.lsx_po_line_max();

-- B.6: LSX đang dừng / đã hủy không ghi được tiến độ (mọi đường ghi: quét, xác nhận chuyển giao)
create or replace function public.lsx_dung_chan() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare c text; s text;
begin
  if new.qty <= 0 then return new; end if;
  select x.code, x.status into c, s from public.items i join public.lsx_plan x on x.code = i.lsx where i.id = new.item_id;
  if s = 'TAM_DUNG' then raise exception 'LSX % đang dừng, không ghi được tiến độ', c; end if;
  if s = 'HUY' then raise exception 'LSX % đã hủy, không ghi được tiến độ', c; end if;
  return new;
end $$;
drop trigger if exists zz_lsx_dung on public.progress;
create trigger zz_lsx_dung before insert on public.progress for each row execute function public.lsx_dung_chan();

-- 5. Thời gian chuẩn và năng lực --------------------------------------------------------------------------------------
create or replace function public.std_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('danhmuc.x');
  return jsonb_build_object(
    'stages', coalesce((select jsonb_agg(jsonb_build_object('stage', s.name, 'plant', sp.plant, 'workshop', sp.workshop_name,
                  'hours_week', c.hours_week) order by sp.plant nulls last, s.name)
                from public.stages s left join lateral public.stage_plant(s.name) sp on true
                left join public.stage_cap c on c.stage = s.name), '[]'::jsonb),
    'std', coalesce((select jsonb_agg(jsonb_build_object('stage', t.stage, 'line', t.line, 'hours_unit', t.hours_unit, 'wait_days', t.wait_days,
                  'updated_at', t.updated_at, 'updated_name', t.updated_name) order by t.line, t.stage) from public.stage_std t), '[]'::jsonb),
    'lines', to_jsonb(public.lsx_cats()), 'can_edit', public.can_do('danhmuc.thoi_gian_chuan'));
end $$;

-- p = {std: [{stage, line, hours_unit, wait_days}], cap: [{stage, hours_week}]}; giá trị trống = xóa dòng
create or replace function public.std_put(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare e jsonb; st text; ln text; h numeric; w int; n int := 0;
begin
  perform public.lsx_need('danhmuc.thoi_gian_chuan');
  for e in select z from jsonb_array_elements(coalesce(p -> 'std', '[]'::jsonb)) z loop
    st := public.v8_trim(e ->> 'stage'); ln := upper(public.v8_trim(e ->> 'line'));
    if not exists (select 1 from public.stages where name = st) then raise exception 'Công đoạn “%” không có trong danh mục', st; end if;
    if not (ln = any(public.lsx_cats())) then raise exception 'Dòng sản phẩm “%” không có trong danh mục', ln; end if;
    h := public.dh_num(e ->> 'hours_unit', 'Giờ / sản phẩm của ' || st);
    w := coalesce(public.dh_num(e ->> 'wait_days', 'Ngày chờ chuyển của ' || st), 0)::int;
    if h is null then delete from public.stage_std where stage = st and line = ln;
    else
      insert into public.stage_std (stage, line, hours_unit, wait_days, updated_name) values (st, ln, h, w, public.cfg_me())
      on conflict (stage, line) do update set hours_unit = excluded.hours_unit, wait_days = excluded.wait_days, updated_at = now(), updated_name = excluded.updated_name;
    end if;
    n := n + 1;
  end loop;
  for e in select z from jsonb_array_elements(coalesce(p -> 'cap', '[]'::jsonb)) z loop
    st := public.v8_trim(e ->> 'stage');
    if not exists (select 1 from public.stages where name = st) then raise exception 'Công đoạn “%” không có trong danh mục', st; end if;
    h := public.dh_num(e ->> 'hours_week', 'Năng lực của ' || st);
    if h is null then delete from public.stage_cap where stage = st;
    else
      insert into public.stage_cap (stage, hours_week, updated_name) values (st, h, public.cfg_me())
      on conflict (stage) do update set hours_week = excluded.hours_week, updated_at = now(), updated_name = excluded.updated_name;
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('n', n);
end $$;

-- 6. Lịch công đoạn ---------------------------------------------------------------------------------------------------
-- Lùi / tiến theo ngày làm việc (bỏ Chủ nhật)
create or replace function public.lsx_ngay(p_d date, p_n int) returns date
language plpgsql immutable as $$
declare d date := p_d; n int := abs(p_n); b int := case when p_n < 0 then -1 else 1 end;
begin
  while n > 0 loop
    d := d + b;
    if extract(isodow from d) <> 7 then n := n - 1; end if;
  end loop;
  return d;
end $$;

-- B.4: tự lùi ngày bắt đầu từng công đoạn từ hạn hoàn thành theo thời gian chuẩn. p_stages theo đúng thứ tự làm.
create or replace function public.lsx_xep_ghi(p_code text, p_stages text[]) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; i int; st text; h numeric; w int; cap numeric; dur int; e date; s date; first_ date;
begin
  select * into x from public.lsx_plan where code = p_code;
  if x.due_date is null then raise exception 'LSX % chưa có hạn hoàn thành', x.code; end if;
  if coalesce(cardinality(p_stages), 0) = 0 then raise exception 'Chưa chọn công đoạn để xếp lịch'; end if;
  delete from public.lsx_lich where lsx_code = x.code;
  e := x.due_date;
  for i in reverse cardinality(p_stages) .. 1 loop
    st := p_stages[i];
    if not exists (select 1 from public.stages where name = st) then raise exception 'Công đoạn “%” không có trong danh mục', st; end if;
    h := null; w := 0; cap := null;
    select t.hours_unit, t.wait_days into h, w from public.stage_std t where t.stage = st and t.line = x.line;
    select c.hours_week into cap from public.stage_cap c where c.stage = st;
    dur := greatest(1, ceil(coalesce(h, 0) * coalesce(x.qty, 0) / coalesce(nullif(cap, 0) / 6, 8)))::int;
    e := public.lsx_ngay(e, -coalesce(w, 0));
    s := public.lsx_ngay(e, -(dur - 1));
    insert into public.lsx_lich (lsx_code, stage, seq, start_date, end_date) values (x.code, st, i, s, e) on conflict do nothing;
    first_ := s;
    e := public.lsx_ngay(s, -1);
  end loop;
  update public.lsx_plan set start_date = least(coalesce(start_date, first_), first_) where code = x.code;
end $$;

-- Công đoạn đề xuất cho LSX: theo chi tiết (BOM) nếu đã nhập, chưa có thì theo thời gian chuẩn của dòng sản phẩm
create or replace function public.lsx_cd_goi_y(p_code text, p_line text) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with it as (
    select t.stage, avg(t.k) as o from public.items i cross join lateral public.v8_steps(i.steps) t
     where i.lsx = p_code and i.cancel_at is null group by t.stage)
  select coalesce(jsonb_agg(z.stage order by z.o, z.stage), '[]'::jsonb) from (
    select stage, o from it
    union all
    select s.stage, s.wait_days::numeric from public.stage_std s where s.line = p_line and not exists (select 1 from it)) z
$$;

create or replace function public.lsx_xep_lich(p_code text, p_stages jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; a text[];
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  x := public.lsx_lay(p_code);
  perform public.lsx_need(case when x.duyet = 'PHAT_HANH' then 'lsx.dieu_do' else 'lsx.tao' end);
  if x.status in ('HUY', 'HOAN_THANH') then raise exception 'LSX % đã đóng', x.code; end if;
  a := array(select public.v8_trim(t) from jsonb_array_elements_text(p_stages) t);
  update public.lsx_plan set start_date = null where code = x.code;
  perform public.lsx_xep_ghi(x.code, a);
  perform public.lsx_log_add(x.code, 'XEP_LICH', 'Tự xếp lịch ' || cardinality(a) || ' công đoạn lùi từ hạn hoàn thành');
  return jsonb_build_object('code', x.code);
end $$;

-- 7. Kế hoạch của LSX: số lượng, ngày, đợt ----------------------------------------------------------------------------
create or replace function public.lsx_ke_hoach_ghi(p_code text, p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; e jsonb; n int := 0; tong numeric := 0; q numeric; s date; d date;
begin
  select * into x from public.lsx_plan where code = p_code;
  q := case when p ? 'qty' then public.dh_num(p ->> 'qty', 'Số lượng LSX') else x.qty end;
  s := case when p ? 'start_date' then public.dh_date(p ->> 'start_date', 'Ngày bắt đầu') else x.start_date end;
  d := case when p ? 'due_date' then public.dh_date(p ->> 'due_date', 'Hạn hoàn thành') else x.due_date end;
  if q is not null and q <= 0 then raise exception 'Số lượng LSX phải lớn hơn 0'; end if;
  if s is not null and d is not null and d < s then raise exception 'Hạn hoàn thành phải sau ngày bắt đầu'; end if;
  update public.lsx_plan set qty = q, start_date = s, due_date = d,
    order_name = case when p ? 'order_name' then public.v8_trim(p ->> 'order_name') else order_name end,
    note = case when p ? 'note' and src <> 'BLD' then nullif(public.v8_trim(p ->> 'note'), '') else note end
   where code = x.code;
  if jsonb_typeof(p -> 'dots') = 'array' then
    delete from public.lsx_dot where lsx_code = x.code;
    for e in select z from jsonb_array_elements(p -> 'dots') z loop
      n := n + 1;
      if public.dh_num(e ->> 'qty', 'Số lượng đợt ' || n) is null or public.dh_date(e ->> 'start_date', 'Ngày bắt đầu đợt ' || n) is null
         or public.dh_date(e ->> 'due_date', 'Hạn đợt ' || n) is null then
        raise exception 'Đợt %: nhập đủ số lượng, ngày bắt đầu và hạn hoàn thành', n;
      end if;
      if public.dh_date(e ->> 'due_date', 'Hạn') < public.dh_date(e ->> 'start_date', 'Ngày') then raise exception 'Đợt %: hạn phải sau ngày bắt đầu', n; end if;
      if d is not null and public.dh_date(e ->> 'due_date', 'Hạn') > d then raise exception 'Đợt %: hạn của đợt vượt hạn hoàn thành của LSX', n; end if;
      insert into public.lsx_dot (lsx_code, no, qty, start_date, due_date)
      values (x.code, n, public.dh_num(e ->> 'qty', 'Số lượng'), public.dh_date(e ->> 'start_date', 'Ngày'), public.dh_date(e ->> 'due_date', 'Hạn'));
      tong := tong + public.dh_num(e ->> 'qty', 'Số lượng');
    end loop;
  end if;
  if exists (select 1 from public.lsx_dot where lsx_code = x.code) then
    select sum(k.qty) into tong from public.lsx_dot k where k.lsx_code = x.code;
    if q is null or tong <> q then raise exception 'Tổng số lượng các đợt (%) phải bằng số lượng LSX (%)', trim_scale(tong), coalesce(trim_scale(q)::text, 'chưa nhập'); end if;
  end if;
end $$;

-- Sửa kế hoạch. Nháp: người lập (lsx.tao) sửa mọi trường. Đã phát hành: chỉ điều độ (lsx.dieu_do) sửa ngày và đợt,
-- không được đẩy hạn LSX quá hạn giao PO (phải đi qua đề nghị đổi hạn).
create or replace function public.lsx_ke_hoach_put(p_code text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; han date;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  x := public.lsx_lay(p_code);
  if x.status in ('HUY', 'HOAN_THANH') then raise exception 'LSX % đã đóng', x.code; end if;
  if x.duyet = 'CHO_DUYET' then raise exception 'LSX % đang chờ duyệt, không sửa được', x.code; end if;
  if x.duyet = 'NHAP' then
    perform public.lsx_need('lsx.tao');
  else
    perform public.lsx_need('lsx.dieu_do');
    if p ? 'qty' and public.dh_num(p ->> 'qty', 'Số lượng') is distinct from x.qty and x.qty is not null then
      raise exception 'LSX đã phát hành: không đổi số lượng ở đây';
    end if;
    han := public.lsx_han_po(x.code);
    if han is not null and p ? 'due_date' and public.dh_date(p ->> 'due_date', 'Hạn') > han
       and public.dh_date(p ->> 'due_date', 'Hạn') > coalesce(x.due_date, han) then
      raise exception 'Hạn mới trễ hạn giao PO (%): hãy lập đề nghị đổi hạn để TP kế hoạch duyệt', to_char(han, 'DD/MM/YYYY');
    end if;
  end if;
  perform public.lsx_ke_hoach_ghi(x.code, p);
  perform public.lsx_log_add(x.code, 'SUA_KE_HOACH', 'Sửa kế hoạch (số lượng, ngày, đợt)');
  return jsonb_build_object('code', x.code);
end $$;

-- Hạn giao PO sớm nhất của các hạng mục đã nối
create or replace function public.lsx_han_po(p_code text) returns date
language sql stable security definer set search_path = public, pg_temp as $$
  select min(l.due) from public.lsx_po_line k join public.po_line l on l.id = k.line_id where k.lsx_code = p_code
$$;

-- 8. PO chọn khi tạo LSX (không có giá tiền) --------------------------------------------------------------------------
-- Gồm PO trong phạm vi của người dùng và PO "chỉ đứng pháp nhân" khi lập LSX tại nhà máy sản xuất chính (p_plant)
create or replace function public.lsx_po_chon(p_plant text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('lsx.tao');
  if not public.nm_ok(p_plant) then raise exception 'Bạn không lập được LSX của nhà máy %', p_plant; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'po_no', o.po_no, 'po_date', o.po_date, 'plant', o.plant,
      'project', o.project, 'chi_phap_nhan', o.chi_phap_nhan, 'customer', c.name,
      'lines', (select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name, 'code', l.code, 'qty', l.qty, 'unit', l.unit, 'due', l.due,
          'allocated', coalesce((select sum(k.qty) from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code
                                   where k.line_id = l.id and z.status <> 'HUY' and z.kind <> 'F'), 0)) order by l.seq)
          from public.po_line l where l.po_id = o.id)) order by o.po_date desc, o.id desc)
    from public.po o join public.customer c on c.id = o.customer_id
   where o.status_manual is distinct from 'HUY' and o.stage_manual is distinct from 'HOAN_THANH'
     and case when o.chi_phap_nhan then p_plant <> o.plant and p_plant in ('THCK', 'NMK') else public.nm_ok(o.plant) end), '[]'::jsonb);
end $$;

-- 9. Tạo LSX (form 3 nguồn) -------------------------------------------------------------------------------------------
create or replace function public.lsx_tao(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r jsonb; src_ text := upper(public.v8_trim(p ->> 'src')); cd text[]; c text; q numeric;
begin
  perform public.lsx_need('lsx.tao');
  if src_ = 'BLD' then
    return public.lsx_proposal_create(p) || jsonb_build_object('de_xuat', true);
  end if;
  if public.dh_date(p ->> 'due_date', 'Hạn hoàn thành') is null then raise exception 'Chưa nhập hạn hoàn thành'; end if;
  q := public.dh_num(p ->> 'qty', 'Số lượng LSX');
  if q is null or q <= 0 then raise exception 'Số lượng LSX phải lớn hơn 0'; end if;
  r := public.lsx_create(p);
  c := r ->> 'code';
  perform public.lsx_ke_hoach_ghi(c, p);
  cd := array(select public.v8_trim(t) from jsonb_array_elements_text(coalesce(p -> 'stages', '[]'::jsonb)) t);
  if cardinality(cd) > 0 then perform public.lsx_xep_ghi(c, cd); end if;
  perform public.lsx_log_add(c, 'TAO', 'Tạo LSX (nháp)');
  return r;
end $$;

-- 10. Duyệt phát hành --------------------------------------------------------------------------------------------------
create or replace function public.lsx_trinh(p_code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan;
begin
  perform public.lsx_need('lsx.tao');
  x := public.lsx_lay(p_code);
  if x.duyet <> 'NHAP' or x.status <> 'DANG_CHAY' then raise exception 'Chỉ trình duyệt được LSX đang ở Nháp'; end if;
  if x.due_date is null or x.qty is null then raise exception 'LSX % chưa có số lượng hoặc hạn hoàn thành', x.code; end if;
  update public.lsx_plan set duyet = 'CHO_DUYET', submitted_by = auth.uid(), submitted_name = public.cfg_me(), submitted_at = now(), reject_reason = null
   where code = x.code;
  perform public.lsx_log_add(x.code, 'TRINH', 'Trình TP kế hoạch duyệt');
  return jsonb_build_object('code', x.code);
end $$;

create or replace function public.lsx_duyet(p_code text, p_ok boolean, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; why text := public.v8_trim(p_reason);
begin
  perform public.lsx_need('lsx.duyet');
  x := public.lsx_lay(p_code);
  if x.duyet <> 'CHO_DUYET' or x.status <> 'DANG_CHAY' then raise exception 'LSX % không ở trạng thái chờ duyệt', x.code; end if;
  if not public.lsx_is_tpkh(x.plant) then raise exception 'Chỉ TP kế hoạch của nhà máy đầu mối % được duyệt LSX này', x.plant; end if;
  if auth.uid() is not distinct from x.submitted_by or auth.uid() is not distinct from x.created_by then
    raise exception 'Không được tự duyệt LSX do chính mình lập hoặc trình';
  end if;
  if p_ok then
    update public.lsx_plan set duyet = 'PHAT_HANH', approved_by = auth.uid(), approved_name = public.cfg_me(), approved_at = now() where code = x.code;
    perform public.lsx_log_add(x.code, 'DUYET', 'Duyệt phát hành' || coalesce(': ' || nullif(why, ''), ''));
  else
    if why = '' then raise exception 'Từ chối thì bắt buộc ghi lý do'; end if;
    update public.lsx_plan set duyet = 'NHAP', reject_reason = why where code = x.code;
    perform public.lsx_log_add(x.code, 'TU_CHOI', why);
  end if;
  return jsonb_build_object('code', x.code);
end $$;

-- 11. Đề nghị dừng / tiếp tục / hủy / đổi hạn --------------------------------------------------------------------------
create or replace function public.lsx_de_nghi(p_code text, p_kind text, p_reason text, p_payload jsonb default '{}') returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; why text := public.v8_trim(p_reason); rid bigint;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  x := public.lsx_lay(p_code);
  perform public.lsx_need(case when p_kind = 'DOI_HAN' then 'lsx.dieu_do' else 'lsx.tao' end);
  if why = '' then raise exception 'Bắt buộc ghi lý do'; end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
  if p_kind = 'DUNG' and x.status <> 'DANG_CHAY' then raise exception 'LSX % không ở trạng thái đang chạy', x.code; end if;
  if p_kind = 'TIEP_TUC' and x.status <> 'TAM_DUNG' then raise exception 'LSX % không ở trạng thái dừng', x.code; end if;
  if exists (select 1 from public.lsx_request where lsx_code = x.code and status = 'CHO_DUYET' and (kind = 'DOI_HAN') = (p_kind = 'DOI_HAN')
              and (p_kind <> 'DOI_HAN' or coalesce(payload ->> 'target', '') = coalesce(p_payload ->> 'target', '') )) then
    raise exception 'LSX % đang có đề nghị chờ duyệt', x.code;
  end if;
  insert into public.lsx_request (lsx_code, kind, reason, payload, requested_by, requested_name)
  values (x.code, p_kind, why, coalesce(p_payload, '{}'), auth.uid(), public.cfg_me()) returning id into rid;
  perform public.lsx_log_add(x.code, 'DE_NGHI_' || p_kind, why);
  return jsonb_build_object('id', rid);
end $$;

-- Ghi một thanh Gantt: target = 'LSX' | 'CD:<công đoạn>' | 'DOT:<số>'
create or replace function public.lsx_thanh_ghi(p_code text, p_target text, p_start date, p_end date) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if p_target = 'LSX' then
    update public.lsx_plan set start_date = p_start, due_date = p_end where code = p_code;
  elsif p_target like 'CD:%' then
    update public.lsx_lich set start_date = p_start, end_date = p_end, manual = true where lsx_code = p_code and stage = substr(p_target, 4);
    if not found then raise exception 'LSX % không có công đoạn %', p_code, substr(p_target, 4); end if;
    update public.lsx_plan set due_date = greatest(due_date, p_end), start_date = least(start_date, p_start) where code = p_code;
  elsif p_target like 'DOT:%' then
    update public.lsx_dot set start_date = p_start, due_date = p_end where lsx_code = p_code and no = substr(p_target, 5)::int;
    if not found then raise exception 'LSX % không có đợt này', p_code; end if;
    update public.lsx_plan set due_date = greatest(due_date, p_end), start_date = least(start_date, p_start) where code = p_code;
  else
    raise exception 'Đối tượng không hợp lệ';
  end if;
end $$;

-- B.8: kéo thanh. Không làm trễ hạn giao PO thì lưu luôn; làm trễ thì tạo đề nghị đổi hạn chờ duyệt.
create or replace function public.lsx_keo(p_code text, p_target text, p_start date, p_end date, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; han date; r jsonb;
begin
  perform public.lsx_need('lsx.dieu_do');
  x := public.lsx_lay(p_code);
  if x.status in ('HUY', 'HOAN_THANH') then raise exception 'LSX % đã đóng', x.code; end if;
  if x.duyet = 'CHO_DUYET' then raise exception 'LSX % đang chờ duyệt, không sửa được', x.code; end if;
  if p_start is null or p_end is null or p_end < p_start then raise exception 'Khoảng ngày không hợp lệ'; end if;
  han := public.lsx_han_po(x.code);
  if han is not null and p_end > han and p_end > coalesce(x.due_date, han) then
    r := public.lsx_de_nghi(x.code, 'DOI_HAN', coalesce(nullif(public.v8_trim(p_reason), ''), 'Kéo trên Gantt: trễ hạn giao PO ' || to_char(han, 'DD/MM/YYYY')),
                            jsonb_build_object('target', p_target, 'start', p_start, 'end', p_end, 'han_po', han));
    return r || jsonb_build_object('cho_duyet', true, 'han_po', han);
  end if;
  perform public.lsx_thanh_ghi(x.code, p_target, p_start, p_end);
  perform public.lsx_log_add(x.code, 'KEO_LICH', format('%s: %s → %s', p_target, to_char(p_start, 'DD/MM'), to_char(p_end, 'DD/MM/YYYY')));
  return jsonb_build_object('cho_duyet', false);
end $$;

create or replace function public.lsx_de_nghi_duyet(p_id bigint, p_ok boolean, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare q public.lsx_request; x public.lsx_plan; why text := public.v8_trim(p_note);
begin
  perform public.lsx_need('lsx.duyet');
  select * into q from public.lsx_request where id = p_id for update;
  if not found then raise exception 'Không tìm thấy đề nghị'; end if;
  x := public.lsx_lay(q.lsx_code);
  if not public.lsx_is_tpkh(x.plant) then raise exception 'Chỉ TP kế hoạch của nhà máy đầu mối % được duyệt', x.plant; end if;
  if q.status <> 'CHO_DUYET' then raise exception 'Đề nghị này đã xử lý'; end if;
  if q.requested_by is not distinct from auth.uid() then raise exception 'Không được tự duyệt đề nghị do chính mình lập'; end if;
  if not p_ok and why = '' then raise exception 'Từ chối thì bắt buộc ghi lý do'; end if;
  if p_ok then
    if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
    if q.kind = 'DUNG' then update public.lsx_plan set status = 'TAM_DUNG' where code = x.code;
    elsif q.kind = 'TIEP_TUC' then update public.lsx_plan set status = 'DANG_CHAY' where code = x.code;
    elsif q.kind = 'HUY' then update public.lsx_plan set status = 'HUY' where code = x.code;
    else
      perform public.lsx_thanh_ghi(x.code, q.payload ->> 'target', (q.payload ->> 'start')::date, (q.payload ->> 'end')::date);
    end if;
  end if;
  update public.lsx_request set status = case when p_ok then 'DA_DUYET' else 'TU_CHOI' end, decided_by = auth.uid(),
         decided_name = public.cfg_me(), decided_at = now(), decide_note = nullif(why, '') where id = p_id;
  perform public.lsx_log_add(x.code, case when p_ok then 'DUYET_' else 'TU_CHOI_' end || q.kind, why);
  return jsonb_build_object('code', x.code);
end $$;

-- 12. Lệnh mẫu M → lệnh L ----------------------------------------------------------------------------------------------
create or replace function public.lsx_chuyen_l(p_code text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; r jsonb; c text; q numeric; d date; cd text[];
begin
  perform public.lsx_need('lsx.tao');
  x := public.lsx_lay(p_code);
  if x.kind <> 'M' then raise exception 'Chỉ chuyển được lệnh mẫu (M)'; end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
  if exists (select 1 from public.lsx_plan where origin_code = x.code and kind = 'L' and status <> 'HUY') then
    raise exception 'Lệnh mẫu % đã được chuyển thành lệnh L', x.code;
  end if;
  q := public.dh_num(p ->> 'qty', 'Số lượng lệnh L');
  d := public.dh_date(p ->> 'due_date', 'Hạn hoàn thành');
  if q is null or q <= 0 or d is null then raise exception 'Nhập số lượng và hạn hoàn thành của lệnh L'; end if;
  r := public.lsx_issue(jsonb_build_object('plant', x.plant, 'line', x.line, 'kind', 'L', 'src', x.src, 'po', x.po, 'order_name', x.order_name,
         'req_no', x.req_no, 'req_approver', x.req_approver, 'req_date', x.req_date, 'req_file', x.req_file, 'purpose', x.purpose),
         x.proposal_id, auth.uid(), public.cfg_me());
  c := r ->> 'code';
  -- lệnh L vẫn phải qua duyệt
  update public.lsx_plan set origin_code = x.code, po_id = x.po_id, duyet = 'NHAP', approved_by = null, approved_name = null, approved_at = null where code = c;
  if jsonb_typeof(p -> 'lines') = 'array' and jsonb_array_length(p -> 'lines') > 0 then
    perform public.lsx_lines_write(c, p -> 'lines');
  end if;
  perform public.lsx_ke_hoach_ghi(c, jsonb_build_object('qty', q, 'due_date', d));
  -- chép chi tiết + công đoạn (BOM): mỗi LSX khóa một bản riêng
  insert into public.items (lsx, po, receiver, item_no, part_code, qty_required, due_dates, part_name, process_id, qty_per_product, steps, delivery_date,
                            material, dim_l, dim_w, dim_t, shape, dn, dt, order_name, tech_note, imp_by, imp_name, imp_at, mat_desc, kl_dh, lvl, bom_origin)
  select c, i.po, i.receiver, i.item_no, i.part_code,
         case when coalesce(i.qty_per_product, 0) > 0 then i.qty_per_product * q else i.qty_required end, i.due_dates, i.part_name, i.process_id,
         i.qty_per_product, i.steps, d, i.material, i.dim_l, i.dim_w, i.dim_t, i.shape, i.dn, i.dt, i.order_name, i.tech_note,
         auth.uid(), public.cfg_me(), now(), i.mat_desc, i.kl_dh, i.lvl, i.bom_origin
    from public.items i where i.lsx = x.code and i.cancel_at is null;
  update public.items n set parent_id = pn.id
    from public.items o join public.items po_ on po_.id = o.parent_id
    join public.items pn on pn.lsx = c and pn.po = po_.po and pn.item_no = po_.item_no and pn.part_code = po_.part_code
   where n.lsx = c and o.lsx = x.code and n.po = o.po and n.item_no = o.item_no and n.part_code = o.part_code;
  cd := array(select s.stage from public.lsx_lich s where s.lsx_code = x.code order by s.seq);
  if cardinality(cd) > 0 then perform public.lsx_xep_ghi(c, cd); end if;
  perform public.lsx_log_add(c, 'TAO', 'Chuyển từ lệnh mẫu ' || x.code);
  perform public.lsx_log_add(x.code, 'CHUYEN_L', 'Đã tạo lệnh ' || c);
  return r;
end $$;

-- 13. Đọc --------------------------------------------------------------------------------------------------------------
-- Trạng thái hiển thị
create or replace function public.lsx_tt(x public.lsx_plan, p_pct numeric) returns text
language sql immutable as $$
  select case
    when x.status = 'HUY' then 'HUY'
    when x.status = 'TAM_DUNG' then 'DUNG'
    when x.status = 'HOAN_THANH' or (p_pct >= 100 and x.duyet = 'PHAT_HANH') then 'HOAN_THANH'
    when x.duyet <> 'PHAT_HANH' then x.duyet
    when p_pct > 0 then 'DANG_SX'
    else 'PHAT_HANH' end
$$;

-- % thực tế từng công đoạn của một LSX (lũy kế hiệu lực: bước sau đã làm thì bước trước tính đủ)
create or replace function public.lsx_cd_pct(p_code text) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with s as (
    select t.stage, i.qty_required as req,
           least(i.qty_required, coalesce((select max(z.qty) from public.item_stage_summary z where z.item_id = i.id and z.k >= t.k), 0)) as q
      from public.items i cross join lateral public.v8_steps(i.steps) t
     where i.lsx = p_code and i.cancel_at is null and i.qty_required > 0)
  select coalesce(jsonb_object_agg(a.stage, a.pct), '{}'::jsonb)
    from (select stage, round(100 * sum(q) / nullif(sum(req), 0), 1) as pct from s group by stage) a
$$;

create or replace function public.lsx_row(x public.lsx_plan) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare pct numeric; tt text; n int; o public.po; kh text; han date;
begin
  select coalesce(s.pct, 0), s.n_items into pct, n from public.lsx_summary s where s.lsx = x.code;
  pct := coalesce(pct, 0);
  tt := public.lsx_tt(x, pct);
  if x.po_id is not null then
    select * into o from public.po where id = x.po_id;
    select c.name into kh from public.customer c where c.id = o.customer_id;
  end if;
  han := public.lsx_han_po(x.code);
  return jsonb_build_object('code', x.code, 'seq', x.seq, 'yyyymm', x.yyyymm, 'plant', x.plant, 'line', x.line, 'kind', x.kind,
    'src', x.src, 'po', x.po, 'po_id', x.po_id, 'customer', kh, 'order_name', x.order_name, 'origin_code', x.origin_code, 'note', x.note,
    'status', x.status, 'duyet', x.duyet, 'tt', tt, 'qty', x.qty, 'start_date', x.start_date, 'due_date', x.due_date, 'han_po', han,
    'pct', pct, 'n_items', coalesce(n, 0),
    'delay', case when tt in ('HUY', 'NHAP', 'CHO_DUYET') or x.due_date is null then null
                  else public.dh_delay(x.due_date, coalesce(x.start_date, x.created_at::date), tt = 'HOAN_THANH', pct) end,
    'cho_io', case when o.chi_phap_nhan and x.status <> 'HUY' and x.kind <> 'F' then o.plant end,
    'created_at', x.created_at, 'created_name', x.created_name, 'submitted_name', x.submitted_name, 'submitted_at', x.submitted_at,
    'approved_name', x.approved_name, 'approved_at', x.approved_at, 'reject_reason', x.reject_reason,
    'req_no', x.req_no, 'req_approver', x.req_approver, 'req_date', x.req_date, 'req_file', x.req_file, 'purpose', x.purpose,
    'mine', x.created_by is not distinct from auth.uid() or x.submitted_by is not distinct from auth.uid(),
    'can_duyet', x.duyet = 'CHO_DUYET' and x.status = 'DANG_CHAY' and public.can_do('lsx.duyet') and public.lsx_is_tpkh(x.plant)
                 and x.created_by is distinct from auth.uid() and x.submitted_by is distinct from auth.uid(),
    'co_l', x.kind = 'M' and exists (select 1 from public.lsx_plan z where z.origin_code = x.code and z.kind = 'L' and z.status <> 'HUY'));
end $$;

create or replace function public.lsx_req_row(q public.lsx_request) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select to_jsonb(q) - 'requested_by' - 'decided_by' || jsonb_build_object('plant', x.plant, 'order_name', x.order_name, 'lsx_status', x.status,
    'mine', q.requested_by is not distinct from auth.uid(),
    'can_duyet', q.status = 'CHO_DUYET' and public.can_do('lsx.duyet') and public.lsx_is_tpkh(x.plant) and q.requested_by is distinct from auth.uid())
    from public.lsx_plan x where x.code = q.lsx_code
$$;

-- Toàn bộ LSX trong phạm vi + đề xuất + đề nghị: dùng cho Tổng quan, danh sách, Cảnh báo, Dừng / hủy, Gantt
create or replace function public.lsx_bang() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare nm text[];
begin
  perform public.lsx_need('lsx.x');
  nm := public.nm_duoc();
  return jsonb_build_object('today', public.v8_today(), 'allowed', to_jsonb(nm),
    'lsx', coalesce((select jsonb_agg(public.lsx_row(x) order by x.yyyymm desc, x.seq desc) from public.lsx_plan x where x.plant = any(nm)), '[]'::jsonb),
    'de_xuat', coalesce((select jsonb_agg(to_jsonb(d) - 'created_by' - 'decided_by' || jsonb_build_object(
          'mine', d.created_by is not distinct from auth.uid(),
          'can_duyet', d.status = 'CHO_DUYET' and public.lsx_is_tpkh(d.plant) and d.created_by is distinct from auth.uid()) order by d.created_at desc)
        from public.lsx_proposal d where d.plant = any(nm)), '[]'::jsonb),
    'de_nghi', coalesce((select jsonb_agg(public.lsx_req_row(q) order by q.requested_at desc)
        from public.lsx_request q join public.lsx_plan x on x.code = q.lsx_code where x.plant = any(nm)), '[]'::jsonb));
end $$;

-- Gantt: lịch công đoạn, đợt và đề nghị đổi hạn đang chờ của các LSX trong phạm vi
create or replace function public.lsx_gantt() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare nm text[];
begin
  perform public.lsx_need('lsx.x');
  nm := public.nm_duoc();
  return jsonb_build_object('today', public.v8_today(), 'can_keo', public.can_do('lsx.dieu_do'),
    'lsx', coalesce((select jsonb_agg(public.lsx_row(x) || jsonb_build_object(
        'dots', coalesce((select jsonb_agg(jsonb_build_object('no', d.no, 'qty', d.qty, 'start', d.start_date, 'end', d.due_date) order by d.no)
                            from public.lsx_dot d where d.lsx_code = x.code), '[]'::jsonb),
        'stages', coalesce((select jsonb_agg(jsonb_build_object('stage', s.stage, 'start', s.start_date, 'end', s.end_date, 'manual', s.manual,
                              'plant', sp.plant, 'workshop', sp.workshop_name, 'pct', coalesce((c.pct ->> s.stage)::numeric, 0)) order by s.seq)
                            from public.lsx_lich s left join lateral public.stage_plant(s.stage) sp on true where s.lsx_code = x.code), '[]'::jsonb),
        'cho', coalesce((select jsonb_agg(q.payload) from public.lsx_request q where q.lsx_code = x.code and q.status = 'CHO_DUYET' and q.kind = 'DOI_HAN'), '[]'::jsonb))
        order by x.yyyymm, x.seq)
      from public.lsx_plan x cross join lateral (select public.lsx_cd_pct(x.code) as pct) c
     where x.plant = any(nm) and x.status <> 'HUY' and x.start_date is not null and x.due_date is not null), '[]'::jsonb));
end $$;

create or replace function public.lsx_chi_tiet(p_code text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; c jsonb;
begin
  perform public.lsx_need('lsx.x');
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code);
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy LSX % trong phạm vi nhà máy của bạn', p_code; end if;
  c := public.lsx_cd_pct(x.code);
  return jsonb_build_object('lsx', public.lsx_row(x),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('line_id', l.id, 'po_no', o.po_no, 'name', l.name, 'code', l.code, 'unit', l.unit,
          'po_qty', l.qty, 'qty', k.qty, 'due', l.due) order by l.seq)
        from public.lsx_po_line k join public.po_line l on l.id = k.line_id join public.po o on o.id = l.po_id where k.lsx_code = x.code), '[]'::jsonb),
    'dots', coalesce((select jsonb_agg(jsonb_build_object('no', d.no, 'qty', d.qty, 'start_date', d.start_date, 'due_date', d.due_date) order by d.no)
        from public.lsx_dot d where d.lsx_code = x.code), '[]'::jsonb),
    'stages', coalesce((select jsonb_agg(jsonb_build_object('stage', s.stage, 'start_date', s.start_date, 'end_date', s.end_date, 'manual', s.manual,
          'plant', sp.plant, 'workshop', sp.workshop_name, 'pct', coalesce((c ->> s.stage)::numeric, 0)) order by s.seq)
        from public.lsx_lich s left join lateral public.stage_plant(s.stage) sp on true where s.lsx_code = x.code), '[]'::jsonb),
    'goi_y', public.lsx_cd_goi_y(x.code, x.line),
    'items', coalesce((select jsonb_agg(z) from (
        select i.item_no, i.part_code, i.part_name, i.qty_required, i.steps from public.items i
         where i.lsx = x.code and i.cancel_at is null order by i.item_no, i.part_code limit 300) z), '[]'::jsonb),
    'de_nghi', coalesce((select jsonb_agg(public.lsx_req_row(q) order by q.requested_at desc) from public.lsx_request q where q.lsx_code = x.code), '[]'::jsonb),
    'log', coalesce((select jsonb_agg(jsonb_build_object('action', g.action, 'detail', g.detail, 'by_name', g.by_name, 'at', g.at) order by g.at desc, g.id desc)
        from public.lsx_log g where g.lsx_code = x.code), '[]'::jsonb),
    'lien_quan', coalesce((select jsonb_agg(jsonb_build_object('code', z.code, 'kind', z.kind, 'status', z.status)) from public.lsx_plan z
        where z.origin_code = x.code or z.code = x.origin_code), '[]'::jsonb),
    'quyen', jsonb_build_object('tao', public.can_do('lsx.tao'), 'dieu_do', public.can_do('lsx.dieu_do')));
end $$;

-- B.5: cân tải theo tuần. Giờ công = số lượng LSX × giờ chuẩn, rải đều các ngày làm việc trong khoảng của công đoạn.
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
               coalesce(x.qty, 0) * coalesce(t.hours_unit, 0) / nullif(count(*) over (partition by s.lsx_code, s.stage), 0) as h
          from public.lsx_lich s join public.lsx_plan x on x.code = s.lsx_code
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

-- Số việc chờ của người đang đăng nhập (khung mục con)
create or replace function public.lsx_cho() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not public.can_do('lsx.x') then return jsonb_build_object('de_xuat', 0, 'dung_huy', 0); end if;
  return jsonb_build_object(
    'de_xuat', (select count(*) from public.lsx_proposal d where d.status = 'CHO_DUYET' and public.lsx_is_tpkh(d.plant) and d.created_by is distinct from auth.uid())
             + (select count(*) from public.lsx_plan x where x.duyet = 'CHO_DUYET' and x.status = 'DANG_CHAY' and public.lsx_is_tpkh(x.plant)
                   and x.created_by is distinct from auth.uid() and x.submitted_by is distinct from auth.uid()),
    'dung_huy', (select count(*) from public.lsx_request q join public.lsx_plan x on x.code = q.lsx_code
                  where q.status = 'CHO_DUYET' and public.lsx_is_tpkh(x.plant) and q.requested_by is distinct from auth.uid()));
end $$;

-- 14b. Xóa dữ liệu demo: thêm thời gian chuẩn / năng lực demo (bọc demo_purge của 0034) -------------------------------
do $$ begin
  if not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname = 'demo_purge_0034') then
    alter function public.demo_purge() rename to demo_purge_0034;
  end if;
end $$;
create or replace function public.demo_purge() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r jsonb;
begin
  r := public.demo_purge_0034();
  delete from public.stage_std where is_demo;
  delete from public.stage_cap where is_demo;
  return r;
end $$;
revoke all on function public.demo_purge() from public, anon, authenticated;
revoke all on function public.demo_purge_0034() from public, anon, authenticated;

-- 14. Cấp quyền gọi ----------------------------------------------------------------------------------------------------
do $g$
declare f regprocedure;
  noi_bo text[] := array['lsx_need', 'lsx_log_add', 'lsx_lay', 'lsx_tao_chk', 'lsx_po_line_max', 'lsx_dung_chan', 'lsx_xep_ghi', 'lsx_cd_goi_y',
                         'lsx_ke_hoach_ghi', 'lsx_han_po', 'lsx_thanh_ghi', 'lsx_tt', 'lsx_cd_pct', 'lsx_row', 'lsx_req_row', 'lsx_ngay'];
  goi text[] := array['std_list', 'std_put', 'lsx_xep_lich', 'lsx_ke_hoach_put', 'lsx_po_chon', 'lsx_tao', 'lsx_trinh', 'lsx_duyet', 'lsx_de_nghi',
                      'lsx_keo', 'lsx_de_nghi_duyet', 'lsx_chuyen_l', 'lsx_bang', 'lsx_gantt', 'lsx_chi_tiet', 'lsx_can_tai', 'lsx_cho'];
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(noi_bo || goi) loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(goi) loop
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;

insert into public.app_migrations (version, name) values ('0039', 'ke_hoach_lsx') on conflict (version) do nothing;
notify pgrst, 'reload schema';
