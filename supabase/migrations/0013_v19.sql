-- =====================================================================
-- 0013_v19 · nguồn: sql/supabase_patch_v19.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0013 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0013'; nm text := 'v19'; old text;
  b text := $m0013$
-- =====================================================================
-- V19 · Baocaotiendo SG · 15/12/2026 — migration 0013 (chạy SAU 0012_qc). Một giao dịch, chạy lại an toàn.
-- A. Nhập tiến độ từ Excel (Quét tiến độ › Import tiến độ): CHỈ ĐỌC — prog_imp_check / prog_tpl khớp LSX + Mục (+ Mã CT) ở công
--    đoạn đang chọn, kiểm từng dòng. Dòng hợp lệ được đưa vào DANH SÁCH QUÉT; ghi vẫn qua "Lưu tất cả" = save_scans(p_client_id)
--    (đường ghi sẵn có: chống ghi trùng, chặn vượt SL/ĐH, quyền "Báo tiến độ", chặn Quản lý / QC — không thêm đường ghi mới).
-- B. Lệnh & In QR: items.imp_by / imp_name / imp_at = người / thời điểm import (trigger khi thêm dòng; không đổi được khi sửa).
--    Chỉ NGƯỜI IMPORT hoặc QUẢN TRỊ được sửa / xóa / cập nhật dòng: RLS items (update / delete), import_items (cập nhật dòng trùng),
--    items_delete (bỏ qua dòng của người khác, báo 'locked'). Dòng cũ không rõ người import: chỉ quản trị.
--    data_page / data_ids: lọc cột "Người import" (p_f.f_imp), sắp 'imp_desc' / 'imp_asc'; dòng kết quả có imp_name, imp_at, own.
--    ord_col_opts(p_col = 'imp'). Quyền "Nhập lệnh sản xuất (Excel)" của Quản lý đã có hiệu lực qua rr_ctx_key / rr_perm (0012).
-- C. BBGH: esign_bbgh_recent — danh sách BBGH tạo trong N giờ (mặc định 48) / cũ hơn theo trang, tìm số BBGH / LSX / người tạo,
--    n_req = số hồ sơ trình ký (khác Đã hủy). Ghi nhận BBGH vẫn là make_bbgh / make_bbgh_scan (bản chụp doc + người / thời gian).
-- D. QC · Lô chờ kiểm: lô = các dòng tiến độ dương ghi CÙNG một lần lưu (người + thời điểm giao dịch + công đoạn). Bảng qc_lot
--    ghi "Xác nhận đạt" (KHÔNG đổi số lượng, KHÔNG chặn chuyển giao). qc_lots / qc_lot_get / qc_lot_ok; chuông + badge QC = số lô chờ.
-- =====================================================================

do $$ begin
  if to_regclass('public.qc_ticket') is null or to_regprocedure('public.rr_perm(text)') is null then
    raise exception 'Chưa chạy bản vá Kiểm soát chất lượng (0012). Chạy SG_migrate_v19.sql đầy đủ.';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- A. Nhập tiến độ từ Excel (chỉ đọc)
