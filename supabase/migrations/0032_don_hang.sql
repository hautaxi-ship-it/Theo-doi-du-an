-- =====================================================================
-- 0032_don_hang · Phần mềm kế hoạch khối 3 nhà máy · 23/12/2026. Chạy SAU 0030_tien_do_nhu_cu. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0030. (0031 dành cho Mốc 3 đang cất ở nhánh moc-3-dang-lam.) Quy tắc: docs/quy-tac-nghiep-vu.md mục 10.
--   Phân hệ 1 Quản trị đơn hàng: cây khách hàng, PO + hạng mục + đợt giao, báo giá → PO, BBGH giao khách 3 bước,
--   trao đổi khách, hồ sơ đính kèm, nhập PO từ Excel, nhật ký, thông báo đổi hạn, tổng quan, nối LSX ↔ hạng mục PO.
--   Mọi bảng mới bật RLS và KHÔNG có policy: trình duyệt không đọc / ghi thẳng, chỉ qua hàm SQL (để ẩn số tiền theo po.gia).
--   Dựng lại lsx_create (nguồn PO phải chọn PO đã nhập + hạng mục) và perm_codes (thêm po.*, bbgh.*).
-- =====================================================================
do $mig$
declare v text := '0032'; nm text := 'don_hang'; old record; ck text;
  b text := $m0032$
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0030') then
    raise exception 'Thiếu 0030_tien_do_nhu_cu: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
  if to_regclass('storage.objects') is null or to_regclass('storage.buckets') is null then
    raise exception 'Chưa có Supabase Storage. Bật Storage cho project rồi chạy lại.';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 1. Mã quyền và chức vụ
-- ---------------------------------------------------------------------------------------------------------------------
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
    ('bbgh.duyet', 'BBGH giao khách · Duyệt')) v(c, l)
$$;

insert into public.role_rights (cv, o, name, base, r) values
  ('khdh', 8, 'CV kế hoạch quản trị đơn hàng', 'user', '{ovw.x,data.x,po.x,po.t,po.s,po.gia,po.xl,bbgh.x}'),
  ('cu', 9, 'Nhân viên cung ứng vật tư', 'user', '{ovw.x,po.x,bbgh.x,bbgh.lap}'),
  ('tbcu', 10, 'Trưởng bộ phận cung ứng vật tư', 'user', '{ovw.x,po.x,bbgh.x,bbgh.kt}')
on conflict (cv) do nothing;
update public.role_rights set r = array(select c.code from public.perm_codes() c order by c.o) where cv = 'qt';
do $$ declare k text; begin
  foreach k in array array['kh', 'ql'] loop
    perform public.perm_role_put(k, (select g.r from public.role_rights g where g.cv = k) || '{po.x,bbgh.x}'::text[]);
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 2. Bảng
-- ---------------------------------------------------------------------------------------------------------------------
create table if not exists public.customer_node (
  id        bigint generated always as identity primary key,
  parent_id bigint references public.customer_node(id),
  name      text not null check (btrim(name) <> ''),
  tag       text check (tag in ('NGOAI', 'THACO', 'XK', 'TN', 'THI_TRUONG', 'MIEN', 'TAP_DOAN')),
  sort      int not null default 0,
  check (parent_id is distinct from id)
);
create table if not exists public.customer (
  id         bigint generated always as identity primary key,
  node_id    bigint not null references public.customer_node(id),
  code       text not null check (btrim(code) <> ''),
  name       text not null check (btrim(name) <> ''),
  tax_code   text, address text, contact text, phone text, email text,
  is_node    boolean not null default false,       -- khách chính là nút này (ví dụ Thaco Tải, THISO)
  active     boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index if not exists customer_code_uq on public.customer (upper(btrim(code)));
create unique index if not exists customer_node_self_uq on public.customer (node_id) where is_node;

create table if not exists public.po (
  id            bigint generated always as identity primary key,
  customer_id   bigint not null references public.customer(id),
  po_no         text not null check (btrim(po_no) <> ''),
  po_date       date not null,
  plant         text not null check (plant in ('THCK', 'NMK', 'TBCD')),      -- nhà máy đầu mối
  project       text not null default '',
  note          text,
  value_usd     numeric check (value_usd >= 0),
  value_vnd     numeric check (value_vnd >= 0),
  status_manual text check (status_manual in ('TAM_DUNG', 'HUY')),
  status_reason text,
  quote_id      bigint,
  created_at    timestamptz not null default now(),
  created_by    uuid,
  created_name  text,
  check (status_manual is null or btrim(coalesce(status_reason, '')) <> '')
);
create unique index if not exists po_no_uq on public.po (customer_id, lower(btrim(po_no)));
create table if not exists public.po_line (
  id        bigint generated always as identity primary key,
  po_id     bigint not null references public.po(id) on delete cascade,
  seq       int not null,
  name      text not null check (btrim(name) <> ''),
  code      text,
  qty       numeric not null check (qty > 0),
  unit      text not null check (btrim(unit) <> ''),
  price_usd numeric check (price_usd >= 0),
  price_vnd numeric check (price_vnd >= 0),
  due       date not null
);
create index if not exists po_line_po_idx on public.po_line (po_id);
create table if not exists public.po_delivery (
  id    bigint generated always as identity primary key,
  po_id bigint not null references public.po(id) on delete cascade,
  no    int not null,
  due   date not null,
  note  text
);
create index if not exists po_delivery_po_idx on public.po_delivery (po_id);
create table if not exists public.po_delivery_line (
  delivery_id bigint not null references public.po_delivery(id) on delete cascade,
  line_id     bigint not null references public.po_line(id) on delete cascade,
  qty         numeric not null check (qty > 0),
  primary key (delivery_id, line_id)
);

create table if not exists public.quote (
  id            bigint generated always as identity primary key,
  quote_no      text not null check (btrim(quote_no) <> ''),
  customer_id   bigint not null references public.customer(id),
  quote_date    date not null,
  valid_to      date,
  plant         text not null check (plant in ('THCK', 'NMK', 'TBCD')),
  project       text not null default '',
  note          text,
  value_usd     numeric check (value_usd >= 0),
  value_vnd     numeric check (value_vnd >= 0),
  status        text not null default 'NHAP' check (status in ('NHAP', 'DA_GUI', 'CHAP_NHAN', 'TU_CHOI')),
  reject_reason text,
  po_id         bigint references public.po(id),
  created_at    timestamptz not null default now(),
  created_by    uuid,
  created_name  text
);
create unique index if not exists quote_no_uq on public.quote (lower(btrim(quote_no)));
create table if not exists public.quote_line (
  id        bigint generated always as identity primary key,
  quote_id  bigint not null references public.quote(id) on delete cascade,
  seq       int not null,
  name      text not null check (btrim(name) <> ''),
  code      text,
  qty       numeric not null check (qty > 0),
  unit      text not null,
  price_usd numeric check (price_usd >= 0),
  price_vnd numeric check (price_vnd >= 0),
  due       date
);

-- BBGH dùng chung: KHACH (giao khách, phân hệ 1) và NOI_BO (IO, phân hệ 4 — chưa làm)
create table if not exists public.bb_note (
  id             bigint generated always as identity primary key,
  kind           text not null default 'KHACH' check (kind in ('KHACH', 'NOI_BO')),
  doc_no         text not null check (btrim(doc_no) <> ''),
  po_id          bigint references public.po(id),
  delivery_id    bigint references public.po_delivery(id),
  deliver_date   date not null,
  note           text,
  status         text not null default 'CHO_KT' check (status in ('CHO_KT', 'CHO_DUYET', 'DA_DUYET', 'TRA_LAI', 'HUY')),
  reject_reason  text,
  created_at     timestamptz not null default now(), created_by uuid, created_name text,
  checked_at     timestamptz, checked_by uuid, checked_name text,
  approved_at    timestamptz, approved_by uuid, approved_name text,
  check (kind <> 'KHACH' or (po_id is not null and delivery_id is not null))
);
create unique index if not exists bb_note_no_uq on public.bb_note (kind, lower(btrim(doc_no))) where status <> 'HUY';
create index if not exists bb_note_po_idx on public.bb_note (po_id);
create table if not exists public.bb_note_line (
  id         bigint generated always as identity primary key,
  note_id    bigint not null references public.bb_note(id) on delete cascade,
  po_line_id bigint references public.po_line(id),
  qty        numeric not null check (qty > 0)
);
create index if not exists bb_note_line_idx on public.bb_note_line (po_line_id);

alter table public.lsx_plan add column if not exists po_id bigint references public.po(id);
create index if not exists lsx_plan_po_id_idx on public.lsx_plan (po_id);
create table if not exists public.lsx_po_line (
  lsx_code text not null references public.lsx_plan(code) on update cascade on delete cascade,
  line_id  bigint not null references public.po_line(id),
  qty      numeric not null check (qty > 0),
  primary key (lsx_code, line_id)
);
create index if not exists lsx_po_line_line_idx on public.lsx_po_line (line_id);

create table if not exists public.po_comm (
  id bigint generated always as identity primary key,
  po_id bigint not null references public.po(id) on delete cascade,
  content text not null check (btrim(content) <> ''),
  at timestamptz not null default now(), by_id uuid, by_name text
);
create table if not exists public.dh_file (
  id         bigint generated always as identity primary key,
  ent        text not null check (ent in ('po', 'bg', 'bb')),
  ent_id     bigint not null,
  kind       text not null check (kind in ('FILE', 'LINK')),
  path       text, url text,
  name       text not null,
  mime       text, size bigint,
  created_at timestamptz not null default now(), created_by uuid, created_name text,
  check ((kind = 'FILE' and path is not null) or (kind = 'LINK' and url ~* '^https?://'))
);
create index if not exists dh_file_ent_idx on public.dh_file (ent, ent_id);
create unique index if not exists dh_file_path_uq on public.dh_file (path) where path is not null;
create table if not exists public.dh_log (
  id bigint generated always as identity primary key,
  ent text not null, ent_id bigint not null,
  action text not null,
  detail text not null default '',
  money text,                        -- phần có số tiền, chỉ trả cho người có po.gia
  at timestamptz not null default now(), by_id uuid, by_name text
);
create index if not exists dh_log_ent_idx on public.dh_log (ent, ent_id, id);
create table if not exists public.dh_notice (
  id bigint generated always as identity primary key,
  user_id uuid not null,
  title text not null, body text not null default '',
  po_id bigint references public.po(id) on delete cascade,
  at timestamptz not null default now(), read_at timestamptz
);
create index if not exists dh_notice_user_idx on public.dh_notice (user_id, id desc);

do $$ declare t text; begin
  foreach t in array array['customer_node', 'customer', 'po', 'po_line', 'po_delivery', 'po_delivery_line', 'quote', 'quote_line', 'bb_note',
                           'bb_note_line', 'lsx_po_line', 'po_comm', 'dh_file', 'dh_log', 'dh_notice'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 3. Cấu hình (một chỗ) và cây khách hàng khởi tạo
-- ---------------------------------------------------------------------------------------------------------------------
insert into public.app_settings (key, value, updated_at) values
  ('dh_files', jsonb_build_object('max_mb', 10, 'quota_mb', 1024, 'warn_pct', 80, 'link_seconds', 300,
     'types', jsonb_build_object('pdf', 'application/pdf', 'jpg', 'image/jpeg', 'jpeg', 'image/jpeg', 'png', 'image/png',
        'xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document')), now()),
  ('delay_rules', '{"risk_days": 7, "risk_pct": 80, "gap_pct": 15}', now()),
  ('bbgh_khach_ky', '{"duyet_tp_kh": true}', now()),
  ('dh_dvt', '{"list": ["cái", "bộ", "chiếc", "xe", "tấm", "kg", "tấn", "m", "m2"]}', now())
on conflict (key) do nothing;

do $$
declare ng bigint; th bigint; xk bigint; tn bigint; au bigint; idn bigint;
  procedure_dummy int;
begin
  if exists (select 1 from public.customer_node) then return; end if;
  insert into public.customer_node (name, tag, sort) values ('Khách hàng kinh doanh ngoài', 'NGOAI', 1) returning id into ng;
  insert into public.customer_node (name, tag, sort) values ('Khách hàng trong hệ thống THACO', 'THACO', 2) returning id into th;
  insert into public.customer_node (parent_id, name, tag, sort) values (ng, 'KH xuất khẩu', 'XK', 1) returning id into xk;
  insert into public.customer_node (parent_id, name, tag, sort) values (ng, 'KH trong nước', 'TN', 2) returning id into tn;
  insert into public.customer_node (parent_id, name, tag, sort) select xk, x.n, 'THI_TRUONG', x.o
    from (values ('Thị trường Mỹ', 1), ('Thị trường Âu – Á', 2), ('Thị trường Úc', 3)) x(n, o);
  insert into public.customer_node (parent_id, name, tag, sort) select tn, x.n, 'MIEN', x.o
    from (values ('Miền Bắc', 1), ('Miền Trung', 2), ('Miền Nam', 3)) x(n, o);
  insert into public.customer_node (parent_id, name, tag, sort) values (th, 'THACO AUTO', 'TAP_DOAN', 1) returning id into au;
  insert into public.customer_node (parent_id, name, tag, sort) values (th, 'THACO ID', 'TAP_DOAN', 2) returning id into idn;
  insert into public.customer_node (parent_id, name, tag, sort) select th, x.n, 'TAP_DOAN', x.o
    from (values ('THACO AGRI', 3), ('THISO', 4), ('THILOGI', 5), ('THADICO', 6)) x(n, o);
  insert into public.customer_node (parent_id, name, sort) select au, x.n, x.o
    from (values ('Thaco Tải', 1), ('Thaco Bus', 2), ('Thaco Mazda', 3), ('Thaco KIA', 4), ('Thaco Luxury car', 5)) x(n, o);
  insert into public.customer_node (parent_id, name, sort) select idn, x.n, x.o
    from (values ('Thaco Kính', 1), ('Thaco M&E', 2), ('Thaco Nhíp', 3)) x(n, o);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 4. Tiện ích
-- ---------------------------------------------------------------------------------------------------------------------
-- Kiểm quyền CHẶT: tài khoản quyền cũ (chưa gán chức vụ) cũng bị chặn
create or replace function public.dh_need(variadic k text[]) returns void
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  perform public.perm_need(variadic k);
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if not public.can_do(variadic k) then raise exception 'Bạn chưa được cấp quyền “%”.', public.perm_label(k[1]); end if;
end $$;

create or replace function public.dh_date(t text, lbl text) returns date
language plpgsql immutable as $$
declare s text := btrim(coalesce(t, '')); d date; m text[];
begin
  if s = '' then return null; end if;
  m := regexp_match(s, '^(\d{1,2})/(\d{1,2})/(\d{4})$');
  if m is not null then s := m[3] || '-' || lpad(m[2], 2, '0') || '-' || lpad(m[1], 2, '0'); end if;
  if s !~ '^\d{4}-\d{2}-\d{2}$' then raise exception '% sai định dạng ngày (dd/mm/yyyy): “%”', lbl, t; end if;
  begin d := s::date; exception when others then raise exception '% không phải ngày hợp lệ: “%”', lbl, t; end;
  if extract(year from d) not between 2000 and 2100 then raise exception '% ngoài khoảng cho phép: “%”', lbl, t; end if;
  return d;
end $$;

create or replace function public.dh_num(t text, lbl text) returns numeric
language plpgsql immutable as $$
declare s text := btrim(coalesce(t, ''));
begin
  if s = '' then return null; end if;
  if s !~ '^\d{1,15}(\.\d{1,6})?$' then raise exception '% phải là số không âm (dấu chấm cho phần lẻ): “%”', lbl, t; end if;
  return s::numeric;
end $$;

create or replace function public.dh_log_add(p_ent text, p_id bigint, p_action text, p_detail text default '', p_money text default null)
returns void language sql security definer set search_path = public, pg_temp as $$
  insert into public.dh_log (ent, ent_id, action, detail, money, by_id, by_name)
  values (p_ent, p_id, p_action, coalesce(p_detail, ''), p_money, auth.uid(), public.cfg_me())
$$;
create or replace function public.dh_logs(p_ent text, p_id bigint, p_gia boolean) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'action', l.action, 'detail', l.detail,
           'money', case when p_gia then l.money end, 'at', l.at, 'by_name', l.by_name) order by l.id desc), '[]'::jsonb)
    from public.dh_log l where l.ent = p_ent and l.ent_id = p_id
