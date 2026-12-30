-- =====================================================================
-- 0050 · Lệnh F làm lại hàng lỗi (quy tắc mục 5): lập từ LSX gốc, cấp số và phát hành ngay,
-- trừ số đã làm của LSX gốc rồi bù lại khi F xong, cảnh báo làm trễ LSX gốc, báo cáo lỗi. Chạy lại an toàn.
-- Trừ / bù theo đúng cách của phiếu lỗi QC (0012): dòng tiến độ âm + rút lại lô đang chờ nhận.
-- =====================================================================
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0049') then raise exception 'Chạy 0049 trước'; end if;
end $$;

create table if not exists public.lsx_f (
  lsx_code    text primary key references public.lsx_plan(code) on update cascade on delete cascade,
  origin_code text not null references public.lsx_plan(code) on update cascade on delete cascade,
  item_id     uuid references public.items(id) on delete set null,      -- chi tiết lỗi trong BOM LSX gốc
  po_line_id  bigint,
  item_no     text, part_code text, part_name text,
  qty         numeric not null check (qty > 0),
  stage_ph    text not null, visit_ph int not null,                     -- phát hiện
  stage_gay   text not null, visit_gay int not null,                    -- gây lỗi
  nm_gay      text,
  cach        text not null check (cach in ('MOI', 'SUA')),
  tu_stage    text,
  nhom        text not null check (nhom in ('CON_NGUOI', 'MAY', 'VAT_TU', 'PHUONG_PHAP', 'BAN_VE', 'KHAC')),
  mo_ta       text not null,
  chi_phi     text,                                                     -- chỉ ghi chú, phần mềm không tính tiền
  ngay_can    date,                                                     -- ngày LSX gốc cần lại chi tiết
  tru         jsonb not null default '[]'::jsonb,                       -- đã trừ ở LSX gốc: [{stage, visit, q, ho:[{id, q}]}]
  bu_at       timestamptz,
  tp_xem_at   timestamptz,
  created_at  timestamptz not null default now()
);
create index if not exists lsx_f_goc_i on public.lsx_f (origin_code);
alter table public.lsx_f enable row level security;
revoke all on public.lsx_f from public, anon, authenticated;

-- ---------- 1. Số đã làm theo bước của một chi tiết (lũy kế hiệu lực: bước sau đã báo thì bước trước tính theo) ----------
create or replace function public.lsx_f_buoc(p_item uuid)
returns table(k int, stage text, visit int, bao numeric, hl numeric, plant text)
language sql stable security definer set search_path = public, pg_temp as $$
  with b as (
    select s.k, s.stage, s.visit,
           coalesce((select z.qty from public.item_stage_summary z where z.item_id = i.id and z.stage = s.stage and z.visit = s.visit), 0) as bao
      from public.items i cross join lateral public.v8_steps(i.steps) s where i.id = p_item)
  select b.k, b.stage, b.visit, b.bao, max(b.bao) over (order by b.k desc rows unbounded preceding), (public.stage_plant(b.stage)).plant
    from b order by b.k
$$;

-- Ngày LSX gốc cần lại chi tiết: ngày bắt đầu công đoạn kế tiếp; không có lịch thì hạn của chi tiết / LSX
create or replace function public.lsx_f_ngay_can(p_item uuid, p_k int) returns date
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(
    (select min(l.start_date) from public.lsx_lich l where l.lsx_code = i.lsx and l.line_id in (coalesce(i.po_line_id, 0), 0)
        and l.stage = (select s.stage from public.v8_steps(i.steps) s where s.k > p_k order by s.k limit 1)),
    (select max(l.end_date) from public.lsx_lich l where l.lsx_code = i.lsx and l.line_id in (coalesce(i.po_line_id, 0), 0)
        and l.stage = (select s.stage from public.v8_steps(i.steps) s where s.k = p_k)),
    i.delivery_date, x.due_date)
    from public.items i join public.lsx_plan x on x.code = i.lsx where i.id = p_item
$$;

-- ---------- 2. Trừ / bù ----------
-- p_bu = false: trừ (dòng tiến độ âm, rút lô chờ nhận); true: cộng trả
create or replace function public.lsx_f_ghi(p_code text, p_bu boolean) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare f public.lsx_f; e jsonb; h jsonb; req numeric; cur numeric; q numeric; hq numeric; moi jsonb := '[]'::jsonb; ho jsonb;
  r record;
