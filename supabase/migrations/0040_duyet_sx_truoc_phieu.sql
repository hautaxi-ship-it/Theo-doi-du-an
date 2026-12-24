-- =====================================================================
-- 0040_duyet_sx_truoc_phieu.sql · Bổ sung Mốc 5
--  1. Quản trị viên được duyệt thay (công tắc trong Thiết lập, mặc định BẬT), kể cả mục do mình lập
--  2. Chặn quét cả LSX Nháp / Chờ duyệt; TP kế hoạch "Cho phép sản xuất trước" từng LSX
--  3. Tệp đính kèm Phiếu yêu cầu BLĐ (bucket riêng tư "dh", đường dẫn lsx/<mã>/…)
-- Chạy lại được nhiều lần. Không sửa file 0000–0039.
-- =====================================================================
do $m$
begin
if not exists (select 1 from public.app_migrations where version = '0039') then raise exception 'Chạy 0039 trước'; end if;
end $m$;

-- 1. Quản trị viên duyệt thay ------------------------------------------------------------------------------------------
insert into public.app_settings (key, value, updated_at) values ('qtv_duyet', '{"on": true}', now()) on conflict (key) do nothing;

create or replace function public.qtv_duyet() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() and coalesce((select (value ->> 'on')::boolean from public.app_settings where key = 'qtv_duyet'), true)
$$;
-- tên ghi vào chỗ "người duyệt" và phần ghi thêm trong nhật ký
create or replace function public.duyet_ten() returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select case when public.is_admin() then 'Quản trị viên – ' else '' end || public.cfg_me()
$$;
create or replace function public.duyet_ghi(p_viec text default 'Duyệt') returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select case when public.is_admin() then ' · ' || p_viec || ' bởi Quản trị viên – ' || public.cfg_me() else '' end
$$;
-- phần ghi thêm có thể đứng một mình: bỏ dấu nối ở đầu
create or replace function public.lsx_log_add(p_code text, p_action text, p_detail text) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.lsx_log (lsx_code, action, detail, by_id, by_name)
  values (p_code, p_action, regexp_replace(p_detail, '^ · ', ''), auth.uid(), public.cfg_me())
