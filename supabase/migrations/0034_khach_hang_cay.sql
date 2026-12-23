-- =====================================================================
-- 0034_khach_hang_cay · Chạy SAU 0033. Một giao dịch, chạy lại an toàn. Không sửa file 0000–0033.
--   · Cấp cuối của cây khách hàng là KHÁCH HÀNG: các nhánh lá đang đứng thay cho khách được chuyển thành bản ghi khách
--     (gắn vào nhánh cha, giữ tên; đã có khách trùng tên thì gộp) rồi bỏ nhánh. Bỏ kiểu "khách chính là nhánh".
--   · Mã khách tự đặt khi để trống. Cờ is_demo và xóa toàn bộ dữ liệu demo (quản trị viên).
-- =====================================================================
do $mig$
declare v text := '0034'; nm text := 'khach_hang_cay'; old record; ck text;
  b text := $m0034$
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0033') then
    raise exception 'Thiếu 0033_giao_dien_don_hang: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

alter table public.customer add column if not exists is_demo boolean not null default false;
alter table public.po add column if not exists is_demo boolean not null default false;
alter table public.customer_contact add column if not exists is_demo boolean not null default false;

-- Mã gợi ý từ tên: bỏ dấu, chữ hoa, tối đa 12 ký tự; trùng thì thêm số
create or replace function public.kh_code_suggest(p_name text) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare base text; c text; i int := 1;
begin
  base := left(upper(regexp_replace(public.v8_norm(p_name), '[^a-z0-9]', '', 'g')), 12);
  if base = '' then base := 'KH'; end if;
  c := base;
  while exists (select 1 from public.customer where upper(btrim(code)) = c) loop i := i + 1; c := base || i; end loop;
  return c;
end $$;

-- 1. Nhánh lá đang đứng thay cho khách → khách hàng
do $$
declare n record; k public.customer;
  ds text[] := array['Minetek', 'Bendtech', 'Makitech Việt Nam', 'Hữu Toàn', 'Thaco Tải', 'Thaco Bus', 'Thaco Mazda', 'Thaco KIA', 'Thaco Luxury car',
                     'Thaco Kính', 'Thaco M&E', 'Thaco Nhíp', 'THACO AGRI', 'THISO', 'THILOGI', 'THADICO'];
begin
  update public.customer_contact set is_demo = true where name like '%DEMO-%' or email = 'demo@example.com';
  for n in
    select x.* from public.customer_node x
     where x.parent_id is not null and not exists (select 1 from public.customer_node c where c.parent_id = x.id)
       and coalesce(x.tag, '') in ('', 'TAP_DOAN')
       and (lower(btrim(x.name)) in (select lower(z) from unnest(ds) z)
            or exists (select 1 from public.customer c where c.node_id in (x.id, x.parent_id) and lower(btrim(c.name)) = lower(btrim(x.name))))
     order by x.parent_id, x.sort, x.id
  loop
    select * into k from public.customer c where lower(btrim(c.name)) = lower(btrim(n.name)) or (c.node_id = n.id and c.is_node)
     order by (c.node_id = n.id) desc, c.id limit 1;
    if not found then
      insert into public.customer (node_id, code, name) values (n.parent_id, public.kh_code_suggest(n.name), btrim(n.name));
    else
      if k.node_id = n.id then update public.customer set node_id = n.parent_id, is_node = false where id = k.id; end if;
      if k.code like 'DEMO-%' then   -- khách demo đứng tên một đơn vị thật: thành khách thật, PO demo của nó vẫn đánh dấu demo
        update public.po set is_demo = true where customer_id = k.id and po_no like 'DEMO-%';
        update public.customer set code = public.kh_code_suggest(name), address = nullif(address, 'Địa chỉ mẫu') where id = k.id;
      end if;
    end if;
    update public.customer set node_id = n.parent_id, is_node = false where node_id = n.id;
    delete from public.customer_node where id = n.id;
  end loop;
  update public.customer set is_node = false where is_node;
  update public.customer set is_demo = true where code like 'DEMO-%';
  update public.po set is_demo = true where po_no like 'DEMO-%';
