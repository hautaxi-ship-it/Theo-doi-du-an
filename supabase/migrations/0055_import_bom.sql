-- 0055 · Mốc 5B phần 2: import BOM chuẩn vào LSX (phiên bản v1, v2…), tạo chi tiết + công đoạn quét theo danh mục bom_cd,
--   bảng cân đối vật tư (giai đoạn 2), tạo điểm quét ngay trên màn hình import. Quyền mới: bom.import. Chạy lại được.

alter table public.items add column if not exists bom_origin jsonb;          -- 0039+ đã dùng cột này; DB mới chưa có 0031 thì thêm ở đây

create table if not exists public.bom_pb (
  id bigserial primary key,
  lsx text not null references public.lsx_plan(code) on delete cascade,
  line_id bigint,                              -- hạng mục của LSX nhiều hạng mục; null = cả lệnh
  ver int not null,
  file_name text, sheet text, ver_issue text, ver_rev text, order_name text,
  n_chi_tiet int not null default 0,
  n_mua int not null default 0,
  rows jsonb not null,                         -- toàn bộ dòng BOM đã đọc (kể cả mua ngoài, màu sơn, diện tích, đường hàn)
  diff jsonb not null,                         -- so với chi tiết đang có trước khi ghi
  imported_at timestamptz not null default now(),
  imported_by uuid,
  imported_name text
);
create unique index if not exists bom_pb_uq on public.bom_pb (lsx, coalesce(line_id, 0), ver);

create table if not exists public.vt_ton (
  lsx text not null references public.lsx_plan(code) on delete cascade,
  vat_lieu text not null,
  quy_cach text not null default '',
  ton numeric,                                 -- kg có trong kho (nhập tay đến khi có phân hệ Kho)
  ngay_ve date,
  updated_at timestamptz not null default now(),
  updated_name text,
  primary key (lsx, vat_lieu, quy_cach)
);
alter table public.bom_pb enable row level security;
alter table public.vt_ton enable row level security;
revoke all on public.bom_pb, public.vt_ton from anon, authenticated;

-- quyền
do $$ declare d text := pg_get_functiondef('public.perm_codes()'::regprocedure);
  cu text := '(''danhmuc.cong_doan_bom'', ''Công đoạn BOM · Sửa'')';
begin
  if position('bom.import' in d) = 0 then
    if position(cu in d) = 0 then raise exception 'perm_codes không còn dòng mong đợi'; end if;
    execute replace(d, cu, cu || ', (''bom.import'', ''Import BOM vào LSX'')');
  end if;
end $$;
do $$ declare k text; cu text[]; begin
  if exists (select 1 from public.app_migrations where version = '0055') then return; end if;
  update public.role_rights set r = array(select c.code from public.perm_codes() c order by c.o) where cv = 'qt';
  foreach k in array array['kh', 'kt'] loop
    select g.r into cu from public.role_rights g where g.cv = k;
    if cu is not null then perform public.perm_role_put(k, cu || array['bom.import']); end if;
  end loop;
end $$;

-- LSX dùng để import: trong phạm vi nhà máy, chưa hủy, không phải lệnh F
create or replace function public.bom_lsx(p_code text, p_khoa boolean default false) returns public.lsx_plan
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan;
begin
  if p_khoa then select * into x from public.lsx_plan where code = public.lsx_norm(p_code) for update;
  else select * into x from public.lsx_plan where code = public.lsx_norm(p_code); end if;
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy LSX %', p_code; end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy, không import BOM', x.code; end if;
  if x.kind = 'F' then raise exception 'Lệnh F (làm lại) lấy chi tiết từ LSX gốc, không import BOM'; end if;
  return x;
end $$;

-- Cột BOM và điểm quét đang nối, cho màn hình import
create or replace function public.bom_cot() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('bom.import');
  return jsonb_build_object('can_tao', public.can_do('danhmuc.cong_doan_bom'),
    'diem', (select jsonb_agg(s.name order by s.seq, s.name) from public.stages s
              where not exists (select 1 from public.diem_quet d where d.stage = s.name and d.cu)),
    'ds', (select jsonb_agg(jsonb_build_object('cot', c.cot, 'ten', c.ten, 'plant', c.plant, 'xuong', c.xuong, 'gd', c.gd,
                    'loai', c.loai, 'ngung', c.ngung, 'stage', c.stage, 'h_ten', c.h_ten, 'h_nm', c.h_nm, 'h_nhom', c.h_nhom) order by c.tt)
             from public.bom_cd c));