$$;
create or replace function public.lsx_is_tpkh(p_plant text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.qtv_duyet() or exists (select 1 from public.profiles p where p.id = auth.uid() and p.io_title = 'TP_KH' and p.plant = p_plant
                    and not coalesce(p.locked, false) and not p.must_change_pw)
$$;
create or replace function public.qtv_duyet_get() returns boolean
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_admin();
  return coalesce((select (value ->> 'on')::boolean from public.app_settings where key = 'qtv_duyet'), true);
end $$;
create or replace function public.qtv_duyet_put(p_on boolean) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_admin();
  if p_on is null then raise exception 'Thiếu giá trị'; end if;
  update public.app_settings set value = jsonb_build_object('on', p_on), updated_at = now() where key = 'qtv_duyet';
end $$;

-- 2. Cho phép sản xuất trước -------------------------------------------------------------------------------------------
alter table public.lsx_plan add column if not exists sx_truoc boolean not null default false;
alter table public.lsx_plan add column if not exists sx_truoc_name text;
alter table public.lsx_plan add column if not exists sx_truoc_at timestamptz;

create or replace function public.lsx_sx_truoc(p_code text, p_on boolean, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; why text := public.v8_trim(p_note);
begin
  perform public.lsx_need('lsx.duyet');
  x := public.lsx_lay(p_code);
  if not public.lsx_is_tpkh(x.plant) then raise exception 'Chỉ TP kế hoạch của nhà máy đầu mối % được cho phép sản xuất trước', x.plant; end if;
  if x.duyet = 'PHAT_HANH' or x.status <> 'DANG_CHAY' then raise exception 'Chỉ áp dụng cho LSX đang ở Nháp hoặc Chờ duyệt'; end if;
  if (auth.uid() is not distinct from x.submitted_by or auth.uid() is not distinct from x.created_by) and not public.qtv_duyet() then
    raise exception 'Không được tự cho phép với LSX do chính mình lập hoặc trình';
  end if;
  if p_on is null or p_on = x.sx_truoc then return jsonb_build_object('code', x.code); end if;
  update public.lsx_plan set sx_truoc = p_on, sx_truoc_name = case when p_on then public.duyet_ten() end,
         sx_truoc_at = case when p_on then now() end where code = x.code;
  perform public.lsx_log_add(x.code, case when p_on then 'SX_TRUOC' else 'BO_SX_TRUOC' end, coalesce(why, '') || public.duyet_ghi());
  return jsonb_build_object('code', x.code);
end $$;

-- 3. Tệp Phiếu yêu cầu BLĐ ---------------------------------------------------------------------------------------------
create table if not exists public.lsx_file (
  id         bigint generated always as identity primary key,
  lsx_code   text not null references public.lsx_plan(code) on update cascade on delete cascade,
  path       text not null unique,
  name       text not null,
  mime       text, size bigint,
  created_at timestamptz not null default now(), created_by uuid, created_name text
);
create index if not exists lsx_file_i on public.lsx_file (lsx_code);
alter table public.lsx_file enable row level security;
revoke all on public.lsx_file from public, anon, authenticated;

create or replace function public.lsx_obj_ok(p_name text, p_ghi boolean) returns boolean
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m text[] := regexp_match(p_name, '^lsx/([A-Z0-9-]{8,60})/[A-Za-z0-9-]{8,60}\.(pdf|jpg|jpeg|png|xlsx|docx)$'); x public.lsx_plan;
begin
  if m is null or not public.is_active() then return false; end if;
  select * into x from public.lsx_plan where code = m[1];
  if not found or not public.nm_ok(x.plant) then return false; end if;
  if not p_ghi then return public.can_do('lsx.x'); end if;
  return x.src = 'PHIEU' and x.status <> 'HUY' and public.can_do('lsx.tao');
end $$;
-- xóa tệp: chỉ khi LSX chưa phát hành, người tải lên hoặc quản trị viên (quản trị viên xóa được cả sau phát hành)
create or replace function public.lsx_file_xoa_duoc(f public.lsx_file, x public.lsx_plan) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_admin() or (x.duyet <> 'PHAT_HANH' and public.can_do('lsx.tao') and f.created_by is not distinct from auth.uid())
$$;
create or replace function public.dh_obj_read(p_name text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select case when p_name like 'lsx/%' then public.lsx_obj_ok(p_name, false) or public.is_admin() else public.is_active() and public.can_do('po.x') end
$$;
create or replace function public.dh_obj_del(p_name text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select (public.is_admin() or case when p_name like 'lsx/%' then public.lsx_obj_ok(p_name, true) else public.dh_obj_write(p_name) end)
     and not exists (select 1 from public.dh_file f where f.path = p_name)
     and not exists (select 1 from public.lsx_file f where f.path = p_name)
$$;
drop policy if exists "dh them lsx" on storage.objects;
create policy "dh them lsx" on storage.objects for insert to authenticated with check (bucket_id = 'dh' and public.lsx_obj_ok(name, true));

create or replace function public.lsx_file_add(p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; pth text := p ->> 'path'; nmx text := left(public.v8_trim(p ->> 'name'), 200); meta jsonb; cfg jsonb;
begin
  perform public.lsx_need('lsx.tao');
  x := public.lsx_lay(p ->> 'code');
  if pth is null or not public.lsx_obj_ok(pth, true) or split_part(pth, '/', 2) <> x.code then raise exception 'Không thêm được tệp cho LSX % (chỉ LSX nguồn Phiếu yêu cầu BLĐ, chưa hủy)', x.code; end if;
  select metadata into meta from storage.objects where bucket_id = 'dh' and name = pth;
  if not found then raise exception 'Chưa thấy tệp trên máy chủ, tải lên lại'; end if;
  cfg := (select value from public.app_settings where key = 'dh_files');
  if coalesce((meta ->> 'size')::bigint, 0) > (cfg ->> 'max_mb')::bigint * 1048576 then raise exception 'Tệp quá % MB', cfg ->> 'max_mb'; end if;
  insert into public.lsx_file (lsx_code, path, name, mime, size, created_by, created_name)
  values (x.code, pth, coalesce(nullif(nmx, ''), split_part(pth, '/', 3)), meta ->> 'mimetype', (meta ->> 'size')::bigint, auth.uid(), public.cfg_me());
  perform public.lsx_log_add(x.code, 'THEM_TEP', nmx);
end $$;
create or replace function public.lsx_file_del(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare f public.lsx_file; x public.lsx_plan;
begin
  perform public.lsx_need('lsx.x');
  select * into f from public.lsx_file where id = p_id for update;
  if not found then raise exception 'Không tìm thấy tệp'; end if;
  x := public.lsx_lay(f.lsx_code);
  if not public.lsx_file_xoa_duoc(f, x) then raise exception 'Không xóa được: LSX đã phát hành hoặc tệp do người khác tải lên'; end if;
  delete from public.lsx_file where id = p_id;
  perform public.lsx_log_add(x.code, 'XOA_TEP', f.name);
  return jsonb_build_object('path', f.path);
end $$;
-- giới hạn tệp cho người lập LSX (không cần quyền đơn hàng)
create or replace function public.lsx_file_cfg() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('lsx.x');
  return (select value from public.app_settings where key = 'dh_files');
end $$;

-- dọn demo: trả thêm đường dẫn tệp của LSX demo để trình duyệt xóa khỏi kho
create or replace function public.demo_purge() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r jsonb; tep jsonb;
begin
  tep := coalesce((select jsonb_agg(f.path) from public.lsx_file f join public.lsx_plan x on x.code = f.lsx_code where x.is_demo), '[]'::jsonb);
  r := public.demo_purge_0034();
  delete from public.stage_std where is_demo;
  delete from public.stage_cap where is_demo;
  return r || jsonb_build_object('files', coalesce(r -> 'files', '[]'::jsonb) || tep);
end $$;

-- 4. Hàm dựng lại (bản mới nhất + quyền Quản trị viên duyệt thay) -------------------------------------------------------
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
  if r.created_by is not distinct from auth.uid() and not public.qtv_duyet() then
    raise exception 'Không được tự duyệt đề xuất LSX do chính mình lập — nhờ TP kế hoạch khác của nhà máy % duyệt', r.plant;
  end if;
  res := public.lsx_issue(jsonb_build_object('plant', r.plant, 'line', r.line, 'kind', r.kind, 'src', 'BLD', 'purpose', r.purpose,
                                             'order_name', r.order_name, 'note', r.note), r.id, r.created_by, r.created_name);
  update public.lsx_proposal x
     set status = 'DA_DUYET', decided_at = now(), decided_by = auth.uid(), decided_name = public.duyet_ten(),
         decide_note = nullif(public.v8_trim(p_note), ''), lsx_code = res ->> 'code'
   where x.id = p_id;
  perform public.lsx_log_add(res ->> 'code', 'DUYET', 'Duyệt đề xuất' || public.duyet_ghi());
  return res || jsonb_build_object('proposal', p_id);
end $$;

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
     set status = 'TU_CHOI', decided_at = now(), decided_by = auth.uid(), decided_name = public.duyet_ten(), reject_reason = why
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
    select x.*, public.lsx_is_tpkh(x.plant) as can_decide,
           (public.lsx_is_tpkh(x.plant) and x.status = 'CHO_DUYET' and (x.created_by is distinct from auth.uid() or public.qtv_duyet())) as can_approve,
           (x.created_by is not distinct from auth.uid()) as mine
      from public.lsx_proposal x
     where p_status is null or x.status = upper(public.v8_trim(p_status))
     order by x.created_at desc
     limit least(greatest(coalesce(p_limit, 200), 1), 500)) z), '[]'::jsonb);
end $$;

create or replace function public.lsx_tao_chk() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.nm_ok(new.plant) then raise exception 'Bạn không lập được LSX của nhà máy %', new.plant; end if;
  if new.proposal_id is not null then
    new.duyet := 'PHAT_HANH'; new.approved_by := auth.uid(); new.approved_name := public.duyet_ten(); new.approved_at := now();
  end if;
  return new;
end $$;

create or replace function public.lsx_duyet(p_code text, p_ok boolean, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; why text := public.v8_trim(p_reason);
begin
  perform public.lsx_need('lsx.duyet');
  x := public.lsx_lay(p_code);
  if x.duyet <> 'CHO_DUYET' or x.status <> 'DANG_CHAY' then raise exception 'LSX % không ở trạng thái chờ duyệt', x.code; end if;
  if not public.lsx_is_tpkh(x.plant) then raise exception 'Chỉ TP kế hoạch của nhà máy đầu mối % được duyệt LSX này', x.plant; end if;
  if (auth.uid() is not distinct from x.submitted_by or auth.uid() is not distinct from x.created_by) and not public.qtv_duyet() then
    raise exception 'Không được tự duyệt LSX do chính mình lập hoặc trình';
  end if;
  if p_ok then
    update public.lsx_plan set duyet = 'PHAT_HANH', approved_by = auth.uid(), approved_name = public.duyet_ten(), approved_at = now() where code = x.code;
    perform public.lsx_log_add(x.code, 'DUYET', 'Duyệt phát hành' || public.duyet_ghi() || coalesce(': ' || nullif(why, ''), ''));
  else
    if why = '' then raise exception 'Từ chối thì bắt buộc ghi lý do'; end if;
    update public.lsx_plan set duyet = 'NHAP', reject_reason = why where code = x.code;
    perform public.lsx_log_add(x.code, 'TU_CHOI', why || public.duyet_ghi());
  end if;
  return jsonb_build_object('code', x.code);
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
  if q.requested_by is not distinct from auth.uid() and not public.qtv_duyet() then raise exception 'Không được tự duyệt đề nghị do chính mình lập'; end if;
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
         decided_name = public.duyet_ten(), decided_at = now(), decide_note = nullif(why, '') where id = p_id;
  perform public.lsx_log_add(x.code, case when p_ok then 'DUYET_' else 'TU_CHOI_' end || q.kind, why || public.duyet_ghi());
  return jsonb_build_object('code', x.code);
end $$;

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
                 and ((x.created_by is distinct from auth.uid() and x.submitted_by is distinct from auth.uid()) or public.qtv_duyet()),
    'sx_truoc', x.sx_truoc, 'sx_truoc_name', x.sx_truoc_name, 'sx_truoc_at', x.sx_truoc_at,
    'can_sx_truoc', x.duyet <> 'PHAT_HANH' and x.status = 'DANG_CHAY' and public.can_do('lsx.duyet') and public.lsx_is_tpkh(x.plant)
                    and ((x.created_by is distinct from auth.uid() and x.submitted_by is distinct from auth.uid()) or public.qtv_duyet()),
    'co_l', x.kind = 'M' and exists (select 1 from public.lsx_plan z where z.origin_code = x.code and z.kind = 'L' and z.status <> 'HUY'));
end $$;

create or replace function public.lsx_req_row(q public.lsx_request) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select to_jsonb(q) - 'requested_by' - 'decided_by' || jsonb_build_object('plant', x.plant, 'order_name', x.order_name, 'lsx_status', x.status,
    'mine', q.requested_by is not distinct from auth.uid(),
    'can_duyet', q.status = 'CHO_DUYET' and public.can_do('lsx.duyet') and public.lsx_is_tpkh(x.plant) and (q.requested_by is distinct from auth.uid() or public.qtv_duyet()))
    from public.lsx_plan x where x.code = q.lsx_code
$$;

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
          'can_duyet', d.status = 'CHO_DUYET' and public.lsx_is_tpkh(d.plant) and (d.created_by is distinct from auth.uid() or public.qtv_duyet())) order by d.created_at desc)
        from public.lsx_proposal d where d.plant = any(nm)), '[]'::jsonb),
    'de_nghi', coalesce((select jsonb_agg(public.lsx_req_row(q) order by q.requested_at desc)
        from public.lsx_request q join public.lsx_plan x on x.code = q.lsx_code where x.plant = any(nm)), '[]'::jsonb));