begin
  select * into f from public.lsx_f where lsx_code = p_code for update;
  if not found or (f.bu_at is not null) = p_bu then return; end if;
  update public.lsx_f set bu_at = case when p_bu then now() end where lsx_code = p_code;
  if f.item_id is null then return; end if;
  select qty_required into req from public.items where id = f.item_id and cancel_at is null;
  if not found then return; end if;                                      -- chi tiết gốc đã báo hủy: không ghi gì thêm
  for e in select * from jsonb_array_elements(f.tru) loop
    perform pg_advisory_xact_lock(hashtextextended(f.item_id::text || '|' || (e ->> 'stage') || '|' || (e ->> 'visit'), 780008));
    select coalesce(sum(z.qty), 0) into cur from public.item_stage_summary z
     where z.item_id = f.item_id and z.stage = e ->> 'stage' and z.visit = (e ->> 'visit')::int;
    -- không cộng vượt SL/ĐH (xưởng đã báo bù), không trừ xuống âm
    q := case when p_bu then least((e ->> 'q')::numeric, greatest(0, req - cur)) else least((e ->> 'q')::numeric, cur) end;
    ho := '[]'::jsonb;
    if p_bu then
      for h in select * from jsonb_array_elements(coalesce(e -> 'ho', '[]'::jsonb)) loop
        update public.handover set ret_qty = greatest(0, ret_qty - (h ->> 'q')::numeric) where id = (h ->> 'id')::bigint;
      end loop;
    else
      hq := q;
      for r in select id, pend from public.handover where item_id = f.item_id and from_stage = e ->> 'stage' and from_visit = (e ->> 'visit')::int and pend > 0
                order by created_at desc, id desc for update loop
        exit when hq <= 0;
        update public.handover set ret_qty = ret_qty + least(r.pend, hq), last_by = auth.uid(), last_at = now() where id = r.id;
        ho := ho || jsonb_build_object('id', r.id, 'q', least(r.pend, hq));
        hq := hq - least(r.pend, hq);
      end loop;
    end if;
    if q > 0 then
      perform set_config('app.f_bu', '1', true);
      if p_bu then perform set_config('app.ho_skip', '1', true); end if;
      insert into public.progress (item_id, stage, qty, visit) values (f.item_id, e ->> 'stage', case when p_bu then q else -q end, (e ->> 'visit')::int);
      perform set_config('app.ho_skip', '', true);
      perform set_config('app.f_bu', '', true);
    end if;
    moi := moi || case when p_bu then e else e || jsonb_build_object('ho', ho) end;
  end loop;
  if not p_bu then update public.lsx_f set tru = moi where lsx_code = p_code; end if;
  perform public.lsx_log_add(f.origin_code, case when p_bu then 'F_BU' else 'F_TRU' end,
    format('%s %s × %s theo lệnh %s', case when p_bu then 'Cộng trả' else 'Trừ' end, trim_scale(f.qty), coalesce(nullif(f.part_code, ''), f.part_name), p_code));
end $$;

-- Cộng trả lại được cả khi LSX gốc đang dừng
create or replace function public.lsx_dung_chan() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare y public.lsx_plan;
begin
  if new.qty <= 0 or current_setting('app.f_bu', true) = '1' then return new; end if;
  select x.* into y from public.items i join public.lsx_plan x on x.code = i.lsx where i.id = new.item_id;
  if not found then return new; end if;
  if y.status = 'TAM_DUNG' then raise exception 'LSX % đang dừng, không ghi được tiến độ', y.code; end if;
  if y.status = 'HUY' then raise exception 'LSX % đã hủy, không ghi được tiến độ', y.code; end if;
  if y.duyet <> 'PHAT_HANH' and not y.sx_truoc then
    raise exception 'LSX % đang %, chưa phát hành nên không ghi được tiến độ (cần TP kế hoạch duyệt hoặc cho phép sản xuất trước)',
      y.code, case y.duyet when 'NHAP' then 'ở Nháp' else 'chờ duyệt' end;
  end if;
  return new;