$$;

create or replace function public.dh_files(p_ent text, p_id bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'path', f.path, 'url', f.url, 'name', f.name, 'size', f.size,
           'at', f.created_at, 'by_name', f.created_name, 'mine', f.created_by = auth.uid()) order by f.id), '[]'::jsonb)
    from public.dh_file f where f.ent = p_ent and f.ent_id = p_id
$$;

-- Cây khách hàng: đường dẫn và thuộc tính suy ra từ vị trí
create or replace function public.kh_attrs(p_node bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with recursive a as (
    select n.id, n.parent_id, n.name, n.tag, 0 as d from public.customer_node n where n.id = p_node
    union all
    select n.id, n.parent_id, n.name, n.tag, a.d + 1 from public.customer_node n join a on n.id = a.parent_id where a.d < 20)
  select jsonb_build_object(
    'path', string_agg(a.name, ' › ' order by a.d desc),
    'thaco', coalesce(bool_or(a.tag = 'THACO'), false),
    'xk', case when bool_or(a.tag = 'XK') then true when bool_or(a.tag in ('TN', 'THACO')) then false end,
    'thi_truong', max(a.name) filter (where a.tag = 'THI_TRUONG'),
    'mien', max(a.name) filter (where a.tag = 'MIEN'),
    'tap_doan', max(a.name) filter (where a.tag = 'TAP_DOAN'))
    from a
$$;
create or replace function public.kh_sub(p_node bigint) returns setof bigint
language sql stable security definer set search_path = public, pg_temp as $$
  with recursive s as (
    select p_node as id
    union
    select n.id from public.customer_node n join s on n.parent_id = s.id)
  select id from s
$$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 5. Số liệu PO: đã giao (chỉ BBGH ĐÃ DUYỆT), tiến độ, trạng thái, trễ hạn
-- ---------------------------------------------------------------------------------------------------------------------
-- Số đã đưa vào BBGH còn hiệu lực (chờ kiểm tra, chờ duyệt, đã duyệt) — để không lập vượt
create or replace function public.bb_noted(p_line bigint, p_delivery bigint default null, p_skip bigint default null) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(sum(l.qty), 0) from public.bb_note_line l join public.bb_note n on n.id = l.note_id
   where l.po_line_id = p_line and n.status in ('CHO_KT', 'CHO_DUYET', 'DA_DUYET')
     and (p_delivery is null or n.delivery_id = p_delivery) and (p_skip is null or n.id <> p_skip)
$$;
create or replace function public.bb_done(p_line bigint, p_delivery bigint default null) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(sum(l.qty), 0) from public.bb_note_line l join public.bb_note n on n.id = l.note_id
   where l.po_line_id = p_line and n.status = 'DA_DUYET' and (p_delivery is null or n.delivery_id = p_delivery)
$$;

-- % sản xuất của hạng mục: theo LSX L (không có thì M); lệnh F và LSX hủy không tính
create or replace function public.po_line_prod(p_line bigint) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  with k as (
    select x.kind, k.qty, coalesce(s.pct, 0) as pct
      from public.lsx_po_line k join public.lsx_plan x on x.code = k.lsx_code
      left join public.lsx_summary s on s.lsx = x.code
     where k.line_id = p_line and x.status <> 'HUY' and x.kind <> 'F'),
  u as (select * from k where kind = 'L' or not exists (select 1 from k where kind = 'L'))
  -- coalesce ĐẶT TRONG least: least(100, null) trong PostgreSQL trả 100, hạng mục chưa có LSX sẽ thành 100%
  select least(100, coalesce(round(sum(u.qty * u.pct) / nullif((select l.qty from public.po_line l where l.id = p_line), 0), 1), 0)) from u
$$;
-- Tỷ lệ bộ đã xong công đoạn cuối của LSX (chi tiết ít nhất quyết định) — chỉ để gợi ý "sẵn sàng giao"
create or replace function public.lsx_ready_ratio(p_code text) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(min(least(1, coalesce((select sum(s.qty) from public.item_stage_summary s
           where s.item_id = i.id and s.k = jsonb_array_length(i.steps) - 1), 0) / nullif(i.qty_required, 0))), 0)
    from public.items i
   where i.lsx = p_code and i.cancel_at is null and i.qty_required > 0 and jsonb_typeof(i.steps) = 'array' and jsonb_array_length(i.steps) > 0
$$;

-- Gợi ý "sẵn sàng giao": số xong công đoạn cuối trừ số đã lập BBGH. Chỉ để gợi ý, không tính là đã giao.
create or replace function public.po_line_ready(p_line bigint) returns numeric
language sql stable security definer set search_path = public, pg_temp as $$
  select greatest(0, least((select qty from public.po_line where id = p_line),
    coalesce((select sum(floor(k.qty * public.lsx_ready_ratio(k.lsx_code))) from public.lsx_po_line k
      join public.lsx_plan z on z.code = k.lsx_code where k.line_id = p_line and z.status <> 'HUY' and z.kind <> 'F'), 0)) - public.bb_noted(p_line))
$$;

create or replace function public.dh_delay(p_due date, p_start date, p_done boolean, p_pct numeric) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  with r as (select coalesce((value ->> 'risk_days')::int, 7) as d, coalesce((value ->> 'risk_pct')::numeric, 80) as p,
                    coalesce((value ->> 'gap_pct')::numeric, 15) as g
               from (select (select value from public.app_settings where key = 'delay_rules') as value) z),
       t as (select public.v8_today() as today)
  select case
    when p_done then 'HOAN_THANH'
    when p_due < t.today then 'TRE'
    when p_due - t.today <= r.d and p_pct < r.p then 'NGUY_CO'
    when p_due > p_start and least(1, greatest(0, (t.today - p_start)::numeric / (p_due - p_start))) * 100 - p_pct > r.g then 'NGUY_CO'
    else 'DUNG' end
  from r, t
$$;

-- Các đợt giao của PO kèm số đã giao, ngày hoàn tất, cảnh báo
create or replace function public.po_batches(p_po bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(z.j order by z.due, z.no), '[]'::jsonb) from (
    select d.no, d.due, jsonb_build_object('id', d.id, 'no', d.no, 'due', d.due, 'note', d.note,
        'lines', q.lines, 'qty', q.qty, 'delivered', q.done, 'done', q.done >= q.qty,
        'done_date', case when q.done >= q.qty then q.last_date end,
        'on_time', case when q.done >= q.qty then q.last_date <= d.due end,
        'delay', case when p.status_manual is null then
                   public.dh_delay(d.due, p.po_date, q.done >= q.qty, greatest(q.prod, case when q.qty > 0 then 100 * q.done / q.qty else 0 end)) end) as j
      from public.po_delivery d
      join public.po p on p.id = d.po_id
      cross join lateral (
        select coalesce(jsonb_agg(jsonb_build_object('line_id', dl.line_id, 'seq', l.seq, 'name', l.name, 'unit', l.unit, 'qty', dl.qty,
                      'delivered', public.bb_done(dl.line_id, d.id), 'noted', public.bb_noted(dl.line_id, d.id), 'ready', public.po_line_ready(dl.line_id)) order by l.seq), '[]'::jsonb) as lines,
               coalesce(sum(dl.qty), 0) as qty,
               coalesce(sum(least(dl.qty, public.bb_done(dl.line_id, d.id))), 0) as done,
               coalesce(sum(dl.qty * public.po_line_prod(dl.line_id)) / nullif(sum(dl.qty), 0), 0) as prod,
               (select max(n.deliver_date) from public.bb_note n where n.delivery_id = d.id and n.status = 'DA_DUYET') as last_date
          from public.po_delivery_line dl join public.po_line l on l.id = dl.line_id
         where dl.delivery_id = d.id) q
     where d.po_id = p_po) z
$$;

-- Dòng tổng hợp một PO (danh sách, tổng quan). Số tiền null khi p_gia = false.
create or replace function public.po_row(p public.po, p_gia boolean) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with l as (
    select count(*) as n, coalesce(sum(x.qty), 0) as qty, coalesce(sum(least(x.qty, public.bb_done(x.id))), 0) as done,
           coalesce(sum(x.qty * greatest(public.po_line_prod(x.id), 100 * least(x.qty, public.bb_done(x.id)) / x.qty)) / nullif(sum(x.qty), 0), 0) as pct,
           sum(x.qty * x.price_usd) as usd, sum(x.qty * x.price_vnd) as vnd, min(x.due) as due_min, max(x.due) as due_max
      from public.po_line x where x.po_id = p.id),
  b as (select jsonb_array_elements(public.po_batches(p.id)) as j),
  s as (
    select count(*) as n_batch,
           count(*) filter (where (j ->> 'done')::boolean) as n_done,
           count(*) filter (where (j ->> 'on_time')::boolean) as n_on_time,
           count(*) filter (where j ->> 'delay' = 'TRE') as n_late,
           count(*) filter (where j ->> 'delay' = 'NGUY_CO') as n_risk,
           min((j ->> 'due')::date) filter (where not (j ->> 'done')::boolean) as next_due
      from b),
  c as (select k.id, k.code, k.name, k.node_id from public.customer k where k.id = p.customer_id)
  select jsonb_build_object('id', p.id, 'po_no', p.po_no, 'po_date', p.po_date, 'plant', p.plant, 'project', p.project,
    'customer_id', c.id, 'customer_code', c.code, 'customer_name', c.name, 'node_id', c.node_id, 'attrs', public.kh_attrs(c.node_id),
    'status', coalesce(p.status_manual,
        case when l.n > 0 and l.done >= l.qty then 'HOAN_THANH'
             when l.done > 0 then 'DANG_GIAO'
             when exists (select 1 from public.lsx_plan x where x.po_id = p.id and x.status <> 'HUY') then 'DANG_SX'
             else 'TIEP_NHAN' end),
    'status_reason', p.status_reason,
    'delay', case when p.status_manual is not null then null when s.n_late > 0 then 'TRE' when s.n_risk > 0 then 'NGUY_CO'
                  when s.n_batch > 0 and s.n_done = s.n_batch then 'HOAN_THANH' else 'DUNG' end,
    'n_lines', l.n, 'qty', l.qty, 'delivered', l.done, 'pct', round(l.pct), 'due_min', l.due_min, 'due_max', l.due_max, 'next_due', s.next_due,
    'n_batch', s.n_batch, 'n_done', s.n_done, 'n_on_time', s.n_on_time,
    'value_usd', case when p_gia then coalesce(p.value_usd, l.usd) end,
    'value_vnd', case when p_gia then coalesce(p.value_vnd, l.vnd) end)
    from l, s, c
$$;

-- Theo dõi giao hàng: mọi đợt giao của các PO chưa hủy
create or replace function public.giao_hang_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('po.x');
  return coalesce((select jsonb_agg(b.j || jsonb_build_object('po_id', p.id, 'po_no', p.po_no, 'customer_name', k.name, 'plant', p.plant,
      'status_manual', p.status_manual) order by b.j ->> 'due', p.po_no)
    from public.po p join public.customer k on k.id = p.customer_id cross join lateral jsonb_array_elements(public.po_batches(p.id)) b(j)
   where p.status_manual is distinct from 'HUY'), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 6. Khách hàng
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.kh_tree() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare g boolean;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  return (
    with r as (select public.po_row(p, g) as j from public.po p where p.status_manual is distinct from 'HUY'),
    m as (select (j ->> 'node_id')::bigint as node, (j ->> 'customer_id')::bigint as cus,
                 (j ->> 'value_usd')::numeric as usd, (j ->> 'value_vnd')::numeric as vnd, j ->> 'delay' as delay from r)
    select jsonb_build_object('can_gia', g,
      'nodes', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'parent_id', n.parent_id, 'name', n.name, 'tag', n.tag, 'sort', n.sort,
                   'n_po', a.n, 'n_late', a.late, 'usd', a.usd, 'vnd', a.vnd) order by n.sort, n.id)
                 from public.customer_node n cross join lateral (
                   select count(*) as n, count(*) filter (where m.delay = 'TRE') as late, sum(m.usd) as usd, sum(m.vnd) as vnd
                     from m where m.node in (select public.kh_sub(n.id))) a), '[]'::jsonb),
      'customers', coalesce((select jsonb_agg(to_jsonb(k) || jsonb_build_object('attrs', public.kh_attrs(k.node_id),
                   'n_po', (select count(*) from m where m.cus = k.id)) order by k.name) from public.customer k), '[]'::jsonb)));
