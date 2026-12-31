-- =====================================================================
-- 0066 · Mốc 5B phần 5: DUYỆT KẾ HOẠCH 3 bước (đặc tả D.3, D.4)
--  CV lập (kh.lap) → TBP kế hoạch kiểm tra (kh.kiem_tra) → TP kế hoạch duyệt (kh.duyet), cùng nhà máy đầu mối.
--  Duyệt kế hoạch đề xuất (chi tiết) = chụp KẾ HOẠCH GỐC (kh_goc, không sửa). Điều chỉnh sau đó phải ghi lý do và đi lại đủ 3 bước.
-- =====================================================================
do $mig$
declare v text := '0066'; nm_ text := 'duyet_ke_hoach'; d text; r text[]; them text[]; k text;
  cu text := '(''kh.lap'', ''Kế hoạch giai đoạn · Lập'')';
  b text := $m0066$
alter table public.kh_lsx add column if not exists duyet text not null default 'NHAP';
alter table public.kh_lsx drop constraint if exists kh_lsx_duyet_check;
alter table public.kh_lsx add constraint kh_lsx_duyet_check check (duyet in ('NHAP', 'CHO_KT', 'CHO_DUYET', 'DA_DUYET'));
alter table public.kh_lsx add column if not exists gui_by uuid;
alter table public.kh_lsx add column if not exists gui_ten text;
alter table public.kh_lsx add column if not exists gui_luc timestamptz;
alter table public.kh_lsx add column if not exists ktra_ten text;
alter table public.kh_lsx add column if not exists ktra_luc timestamptz;
alter table public.kh_lsx add column if not exists dy_ten text;
alter table public.kh_lsx add column if not exists dy_luc timestamptz;
alter table public.kh_lsx add column if not exists tu_choi text;
alter table public.kh_lsx add column if not exists ly_do_dc text;

create table if not exists public.kh_goc (
  lsx_code text not null references public.lsx_plan (code) on update cascade on delete cascade,
  lan int not null, chup jsonb not null, ly_do text,
  gui_ten text, ktra_ten text, dy_ten text, dy_luc timestamptz not null default now(),
  primary key (lsx_code, lan));
alter table public.kh_goc enable row level security;
revoke all on public.kh_goc from anon, authenticated;
create or replace function public.kh_goc_khoa() returns trigger language plpgsql as $$
begin
  if new.chup is distinct from old.chup or new.lan <> old.lan then raise exception 'Kế hoạch gốc không sửa được'; end if;
  return new;
end $$;
drop trigger if exists kh_goc_khoa on public.kh_goc;
create trigger kh_goc_khoa before update on public.kh_goc for each row execute function public.kh_goc_khoa();