end $$;

create or replace function public.lsx_cho() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not public.can_do('lsx.x') then return jsonb_build_object('de_xuat', 0, 'dung_huy', 0); end if;
  return jsonb_build_object(
    'de_xuat', (select count(*) from public.lsx_proposal d where d.status = 'CHO_DUYET' and public.lsx_is_tpkh(d.plant) and (d.created_by is distinct from auth.uid() or public.qtv_duyet()))
             + (select count(*) from public.lsx_plan x where x.duyet = 'CHO_DUYET' and x.status = 'DANG_CHAY' and public.lsx_is_tpkh(x.plant)
                   and ((x.created_by is distinct from auth.uid() and x.submitted_by is distinct from auth.uid()) or public.qtv_duyet())),
    'dung_huy', (select count(*) from public.lsx_request q join public.lsx_plan x on x.code = q.lsx_code
                  where q.status = 'CHO_DUYET' and public.lsx_is_tpkh(x.plant) and (q.requested_by is distinct from auth.uid() or public.qtv_duyet())));
end $$;

create or replace function public.lsx_dung_chan() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare y public.lsx_plan;
begin
  if new.qty <= 0 then return new; end if;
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
    'files', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'path', f.path, 'name', f.name, 'size', f.size, 'at', f.created_at,
          'by_name', f.created_name, 'xoa', public.lsx_file_xoa_duoc(f, x)) order by f.id) from public.lsx_file f where f.lsx_code = x.code), '[]'::jsonb),
    'them_file', x.src = 'PHIEU' and x.status <> 'HUY' and public.can_do('lsx.tao'),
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