end $$;

create or replace function public.kh_node_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := (p ->> 'id')::bigint; par bigint := (p ->> 'parent_id')::bigint; nmx text := public.v8_trim(p ->> 'name');
        tg text := nullif(public.v8_trim(p ->> 'tag'), ''); r public.customer_node;
begin
  perform public.perm_admin();
  if nmx = '' then raise exception 'Chưa nhập tên nhánh'; end if;
  if v_id is not null and par is not null and par in (select public.kh_sub(v_id)) then raise exception 'Không chuyển một nhánh vào bên trong chính nó'; end if;
  if v_id is null then
    insert into public.customer_node (parent_id, name, tag, sort)
    values (par, nmx, tg, coalesce((select max(sort) + 1 from public.customer_node x where x.parent_id is not distinct from par), 1)) returning * into r;
  else
    update public.customer_node x set parent_id = par, name = nmx, tag = tg,
           sort = case when x.parent_id is distinct from par then coalesce((select max(z.sort) + 1 from public.customer_node z where z.parent_id is not distinct from par), 1) else x.sort end
     where x.id = v_id returning * into r;
    if not found then raise exception 'Không tìm thấy nhánh'; end if;
    update public.customer k set name = nmx where k.node_id = v_id and k.is_node;       -- khách chính là nút: đổi tên theo
  end if;
  perform public.dh_log_add('kh', r.id, 'Sửa cây khách hàng', nmx);
  return to_jsonb(r);
end $$;

create or replace function public.kh_node_move(p_id bigint, p_dir int) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare par bigint; ids bigint[]; i int; j int; t bigint;
begin
  perform public.perm_admin();
  select parent_id into par from public.customer_node where id = p_id;
  if not found then raise exception 'Không tìm thấy nhánh'; end if;
  ids := array(select id from public.customer_node where parent_id is not distinct from par order by sort, id);
  i := array_position(ids, p_id); j := i + sign(p_dir);
  if j < 1 or j > cardinality(ids) then return; end if;
  t := ids[j]; ids[j] := ids[i]; ids[i] := t;
  update public.customer_node n set sort = u.o from unnest(ids) with ordinality u(id, o) where n.id = u.id;
end $$;

create or replace function public.kh_node_delete(p_id bigint) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_admin();
  if exists (select 1 from public.customer_node where parent_id = p_id) then raise exception 'Nhánh còn nhánh con, không xóa được'; end if;
  if exists (select 1 from public.customer where node_id = p_id) then raise exception 'Nhánh còn khách hàng, không xóa được'; end if;
  delete from public.customer_node where id = p_id;
end $$;

create or replace function public.kh_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := (p ->> 'id')::bigint; node bigint := (p ->> 'node_id')::bigint; cd text := upper(public.v8_trim(p ->> 'code'));
        nmx text := public.v8_trim(p ->> 'name'); slf boolean := coalesce((p ->> 'is_node')::boolean, false); r public.customer;
