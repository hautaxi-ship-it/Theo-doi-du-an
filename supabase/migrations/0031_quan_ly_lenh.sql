-- =====================================================================
-- 0031_quan_ly_lenh · Mốc 3 (quản lý Lệnh) · 23/12/2026. Chạy SAU 0030_tien_do_nhu_cu. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0030. Dùng lại SQL của hệ thống cũ:
--   · import_items (0002 + 0013 + 0016 + 0019 + 0020 + 0023) và cách ghi cụm cha của import_bom (0021 PHẦN 4) để nhập BOM;
--   · stage_alias / stage_alias_add (0019) để nhớ tên công đoạn trong BOM;
--   · item_cancel / item_restore / cancel_get / cancel_lsx (0018, 0019) để báo hủy — giữ nguyên, không dựng lại;
--   · cn_cfg_get / cn_cfg_set / cn_lsx_list / cn_items (0003, 0011, 0016) cho Công nghệ máy — giữ nguyên.
-- Thêm mới:
--   1. Tên nhà máy trong BOM chuẩn chưa có ở plant_alias (khối Xưởng Dân dụng, các cột Nguồn gốc).
--   2. tq_slow(): ô "Công đoạn chậm nhất" ở Tổng quan chỉ lấy công đoạn của nhà máy theo dõi (tracked_plants).
--   3. Nhập BOM vào LSX đã tạo: bom_stage_match (ghép tên công đoạn trong BOM với danh mục, theo nhà máy của khối),
--      lsx_bom_import (kiểm tra / ghi; không nhập trùng), bảng lsx_bom (phiên bản BOM), cột items.bom_origin (Nguồn gốc).
--   4. Giảm số lượng chi tiết: item_qty_set (quyền "Sửa chi tiết" data.s, chỉ LSX của mình như báo hủy), nhật ký item_qty_log,
--      item_hist (nhật ký báo hủy + giảm số lượng của một chi tiết).
--   5. In QR: nhật ký in / in lại (qr_print_log, qr_log_add, qr_log_get); cài đặt nhãn label_cfg_put (chỉ quản trị viên).
-- =====================================================================
do $mig$
declare v text := '0031'; nm text := 'quan_ly_lenh'; old record; ck text;
  b text := $m0031$
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0030' and m.name = 'tien_do_nhu_cu') then
    raise exception 'Thiếu 0030_tien_do_nhu_cu: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 1. Tên nhà máy trong BOM chuẩn (hàng 4 và khối Nguồn gốc). Chỉ thêm khi chưa có — không ghi đè chỉnh sửa của quản trị viên.
-- ---------------------------------------------------------------------------------------------------------------------
insert into public.plant_alias (akey, alias, plant, workshop, workshop_name, note)
select public.plant_akey(a), a, p, w, wn, n from (values
  ('Xưởng Sản xuất Thiết bị dân dụng', 'THCK', 'DD', 'Xưởng Dân dụng', 'Khối EP–EY của BOM chuẩn'),
  ('TBDD', 'THCK', 'DD', 'Xưởng Dân dụng', 'Cột Nguồn gốc của BOM'),
  ('Thân Võ', 'KTV', null, null, 'Cột Nguồn gốc của BOM'),
  ('Thân Vỏ', 'KTV', null, null, 'Cột Nguồn gốc của BOM'),
  ('NM Khuôn', 'NMK', null, null, 'Cột Nguồn gốc của BOM')
) x(a, p, w, wn, n)
on conflict (akey) do nothing;