create or replace function public.bb_can_duyet(p_plant text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_active() and (
    public.qtv_duyet() or
    (coalesce((select (value ->> 'duyet_tp_kh')::boolean from public.app_settings where key = 'bbgh_khach_ky'), true) and public.lsx_is_tpkh(p_plant))
    or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role <> 'admin' and jsonb_typeof(p.perms -> 'r') = 'array'
                 and (p.perms -> 'r') ? 'bbgh.duyet'))
$$;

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
    if not (public.bb_can_kt() or public.qtv_duyet()) then raise exception 'Bạn không được kiểm tra BBGH giao khách'; end if;
    if n.status <> 'CHO_KT' then raise exception 'BBGH này không ở bước chờ kiểm tra'; end if;
  elsif s = 'DUYET' then
    if not public.bb_can_duyet(x.plant) then raise exception 'Chỉ TP kế hoạch nhà máy đầu mối % (hoặc chức vụ được cấp quyền duyệt) được duyệt BBGH này', x.plant; end if;
    if n.status <> 'CHO_DUYET' then raise exception 'BBGH này không ở bước chờ duyệt (phải kiểm tra trước)'; end if;
  else raise exception 'Bước không hợp lệ';
  end if;
  if n.created_by is not distinct from auth.uid() and not public.qtv_duyet() then raise exception 'Người lập không được tự kiểm tra / duyệt BBGH của mình'; end if;
  if not coalesce(p_ok, false) then
    if why = '' then raise exception 'Từ chối phải ghi lý do'; end if;
    update public.bb_note set status = 'TRA_LAI', reject_reason = why where id = p_id;
    perform public.dh_log_add('bb', p_id, case s when 'KT' then 'Kiểm tra: trả lại' else 'Duyệt: trả lại' end, why || public.duyet_ghi());
  elsif s = 'KT' then
    update public.bb_note set status = 'CHO_DUYET', checked_at = now(), checked_by = auth.uid(), checked_name = public.duyet_ten() where id = p_id;
    perform public.dh_log_add('bb', p_id, 'Đã kiểm tra', ltrim(public.duyet_ghi('Kiểm tra'), ' ·'));
  else
    if x.status_manual is not null then raise exception 'PO đang tạm dừng hoặc đã hủy'; end if;
    update public.bb_note set status = 'DA_DUYET', approved_at = now(), approved_by = auth.uid(), approved_name = public.duyet_ten() where id = p_id;
    perform public.dh_log_add('bb', p_id, 'Đã duyệt', ltrim(public.duyet_ghi(), ' ·'));
    perform public.dh_log_add('po', n.po_id, 'Đã giao theo BBGH', n.doc_no);
  end if;