end $$;

-- F làm xong công đoạn cuối đủ số → cộng trả cho LSX gốc; hoàn tác quét làm thiếu lại → trừ lại
create or replace function public.lsx_f_xong() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare f public.lsx_f; xong boolean;
begin
  select f_.* into f from public.items i join public.lsx_f f_ on f_.lsx_code = i.lsx join public.lsx_plan z on z.code = i.lsx
   where i.id = new.item_id and z.status <> 'HUY';
  if not found then return new; end if;
  select not exists (
    select 1 from public.items i
     cross join lateral (select s.stage, s.visit from public.v8_steps(i.steps) s order by s.k desc limit 1) c
     where i.lsx = f.lsx_code and i.cancel_at is null
       and coalesce((select z.qty from public.item_stage_summary z where z.item_id = i.id and z.stage = c.stage and z.visit = c.visit), 0) < i.qty_required) into xong;
  if xong is distinct from (f.bu_at is not null) then perform public.lsx_f_ghi(f.lsx_code, xong); end if;
  return new;
end $$;
drop trigger if exists zz_lsx_f_xong on public.item_stage_summary;
create trigger zz_lsx_f_xong after insert or update of qty on public.item_stage_summary for each row execute function public.lsx_f_xong();

-- Lệnh F không đổi số lượng (đã trừ theo số đó); hủy lệnh F (lập nhầm) thì cộng trả
create or replace function public.lsx_f_chan() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if old.kind <> 'F' then return new; end if;
  if old.qty is not null and new.qty is distinct from old.qty then
    raise exception 'Lệnh F % không đổi được số lượng: hủy rồi lập lại', old.code;
  end if;
  if new.status = 'HUY' and old.status <> 'HUY' then perform public.lsx_f_ghi(old.code, true); end if;
  return new;
end $$;
drop trigger if exists lsx_f_chan on public.lsx_plan;
create trigger lsx_f_chan before update of qty, status on public.lsx_plan for each row execute function public.lsx_f_chan();

-- ---------- 3. Chọn LSX gốc và chi tiết lỗi ----------
create or replace function public.lsx_f_goc(p_q text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare k text := '%' || lower(btrim(coalesce(p_q, ''))) || '%';
begin
  perform public.lsx_need('lsx.tao');
  return coalesce((select jsonb_agg(z) from (
    select x.code, x.plant, x.line, x.kind, x.po, x.order_name, x.due_date
      from public.lsx_plan x
     where x.kind in ('L', 'M') and x.duyet = 'PHAT_HANH' and x.status = 'DANG_CHAY' and public.nm_ok(x.plant)
       and exists (select 1 from public.items i where i.lsx = x.code and i.cancel_at is null)
       and lower(x.code || ' ' || coalesce(x.order_name, '') || ' ' || coalesce(x.po, '')) like k
     order by x.yyyymm desc, x.seq desc limit 100) z), '[]'::jsonb);
end $$;

create or replace function public.lsx_f_ct(p_origin text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan;
begin
  perform public.lsx_need('lsx.tao');
  select * into x from public.lsx_plan where code = public.lsx_norm(p_origin);
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy LSX % trong phạm vi nhà máy của bạn', p_origin; end if;
  return jsonb_build_object('code', x.code, 'plant', x.plant, 'line', x.line, 'kind', x.kind, 'po', x.po, 'src', x.src, 'order_name', x.order_name,
    'due_date', x.due_date, 'today', public.v8_today(),
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
                 'qty', i.qty_required,
                 'buoc', (select jsonb_agg(jsonb_build_object('k', b.k, 'stage', b.stage, 'visit', b.visit, 'da', b.hl, 'bao', b.bao, 'plant', b.plant,
                             'ngay_can', public.lsx_f_ngay_can(i.id, b.k)) order by b.k) from public.lsx_f_buoc(i.id) b))
               order by public.v81_nat(i.item_no), i.part_code)
          from public.items i where i.lsx = x.code and i.cancel_at is null and jsonb_typeof(i.steps) = 'array' and jsonb_array_length(i.steps) > 0), '[]'::jsonb));
end $$;