-- ---------------------------------------------------------------------------------------------------------------------
-- 2. Tổng quan · Công đoạn chậm nhất: cùng cách tính với ovw_stats (0018), chỉ công đoạn của nhà máy theo dõi
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.tq_slow() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare ss text[]; td date := public.v8_today();
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản đã bị khóa'; end if;
  ss := array(select s.name from public.stages s
               where public.tdq_plant_of(s.name) <> 'NGOAI'
                 and (public.is_admin() or s.name = any(coalesce(public.my_stages(), '{}'))));
  return coalesce((select jsonb_agg(jsonb_build_object('stage', z.k, 'plant', public.tdq_plant_of(z.k), 'pct', z.pct, 'q', z.q, 'r', z.r, 'late', z.late)
                                    order by z.pct, z.r desc, z.k)
             from (select k, floor(100 * sum((s.per_stage -> k ->> 'q')::numeric) / nullif(sum((s.per_stage -> k ->> 'r')::numeric), 0))::int as pct,
                          sum((s.per_stage -> k ->> 'q')::numeric) as q, sum((s.per_stage -> k ->> 'r')::numeric) as r,
                          count(*) filter (where (s.per_stage -> k ->> 'm')::date < td) as late
                     from public.lsx_summary s cross join unnest(ss) k where s.per_stage ? k
                    group by k having sum((s.per_stage -> k ->> 'q')::numeric) < sum((s.per_stage -> k ->> 'r')::numeric)
                    order by 2, 4 desc, 1 limit 5) z), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 3. Nhập BOM vào LSX đã tạo
-- ---------------------------------------------------------------------------------------------------------------------
alter table public.items add column if not exists bom_origin jsonb;
comment on column public.items.bom_origin is '0031: khối Nguồn gốc của BOM (gia công / khách hàng cấp / mua ngoài / phôi thô → mã nhà máy). Gợi ý loại IO ở Mốc 6.';

create table if not exists public.lsx_bom (
  id            bigint generated always as identity primary key,
  lsx           text not null,
  ver_issue     text,                 -- Lần ban hành lớn nhất trong file
  ver_rev       text,                 -- Lần sửa đổi lớn nhất trong file
  file_name     text,
  sheet         text,
  order_name    text,
  n_items       int not null default 0,
  n_rows        int not null default 0,   -- số dòng chi tiết đọc được trong file
  n_skip        int not null default 0,   -- số dòng lỗi người dùng chọn bỏ qua
  imported_at   timestamptz not null default now(),
  imported_by   uuid,
  imported_name text
);
comment on table public.lsx_bom is '0031: phiên bản BOM của từng LSX (mỗi lần nhập một dòng). Chỉ đọc, ghi qua lsx_bom_import.';
create index if not exists lsx_bom_lsx_idx on public.lsx_bom (lsx, imported_at desc);
alter table public.lsx_bom enable row level security;
revoke all on public.lsx_bom from public, anon, authenticated;

-- Ghép một tên công đoạn trong BOM (st, nhà máy ghi ở hàng 4 = f, nhóm ở hàng 5 = g) với danh mục.
-- Cùng thứ tự với bộ đọc BOM của hệ thống cũ (stageMatcher): trùng tên → tên rút gọn / tên tương đương chung → tên tương
-- đương đã xác nhận cho đúng nhà máy đó. Nhiều công đoạn cùng tên: chọn theo nhà máy (so MÃ nhà máy) rồi theo nhóm.
-- why: ok | none (chưa có) | fac (chỉ có ở nhà máy khác) | many (nhiều công đoạn cùng tên, không phân được).
create or replace function public.bom_stage_pick(p_st text, p_f text, p_g text, p_plant text, p_sg jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare k text := public.stage_akey(p_st); lo text := lower(public.v8_trim(regexp_replace(coalesce(p_st, ''), '\s+', ' ', 'g')));
        gk text := public.stage_akey(p_g); r1 jsonb; r2 jsonb; conf text[]; ali text[]; c1 text[]; c2 text[];
begin
  if k = '' then return jsonb_build_object('stage', null, 'why', 'none', 'cand', '[]'::jsonb); end if;
  ali := array(select distinct a.stage from public.stage_alias a where a.akey = k and a.fac = '');
  with info as (
    select s.name as s, coalesce(nullif(p_sg -> 'base' ->> s.name, ''), s.name) as b from public.stages s
  ), f as (
    select s, lower(public.v8_trim(regexp_replace(b, '\s+', ' ', 'g'))) = lo or lower(public.v8_trim(regexp_replace(s, '\s+', ' ', 'g'))) = lo as ex,
           public.stage_akey(s) = k or public.stage_akey(b) = k as ky, s = any(ali) as al
      from info
  )
  select coalesce(array_agg(s order by s) filter (where ex), '{}'), coalesce(array_agg(s order by s) filter (where ex or ky or al), '{}')
    into c1, c2 from f;
  r1 := public.bom_stage_pick1(c1, p_plant, gk);
  if r1 ->> 'why' = 'ok' then return r1; end if;
  r2 := public.bom_stage_pick1(c2, p_plant, gk);
  if r2 ->> 'why' = 'ok' then return r2 || jsonb_build_object('via', (r2 ->> 'stage') = any(ali)); end if;
  conf := array(select distinct a.stage from public.stage_alias a
                 where a.akey = k and a.fac <> '' and a.fkey = public.stage_akey(p_f)
                   and exists (select 1 from public.stages s where s.name = a.stage));
  if cardinality(conf) = 1 then return jsonb_build_object('stage', conf[1], 'why', 'ok', 'cand', to_jsonb(conf), 'via', true); end if;
  if jsonb_array_length(r1 -> 'cand') > 0 and r2 ->> 'why' <> 'many' then return r1; end if;
  return r2;
end $$;

-- Chọn trong danh sách ứng viên: 1 ứng viên khác nhà máy → fac; nhiều ứng viên → điểm nhà máy (2) + nhóm (1), lấy duy nhất điểm cao nhất
create or replace function public.bom_stage_pick1(p_cand text[], p_plant text, p_gk text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare n int := coalesce(cardinality(p_cand), 0); top int; nt int; best text; cp text;
begin
  if n = 0 then return jsonb_build_object('stage', null, 'why', 'none', 'cand', '[]'::jsonb); end if;
  if n = 1 then
    cp := (public.stage_plant(p_cand[1])).plant;
    if p_plant is not null and cp is not null and cp <> p_plant then
      return jsonb_build_object('stage', null, 'why', 'fac', 'cand', to_jsonb(p_cand));
    end if;
    return jsonb_build_object('stage', p_cand[1], 'why', 'ok', 'cand', to_jsonb(p_cand));
  end if;
  with sc as (
    select c, (case when p_plant is not null and (public.stage_plant(c)).plant = p_plant then 2 else 0 end)
              + (case when coalesce(p_gk, '') <> '' and public.stage_akey(public.nest_grp((select a.value from public.app_settings a where a.key = 'stage_groups'), c)) = p_gk then 1 else 0 end) as p
      from unnest(p_cand) c
  )
  select max(p), count(*) filter (where p = (select max(p) from sc)), min(c) filter (where p = (select max(p) from sc)) into top, nt, best from sc;
  if (top >= 2 or (top = 1 and p_plant is null)) and nt = 1 then
    return jsonb_build_object('stage', best, 'why', 'ok', 'cand', to_jsonb(p_cand));
  end if;
  return jsonb_build_object('stage', null, 'why', 'many', 'cand', to_jsonb(p_cand));
end $$;

-- p_cols = [{key, st, f, g}] (cột công đoạn đọc từ hàng tiêu đề BOM). Trả mỗi cột: nhà máy (theo tên ở hàng 4), công đoạn khớp hoặc lý do.
create or replace function public.bom_stage_match(p_cols jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare c jsonb; res jsonb := '[]'::jsonb; pl record; sg jsonb; r jsonb; fs jsonb := '{}'::jsonb; fk text;
begin
  perform public.perm_need('data.t');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if jsonb_typeof(p_cols) is distinct from 'array' then raise exception 'Tham số không hợp lệ: danh sách cột công đoạn'; end if;
  if jsonb_array_length(p_cols) > 400 then raise exception 'BOM có quá nhiều cột công đoạn (tối đa 400)'; end if;
  select coalesce(a.value, '{}'::jsonb) into sg from public.app_settings a where a.key = 'stage_groups';
  for c in select x from jsonb_array_elements(p_cols) x loop
    fk := coalesce(c ->> 'f', '');
    if not fs ? fk then
      select * into pl from public.plant_of(fk);
      fs := fs || jsonb_build_object(fk, jsonb_build_object('plant', pl.plant, 'workshop', pl.workshop, 'workshop_name', pl.workshop_name,
                                                             'internal', (select p.internal from public.plant p where p.code = pl.plant)));
    end if;
    if fs -> fk ->> 'plant' is null then
      r := jsonb_build_object('stage', null, 'why', 'noplant', 'cand', '[]'::jsonb);
    else
      r := public.bom_stage_pick(c ->> 'st', fk, c ->> 'g', fs -> fk ->> 'plant', sg);
    end if;
    res := res || jsonb_build_array(jsonb_build_object('key', c ->> 'key') || (fs -> fk) || r
             || case when r ->> 'stage' is not null then jsonb_build_object('stage_plant', (public.stage_plant(r ->> 'stage')).plant,
                                                                              'stage_kind', (public.stage_plant(r ->> 'stage')).kind) else '{}'::jsonb end);
  end loop;
  return jsonb_build_object('cols', res,
    'stages', coalesce((select jsonb_agg(jsonb_build_object('name', s.name, 'plant', (public.stage_plant(s.name)).plant, 'kind', (public.stage_plant(s.name)).kind,
                                                       'group', public.nest_grp(sg, s.name)) order by s.seq, s.name) from public.stages s), '[]'::jsonb));
end $$;

-- Nguồn gốc của dòng BOM: {gc: [tên], mua: [...], phoi: [...], khac: [...], kh: true} → tên nhà máy đổi sang mã (TCT THCK → THCK, NM Khuôn → NMK…),
-- tên không phải nhà máy giữ nguyên (ví dụ "Thuộc Chi Tiết Kho Dùng Chung")
create or replace function public.bom_origin_norm(p jsonb) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select case when jsonb_typeof(p) <> 'object' then null else
    coalesce((select jsonb_object_agg(e.key,
                case when jsonb_typeof(e.value) = 'array'
                     then (select coalesce(jsonb_agg(distinct coalesce((public.plant_of(v)).plant, v)), '[]'::jsonb) from jsonb_array_elements_text(e.value) v)
                     else e.value end)
                from jsonb_each(p) e where e.key in ('gc', 'mua', 'phoi', 'khac', 'kh')), '{}'::jsonb)
    || jsonb_build_object('raw', p) end
$$;

-- Nhập BOM vào một LSX đã tạo. p_rows: các dòng như import_items (item_no, part_code, part_name, qty_required, qty_per_product, steps,
-- material, dim_*, shape, dn, dt, mat_desc, kl_dh, tech_note, parent_no, lvl, origin, __row); LSX, PO lấy theo LSX đã tạo.
-- p_mode: check (chỉ kiểm, trả lỗi từng dòng) | write (ghi; còn lỗi thì dừng, không ghi gì).
-- Không nhập trùng: LSX đã có chi tiết thì từ chối (như import_bom của hệ thống cũ).
create or replace function public.lsx_bom_import(p_lsx text, p_rows jsonb, p_mode text default 'check', p_meta jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare c text := public.lsx_norm(p_lsx); x public.lsx_plan; n int; k int := 0; r jsonb; rows2 jsonb; m text; h record; cids uuid[];
        errs jsonb := '[]'::jsonb; acc jsonb; ins int := 0; skp int := 0; dupj jsonb; e jsonb; ro int := 0; rown int;
begin
  perform public.perm_need('data.t');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if not public.has_perm('import') then raise exception 'Bạn chưa được cấp quyền nhập lệnh sản xuất'; end if;
  if p_mode is null or p_mode not in ('check', 'write') then raise exception 'Tham số không hợp lệ: p_mode (chỉ nhận check, write)'; end if;
  select * into x from public.lsx_plan z where z.code = c;
  if not found then raise exception 'LSX % chưa được tạo trong phần mềm — tạo LSX trước rồi mới nhập BOM', coalesce(p_lsx, ''); end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy sản xuất, không nhập BOM', c; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'File BOM không có dòng chi tiết nào để nhập'; end if;
  n := jsonb_array_length(p_rows);
  if n > 5000 then raise exception 'Mỗi lần nhập BOM tối đa 5.000 chi tiết (đang gửi % dòng)', n; end if;
  perform pg_advisory_xact_lock(hashtextextended('import_bom|' || c, 0));      -- cùng khóa với import_bom: hai người nhập cùng LSX phải chờ nhau

  -- Không nhập trùng
  select count(*) as n, min(coalesce(i.imp_at, i.created_at)) as at,
         (array_agg(coalesce(nullif(i.imp_name, ''), '') order by coalesce(i.imp_at, i.created_at)))[1] as who
    into h from public.items i where i.lsx = c;
  if h.n > 0 then
    dupj := jsonb_build_object('n', h.n, 'at', h.at, 'by', h.who,
              'bom', (select to_jsonb(b) from public.lsx_bom b where b.lsx = c order by b.imported_at desc limit 1));
    if p_mode = 'write' then
      raise exception '%', format('LSX %s đã có %s chi tiết (nhập lúc %s%s) — không nhập trùng. Cần thêm chi tiết thì dùng Thêm chi tiết; BOM thay đổi thì làm theo quy trình điều chỉnh BOM.',
        c, h.n, coalesce(to_char(h.at at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM/YYYY'), '?'), case when h.who <> '' then ' bởi ' || h.who else '' end);
    end if;
  end if;

  -- Kiểm thêm của BOM (ngoài import_items): bắt buộc mã chi tiết; Mục không trùng trong file
  for e in select z from jsonb_array_elements(p_rows) z loop
    ro := ro + 1;
    rown := case when e ->> '__row' ~ '^\d{1,9}$' then (e ->> '__row')::int else ro end;
    if public.v8_trim(e ->> 'part_code') = '' then errs := errs || jsonb_build_array(jsonb_build_object('row', rown, 'err', 'thiếu mã chi tiết')); end if;
    if e ? 'origin' and jsonb_typeof(e -> 'origin') not in ('object', 'null') then
      errs := errs || jsonb_build_array(jsonb_build_object('row', rown, 'err', 'Nguồn gốc không hợp lệ'));
    end if;
  end loop;
  m := (select string_agg('Mục ' || z.ino || ' (dòng ' || z.rs || ')', '; ')
          from (select upper(public.v8_trim(t.x ->> 'item_no')) as ino, string_agg(coalesce(t.x ->> '__row', '?'), ', ' order by t.oi) as rs
                  from jsonb_array_elements(p_rows) with ordinality t(x, oi) where public.v8_trim(t.x ->> 'item_no') <> ''
                 group by 1 having count(*) > 1 order by min(t.oi) limit 10) z);
  if m is not null then
    if p_mode = 'write' then raise exception 'File BOM có 2 dòng cùng số Mục: %. Sửa file rồi nhập lại.', m; end if;
    errs := errs || jsonb_build_array(jsonb_build_object('row', null, 'err', 'File BOM có 2 dòng cùng số Mục: ' || m));
  end if;
  if p_mode = 'write' and jsonb_array_length(errs) > 0 then
    raise exception 'Dòng %: %', coalesce(errs -> 0 ->> 'row', '?'), errs -> 0 ->> 'err';
  end if;

  rows2 := (select jsonb_agg((t.x - 'origin' - 'parent_no' - 'lvl')
                              || jsonb_build_object('lsx', c, 'po', x.po)
                              || case when public.v8_trim(t.x ->> 'order_name') = '' and x.order_name <> '' then jsonb_build_object('order_name', x.order_name) else '{}'::jsonb end
                              order by t.oi)
              from jsonb_array_elements(p_rows) with ordinality t(x, oi));
  if p_mode = 'check' then
    acc := jsonb_build_object('n_new', 0, 'n_existing', 0, 'errors', errs);
    while k < n loop
      r := public.import_items((select jsonb_agg(z order by t.oi) from jsonb_array_elements(rows2) with ordinality t(z, oi) where t.oi > k and t.oi <= k + 1000), 'check');
      acc := jsonb_build_object('n_new', (acc ->> 'n_new')::int + (r ->> 'n_new')::int,
                                'n_existing', (acc ->> 'n_existing')::int + (r ->> 'n_existing')::int,
                                'errors', (acc -> 'errors') || coalesce(r -> 'errors', '[]'::jsonb));
      k := k + 1000;
    end loop;
    return acc || jsonb_build_object('ok', true, 'mode', p_mode, 'n', n, 'lsx', c, 'po', x.po, 'dup', dupj);
  end if;

  while k < n loop
    r := public.import_items((select jsonb_agg(z order by t.oi) from jsonb_array_elements(rows2) with ordinality t(z, oi) where t.oi > k and t.oi <= k + 1000), 'skip');
    ins := ins + (r ->> 'inserted')::int; skp := skp + (r ->> 'skipped')::int;
    k := k + 1000;
  end loop;
  -- Cụm cha + cấp (như import_bom 0021 PHẦN 4): cụm cha không có trong lần nhập = không thuộc cụm
  with z as (
    select upper(public.v8_trim(t.x ->> 'item_no')) as ino, nullif(upper(public.v8_trim(t.x ->> 'parent_no')), '') as pno,
           case when t.x ->> 'lvl' ~ '^\s*\d{1,2}\s*$' then (t.x ->> 'lvl')::smallint end as lvl
      from jsonb_array_elements(p_rows) t(x)
  ), u as (
    update public.items i set parent_id = p.id, lvl = z.lvl
      from z left join public.items p on p.lsx = c and p.cancel_at is null and upper(btrim(p.item_no)) = z.pno
     where i.lsx = c and i.cancel_at is null and upper(btrim(i.item_no)) = z.ino and (z.pno is not null or z.lvl is not null)
       and p.id is distinct from i.id and (i.parent_id, i.lvl) is distinct from (p.id, z.lvl)
    returning i.id
  )
  select array_agg(id) into cids from u;
  if cids is not null then
    perform public.isum_refresh(cids);
    perform public.lsx_summary_refresh(array[c]);
  end if;
  -- Nguồn gốc (khối FM–FX)
  update public.items i set bom_origin = public.bom_origin_norm(t.x -> 'origin')
    from jsonb_array_elements(p_rows) t(x)
   where i.lsx = c and upper(btrim(i.item_no)) = upper(public.v8_trim(t.x ->> 'item_no'))
     and jsonb_typeof(t.x -> 'origin') = 'object' and t.x -> 'origin' <> '{}'::jsonb;
  insert into public.lsx_bom (lsx, ver_issue, ver_rev, file_name, sheet, order_name, n_items, n_rows, n_skip, imported_by, imported_name)
  values (c, nullif(left(public.v8_trim(p_meta ->> 'ver_issue'), 20), ''), nullif(left(public.v8_trim(p_meta ->> 'ver_rev'), 20), ''),
          nullif(left(public.v8_trim(p_meta ->> 'file'), 200), ''), nullif(left(public.v8_trim(p_meta ->> 'sheet'), 100), ''),
          nullif(left(public.v8_trim(p_meta ->> 'order_name'), 300), ''), ins,
          coalesce(case when p_meta ->> 'n_rows' ~ '^\d{1,6}$' then (p_meta ->> 'n_rows')::int end, n),
          coalesce(case when p_meta ->> 'n_skip' ~ '^\d{1,6}$' then (p_meta ->> 'n_skip')::int end, 0),
          auth.uid(), public.cfg_me());
  return jsonb_build_object('ok', true, 'mode', p_mode, 'n', n, 'lsx', c, 'inserted', ins, 'skipped', skp, 'n_cum', coalesce(cardinality(cids), 0));
end $$;

-- Phiên bản BOM gần nhất của các LSX
create or replace function public.lsx_bom_info(p_codes text[]) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return coalesce((select jsonb_object_agg(z.lsx, to_jsonb(z) - 'id' - 'imported_by')
                     from (select distinct on (b.lsx) b.* from public.lsx_bom b where b.lsx = any(coalesce(p_codes, '{}'))
                            order by b.lsx, b.imported_at desc) z), '{}'::jsonb);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 4. Giảm số lượng chi tiết (hủy một phần). Cùng quy tắc người được làm như báo hủy (0018): người nhập LSX hoặc quản trị viên.
-- ---------------------------------------------------------------------------------------------------------------------
create table if not exists public.item_qty_log (
  id         bigint generated always as identity primary key,
  item_id    uuid not null,                  -- không khóa ngoại: nhật ký còn khi chi tiết bị xóa
  lsx        text not null,
  item_no    text,
  part_code  text,
  part_name  text,
  old_qty    numeric not null,
  new_qty    numeric not null,
  done_qty   numeric,                        -- số đã làm lớn nhất lúc giảm
  reason     text not null,
  at         timestamptz not null default now(),
  by_id      uuid,
  by_name    text
);
comment on table public.item_qty_log is '0031: nhật ký giảm SL/ĐH chi tiết. Chỉ đọc, ghi qua item_qty_set.';
create index if not exists item_qty_log_item_idx on public.item_qty_log (item_id, at);
alter table public.item_qty_log enable row level security;
revoke all on public.item_qty_log from public, anon, authenticated;

create or replace function public.item_qty_set(p_id uuid, p_qty numeric, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare i public.items; rs text := public.v8_trim(p_reason); dn numeric; dst text; u record;
begin
  perform public.perm_need('data.s');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if length(coalesce(rs, '')) < 3 then raise exception 'Nhập lý do giảm số lượng (ít nhất 3 ký tự)'; end if;
  if length(rs) > 500 then raise exception 'Lý do tối đa 500 ký tự'; end if;
  select * into i from public.items x where x.id = p_id for update;      -- chờ lượt quét đang lưu của chi tiết này
  if not found then raise exception 'Không tìm thấy chi tiết'; end if;
  if i.cancel_at is not null then raise exception '%', public.item_off_msg(i); end if;
  if not public.lsx_mine(i.lsx) then
    select * into u from public.lsx_up(i.lsx);
    raise exception 'Chỉ người nhập LSX % (%) hoặc quản trị viên được giảm số lượng chi tiết', i.lsx, coalesce(nullif(u.who, ''), 'không rõ');
  end if;
  if p_qty is null or p_qty <= 0 then raise exception 'SL/ĐH mới phải lớn hơn 0. Bỏ cả chi tiết thì dùng Báo hủy.'; end if;
  if round(p_qty, 2) <> p_qty then raise exception 'SL/ĐH mới tối đa 2 chữ số thập phân'; end if;
  if p_qty >= i.qty_required then
    raise exception 'Chỉ giảm số lượng: SL/ĐH mới (%) phải nhỏ hơn SL/ĐH hiện tại (%)', p_qty, i.qty_required;
  end if;
  -- Không giảm dưới số đã báo thật ở bất kỳ công đoạn nào (lần ghi tiến độ, chuyển giao, BBGH đều không vượt số này)
  select z.c, z.stage || case when z.visit > 1 then ' (lần ' || z.visit || ')' else '' end into dn, dst
    from (select s.stage, s.visit, public.v81_cum(i.id, s.stage, s.visit) as c from public.v8_steps(i.steps) s) z
   order by z.c desc nulls last limit 1;
  if coalesce(dn, 0) > p_qty then
    raise exception 'Không giảm dưới số đã làm: công đoạn % đã báo %. Hoàn tác / trả lại phần thừa trước nếu cần.', dst, dn;
  end if;
  if exists (select 1 from public.bb_scan b where b.item_id = i.id and b.bb_qty > p_qty)
     or exists (select 1 from public.handover h where h.item_id = i.id and h.bb_qty > p_qty) then
    raise exception 'Không giảm dưới số đã vào biên bản giao hàng';
  end if;
  update public.items x set qty_required = p_qty where x.id = i.id;
  insert into public.item_qty_log (item_id, lsx, item_no, part_code, part_name, old_qty, new_qty, done_qty, reason, by_id, by_name)
  values (i.id, i.lsx, i.item_no, i.part_code, i.part_name, i.qty_required, p_qty, coalesce(dn, 0), rs, auth.uid(), public.cfg_me());
  return jsonb_build_object('id', i.id, 'lsx', i.lsx, 'old_qty', i.qty_required, 'new_qty', p_qty, 'done', coalesce(dn, 0));
end $$;

-- Nhật ký một chi tiết: báo hủy / khôi phục (cancel_get, 0019) + giảm số lượng
create or replace function public.item_hist(p_item uuid) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return coalesce(public.cancel_get(p_item), '{}'::jsonb)
         || jsonb_build_object('qty_log', coalesce((select jsonb_agg(jsonb_build_object('at', l.at, 'by', l.by_name, 'old', l.old_qty, 'new', l.new_qty,
                                                                                      'done', l.done_qty, 'reason', l.reason) order by l.at, l.id)
                                                      from public.item_qty_log l where l.item_id = p_item), '[]'::jsonb),
                               'can_qty', public.can_do('data.s') and coalesce((select public.lsx_mine(i.lsx) from public.items i where i.id = p_item), false));
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 5. In QR: nhật ký in / in lại, cài đặt nhãn
-- ---------------------------------------------------------------------------------------------------------------------
create table if not exists public.qr_print_log (
  id        bigint generated always as identity primary key,
  batch     uuid not null,
  item_id   uuid not null,
  lsx       text,
  n_labels  int not null,
  per_label numeric,
  reprint   boolean not null default false,
  at        timestamptz not null default now(),
  by_id     uuid,
  by_name   text
);
comment on table public.qr_print_log is '0031: mỗi lần in nhãn QR (in lần đầu / in lại). Chỉ đọc, ghi qua qr_log_add.';
create index if not exists qr_print_log_item_idx on public.qr_print_log (item_id, at desc);
alter table public.qr_print_log enable row level security;
revoke all on public.qr_print_log from public, anon, authenticated;

-- p_rows = [{id, n (số nhãn), per (SL trên nhãn)}]. In lại = chi tiết đã có lần in trước.
create or replace function public.qr_log_add(p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare bt uuid := gen_random_uuid(); n int; nr int;
begin
  perform public.perm_need('data.qr');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'Chưa chọn chi tiết để in'; end if;
  if jsonb_array_length(p_rows) > 5000 then raise exception 'Mỗi lần in tối đa 5.000 chi tiết'; end if;
  insert into public.qr_print_log (batch, item_id, lsx, n_labels, per_label, reprint, by_id, by_name)
  select bt, i.id, i.lsx, greatest(coalesce(case when z.x ->> 'n' ~ '^\d{1,6}$' then (z.x ->> 'n')::int end, 1), 1),
         case when z.x ->> 'per' ~ '^\d{1,9}(\.\d+)?$' then (z.x ->> 'per')::numeric end,
         exists (select 1 from public.qr_print_log l where l.item_id = i.id), auth.uid(), public.cfg_me()
    from jsonb_array_elements(p_rows) z(x) join public.items i on i.id::text = z.x ->> 'id';
  get diagnostics n = row_count;
  select count(*) into nr from public.qr_print_log l where l.batch = bt and l.reprint;
  return jsonb_build_object('batch', bt, 'n', n, 'reprint', nr);
end $$;

create or replace function public.qr_log_get(p_ids uuid[]) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_need('data.qr', 'data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return coalesce((select jsonb_object_agg(z.item_id, jsonb_build_object('n', z.n, 'labels', z.labels, 'last_at', z.last_at, 'last_by', z.last_by))
                     from (select l.item_id, count(*) as n, sum(l.n_labels) as labels, max(l.at) as last_at,
                                  (array_agg(l.by_name order by l.at desc))[1] as last_by
                             from public.qr_print_log l where l.item_id = any(coalesce(p_ids, '{}')) group by l.item_id) z), '{}'::jsonb);
end $$;

-- Cài đặt nhãn dùng chung (app_settings 'label', đọc qua app_boot.settings.label như hệ thống cũ). Chỉ quản trị viên.
create or replace function public.label_cfg_put(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare w numeric; h numeric; q numeric; pd numeric;
begin
  perform public.perm_admin();
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Cài đặt nhãn không hợp lệ'; end if;
  begin
    w := (p ->> 'lw')::numeric; h := (p ->> 'lh')::numeric; q := (p ->> 'lq')::numeric; pd := coalesce((p ->> 'lp')::numeric, 0);
  exception when others then raise exception 'Rộng, Cao, QR, Lề phải là số (mm)'; end;
  if w is null or h is null or q is null or w < 10 or h < 10 or w > 300 or h > 300 or q < 5 or pd < 0 or 2 * pd >= least(w, h) then
    raise exception 'Kích thước nhãn chưa hợp lệ: Rộng, Cao từ 10 đến 300 mm, QR từ 5 mm, lề nhỏ hơn nửa cạnh ngắn';
  end if;
  if coalesce(p ->> 'ldpi', '203') not in ('203', '300', '600') then raise exception 'Độ phân giải chỉ nhận 203, 300 hoặc 600 dpi'; end if;
  if pg_column_size(p) > 20000 then raise exception 'Cài đặt nhãn quá lớn'; end if;
  insert into public.app_settings (key, value) values ('label', p)
  on conflict (key) do update set value = excluded.value;
  perform public.cfg_log_add('cat', 'Cài đặt nhãn QR', jsonb_build_object('chg', jsonb_build_array(jsonb_build_object('t', 'Nhãn QR', 'b', p))));
  return p;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- Quyền gọi
-- ---------------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['tq_slow()', 'bom_stage_match(jsonb)', 'lsx_bom_import(text, jsonb, text, jsonb)', 'lsx_bom_info(text[])',
                           'item_qty_set(uuid, numeric, text)', 'item_hist(uuid)', 'qr_log_add(jsonb)', 'qr_log_get(uuid[])', 'label_cfg_put(jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['bom_stage_pick(text, text, text, text, jsonb)', 'bom_stage_pick1(text[], text, text)', 'bom_origin_norm(jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0031$;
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