begin
  perform public.dh_need('po.t', 'po.s');
  if not exists (select 1 from public.customer_node where id = node) then raise exception 'Chưa chọn nhánh trên cây khách hàng'; end if;
  if slf then nmx := (select name from public.customer_node where id = node); end if;
  if cd = '' then raise exception 'Chưa nhập mã khách hàng'; end if;
  if nmx = '' then raise exception 'Chưa nhập tên khách hàng'; end if;
  if exists (select 1 from public.customer where upper(btrim(code)) = cd and id is distinct from v_id) then raise exception 'Mã khách hàng “%” đã có', cd; end if;
  if slf and exists (select 1 from public.customer where node_id = node and is_node and id is distinct from v_id) then raise exception 'Nút này đã có khách đại diện'; end if;
  if v_id is null then
    insert into public.customer (node_id, code, name, tax_code, address, contact, phone, email, is_node)
    values (node, cd, nmx, nullif(public.v8_trim(p ->> 'tax_code'), ''), nullif(public.v8_trim(p ->> 'address'), ''),
            nullif(public.v8_trim(p ->> 'contact'), ''), nullif(public.v8_trim(p ->> 'phone'), ''), nullif(public.v8_trim(p ->> 'email'), ''), slf)
    returning * into r;
  else
    update public.customer set node_id = node, code = cd, name = nmx, tax_code = nullif(public.v8_trim(p ->> 'tax_code'), ''),
      address = nullif(public.v8_trim(p ->> 'address'), ''), contact = nullif(public.v8_trim(p ->> 'contact'), ''),
      phone = nullif(public.v8_trim(p ->> 'phone'), ''), email = nullif(public.v8_trim(p ->> 'email'), ''), is_node = slf,
      active = coalesce((p ->> 'active')::boolean, active)
     where id = v_id returning * into r;
    if not found then raise exception 'Không tìm thấy khách hàng'; end if;
  end if;
  perform public.dh_log_add('kh_cus', r.id, case when v_id is null then 'Thêm khách hàng' else 'Sửa khách hàng' end, cd || ' · ' || nmx);
  return to_jsonb(r);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 7. PO
-- ---------------------------------------------------------------------------------------------------------------------
-- Ghi PO (nội bộ — nơi gọi đã kiểm quyền). p_gia = false: không đọc số tiền gửi lên, giữ nguyên số tiền đang có.
create or replace function public.po_write(p jsonb, p_gia boolean) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id bigint := (p ->> 'id')::bigint; old public.po; cus bigint := (p ->> 'customer_id')::bigint;
  v_no text := public.v8_trim(p ->> 'po_no'); d date; pl text := upper(public.v8_trim(p ->> 'plant'));
  e jsonb; el jsonb; i int := 0; lid bigint; ids bigint[] := '{}'; keep bigint[] := '{}'; bid bigint; bkeep bigint[] := '{}';
  q numeric; due_ date; pu numeric; pv numeric; vu numeric; vv numeric; ol public.po_line; has_lsx boolean;
  chg text[] := '{}'; mch text[] := '{}'; due_old text; due_new text; batches jsonb; bno int;
begin
  if not exists (select 1 from public.customer where id = cus) then raise exception 'Chưa chọn khách hàng'; end if;
  if v_no = '' then raise exception 'Chưa nhập số PO'; end if;
  if length(v_no) > 100 then raise exception 'Số PO tối đa 100 ký tự'; end if;
  d := public.dh_date(p ->> 'po_date', 'Ngày PO');
  if d is null then raise exception 'Chưa nhập ngày PO'; end if;
  if pl not in ('THCK', 'NMK', 'TBCD') then raise exception 'Chưa chọn nhà máy đầu mối (THCK, NMK, TBCD)'; end if;
  if exists (select 1 from public.po x where x.customer_id = cus and lower(btrim(x.po_no)) = lower(v_no) and x.id is distinct from v_id) then
    raise exception 'Số PO “%” đã có của khách hàng này', v_no;
  end if;
  if jsonb_typeof(p -> 'lines') is distinct from 'array' or jsonb_array_length(p -> 'lines') = 0 then raise exception 'PO phải có ít nhất một hạng mục'; end if;

  if v_id is null then
    vu := case when p_gia then public.dh_num(p ->> 'value_usd', 'Giá trị USD') end;
    vv := case when p_gia then public.dh_num(p ->> 'value_vnd', 'Giá trị VNĐ') end;
    insert into public.po (customer_id, po_no, po_date, plant, project, note, value_usd, value_vnd, quote_id, created_by, created_name)
    values (cus, v_no, d, pl, public.v8_trim(p ->> 'project'), nullif(public.v8_trim(p ->> 'note'), ''), vu, vv,
            (p ->> 'quote_id')::bigint, auth.uid(), public.cfg_me())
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
    if old.po_date <> d then chg := chg || ('Ngày PO: ' || old.po_date || ' → ' || d); end if;
    if old.plant <> pl then chg := chg || ('Đầu mối: ' || old.plant || ' → ' || pl); end if;
    if old.customer_id <> cus then chg := chg || 'Đổi khách hàng'::text; end if;
    if old.project <> public.v8_trim(p ->> 'project') then chg := chg || ('Dự án: ' || public.v8_trim(p ->> 'project')); end if;
    if old.value_usd is distinct from vu then mch := mch || ('Giá trị USD: ' || coalesce(old.value_usd::text, '—') || ' → ' || coalesce(vu::text, '—')); end if;
    if old.value_vnd is distinct from vv then mch := mch || ('Giá trị VNĐ: ' || coalesce(old.value_vnd::text, '—') || ' → ' || coalesce(vv::text, '—')); end if;
    due_old := (select string_agg(no || ':' || due, ', ' order by due, no) from public.po_delivery where po_id = v_id);
    update public.po set customer_id = cus, po_no = v_no, po_date = d, plant = pl, project = public.v8_trim(p ->> 'project'),
           note = nullif(public.v8_trim(p ->> 'note'), ''), value_usd = vu, value_vnd = vv where id = v_id;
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

create or replace function public.po_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need(case when p ->> 'id' is null then 'po.t' else 'po.s' end);
  return jsonb_build_object('id', public.po_write(p, public.can_do('po.gia')));
end $$;

create or replace function public.po_list(p jsonb default '{}') returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare g boolean; q text := lower(public.v8_trim(p ->> 'q')); nd bigint := (p ->> 'node_id')::bigint;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  return jsonb_build_object('can_gia', g, 'rows', coalesce((
    select jsonb_agg(z.j order by z.po_date desc, z.id desc) from (
      select x.id, x.po_date, public.po_row(x, g) as j
        from public.po x join public.customer k on k.id = x.customer_id
       where (q = '' or position(q in lower(x.po_no || ' ' || k.name || ' ' || k.code || ' ' || x.project)) > 0)
         and (nd is null or k.node_id in (select public.kh_sub(nd)))
         and (coalesce(p ->> 'plant', '') = '' or x.plant = p ->> 'plant')) z
     where (coalesce(p ->> 'status', '') = '' or z.j ->> 'status' = p ->> 'status')
       and (coalesce(p ->> 'delay', '') = '' or z.j ->> 'delay' = p ->> 'delay')), '[]'::jsonb));
end $$;

create or replace function public.po_get(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare g boolean; x public.po;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  select * into x from public.po where id = p_id;
  if not found then raise exception 'Không tìm thấy PO'; end if;
  return public.po_row(x, g) || jsonb_build_object('can_gia', g, 'note', x.note, 'created_name', x.created_name, 'created_at', x.created_at,
    'input_usd', case when g then x.value_usd end, 'input_vnd', case when g then x.value_vnd end,
    'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'seq', l.seq, 'name', l.name, 'code', l.code, 'qty', l.qty, 'unit', l.unit,
        'due', l.due, 'price_usd', case when g then l.price_usd end, 'price_vnd', case when g then l.price_vnd end,
        'delivered', public.bb_done(l.id), 'noted', public.bb_noted(l.id), 'prod', public.po_line_prod(l.id),
        'ready', public.po_line_ready(l.id),
        'qty_l', coalesce((select sum(k.qty) from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code
                    where k.line_id = l.id and z.kind = 'L' and z.status <> 'HUY'), 0)) order by l.seq)
      from public.po_line l where l.po_id = p_id), '[]'::jsonb),
    'batches', public.po_batches(p_id),
    'lsx', coalesce((select jsonb_agg(jsonb_build_object('code', z.code, 'kind', z.kind, 'src', z.src, 'status', z.status,
        'order_name', z.order_name, 'pct', coalesce((select s.pct from public.lsx_summary s where s.lsx = z.code), 0),
        'lines', coalesce((select jsonb_agg(jsonb_build_object('line_id', k.line_id, 'qty', k.qty)) from public.lsx_po_line k where k.lsx_code = z.code), '[]'::jsonb))
        order by z.yyyymm, z.seq) from public.lsx_plan z where z.po_id = p_id), '[]'::jsonb),
    'notes', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'doc_no', n.doc_no, 'status', n.status, 'deliver_date', n.deliver_date,
        'qty', (select sum(bl.qty) from public.bb_note_line bl where bl.note_id = n.id), 'created_name', n.created_name) order by n.id)
        from public.bb_note n where n.po_id = p_id), '[]'::jsonb),
    'comms', coalesce((select jsonb_agg(to_jsonb(c) order by c.id desc) from public.po_comm c where c.po_id = p_id), '[]'::jsonb),
    'files', public.dh_files('po', p_id),
    'logs', public.dh_logs('po', p_id, g));
end $$;

create or replace function public.po_set_status(p_id bigint, p_status text, p_reason text default null) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare s text := nullif(upper(public.v8_trim(p_status)), ''); why text := public.v8_trim(p_reason); x public.po;
begin
  perform public.dh_need('po.s');
  select * into x from public.po where id = p_id for update;
  if not found then raise exception 'Không tìm thấy PO'; end if;
  if s is not null and s not in ('TAM_DUNG', 'HUY') then raise exception 'Trạng thái không hợp lệ'; end if;
  if x.status_manual = 'HUY' then raise exception 'PO đã hủy'; end if;
  if s is not null and why = '' then raise exception 'Tạm dừng / hủy PO phải ghi lý do'; end if;
  if s = 'HUY' then
    if exists (select 1 from public.lsx_plan z where z.po_id = p_id and z.status <> 'HUY') then
      raise exception 'PO đã có LSX: hủy PO phải đi qua Dừng / hủy LSX trước (phân hệ Kế hoạch)';
    end if;
    if exists (select 1 from public.bb_note n where n.po_id = p_id and n.status <> 'HUY') then raise exception 'PO đã có BBGH, không hủy được'; end if;
  end if;
  update public.po set status_manual = s, status_reason = case when s is null then null else why end where id = p_id;
  perform public.dh_log_add('po', p_id, case s when 'HUY' then 'Hủy PO' when 'TAM_DUNG' then 'Tạm dừng PO' else 'Tiếp tục PO' end, why);
end $$;