-- ---------------------------------------------------------------------------------------------------------------------
-- p_rows = [{r (số dòng Excel), lsx, item_no, part_code?, qty}] ≤ 2.000. Trả {rows:[{r, ok, err?, item?, step?, prev?, next?, qty}]}
create or replace function public.prog_imp_check(p_stage text, p_rows jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; sc text[]; v_st text := public.v8_trim(p_stage); res jsonb := '[]'::jsonb; e jsonb; o int := 0;
        rn int; l text; ino text; pc text; qt text; q numeric; m text; it public.items; nm text; cnt int; st record; seen jsonb := '{}'::jsonb; ky text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' then raise exception 'Dữ liệu không hợp lệ (cần danh sách dòng)'; end if;
  if jsonb_array_length(p_rows) > 2000 then raise exception 'Mỗi lần nhập tối đa 2.000 dòng (đang gửi % dòng), hãy chia nhỏ file', jsonb_array_length(p_rows); end if;
  adm := public.is_admin();
  sc := coalesce(public.my_stages(), '{}');
  if v_st = '' or not exists (select 1 from public.stages where name = v_st) then raise exception 'Chưa chọn công đoạn hợp lệ'; end if;
  if not adm and not (v_st = any(sc)) then raise exception 'Bạn không thuộc công đoạn % (ngoài phạm vi được giao)', v_st; end if;
  for e in select x from jsonb_array_elements(p_rows) x loop
    o := o + 1; m := null; it := null; st := null;
    rn := case when e ->> 'r' ~ '^\d{1,7}$' then (e ->> 'r')::int else o end;
    l := public.v8_trim(e ->> 'lsx'); ino := public.v8_trim(e ->> 'item_no'); pc := public.v8_trim(e ->> 'part_code');
    qt := public.v8_trim(e ->> 'qty'); q := null;
    if l = '' then m := 'thiếu LSX';
    elsif ino = '' then m := 'thiếu Mục';
    elsif qt !~ '^\d{1,9}([.,]\d{1,3})?$' then m := 'SL báo phải là số lớn hơn 0 (tối đa 3 chữ số thập phân)';
    else
      q := replace(qt, ',', '.')::numeric;
      if q <= 0 then m := 'SL báo phải là số lớn hơn 0'; end if;
    end if;
    if m is null then
      select count(*) into cnt from public.items i
       where i.lsx = l and i.item_no = ino and (pc = '' or lower(i.part_code) = lower(pc));
      if cnt = 0 then m := format('không tìm thấy chi tiết LSX %s · Mục %s%s', l, ino, case when pc <> '' then ' · Mã CT ' || pc else '' end);
      elsif cnt > 1 then m := format('LSX %s · Mục %s khớp %s chi tiết (khác PO / Mã CT) — ghi thêm cột Mã CT để phân biệt', l, ino, cnt);
      else
        select i.* into it from public.items i
         where i.lsx = l and i.item_no = ino and (pc = '' or lower(i.part_code) = lower(pc));
        nm := coalesce(nullif(it.part_code, ''), nullif(it.part_name, ''), 'Mục ' || it.item_no);
        if not exists (select 1 from public.v8_steps(it.steps) x where x.stage = v_st) then
          m := format('chi tiết %s không đi qua công đoạn %s', nm, v_st);
        else
          select y.visit, y.k, y.cum into st
            from (select x.visit, x.k, coalesce((select z.qty from public.item_stage_summary z
                                                  where z.item_id = it.id and z.stage = x.stage and z.visit = x.visit), 0) as cum
                    from public.v8_steps(it.steps) x where x.stage = v_st) y
           where y.cum < it.qty_required order by y.k limit 1;
          if st.visit is null then m := format('%s đã đủ số lượng ở công đoạn %s', nm, v_st);
          elsif q > it.qty_required - st.cum then
            m := format('vượt số còn lại: báo %s, còn %s (SL/ĐH %s, đã làm %s)', public.qc_n(q), public.qc_n(it.qty_required - st.cum),
                        public.qc_n(it.qty_required), public.qc_n(st.cum));
          else
            ky := it.id::text || '|' || st.visit;
            if seen ? ky then m := format('trùng dòng %s (cùng chi tiết) — gộp số lượng vào một dòng', seen ->> ky);
            else seen := seen || jsonb_build_object(ky, rn); end if;
          end if;
        end if;
      end if;
    end if;
    if m is not null then
      res := res || jsonb_build_array(jsonb_build_object('r', rn, 'ok', false, 'err', m, 'qty', q, 'lsx', l, 'item_no', ino, 'part_code', pc)
             || case when it.id is not null then jsonb_build_object('item', public.v81_ct1(it) || jsonb_build_object('order_name', it.order_name, 'tech_note', it.tech_note)) else '{}'::jsonb end);
    else
      res := res || jsonb_build_array(jsonb_build_object('r', rn, 'ok', true, 'qty', q,
        'item', public.v81_ct1(it) || jsonb_build_object('order_name', it.order_name, 'tech_note', it.tech_note),
        'step', jsonb_build_object('visit', st.visit, 'k', st.k, 'cum', st.cum, 'remaining', it.qty_required - st.cum),
        'prev', (select jsonb_build_object('stage', x.stage, 'visit', x.visit,
                   'cum', coalesce((select z.qty from public.item_stage_summary z where z.item_id = it.id and z.stage = x.stage and z.visit = x.visit), 0))
                   from public.v8_steps(it.steps) x where x.k = st.k - 1),
        'next', (select jsonb_build_object('stage', x.stage, 'visit', x.visit) from public.v8_steps(it.steps) x where x.k = st.k + 1)));
    end if;
  end loop;
  return jsonb_build_object('stage', v_st, 'rows', res);
end $$;

-- File mẫu: chi tiết còn thiếu ở công đoạn (LSX lọc; trống = mọi LSX trong phạm vi), ≤ 5.000 dòng
create or replace function public.prog_tpl(p_stage text, p_lsx text[] default null, p_limit int default 5000) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare adm boolean; sc text[]; v_st text := public.v8_trim(p_stage); lim int := least(greatest(coalesce(p_limit, 5000), 1), 5000); res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  adm := public.is_admin();
  sc := coalesce(public.my_stages(), '{}');
  if v_st = '' or not exists (select 1 from public.stages where name = v_st) then raise exception 'Chưa chọn công đoạn hợp lệ'; end if;
  if not adm and not (v_st = any(sc)) then raise exception 'Bạn không thuộc công đoạn % (ngoài phạm vi được giao)', v_st; end if;
  if p_lsx is null or cardinality(p_lsx) = 0 then
    return jsonb_build_object('rows', '[]'::jsonb, 'more', false, 'need_lsx', true);
  end if;
  if cardinality(p_lsx) > 50 then raise exception 'Mỗi lần tối đa 50 LSX — lọc bớt LSX'; end if;
  with c as (
    select i.lsx, i.po, i.item_no, i.part_code, i.part_name, i.qty_required as qty, x.visit,
           i.qty_required - coalesce(z.qty, 0) as rem
      from public.items i
      cross join lateral public.v8_steps(i.steps) x
      left join public.item_stage_summary z on z.item_id = i.id and z.stage = x.stage and z.visit = x.visit
     where i.lsx = any(array(select public.v8_trim(t) from unnest(p_lsx) t)) and x.stage = v_st
       and i.qty_required - coalesce(z.qty, 0) > 0
  ), f as (   -- chỉ lần đầu chưa xong (giống resolve_scan)
    select distinct on (lsx, po, item_no, part_code) * from c order by lsx, po, item_no, part_code, visit
  )
  select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('lsx', lsx, 'po', po, 'item_no', item_no, 'part_code', part_code,
           'part_name', part_name, 'qty', qty, 'rem', rem, 'visit', visit) order by public.v81_nat(lsx), public.v81_nat(item_no)) filter (where rn <= lim), '[]'::jsonb),
           'more', count(*) > lim)
    into res from (select f.*, row_number() over (order by public.v81_nat(lsx), public.v81_nat(item_no)) as rn from f) z;
  return res;
end $$;
revoke all on function public.prog_imp_check(text, jsonb), public.prog_tpl(text, text[], int) from public, anon;
grant execute on function public.prog_imp_check(text, jsonb), public.prog_tpl(text, text[], int) to authenticated;

-- ---------------------------------------------------------------------------------------------------------------------
-- B. Người import + quyền sửa / xóa theo người import
-- ---------------------------------------------------------------------------------------------------------------------
alter table public.items add column if not exists imp_by uuid;
alter table public.items add column if not exists imp_name text;
alter table public.items add column if not exists imp_at timestamptz;
create index if not exists items_impk_idx on public.items ((coalesce(imp_at, '-infinity'::timestamptz)), id);
create index if not exists items_impn_idx on public.items ((coalesce(imp_name, '')));

create or replace function public.items_imp_stamp() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then return new; end if;                    -- SQL Editor / service: giữ giá trị gửi lên
  if tg_op = 'INSERT' then
    new.imp_by := auth.uid(); new.imp_at := now();
    new.imp_name := (select coalesce(nullif(p.full_name, ''), split_part(p.email, '@', 1)) from public.profiles p where p.id = auth.uid());
  else
    new.imp_by := old.imp_by; new.imp_at := old.imp_at; new.imp_name := old.imp_name;
  end if;
  return new;
end $$;
revoke all on function public.items_imp_stamp() from public, anon, authenticated;
drop trigger if exists trg_items_imp on public.items;
create trigger trg_items_imp before insert or update on public.items for each row execute function public.items_imp_stamp();

