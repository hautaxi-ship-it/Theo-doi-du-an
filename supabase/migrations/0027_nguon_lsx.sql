-- =====================================================================
-- 0027_nguon_lsx · Phần mềm kế hoạch khối 3 nhà máy · 23/12/2026. Chạy SAU 0026_tai_khoan_msnv. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0026. Quy tắc: docs/quy-tac-nghiep-vu.md mục 2.1 (chốt 23/12/2026, thay quy tắc "LSX bắt buộc có PO").
--   · Mỗi LSX có đúng 1 trong 3 nguồn phát sinh (lsx_plan.src):
--       PO    = PO khách hàng (kể cả PO mẫu): bắt buộc số PO. Tạo là cấp số ngay (lsx_create).
--       PHIEU = Phiếu yêu cầu đã được BLĐ duyệt: bắt buộc số phiếu, người duyệt bên BLĐ, ngày duyệt; đính kèm nếu có. Cấp số ngay.
--       BLD   = Chỉ đạo của BLĐ: ghi chú tự động "Theo yêu cầu BLĐ" + "Mục đích / phục vụ hạng mục" bắt buộc.
--               KHÔNG tạo thẳng: CV KH lập Đề xuất LSX (lsx_proposal_create, chưa cấp số); TP KH của nhà máy đầu mối duyệt
--               (lsx_proposal_approve) thì mới phát hành và cấp số; từ chối (lsx_proposal_reject) bắt buộc lý do, không tốn số.
--   · LSX nguồn PHIEU / BLD gắn PO bổ sung sau (lsx_attach_po); mọi thay đổi nguồn ghi vào lsx_src_log.
--   · Lệnh F lấy nguồn phát sinh của LSX gốc.
--   · LSX đã có từ 0025 (đều có PO) được gán nguồn PO.
--   · Dựng lại lsx_args (bỏ điều kiện PO, chuyển sang kiểm theo nguồn), lsx_create, lsx_plan_list (thêm cột nguồn).
--     Phần cấp số chuyển vào hàm nội bộ lsx_issue (không cấp quyền gọi trực tiếp), dùng chung cho tạo LSX và duyệt đề xuất.
-- =====================================================================
do $mig$
declare v text := '0027'; nm text := 'nguon_lsx'; old record; ck text;
  b text := $m0027$
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0026' and m.name = 'tai_khoan_msnv') then
    raise exception 'Thiếu 0026_tai_khoan_msnv: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 1. Cột nguồn phát sinh trên lsx_plan
-- ---------------------------------------------------------------------------------------------------------------------
alter table public.lsx_plan add column if not exists src text not null default 'PO';
alter table public.lsx_plan add column if not exists req_no text;
alter table public.lsx_plan add column if not exists req_approver text;
alter table public.lsx_plan add column if not exists req_date date;
alter table public.lsx_plan add column if not exists req_file text;
alter table public.lsx_plan add column if not exists purpose text;
alter table public.lsx_plan add column if not exists proposal_id uuid;
comment on column public.lsx_plan.src is '0027: nguồn phát sinh — PO (PO khách hàng, kể cả PO mẫu) / PHIEU (phiếu yêu cầu BLĐ đã duyệt) / BLD (chỉ đạo BLĐ, qua đề xuất)';
comment on column public.lsx_plan.po is '0025/0027: số PO. Nguồn PO: bắt buộc. Nguồn PHIEU / BLD: PO bổ sung khi khách gửi PO chính thức (lsx_attach_po)';
comment on column public.lsx_plan.req_no is '0027: số phiếu yêu cầu (nguồn PHIEU)';
comment on column public.lsx_plan.req_approver is '0027: người duyệt phiếu bên BLĐ (nguồn PHIEU)';
comment on column public.lsx_plan.req_date is '0027: ngày BLĐ duyệt phiếu (nguồn PHIEU)';
comment on column public.lsx_plan.req_file is '0027: đường dẫn file phiếu đính kèm (nguồn PHIEU, không bắt buộc)';
comment on column public.lsx_plan.purpose is '0027: mục đích / phục vụ hạng mục (nguồn BLD, bắt buộc)';
comment on column public.lsx_plan.proposal_id is '0027: đề xuất LSX đã được duyệt để phát hành LSX này (nguồn BLD)';