create or replace function public.po_comm_add(p_id bigint, p_content text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('po.t', 'po.s');
  if public.v8_trim(p_content) = '' then raise exception 'Chưa nhập nội dung trao đổi'; end if;
  if length(p_content) > 4000 then raise exception 'Nội dung tối đa 4.000 ký tự'; end if;
  if not exists (select 1 from public.po where id = p_id) then raise exception 'Không tìm thấy PO'; end if;
  insert into public.po_comm (po_id, content, by_id, by_name) values (p_id, btrim(p_content), auth.uid(), public.cfg_me());
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 8. LSX ↔ hạng mục PO
-- ---------------------------------------------------------------------------------------------------------------------
-- LSX chỉ gồm hạng mục của CÙNG một PO (áp dụng cho mọi đường ghi)
create or replace function public.lsx_po_line_chk() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare p_po bigint; l_po bigint; x public.lsx_plan;
begin
  select po_id into p_po from public.po_line where id = new.line_id;
  select * into x from public.lsx_plan where code = new.lsx_code for update;
  select l.po_id into l_po from public.lsx_po_line k join public.po_line l on l.id = k.line_id
   where k.lsx_code = new.lsx_code and k.line_id <> new.line_id limit 1;
  if (x.po_id is not null and x.po_id <> p_po) or (l_po is not null and l_po <> p_po) then
    raise exception 'LSX % thuộc PO khác: một LSX chỉ gồm hạng mục của cùng một PO', new.lsx_code;
  end if;
  return new;
end $$;
drop trigger if exists lsx_po_line_chk on public.lsx_po_line;
create trigger lsx_po_line_chk before insert or update on public.lsx_po_line for each row execute function public.lsx_po_line_chk();

-- LSX được gán số PO (tạo, gắn PO bổ sung): tự ghép po_id khi số PO chỉ có ở một PO
create or replace function public.lsx_plan_po_match() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.po_id is null and btrim(coalesce(new.po, '')) <> ''
     and (select count(*) from public.po x where lower(btrim(x.po_no)) = lower(btrim(new.po))) = 1 then
    new.po_id := (select id from public.po x where lower(btrim(x.po_no)) = lower(btrim(new.po)));
  end if;
  return new;
end $$;
drop trigger if exists lsx_plan_po_match on public.lsx_plan;
create trigger lsx_plan_po_match before insert or update of po on public.lsx_plan for each row execute function public.lsx_plan_po_match();

-- Ghi danh sách hạng mục của một LSX (nội bộ). Trả cảnh báo vượt số lượng PO.
create or replace function public.lsx_lines_write(p_code text, p_lines jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; e jsonb; l public.po_line; q numeric; poid bigint; pon text; warn jsonb;
begin
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code) for update;
  if not found then raise exception 'Không tìm thấy LSX %', p_code; end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
  if jsonb_typeof(p_lines) is distinct from 'array' then raise exception 'Tham số hạng mục không hợp lệ'; end if;
  delete from public.lsx_po_line where lsx_code = x.code;
  for e in select z from jsonb_array_elements(p_lines) z loop
    select * into l from public.po_line where id = (e ->> 'line_id')::bigint;
    if not found then raise exception 'Không tìm thấy hạng mục PO'; end if;
    q := public.dh_num(e ->> 'qty', 'Số lượng cho hạng mục ' || l.name);
    if q is null or q <= 0 then raise exception 'Số lượng của hạng mục “%” phải lớn hơn 0', l.name; end if;
    if poid is not null and poid <> l.po_id then raise exception 'Một LSX chỉ gồm hạng mục của cùng một PO'; end if;
    poid := l.po_id;
    insert into public.lsx_po_line (lsx_code, line_id, qty) values (x.code, l.id, q);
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
  select coalesce(jsonb_agg(format('%s: các LSX L cộng %s, vượt số lượng PO %s', z.name, z.tong, z.qty)), '[]'::jsonb) into warn from (
    select l2.name, l2.qty, sum(k.qty) as tong
      from public.po_line l2 join public.lsx_po_line k on k.line_id = l2.id join public.lsx_plan y on y.code = k.lsx_code
     where y.kind = 'L' and y.status <> 'HUY' and l2.po_id = poid
     group by l2.id, l2.name, l2.qty having sum(k.qty) > l2.qty) z;
  return jsonb_build_object('code', x.code, 'warnings', warn);
end $$;

create or replace function public.lsx_lines_set(p_code text, p_lines jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('po.s', 'data.t');
  if not public.can_do('po.x') then raise exception 'Bạn chưa được cấp quyền “Đơn hàng · Xem”.'; end if;
  return public.lsx_lines_write(p_code, p_lines);
end $$;

-- LSX có thể nối vào PO: đã thuộc PO này, hoặc chưa thuộc PO nào (số PO trống hoặc trùng)
create or replace function public.lsx_for_po(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('po.x');
  return coalesce((select jsonb_agg(jsonb_build_object('code', x.code, 'kind', x.kind, 'order_name', x.order_name) order by x.yyyymm desc, x.seq desc)
    from public.lsx_plan x join public.po p on p.id = p_id
   where x.status <> 'HUY' and (x.po_id = p_id or (x.po_id is null and (btrim(x.po) = '' or lower(btrim(x.po)) = lower(btrim(p.po_no)))))), '[]'::jsonb);
end $$;

-- Dựng lại (0027): LSX nguồn PO phải chọn PO đã nhập và hạng mục của PO đó (p.lines = [{line_id, qty}])
create or replace function public.lsx_create(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r jsonb; pon text; n int; w jsonb; src_ text; kd text;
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
    r := public.lsx_issue(p || jsonb_build_object('po', pon), null, auth.uid(), public.cfg_me());
    update public.lsx_plan set po_id = (select po_id from public.po_line where id = (p -> 'lines' -> 0 ->> 'line_id')::bigint) where code = r ->> 'code';
    w := public.lsx_lines_write(r ->> 'code', p -> 'lines');
    return r || jsonb_build_object('warnings', w -> 'warnings');
  end if;
  return public.lsx_issue(p, null, auth.uid(), public.cfg_me());
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 9. Báo giá
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.bg_row(q public.quote, p_gia boolean) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', q.id, 'quote_no', q.quote_no, 'quote_date', q.quote_date, 'valid_to', q.valid_to, 'plant', q.plant,
    'project', q.project, 'status', q.status, 'reject_reason', q.reject_reason, 'po_id', q.po_id, 'note', q.note,
    'customer_id', q.customer_id, 'customer_name', k.name, 'customer_code', k.code, 'n_lines', l.n,
    'value_usd', case when p_gia then coalesce(q.value_usd, l.usd) end, 'value_vnd', case when p_gia then coalesce(q.value_vnd, l.vnd) end)
    from public.customer k,
         (select count(*) as n, sum(qty * price_usd) as usd, sum(qty * price_vnd) as vnd from public.quote_line where quote_id = q.id) l
   where k.id = q.customer_id
$$;
create or replace function public.bg_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare g boolean;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  return jsonb_build_object('can_gia', g, 'rows', coalesce((select jsonb_agg(public.bg_row(q, g) order by q.id desc) from public.quote q), '[]'::jsonb));
end $$;
create or replace function public.bg_get(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare g boolean; q public.quote;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  select * into q from public.quote where id = p_id;
  if not found then raise exception 'Không tìm thấy báo giá'; end if;
  return public.bg_row(q, g) || jsonb_build_object('can_gia', g,
    'input_usd', case when g then q.value_usd end, 'input_vnd', case when g then q.value_vnd end,
    'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name, 'code', l.code, 'qty', l.qty, 'unit', l.unit, 'due', l.due,
        'price_usd', case when g then l.price_usd end, 'price_vnd', case when g then l.price_vnd end) order by l.seq)
        from public.quote_line l where l.quote_id = p_id), '[]'::jsonb),
    'files', public.dh_files('bg', p_id), 'logs', public.dh_logs('bg', p_id, g));
end $$;

create or replace function public.bg_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare g boolean; v_id bigint := (p ->> 'id')::bigint; old public.quote; e jsonb; i int := 0; qn text := public.v8_trim(p ->> 'quote_no');
        pl text := upper(public.v8_trim(p ->> 'plant')); d date; q numeric; ol public.quote_line[]; o public.quote_line; vu numeric; vv numeric;
begin
  perform public.dh_need(case when p ->> 'id' is null then 'po.t' else 'po.s' end);
  g := public.can_do('po.gia');
  if qn = '' then raise exception 'Chưa nhập số báo giá'; end if;
  if not exists (select 1 from public.customer where id = (p ->> 'customer_id')::bigint) then raise exception 'Chưa chọn khách hàng'; end if;
  d := public.dh_date(p ->> 'quote_date', 'Ngày báo giá');
  if d is null then raise exception 'Chưa nhập ngày báo giá'; end if;
  if pl not in ('THCK', 'NMK', 'TBCD') then raise exception 'Chưa chọn nhà máy đầu mối'; end if;
  if exists (select 1 from public.quote x where lower(btrim(x.quote_no)) = lower(qn) and x.id is distinct from v_id) then raise exception 'Số báo giá “%” đã có', qn; end if;
  if jsonb_typeof(p -> 'lines') is distinct from 'array' or jsonb_array_length(p -> 'lines') = 0 then raise exception 'Báo giá phải có ít nhất một hạng mục'; end if;
  if v_id is not null then
    select * into old from public.quote where id = v_id for update;
    if not found then raise exception 'Không tìm thấy báo giá'; end if;
    if old.status <> 'NHAP' then raise exception 'Chỉ sửa được báo giá đang soạn (chưa gửi khách)'; end if;
    ol := array(select l from public.quote_line l where l.quote_id = v_id);
  end if;
  vu := case when g then public.dh_num(p ->> 'value_usd', 'Giá trị USD') else old.value_usd end;
  vv := case when g then public.dh_num(p ->> 'value_vnd', 'Giá trị VNĐ') else old.value_vnd end;
  if v_id is null then
    insert into public.quote (quote_no, customer_id, quote_date, valid_to, plant, project, note, value_usd, value_vnd, created_by, created_name)
    values (qn, (p ->> 'customer_id')::bigint, d, public.dh_date(p ->> 'valid_to', 'Hiệu lực đến'), pl, public.v8_trim(p ->> 'project'),
            nullif(public.v8_trim(p ->> 'note'), ''), vu, vv, auth.uid(), public.cfg_me()) returning id into v_id;
    perform public.dh_log_add('bg', v_id, 'Lập báo giá', qn);
  else
    update public.quote set quote_no = qn, customer_id = (p ->> 'customer_id')::bigint, quote_date = d,
           valid_to = public.dh_date(p ->> 'valid_to', 'Hiệu lực đến'), plant = pl, project = public.v8_trim(p ->> 'project'),
           note = nullif(public.v8_trim(p ->> 'note'), ''), value_usd = vu, value_vnd = vv where id = v_id;
    delete from public.quote_line where quote_id = v_id;
    perform public.dh_log_add('bg', v_id, 'Sửa báo giá', qn);
  end if;
  for e in select x from jsonb_array_elements(p -> 'lines') x loop
    i := i + 1; o := null;
    select * into o from unnest(ol) z where z.id = (e ->> 'id')::bigint;
    q := public.dh_num(e ->> 'qty', 'Hạng mục ' || i || ': số lượng');
    if public.v8_trim(e ->> 'name') = '' then raise exception 'Hạng mục %: chưa nhập tên', i; end if;
    if q is null or q <= 0 then raise exception 'Hạng mục %: số lượng phải lớn hơn 0', i; end if;
    if public.v8_trim(e ->> 'unit') = '' then raise exception 'Hạng mục %: chưa nhập ĐVT', i; end if;
    insert into public.quote_line (quote_id, seq, name, code, qty, unit, price_usd, price_vnd, due)
    values (v_id, i, public.v8_trim(e ->> 'name'), nullif(public.v8_trim(e ->> 'code'), ''), q, public.v8_trim(e ->> 'unit'),
            case when g then public.dh_num(e ->> 'price_usd', 'Đơn giá USD') else o.price_usd end,
            case when g then public.dh_num(e ->> 'price_vnd', 'Đơn giá VNĐ') else o.price_vnd end,
            public.dh_date(e ->> 'due', 'Hạng mục ' || i || ': hạn giao'));
  end loop;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function public.bg_status(p_id bigint, p_status text, p_reason text default null) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare q public.quote; s text := upper(public.v8_trim(p_status));
