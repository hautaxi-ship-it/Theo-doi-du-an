-- =====================================================================
-- 0067 · Sửa theo phản hồi Mốc 5B phần 5:
--  - FZ (sơn) và GA (ED / xi mạ) đều là m²/ĐH: chia SL/ĐH ra m²/CT; GB (đường hàn) là m/CT
--  - File mẫu BOM trong kho tệp riêng tư dh/mau/ (chỉ quản trị viên ghi)
--  - CV rút lại kế hoạch đã gửi khi TBP chưa xử lý
--  - Đóng kiện theo số kiện (SL ÷ bộ/kiện), thiếu quy cách thì theo sản phẩm
-- =====================================================================
do $mig$
declare v text := '0067'; nm_ text := 'don_vi_mau_rut_dong_kien'; d text; l text;
  b text := $m0067$
alter table public.kh_nang_suat drop constraint if exists kh_nang_suat_dv_check;
alter table public.kh_nang_suat add constraint kh_nang_suat_dv_check check (dv in ('LUOT', 'CUM', 'MET', 'M2', 'SP', 'KIEN'));
insert into public.kh_nang_suat (plant, gd, dv, nang_suat, toi_thieu, tam) values ('*', 12, 'KIEN', 20, 1, true) on conflict do nothing;

drop policy if exists "dh doc mau" on storage.objects;
create policy "dh doc mau" on storage.objects for select to authenticated using (bucket_id = 'dh' and name like 'mau/%' and public.is_active());
drop policy if exists "dh them mau" on storage.objects;
create policy "dh them mau" on storage.objects for insert to authenticated with check (bucket_id = 'dh' and name like 'mau/%' and public.is_admin());
drop policy if exists "dh sua mau" on storage.objects;
create policy "dh sua mau" on storage.objects for update to authenticated using (bucket_id = 'dh' and name like 'mau/%' and public.is_admin()) with check (bucket_id = 'dh' and name like 'mau/%' and public.is_admin());
-- chặn quyền của các chính sách khác trên thư mục mau/
drop policy if exists "dh mau chi qtv them" on storage.objects;
create policy "dh mau chi qtv them" on storage.objects as restrictive for insert to authenticated with check (bucket_id <> 'dh' or name not like 'mau/%' or public.is_admin());
drop policy if exists "dh mau chi qtv xoa" on storage.objects;
create policy "dh mau chi qtv xoa" on storage.objects as restrictive for delete to authenticated using (bucket_id <> 'dh' or name not like 'mau/%' or public.is_admin());

create or replace function public.kh_duyet_rut(p_code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp set jit = off as $$
declare x public.lsx_plan; k public.kh_lsx;
begin
  perform public.lsx_need('kh.lap');
  x := public.kh_lsx_nap(p_code);
  select * into k from public.kh_lsx where lsx_code = x.code for update;
  if not found or k.duyet <> 'CHO_KT' then raise exception 'Chỉ rút được khi kế hoạch còn chờ kiểm tra, tải lại trang'; end if;
  if k.gui_by is distinct from auth.uid() and not public.qtv_duyet() then raise exception 'Chỉ người gửi được rút lại kế hoạch'; end if;
  update public.kh_lsx set duyet = 'NHAP', gui_by = null, gui_ten = null, gui_luc = null where lsx_code = x.code;
  perform public.lsx_log_add(x.code, 'KH_RUT', 'Rút lại kế hoạch đã gửi kiểm tra' || public.duyet_ghi('Rút'));
  return public.kh_so_bo(x.code);
end $$;
revoke all on function public.kh_duyet_rut(text) from public, anon;
grant execute on function public.kh_duyet_rut(text) to authenticated;
  $m0067$;
begin
  execute b;

  d := pg_get_functiondef('public.kh_duyet_tt(public.lsx_plan, public.kh_lsx)'::regprocedure);
  if position('duoc_rut' in d) = 0 then
    if position('''duoc_xu_ly'',' in d) = 0 then raise exception 'kh_duyet_tt không còn dòng mong đợi'; end if;
    execute replace(d, '''duoc_xu_ly'',', '''duoc_rut'', k.duyet = ''CHO_KT'' and public.can_do(''kh.lap'') and (k.gui_by is not distinct from auth.uid() or public.qtv_duyet()),' || chr(10) || '      ''duoc_xu_ly'',');
  end if;

  d := pg_get_functiondef('public.bom_nhap(jsonb, jsonb, jsonb, text)'::regprocedure);
  l := substring(d from 'dt_son = case when[^' || chr(10) || ']*');
  if l is null then raise exception 'bom_nhap không còn dòng dt_son'; end if;
  execute replace(d, l, 'dt_son = case when coalesce(nullif(s2.z ->> ''paint_area'', ''''), s2.z ->> ''ed_area'') ~ ''^\d{1,9}([.,]\d+)?$'' and n.qf > 0 then round(replace(coalesce(nullif(s2.z ->> ''paint_area'', ''''), s2.z ->> ''ed_area''), '','', ''.'')::numeric * n.qty / n.qf, 3) end,');

  d := pg_get_functiondef('public.kh_khoi_luong(text)'::regprocedure);
  if position('kien as' in d) = 0 then
    if position('b as materialized (' in d) = 0 or position('case when co.gd in (10, 11, 12, 13) then ''SP''' in d) = 0
       or position('case dv.dv when ''SP'' then (select n from sp)' in d) = 0 then raise exception 'kh_khoi_luong không còn dòng mong đợi'; end if;
    d := replace(d, 'b as materialized (', '-- số kiện = SL ÷ bộ/kiện của từng sản phẩm; thiếu quy cách ở bất kỳ dòng nào thì bỏ' || chr(10) ||
      '  kien as (select case when count(*) > 0 and bool_and(coalesce(s.bo_kien, 0) > 0) then sum(ceil(h.qty / nullif(s.bo_kien, 0))) end as n' || chr(10) ||
      '             from (select x.sp_code as code, (select n from sp) as qty from x where x.sp_code is not null' || chr(10) ||
      '                   union all select pl.code, k.qty from public.lsx_po_line k join public.po_line pl on pl.id = k.line_id, x where k.lsx_code = p_code and x.sp_code is null) h' || chr(10) ||
      '             left join public.san_pham s on s.code = h.code),' || chr(10) || '  b as materialized (');
    d := replace(d, 'case when co.gd in (10, 11, 12, 13) then ''SP''', 'case when co.gd = 12 and (select n from kien) is not null then ''KIEN'' when co.gd in (10, 11, 12, 13) then ''SP''');
    execute replace(d, 'case dv.dv when ''SP'' then (select n from sp)', 'case dv.dv when ''KIEN'' then (select n from kien) when ''SP'' then (select n from sp)');
  end if;
  delete from public.kh_tai_tam where true;

  insert into public.app_migrations (version, name) values (v, nm_) on conflict do nothing;
end
$mig$;
notify pgrst, 'reload schema';