end $$;

create or replace function public.bb_row(n public.bb_note) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', n.id, 'doc_no', n.doc_no, 'status', n.status, 'deliver_date', n.deliver_date, 'note', n.note,
    'po_id', n.po_id, 'po_no', p.po_no, 'plant', p.plant, 'customer_name', k.name, 'customer_id', k.id, 'node_id', k.node_id,
    'truck_no', n.truck_no, 'driver', n.driver, 'receiver', n.receiver, 'place', n.place,
    'n_files', (select count(*) from public.dh_file f where f.ent = 'bb' and f.ent_id = n.id),
    'items', coalesce((select jsonb_agg(jsonb_build_object('name', l.name, 'unit', l.unit, 'qty', bl.qty) order by l.seq)
        from public.bb_note_line bl join public.po_line l on l.id = bl.po_line_id where bl.note_id = n.id), '[]'::jsonb), 'delivery_id', n.delivery_id, 'batch_no', d.no, 'batch_due', d.due,
    'reject_reason', n.reject_reason, 'created_name', n.created_name, 'created_at', n.created_at, 'checked_name', n.checked_name,
    'checked_at', n.checked_at, 'approved_name', n.approved_name, 'approved_at', n.approved_at,
    'qty', (select sum(qty) from public.bb_note_line where note_id = n.id),
    'mine', n.created_by is not distinct from auth.uid(),
    'can_check', n.status = 'CHO_KT' and (public.bb_can_kt() or public.qtv_duyet()) and (n.created_by is distinct from auth.uid() or public.qtv_duyet()),
    'can_approve', n.status = 'CHO_DUYET' and public.bb_can_duyet(p.plant) and (n.created_by is distinct from auth.uid() or public.qtv_duyet()),
    'can_edit', n.status in ('NHAP', 'CHO_KT', 'TRA_LAI') and public.can_do('bbgh.lap') and (n.created_by is not distinct from auth.uid() or public.is_admin()))
    from public.po p join public.customer k on k.id = p.customer_id join public.po_delivery d on d.id = n.delivery_id
   where p.id = n.po_id
