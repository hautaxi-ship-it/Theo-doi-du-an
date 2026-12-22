-- =====================================================================
-- 0019_cong_doan_lsx · Baocaotiendo SG · 19/12/2026. Chạy SAU 0018_bao_huy. Một giao dịch, chạy lại an toàn.
-- Gộp mọi phần vá sau 0018 thành một bản. File 0018 giữ nguyên.
-- A. Tên tương đương của công đoạn (ví dụ Cắt nhiệt = C. Nhiệt, CN) để Import theo BOM / theo mẫu nhận đúng công đoạn.
--    fac trống  = dùng cho mọi nhà máy; fac có giá trị = người import đã xác nhận tên này của nhà máy đó (ghi trong BOM) chính là công đoạn này.
--    Quyền: quản trị viên sửa ở Thiết lập; người có quyền nhập lệnh chỉ được GHÉP thêm tên vào công đoạn có sẵn. Tạo công đoạn mới vẫn chỉ quản trị viên.
-- B. Nhật ký (nút mắt) xem được ở mọi dòng của Lệnh & In QR, kể cả chi tiết chưa từng báo hủy: dựng lại cancel_get.
--    Bỏ màn hình Chi tiết hủy: xóa cancel_page, cancel_kpi và hàm phụ cancel_rows. Nhật ký item_cancel_log giữ nguyên.
-- C. Version của LSX: V1 khi import; thêm / sửa / hủy / xóa chi tiết sau khi đã xuất Nesting thì tăng V2, V3… (nest_mark đánh dấu đã xuất).
--    LSX nào là Mới / Cũ vẫn do từng máy tự nhớ; máy chủ chỉ giữ số version và lần thay đổi gần nhất.
-- D. Nesting đếm LSX cùng nguồn, cùng điều kiện với Tổng quan (nest_lsxf, nest_lsx, nest_stat).
-- E. Một LSX không có 2 dòng cùng số Mục: chặn mọi đường ghi mới; dữ liệu cũ giữ nguyên, liệt kê ở lsx_check().
--    Import theo BOM bắt buộc có PO.
-- Máy đã lỡ chạy bản tách rời (0019_ten_tuong_duong, 0020_lsx_version): chạy file này để chuyển về bản gộp, dữ liệu giữ nguyên.
-- =====================================================================
do $mig$
declare v text := '0019'; nm text := 'cong_doan_lsx'; old record; ck text; tach boolean := false;
  b text := $m0019$
do $$ begin
  if to_regclass('public.item_cancel_log') is null or to_regprocedure('public.data_page_off(jsonb, text, int)') is null then
    raise exception 'Thiếu 0018_bao_huy: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- A. Tên tương đương của công đoạn