begin
  perform public.dh_need('po.s', 'po.t');
  select * into q from public.quote where id = p_id for update;
  if not found then raise exception 'Không tìm thấy báo giá'; end if;
  if not ((q.status = 'NHAP' and s = 'DA_GUI') or (q.status = 'DA_GUI' and s in ('CHAP_NHAN', 'TU_CHOI'))) then
    raise exception 'Không chuyển được báo giá từ trạng thái này';
  end if;
  update public.quote set status = s, reject_reason = case when s = 'TU_CHOI' then nullif(public.v8_trim(p_reason), '') end where id = p_id;
  perform public.dh_log_add('bg', p_id, case s when 'DA_GUI' then 'Gửi khách' when 'CHAP_NHAN' then 'Khách chấp nhận' else 'Khách từ chối' end,
                            public.v8_trim(p_reason));
end $$;

-- Báo giá được chấp nhận → PO. p = {po_no, po_date, due (hạn cho hạng mục chưa có hạn)}
create or replace function public.bg_convert(p_id bigint, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare q public.quote; v_id bigint; d date;
begin
  perform public.dh_need('po.t');
  select * into q from public.quote where id = p_id for update;
  if not found then raise exception 'Không tìm thấy báo giá'; end if;
  if q.status <> 'CHAP_NHAN' then raise exception 'Chỉ chuyển thành PO khi khách đã chấp nhận báo giá'; end if;
  if q.po_id is not null then raise exception 'Báo giá này đã chuyển thành PO'; end if;
  d := public.dh_date(p ->> 'due', 'Hạn giao');
  if d is null and exists (select 1 from public.quote_line where quote_id = p_id and due is null) then raise exception 'Chưa nhập hạn giao'; end if;
  -- số tiền chép thẳng ở máy chủ, nên người chuyển không cần quyền xem giá
  v_id := public.po_write(jsonb_build_object('customer_id', q.customer_id, 'po_no', p ->> 'po_no', 'po_date', p ->> 'po_date', 'plant', q.plant,
    'project', q.project, 'note', q.note, 'quote_id', q.id, 'value_usd', q.value_usd::text, 'value_vnd', q.value_vnd::text,
    'lines', (select jsonb_agg(jsonb_build_object('name', l.name, 'code', l.code, 'qty', l.qty::text, 'unit', l.unit, 'due', coalesce(l.due, d)::text,
                 'price_usd', l.price_usd::text, 'price_vnd', l.price_vnd::text) order by l.seq) from public.quote_line l where l.quote_id = p_id)), true);
  update public.quote set po_id = v_id where id = p_id;
  perform public.dh_log_add('bg', p_id, 'Chuyển thành PO', public.v8_trim(p ->> 'po_no'));
  return jsonb_build_object('id', v_id);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 10. BBGH giao khách: Lập → Kiểm tra → Duyệt
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.bb_can_kt() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$ select public.is_active() and public.can_do('bbgh.kt') $$;
-- Duyệt: TP kế hoạch đúng nhà máy đầu mối (tắt được ở cấu hình), hoặc chức vụ được cấp “BBGH giao khách · Duyệt”.
-- Quản trị viên không được miễn (giống duyệt đề xuất LSX).
create or replace function public.bb_can_duyet(p_plant text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_active() and (
    (coalesce((select (value ->> 'duyet_tp_kh')::boolean from public.app_settings where key = 'bbgh_khach_ky'), true) and public.lsx_is_tpkh(p_plant))
    or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role <> 'admin' and jsonb_typeof(p.perms -> 'r') = 'array'
                 and (p.perms -> 'r') ? 'bbgh.duyet'))
$$;

create or replace function public.bb_row(n public.bb_note) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', n.id, 'doc_no', n.doc_no, 'status', n.status, 'deliver_date', n.deliver_date, 'note', n.note,
    'po_id', n.po_id, 'po_no', p.po_no, 'plant', p.plant, 'customer_name', k.name, 'delivery_id', n.delivery_id, 'batch_no', d.no, 'batch_due', d.due,
    'reject_reason', n.reject_reason, 'created_name', n.created_name, 'created_at', n.created_at, 'checked_name', n.checked_name,
    'checked_at', n.checked_at, 'approved_name', n.approved_name, 'approved_at', n.approved_at,
    'qty', (select sum(qty) from public.bb_note_line where note_id = n.id),
    'mine', n.created_by is not distinct from auth.uid(),
    'can_check', n.status = 'CHO_KT' and public.bb_can_kt() and n.created_by is distinct from auth.uid(),
    'can_approve', n.status = 'CHO_DUYET' and public.bb_can_duyet(p.plant) and n.created_by is distinct from auth.uid(),
    'can_edit', n.status in ('CHO_KT', 'TRA_LAI') and public.can_do('bbgh.lap') and n.created_by is not distinct from auth.uid())
    from public.po p join public.customer k on k.id = p.customer_id join public.po_delivery d on d.id = n.delivery_id
   where p.id = n.po_id
$$;
create or replace function public.bbgh_list(p_status text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('bbgh.x');
  return coalesce((select jsonb_agg(public.bb_row(n) order by n.id desc) from public.bb_note n
                    where n.kind = 'KHACH' and (coalesce(p_status, '') = '' or n.status = p_status)), '[]'::jsonb);
end $$;
create or replace function public.bbgh_get(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare n public.bb_note;
begin
  perform public.dh_need('bbgh.x');
  select * into n from public.bb_note where id = p_id and kind = 'KHACH';
  if not found then raise exception 'Không tìm thấy BBGH'; end if;
  return public.bb_row(n) || jsonb_build_object(
    'lines', coalesce((select jsonb_agg(jsonb_build_object('line_id', l.id, 'seq', l.seq, 'name', l.name, 'code', l.code, 'unit', l.unit, 'qty', bl.qty) order by l.seq)
                 from public.bb_note_line bl join public.po_line l on l.id = bl.po_line_id where bl.note_id = p_id), '[]'::jsonb),
    'files', public.dh_files('bb', p_id), 'logs', public.dh_logs('bb', p_id, false));
end $$;
-- PO còn hàng chưa lập BBGH (cho form lập biên bản; không có số tiền)
create or replace function public.bbgh_po_open() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('bbgh.lap');
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'po_no', p.po_no, 'customer_name', k.name, 'batches', public.po_batches(p.id)) order by p.id desc)
    from public.po p join public.customer k on k.id = p.customer_id
   where p.status_manual is null
     and exists (select 1 from public.po_line l where l.po_id = p.id and l.qty > public.bb_noted(l.id))), '[]'::jsonb);
end $$;

-- p = {id?, delivery_id, doc_no, deliver_date, note?, lines: [{line_id, qty}]}. Lập xong là gửi kiểm tra.
create or replace function public.bbgh_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := (p ->> 'id')::bigint; old public.bb_note; d public.po_delivery; x public.po; e jsonb; l public.po_line;
        q numeric; conlai numeric; plan_ numeric; no_ text := public.v8_trim(p ->> 'doc_no'); dd date;
begin
  perform public.dh_need('bbgh.lap');
  select * into d from public.po_delivery where id = (p ->> 'delivery_id')::bigint;
  if not found then raise exception 'Chưa chọn đợt giao'; end if;
  select * into x from public.po where id = d.po_id for update;           -- khóa PO: hai người lập cùng lúc không vượt
  if x.status_manual is not null then raise exception 'PO đang tạm dừng hoặc đã hủy, không lập BBGH'; end if;
  if no_ = '' then raise exception 'Chưa nhập số chứng từ'; end if;
  dd := public.dh_date(p ->> 'deliver_date', 'Ngày giao');
  if dd is null then raise exception 'Chưa nhập ngày giao'; end if;
  if dd > public.v8_today() then raise exception 'Ngày giao không được sau hôm nay'; end if;
  if v_id is not null then
    select * into old from public.bb_note where id = v_id and kind = 'KHACH' for update;
    if not found then raise exception 'Không tìm thấy BBGH'; end if;
    if old.status not in ('CHO_KT', 'TRA_LAI') then raise exception 'BBGH đã qua kiểm tra / đã duyệt, không sửa được'; end if;
    if old.created_by is distinct from auth.uid() then raise exception 'Chỉ người lập được sửa BBGH'; end if;
    if old.po_id <> x.id then raise exception 'Không đổi PO của BBGH đã lập'; end if;
  end if;
  if exists (select 1 from public.bb_note n where n.kind = 'KHACH' and n.status <> 'HUY' and lower(btrim(n.doc_no)) = lower(no_) and n.id is distinct from v_id) then
    raise exception 'Số chứng từ “%” đã có', no_;
  end if;
  if v_id is null then
    insert into public.bb_note (doc_no, po_id, delivery_id, deliver_date, note, created_by, created_name)
    values (no_, x.id, d.id, dd, nullif(public.v8_trim(p ->> 'note'), ''), auth.uid(), public.cfg_me()) returning id into v_id;
    perform public.dh_log_add('bb', v_id, 'Lập BBGH', no_);
  else
    update public.bb_note set doc_no = no_, delivery_id = d.id, deliver_date = dd, note = nullif(public.v8_trim(p ->> 'note'), ''),
           status = 'CHO_KT', reject_reason = null, checked_at = null, checked_by = null, checked_name = null where id = v_id;
    delete from public.bb_note_line where note_id = v_id;
    perform public.dh_log_add('bb', v_id, 'Sửa và gửi lại', no_);
  end if;
  for e in select z from jsonb_array_elements(case when jsonb_typeof(p -> 'lines') = 'array' then p -> 'lines' else '[]'::jsonb end) z loop
    q := public.dh_num(e ->> 'qty', 'Số lượng giao');
    continue when q is null or q = 0;
    select * into l from public.po_line where id = (e ->> 'line_id')::bigint and po_id = x.id;
    if not found then raise exception 'Hạng mục không thuộc PO này'; end if;
    select qty into plan_ from public.po_delivery_line where delivery_id = d.id and line_id = l.id;
    if not found then raise exception 'Hạng mục “%” không có trong đợt giao này', l.name; end if;
    conlai := l.qty - public.bb_noted(l.id, null, v_id);
    if q > conlai then raise exception 'Hạng mục “%”: giao % vượt số còn lại của PO (%)', l.name, q, conlai; end if;
    conlai := plan_ - public.bb_noted(l.id, d.id, v_id);
    if q > conlai then raise exception 'Hạng mục “%”: giao % vượt số còn lại của đợt % (%)', l.name, q, d.no, conlai; end if;
    insert into public.bb_note_line (note_id, po_line_id, qty) values (v_id, l.id, q);
  end loop;
  if not exists (select 1 from public.bb_note_line where note_id = v_id) then raise exception 'BBGH chưa có số lượng giao'; end if;
  if (select count(*) <> count(distinct po_line_id) from public.bb_note_line where note_id = v_id) then raise exception 'Hạng mục bị lặp'; end if;
  return jsonb_build_object('id', v_id);