$$;

create or replace function public.bbgh_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := (p ->> 'id')::bigint; old public.bb_note; d public.po_delivery; x public.po; e jsonb; l public.po_line;
        q numeric; conlai numeric; plan_ numeric; no_ text := public.v8_trim(p ->> 'doc_no'); dd date;
        nhap boolean := coalesce((p ->> 'draft')::boolean, false); st text;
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
    if old.status not in ('NHAP', 'CHO_KT', 'TRA_LAI') then raise exception 'BBGH đã qua kiểm tra / đã duyệt, không sửa được'; end if;
    if old.created_by is distinct from auth.uid() and not public.is_admin() then raise exception 'Chỉ người lập được sửa BBGH'; end if;
    if old.po_id <> x.id then raise exception 'Không đổi PO của BBGH đã lập'; end if;
  end if;
  if exists (select 1 from public.bb_note n where n.kind = 'KHACH' and n.status <> 'HUY' and lower(btrim(n.doc_no)) = lower(no_) and n.id is distinct from v_id) then
    raise exception 'Số chứng từ “%” đã có', no_;
  end if;
  -- biên bản đang chờ kiểm tra không quay về nháp
  st := case when nhap and coalesce(old.status, 'NHAP') in ('NHAP', 'TRA_LAI') then 'NHAP' else 'CHO_KT' end;
  if v_id is null then
    insert into public.bb_note (status, doc_no, po_id, delivery_id, deliver_date, note, created_by, created_name)
    values (st, no_, x.id, d.id, dd, nullif(public.v8_trim(p ->> 'note'), ''), auth.uid(), public.cfg_me()) returning id into v_id;
    perform public.dh_log_add('bb', v_id, case st when 'NHAP' then 'Lưu nháp' else 'Lập BBGH, gửi kiểm tra' end, no_);
  else
    update public.bb_note set doc_no = no_, delivery_id = d.id, deliver_date = dd, note = nullif(public.v8_trim(p ->> 'note'), ''),
           status = st, reject_reason = null, checked_at = null, checked_by = null, checked_name = null where id = v_id;
    delete from public.bb_note_line where note_id = v_id;
    perform public.dh_log_add('bb', v_id, case when st = 'NHAP' then 'Lưu nháp' when old.status = 'CHO_KT' then 'Sửa' else 'Gửi kiểm tra' end, no_);
  end if;
  update public.bb_note set truck_no = nullif(public.v8_trim(p ->> 'truck_no'), ''), driver = nullif(public.v8_trim(p ->> 'driver'), ''),
         receiver = nullif(public.v8_trim(p ->> 'receiver'), ''), place = nullif(public.v8_trim(p ->> 'place'), '') where id = v_id;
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
  if st <> 'NHAP' and not exists (select 1 from public.bb_note_line where note_id = v_id) then raise exception 'BBGH chưa có số lượng giao'; end if;
  if (select count(*) <> count(distinct po_line_id) from public.bb_note_line where note_id = v_id) then raise exception 'Hạng mục bị lặp'; end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function public.bbgh_cancel(p_id bigint) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare n public.bb_note;