-- ---------------------------------------------------------------------------------------------------------------------
-- Khóa so tên: không phân biệt hoa thường, khoảng trắng, dấu câu (C. Nhiệt = C.NHIỆT = c nhiệt); GIỮ dấu tiếng Việt
create or replace function public.stage_akey(t text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select regexp_replace(lower(normalize(coalesce(t, ''), NFC)), '[[:space:]' || chr(160) || '.,;:_/\\()…"''’–-]+', '', 'g')
$$;

create table if not exists public.stage_alias (
  id           bigint generated always as identity primary key,
  stage        text not null references public.stages (name) on update cascade on delete cascade,
  alias        text not null,
  akey         text not null,
  fac          text not null default '',
  fkey         text not null default '',
  created_at   timestamptz not null default now(),
  created_by   uuid,
  created_name text
);
comment on table public.stage_alias is 'Tên tương đương của công đoạn khi đọc BOM. Chỉ đọc, ghi qua stage_alias_add / stage_alias_set.';
create unique index if not exists stage_alias_uq on public.stage_alias (stage, akey, fkey);
alter table public.stage_alias enable row level security;
revoke all on public.stage_alias from public, anon, authenticated;
grant select on public.stage_alias to authenticated;
drop policy if exists "read stage alias" on public.stage_alias;
create policy "read stage alias" on public.stage_alias for select to authenticated using ((select public.is_active()));

-- Ghi các dòng [{stage, alias, fac}]; trả số dòng thêm mới. Hàm nội bộ, hai hàm dưới kiểm quyền rồi gọi
create or replace function public.stage_alias_put(p_rows jsonb) returns int
language plpgsql security definer set search_path = public, pg_temp as $$
declare r record; n int := 0; k int; nk text; bs jsonb;
begin
  if jsonb_typeof(p_rows) is distinct from 'array' then raise exception 'Tham số không hợp lệ: danh sách tên tương đương'; end if;
  if jsonb_array_length(p_rows) > 1000 then raise exception 'Mỗi lần lưu tối đa 1.000 tên tương đương'; end if;
  select coalesce(a.value -> 'base', '{}'::jsonb) into bs from public.app_settings a where a.key = 'stage_groups';
  for r in select public.v8_trim(x ->> 'stage') as stage, public.v8_trim(regexp_replace(coalesce(x ->> 'alias', ''), '[[:space:]]+', ' ', 'g')) as alias,
                  public.v8_trim(regexp_replace(coalesce(x ->> 'fac', ''), '[[:space:]]+', ' ', 'g')) as fac
             from jsonb_array_elements(p_rows) x loop
    if not exists (select 1 from public.stages s where s.name = r.stage) then
      raise exception 'Công đoạn “%” không có trong danh mục — tải lại trang rồi thử lại', coalesce(r.stage, ''); end if;
    nk := public.stage_akey(r.alias);
    if nk = '' then raise exception 'Tên tương đương của “%” không được để trống', r.stage; end if;
    if length(r.alias) > 100 or length(r.fac) > 200 then raise exception 'Tên tương đương của “%” quá dài (tối đa 100 ký tự)', r.stage; end if;
    if r.fac = '' then
      -- Trùng chính tên (hoặc tên gốc) của công đoạn này: không cần lưu. Trùng tên công đoạn khác: từ chối
      continue when nk = public.stage_akey(r.stage) or nk = public.stage_akey(bs ->> r.stage);
      if exists (select 1 from public.stages s where public.stage_akey(s.name) = nk or public.stage_akey(bs ->> s.name) = nk) then
        raise exception '“%” đang là tên của một công đoạn khác, không dùng làm tên tương đương của “%” được', r.alias, r.stage; end if;
    end if;
    insert into public.stage_alias (stage, alias, akey, fac, fkey, created_by, created_name)
    values (r.stage, r.alias, nk, r.fac, public.stage_akey(r.fac), auth.uid(), public.v81_uname(auth.uid()))
    on conflict (stage, akey, fkey) do nothing;
    get diagnostics k = row_count; n := n + k;
  end loop;
  return n;
end $$;

-- Người import ghép tên lạ trong BOM vào công đoạn có sẵn (chỉ thêm, không sửa, không xóa)
create or replace function public.stage_alias_add(p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  if not (public.is_admin() or public.has_perm('import')) then raise exception 'Bạn chưa được cấp quyền nhập lệnh sản xuất'; end if;
  return jsonb_build_object('n', public.stage_alias_put(p_rows));
end $$;

-- Quản trị viên đặt lại toàn bộ tên tương đương của một công đoạn: p_rows = [{alias, fac}]
create or replace function public.stage_alias_set(p_stage text, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare n int; d int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not (public.is_active() and public.is_admin()) then raise exception 'Chỉ quản trị viên được sửa tên tương đương của công đoạn'; end if;
  n := public.stage_alias_put((select coalesce(jsonb_agg(x || jsonb_build_object('stage', p_stage)), '[]'::jsonb) from jsonb_array_elements(p_rows) x));
  delete from public.stage_alias a where a.stage = p_stage
     and not exists (select 1 from jsonb_array_elements(p_rows) x
                      where public.stage_akey(x ->> 'alias') = a.akey and public.stage_akey(x ->> 'fac') = a.fkey);
  get diagnostics d = row_count;
  return jsonb_build_object('n', n, 'del', d);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- B. Nhật ký một chi tiết (nút mắt ở mỗi dòng): import, các lần báo hủy / khôi phục, rời hệ thống
--    Xem được: quản trị viên / có công đoạn của mình / LSX do mình upload / do mình import hoặc báo hủy. st = live: chưa từng báo hủy
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.cancel_get(p_item uuid) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare i public.items; l public.item_cancel_log; me uuid := auth.uid(); sc text[]; hd jsonb;
begin
  if me is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  select x.* into i from public.items x where x.id = p_item;
  select x.* into l from public.item_cancel_log x where x.item_id = p_item order by x.id desc limit 1;
  sc := coalesce(public.my_stages(), '{}');
  if (i.id is null and l.id is null)
     or not (public.is_admin() or coalesce(i.imp_by = me, false) or coalesce(l.imp_by = me, false) or coalesce(l.cancel_by = me, false) or coalesce(l.stg && sc, false)
             or exists (select 1 from public.item_sum s where s.item_id = p_item and s.stg && sc) or public.lsx_mine(coalesce(i.lsx, l.lsx))) then
    raise exception 'Chi tiết không còn trong hệ thống hoặc ngoài phạm vi của bạn'; end if;
  hd := case when l.id is not null then public.cancel_js(l) || jsonb_build_object('batch_n', (select count(*) from public.item_cancel_log b where b.batch = l.batch))
             else jsonb_build_object('item_id', i.id, 'lsx', i.lsx, 'po', i.po, 'item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
                                     'order_name', i.order_name, 'qty', i.qty_required, 'kl_dh', i.kl_dh, 'imp_name', i.imp_name, 'st', 'live', 'own', false, 'batch_n', 0) end;
  return hd || jsonb_build_object('log', coalesce((select jsonb_agg(z.j order by z.at, z.o) from (
       select coalesce(i.imp_at, i.created_at) as at, 0 as o, jsonb_build_object('a', 'import', 'at', coalesce(i.imp_at, i.created_at), 'by', i.imp_name) as j where i.id is not null
       union all
       select b.cancel_at, 1, jsonb_build_object('a', 'cancel', 'at', b.cancel_at, 'by', b.cancel_name, 'note', b.reason)
         from public.item_cancel_log b where b.item_id = p_item
       union all
       select b.restore_at, 2, jsonb_build_object('a', 'restore', 'at', b.restore_at, 'by', b.restore_name, 'note', b.restore_note)
         from public.item_cancel_log b where b.item_id = p_item and b.restore_at is not null
       union all
       select b.gone_at, 3, jsonb_build_object('a', 'gone', 'at', b.gone_at, 'his', exists (select 1 from public.lsx_history h where h.lsx = b.lsx))
         from public.item_cancel_log b where b.item_id = p_item and b.gone_at is not null) z), '[]'::jsonb));
end $$;

-- Như 0018, chỉ đổi lời nhắn: khôi phục ngay ở danh sách Lệnh & In QR
create or replace function public.item_off_key(p_lsx text, p_ino text, p_code text, p_po text default null) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select format('chi tiết đã báo hủy lúc %s bởi %s (%s) — khôi phục ở Lệnh & In QR nếu cần',
                to_char(i.cancel_at at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM/YYYY'), coalesce(nullif(i.cancel_name, ''), '?'), i.cancel_note)
    from public.items i
   where i.cancel_at is not null and i.lsx = p_lsx and i.item_no = p_ino
     and case when p_po is null then p_code = '' or lower(i.part_code) = lower(p_code) else i.part_code = p_code and i.po = p_po end
   limit 1
$$;

drop function if exists public.cancel_page(jsonb, text, int);
drop function if exists public.cancel_kpi(jsonb);
drop function if exists public.cancel_rows(jsonb);

-- ---------------------------------------------------------------------------------------------------------------------
-- Quyền gọi
-- ---------------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['stage_akey(text)', 'stage_alias_put(jsonb)', 'item_off_key(text, text, text, text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['stage_alias_add(jsonb)', 'stage_alias_set(text, jsonb)', 'cancel_get(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- C. Version của LSX (ghi ngay ở lsx_summary, không thêm bảng)
-- ---------------------------------------------------------------------------------------------------------------------
do $$ begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'lsx_summary' and column_name = 'chg_at') then
    alter table public.lsx_summary add column ver int not null default 1;
    alter table public.lsx_summary add column chg_at timestamptz not null default now();
    alter table public.lsx_summary add column chg_name text;
    alter table public.lsx_summary add column out_at timestamptz;
    -- LSX đang có: lấy thời điểm và người import gần nhất
    update public.lsx_summary s set chg_at = z.at, chg_name = z.who
      from (select distinct on (i.lsx) i.lsx, coalesce(i.imp_at, i.created_at, now()) as at, nullif(i.imp_name, '') as who
              from public.items i where i.cancel_at is null
             order by i.lsx, coalesce(i.imp_at, i.created_at) desc nulls last) z
     where z.lsx = s.lsx;
  end if;
end $$;
comment on column public.lsx_summary.ver is 'Version của LSX: bắt đầu 1, tăng 1 khi chi tiết thay đổi sau lần xuất Nesting gần nhất';
comment on column public.lsx_summary.chg_at is 'Lần cuối thêm / sửa / hủy / xóa chi tiết (chỉ tính cột có trong file xuất Nesting)';
comment on column public.lsx_summary.out_at is 'Lần xuất Nesting đầu tiên của version hiện tại; null = version này chưa xuất';

-- Trình tự công đoạn có đổi thật không. Đổi tên công đoạn ở Thiết lập (tên cũ không còn trong danh mục) thì không tính.
create or replace function public.lsx_steps_chg(a jsonb, b jsonb) returns boolean
language sql stable set search_path = public, pg_temp as $$
  select case
    when a is not distinct from b then false
    when jsonb_typeof(a) is distinct from 'array' or jsonb_typeof(b) is distinct from 'array'
      or jsonb_array_length(a) <> jsonb_array_length(b) then true
    else exists (select 1 from jsonb_array_elements_text(a) with ordinality x(v, o)
                   join jsonb_array_elements_text(b) with ordinality y(v, o) on y.o = x.o
                  where x.v <> y.v and exists (select 1 from public.stages g where g.name = x.v)) end
$$;

-- Tên trigger xếp sau trg_lsx_sum_items_*: dòng lsx_summary đã được tính lại trước khi tăng version
create or replace function public.lsx_ver_tg() returns trigger
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare a text[]; l text;
begin
  if tg_op = 'INSERT' then
    a := array(select distinct n.lsx from new_rows n where n.cancel_at is null order by 1);
  elsif tg_op = 'DELETE' then
    a := array(select distinct o.lsx from old_rows o where o.cancel_at is null order by 1);
  else
    a := array(select distinct x
                 from old_rows o join new_rows n on n.id = o.id cross join lateral unnest(array[o.lsx, n.lsx]) x
                where (o.cancel_at is null, o.lsx, o.item_no, o.part_code, o.part_name, o.material, o.dim_l, o.dim_w, o.dim_t, o.shape, o.dn, o.dt,
                       o.qty_required, o.qty_per_product, o.kl_dh, o.mat_desc, o.tech_note)
                      is distinct from
                      (n.cancel_at is null, n.lsx, n.item_no, n.part_code, n.part_name, n.material, n.dim_l, n.dim_w, n.dim_t, n.shape, n.dn, n.dt,
                       n.qty_required, n.qty_per_product, n.kl_dh, n.mat_desc, n.tech_note)
                   or public.lsx_steps_chg(o.steps, n.steps)
                order by 1);
  end if;
  if cardinality(a) = 0 then return null; end if;
  foreach l in array a loop perform pg_advisory_xact_lock(780008, hashtext(l)); end loop;   -- cùng khóa với lsx_summary_refresh
  update public.lsx_summary s
     set ver = s.ver + case when s.out_at is null then 0 else 1 end, out_at = null, chg_at = now(),
         chg_name = case when auth.uid() is null then null else public.v81_uname(auth.uid()) end
   where s.lsx = any(a);
  return null;
end $$;
drop trigger if exists trg_lsx_ver_ins on public.items;
drop trigger if exists trg_lsx_ver_upd on public.items;
drop trigger if exists trg_lsx_ver_del on public.items;
create trigger trg_lsx_ver_ins after insert on public.items
  referencing new table as new_rows for each statement execute function public.lsx_ver_tg();
create trigger trg_lsx_ver_upd after update on public.items
  referencing old table as old_rows new table as new_rows for each statement execute function public.lsx_ver_tg();
create trigger trg_lsx_ver_del after delete on public.items
  referencing old table as old_rows for each statement execute function public.lsx_ver_tg();

-- Nesting gọi ngay trước khi lấy dữ liệu xuất: đánh dấu version này đã có người xuất, trả về {at, v: {LSX: version}} để máy xuất tự nhớ
create or replace function public.nest_mark(p_lsx text[]) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare a text[]; l text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_exp() then raise exception 'Bạn chưa được cấp quyền “Xuất Excel Nesting”. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  a := array(select distinct x from unnest(p_lsx) x where x is not null order by 1);
  if cardinality(a) > 5000 then raise exception 'Mỗi lần tối đa 5.000 LSX (đang gửi % LSX)', cardinality(a); end if;
  foreach l in array a loop perform pg_advisory_xact_lock(780008, hashtext(l)); end loop;
  update public.lsx_summary s set out_at = clock_timestamp() where s.lsx = any(a) and s.out_at is null;
  return jsonb_build_object('at', clock_timestamp(),
    'v', coalesce((select jsonb_object_agg(s.lsx, s.ver) from public.lsx_summary s where s.lsx = any(a)), '{}'::jsonb));
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- D. Nesting đếm LSX giống Tổng quan: cùng bảng lsx_summary, cùng điều kiện phạm vi
--    (trước đây LSX không có công đoạn nào hợp lệ bị bỏ khỏi Nesting nhưng vẫn được đếm ở Tổng quan)
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.nest_lsxf(p_q text, p_st text, sc text[])
returns table(lsx text, name text, k text)
language sql stable set search_path = public, pg_temp as $$
  with p as (select nullif(array(select public.v81_pat(t) from regexp_split_to_table(coalesce(p_q, ''), '[,;\n]+') t
                                   where public.v8_trim(t) <> ''), '{}') as pats, public.is_admin() as adm)
  select s.lsx, coalesce(s.order_name, ''), public.v81_nat(s.lsx)
    from public.lsx_summary s, p
   where (coalesce(p_st, '') = '' or (p_st = 'open' and s.done_at is null) or (p_st = 'done' and s.done_at is not null))
     and (p.pats is null or public.v8_norm(s.lsx || ' ' || coalesce(s.order_name, '')) like any(p.pats))
     and (p.adm or s.per_stage ?| sc)
$$;

-- Danh sách LSX: {rows: [{lsx, name, n, v, at, who}], more}; v = version, at / who = lần thay đổi gần nhất
create or replace function public.nest_lsx(p_q text default null, p_st text default 'open', p_limit int default 500)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare sc text[]; lim int := least(greatest(coalesce(p_limit, 500), 1), 5000); r jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_tab() then raise exception 'Bạn chưa được cấp quyền mở tab Nesting. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if coalesce(p_st, '') not in ('', 'open', 'done') then raise exception 'Tham số không hợp lệ: p_st (chỉ nhận open, done hoặc để trống)'; end if;
  sc := public.nest_scope();
  with l as materialized (select f.lsx, f.name, f.k from public.nest_lsxf(p_q, p_st, sc) f order by f.k, f.lsx limit lim + 1),
       c as (select x.lsx, count(*) as n from public.item_sum x where x.lsx in (select l.lsx from l) and x.stg && sc group by 1),
       n as (select l.*, row_number() over (order by l.k, l.lsx) as o, coalesce(c.n, 0) as c, s.ver, s.chg_at, s.chg_name
               from l join public.lsx_summary s on s.lsx = l.lsx left join c on c.lsx = l.lsx)
  select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('lsx', n.lsx, 'name', n.name, 'n', n.c, 'v', n.ver, 'at', n.chg_at,
                                                                         'who', coalesce(n.chg_name, '')) order by n.o) filter (where n.o <= lim), '[]'::jsonb),
                            'more', count(*) > lim)
    into r from n;
  return r;
end $$;

-- Bảng thống kê: như 0016, thêm: lsx[] nhận tới 5.000 LSX (lọc Mới / Cũ); mỗi dòng có v, at, who;
-- trang đầu trả thêm sum = {all, open, done} theo ô tìm, đếm giống Tổng quan
create or replace function public.nest_stat(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 50)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare lim int := least(greatest(coalesce(p_limit, 50), 1), 500); sc text[]; sg jsonb; sst text; lx text[]; off int;
  pg text[]; nxt text; rws jsonb; cols jsonb; tot int; sm jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.nest_tab() then raise exception 'Bạn chưa được cấp quyền mở tab Nesting. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  if lim > 200 and not public.nest_exp() then raise exception 'Bạn chưa được cấp quyền “Xuất Excel Nesting”. Nhờ quản trị viên tích ở Nhân sự › Phân quyền.'; end if;
  p_f := coalesce(p_f, '{}'::jsonb);
  if jsonb_typeof(p_f) <> 'object' then raise exception 'Tham số không hợp lệ: p_f (cần đối tượng bộ lọc)'; end if;
  sst := nullif(p_f ->> 'st', '');
  if sst is not null and sst not in ('open', 'done') then raise exception 'Tham số không hợp lệ: st (chỉ nhận open, done hoặc để trống)'; end if;
  if jsonb_typeof(p_f -> 'lsx') = 'array' then
    lx := array(select jsonb_array_elements_text(p_f -> 'lsx'));
    if cardinality(lx) > 5000 then raise exception 'Tham số không hợp lệ: lsx (tối đa 5.000 LSX)'; end if;
  elsif coalesce(jsonb_typeof(p_f -> 'lsx'), 'null') <> 'null' then
    raise exception 'Tham số không hợp lệ: lsx (cần mảng giá trị)';
  end if;
  begin off := coalesce(nullif(p_after, '')::int, 0);
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;
  if off < 0 then raise exception 'Tham số không hợp lệ: p_after'; end if;
  sc := public.nest_scope();

  select array_agg(f.lsx order by f.k, f.lsx) into pg
    from (select l.lsx, l.k from public.nest_lsxf(p_f ->> 'q', sst, sc) l
           where lx is null or l.lsx = any(lx)
           order by l.k, l.lsx offset off limit lim + 1) f;
  if coalesce(cardinality(pg), 0) > lim then nxt := (off + lim)::text; pg := pg[1:lim]; end if;

  with v as (
    select x.lsx, u.s, count(*) as n, coalesce(sum(i.qty_required), 0) as q, coalesce(sum(i.kl_dh), 0) as k
      from public.item_sum x join public.items i on i.id = x.item_id
     cross join lateral (select distinct z.s from unnest(x.stg) z(s) where z.s = any(sc)) u
     where x.lsx = any(coalesce(pg, '{}')) and x.stg && sc
     group by 1, 2)
  select coalesce(jsonb_agg(jsonb_build_object('lsx', o.l, 'name', coalesce(s.order_name, ''), 'ver', s.ver, 'at', s.chg_at, 'who', coalesce(s.chg_name, ''),
           'v', coalesce((select jsonb_object_agg(v.s, jsonb_build_array(v.n, round(v.q, 3), round(v.k, 3))) from v where v.lsx = o.l), '{}'::jsonb))
           order by o.o), '[]'::jsonb)
    into rws
    from unnest(coalesce(pg, '{}')) with ordinality o(l, o)
    left join public.lsx_summary s on s.lsx = o.l;

  if off > 0 then return jsonb_build_object('rows', rws, 'next', nxt); end if;

  select a.value into sg from public.app_settings a where a.key = 'stage_groups';
  with f as materialized (select l.lsx from public.nest_lsxf(p_f ->> 'q', sst, sc) l where lx is null or l.lsx = any(lx)),
       t as (select u.s, count(*) as n, coalesce(sum(i.qty_required), 0) as q, coalesce(sum(i.kl_dh), 0) as k
               from f join public.item_sum x on x.lsx = f.lsx join public.items i on i.id = x.item_id
              cross join lateral (select distinct z.s from unnest(x.stg) z(s) where z.s = any(sc)) u
              where x.stg && sc
              group by 1)
  select coalesce(jsonb_agg(jsonb_build_object('s', g.name, 'g', public.nest_grp(sg, g.name),
           't', jsonb_build_array(coalesce(t.n, 0), round(coalesce(t.q, 0), 3), round(coalesce(t.k, 0), 3))) order by g.seq, g.name), '[]'::jsonb),
         (select count(*) from f)
    into cols, tot
    from public.stages g left join t on t.s = g.name
   where g.name = any(sc);
  select jsonb_build_object('all', count(*), 'open', count(*) filter (where s.done_at is null), 'done', count(*) filter (where s.done_at is not null))
    into sm from public.nest_lsxf(p_f ->> 'q', null, sc) l join public.lsx_summary s on s.lsx = l.lsx;
  return jsonb_build_object('rows', rws, 'next', nxt, 'cols', cols, 'total', tot, 'sum', sm);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- E. Một LSX không bao giờ có 2 dòng cùng số Mục (tính cả chi tiết đã hủy, vì còn khôi phục được)
--    Dòng trùng có từ trước giữ nguyên, chỉ liệt kê ở lsx_check(); mọi đường ghi mới đều bị chặn ở tầng bảng.
-- ---------------------------------------------------------------------------------------------------------------------
create index if not exists items_lsx_ino_idx on public.items (lsx, (upper(btrim(item_no))));

create or replace function public.item_ino_msg(i public.items) returns text
language sql immutable set search_path = public, pg_temp as $$
  select format('LSX %s đã có Mục %s (%s%s%s) — một LSX không được có 2 dòng cùng số Mục', i.lsx, i.item_no,
                coalesce('mã ' || nullif(i.part_code, ''), 'không mã'), case when coalesce(i.po, '') = '' then ', PO trống' else ', PO ' || i.po end,
                case when i.cancel_at is null then '' else ', đã hủy' end)
$$;

create or replace function public.items_ino_chk() returns trigger
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare ids uuid[]; l text; r public.items;
begin
  if tg_op = 'INSERT' then
    ids := array(select n.id from new_rows n where btrim(n.item_no) <> '');
  else
    ids := array(select n.id from new_rows n join old_rows o on o.id = n.id
                  where btrim(n.item_no) <> '' and (o.lsx, upper(btrim(o.item_no))) is distinct from (n.lsx, upper(btrim(n.item_no))));
  end if;
  if cardinality(ids) = 0 then return null; end if;
  for l in select distinct n.lsx from new_rows n where n.id = any(ids) order by 1 loop
    perform pg_advisory_xact_lock(780020, hashtext(l));      -- hai người cùng thêm một Mục: người sau thấy dòng của người trước
  end loop;
  select i.* into r from new_rows n join public.items i on i.lsx = n.lsx and upper(btrim(i.item_no)) = upper(btrim(n.item_no)) and i.id <> n.id
   where n.id = any(ids) order by (i.id = any(ids)), i.created_at limit 1;
  if found then raise exception '%', public.item_ino_msg(r) || '. Đổi số Mục, hoặc sửa dòng đang có.' using errcode = 'P0001'; end if;
  return null;
end $$;
drop trigger if exists trg_items_ino_ins on public.items;
drop trigger if exists trg_items_ino_upd on public.items;
create trigger trg_items_ino_ins after insert on public.items
  referencing new table as new_rows for each statement execute function public.items_ino_chk();
create trigger trg_items_ino_upd after update on public.items
  referencing old table as old_rows new table as new_rows for each statement execute function public.items_ino_chk();

-- Báo trước ở bước kiểm tra file import: cùng LSX + Mục nhưng khác PO / mã chi tiết. Trùng đủ khóa = dòng đang có, cập nhật như cũ.
create or replace function public.item_ino_dup(p_lsx text, p_ino text, p_code text, p_po text) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare l text := p_lsx; r public.items;
begin
  if coalesce(p_ino, '') = '' then return null; end if;
  if not exists (select 1 from public.items i where i.lsx = l) then
    l := (select i.lsx from public.items i where public.lsx_norm(i.lsx) = public.lsx_norm(p_lsx) limit 1);
    if l is null then return null; end if;
  end if;
  if exists (select 1 from public.items i where i.lsx = l and i.item_no = p_ino and i.part_code = coalesce(p_code, '') and i.po = coalesce(p_po, '')) then return null; end if;
  select i.* into r from public.items i where i.lsx = l and upper(btrim(i.item_no)) = upper(p_ino) order by i.created_at limit 1;
  return case when found then public.item_ino_msg(r) end;
end $$;

do $$ declare d text; r record; f regprocedure;
begin
  for r in select * from (values
    ('public.import_items(jsonb, text)', 'if m is not null then',
     'if m is null then m := public.item_ino_dup(k_lsx, k_ino, public.v8_trim(e ->> ''part_code''), public.v8_trim(e ->> ''po'')); end if;' || chr(10) || '    if m is not null then',
     'public.item_ino_dup('),
    ('public.import_bom(jsonb, text)', 'c := public.lsx_norm(l);',
     'if exists (select 1 from jsonb_array_elements(p_rows) x where public.v8_trim(x ->> ''po'') = '''') then raise exception ''Thiếu PO — Import theo BOM bắt buộc nhập PO.''; end if;' || chr(10)
     || '  m := (select string_agg(''Mục '' || z.ino || '' (dòng '' || z.rs || '')'', ''; '') from (select upper(public.v8_trim(x ->> ''item_no'')) as ino, string_agg(coalesce(x ->> ''__row'', ''?''), '', '' order by o) as rs'
     || ' from jsonb_array_elements(p_rows) with ordinality t(x, o) where public.v8_trim(x ->> ''item_no'') <> '''' group by 1 having count(*) > 1 order by min(o) limit 10) z);' || chr(10)
     || '  if m is not null then raise exception ''File BOM có 2 dòng cùng số Mục: %. Sửa file rồi nhập lại.'', m; end if;' || chr(10)
     || '  c := public.lsx_norm(l);',
     'bắt buộc nhập PO'),
    -- lời nhắn: màn hình Chi tiết hủy không còn, khôi phục ngay ở danh sách
    ('public.import_bom(jsonb, text)', 'thì khôi phục ở Lệnh & In QR › Chi tiết hủy.', 'thì khôi phục ở Lệnh & In QR.', 'thì khôi phục ở Lệnh & In QR.')) v(fn, o, n, mark)
  loop
    f := to_regprocedure(r.fn);
    d := pg_get_functiondef(f);
    if strpos(d, r.mark) > 0 then continue; end if;
    if (length(d) - length(replace(d, r.o, ''))) / length(r.o) <> 1 then
      raise exception 'Không xác định được đoạn cần sửa trong % (%)', r.fn, left(r.o, 60);
    end if;
    execute replace(d, r.o, r.n);
  end loop;
end $$;

-- Kiểm tra dữ liệu LSX đang có (chỉ đọc): dup = cùng LSX có Mục trùng; spell = một LSX viết 2 kiểu (TBNN.5/9 và TBNN.05/09);
-- nost = LSX không có công đoạn nào trong danh mục
create or replace function public.lsx_check() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not (public.is_admin() or public.has_perm('import')) then raise exception 'Bạn chưa được cấp quyền nhập lệnh sản xuất'; end if;
  return (with d as materialized (
      select i.lsx, upper(btrim(i.item_no)) as ino from public.items i where btrim(i.item_no) <> '' group by 1, 2 having count(*) > 1
    ), dl as (select d.lsx, count(*) as n from d group by 1 order by public.v81_nat(d.lsx) limit 50
    ), sp as (select public.lsx_norm(s.lsx) as c, jsonb_agg(jsonb_build_object('lsx', s.lsx, 'n', s.n_items) order by s.lsx) as l
                from public.lsx_summary s where public.lsx_norm(s.lsx) is not null group by 1 having count(*) > 1)
    select jsonb_build_object(
      'n_dup', (select count(distinct d.lsx) from d),
      'dup', coalesce((select jsonb_agg(jsonb_build_object('lsx', dl.lsx, 'n', dl.n, 'rows',
                 (select jsonb_agg(z.j order by z.k, z.at) from (
                    select public.v81_nat(i.item_no) as k, i.created_at as at,
                           jsonb_build_object('id', i.id, 'item_no', i.item_no, 'po', i.po, 'code', i.part_code, 'name', i.part_name, 'qty', i.qty_required,
                             'cum', coalesce((select max(y.qty) from public.item_stage_summary y where y.item_id = i.id), 0),
                             'by', i.imp_name, 'at', coalesce(i.imp_at, i.created_at), 'off', i.cancel_at is not null) as j
                      from d join public.items i on i.lsx = d.lsx and upper(btrim(i.item_no)) = d.ino
                     where d.lsx = dl.lsx order by 1, 2 limit 200) z)) order by public.v81_nat(dl.lsx)) from dl), '[]'::jsonb),
      'spell', coalesce((select jsonb_agg(sp.l order by sp.c) from sp), '[]'::jsonb),
      'nost', coalesce((select jsonb_agg(jsonb_build_object('lsx', s.lsx, 'n', s.n_items) order by public.v81_nat(s.lsx))
                          from public.lsx_summary s where s.per_stage = '{}'::jsonb), '[]'::jsonb)));
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- Quyền gọi
-- ---------------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['lsx_steps_chg(jsonb, jsonb)', 'lsx_ver_tg()', 'item_ino_msg(public.items)', 'items_ino_chk()', 'item_ino_dup(text, text, text, text)',
    'nest_lsxf(text, text, text[])'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['nest_mark(text[])', 'nest_lsx(text, text, int)', 'nest_stat(jsonb, text, int)', 'lsx_check()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

do $$ declare n int; begin
  select count(*) into n from (select distinct i.lsx from public.items i where btrim(i.item_no) <> '' group by i.lsx, upper(btrim(i.item_no)) having count(*) > 1) z;
  if n > 0 then raise notice 'LƯU Ý: % LSX đang có 2 dòng cùng số Mục. Dữ liệu giữ nguyên — xem ở Lệnh & In QR › Kiểm tra LSX.', n; end if;
end $$;

notify pgrst, 'reload schema';
$m0019$;
begin
  if to_regclass('public.app_migrations') is null then raise exception 'Chưa có bảng app_migrations: chạy 0000_baseline.sql trước'; end if;
  perform pg_advisory_xact_lock(hashtext('public.app_migrations'));
  ck := md5(replace(b, chr(13), ''));
  select m.name, m.checksum into old from public.app_migrations m where m.version = v;
  if found then
    tach := old.name = 'ten_tuong_duong';                  -- bản tách rời trước khi gộp: chạy tiếp, đổi ghi nhận sang bản gộp
    if not tach and old.name is distinct from nm then
      raise exception 'Số % trên máy chủ này đã dùng cho bản “%” nên “%” chưa được chạy. Không có gì thay đổi — báo người lập trình cấp số mới.', v, old.name, nm; end if;
    if not tach and old.checksum is distinct from ck then
      raise exception 'Bản % (%) đã chạy có nội dung khác file này. Không có gì thay đổi — báo người lập trình trước khi chạy tiếp.', v, nm; end if;
    if not tach then
      raise notice 'Bỏ qua % (%): đã chạy', v, nm;
      return;
    end if;
  end if;
  execute b;
  if tach then
    delete from public.app_migrations where version = v or (version = '0020' and name = 'lsx_version');
    raise notice 'Đã chuyển bản tách rời 0019 / 0020 sang bản gộp % (%)', v, nm;
  end if;
  insert into public.app_migrations (version, name, checksum) values (v, nm, ck);
  raise notice 'Đã chạy % (%)', v, nm;
end $mig$;