end $$;

-- p_step = 'KT' (kiểm tra) | 'DUYET'. p_ok = false: trả về người lập, bắt buộc lý do
create or replace function public.bbgh_step(p_id bigint, p_step text, p_ok boolean, p_reason text default null) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare n public.bb_note; x public.po; why text := public.v8_trim(p_reason); s text := upper(public.v8_trim(p_step));
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  perform public.perm_need('bbgh.x');
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm'; end if;
  select * into n from public.bb_note where id = p_id and kind = 'KHACH' for update;
  if not found then raise exception 'Không tìm thấy BBGH'; end if;
  select * into x from public.po where id = n.po_id;
  if s = 'KT' then
    if not public.bb_can_kt() then raise exception 'Bạn không được kiểm tra BBGH giao khách'; end if;
    if n.status <> 'CHO_KT' then raise exception 'BBGH này không ở bước chờ kiểm tra'; end if;
  elsif s = 'DUYET' then
    if not public.bb_can_duyet(x.plant) then raise exception 'Chỉ TP kế hoạch nhà máy đầu mối % (hoặc chức vụ được cấp quyền duyệt) được duyệt BBGH này', x.plant; end if;
    if n.status <> 'CHO_DUYET' then raise exception 'BBGH này không ở bước chờ duyệt (phải kiểm tra trước)'; end if;
  else raise exception 'Bước không hợp lệ';
  end if;
  if n.created_by is not distinct from auth.uid() then raise exception 'Người lập không được tự kiểm tra / duyệt BBGH của mình'; end if;
  if not coalesce(p_ok, false) then
    if why = '' then raise exception 'Từ chối phải ghi lý do'; end if;
    update public.bb_note set status = 'TRA_LAI', reject_reason = why where id = p_id;
    perform public.dh_log_add('bb', p_id, case s when 'KT' then 'Kiểm tra: trả lại' else 'Duyệt: trả lại' end, why);
  elsif s = 'KT' then
    update public.bb_note set status = 'CHO_DUYET', checked_at = now(), checked_by = auth.uid(), checked_name = public.cfg_me() where id = p_id;
    perform public.dh_log_add('bb', p_id, 'Đã kiểm tra');
  else
    if x.status_manual is not null then raise exception 'PO đang tạm dừng hoặc đã hủy'; end if;
    update public.bb_note set status = 'DA_DUYET', approved_at = now(), approved_by = auth.uid(), approved_name = public.cfg_me() where id = p_id;
    perform public.dh_log_add('bb', p_id, 'Đã duyệt');
    perform public.dh_log_add('po', n.po_id, 'Đã giao theo BBGH', n.doc_no);
  end if;
end $$;

create or replace function public.bbgh_cancel(p_id bigint) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare n public.bb_note;
begin
  perform public.dh_need('bbgh.lap');
  select * into n from public.bb_note where id = p_id and kind = 'KHACH' for update;
  if not found then raise exception 'Không tìm thấy BBGH'; end if;
  if n.status = 'DA_DUYET' then raise exception 'BBGH đã duyệt thì khóa, không hủy được'; end if;
  if n.created_by is distinct from auth.uid() then raise exception 'Chỉ người lập được hủy BBGH'; end if;
  update public.bb_note set status = 'HUY' where id = p_id;
  perform public.dh_log_add('bb', p_id, 'Hủy BBGH');
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 11. Hồ sơ đính kèm (file trên Storage + đường link)
-- ---------------------------------------------------------------------------------------------------------------------
-- Đường dẫn: <po|bg|bb>/<id>/<tên ngẫu nhiên>.<đuôi>
create or replace function public.dh_ent_ok(p_ent text, p_id bigint) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select case p_ent
    when 'po' then public.can_do('po.t', 'po.s') and exists (select 1 from public.po where id = p_id)
    when 'bg' then public.can_do('po.t', 'po.s') and exists (select 1 from public.quote where id = p_id)
    when 'bb' then exists (select 1 from public.bb_note n where n.id = p_id and n.status <> 'DA_DUYET' and n.status <> 'HUY')
                   and public.can_do('bbgh.lap', 'po.s')
    else false end and public.is_active() and public.can_do('po.x')