-- được sửa / xóa dòng: quản trị, hoặc chính người import
create or replace function public.item_own(p_imp uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or (p_imp is not null and p_imp = auth.uid())
$$;
revoke all on function public.item_own(uuid) from public, anon;
grant execute on function public.item_own(uuid) to authenticated;

drop policy if exists "perm import items update" on public.items;
create policy "perm import items update" on public.items for update to authenticated
  using (public.has_perm('import') and imp_by = (select auth.uid())) with check (public.has_perm('import'));
drop policy if exists "perm delete items" on public.items;
create policy "perm delete items" on public.items for delete to authenticated
  using (public.has_perm('delete') and imp_by = (select auth.uid()));

-- import_items / items_delete: sửa đúng đoạn trong định nghĩa hiện hành (như 0012)
do $$ declare d text; d2 text; pair text[];
begin
  foreach pair slice 1 in array array[
    ['public.import_items(jsonb, text)', 'k_lsx text; k_ino text; qv numeric; spv numeric;', 'k_lsx text; k_ino text; qv numeric; spv numeric; lk jsonb := ''[]''::jsonb;'],
    ['public.import_items(jsonb, text)', '  -- 2. Dòng hợp lệ (trùng khóa trong lô',
'  -- V19: dòng đã có do người khác import (hoặc không rõ người import) — chỉ người import / quản trị được cập nhật
  if not public.is_admin() and p_mode <> ''skip'' then
    select coalesce(jsonb_agg(jsonb_build_object(''row'', z.rn, ''lsx'', z.lsx, ''po'', z.po, ''item_no'', z.item_no, ''part_code'', z.part_code,
             ''by'', coalesce(i.imp_name, '''')) order by z.rn), ''[]''::jsonb) into lk
      from (select distinct on (y.lsx, y.po, y.item_no, y.part_code) y.*
              from (select x.o::int as o, case when x.e ->> ''__row'' ~ ''^\d{1,9}$'' then (x.e ->> ''__row'')::int else x.o::int end as rn,
                           public.v8_trim(x.e ->> ''lsx'') as lsx, public.v8_trim(x.e ->> ''po'') as po,
                           public.v8_trim(x.e ->> ''item_no'') as item_no, public.v8_trim(x.e ->> ''part_code'') as part_code
                      from jsonb_array_elements(p_rows) with ordinality x(e, o)) y
             order by y.lsx, y.po, y.item_no, y.part_code, y.o desc) z
      join public.items i on i.lsx = z.lsx and i.po = z.po and i.item_no = z.item_no and i.part_code = z.part_code
     where i.imp_by is distinct from auth.uid();
    if p_mode = ''update'' and jsonb_array_length(lk) > 0 then
      raise exception ''Dòng %: chi tiết LSX % · Mục % đã có %— chỉ người import hoặc quản trị viên được cập nhật. Chọn “Chỉ thêm mới” hoặc nhờ người đó / quản trị viên.'',
        lk -> 0 ->> ''row'', lk -> 0 ->> ''lsx'', lk -> 0 ->> ''item_no'',
        case when coalesce(lk -> 0 ->> ''by'', '''') = '''' then ''(không rõ người import) '' else ''do “'' || (lk -> 0 ->> ''by'') || ''” import '' end;
    end if;
  end if;

  -- 2. Dòng hợp lệ (trùng khóa trong lô'],
    ['public.import_items(jsonb, text)', '''errors'', errs)', '''errors'', errs) || case when jsonb_array_length(lk) > 0 then jsonb_build_object(''locked'', lk) else ''{}''::jsonb end'],
    ['public.items_delete(uuid[], boolean)', 'declare n int; np int; ld text[]; l text; arch int := 0;', 'declare n int; np int; ld text[]; l text; arch int := 0; nl int := 0;'],
    ['public.items_delete(uuid[], boolean)', '  select count(*) into n from public.items where id = any(p_ids);',
'  if not public.is_admin() then        -- V19: chỉ dòng do chính mình import
    select count(*) into nl from public.items where id = any(p_ids) and imp_by is distinct from auth.uid();
    p_ids := array(select id from public.items where id = any(p_ids) and imp_by = auth.uid());
  end if;
  select count(*) into n from public.items where id = any(p_ids);'],
    ['public.items_delete(uuid[], boolean)', '''archived'', arch);', '''archived'', arch) || case when nl > 0 then jsonb_build_object(''locked'', nl) else ''{}''::jsonb end;']
  ] loop
    d := pg_get_functiondef(to_regprocedure(pair[1]));
    if strpos(d, pair[3]) > 0 then continue; end if;
    if strpos(d, pair[2]) = 0 then raise exception 'Không tìm thấy đoạn cần sửa trong % (%)', pair[1], left(pair[2], 60); end if;
    d2 := replace(d, pair[2], pair[3]);
    execute d2;
  end loop;
end $$;

-- Dòng Lệnh & In QR: thêm người / thời điểm import và cờ own (được sửa / xóa)
create or replace function public.v19_imp(i public.items) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('imp_name', i.imp_name, 'imp_at', i.imp_at, 'own', public.is_admin() or (i.imp_by is not null and i.imp_by = auth.uid()))
$$;
revoke all on function public.v19_imp(public.items) from public, anon, authenticated;

create or replace function public.v81_data_rows(p_ids uuid[], p_adm boolean, p_sc text[], td date) returns jsonb
language sql stable security definer set search_path = public, pg_temp set jit = off as $$
  select coalesce(jsonb_agg(public.v81_ct(i) || public.v19_imp(i) || jsonb_build_object('steps', public.v81_steps(i, null, td),
           'rem', public.v81_rem(x, case when p_adm then null else p_sc end),
           'lbl_qty', coalesce(nullif(public.v81_rem(x, case when p_adm then null else p_sc end), 0), i.qty_required))
           order by x.dkey, x.item_id), '[]'::jsonb)
    from public.item_sum x join public.items i on i.id = x.item_id
   where x.item_id = any(p_ids)
$$;
create or replace function public.v81_data_rows_o(p_ids uuid[], p_adm boolean, p_sc text[], td date) returns jsonb
language sql stable security definer set search_path = public, pg_temp set jit = off as $$
  select coalesce(jsonb_agg(public.v81_ct(i) || public.v19_imp(i) || jsonb_build_object('steps', public.v81_steps(i, null, td),
           'rem', public.v81_rem(x, case when p_adm then null else p_sc end),
           'lbl_qty', coalesce(nullif(public.v81_rem(x, case when p_adm then null else p_sc end), 0), i.qty_required))
           order by o.o), '[]'::jsonb)
    from unnest(p_ids) with ordinality o(id, o)
    join public.item_sum x on x.item_id = o.id
    join public.items i on i.id = o.id
$$;
revoke all on function public.v81_data_rows(uuid[], boolean, text[], date), public.v81_data_rows_o(uuid[], boolean, text[], date) from public, anon, authenticated;

-- sort: thêm imp_desc / imp_asc
create or replace function public.v81_data_x(p_f jsonb, out fl text[], out terms text[], out srt text)
language plpgsql immutable as $$
begin
  if p_f is null or jsonb_typeof(p_f) <> 'object' then return; end if;
  srt := nullif(p_f ->> 'sort', '');
  if srt is not null and srt not in ('item_asc', 'item_desc', 'imp_asc', 'imp_desc') then
    raise exception 'Tham số không hợp lệ: sort = % (chỉ nhận item_asc, item_desc, imp_asc, imp_desc)', srt;
  end if;
  if jsonb_typeof(p_f -> 'qf') = 'array' then
    fl := array(select distinct x from jsonb_array_elements_text(p_f -> 'qf') x);
    if exists (select 1 from unnest(fl) x where x not in ('lsx', 'name', 'item')) then
      raise exception 'Tham số không hợp lệ: qf (chỉ nhận lsx, name, item)';
    end if;
    if cardinality(fl) = 0 then fl := array['lsx', 'name', 'item']; end if;
  end if;
  terms := array(select public.v8_norm(public.v8_trim(t)) from regexp_split_to_table(coalesce(p_f ->> 'q', ''), '[,;\n]+') t
                  where public.v8_trim(t) <> '');
end $$;

-- bộ lọc cột "Người import" (p_f.f_imp, "" = không rõ)
create or replace function public.v19_fimp(p_f jsonb) returns text[]
language plpgsql immutable as $$
declare r text[];
begin
  if p_f is null or jsonb_typeof(p_f) <> 'object' or jsonb_typeof(p_f -> 'f_imp') is distinct from 'array' then
    if p_f is not null and jsonb_typeof(p_f) = 'object' and p_f ? 'f_imp' and jsonb_typeof(p_f -> 'f_imp') <> 'null' then
      raise exception 'Tham số không hợp lệ: f_imp (cần mảng giá trị)';
    end if;
    return null;
  end if;
  r := array(select public.v8_trim(x) from jsonb_array_elements_text(p_f -> 'f_imp') x);
  if cardinality(r) > 500 then raise exception 'Tham số không hợp lệ: mỗi bộ lọc cột tối đa 500 giá trị'; end if;
  return r;
end $$;
create or replace function public.v19_impf(p_id uuid, f text[]) returns boolean
language sql stable parallel safe as $$
  select f is null or exists (select 1 from public.items i where i.id = p_id and coalesce(public.v8_trim(i.imp_name), '') = any(f))
$$;
revoke all on function public.v19_fimp(jsonb), public.v19_impf(uuid, text[]) from public, anon;
grant execute on function public.v19_fimp(jsonb), public.v19_impf(uuid, text[]) to authenticated;

create or replace function public.data_page(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 100)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare c record; e record; g record; fi text[]; td date := public.v8_today(); lim int; cur jsonb; ck text; cid uuid; ct timestamptz;
        cand text[]; ids uuid[]; ks text[]; nxt text; tot jsonb; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into c from public.v81_data_ctx(p_f);
  select * into e from public.v81_data_x(p_f);
  select * into g from public.v81_data_f(p_f);
  fi := public.v19_fimp(p_f);
  lim := least(greatest(coalesce(p_limit, 100), 1), 1000);
  cur := public.v81_cur(p_after);
  begin ck := cur ->> 'k'; cid := (cur ->> 'id')::uuid;
        if e.srt like 'imp%' and ck is not null then ct := ck::timestamptz; end if;
  exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;
  if not c.adm and cardinality(c.sc) = 0 then
    return jsonb_build_object('rows', '[]'::jsonb, 'next', null, 'total', 0,
      'facets', jsonb_build_object('st', jsonb_build_object('todo', 0, 'doing', 0, 'late', 0, 'done', 0), 'dl', jsonb_build_object('dl', 0, 'wip', 0, 'nw', 0)));
  end if;
  if c.dl is not null then
    select array_agg(d.lsx) into cand from public.v81_lsx_dl(c.adm, c.sc, null) d where d.dlv = c.dl;
    cand := coalesce(cand, '{}');
  end if;

  if e.srt = 'imp_desc' then             -- V19: sắp theo thời điểm import (duyệt chỉ mục items_impk_idx)
    select array_agg(z.id order by z.o), array_agg(z.k order by z.o) into ids, ks
      from (select y.id, y.k, row_number() over () as o from (
              select i.id, coalesce(i.imp_at, '-infinity'::timestamptz)::text as k
                from public.items i join public.item_sum x on x.item_id = i.id
               where (c.adm or x.stg && c.sc)
                 and public.v81_qmatch(x.srch, c.pats, e.terms, e.fl)
                 and public.v81_colf(x.item_id, x.lsx, g.f_lsx, g.f_po, g.f_on)
                 and (fi is null or coalesce(public.v8_trim(i.imp_name), '') = any(fi))
                 and ((c.sg is null and c.sn is null) or cardinality(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)) > 0)
                 and (c.st is null or c.st = any(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)))
                 and (cand is null or x.lsx in (select unnest(cand)))
                 and (ck is null or (coalesce(i.imp_at, '-infinity'::timestamptz), i.id) < (ct, cid))
               order by coalesce(i.imp_at, '-infinity'::timestamptz) desc, i.id desc
               limit lim + 1) y) z;
  elsif e.srt = 'imp_asc' then
    select array_agg(z.id order by z.o), array_agg(z.k order by z.o) into ids, ks
      from (select y.id, y.k, row_number() over () as o from (
              select i.id, coalesce(i.imp_at, '-infinity'::timestamptz)::text as k
                from public.items i join public.item_sum x on x.item_id = i.id
               where (c.adm or x.stg && c.sc)
                 and public.v81_qmatch(x.srch, c.pats, e.terms, e.fl)
                 and public.v81_colf(x.item_id, x.lsx, g.f_lsx, g.f_po, g.f_on)
                 and (fi is null or coalesce(public.v8_trim(i.imp_name), '') = any(fi))
                 and ((c.sg is null and c.sn is null) or cardinality(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)) > 0)
                 and (c.st is null or c.st = any(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)))
                 and (cand is null or x.lsx in (select unnest(cand)))
                 and (ck is null or (coalesce(i.imp_at, '-infinity'::timestamptz), i.id) > (ct, cid))
               order by coalesce(i.imp_at, '-infinity'::timestamptz), i.id
               limit lim + 1) y) z;
  else
    select array_agg(z.item_id order by z.o), array_agg(z.k order by z.o) into ids, ks
      from (select y.item_id, y.k, row_number() over () as o from (
              select x.item_id, case when e.srt is null then x.dkey else public.v81_ikey(x.rkey) end as k
                from public.item_sum x
               where (c.adm or x.stg && c.sc)
                 and public.v81_qmatch(x.srch, c.pats, e.terms, e.fl)
                 and public.v81_colf(x.item_id, x.lsx, g.f_lsx, g.f_po, g.f_on)
                 and public.v19_impf(x.item_id, fi)
                 and ((c.sg is null and c.sn is null) or cardinality(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)) > 0)
                 and (c.st is null or c.st = any(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)))
                 and (cand is null or x.lsx in (select unnest(cand)))
                 and (ck is null
                      or (e.srt is null and (x.dkey, x.item_id) > (ck collate "C", cid))
                      or (e.srt = 'item_asc' and (public.v81_ikey(x.rkey), x.item_id) > (ck collate "C", cid))
                      or (e.srt = 'item_desc' and (public.v81_ikey(x.rkey), x.item_id) < (ck collate "C", cid)))
               order by case when e.srt is null then x.dkey end, case when e.srt = 'item_asc' then public.v81_ikey(x.rkey) end,
                        case when e.srt = 'item_desc' then public.v81_ikey(x.rkey) end desc,
                        case when e.srt = 'item_desc' then x.item_id end desc, x.item_id
               limit lim + 1) y) z;
  end if;
  n := coalesce(cardinality(ids), 0);
  if n > lim then nxt := jsonb_build_object('k', ks[lim], 'id', ids[lim])::text; ids := ids[1:lim]; end if;

  if ck is null then
    with r as materialized (
      select y.item_id, y.lsx, y.sts from (
        select x.item_id, x.lsx, public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td) as sts from public.item_sum x
         where (c.adm or x.stg && c.sc)
           and public.v81_qmatch(x.srch, c.pats, e.terms, e.fl)
           and public.v81_colf(x.item_id, x.lsx, g.f_lsx, g.f_po, g.f_on)
           and public.v19_impf(x.item_id, fi)) y
       where (c.sg is null and c.sn is null) or cardinality(y.sts) > 0
    ), d as materialized (select * from public.v81_lsx_dl(c.adm, c.sc, (select array_agg(distinct lsx) from r))
    ), rd as materialized (select r.*, d.dlv from r left join d on d.lsx = r.lsx)
    select jsonb_build_object(
      'total', (select count(*) from rd where (c.st is null or c.st = any(sts)) and (c.dl is null or dlv = c.dl)),
      'facets', jsonb_build_object(
        'st', (select jsonb_build_object('todo', count(*) filter (where 'todo' = any(sts)), 'doing', count(*) filter (where 'doing' = any(sts)),
                       'late', count(*) filter (where 'late' = any(sts)), 'done', count(*) filter (where 'done' = any(sts)))
                 from rd where c.dl is null or dlv = c.dl),
        'dl', (select jsonb_build_object('dl', count(*) filter (where dlv = 'dl'), 'wip', count(*) filter (where dlv = 'wip'),
                       'nw', count(*) filter (where dlv = 'nw'))
                 from (select distinct lsx, dlv from rd where c.st is null or c.st = any(sts)) z)))
      into tot;
  end if;
  return jsonb_build_object('rows', case when ids is null then '[]'::jsonb else public.v81_data_rows_o(ids, c.adm, c.sc, td) end, 'next', nxt)
         || coalesce(tot, '{}'::jsonb);