create or replace function public.kh_is_tbp(p_plant text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.qtv_duyet() or exists (select 1 from public.profiles p where p.id = auth.uid() and p.io_title = 'TBP_KH' and p.plant = p_plant
                    and not coalesce(p.locked, false) and not p.must_change_pw)
$$;

-- phần “duyệt” trả kèm kh_so_bo
create or replace function public.kh_duyet_tt(x public.lsx_plan, k public.kh_lsx) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with g as (select * from public.kh_goc where lsx_code = x.code)
  select jsonb_build_object(
    'duyet', jsonb_build_object(
      'tt', case when k.lsx_code is null then 'CHUA_CO'
                 when k.duyet in ('CHO_KT', 'CHO_DUYET') then k.duyet
                 when k.duyet = 'DA_DUYET' then case when k.trang_thai = 'DE_XUAT' then 'DA_DUYET' else 'SO_BO_DUYET' end
                 when exists (select 1 from g) then 'DIEU_CHINH' else k.trang_thai end,
      'co_goc', exists (select 1 from g), 'lan', (select max(lan) from g),
      'gui_ten', k.gui_ten, 'gui_luc', k.gui_luc, 'ktra_ten', k.ktra_ten, 'ktra_luc', k.ktra_luc, 'dy_ten', k.dy_ten, 'dy_luc', k.dy_luc,
      'tu_choi', k.tu_choi, 'ly_do_dc', k.ly_do_dc,
      'duoc_gui', k.lsx_code is not null and k.duyet = 'NHAP' and public.can_do('kh.lap'),
      'duoc_xu_ly', (k.duyet = 'CHO_KT' and public.can_do('kh.kiem_tra') and public.kh_is_tbp(x.plant)
                     or k.duyet = 'CHO_DUYET' and public.can_do('kh.duyet') and public.lsx_is_tpkh(x.plant))
                    and (k.gui_by is distinct from auth.uid() or public.qtv_duyet())),
    -- ngày theo kế hoạch gốc (bản duyệt đầu tiên)
    'goc', (select g.chup -> 'gd' from g order by g.lan limit 1))
$$;

create or replace function public.kh_duyet_gui(p_code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare x public.lsx_plan; k public.kh_lsx;
begin
  perform public.lsx_need('kh.lap');
  x := public.kh_lsx_nap(p_code);
  select * into k from public.kh_lsx where lsx_code = x.code for update;
  if not found then raise exception 'LSX % chưa lưu kế hoạch', x.code; end if;
  if k.duyet <> 'NHAP' then raise exception 'Kế hoạch đã gửi hoặc đã duyệt'; end if;
  if x.status in ('HUY', 'HOAN_THANH') then raise exception 'LSX % đã hủy hoặc hoàn thành', x.code; end if;
  if exists (select 1 from public.kh_goc where lsx_code = x.code) and coalesce(k.ly_do_dc, '') = '' then raise exception 'Điều chỉnh kế hoạch gốc phải ghi lý do'; end if;
  update public.kh_lsx set duyet = 'CHO_KT', gui_by = auth.uid(), gui_ten = public.duyet_ten(), gui_luc = now(),
         ktra_ten = null, ktra_luc = null, dy_ten = null, dy_luc = null, tu_choi = null where lsx_code = x.code;
  perform public.lsx_log_add(x.code, 'KH_GUI', 'Gửi kiểm tra kế hoạch' || coalesce(' (điều chỉnh: ' || k.ly_do_dc || ')', ''));
  return public.kh_so_bo(x.code);
end $$;

-- p_buoc = bước người dùng đang thấy (CHO_KT / CHO_DUYET), tránh bấm nhầm khi người khác vừa xử lý
create or replace function public.kh_duyet_xu_ly(p_code text, p_buoc text, p_ok boolean, p_ly_do text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare x public.lsx_plan; k public.kh_lsx; why text := public.v8_trim(p_ly_do); n int;
begin
  perform public.lsx_need(case when p_buoc = 'CHO_KT' then 'kh.kiem_tra' else 'kh.duyet' end);
  x := public.kh_lsx_nap(p_code);
  select * into k from public.kh_lsx where lsx_code = x.code for update;
  if not found or p_buoc not in ('CHO_KT', 'CHO_DUYET') or k.duyet <> p_buoc then raise exception 'Kế hoạch không còn ở bước này, tải lại trang'; end if;
  if x.status in ('HUY', 'HOAN_THANH') then raise exception 'LSX % đã hủy hoặc hoàn thành', x.code; end if;
  if p_buoc = 'CHO_KT' and not public.kh_is_tbp(x.plant) then raise exception 'Chỉ Trưởng bộ phận kế hoạch của nhà máy % được kiểm tra kế hoạch này', x.plant; end if;
  if p_buoc = 'CHO_DUYET' and not public.lsx_is_tpkh(x.plant) then raise exception 'Chỉ TP kế hoạch của nhà máy % được duyệt kế hoạch này', x.plant; end if;
  if k.gui_by is not distinct from auth.uid() and not public.qtv_duyet() then raise exception 'Không được tự kiểm tra hoặc duyệt kế hoạch do mình gửi'; end if;
  if not p_ok then
    if why = '' then raise exception 'Từ chối thì bắt buộc ghi lý do'; end if;
    update public.kh_lsx set duyet = 'NHAP', tu_choi = public.duyet_ten() || ': ' || why where lsx_code = x.code;
    perform public.lsx_log_add(x.code, 'KH_TU_CHOI', case when p_buoc = 'CHO_KT' then 'Kiểm tra trả về: ' else 'Không duyệt: ' end || why || public.duyet_ghi(case when p_buoc = 'CHO_KT' then 'Kiểm tra' else 'Duyệt' end));
  elsif p_buoc = 'CHO_KT' then
    update public.kh_lsx set duyet = 'CHO_DUYET', ktra_ten = public.duyet_ten(), ktra_luc = now() where lsx_code = x.code;
    perform public.lsx_log_add(x.code, 'KH_KIEM_TRA', 'Đã kiểm tra kế hoạch' || public.duyet_ghi('Kiểm tra'));
  else
    update public.kh_lsx set duyet = 'DA_DUYET', dy_ten = public.duyet_ten(), dy_luc = now() where lsx_code = x.code returning * into k;
    if k.trang_thai = 'DE_XUAT' then
      select coalesce(max(lan), 0) + 1 into n from public.kh_goc where lsx_code = x.code;
      insert into public.kh_goc (lsx_code, lan, chup, ly_do, gui_ten, ktra_ten, dy_ten, dy_luc)
      values (x.code, n, jsonb_build_object('han_giao', k.han_giao, 'cach', k.cach, 'bom_ver', k.bom_ver,
                'gd', (select jsonb_agg(jsonb_build_object('gd', s.gd, 'ngay', s.ngay, 'bd', s.bd, 'kt', s.kt, 'khong_can', s.khong_can, 'ly_do', s.ly_do) order by s.gd)
                         from public.kh_lsx_gd s where s.lsx_code = x.code)),
              k.ly_do_dc, k.gui_ten, k.ktra_ten, k.dy_ten, k.dy_luc);
    end if;
    perform public.lsx_log_add(x.code, 'KH_DUYET', case when k.trang_thai = 'DE_XUAT' then 'Duyệt kế hoạch' || case when n = 1 then ' gốc' else ' điều chỉnh lần ' || (n - 1) end else 'Duyệt kế hoạch sơ bộ' end || public.duyet_ghi());
  end if;
  return public.kh_so_bo(x.code);
end $$;

-- kế hoạch đang chờ kiểm tra / duyệt
create or replace function public.kh_cho_duyet() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('kh.xem');
  return coalesce((select jsonb_agg(jsonb_build_object('code', x.code, 'order_name', x.order_name, 'plant', x.plant, 'buoc', k.duyet, 'loai', k.trang_thai,
            'han_giao', k.han_giao, 'gui_ten', k.gui_ten, 'gui_luc', k.gui_luc, 'ly_do_dc', k.ly_do_dc,
            'cua_toi', (k.duyet = 'CHO_KT' and public.can_do('kh.kiem_tra') and public.kh_is_tbp(x.plant)
                        or k.duyet = 'CHO_DUYET' and public.can_do('kh.duyet') and public.lsx_is_tpkh(x.plant))
                       and (k.gui_by is distinct from auth.uid() or public.qtv_duyet())) order by k.gui_luc)
    from public.kh_lsx k join public.lsx_plan x on x.code = k.lsx_code
   where k.duyet in ('CHO_KT', 'CHO_DUYET') and x.status not in ('HUY', 'HOAN_THANH') and public.nm_ok(x.plant)), '[]');
end $$;

revoke all on function public.kh_goc_khoa(), public.kh_is_tbp(text), public.kh_duyet_tt(public.lsx_plan, public.kh_lsx) from public, anon, authenticated;
revoke all on function public.kh_duyet_gui(text), public.kh_duyet_xu_ly(text, text, boolean, text), public.kh_cho_duyet() from public, anon;
grant execute on function public.kh_duyet_gui(text), public.kh_duyet_xu_ly(text, text, boolean, text), public.kh_cho_duyet() to authenticated;
  $m0066$;
begin
  execute b;

  d := pg_get_functiondef('public.perm_codes()'::regprocedure);
  if position('kh.kiem_tra' in d) = 0 then
    if position(cu in d) = 0 then raise exception 'perm_codes không còn dòng mong đợi'; end if;
    execute replace(d, cu, cu || ', (''kh.kiem_tra'', ''Kế hoạch giai đoạn · Kiểm tra (TBP)''), (''kh.duyet'', ''Kế hoạch giai đoạn · Duyệt'')');
    -- chức vụ đang duyệt LSX thì được hai quyền mới (vẫn phải đúng chức danh TBP / TP kế hoạch của nhà máy)
    update public.role_rights set r = array(select c.code from public.perm_codes() c order by c.o) where cv = 'qt';
    for k in select cv from public.role_rights where cv <> 'qt' loop
      select g.r into r from public.role_rights g where g.cv = k;
      if 'lsx.duyet' = any(r) then perform public.perm_role_put(k, r || array['kh.xem', 'kh.kiem_tra', 'kh.duyet']); end if;
    end loop;
  end if;

  -- sửa lỗi từ 0061: mã xem của phân hệ kh là kh.xem (không phải kh.x) nên perm_eff loại mất mọi quyền kh.* của người dùng
  d := pg_get_functiondef('public.perm_eff(text[], text[], text[])'::regprocedure);
  if position('kh.xem' in d) = 0 then
    if position('split_part(x, ''.'', 1) || ''.x''' in d) = 0 or position('(split_part(z.code, ''.'', 1) || ''.x'')' in d) = 0 then raise exception 'perm_eff không còn dòng mong đợi'; end if;
    d := replace(d, 'split_part(x, ''.'', 1) || ''.x''', 'case when x like ''kh.%'' then ''kh.xem'' else split_part(x, ''.'', 1) || ''.x'' end');
    execute replace(d, '(split_part(z.code, ''.'', 1) || ''.x'')', '(case when z.code like ''kh.%'' then ''kh.xem'' else split_part(z.code, ''.'', 1) || ''.x'' end)');
    update public.profiles p set perms = public.perm_build(p.perms ->> 'cv', public.jarr(p.perms -> 'add'), public.jarr(p.perms -> 'del'), p.perms -> 'all' = 'true'::jsonb,
             case when jsonb_typeof(p.perms -> 'groups') = 'object' then array(select jsonb_object_keys(p.perms -> 'groups')) else '{}' end, p.perms -> 'old')
     where p.perms ->> 'cv' is not null and p.role <> 'admin';
  end if;

  d := pg_get_functiondef('public.kh_so_bo(text, jsonb)'::regprocedure);
  if position('kh_duyet_tt' in d) = 0 then
    if position('return jsonb_build_object(' in d) = 0 or position('public.can_do(''kh.lap'') and not xong,' in d) = 0 then raise exception 'kh_so_bo không còn dòng mong đợi'; end if;
    d := replace(d, 'public.can_do(''kh.lap'') and not xong,', 'public.can_do(''kh.lap'') and not xong and coalesce(k.duyet, ''NHAP'') not in (''CHO_KT'', ''CHO_DUYET''),');
    execute replace(d, 'return jsonb_build_object(', 'return public.kh_duyet_tt(x, k) || jsonb_build_object(');
  end if;

  d := pg_get_functiondef('public.kh_so_bo_luu(text, jsonb)'::regprocedure);
  if position('ly_do_dc' in d) = 0 then
    if position('delete from public.kh_lsx_gd where lsx_code = x.code;' in d) = 0 or position('r := public.kh_so_bo(x.code, p - ''chep'');' in d) = 0 then
      raise exception 'kh_so_bo_luu không còn dòng mong đợi'; end if;
    d := replace(d, 'r := public.kh_so_bo(x.code, p - ''chep'');',
      'if cu.duyet in (''CHO_KT'', ''CHO_DUYET'') then raise exception ''Kế hoạch đang chờ kiểm tra / duyệt, không sửa được''; end if;' || chr(10) ||
      '  r := public.kh_so_bo(x.code, p - ''chep'' - ''khong_tai'');' || chr(10) ||
      '  if exists (select 1 from public.kh_goc where lsx_code = x.code) then' || chr(10) ||
      '    if r ->> ''che_do'' <> ''DE_XUAT'' then raise exception ''Đã có kế hoạch gốc, không quay về sơ bộ''; end if;' || chr(10) ||
      '    if public.v8_trim(p ->> ''ly_do_dc'') = '''' and (cu.duyet = ''DA_DUYET'' or coalesce(cu.ly_do_dc, '''') = '''') then raise exception ''Điều chỉnh kế hoạch gốc phải ghi lý do''; end if;' || chr(10) ||
      '  end if;');
    d := replace(d, 'delete from public.kh_lsx_gd where lsx_code = x.code;',
      'update public.kh_lsx set ly_do_dc = coalesce(nullif(left(public.v8_trim(p ->> ''ly_do_dc''), 500), ''''), case when cu.duyet = ''NHAP'' then cu.ly_do_dc end),' || chr(10) ||
      '         duyet = ''NHAP'', gui_by = null, gui_ten = null, gui_luc = null, ktra_ten = null, ktra_luc = null, dy_ten = null, dy_luc = null, tu_choi = null where lsx_code = x.code;' || chr(10) ||
      '  delete from public.kh_lsx_gd where lsx_code = x.code;');
    execute d;
  end if;

  insert into public.app_migrations (version, name) values (v, nm_) on conflict do nothing;
end
$mig$;
notify pgrst, 'reload schema';