end $$;

-- Dữ liệu seed (tiền tố DEMO-) tự mang cờ demo
create or replace function public.dh_demo_mark() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if tg_table_name = 'customer' then
    if new.code like 'DEMO-%' then new.is_demo := true; end if;
  elsif tg_table_name = 'po' then
    if new.po_no like 'DEMO-%' then new.is_demo := true; end if;
  elsif new.name like '%DEMO-%' or new.email = 'demo@example.com' then
    new.is_demo := true;
  end if;
  return new;
end $$;
drop trigger if exists demo_mark on public.customer;
create trigger demo_mark before insert on public.customer for each row execute function public.dh_demo_mark();
drop trigger if exists demo_mark on public.po;
create trigger demo_mark before insert on public.po for each row execute function public.dh_demo_mark();
drop trigger if exists demo_mark on public.customer_contact;
create trigger demo_mark before insert on public.customer_contact for each row execute function public.dh_demo_mark();

-- 2. Khách hàng
create or replace function public.kh_contacts_put(p_customer bigint, p_list jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare e jsonb; i int := 0; demo text[];
begin
  perform public.dh_need('po.t', 'po.s');
  if not exists (select 1 from public.customer where id = p_customer) then raise exception 'Không tìm thấy khách hàng'; end if;
  if jsonb_typeof(p_list) is distinct from 'array' or jsonb_array_length(p_list) > 50 then raise exception 'Danh sách người liên hệ không hợp lệ'; end if;
  -- dòng giữ nguyên nội dung thì giữ cờ demo; dòng đã sửa coi là dữ liệu thật
  demo := array(select concat_ws('|', c.name, c.title, c.phone, c.email) from public.customer_contact c where c.customer_id = p_customer and c.is_demo);
  delete from public.customer_contact where customer_id = p_customer;
  for e in select x from jsonb_array_elements(p_list) x loop
    i := i + 1;
    if public.v8_trim(e ->> 'name') = '' then raise exception 'Người liên hệ %: chưa nhập tên', i; end if;
    insert into public.customer_contact (customer_id, seq, name, title, phone, email)
    values (p_customer, i, public.v8_trim(e ->> 'name'), nullif(public.v8_trim(e ->> 'title'), ''),
            nullif(public.v8_trim(e ->> 'phone'), ''), nullif(public.v8_trim(e ->> 'email'), ''));
    update public.customer_contact c set is_demo = true where c.customer_id = p_customer and c.seq = i
       and concat_ws('|', c.name, c.title, c.phone, c.email) = any(demo);
  end loop;
  -- người đầu danh sách cũng là "người liên hệ" trên hồ sơ khách (dùng cho in BBGH)
  update public.customer k set (contact, phone, email) = (select c.name, c.phone, c.email from public.customer_contact c
    where c.customer_id = p_customer order by c.seq limit 1) where k.id = p_customer;
  perform public.dh_log_add('kh_cus', p_customer, 'Sửa người liên hệ', i || ' người');
end $$;

create or replace function public.kh_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := (p ->> 'id')::bigint; node bigint := (p ->> 'node_id')::bigint; cd text := upper(public.v8_trim(p ->> 'code'));
        nmx text := public.v8_trim(p ->> 'name'); ds boolean := jsonb_typeof(p -> 'contacts') = 'array'; r public.customer;
begin
  perform public.dh_need('po.t', 'po.s');
  if not exists (select 1 from public.customer_node where id = node) then raise exception 'Chưa chọn nhánh trên cây khách hàng'; end if;
  if nmx = '' then raise exception 'Chưa nhập tên khách hàng'; end if;
  if cd = '' then cd := coalesce((select upper(btrim(code)) from public.customer where id = v_id), public.kh_code_suggest(nmx)); end if;
  if exists (select 1 from public.customer where upper(btrim(code)) = cd and id is distinct from v_id) then raise exception 'Mã khách hàng “%” đã có', cd; end if;
  if v_id is null then
    insert into public.customer (node_id, code, name, tax_code, address, contact, phone, email)
    values (node, cd, nmx, nullif(public.v8_trim(p ->> 'tax_code'), ''), nullif(public.v8_trim(p ->> 'address'), ''),
            nullif(public.v8_trim(p ->> 'contact'), ''), nullif(public.v8_trim(p ->> 'phone'), ''), nullif(public.v8_trim(p ->> 'email'), ''))
    returning * into r;
  else
    update public.customer set node_id = node, code = cd, name = nmx, tax_code = nullif(public.v8_trim(p ->> 'tax_code'), ''),
      address = nullif(public.v8_trim(p ->> 'address'), ''),
      contact = case when p ? 'contact' then nullif(public.v8_trim(p ->> 'contact'), '') else contact end,
      phone = case when p ? 'phone' then nullif(public.v8_trim(p ->> 'phone'), '') else phone end,
      email = case when p ? 'email' then nullif(public.v8_trim(p ->> 'email'), '') else email end, is_node = false,
      active = coalesce((p ->> 'active')::boolean, active)
     where id = v_id returning * into r;
    if not found then raise exception 'Không tìm thấy khách hàng'; end if;
  end if;
  -- cờ demo: chỉ quản trị viên đổi được
  if p ? 'is_demo' and public.is_admin() then
    update public.customer set is_demo = coalesce((p ->> 'is_demo')::boolean, false) where id = r.id returning * into r;
  end if;
  if ds then
    perform public.kh_contacts_put(r.id, p -> 'contacts');
    select * into r from public.customer where id = r.id;
  end if;
  perform public.dh_log_add('kh_cus', r.id, case when v_id is null then 'Thêm khách hàng' else 'Sửa khách hàng' end, cd || ' · ' || nmx);
  return to_jsonb(r);
end $$;

create or replace function public.kh_delete(p_id bigint) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare k public.customer;
begin
  perform public.perm_admin();
  select * into k from public.customer where id = p_id;
  if not found then raise exception 'Không tìm thấy khách hàng'; end if;
  if exists (select 1 from public.po where customer_id = p_id) or exists (select 1 from public.quote where customer_id = p_id) then
    raise exception 'Khách đã có PO / báo giá, không xóa được. Hãy bỏ chọn “Đang giao dịch”.';
  end if;
  delete from public.customer where id = p_id;
  perform public.dh_log_add('kh_cus', p_id, 'Xóa khách hàng', k.code || ' · ' || k.name);
end $$;

-- 3. Xóa dữ liệu demo. demo_purge là hàm nội bộ (seed/xoa_demo.sql cũng gọi); trả đường dẫn tệp cần xóa khỏi kho
create or replace function public.demo_purge() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare pos bigint[]; cus bigint[]; bbs bigint[]; bgs bigint[]; codes text[]; files jsonb; n_cus int;
begin
  cus := array(select id from public.customer where is_demo);
  pos := array(select id from public.po where is_demo or customer_id = any(cus));
  bbs := array(select id from public.bb_note where doc_no like 'DEMO-%' or po_id = any(pos));
  bgs := array(select id from public.quote where quote_no like 'DEMO-%' or customer_id = any(cus) or po_id = any(pos));
  files := coalesce((select jsonb_agg(path) from public.dh_file where path is not null
      and ((ent = 'po' and ent_id = any(pos)) or (ent = 'bb' and ent_id = any(bbs)) or (ent = 'bg' and ent_id = any(bgs)))), '[]'::jsonb);
  delete from public.dh_file where (ent = 'po' and ent_id = any(pos)) or (ent = 'bb' and ent_id = any(bbs)) or (ent = 'bg' and ent_id = any(bgs));
  delete from public.dh_log where (ent = 'po' and ent_id = any(pos)) or (ent = 'bb' and ent_id = any(bbs)) or (ent = 'bg' and ent_id = any(bgs))
     or (ent = 'kh_cus' and ent_id = any(cus));
  delete from public.bb_note where id = any(bbs);
  delete from public.lsx_po_line k using public.po_line l where k.line_id = l.id and l.po_id = any(pos);
  update public.lsx_plan set po_id = null where po_id = any(pos);
  delete from public.quote where id = any(bgs);
  delete from public.po where id = any(pos);
  delete from public.customer k where k.id = any(cus) and not exists (select 1 from public.po p where p.customer_id = k.id);
  get diagnostics n_cus = row_count;
  -- người liên hệ mẫu trên khách thật
  with x as (delete from public.customer_contact where is_demo returning customer_id)
  update public.customer k set (contact, phone, email) = (select c.name, c.phone, c.email from public.customer_contact c
      where c.customer_id = k.id and not c.is_demo order by c.seq limit 1) where k.id in (select customer_id from x);

  -- LSX, chi tiết, tiến độ demo (seed/01–03)
  codes := array(select code from public.lsx_plan where po like 'DEMO-%' or coalesce(req_no, '') like 'DEMO-%' or coalesce(purpose, '') like 'DEMO%');
  delete from public.bb_scan where pid in (select p.id from public.progress p join public.items i on i.id = p.item_id
                                            where i.po like 'DEMO-%' or i.lsx = any(codes));
  delete from public.handover where item_id in (select id from public.items where po like 'DEMO-%' or lsx = any(codes));
  delete from public.items where po like 'DEMO-%' or lsx = any(codes);
  delete from public.lsx_summary s where s.lsx = any(codes) and not exists (select 1 from public.items i where i.lsx = s.lsx);
  delete from public.lsx_proposal where purpose like 'DEMO%';
  delete from public.lsx_plan where code = any(codes) and kind = 'F';
  delete from public.lsx_plan where code = any(codes);
  delete from public.processes where name like 'DEMO · %';
  delete from public.app_settings where key in ('stage_groups', 'units') and value -> 'demo' = 'true'::jsonb;
  return jsonb_build_object('customers', n_cus, 'pos', cardinality(pos), 'notes', cardinality(bbs), 'lsx', cardinality(codes), 'files', files);
end $$;

create or replace function public.demo_preview() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_admin();
  return jsonb_build_object(
    'customers', coalesce((select jsonb_agg(code || ' · ' || name order by code) from public.customer where is_demo), '[]'::jsonb),
    'pos', coalesce((select jsonb_agg(p.po_no order by p.po_no) from public.po p join public.customer k on k.id = p.customer_id where p.is_demo or k.is_demo), '[]'::jsonb),
    'notes', (select count(*) from public.bb_note n left join public.po p on p.id = n.po_id left join public.customer k on k.id = p.customer_id
               where n.doc_no like 'DEMO-%' or p.is_demo or k.is_demo),
    'contacts', (select count(*) from public.customer_contact where is_demo),
    'lsx', (select count(*) from public.lsx_plan where po like 'DEMO-%' or coalesce(req_no, '') like 'DEMO-%' or coalesce(purpose, '') like 'DEMO%'));
end $$;

create or replace function public.demo_delete(p_confirm text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r jsonb;
begin
  perform public.perm_admin();
  if upper(public.v8_trim(p_confirm)) is distinct from 'XOA DEMO' then raise exception 'Gõ đúng “XOA DEMO” để xác nhận'; end if;
  r := public.demo_purge();
  perform public.dh_log_add('cfg', 0, 'Xóa toàn bộ dữ liệu demo', format('%s khách, %s PO, %s BBGH, %s LSX', r ->> 'customers', r ->> 'pos', r ->> 'notes', r ->> 'lsx'));
  return r;
end $$;

-- quản trị viên dọn được tệp không còn hồ sơ nào trỏ tới (sau khi xóa demo)
create or replace function public.dh_obj_del(p_name text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select (public.dh_obj_write(p_name) or public.is_admin()) and not exists (select 1 from public.dh_file f where f.path = p_name)
$$;

do $$ declare f regprocedure; names text[] := array['kh_contacts_put', 'kh_save', 'kh_delete', 'demo_preview', 'demo_delete', 'dh_obj_del'];
  internal text[] := array['kh_code_suggest', 'demo_purge', 'dh_demo_mark'];
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(names || internal) loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(names) loop
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0034$;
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