end $$;

create or replace function public.data_ids(p_f jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare c record; e record; g record; fi text[]; td date := public.v8_today(); cand text[]; ids uuid[];
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into c from public.v81_data_ctx(p_f);
  select * into e from public.v81_data_x(p_f);
  select * into g from public.v81_data_f(p_f);
  fi := public.v19_fimp(p_f);
  if not c.adm and cardinality(c.sc) = 0 then return jsonb_build_object('ids', '[]'::jsonb, 'n', 0, 'capped', false); end if;
  if c.dl is not null then
    select array_agg(d.lsx) into cand from public.v81_lsx_dl(c.adm, c.sc, null) d where d.dlv = c.dl;
    cand := coalesce(cand, '{}');
  end if;
  select array_agg(z.item_id order by z.o) into ids
    from (select y.item_id, row_number() over () as o from (
            select x.item_id from public.item_sum x
             where (c.adm or x.stg && c.sc)
               and public.v81_qmatch(x.srch, c.pats, e.terms, e.fl)
               and public.v81_colf(x.item_id, x.lsx, g.f_lsx, g.f_po, g.f_on)
               and public.v19_impf(x.item_id, fi)
               and ((c.sg is null and c.sn is null) or cardinality(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)) > 0)
               and (c.st is null or c.st = any(public.v81_dstp(x.stg, x.sk, x.stc, x.req, x.pn, x.pu, x.any_done, x.due_open, x.doing_max, x.todo_max, c.sc, c.sg, c.sn, td)))
               and (cand is null or x.lsx in (select unnest(cand)))
             order by case when e.srt is null then x.dkey end, case when e.srt = 'item_asc' then public.v81_ikey(x.rkey) end,
                      case when e.srt = 'item_desc' then public.v81_ikey(x.rkey) end desc,
                      case when e.srt = 'item_desc' then x.item_id end desc, x.item_id
             limit 5001) y) z;
  return jsonb_build_object('ids', to_jsonb(coalesce(ids[1:5000], '{}')), 'n', least(coalesce(cardinality(ids), 0), 5000),
                            'capped', coalesce(cardinality(ids), 0) > 5000);