end $$;

-- Tạo điểm quét mới cho một cột BOM (hoặc nối cột vào điểm đã có)
create or replace function public.bom_diem_tao(p_cot text, p_stage text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare c public.bom_cd; v_ten text := public.v8_trim(p_stage); nha text; co text;
begin
  perform public.lsx_need('danhmuc.cong_doan_bom');
  select * into c from public.bom_cd where cot = p_cot for update;
  if not found then raise exception 'Không tìm thấy cột BOM %', p_cot; end if;
  if c.ngung then raise exception 'Cột % đã ngừng sử dụng', c.cot; end if;
  if c.loai not in ('TRONG', 'GC_NGOAI', 'KHO') then raise exception 'Cột % không tạo điểm quét sản xuất (mua ngoài / ngoài phạm vi)', c.cot; end if;
  if v_ten = '' or length(v_ten) > 80 then raise exception 'Tên điểm quét phải có, tối đa 80 ký tự'; end if;
  select s.name into co from public.stages s where lower(s.name) = lower(v_ten);
  if co is not null then
    if exists (select 1 from public.diem_quet d where d.stage = co and d.cu) then raise exception '“%” là điểm quét cũ, không dùng cho BOM mới', co; end if;
    v_ten := co;
  else
    nha := case when c.xuong ilike '%TBDD%' or c.xuong ilike '%dân dụng%' then 'TỔNG CÔNG TY THIẾT BỊ CƠ KHÍ DÂN DỤNG'
                when c.plant = 'THCK' then 'THCK' when c.plant = 'NMK' then 'NMK' when c.plant = 'TBCD' then 'Thiết Bị Chuyên Dụng'
                else 'NCC Ngoài' end;
    insert into public.stages (name, seq) select v_ten, coalesce(max(s.seq), 0) + 1 from public.stages s;
    update public.app_settings set value = jsonb_set(coalesce(value, '{}'::jsonb), array['map', v_ten], to_jsonb(nha)), updated_at = now()
     where key = 'stage_groups';
    insert into public.diem_quet (stage, cu, gd, xuong) values (v_ten, false, c.gd, c.xuong) on conflict (stage) do nothing;
  end if;
  update public.bom_cd set stage = v_ten, updated_at = now(), updated_name = public.cfg_me() where cot = c.cot;
end $$;

-- Kiểm từng dòng BOM và dựng trình tự công đoạn quét theo danh mục
create or replace function public.bom_doc_dong(p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare e jsonb; out jsonb := '[]'::jsonb; errs text[]; warns text[]; so int[]; ten text[]; dau text[]; r record; nums int[]; n int;
        mua boolean; thieu boolean; sp numeric; qf numeric; t text; steps text[]; ino text;
begin
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'File BOM không có dòng chi tiết nào'; end if;
  if jsonb_array_length(p_rows) > 3000 then raise exception 'Mỗi BOM tối đa 3.000 dòng (đang gửi %)', jsonb_array_length(p_rows); end if;
  for e in select z from jsonb_array_elements(p_rows) z loop
    errs := '{}'; warns := '{}'; so := '{}'; ten := '{}'; dau := '{}'; mua := false; thieu := false; steps := '{}';
    ino := public.v8_trim(e ->> 'item_no');
    if ino = '' then errs := errs || 'thiếu Mục (cột STT)'::text; end if;
    if public.v8_trim(e ->> 'part_code') = '' then errs := errs || 'thiếu mã chi tiết'::text; end if;
    t := public.v8_trim(e ->> 'qty');
    qf := case when t ~ '^\d{1,9}([.,]\d+)?$' then replace(t, ',', '.')::numeric end;
    if coalesce(qf, 0) <= 0 then errs := errs || format('thiếu hoặc sai số lượng SL/ĐH “%s”', coalesce(nullif(t, ''), 'trống')); end if;
    t := public.v8_trim(e ->> 'sp');
    sp := case when t = '' then 1 when t ~ '^\d{1,9}([.,]\d+)?$' then round(replace(t, ',', '.')::numeric, 2) end;
    if coalesce(sp, 0) <= 0 then errs := errs || format('sai số lượng SL/bộ “%s”', t); sp := null;
    elsif t = '' then warns := warns || 'trống SL/bộ, tính là 1'::text; end if;

    for r in select k.key as cot, public.v8_trim(k.value) as v, c.cot as co, c.ten as ten_cot, c.loai, c.ngung, c.stage, c.tt
               from jsonb_each_text(case when jsonb_typeof(e -> 'cells') = 'object' then e -> 'cells' else '{}'::jsonb end) k
               left join public.bom_cd c on c.cot = k.key
              order by c.tt, k.key loop
      if r.v = '' then continue; end if;
      if r.co is null then errs := errs || format('cột %s chưa có trong danh mục công đoạn BOM', r.cot); thieu := true; continue; end if;
      if r.ngung then errs := errs || format('cột %s “%s” đã ngừng sử dụng, Kỹ thuật sửa BOM', r.cot, r.ten_cot); thieu := true; continue; end if;
      if r.loai = 'MUA' then mua := true; continue; end if;
      if r.loai = 'NGOAI_PV' then continue; end if;
      if r.stage is null then errs := errs || format('cột %s “%s” chưa có điểm quét', r.cot, r.ten_cot); thieu := true; continue; end if;
      select coalesce(array_agg(m[1]::int), '{}') into nums from regexp_matches(r.v, '(\d{1,4})', 'g') m where m[1]::int > 0;
      if cardinality(nums) = 0 then dau := dau || r.stage;
      else foreach n in array nums loop so := so || n; ten := ten || r.stage; end loop; end if;
    end loop;
    if exists (select 1 from unnest(so) x group by x having count(*) > 1) then errs := errs || 'thứ tự bước trùng'::text; end if;
    select coalesce(array_agg(u.s order by u.n, u.i), '{}') into steps from unnest(ten, so) with ordinality u(s, n, i);
    if cardinality(dau) > 0 then
      if cardinality(steps) > 0 then warns := warns || 'có ô chỉ đánh dấu (không số): xếp sau các bước có số, theo thứ tự cột'::text; end if;
      steps := steps || dau;
    end if;
    if jsonb_typeof(e -> 'origin') = 'object' and (e -> 'origin' ? 'mua' or e -> 'origin' ? 'kh') then mua := true; end if;
    mua := mua and cardinality(steps) = 0;
    if cardinality(steps) = 0 and not mua and not thieu then errs := errs || 'chi tiết không có công đoạn nào'::text; end if;
    out := out || jsonb_build_array(jsonb_build_object('row', (e ->> 'row')::int, 'item_no', ino, 'part_code', public.v8_trim(e ->> 'part_code'),
             'part_name', public.v8_trim(e ->> 'part_name'), 'sp', sp, 'qf', qf, 'steps', to_jsonb(steps), 'mua', mua,
             'errors', to_jsonb(errs), 'warns', to_jsonb(warns)));
  end loop;
  -- Mục trùng; mã trùng trong cùng cụm
  select jsonb_agg(case
      when d.n_ino > 1 and d.ino <> '' then jsonb_set(d.z, '{errors}', (d.z -> 'errors') || to_jsonb(format('trùng số Mục “%s”', d.ino)))
      when d.n_ma > 1 and d.ma <> '' then jsonb_set(d.z, '{errors}', (d.z -> 'errors') || to_jsonb(format('mã “%s” trùng trong cùng cụm', d.ma)))
      else d.z end order by d.i) into out
    from (select o.z, o.i, upper(o.z ->> 'item_no') as ino, upper(o.z ->> 'part_code') as ma,
                 count(*) over (partition by upper(o.z ->> 'item_no')) as n_ino,
                 count(*) over (partition by upper(o.z ->> 'part_code'), upper(coalesce(s.z ->> 'parent_no', ''))) as n_ma
            from jsonb_array_elements(out) with ordinality o(z, i)
            join jsonb_array_elements(p_rows) with ordinality s(z, i) using (i)) d;
  return out;
end $$;

-- Kiểm tra (p_mode = 'check') hoặc ghi ('write') một BOM vào một hay nhiều LSX cùng PO
--   p_targets: [{lsx, line_id?}]  ·  p_rows: dòng BOM đã đọc (cells = {cột: nội dung ô})
create or replace function public.bom_nhap(p_targets jsonb, p_rows jsonb, p_meta jsonb default '{}'::jsonb, p_mode text default 'check') returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare d jsonb; tg jsonb; x public.lsx_plan; line bigint; sl numeric; han date; nline int; tien text; res jsonb := '[]'::jsonb;
        ke jsonb; errs jsonb; warns jsonb; them jsonb; bot jsonb; doi_sl jsonb; doi_cd jsonb; r record; s record; ver int; po1 bigint;
        ghi boolean; co_loi boolean; ids uuid[];
begin
  perform public.lsx_need('bom.import');
  if p_mode is null or p_mode not in ('check', 'write') then raise exception 'Tham số p_mode không hợp lệ'; end if;
  if jsonb_typeof(p_targets) is distinct from 'array' or jsonb_array_length(p_targets) not between 1 and 20 then raise exception 'Chọn từ 1 đến 20 LSX'; end if;
  ghi := p_mode = 'write';
  d := public.bom_doc_dong(p_rows);
  co_loi := exists (select 1 from jsonb_array_elements(d) z where jsonb_array_length(z -> 'errors') > 0);
  if ghi and co_loi then raise exception 'File BOM còn lỗi, chưa ghi được'; end if;

  for tg in select z from jsonb_array_elements(p_targets) z order by z ->> 'lsx' loop
    x := public.bom_lsx(tg ->> 'lsx', ghi);
    if jsonb_array_length(p_targets) > 1 then
      if x.po_id is null or (po1 is not null and po1 <> x.po_id) then raise exception 'Chỉ import cùng lúc nhiều LSX của cùng một PO'; end if;
      po1 := x.po_id;
    end if;
    line := nullif(tg ->> 'line_id', '')::bigint;
    select count(*) into nline from public.lsx_po_line k where k.lsx_code = x.code;
    if x.gom or nline < 2 then line := null;
    elsif line is null or not exists (select 1 from public.lsx_po_line k where k.lsx_code = x.code and k.line_id = line) then
      raise exception 'LSX % có nhiều hạng mục: chọn hạng mục cho BOM', x.code;
    end if;
    if line is not null then
      select k.qty, k.due into sl, han from public.lsx_po_line k where k.lsx_code = x.code and k.line_id = line;
      select q.stt || '.' into tien from (select k.line_id, row_number() over (order by pl.seq, k.line_id) as stt
        from public.lsx_po_line k join public.po_line pl on pl.id = k.line_id where k.lsx_code = x.code) q where q.line_id = line;
    else
      sl := x.qty; tien := '';
      select coalesce(min(k.due), x.due_date) into han from public.lsx_po_line k where k.lsx_code = x.code;
    end if;
    errs := '[]'::jsonb; warns := '[]'::jsonb;
    if sl is not null and exists (select 1 from jsonb_array_elements(d) z where (z ->> 'sp')::numeric > 0 and (z ->> 'qf')::numeric <> sl * (z ->> 'sp')::numeric) then
      warns := warns || to_jsonb(format('SL/ĐH trong file khác SL lệnh: chi tiết tính theo SL/bộ × %s của lệnh', trim_scale(sl)));
    end if;

    -- dòng sẽ thành chi tiết (bỏ dòng mua ngoài và dòng lỗi)
    select coalesce(jsonb_agg(jsonb_build_object('i', o.i, 'item_no', tien || (o.z ->> 'item_no'), 'part_code', o.z ->> 'part_code',
             'part_name', o.z ->> 'part_name', 'sp', (o.z ->> 'sp')::numeric,
             'qty', case when sl is null then (o.z ->> 'qf')::numeric else sl * (o.z ->> 'sp')::numeric end,
             'qf', (o.z ->> 'qf')::numeric, 'steps', o.z -> 'steps') order by o.i), '[]'::jsonb)
      into ke from jsonb_array_elements(d) with ordinality o(z, i)
     where not (o.z ->> 'mua')::boolean and jsonb_array_length(o.z -> 'errors') = 0;

    -- ghép dòng mới với chi tiết đang có: cùng Mục + mã, sau đó cùng mã (duy nhất hai bên)
    drop table if exists _bn, _bc;
    create temp table _bn on commit drop as
      select (z ->> 'i')::int as i, z ->> 'item_no' as item_no, z ->> 'part_code' as part_code, z ->> 'part_name' as part_name,
             (z ->> 'sp')::numeric as sp, (z ->> 'qty')::numeric as qty, (z ->> 'qf')::numeric as qf, z -> 'steps' as steps, null::uuid as cu
        from jsonb_array_elements(ke) z;
    create temp table _bc on commit drop as
      select t.id, t.item_no, t.part_code, t.qty_required as qty, t.steps from public.items t
       where t.lsx = x.code and t.cancel_at is null and (line is null or t.po_line_id = line);
    update _bn n set cu = (select c.id from _bc c where upper(btrim(c.item_no)) = upper(n.item_no) and upper(btrim(c.part_code)) = upper(n.part_code) limit 1) where true;
    update _bn n set cu = (select c.id from _bc c where upper(btrim(c.part_code)) = upper(n.part_code) and not exists (select 1 from _bn k where k.cu = c.id) limit 1)
     where n.cu is null
       and (select count(*) from _bn k where k.cu is null and upper(k.part_code) = upper(n.part_code)) = 1
       and (select count(*) from _bc c where upper(btrim(c.part_code)) = upper(n.part_code) and not exists (select 1 from _bn k where k.cu = c.id)) = 1;

    select coalesce(jsonb_agg(jsonb_build_object('item_no', n.item_no, 'part_code', n.part_code, 'qty', trim_scale(n.qty)) order by n.i), '[]'::jsonb)
      into them from _bn n where n.cu is null;
    select coalesce(jsonb_agg(jsonb_build_object('item_no', c.item_no, 'part_code', c.part_code, 'qty', trim_scale(c.qty),
             'da_quet', exists (select 1 from public.progress p where p.item_id = c.id group by p.item_id having sum(p.qty) > 0)) order by c.item_no), '[]'::jsonb)
      into bot from _bc c where not exists (select 1 from _bn n where n.cu = c.id);
    select coalesce(jsonb_agg(jsonb_build_object('item_no', n.item_no, 'part_code', n.part_code, 'cu', trim_scale(c.qty), 'moi', trim_scale(n.qty)) order by n.i), '[]'::jsonb)
      into doi_sl from _bn n join _bc c on c.id = n.cu where c.qty <> n.qty;
    select coalesce(jsonb_agg(jsonb_build_object('item_no', n.item_no, 'part_code', n.part_code, 'cu', c.steps, 'moi', n.steps) order by n.i), '[]'::jsonb)
      into doi_cd from _bn n join _bc c on c.id = n.cu where c.steps is distinct from n.steps;

    -- không làm mất số đã quét trên chi tiết được giữ lại
    for r in select n.item_no, p.stage, p.visit, sum(p.qty) as q, n.qty, n.steps
               from _bn n join public.progress p on p.item_id = n.cu
              group by n.item_no, p.stage, p.visit, n.qty, n.steps having sum(p.qty) > 0 loop
      if (select count(*) from jsonb_array_elements_text(r.steps) z where z = r.stage) < r.visit then
        errs := errs || to_jsonb(format('Mục %s đã quét công đoạn “%s”, BOM mới bỏ công đoạn này', r.item_no, r.stage));
      elsif r.q > r.qty then
        errs := errs || to_jsonb(format('Mục %s đã làm %s ở “%s”, nhiều hơn số cần mới %s', r.item_no, trim_scale(r.q), r.stage, trim_scale(r.qty)));
      end if;
    end loop;
    if exists (select 1 from jsonb_array_elements(bot) z where (z ->> 'da_quet')::boolean) then
      warns := warns || to_jsonb('Có chi tiết bị bỏ đã quét tiến độ: chi tiết được hủy, lịch sử quét vẫn giữ'::text);
    end if;
    select coalesce(max(b.ver), 0) + 1 into ver from public.bom_pb b where b.lsx = x.code and coalesce(b.line_id, 0) = coalesce(line, 0);

    if ghi then
      if jsonb_array_length(errs) > 0 then raise exception 'LSX %: %', x.code, errs ->> 0; end if;
      update public.items t set cancel_at = now(), cancel_by = auth.uid(), cancel_name = public.cfg_me(), cancel_note = 'Bỏ theo BOM v' || ver,
             item_no = t.item_no || ' (bỏ v' || ver || ')'
       where t.id in (select c.id from _bc c where not exists (select 1 from _bn n where n.cu = c.id));
      update public.items t set item_no = '~' || t.id from _bn n where t.id = n.cu and t.item_no is distinct from n.item_no;
      update public.items t set item_no = n.item_no, part_code = n.part_code, part_name = n.part_name, qty_required = n.qty,
             qty_per_product = n.sp, steps = n.steps
        from _bn n where t.id = n.cu;
      insert into public.items (lsx, po, po_line_id, receiver, item_no, part_code, part_name, qty_required, qty_per_product, steps, due_dates,
                                delivery_date, order_name, imp_by, imp_name, imp_at)
      select x.code, coalesce(x.po, ''), line, '', n.item_no, n.part_code, n.part_name, n.qty, n.sp, n.steps, '{}'::jsonb,
             han, coalesce(x.order_name, ''), auth.uid(), public.cfg_me(), now()
        from _bn n where n.cu is null order by n.i;
      -- thông tin kỹ thuật theo file
      update public.items t set
             material = nullif(public.v8_trim(s2.z ->> 'material'), ''), dim_l = nullif(s2.z ->> 'dim_l', ''), dim_w = nullif(s2.z ->> 'dim_w', ''),
             dim_t = nullif(s2.z ->> 'dim_t', ''), shape = nullif(s2.z ->> 'shape', ''), dn = nullif(s2.z ->> 'dn', ''), dt = nullif(s2.z ->> 'dt', ''),
             mat_desc = nullif(s2.z ->> 'mat_desc', ''), tech_note = coalesce(s2.z ->> 'tech_note', ''),
             kl_dh = case when s2.z ->> 'kl' ~ '^\d{1,9}([.,]\d+)?$' and n.qf > 0 then round(replace(s2.z ->> 'kl', ',', '.')::numeric * n.qty / n.qf, 3) end,
             bom_origin = case when jsonb_typeof(s2.z -> 'origin') = 'object' and s2.z -> 'origin' <> '{}'::jsonb then s2.z -> 'origin' end,
             lvl = case when s2.z ->> 'lvl' ~ '^\d{1,2}$' then (s2.z ->> 'lvl')::smallint end
        from _bn n join jsonb_array_elements(p_rows) with ordinality s2(z, i) on s2.i = n.i
       where t.lsx = x.code and t.item_no = n.item_no and t.part_code = n.part_code and t.cancel_at is null;
      -- cụm cha
      update public.items t set parent_id = (select p.id from public.items p where p.lsx = x.code and p.cancel_at is null
                                              and upper(p.item_no) = upper(tien || public.v8_trim(s2.z ->> 'parent_no')) and p.id <> t.id limit 1)
        from _bn n join jsonb_array_elements(p_rows) with ordinality s2(z, i) on s2.i = n.i
       where t.lsx = x.code and t.item_no = n.item_no and t.part_code = n.part_code and t.cancel_at is null;
      select array_agg(t.id) into ids from public.items t where t.lsx = x.code;
      perform public.isum_refresh(ids);
      perform public.lsx_summary_refresh(array[x.code]);
      insert into public.bom_pb (lsx, line_id, ver, file_name, sheet, ver_issue, ver_rev, order_name, n_chi_tiet, n_mua, rows, diff, imported_by, imported_name)
      values (x.code, line, ver, left(p_meta ->> 'file_name', 200), left(p_meta ->> 'sheet', 100), left(p_meta ->> 'ver_issue', 20),
              left(p_meta ->> 'ver_rev', 20), left(p_meta ->> 'order_name', 200), jsonb_array_length(ke),
              (select count(*) from jsonb_array_elements(d) z where (z ->> 'mua')::boolean), p_rows,
              jsonb_build_object('them', them, 'bot', bot, 'doi_sl', doi_sl, 'doi_cd', doi_cd), auth.uid(), public.cfg_me());
      perform public.lsx_log_add(x.code, 'BOM', format('Import BOM v%s: thêm %s, bớt %s, đổi SL %s, đổi công đoạn %s', ver,
              jsonb_array_length(them), jsonb_array_length(bot), jsonb_array_length(doi_sl), jsonb_array_length(doi_cd)));
    end if;
    res := res || jsonb_build_array(jsonb_build_object('lsx', x.code, 'line_id', line, 'sl', trim_scale(sl), 'ver', ver,
             'n', jsonb_array_length(ke), 'them', them, 'bot', bot, 'doi_sl', doi_sl, 'doi_cd', doi_cd, 'errors', errs, 'warns', warns));
  end loop;
  return jsonb_build_object('dong', d, 'targets', res);
end $$;

-- Thông tin trang Import BOM của một LSX: hạng mục, LSX cùng PO, các phiên bản, bảng cân đối vật tư
create or replace function public.bom_ds(p_code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan;
begin
  perform public.lsx_need('lsx.x');
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code);
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy LSX %', p_code; end if;
  return jsonb_build_object(
    'lsx', jsonb_build_object('code', x.code, 'kind', x.kind, 'plant', x.plant, 'qty', x.qty, 'gom', x.gom, 'status', x.status, 'order_name', x.order_name),
    'duoc_import', public.can_do('bom.import') and x.status <> 'HUY' and x.kind <> 'F',
    'lines', case when x.gom then '[]'::jsonb else
       (select coalesce(jsonb_agg(jsonb_build_object('line_id', k.line_id, 'name', pl.name, 'code', pl.code, 'qty', k.qty) order by pl.seq, k.line_id), '[]'::jsonb)
          from public.lsx_po_line k join public.po_line pl on pl.id = k.line_id where k.lsx_code = x.code) end,
    'cung_po', (select coalesce(jsonb_agg(jsonb_build_object('code', z.code, 'qty', z.qty, 'order_name', z.order_name) order by z.code), '[]'::jsonb)
                  from public.lsx_plan z where x.po_id is not null and z.po_id = x.po_id and z.code <> x.code and z.status <> 'HUY' and z.kind <> 'F'
                   and not z.gom and public.nm_ok(z.plant)
                   and (select count(*) from public.lsx_po_line k where k.lsx_code = z.code) < 2),
    'n_chi_tiet', (select count(*) from public.items t where t.lsx = x.code and t.cancel_at is null),
    'phien_ban', (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'ver', b.ver, 'line_id', b.line_id, 'file_name', b.file_name,
                    'ver_issue', b.ver_issue, 'ver_rev', b.ver_rev, 'n', b.n_chi_tiet, 'n_mua', b.n_mua, 'diff', b.diff,
                    'at', b.imported_at, 'by', b.imported_name) order by b.imported_at desc, b.id desc), '[]'::jsonb)
                  from public.bom_pb b where b.lsx = x.code),
    'vat_tu', (select coalesce(jsonb_agg(to_jsonb(v) order by v.vat_lieu, v.quy_cach), '[]'::jsonb) from (
        select g.vat_lieu, g.quy_cach, g.n, trim_scale(g.sl) as sl, trim_scale(g.kg) as kg, trim_scale(s.ton) as ton, s.ngay_ve, s.updated_name
          from (select t.material as vat_lieu,
                       concat_ws(' · ', nullif(t.shape, ''), 'Ø' || nullif(t.dn, ''), 'DT ' || nullif(t.dt, ''), 'dày ' || nullif(t.dim_t, '')) as quy_cach,
                       count(*) as n, sum(t.qty_required) as sl, sum(t.kl_dh) as kg
                  from public.items t
                 where t.lsx = x.code and t.cancel_at is null and coalesce(t.material, '') <> ''
                   and not exists (select 1 from public.items c where c.parent_id = t.id and c.cancel_at is null)
                 group by 1, 2) g
          left join public.vt_ton s on s.lsx = x.code and s.vat_lieu = g.vat_lieu and s.quy_cach = g.quy_cach) v));
end $$;

create or replace function public.bom_vt_put(p_code text, p_vat_lieu text, p_quy_cach text, p_ton numeric, p_ngay_ve date) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan;
begin
  perform public.lsx_need('bom.import');
  x := public.bom_lsx(p_code);
  if p_ton < 0 then raise exception 'Số tồn kho không được âm'; end if;
  insert into public.vt_ton (lsx, vat_lieu, quy_cach, ton, ngay_ve, updated_name)
  values (x.code, p_vat_lieu, coalesce(p_quy_cach, ''), p_ton, p_ngay_ve, public.cfg_me())
  on conflict (lsx, vat_lieu, quy_cach) do update set ton = excluded.ton, ngay_ve = excluded.ngay_ve, updated_at = now(), updated_name = excluded.updated_name;
end $$;

do $$ declare f text; begin
  foreach f in array array['bom_lsx(text, boolean)', 'bom_doc_dong(jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['bom_cot()', 'bom_diem_tao(text, text)', 'bom_nhap(jsonb, jsonb, jsonb, text)', 'bom_ds(text)', 'bom_vt_put(text, text, text, numeric, date)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

insert into public.app_migrations (version, name) values ('0055', '0055_import_bom') on conflict (version) do nothing;
notify pgrst, 'reload schema';
