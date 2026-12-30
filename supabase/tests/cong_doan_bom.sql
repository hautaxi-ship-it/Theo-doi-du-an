-- Kiểm thử 0052 (hoàn tác sau khi chạy)
begin;
do $$
declare a uuid; u uuid; r jsonb; n int;
begin
  assert (select count(*) from public.kh_gd) = 13 and (select count(*) filter (where chuan_bi) from public.kh_gd) = 4, '13 giai đoạn, 4 chuẩn bị';
  assert (select count(*) from public.bom_cd) = 130, 'đủ cột AY–FX: ' || (select count(*) from public.bom_cd);
  assert not exists (select 1 from public.bom_cd where loai in ('TRONG', 'GC_NGOAI', 'MUA') and gd is null and not sau_giao), 'cột chưa gán giai đoạn';
  assert (select gd = 6 from public.bom_cd where cot = 'BI') and (select gd = 11 from public.bom_cd where cot = 'BL')
     and (select gd = 7 from public.bom_cd where cot = 'DV') and (select sau_giao and gd is null from public.bom_cd where cot = 'EO')
     and (select gd = 9 and loai = 'GC_NGOAI' from public.bom_cd where cot = 'FK') and (select loai = 'NGOAI_PV' from public.bom_cd where cot = 'FW'), 'gán theo yêu cầu';
  assert not exists (select 1 from public.bom_cd where stage is not null group by stage having count(*) > 1), 'không nối trùng';
  raise notice 'ĐẠT 1: danh mục đủ cột, gán đúng';

  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  r := public.bom_cd_list();
  assert (r ->> 'can_edit')::boolean and jsonb_array_length(r -> 'ds') = 130, 'quản trị viên xem và sửa';
  perform public.bom_cd_put('BV', '{"ten":"Hàn thùng tải","plant":"THCK","gd":"8","loai":"TRONG","stage":"Hàn THCK"}');
  assert (select stage = 'Hàn THCK' from public.bom_cd where cot = 'BV'), 'nối công đoạn quét';
  r := public.bom_cd_lich_su('BV');
  assert r -> 0 ->> 'moi' = 'Hàn THCK' and r -> 0 ->> 'cu' is null and r -> 0 ->> 'by_name' is not null, 'nhật ký ánh xạ: ' || r::text;
  perform public.bom_cd_put('BW', '{"ten":"Hàn thùng ben","plant":"THCK","gd":"8","loai":"TRONG","stage":"Hàn THCK"}');   -- nhiều cột một điểm quét
  assert (select count(*) from public.bom_cd where stage = 'Hàn THCK') = 2, 'nhiều-một';
  begin perform public.bom_cd_put('BV', '{"ten":"x","loai":"TRONG","gd":"2"}'); raise exception 'SAI';
  exception when others then assert sqlerrm like '%giai đoạn sản xuất%', sqlerrm; end;
  raise notice 'ĐẠT 2: sửa được, chặn giai đoạn chuẩn bị';

  select p.id into u from public.profiles p where p.role <> 'admin' and not coalesce(p.locked, false)
     and not coalesce(p.perms -> 'r', '[]'::jsonb) ? 'danhmuc.cong_doan_bom' limit 1;
  if u is not null then
    update public.profiles set must_change_pw = false where id = u;
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
    begin perform public.bom_cd_put('BV', '{"ten":"x","loai":"KHO"}'); raise exception 'SAI';
    exception when others then assert sqlerrm <> 'SAI', 'người không có quyền vẫn sửa được'; end;
    raise notice 'ĐẠT 3: không có quyền thì không sửa được';
  else raise notice 'BỎ QUA 3: không có tài khoản thiếu quyền'; end if;
end $$;
rollback;