end $$;

create or replace function public.ord_col_opts(p_col text, p_q text default null, p_limit int default 200)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare c record; qn text; lim int := least(greatest(coalesce(p_limit, 200), 1), 1000); res jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_col not in ('lsx', 'po', 'on', 'imp') then raise exception 'Tham số không hợp lệ: p_col (chỉ nhận lsx, po, on, imp)'; end if;
  select * into c from public.v81_data_ctx('{}'::jsonb);
  if not c.adm and cardinality(c.sc) = 0 then return jsonb_build_object('rows', '[]'::jsonb, 'more', false); end if;
  qn := nullif(public.v8_norm(public.v8_trim(p_q)), '');
  with v as (
    select coalesce(public.v8_trim(case p_col when 'lsx' then x.lsx when 'po' then i.po when 'imp' then i.imp_name else i.order_name end), '') as val, count(*) as n
      from public.item_sum x join public.items i on i.id = x.item_id
     where (c.adm or x.stg && c.sc)
     group by 1
  ), f as (
    select val, n from v where qn is null or strpos(public.v8_norm(val), qn) > 0
  ), t as (select val, n, public.v81_nat(val) as k from f order by k limit lim + 1)
  select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('v', val, 'n', n) order by k) filter (where rn <= lim), '[]'::jsonb), 'more', count(*) > lim)
    into res from (select t.*, row_number() over (order by k) rn from t) z;
  return res;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- C. BBGH tạo gần đây (E-Sign bước 1)