alter table public.lsx_plan drop constraint if exists lsx_plan_src_chk;
alter table public.lsx_plan add constraint lsx_plan_src_chk check (src in ('PO', 'PHIEU', 'BLD'));
alter table public.lsx_plan drop constraint if exists lsx_plan_src_ok;
alter table public.lsx_plan add constraint lsx_plan_src_ok check (case src
  when 'PO'    then btrim(po) <> ''
  when 'PHIEU' then btrim(coalesce(req_no, '')) <> '' and btrim(coalesce(req_approver, '')) <> '' and req_date is not null
  when 'BLD'   then btrim(coalesce(purpose, '')) <> ''
  else false end);
create index if not exists lsx_plan_src_idx on public.lsx_plan (src);

-- ---------------------------------------------------------------------------------------------------------------------
-- 2. Đề xuất LSX (nguồn BLD) và lịch sử nguồn
-- ---------------------------------------------------------------------------------------------------------------------
create table if not exists public.lsx_proposal (
  id            uuid primary key default gen_random_uuid(),
  plant         text not null references public.plant(code) on update cascade,
  line          text not null check (line ~ '^[A-Z0-9]{4}$'),
  kind          text not null check (kind in ('L', 'M')),
  order_name    text not null default '',
  purpose       text not null check (btrim(purpose) <> ''),
  note          text,
  status        text not null default 'CHO_DUYET' check (status in ('CHO_DUYET', 'DA_DUYET', 'TU_CHOI')),
  created_at    timestamptz not null default now(),
  created_by    uuid,
  created_name  text,
  decided_at    timestamptz,
  decided_by    uuid,
  decided_name  text,
  decide_note   text,
  reject_reason text,
  lsx_code      text references public.lsx_plan(code) on update cascade,
  constraint lsx_proposal_reject_ok check (status <> 'TU_CHOI' or btrim(coalesce(reject_reason, '')) <> ''),
  constraint lsx_proposal_lsx_ok check ((status = 'DA_DUYET') = (lsx_code is not null)),
  constraint lsx_proposal_decided_ok check ((status = 'CHO_DUYET') = (decided_at is null))
);
comment on table public.lsx_proposal is '0027: Đề xuất LSX theo chỉ đạo BLĐ. Chưa cấp số; TP KH nhà máy đầu mối duyệt thì phát hành LSX (lsx_code), từ chối thì không tốn số';
create index if not exists lsx_proposal_status_idx on public.lsx_proposal (status, plant);

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'lsx_plan_proposal_fk') then
    alter table public.lsx_plan add constraint lsx_plan_proposal_fk foreign key (proposal_id) references public.lsx_proposal(id) on delete set null;
  end if;
end $$;

create table if not exists public.lsx_src_log (
  id       bigint generated always as identity primary key,
  lsx_code text not null references public.lsx_plan(code) on update cascade on delete cascade,
  action   text not null check (action in ('TAO', 'GAN_PO')),
  old_val  jsonb,
  new_val  jsonb,
  note     text,
  at       timestamptz not null default now(),
  by_id    uuid,
  by_name  text
);
comment on table public.lsx_src_log is '0027: lịch sử nguồn phát sinh LSX — TAO (lúc phát hành), GAN_PO (gắn / đổi PO bổ sung)';
create index if not exists lsx_src_log_lsx_idx on public.lsx_src_log (lsx_code, at);