-- ---------- 4. Lập lệnh F: cấp số + phát hành ngay (hàm dùng chung; phiếu lỗi QC sau này gọi hàm này) ----------
-- p {origin, item_id, qty, stage_ph, visit_ph?, stage_gay, visit_gay?, cach: MOI|SUA, tu_stage?, tu_visit?, nhom, mo_ta, chi_phi?, due_date?, note?}
-- Lưu ý cho phiếu lỗi QC: hàm này TỰ trừ số của LSX gốc, phiếu QC không được trừ thêm cùng số đó.
create or replace function public.lsx_f_tao(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare o public.lsx_plan; i public.items; q numeric; cach_ text := upper(public.v8_trim(p ->> 'cach')); nhom_ text := upper(public.v8_trim(p ->> 'nhom'));
  mt text := public.v8_trim(p ->> 'mo_ta'); ph record; gay record; tu record; b record; s_ int; e_ int; e_ph numeric; moi numeric; d numeric;
  tru jsonb := '[]'::jsonb; cuoi int; steps_ jsonb; cd text[]; r jsonb; c text; han date; can date; pl_line bigint; ten text; tu_ten text;
begin
  perform public.lsx_need('lsx.tao');
  o := public.lsx_lay(p ->> 'origin');
  if o.kind not in ('L', 'M') then raise exception 'LSX gốc của lệnh F phải là lệnh L hoặc M'; end if;
  if o.duyet <> 'PHAT_HANH' then raise exception 'LSX gốc % chưa phát hành', o.code; end if;
  if o.status <> 'DANG_CHAY' then raise exception 'LSX gốc % đang dừng hoặc đã hủy', o.code; end if;
  select * into i from public.items where id = nullif(p ->> 'item_id', '')::uuid and lsx = o.code and cancel_at is null for update;
  if not found then raise exception 'Chọn chi tiết lỗi trong BOM của LSX gốc'; end if;
  q := public.dh_num(p ->> 'qty', 'Số lượng lỗi');
  if q is null or q <= 0 then raise exception 'Số lượng lỗi phải lớn hơn 0'; end if;
  select * into ph from public.lsx_f_buoc(i.id) x where x.stage = p ->> 'stage_ph' and x.visit = coalesce(nullif(p ->> 'visit_ph', '')::int, 1);
  if not found then raise exception 'Chọn công đoạn phát hiện lỗi trong trình tự của chi tiết'; end if;
  select * into gay from public.lsx_f_buoc(i.id) x where x.stage = p ->> 'stage_gay' and x.visit = coalesce(nullif(p ->> 'visit_gay', '')::int, 1);
  if not found then raise exception 'Chọn công đoạn gây lỗi trong trình tự của chi tiết'; end if;
  if gay.k > ph.k then raise exception 'Công đoạn gây lỗi không thể nằm sau công đoạn phát hiện'; end if;
  if q > gay.hl then raise exception 'Số lượng lỗi (%) vượt số đã làm tại công đoạn % (%)', trim_scale(q), gay.stage, trim_scale(gay.hl); end if;
  if cach_ = 'MOI' then select min(x.k) into s_ from public.lsx_f_buoc(i.id) x;
  elsif cach_ = 'SUA' then
    select * into tu from public.lsx_f_buoc(i.id) x where x.stage = p ->> 'tu_stage' and x.visit = coalesce(nullif(p ->> 'tu_visit', '')::int, 1);
    if not found then raise exception 'Chọn công đoạn bắt đầu sửa'; end if;
    if tu.k > ph.k then raise exception 'Công đoạn bắt đầu sửa không thể nằm sau công đoạn phát hiện'; end if;
    s_ := tu.k; tu_ten := tu.stage;
  else raise exception 'Chọn cách làm lại: làm mới từ phôi hoặc sửa từ một công đoạn';
  end if;
  if nhom_ = '' then raise exception 'Chọn nhóm nguyên nhân'; end if;
  if mt = '' then raise exception 'Mô tả lỗi'; end if;

  -- phần phải trừ ở LSX gốc: từ bước bắt đầu làm lại đến hết; chi tiết lỗi không còn tính là đã làm
  e_ph := ph.hl; e_ := gay.k;
  for b in select * from public.lsx_f_buoc(i.id) x where x.k >= s_ order by x.k loop
    moi := least(b.bao, greatest(0, case when b.k <= ph.k then b.hl - q else e_ph - q end));
    d := b.bao - moi;
    if d > 0 then
      tru := tru || jsonb_build_object('stage', b.stage, 'visit', b.visit, 'q', d);
      e_ := greatest(e_, b.k);
    end if;
  end loop;
  cuoi := greatest(e_, s_);
  select jsonb_agg(x.stage order by x.k) into steps_ from public.lsx_f_buoc(i.id) x where x.k between s_ and cuoi;

  can := public.lsx_f_ngay_can(i.id, cuoi);
  han := coalesce(public.dh_date(p ->> 'due_date', 'Hạn hoàn thành'), greatest(coalesce(can, public.v8_today()), public.v8_today()));
  if han < public.v8_today() then raise exception 'Hạn hoàn thành lệnh F không được trước hôm nay'; end if;
  pl_line := coalesce(i.po_line_id, (select min(k.line_id) from public.lsx_po_line k where k.lsx_code = o.code having count(*) = 1));
  ten := format('F của %s · %s', o.code, coalesce(nullif(i.part_code, ''), i.part_name));

  r := public.lsx_issue(jsonb_build_object('kind', 'F', 'origin', o.code, 'order_name', ten, 'note', p ->> 'note'), null, auth.uid(), public.cfg_me());
  c := r ->> 'code';
  update public.lsx_plan set duyet = 'PHAT_HANH', approved_by = auth.uid(), approved_name = public.cfg_me() || ' (phát hành ngay)', approved_at = now(),
         qty = q, start_date = public.v8_today(), due_date = han, po_id = o.po_id where code = c;
  insert into public.lsx_f (lsx_code, origin_code, item_id, po_line_id, item_no, part_code, part_name, qty, stage_ph, visit_ph, stage_gay, visit_gay,
                            nm_gay, cach, tu_stage, nhom, mo_ta, chi_phi, ngay_can, tru, bu_at)
  values (c, o.code, i.id, pl_line, i.item_no, i.part_code, i.part_name, q, ph.stage, ph.visit, gay.stage, gay.visit,
          gay.plant, cach_, tu_ten, nhom_, mt, nullif(public.v8_trim(p ->> 'chi_phi'), ''), can, tru, now());
  -- chi tiết của lệnh F: một dòng, đúng các bước phải quét
  insert into public.items (lsx, po, receiver, item_no, part_code, qty_required, part_name, process_id, steps, delivery_date,
                            material, dim_l, dim_w, dim_t, shape, dn, dt, order_name, tech_note, imp_by, imp_name, imp_at, mat_desc, kl_dh, lvl, bom_origin)
  select c, i.po, i.receiver, i.item_no, i.part_code, q, i.part_name, i.process_id, steps_, han,
         i.material, i.dim_l, i.dim_w, i.dim_t, i.shape, i.dn, i.dt, ten, i.tech_note,
         auth.uid(), public.cfg_me(), now(), i.mat_desc, case when i.qty_required > 0 then i.kl_dh * q / i.qty_required end, i.lvl, i.bom_origin;
  perform public.lsx_f_ghi(c, false);                                     -- bu_at đang có giá trị nên lần này là trừ
  cd := array(select t from jsonb_array_elements_text(steps_) t where exists (select 1 from public.stages g where g.name = t));
  if cardinality(cd) > 0 then perform public.lsx_xep_ghi(c, cd); end if;
  perform public.lsx_log_add(c, 'TAO', format('Lệnh F của %s: cấp số và phát hành ngay, chờ TP kế hoạch %s xem', o.code, o.plant));
  perform public.lsx_log_add(o.code, 'LENH_F', format('Lập lệnh %s làm lại %s × %s', c, trim_scale(q), coalesce(nullif(i.part_code, ''), i.part_name)));
  return jsonb_build_object('code', c, 'origin', o.code);
end $$;

-- ---------- 5. Đọc ----------
create or replace function public.lsx_f_dong(f public.lsx_f) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('code', f.lsx_code, 'origin', f.origin_code, 'plant', z.plant, 'line', z.line, 'item_no', f.item_no, 'part_code', f.part_code,
    'part_name', f.part_name, 'qty', f.qty, 'stage_ph', f.stage_ph, 'stage_gay', f.stage_gay, 'nm_gay', f.nm_gay, 'cach', f.cach, 'tu_stage', f.tu_stage,
    'nhom', f.nhom, 'mo_ta', f.mo_ta, 'chi_phi', f.chi_phi, 'ngay_can', f.ngay_can, 'due_date', z.due_date, 'xong', f.bu_at is not null and z.status <> 'HUY',
    'huy', z.status = 'HUY', 'created_at', z.created_at, 'created_name', z.created_name,
    'tre', z.status <> 'HUY' and f.bu_at is null and f.ngay_can is not null and (z.due_date > f.ngay_can or public.v8_today() > f.ngay_can),
    'tru', (select coalesce(jsonb_agg(jsonb_build_object('stage', e ->> 'stage', 'q', (e ->> 'q')::numeric)), '[]'::jsonb) from jsonb_array_elements(f.tru) e),
    'steps', (select i.steps from public.items i where i.lsx = f.lsx_code limit 1),
    'can_io', f.nm_gay is distinct from z.plant)
    from public.lsx_plan z where z.code = f.lsx_code
$$;

-- Thông tin lỗi của một lệnh F, và các lệnh F của một LSX gốc
create or replace function public.lsx_f_cua(p_code text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan;
begin
  perform public.lsx_need('lsx.x');
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code);
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy LSX %', p_code; end if;
  return jsonb_build_object(
    'f', (select public.lsx_f_dong(f) from public.lsx_f f where f.lsx_code = x.code),
    'con', coalesce((select jsonb_agg(public.lsx_f_dong(f) order by f.created_at) from public.lsx_f f where f.origin_code = x.code), '[]'::jsonb));
end $$;

-- Nhãn ở danh sách LSX: số lệnh F đang làm theo LSX gốc; lệnh F mới chờ TP kế hoạch xem
create or replace function public.lsx_f_nhan() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('lsx.x');
  return jsonb_build_object(
    'goc', coalesce((select jsonb_object_agg(g.origin_code, jsonb_build_object('dang', g.n, 'tre', g.tre)) from (
              select f.origin_code, count(*) as n, count(*) filter (where f.ngay_can < public.v8_today() or z.due_date > f.ngay_can) as tre
                from public.lsx_f f join public.lsx_plan z on z.code = f.lsx_code
               where f.bu_at is null and z.status <> 'HUY' and public.nm_ok(z.plant) group by 1) g), '{}'::jsonb),
    'moi', coalesce((select jsonb_agg(f.lsx_code order by f.created_at) from public.lsx_f f join public.lsx_plan z on z.code = f.lsx_code
               where f.tp_xem_at is null and z.status <> 'HUY' and public.nm_ok(z.plant) and public.lsx_is_tpkh(z.plant)), '[]'::jsonb));
end $$;

create or replace function public.lsx_f_da_xem() returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('lsx.x');
  update public.lsx_f f set tp_xem_at = now() from public.lsx_plan z
   where z.code = f.lsx_code and f.tp_xem_at is null and public.nm_ok(z.plant) and public.lsx_is_tpkh(z.plant);
end $$;

-- Báo cáo lỗi: mỗi lệnh F một dòng trong kỳ; thấy được nếu có quyền ở nhà máy đầu mối hoặc nhà máy gây lỗi
create or replace function public.lsx_f_bc(p_tu date default null, p_den date default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('lsx.x');
  return coalesce((select jsonb_agg(public.lsx_f_dong(f) order by z.created_at desc)
      from public.lsx_f f join public.lsx_plan z on z.code = f.lsx_code
     where z.status <> 'HUY' and (public.nm_ok(z.plant) or public.nm_ok(f.nm_gay))
       and (z.created_at at time zone 'Asia/Ho_Chi_Minh')::date between coalesce(p_tu, date '2000-01-01') and coalesce(p_den, date '2999-01-01')), '[]'::jsonb);
end $$;

-- ---------- 6. Phần có sẵn phải biết lệnh F ----------
-- Lệnh F không tính vào giai đoạn / tiến độ PO
create or replace function public.po_lsx_codes(p_po bigint) returns setof text
language sql stable security definer set search_path = public, pg_temp as $$
  select code from public.lsx_plan where po_id = p_po and kind <> 'F'
  union
  select k.lsx_code from public.po_line l join public.lsx_po_line k on k.line_id = l.id where l.po_id = p_po
$$;
do $$ declare d text := pg_get_functiondef('public.po_row(public.po, boolean)'::regprocedure);
  cu text := 'z.code in (select public.po_lsx_codes(p.id)) and z.status';
  moi text := '(z.code in (select public.po_lsx_codes(p.id)) or (z.po_id = p.id and z.kind = ''F'')) and z.status';
begin
  if position(moi in d) = 0 then
    if position(cu in d) = 0 then raise exception 'po_row không còn đoạn đếm LSX mong đợi'; end if;
    execute replace(d, cu, moi);                                           -- vẫn đếm lệnh F ở số lệnh của PO
  end if;
end $$;

-- Bảng chọn PO: "Làm lại: y" = số chi tiết đang / đã làm lại gắn với hạng mục
create or replace function public.lsx_line_sl(p_line bigint, p_tru text default null) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
      'da', coalesce(sum(k.qty) filter (where y.kind = 'L'), 0),
      'mau', coalesce(sum(k.qty) filter (where y.kind = 'M'), 0),
      'lai', coalesce((select sum(f.qty) from public.lsx_f f join public.lsx_plan z on z.code = f.lsx_code where f.po_line_id = p_line and z.status <> 'HUY'), 0),
      'ds', coalesce(jsonb_agg(jsonb_build_object('code', y.code, 'kind', y.kind, 'plant', y.plant, 'status', y.status, 'duyet', y.duyet, 'qty', k.qty)
               order by k.xep_at, y.code), '[]'::jsonb))
    from public.lsx_po_line k join public.lsx_plan y on y.code = k.lsx_code
   where k.line_id = p_line and y.status <> 'HUY' and y.code is distinct from p_tru
$$;

-- Tệp đính kèm: thêm cho lệnh F (ảnh lỗi, chứng từ chi phí)
create or replace function public.lsx_obj_ok(p_name text, p_ghi boolean) returns boolean
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m text[] := regexp_match(p_name, '^lsx/([A-Z0-9-]{8,60})/[A-Za-z0-9-]{8,60}\.(pdf|jpg|jpeg|png|xlsx|docx)$'); x public.lsx_plan;
begin
  if m is null or not public.is_active() then return false; end if;
  select * into x from public.lsx_plan where code = m[1];
  if not found or not public.nm_ok(x.plant) then return false; end if;
  if not p_ghi then return public.can_do('lsx.x'); end if;
  return (x.src = 'PHIEU' or x.kind = 'F') and x.status <> 'HUY' and public.can_do('lsx.tao');
end $$;

-- Cảnh báo của LSX: thêm lệnh F làm trễ LSX gốc
create or replace function public.lsx_canh_bao(p_code text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; som date; muon date; bd date; kq jsonb := '[]'::jsonb; f record;
begin
  perform public.lsx_need('lsx.x');
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code);
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy LSX %', p_code; end if;
  if x.status in ('HUY', 'HOAN_THANH') then return kq; end if;
  for f in select f_.lsx_code, f_.origin_code, f_.ngay_can, z.due_date from public.lsx_f f_ join public.lsx_plan z on z.code = f_.lsx_code
            where (f_.origin_code = x.code or f_.lsx_code = x.code) and f_.bu_at is null and z.status <> 'HUY'
              and (z.due_date > f_.ngay_can or public.v8_today() > f_.ngay_can) loop
    kq := kq || to_jsonb(format('Lệnh F %s làm trễ LSX gốc %s: cần chi tiết ngày %s, hạn lệnh F %s.', f.lsx_code, f.origin_code,
            to_char(f.ngay_can, 'DD/MM/YYYY'), to_char(f.due_date, 'DD/MM/YYYY')));
  end loop;
  select min(l.due), max(l.due) into som, muon from public.lsx_po_line k join public.po_line l on l.id = k.line_id where k.lsx_code = x.code;
  if som is null then return kq; end if;
  bd := case when x.gom then x.tuan else x.start_date end;
  if bd > som then
    kq := kq || to_jsonb(format('%s %s sau hạn giao sớm nhất trong lệnh (%s).',
            case when x.gom then 'Tuần sản xuất bắt đầu' else 'Ngày bắt đầu sản xuất' end, to_char(bd, 'DD/MM/YYYY'), to_char(som, 'DD/MM/YYYY')));
  end if;
  if x.gom and muon - som > 14 then
    kq := kq || to_jsonb(format('Hạn giao các PO trong lệnh cách nhau %s ngày (quá 14 ngày): nên tách thành nhiều lệnh tuần.', muon - som));
  end if;
  return kq;
end $$;

-- Lệnh F chỉ lập bằng lsx_f_tao (đủ LSX gốc + chi tiết + công đoạn lỗi)
create or replace function public.lsx_lap(p_loai text, p jsonb, p_buoc text default 'NHAP') returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r jsonb; c text;
begin
  perform public.lsx_need('lsx.tao');
  if upper(public.v8_trim(p ->> 'kind')) = 'F' then raise exception 'Lệnh F lập ở form “Lệnh F – làm lại hàng lỗi” (chọn LSX gốc và chi tiết lỗi)'; end if;
  if p_buoc is null or p_buoc not in ('NHAP', 'TRINH', 'DUYET') then raise exception 'Bước lưu LSX không hợp lệ'; end if;
  if p_buoc = 'DUYET' and not public.qtv_duyet() then raise exception 'Chỉ quản trị viên tạo và duyệt luôn được, khi công tắc duyệt thay đang bật'; end if;
  if p_loai = 'THUONG' then r := public.lsx_tao(p);
  elsif p_loai = 'GOM' then r := public.lsx_gom_tao(p);
  elsif p_loai = 'CHUYEN_L' then r := public.lsx_chuyen_l(p ->> 'code', p);
  else raise exception 'Loại lệnh không hợp lệ';
  end if;
  if coalesce((r ->> 'de_xuat')::boolean, false) then
    if p_buoc = 'DUYET' then r := public.lsx_proposal_approve((r ->> 'id')::uuid); end if;
    return r;
  end if;
  c := r ->> 'code';
  if p_buoc <> 'NHAP' then perform public.lsx_trinh(c); end if;
  if p_buoc = 'DUYET' then perform public.lsx_duyet(c, true); end if;
  return r;
end $$;

-- Gantt: lệnh F ưu tiên cao, xếp trên cùng ở mọi chế độ xem
do $$ declare d text := pg_get_functiondef('public.lsx_gantt(jsonb)'::regprocedure);
  cu text := 'order by case when p ->> ''che'' = ''po'' then x.po end';
  moi text := 'order by (x.kind = ''F'') desc, case when p ->> ''che'' = ''po'' then x.po end';
begin
  d := replace(d, 'then x.po end, (x.kind = ''F'') desc,', 'then x.po end,');
  if position(moi in d) = 0 then
    if position(cu in d) = 0 then raise exception 'lsx_gantt không còn đoạn sắp xếp mong đợi'; end if;
    d := replace(d, cu, moi);
  end if;
  execute d;
end $$;

revoke all on function public.lsx_f_buoc(uuid), public.lsx_f_ngay_can(uuid, int), public.lsx_f_ghi(text, boolean), public.lsx_f_xong(), public.lsx_f_chan(),
  public.lsx_f_dong(public.lsx_f) from public, anon, authenticated;
revoke all on function public.lsx_f_goc(text), public.lsx_f_ct(text), public.lsx_f_tao(jsonb), public.lsx_f_cua(text), public.lsx_f_nhan(),
  public.lsx_f_da_xem(), public.lsx_f_bc(date, date) from public, anon;
grant execute on function public.lsx_f_goc(text), public.lsx_f_ct(text), public.lsx_f_tao(jsonb), public.lsx_f_cua(text), public.lsx_f_nhan(),
  public.lsx_f_da_xem(), public.lsx_f_bc(date, date) to authenticated;

insert into public.app_migrations (version, name) values ('0050', 'lenh_f') on conflict (version) do nothing;
notify pgrst, 'reload schema';