-- ---------------------------------------------------------------------------------------------------------------------
create index if not exists bbgh_log_created_idx on public.bbgh_log (created_at desc, id desc);
-- p_hours: chỉ BBGH tạo trong p_hours giờ qua (null = mọi thời điểm, phân trang theo p_before = id cuối trang trước)
create or replace function public.esign_bbgh_recent(p_q text default null, p_hours int default 48, p_before bigint default null, p_limit int default 30)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare q text := public.v8_norm(public.v8_trim(p_q)); lim int := least(greatest(coalesce(p_limit, 30), 1), 100); res jsonb; nxt bigint;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.esign_can_create() then raise exception 'Bạn chưa được cấp quyền tạo hồ sơ trình ký (tab Ký E-Sign)'; end if;
  with b as (
    select b.*, public.esign_name(b.created_by) as by_name,
           array(select distinct e ->> 'lsx' from jsonb_array_elements(case when jsonb_typeof(b.rows) = 'array' then b.rows else '[]'::jsonb end) e
                  where coalesce(e ->> 'lsx', '') <> '' order by 1) as lsxs
      from public.bbgh_log b
     where (p_hours is null or b.created_at > now() - make_interval(hours => greatest(p_hours, 1)))
       and (p_before is null or b.id < p_before)
  ), f as (
    select * from b
     where q = '' or strpos(public.v8_norm(concat_ws(' ', b.no, b.rcv_name, b.by_name, array_to_string(b.lsxs, ' '))), q) > 0
     order by b.id desc limit lim + 1
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'no', f.no, 'bb_date', f.bb_date, 'rcv_name', f.rcv_name, 'n', f.n, 'total', f.total,
           'created_at', f.created_at, 'by_name', f.by_name, 'lsx', to_jsonb(f.lsxs[1:6]),
           'n_req', (select count(*) from public.esign_req r where r.bbgh_id = f.id and r.status <> 'da_huy')) order by f.id desc)
           filter (where rn <= lim), '[]'::jsonb),
         case when count(*) > lim then min(f.id) filter (where rn <= lim) end
    into res, nxt
    from (select f.*, row_number() over (order by f.id desc) rn from f) f;
  return jsonb_build_object('items', res, 'next', nxt);
end $$;
revoke all on function public.esign_bbgh_recent(text, int, bigint, int) from public, anon;
grant execute on function public.esign_bbgh_recent(text, int, bigint, int) to authenticated;

-- ---------------------------------------------------------------------------------------------------------------------
-- D. QC · Lô chờ kiểm
-- ---------------------------------------------------------------------------------------------------------------------
create table if not exists public.qc_lot (
  stage   text not null,
  uid     uuid not null,
  at      timestamptz not null,
  ok_by   uuid default auth.uid(),
  ok_name text,
  ok_at   timestamptz not null default now(),
  note    text check (note is null or length(note) <= 500),
  primary key (stage, uid, at)
);
comment on table public.qc_lot is 'V19: lô báo tiến độ (người + thời điểm lưu + công đoạn) đã được QC xác nhận đạt. Không đổi số lượng.';
create index if not exists qc_lot_ok_idx on public.qc_lot (ok_at desc);
alter table public.qc_lot enable row level security;
revoke all on public.qc_lot from public, anon, authenticated;
create index if not exists progress_lot_idx on public.progress (created_at desc, stage, user_id) where qty > 0;

-- công đoạn được XEM lô: quản trị / Quản lý = mọi công đoạn; còn lại = phạm vi
create or replace function public.qc_lot_sc() returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select case when public.is_admin() or public.is_manager() then (select coalesce(array_agg(name), '{}') from public.stages)
              else coalesce(public.my_stages(), '{}') end
$$;

-- Các lô trong khoảng [p_from, p_to) ở công đoạn p_sc (bỏ dòng do QC khôi phục: trùng thời điểm + người của qc_log)
do $$ begin
  if to_regtype('public.qc_lot_r') is null then
    create type public.qc_lot_r as (stage text, uid uuid, at timestamptz, n int, qty numeric, items uuid[], ok boolean);
  end if;
end $$;
create or replace function public.qc_lot_rows(p_sc text[], p_from timestamptz, p_to timestamptz)
returns setof public.qc_lot_r
language sql stable security definer set search_path = public, pg_temp set jit = off as $$
  select p.stage, p.user_id, p.created_at, count(*)::int, sum(p.qty), array_agg(p.item_id order by p.id),
         exists (select 1 from public.qc_lot l where l.stage = p.stage and l.uid = p.user_id and l.at = p.created_at)
    from public.progress p
   where p.qty > 0 and p.created_at >= p_from and p.created_at < p_to and p.stage = any(p_sc) and p.user_id is not null
     and not exists (select 1 from public.qc_log g where g.at = p.created_at and g.by = p.user_id)
   group by p.stage, p.user_id, p.created_at
$$;