do $$ declare t text; begin
  foreach t in array array['lsx_proposal', 'lsx_src_log'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('drop policy if exists "read %s" on public.%I', t, t);
    execute format('create policy "read %s" on public.%I for select to authenticated using ((select public.is_active()))', t, t);
  end loop;
end $$;

-- LSX đã có (0025, đều có PO) → nguồn PO; ghi lịch sử lúc phát hành nếu chưa có
update public.lsx_plan set src = 'PO' where src is distinct from 'PO' and btrim(po) <> '' and req_no is null and purpose is null;
insert into public.lsx_src_log (lsx_code, action, new_val, note, at, by_id, by_name)
select x.code, 'TAO', jsonb_build_object('src', x.src, 'po', x.po), '0027: gán nguồn PO cho LSX đã có', x.created_at, x.created_by, x.created_name
  from public.lsx_plan x
 where not exists (select 1 from public.lsx_src_log l where l.lsx_code = x.code);

-- ---------------------------------------------------------------------------------------------------------------------
-- 3. Kiểm tham số
-- ---------------------------------------------------------------------------------------------------------------------
-- Dựng lại (0025): bỏ điều kiện "bắt buộc PO" — PO giờ kiểm theo nguồn (lsx_src_args). Phần còn lại giữ nguyên.
create or replace function public.lsx_args(p jsonb, out plant text, out line text, out kind text, out po text, out origin text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare o public.lsx_plan;
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Tham số không hợp lệ (cần đối tượng JSON)'; end if;
  kind := upper(public.v8_trim(p ->> 'kind'));
  if kind not in ('L', 'M', 'F') then raise exception 'Loại LSX phải là L (hàng loạt), M (mẫu) hoặc F (lỗi)'; end if;
  po := public.v8_trim(p ->> 'po');
  if kind = 'F' then
    select * into o from public.lsx_plan x where x.code = public.lsx_norm(p ->> 'origin');
    if not found then raise exception 'Lệnh F phải chọn LSX gốc đã có trong phần mềm'; end if;
    if o.status = 'HUY' then raise exception 'LSX gốc % đã hủy', o.code; end if;
    plant := o.plant; line := o.line; origin := o.code;          -- lệnh F dùng tiền tố đầu mối của LSX gốc
    if po = '' then po := o.po; end if;
  else
    plant := upper(public.v8_trim(p ->> 'plant'));
    line := upper(public.v8_trim(p ->> 'line'));
    if not exists (select 1 from public.plant x where x.code = plant and x.internal and x.active) then
      raise exception 'Nhà máy đầu mối “%” không hợp lệ (chỉ THCK, NMK, TBCD)', plant;
    end if;
    if not (line = any(public.lsx_cats())) then raise exception 'Dòng sản phẩm “%” không có trong danh mục 12 dòng sản phẩm', line; end if;
  end if;
  if length(po) > 100 then raise exception 'PO tối đa 100 ký tự'; end if;
end $$;

-- Nguồn phát sinh: đúng 1 trong 3, đủ trường bắt buộc của nguồn đó. Trường không thuộc nguồn được bỏ.
create or replace function public.lsx_src_args(p jsonb, out src text, out po text, out req_no text, out req_approver text,
                                               out req_date date, out req_file text, out purpose text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare d text;
begin
  src := coalesce(nullif(upper(public.v8_trim(p ->> 'src')), ''), 'PO');
  if src not in ('PO', 'PHIEU', 'BLD') then
    raise exception 'Nguồn phát sinh phải là PO (PO khách hàng), PHIEU (phiếu yêu cầu đã được BLĐ duyệt) hoặc BLD (chỉ đạo của BLĐ)';
  end if;
  po := public.v8_trim(p ->> 'po');
  if length(po) > 100 then raise exception 'PO tối đa 100 ký tự'; end if;
  if src = 'PO' then
    if po = '' then raise exception 'Nguồn PO khách hàng: bắt buộc nhập số PO (kể cả PO mẫu)'; end if;
  elsif src = 'PHIEU' then
    req_no := public.v8_trim(p ->> 'req_no');
    req_approver := public.v8_trim(p ->> 'req_approver');
    d := public.v8_trim(p ->> 'req_date');
    req_file := nullif(public.v8_trim(p ->> 'req_file'), '');
    if req_no = '' then raise exception 'Nguồn phiếu yêu cầu: bắt buộc nhập số phiếu'; end if;
    if req_approver = '' then raise exception 'Nguồn phiếu yêu cầu: bắt buộc nhập người duyệt bên BLĐ'; end if;
    if d = '' then raise exception 'Nguồn phiếu yêu cầu: bắt buộc nhập ngày BLĐ duyệt'; end if;
    if d !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'Ngày duyệt phiếu không hợp lệ (dạng YYYY-MM-DD): %', d; end if;
    begin req_date := d::date;
    exception when others then req_date := null; end;
    if req_date is null then raise exception 'Ngày duyệt phiếu không hợp lệ: %', d; end if;
    if req_date > public.v8_today() then raise exception 'Ngày duyệt phiếu không được sau hôm nay'; end if;
    if length(req_no) > 100 or length(req_approver) > 200 then raise exception 'Số phiếu tối đa 100 ký tự, người duyệt tối đa 200 ký tự'; end if;
  else
    purpose := public.v8_trim(p ->> 'purpose');
    if purpose = '' then raise exception 'Nguồn chỉ đạo BLĐ: bắt buộc ghi “Mục đích / phục vụ hạng mục”'; end if;
    if length(purpose) > 1000 then raise exception 'Mục đích / phục vụ hạng mục tối đa 1.000 ký tự'; end if;
  end if;
end $$;

-- TP kế hoạch của nhà máy p_plant (chức danh duyệt IO = TP_KH, đúng nhà máy, đang hoạt động). Quản trị viên không được miễn.
create or replace function public.lsx_is_tpkh(p_plant text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.profiles p where p.id = auth.uid() and p.io_title = 'TP_KH' and p.plant = p_plant
                    and not coalesce(p.locked, false) and not p.must_change_pw)
$$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 4. Cấp số và phát hành LSX (nội bộ — chỉ gọi qua lsx_create / lsx_proposal_approve)
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.lsx_issue(p jsonb, p_proposal uuid, p_by uuid, p_by_name text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare a record; s record; o public.lsx_plan; ym text := public.lsx_ym(); n int; c text; nt text;
  v_src text; v_po text; v_no text; v_ap text; v_dt date; v_fi text; v_pu text;
begin
  select * into a from public.lsx_args(p);
  if a.kind = 'F' then                                            -- lệnh F lấy nguồn phát sinh của LSX gốc
    select * into o from public.lsx_plan x where x.code = a.origin;
    v_src := o.src; v_po := a.po; v_no := o.req_no; v_ap := o.req_approver; v_dt := o.req_date; v_fi := o.req_file; v_pu := o.purpose;
  else
    select * into s from public.lsx_src_args(p);
    if s.src = 'BLD' and p_proposal is null then
      raise exception 'LSX theo chỉ đạo BLĐ không tạo trực tiếp: lập Đề xuất LSX, TP kế hoạch nhà máy đầu mối duyệt thì mới cấp số';
    end if;
    v_src := s.src; v_po := s.po; v_no := s.req_no; v_ap := s.req_approver; v_dt := s.req_date; v_fi := s.req_file; v_pu := s.purpose;
  end if;
  nt := nullif(public.v8_trim(p ->> 'note'), '');
  if v_src = 'BLD' then nt := 'Theo yêu cầu BLĐ' || coalesce(' · ' || nt, ''); end if;
  -- Cấp số: khóa dòng đếm của tháng tới hết giao dịch → hai người tạo cùng lúc phải chờ nhau, không trùng số
  insert into public.lsx_seq as q (yyyymm, last, updated_at) values (ym, 1, now())
  on conflict (yyyymm) do update set last = q.last + 1, updated_at = now()
  returning q.last into n;
  if n > 9999 then raise exception 'Tháng % đã dùng hết 9.999 số LSX', ym; end if;
  c := a.plant || '-' || a.line || '-' || ym || '-' || lpad(n::text, 4, '0') || '-' || a.kind;
  insert into public.lsx_plan (code, yyyymm, seq, plant, line, kind, po, order_name, origin_code, note, created_by, created_name,
                               src, req_no, req_approver, req_date, req_file, purpose, proposal_id)
  values (c, ym, n, a.plant, a.line, a.kind, v_po, coalesce(public.v8_trim(p ->> 'order_name'), ''), a.origin, nt, p_by, p_by_name,
          v_src, v_no, v_ap, v_dt, v_fi, v_pu, p_proposal);
  insert into public.lsx_src_log (lsx_code, action, new_val, note, by_id, by_name)
  values (c, 'TAO', jsonb_strip_nulls(jsonb_build_object('src', v_src, 'po', nullif(v_po, ''), 'req_no', v_no, 'req_approver', v_ap,
                    'req_date', v_dt, 'req_file', v_fi, 'purpose', v_pu, 'proposal', p_proposal, 'origin', a.origin)),
          case when a.kind = 'F' then 'Lệnh F lấy nguồn của LSX gốc ' || a.origin end, auth.uid(), public.cfg_me());
  return jsonb_build_object('code', c, 'seq', n, 'yyyymm', ym, 'plant', a.plant, 'line', a.line, 'kind', a.kind, 'po', v_po,
                            'origin', a.origin, 'src', v_src);
end $$;

-- Dựng lại (0025): tạo LSX nguồn PO / PHIEU (và lệnh F) — cấp số ngay. Nguồn BLD phải qua đề xuất.
create or replace function public.lsx_create(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_need('data.t');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if not public.has_perm('import') then raise exception 'Bạn chưa được cấp quyền tạo / nhập lệnh sản xuất'; end if;
  return public.lsx_issue(p, null, auth.uid(), public.cfg_me());
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 5. Đề xuất LSX (nguồn chỉ đạo BLĐ)
-- ---------------------------------------------------------------------------------------------------------------------
-- p: {plant, line, kind L|M, order_name?, purpose (bắt buộc), note?}. Không cấp số.
create or replace function public.lsx_proposal_create(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare a record; s record; r public.lsx_proposal;
begin
  perform public.perm_need('data.t');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if not public.has_perm('import') then raise exception 'Bạn chưa được cấp quyền tạo / nhập lệnh sản xuất'; end if;
  if upper(public.v8_trim(p ->> 'kind')) = 'F' then raise exception 'Lệnh F không lập đề xuất: tạo lệnh F từ LSX gốc (lấy nguồn của LSX gốc)'; end if;
  select * into a from public.lsx_args(p);
  select * into s from public.lsx_src_args(p || jsonb_build_object('src', 'BLD'));
  insert into public.lsx_proposal (plant, line, kind, order_name, purpose, note, created_by, created_name)
  values (a.plant, a.line, a.kind, coalesce(public.v8_trim(p ->> 'order_name'), ''), s.purpose, nullif(public.v8_trim(p ->> 'note'), ''),
          auth.uid(), public.cfg_me())
  returning * into r;
  return to_jsonb(r) || jsonb_build_object('auto_note', 'Theo yêu cầu BLĐ');
end $$;

-- TP KH nhà máy đầu mối duyệt → phát hành LSX, cấp số STT lúc này. Người tạo LSX = người lập đề xuất.
create or replace function public.lsx_proposal_approve(p_id uuid, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r public.lsx_proposal; res jsonb;
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  select * into r from public.lsx_proposal x where x.id = p_id for update;
  if not found then raise exception 'Không tìm thấy đề xuất LSX'; end if;
  if not public.lsx_is_tpkh(r.plant) then
    raise exception 'Chỉ TP kế hoạch của nhà máy đầu mối % được duyệt đề xuất LSX này', r.plant;
  end if;
  if r.status <> 'CHO_DUYET' then
    raise exception 'Đề xuất này đã %, không duyệt lại', case r.status when 'DA_DUYET' then 'được duyệt (' || r.lsx_code || ')' else 'bị từ chối' end;
  end if;
  res := public.lsx_issue(jsonb_build_object('plant', r.plant, 'line', r.line, 'kind', r.kind, 'src', 'BLD', 'purpose', r.purpose,
                                             'order_name', r.order_name, 'note', r.note), r.id, r.created_by, r.created_name);
  update public.lsx_proposal x
     set status = 'DA_DUYET', decided_at = now(), decided_by = auth.uid(), decided_name = public.cfg_me(),
         decide_note = nullif(public.v8_trim(p_note), ''), lsx_code = res ->> 'code'
   where x.id = p_id;
  return res || jsonb_build_object('proposal', p_id);
end $$;

-- TP KH nhà máy đầu mối từ chối: bắt buộc lý do; không cấp số
create or replace function public.lsx_proposal_reject(p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r public.lsx_proposal; why text := public.v8_trim(p_reason);
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  select * into r from public.lsx_proposal x where x.id = p_id for update;
  if not found then raise exception 'Không tìm thấy đề xuất LSX'; end if;
  if not public.lsx_is_tpkh(r.plant) then
    raise exception 'Chỉ TP kế hoạch của nhà máy đầu mối % được từ chối đề xuất LSX này', r.plant;
  end if;
  if r.status <> 'CHO_DUYET' then raise exception 'Đề xuất này đã được xử lý, không từ chối được'; end if;
  if why = '' then raise exception 'Từ chối đề xuất phải ghi lý do'; end if;
  update public.lsx_proposal x
     set status = 'TU_CHOI', decided_at = now(), decided_by = auth.uid(), decided_name = public.cfg_me(), reject_reason = why
   where x.id = p_id
  returning * into r;
  return to_jsonb(r);
end $$;

create or replace function public.lsx_proposal_list(p_status text default null, p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (
    select x.*, public.lsx_is_tpkh(x.plant) as can_decide
      from public.lsx_proposal x
     where p_status is null or x.status = upper(public.v8_trim(p_status))
     order by x.created_at desc
     limit least(greatest(coalesce(p_limit, 200), 1), 500)) z), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 6. Gắn PO bổ sung (nguồn PHIEU / BLD) và lịch sử nguồn
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.lsx_attach_po(p_code text, p_po text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; v text := public.v8_trim(p_po);
begin
  perform public.perm_need('data.t');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if not public.has_perm('import') then raise exception 'Bạn chưa được cấp quyền tạo / nhập lệnh sản xuất'; end if;
  select * into x from public.lsx_plan z where z.code = public.lsx_norm(p_code) for update;
  if not found then raise exception 'Không tìm thấy LSX %', p_code; end if;
  if x.status = 'HUY' then raise exception 'LSX % đã hủy', x.code; end if;
  if x.src = 'PO' then raise exception 'LSX % có nguồn là PO khách hàng, không gắn PO bổ sung', x.code; end if;
  if v = '' then raise exception 'Thiếu số PO'; end if;
  if length(v) > 100 then raise exception 'PO tối đa 100 ký tự'; end if;
  if v = x.po then raise exception 'LSX % đã gắn PO %', x.code, v; end if;
  update public.lsx_plan z set po = v where z.code = x.code;
  insert into public.lsx_src_log (lsx_code, action, old_val, new_val, note, by_id, by_name)
  values (x.code, 'GAN_PO', jsonb_build_object('src', x.src, 'po', nullif(x.po, '')), jsonb_build_object('src', x.src, 'po', v),
          nullif(public.v8_trim(p_note), ''), auth.uid(), public.cfg_me());
  return jsonb_build_object('code', x.code, 'src', x.src, 'po', v, 'old_po', nullif(x.po, ''));
end $$;

create or replace function public.lsx_src_history(p_code text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return coalesce((select jsonb_agg(to_jsonb(l) order by l.at, l.id) from public.lsx_src_log l where l.lsx_code = public.lsx_norm(p_code)), '[]'::jsonb);
end $$;

-- Dựng lại (0025): thêm nguồn phát sinh (và người duyệt đề xuất với nguồn BLD)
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

do $$ declare f text; begin
  foreach f in array array['lsx_args(jsonb)', 'lsx_src_args(jsonb)', 'lsx_is_tpkh(text)', 'lsx_create(jsonb)', 'lsx_proposal_create(jsonb)',
                           'lsx_proposal_approve(uuid, text)', 'lsx_proposal_reject(uuid, text)', 'lsx_proposal_list(text, int)',
                           'lsx_attach_po(text, text, text)', 'lsx_src_history(text)', 'lsx_plan_list(text, int)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  revoke all on function public.lsx_issue(jsonb, uuid, uuid, text) from public, anon, authenticated;
end $$;

notify pgrst, 'reload schema';
$m0027$;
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