begin
  perform public.dh_need('bbgh.lap');
  select * into n from public.bb_note where id = p_id and kind = 'KHACH' for update;
  if not found then raise exception 'Không tìm thấy BBGH'; end if;
  if n.status = 'DA_DUYET' then raise exception 'BBGH đã duyệt thì khóa, không hủy được'; end if;
  if n.created_by is distinct from auth.uid() and not public.is_admin() then raise exception 'Chỉ người lập được hủy BBGH'; end if;
  update public.bb_note set status = 'HUY' where id = p_id;
  perform public.dh_log_add('bb', p_id, 'Hủy BBGH');
end $$;

create or replace function public.bbgh_list(p_status text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.dh_need('bbgh.x');
  return coalesce((select jsonb_agg(public.bb_row(n) order by n.id desc) from public.bb_note n
                    where n.kind = 'KHACH' and public.nm_ok(public.dh_nm_cua('po', n.po_id)) and (n.status <> 'NHAP' or n.created_by is not distinct from auth.uid() or public.is_admin()) and (coalesce(p_status, '') = '' or n.status = p_status)), '[]'::jsonb);
end $$;

-- 5. Quyền gọi ---------------------------------------------------------------------------------------------------------
do $g$
declare f regprocedure;
  noi_bo text[] := array['qtv_duyet', 'duyet_ten', 'duyet_ghi', 'lsx_file_xoa_duoc'];
  goi text[] := array['qtv_duyet_get', 'qtv_duyet_put', 'lsx_sx_truoc', 'lsx_file_add', 'lsx_file_del', 'lsx_file_cfg', 'lsx_obj_ok'];
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(noi_bo || goi) loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(goi) loop
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;
revoke all on function public.demo_purge() from public, anon, authenticated;

insert into public.app_migrations (version, name) values ('0040', 'duyet_sx_truoc_phieu') on conflict (version) do nothing;
notify pgrst, 'reload schema';