create or replace function public.qc_lot_json(r public.qc_lot_r) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('stage', r.stage, 'uid', r.uid, 'at', r.at, 'n', r.n, 'qty', r.qty, 'ok', r.ok,
    'by_name', (select coalesce(nullif(p.full_name, ''), split_part(p.email, '@', 1)) from public.profiles p where p.id = r.uid),
    'lsx', to_jsonb(array(select distinct i.lsx from public.items i where i.id = any(r.items) order by 1 limit 4)),
    'n_lsx', (select count(distinct i.lsx) from public.items i where i.id = any(r.items)),
    'ok_at', l.ok_at, 'ok_name', l.ok_name,
    'n_tk', (select count(*) from public.qc_ticket t where t.item_id = any(r.items) and t.stage = r.stage and t.created_at >= r.at and t.status <> 'deleted'),
    'can_ok', public.qc_can_edit(r.stage))
  from (select 1) d left join public.qc_lot l on l.stage = r.stage and l.uid = r.uid and l.at = r.at
$$;

-- p_f = {q, stage, st:'wait'|'ok'|'all' (mặc định wait), from, to (YYYY-MM-DD, mặc định 14 ngày), sort:'new'|'old'}
create or replace function public.qc_lots(p_f jsonb default '{}'::jsonb, p_after text default null, p_limit int default 50)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare sc text[]; f jsonb := coalesce(p_f, '{}'::jsonb); st text; v_q text; fr timestamptz; tt timestamptz; srt text; lim int;
        cur jsonb; c_at timestamptz; c_s text; c_u uuid; res jsonb; nxt text; tot jsonb; n int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  sc := public.qc_lot_sc();
  if nullif(f ->> 'stage', '') is not null then sc := array(select s from unnest(sc) s where s = f ->> 'stage'); end if;
  st := coalesce(nullif(f ->> 'st', ''), 'wait');
  if st not in ('wait', 'ok', 'all') then raise exception 'Tham số không hợp lệ: st (wait, ok, all)'; end if;
  srt := coalesce(nullif(f ->> 'sort', ''), 'new');
  if srt not in ('new', 'old') then raise exception 'Tham số không hợp lệ: sort (new, old)'; end if;
  begin
    tt := coalesce((nullif(f ->> 'to', '')::date + 1)::timestamp at time zone 'Asia/Ho_Chi_Minh', now() + interval '1 minute');
    fr := coalesce(nullif(f ->> 'from', '')::date::timestamp at time zone 'Asia/Ho_Chi_Minh', (public.v8_today() - 13)::timestamp at time zone 'Asia/Ho_Chi_Minh');
  exception when others then raise exception 'Tham số không hợp lệ: from / to (YYYY-MM-DD)'; end;
  if tt - fr > interval '93 days' then raise exception 'Khoảng thời gian tối đa 93 ngày — thu hẹp Từ ngày / Đến ngày'; end if;
  v_q := nullif(public.v8_norm(public.v8_trim(f ->> 'q')), '');
  lim := least(greatest(coalesce(p_limit, 50), 1), 200);
  if p_after is not null then
    begin cur := p_after::jsonb; c_at := (cur ->> 'at')::timestamptz; c_s := cur ->> 's'; c_u := (cur ->> 'u')::uuid;
    exception when others then raise exception 'Tham số không hợp lệ: p_after (dùng đúng chuỗi "next" của trang trước)'; end;
  end if;
  if cardinality(sc) = 0 then
    return jsonb_build_object('rows', '[]'::jsonb, 'next', null, 'totals', jsonb_build_object('wait', 0, 'ok', 0));
  end if;

  with l as materialized (
    select r.* from public.qc_lot_rows(sc, fr, tt) r
     where v_q is null or exists (select 1 from public.item_sum x where x.item_id = any(r.items) and strpos(x.srch, v_q) > 0)
                     or exists (select 1 from public.profiles p where p.id = r.uid
                                 and strpos(public.v8_norm(coalesce(p.full_name, '') || ' ' || coalesce(p.email, '')), v_q) > 0)
  ), y as (
    select x.* from l x
     where (st = 'all' or (st = 'ok') = x.ok)
       and (c_at is null
            or (srt = 'new' and (x.at < c_at or (x.at = c_at and (x.stage, x.uid) > (c_s, c_u))))
            or (srt = 'old' and (x.at > c_at or (x.at = c_at and (x.stage, x.uid) > (c_s, c_u)))))
     order by case when srt = 'new' then x.at end desc, case when srt = 'old' then x.at end, x.stage, x.uid
     limit lim + 1
  ), z as (select y.*, row_number() over (order by case when srt = 'new' then y.at end desc, case when srt = 'old' then y.at end, y.stage, y.uid) rn from y)
  select coalesce((select jsonb_agg(public.qc_lot_json((z.stage, z.uid, z.at, z.n, z.qty, z.items, z.ok)::public.qc_lot_r) order by z.rn)
                     from z where z.rn <= lim), '[]'::jsonb),
         (select count(*) from z),
         case when p_after is null then (select jsonb_build_object('wait', count(*) filter (where not ok), 'ok', count(*) filter (where ok)) from l) end
    into res, n, tot;
  if n > lim then
    nxt := jsonb_build_object('at', res -> (lim - 1) ->> 'at', 's', res -> (lim - 1) ->> 'stage', 'u', res -> (lim - 1) ->> 'uid')::text;
  end if;
  return jsonb_build_object('rows', res, 'next', nxt) || case when tot is null then '{}'::jsonb else jsonb_build_object('totals', tot) end;
end $$;

