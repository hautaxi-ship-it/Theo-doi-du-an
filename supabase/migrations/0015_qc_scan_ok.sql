-- =====================================================================
-- 0015_qc_scan_ok · xác nhận đạt từ Scan kiểm tra + cấu hình Hạng mục LSX
-- Chạy sau 0014_v20_quyen.sql. Một giao dịch, chạy lại an toàn.
-- =====================================================================
do $mig$
declare v text := '0015'; nm text := 'qc_scan_ok'; old text;
  b text := $m0015$
do $$ begin
  if to_regprocedure('public.qc_lot_ok(jsonb,text)') is null or to_regprocedure('public.qc_can_edit(text)') is null then
    raise exception 'Chưa chạy các migration QC (0012_qc / 0013_v19).';
  end if;
end $$;

insert into public.app_settings (key, value, updated_at)
values ('lsx_categories', jsonb_build_object('list', '[]'::jsonb), now())
on conflict (key) do nothing;

-- Scan một chi tiết sẽ xác nhận lô chờ mới nhất có chứa chi tiết đó ở công đoạn đang chọn.
-- Ghi nhận vẫn đi qua qc_lot_ok để dùng chung quyền và lịch sử QC hiện có.
create or replace function public.qc_lot_ok_item(p_item uuid, p_stage text, p_note text default null)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare v_uid uuid; v_at timestamptz; v_result jsonb;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_item is null or nullif(public.v8_trim(p_stage), '') is null then raise exception 'Thiếu chi tiết hoặc công đoạn'; end if;
  if not public.qc_can_edit(p_stage) then
    raise exception 'Chỉ QC được phân công công đoạn % hoặc quản trị viên mới được ghi đạt', p_stage;
  end if;

  select p.user_id, p.created_at into v_uid, v_at
    from public.progress p
   where p.item_id = p_item and p.stage = p_stage and p.qty > 0 and p.user_id is not null
     and not exists (select 1 from public.qc_log g where g.at = p.created_at and g.by = p.user_id)
     and not exists (select 1 from public.qc_lot l where l.stage = p.stage and l.uid = p.user_id and l.at = p.created_at)
   order by p.created_at desc, p.id desc
   limit 1;

  if not found then
    if exists (
      select 1 from public.progress p join public.qc_lot l
        on l.stage = p.stage and l.uid = p.user_id and l.at = p.created_at
       where p.item_id = p_item and p.stage = p_stage and p.qty > 0
    ) then
      return jsonb_build_object('ok', true, 'already', true, 'n', 0, 'dup', 1);
    end if;
    raise exception 'Không có lô chờ kiểm cho chi tiết này ở công đoạn %', p_stage;
  end if;

  v_result := public.qc_lot_ok(
    jsonb_build_array(jsonb_build_object('stage', p_stage, 'uid', v_uid, 'at', v_at)),
    coalesce(p_note, 'Scan kiểm tra')
  );
  return v_result || jsonb_build_object('already', coalesce((v_result ->> 'dup')::int, 0) > 0);
end $$;

revoke all on function public.qc_lot_ok_item(uuid,text,text) from public, anon;
grant execute on function public.qc_lot_ok_item(uuid,text,text) to authenticated;
$m0015$;
begin
  if to_regclass('public.app_migrations') is null then
    raise exception 'Chưa có bảng app_migrations: chạy migration baseline trước';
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