$$;
create or replace function public.dh_obj_read(p_name text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_active() and public.can_do('po.x')
$$;
create or replace function public.dh_obj_write(p_name text) returns boolean
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m text[] := regexp_match(p_name, '^(po|bg|bb)/(\d{1,18})/[A-Za-z0-9-]{8,60}\.(pdf|jpg|jpeg|png|xlsx|docx)$');
begin
  return m is not null and public.dh_ent_ok(m[1], m[2]::bigint);
end $$;
-- Xóa object: chỉ khi chưa ghi nhận thành hồ sơ (dọn file tải dở) — hồ sơ đã ghi nhận phải xóa qua dh_file_del trước
create or replace function public.dh_obj_del(p_name text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.dh_obj_write(p_name) and not exists (select 1 from public.dh_file f where f.path = p_name)
$$;

create or replace function public.dh_bucket_sync() returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare c jsonb := (select value from public.app_settings where key = 'dh_files');
begin
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('dh', 'dh', false, (c ->> 'max_mb')::int * 1048576, array(select distinct value from jsonb_each_text(c -> 'types')))
  on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
end $$;
select public.dh_bucket_sync();
drop policy if exists "dh doc" on storage.objects;
drop policy if exists "dh them" on storage.objects;
drop policy if exists "dh xoa" on storage.objects;
create policy "dh doc" on storage.objects for select to authenticated using (bucket_id = 'dh' and public.dh_obj_read(name));
create policy "dh them" on storage.objects for insert to authenticated with check (bucket_id = 'dh' and public.dh_obj_write(name));
create policy "dh xoa" on storage.objects for delete to authenticated using (bucket_id = 'dh' and public.dh_obj_del(name));

create or replace function public.dh_file_cfg() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('po.x');
  return (select value from public.app_settings where key = 'dh_files');
end $$;

create or replace function public.dh_file_add(p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare e_ text := p ->> 'ent'; id_ bigint := (p ->> 'ent_id')::bigint; k text := upper(coalesce(p ->> 'kind', 'FILE'));
        pth text := p ->> 'path'; u text := public.v8_trim(p ->> 'url'); nmx text := left(public.v8_trim(p ->> 'name'), 200);
        meta jsonb; cfg jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  perform public.perm_need('po.x');
  if not coalesce(public.dh_ent_ok(e_, id_), false) then raise exception 'Bạn không được thêm hồ sơ vào mục này (hoặc biên bản đã duyệt / đã khóa)'; end if;
  if k = 'LINK' then
    if u !~* '^https?://[^\s]+$' or length(u) > 2000 then raise exception 'Đường link phải bắt đầu bằng http:// hoặc https://'; end if;
    insert into public.dh_file (ent, ent_id, kind, url, name, created_by, created_name) values (e_, id_, 'LINK', u, coalesce(nullif(nmx, ''), u), auth.uid(), public.cfg_me());
  else
    if pth is null or not public.dh_obj_write(pth) or split_part(pth, '/', 1) <> e_ or split_part(pth, '/', 2) <> id_::text then raise exception 'Đường dẫn tệp không hợp lệ'; end if;
    select metadata into meta from storage.objects where bucket_id = 'dh' and name = pth;
    if not found then raise exception 'Chưa thấy tệp trên máy chủ, tải lên lại'; end if;
    cfg := (select value from public.app_settings where key = 'dh_files');
    if coalesce((meta ->> 'size')::bigint, 0) > (cfg ->> 'max_mb')::bigint * 1048576 then raise exception 'Tệp quá % MB', cfg ->> 'max_mb'; end if;
    insert into public.dh_file (ent, ent_id, kind, path, name, mime, size, created_by, created_name)
    values (e_, id_, 'FILE', pth, coalesce(nullif(nmx, ''), split_part(pth, '/', 3)), meta ->> 'mimetype', (meta ->> 'size')::bigint, auth.uid(), public.cfg_me());
  end if;
  perform public.dh_log_add(e_, id_, 'Thêm hồ sơ', coalesce(nullif(nmx, ''), u, pth));
end $$;

-- Xóa bản ghi hồ sơ; trả đường dẫn để trình duyệt xóa file trên Storage
create or replace function public.dh_file_del(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare f public.dh_file;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  perform public.perm_need('po.x');
  select * into f from public.dh_file where id = p_id for update;
  if not found then raise exception 'Không tìm thấy hồ sơ'; end if;
  if not public.dh_ent_ok(f.ent, f.ent_id) then raise exception 'Không xóa được (không có quyền, hoặc biên bản đã duyệt / đã khóa)'; end if;
  if f.created_by is distinct from auth.uid() and not public.can_do('po.s') then raise exception 'Chỉ người tải lên hoặc người có quyền sửa đơn hàng được xóa'; end if;
  delete from public.dh_file where id = p_id;
  perform public.dh_log_add(f.ent, f.ent_id, 'Xóa hồ sơ', f.name);
  return jsonb_build_object('path', f.path);
end $$;

create or replace function public.dh_storage() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare c jsonb; used bigint;
begin
  perform public.perm_admin();
  c := (select value from public.app_settings where key = 'dh_files');
  select coalesce(sum((metadata ->> 'size')::bigint), 0) into used from storage.objects;
  return jsonb_build_object('used', used, 'quota', (c ->> 'quota_mb')::bigint * 1048576,
    'pct', round(used * 100.0 / ((c ->> 'quota_mb')::bigint * 1048576), 1), 'warn_pct', (c ->> 'warn_pct')::int, 'max_mb', (c ->> 'max_mb')::int);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 12. Thiết lập (quản trị viên), thông báo, tổng quan
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.dh_settings() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_admin();
  return jsonb_build_object(
    'files', (select value from public.app_settings where key = 'dh_files'),
    'delay', (select value from public.app_settings where key = 'delay_rules'),
    'bbgh', (select value from public.app_settings where key = 'bbgh_khach_ky'),
    'roles', (select jsonb_agg(jsonb_build_object('cv', g.cv, 'name', g.name, 'r', to_jsonb(g.r)) order by g.o) from public.role_rights g where g.cv <> 'qt'));
end $$;
-- p = {delay?: {risk_days, risk_pct, gap_pct}, duyet_tp_kh?: bool, files?: {max_mb, quota_mb, warn_pct}, role?: {cv, lap, kt, duyet}}
create or replace function public.dh_settings_put(p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare a int; b numeric; c numeric; rr text[]; cv_ text;
begin
  perform public.perm_admin();
  if p ? 'delay' then
    a := (p -> 'delay' ->> 'risk_days')::int; b := (p -> 'delay' ->> 'risk_pct')::numeric; c := (p -> 'delay' ->> 'gap_pct')::numeric;
    if a is null or b is null or c is null or a not between 0 and 365 or b not between 0 and 100 or c not between 0 and 100 then raise exception 'Ngưỡng cảnh báo không hợp lệ'; end if;
    update public.app_settings set value = jsonb_build_object('risk_days', a, 'risk_pct', b, 'gap_pct', c), updated_at = now() where key = 'delay_rules';
  end if;
  if p ? 'duyet_tp_kh' then
    update public.app_settings set value = jsonb_build_object('duyet_tp_kh', (p ->> 'duyet_tp_kh')::boolean), updated_at = now() where key = 'bbgh_khach_ky';
  end if;
  if p ? 'files' then
    if (p -> 'files' ->> 'max_mb')::int not between 1 and 200 or (p -> 'files' ->> 'quota_mb')::int < 1 or (p -> 'files' ->> 'warn_pct')::int not between 1 and 100 then
      raise exception 'Giới hạn tệp không hợp lệ';
    end if;
    update public.app_settings set value = value || jsonb_build_object('max_mb', (p -> 'files' ->> 'max_mb')::int,
       'quota_mb', (p -> 'files' ->> 'quota_mb')::int, 'warn_pct', (p -> 'files' ->> 'warn_pct')::int), updated_at = now() where key = 'dh_files';
    perform public.dh_bucket_sync();
  end if;
  if p ? 'role' then
    cv_ := p -> 'role' ->> 'cv';
    select array(select x from unnest(g.r) x where x not in ('bbgh.lap', 'bbgh.kt', 'bbgh.duyet')) into rr from public.role_rights g where g.cv = cv_ and g.cv <> 'qt';
    if rr is null then raise exception 'Chức vụ không hợp lệ'; end if;
    if (p -> 'role' ->> 'lap')::boolean then rr := rr || '{bbgh.lap,bbgh.x,po.x}'::text[]; end if;
    if (p -> 'role' ->> 'kt')::boolean then rr := rr || '{bbgh.kt,bbgh.x,po.x}'::text[]; end if;
    if (p -> 'role' ->> 'duyet')::boolean then rr := rr || '{bbgh.duyet,bbgh.x,po.x}'::text[]; end if;
    perform public.perm_role_put(cv_, rr);
  end if;
  perform public.dh_log_add('cfg', 0, 'Đổi thiết lập đơn hàng', p::text);
end $$;

create or replace function public.dh_notices() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.id desc) from (
    select id, title, body, po_id, at, read_at from public.dh_notice where user_id = auth.uid() order by id desc limit 20) z), '[]'::jsonb);
end $$;
create or replace function public.dh_notice_read() returns void
language sql security definer set search_path = public, pg_temp as $$
  update public.dh_notice set read_at = now() where user_id = auth.uid() and read_at is null
$$;

create or replace function public.dh_tong_quan() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare g boolean; rows_ jsonb;
begin
  perform public.dh_need('po.x');
  g := public.can_do('po.gia');
  rows_ := coalesce((select jsonb_agg(public.po_row(p, g)) from public.po p), '[]'::jsonb);
  return (
    with r as (select j from jsonb_array_elements(rows_) j),
    o as (select j from r where j ->> 'status' not in ('HOAN_THANH', 'HUY'))
    select jsonb_build_object('can_gia', g,
      'n_open', (select count(*) from o),
      'usd_open', (select sum((j ->> 'value_usd')::numeric) from o),
      'vnd_open', (select sum((j ->> 'value_vnd')::numeric) from o),
      'n_late', (select count(*) from o where j ->> 'delay' = 'TRE'),
      'n_risk', (select count(*) from o where j ->> 'delay' = 'NGUY_CO'),
      'n_batch_done', (select coalesce(sum((j ->> 'n_done')::int), 0) from r),
      'n_on_time', (select coalesce(sum((j ->> 'n_on_time')::int), 0) from r),
      'n_quote_wait', (select count(*) from public.quote where status = 'DA_GUI'),
      'n_note_kt', (select count(*) from public.bb_note where kind = 'KHACH' and status = 'CHO_KT'),
      'n_note_duyet', (select count(*) from public.bb_note where kind = 'KHACH' and status = 'CHO_DUYET'),
      'open', coalesce((select jsonb_agg(j order by case j ->> 'delay' when 'TRE' then 0 when 'NGUY_CO' then 1 else 2 end, j ->> 'next_due') from o), '[]'::jsonb)));
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 13. Nhập PO từ Excel
-- ---------------------------------------------------------------------------------------------------------------------
-- p_rows: [{r, po_no, customer_code, po_date, plant, project, line_no, name, code, qty, unit, price_usd, price_vnd, batch_no, due, batch_qty}]
-- p_dry = true: chỉ kiểm. Có lỗi mà p_skip = false thì không lưu gì; p_skip = true: bỏ dòng lỗi, lưu dòng đúng.
create or replace function public.po_import(p_rows jsonb, p_dry boolean default true, p_skip boolean default false) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare g boolean; e jsonb; errs jsonb := '{}'::jsonb; good jsonb := '[]'::jsonb; h jsonb; rn text; msg text;
  cus bigint; q numeric; bq numeric; due_ date; pod date; grp record; ln record; lines jsonb; batches jsonb; idx int;
  n_po int := 0; n_row int := 0; v_id bigint; bad_lines text[];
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
      pod := public.dh_date(e ->> 'po_date', 'Ngày PO');
      if pod is null then raise exception 'Thiếu ngày PO'; end if;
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
      good := good || (e || jsonb_build_object('cus', cus, 'po_key', lower(public.v8_trim(e ->> 'po_no')), 'po_date', pod::text, 'due', due_::text,
                        'plant', upper(public.v8_trim(e ->> 'plant')), 'line_no', (e ->> 'line_no')::int));
    exception when raise_exception then errs := errs || jsonb_build_object(rn, sqlerrm);
    end;
  end loop;

  -- Bước 2: kiểm chéo giữa các dòng của cùng PO / hạng mục
  for grp in select x ->> 'cus' as cus, x ->> 'po_key' as k, jsonb_agg(x order by (x ->> 'r')::int) as rows from jsonb_array_elements(good) x group by 1, 2 loop
    h := grp.rows -> 0;
    for e in select x from jsonb_array_elements(grp.rows) x loop
      if (e ->> 'po_date', e ->> 'plant', public.v8_trim(e ->> 'project')) is distinct from (h ->> 'po_date', h ->> 'plant', public.v8_trim(h ->> 'project')) then
        errs := errs || jsonb_build_object(e ->> 'r', 'Ngày PO / nhà máy / dự án khác dòng ' || (h ->> 'r') || ' của cùng PO');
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
                'project', h ->> 'project', 'lines', lines, 'batches', batches), g);
      perform public.dh_log_add('po', v_id, 'Nhập từ Excel', 'Dòng ' || (select string_agg(x ->> 'r', ', ' order by (x ->> 'r')::int) from jsonb_array_elements(grp.rows) x));
      n_po := n_po + 1; n_row := n_row + jsonb_array_length(grp.rows);
    end loop;
  end if;
  return jsonb_build_object('total', jsonb_array_length(p_rows), 'ok', jsonb_array_length(good), 'errors', errs,
                            'saved_rows', n_row, 'saved_po', n_po, 'can_gia', g);
end $$;

-- Danh mục cho file mẫu Excel và form
create or replace function public.dh_lists() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('po.x', 'bbgh.x');
  return jsonb_build_object('units', (select value -> 'list' from public.app_settings where key = 'dh_dvt'),
    'customers', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'code', k.code, 'name', k.name) order by k.name) from public.customer k where k.active), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 14. Quyền gọi hàm: mặc định đóng hết, chỉ mở các hàm giao diện dùng và hàm mà policy Storage cần
-- ---------------------------------------------------------------------------------------------------------------------
do $$ declare f regprocedure; names text[] := array['kh_tree', 'kh_node_save', 'kh_node_move', 'kh_node_delete', 'kh_save', 'po_save', 'po_list', 'po_get',
    'po_set_status', 'po_comm_add', 'lsx_lines_set', 'lsx_for_po', 'lsx_create', 'bg_list', 'bg_get', 'bg_save', 'bg_status', 'bg_convert',
    'bbgh_list', 'bbgh_get', 'bbgh_po_open', 'bbgh_save', 'bbgh_step', 'bbgh_cancel', 'dh_file_cfg', 'dh_file_add', 'dh_file_del', 'dh_storage',
    'giao_hang_list', 'dh_settings', 'dh_settings_put', 'dh_notices', 'dh_notice_read', 'dh_tong_quan', 'po_import', 'dh_lists', 'dh_obj_read', 'dh_obj_write', 'dh_obj_del'];
  internal text[] := array['dh_need', 'dh_date', 'dh_num', 'dh_log_add', 'dh_logs', 'dh_files', 'kh_attrs', 'kh_sub', 'bb_noted', 'bb_done',
    'po_line_prod', 'po_line_ready', 'lsx_ready_ratio', 'dh_delay', 'po_batches', 'po_row', 'po_write', 'lsx_po_line_chk', 'lsx_plan_po_match', 'lsx_lines_write',
    'bg_row', 'bb_can_kt', 'bb_can_duyet', 'bb_row', 'dh_ent_ok', 'dh_bucket_sync'];
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(names || internal) loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(names) loop
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0032$;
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