-- Một lô: dòng tiến độ + nhật ký (báo / QC xác nhận / phiếu lỗi liên quan). p = {stage, uid, at}
create or replace function public.qc_lot_get(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare s text; u uuid; a timestamptz; r public.qc_lot_r; l public.qc_lot; nm text;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  begin s := p ->> 'stage'; u := (p ->> 'uid')::uuid; a := (p ->> 'at')::timestamptz;
  exception when others then raise exception 'Tham số không hợp lệ: lô'; end;
  if s is null or not (s = any(public.qc_lot_sc())) then raise exception 'Bạn không có quyền xem lô ở công đoạn %', coalesce(s, '?'); end if;
  select * into r from public.qc_lot_rows(array[s], a, a + interval '1 microsecond') x where x.uid = u;
  if r.stage is null then raise exception 'Không tìm thấy lô (các dòng tiến độ có thể đã được hoàn tác)'; end if;
  select * into l from public.qc_lot where stage = s and uid = u and at = a;
  nm := (select coalesce(nullif(full_name, ''), split_part(email, '@', 1)) from public.profiles where id = u);
  return public.qc_lot_json(r) || jsonb_build_object(
    'rows', (select coalesce(jsonb_agg(public.v81_ct1(i) || jsonb_build_object('pid', pg.id, 'visit', pg.visit, 'rq', pg.qty, 'item_id', i.id) order by pg.id), '[]'::jsonb)
               from public.progress pg join public.items i on i.id = pg.item_id
              where pg.stage = s and pg.user_id = u and pg.created_at = a and pg.qty > 0),
    'log', (select coalesce(jsonb_agg(x order by x ->> 'at'), '[]'::jsonb) from (
              select jsonb_build_object('at', a, 'by', nm, 'action', 'bao', 'note', format('Báo tiến độ %s dòng · %s sản phẩm ở %s', r.n, public.qc_n(r.qty), s)) as x
              union all
              select jsonb_build_object('at', l.ok_at, 'by', l.ok_name, 'action', 'ok', 'note', coalesce(nullif(l.note, ''), 'QC xác nhận đạt')) where l.stage is not null
              union all
              select jsonb_build_object('at', t.created_at, 'by', t.created_name, 'action', 'ticket', 'ticket_id', t.id,
                       'note', format('Phiếu lỗi #%s · %s · SL %s · %s', t.id, t.dtype, public.qc_n(t.qty), public.qc_st_text(t.status)))
                from public.qc_ticket t where t.item_id = any(r.items) and t.stage = s and t.created_at >= a and t.status <> 'deleted') z));
end $$;

-- Xác nhận đạt nhiều lô: p_lots = [{stage, uid, at}] ≤ 200. Chỉ QC được gán công đoạn / quản trị. Không đổi số lượng.
create or replace function public.qc_lot_ok(p_lots jsonb, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare e jsonb; s text; u uuid; a timestamptz; n int := 0; dup int := 0; nm text; k int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if jsonb_typeof(p_lots) is distinct from 'array' or jsonb_array_length(p_lots) = 0 then raise exception 'Chưa chọn lô nào'; end if;
  if jsonb_array_length(p_lots) > 200 then raise exception 'Mỗi lần xác nhận tối đa 200 lô'; end if;
  if length(coalesce(p_note, '')) > 500 then raise exception 'Ghi chú tối đa 500 ký tự'; end if;
  nm := (select coalesce(nullif(full_name, ''), split_part(email, '@', 1)) from public.profiles where id = auth.uid());
  for e in select x from jsonb_array_elements(p_lots) x loop
    begin s := e ->> 'stage'; u := (e ->> 'uid')::uuid; a := (e ->> 'at')::timestamptz;
    exception when others then raise exception 'Tham số không hợp lệ: lô'; end;
    if s is null or not public.qc_can_edit(s) then
      raise exception 'Bạn chưa được giao kiểm soát chất lượng công đoạn % — chỉ QC được gán công đoạn đó (hoặc quản trị viên) xác nhận lô', coalesce(s, '?');
    end if;
    if not exists (select 1 from public.progress p where p.stage = s and p.user_id = u and p.created_at = a and p.qty > 0) then
      raise exception 'Không tìm thấy lô ở % lúc % (các dòng có thể đã được hoàn tác) — tải lại danh sách', s, to_char(a at time zone 'Asia/Ho_Chi_Minh', 'DD/MM HH24:MI');
    end if;
    insert into public.qc_lot (stage, uid, at, ok_by, ok_name, note) values (s, u, a, auth.uid(), nm, nullif(public.v8_trim(p_note), ''))
    on conflict do nothing;
    get diagnostics k = row_count;
    if k = 1 then n := n + 1; else dup := dup + 1; end if;
  end loop;
  return jsonb_build_object('ok', true, 'n', n, 'dup', dup);
end $$;

-- Số lô chờ kiểm (14 ngày) ở công đoạn p_sc — chuông / badge QC
create or replace function public.qc_lot_wait(p_sc text[], out n int, out at timestamptz)
language sql stable security definer set search_path = public, pg_temp set jit = off as $$
  select count(*)::int, max(r.at) from public.qc_lot_rows(p_sc, (public.v8_today() - 13)::timestamp at time zone 'Asia/Ho_Chi_Minh', now() + interval '1 minute') r
   where not r.ok
$$;

revoke all on function public.qc_lot_sc(), public.qc_lot_rows(text[], timestamptz, timestamptz), public.qc_lot_json(public.qc_lot_r),
                       public.qc_lot_wait(text[]) from public, anon, authenticated;
revoke all on function public.qc_lots(jsonb, text, int), public.qc_lot_get(jsonb), public.qc_lot_ok(jsonb, text) from public, anon;
grant execute on function public.qc_lots(jsonb, text, int), public.qc_lot_get(jsonb), public.qc_lot_ok(jsonb, text) to authenticated;

-- Chuông / badge: QC thấy số lô chờ kiểm (thay số phiếu mở ở badge tab)
do $$ declare d text; d2 text; o text; nw text;
begin
  d := pg_get_functiondef(to_regprocedure('public.notif_summary()'));
  if strpos(d, 'qc_lot_wait') > 0 then return; end if;
  o := $o$    t_qc := n;
    if n > 0 then
      res := res || jsonb_build_object('key', 'qc_open'$o$;
  nw := $n$    t_qc := (select w.n from public.qc_lot_wait(sc) w);
    if t_qc > 0 then
      res := res || jsonb_build_object('key', 'qc_lot', 'cat', 'qc', 'count', t_qc, 'at', (select w.at from public.qc_lot_wait(sc) w), 'link', '#/qc/lo',
        'title', t_qc || ' lô chờ kiểm', 'detail', 'Lô báo tiến độ 14 ngày qua ở công đoạn bạn phụ trách, chưa xác nhận đạt. Không chặn chuyển giao.');
    end if;
    if n > 0 then
      res := res || jsonb_build_object('key', 'qc_open'$n$;
  if strpos(d, o) = 0 then raise exception 'Không tìm thấy đoạn cần sửa trong notif_summary()'; end if;
  d2 := replace(d, o, nw);
  execute d2;
end $$;

notify pgrst, 'reload schema';

-- Kiểm tra sau khi chạy:
--   select version, name from public.app_migrations order by version;          -- có 0013 v19
--   select count(*) filter (where imp_by is null) from public.items;           -- dòng cũ: không rõ người import (chỉ quản trị sửa / xóa)
$m0013$;
begin
  if to_regclass('public.app_migrations') is null then
    raise exception 'Chưa có bảng app_migrations: chạy 0000_baseline.sql (hoặc cả SG_migrate_v14.sql) trước';
  end if;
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
