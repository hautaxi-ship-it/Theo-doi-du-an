-- Kiểm thử 0052 (hoàn tác sau khi chạy)
begin;
do $$
declare a uuid; u uuid; r jsonb; n int;
begin
  assert (select count(*) from public.kh_gd) = 13 and (select count(*) filter (where chuan_bi) from public.kh_gd) = 4, '13 giai đoạn, 4 chuẩn bị';
  assert (select count(*) from public.bom_cd) = 130, 'đủ cột AY–FX: ' || (select count(*) from public.bom_cd);
  assert not exists (select 1 from public.bom_cd where loai in ('TRONG', 'GC_NGOAI', 'MUA') and gd is null and not sau_giao and not ngung), 'cột chưa gán giai đoạn';
  assert (select gd = 6 from public.bom_cd where cot = 'BI') and (select gd = 11 from public.bom_cd where cot = 'BL')
     and (select gd = 7 from public.bom_cd where cot = 'DV') and (select sau_giao and gd is null from public.bom_cd where cot = 'EO')
     and (select gd = 9 and loai = 'GC_NGOAI' from public.bom_cd where cot = 'FK') and (select loai = 'NGOAI_PV' from public.bom_cd where cot = 'FW'), 'gán theo yêu cầu';
  assert not exists (select 1 from public.bom_cd where stage is not null group by stage having count(*) > 1), 'không nối trùng';
  raise notice 'ĐẠT 1: danh mục đủ cột, gán đúng';

  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  r := public.bom_cd_list();
  assert (r ->> 'can_edit')::boolean and jsonb_array_length(r -> 'ds') = 130, 'quản trị viên xem và sửa';
  update public.bom_cd set stage = null where cot in ('BV', 'BW', 'BY');          -- dựng cột chưa nối
  perform public.bom_cd_put('BV', '{"ten":"Hàn thùng tải","plant":"THCK","gd":"8","loai":"TRONG","stage":"Cắt Laser THCK"}');
  assert (select stage = 'Cắt Laser THCK' from public.bom_cd where cot = 'BV'), 'nối công đoạn quét';
  r := public.bom_cd_lich_su('BV');
  assert r -> 0 ->> 'moi' = 'Cắt Laser THCK' and r -> 0 ->> 'cu' is null and r -> 0 ->> 'by_name' is not null, 'nhật ký ánh xạ: ' || r::text;
  perform public.bom_cd_put('BW', '{"ten":"Hàn thùng ben","plant":"THCK","gd":"8","loai":"TRONG","stage":"Cắt Laser THCK"}');   -- nhiều cột một điểm quét
  assert (select count(*) from public.bom_cd where stage = 'Cắt Laser THCK') = 3, 'nhiều-một';
  begin perform public.bom_cd_put('BV', '{"ten":"x","loai":"TRONG","gd":"2"}'); raise exception 'SAI';
  exception when others then assert sqlerrm like '%giai đoạn sản xuất%', sqlerrm; end;
  raise notice 'ĐẠT 2: sửa được, chặn giai đoạn chuẩn bị';

  -- điểm cũ, cột ngừng dùng, gán người quét, cảnh báo
  assert (select count(*) from public.diem_quet where cu and gd is not null) = 7, '7 điểm quét cũ có giai đoạn';
  assert (select count(*) from public.bom_cd where ngung and gd is null and stage is null) = 2, 'EW, EX ngừng sử dụng';
  begin perform public.bom_cd_put('BY', '{"ten":"x","loai":"TRONG","gd":"8","stage":"Hàn THCK"}'); raise exception 'SAI';
  exception when others then assert sqlerrm like '%điểm quét cũ%', sqlerrm; end;
  perform public.bom_cd_put('EW', '{"ten":"Sơn bột","plant":"THCK","loai":"TRONG","gd":"9"}');
  assert (select not ngung and gd = 9 from public.bom_cd where cot = 'EW'), 'bật lại được';
  begin perform public.diem_quet_put('Cắt Laser THCK', true, 5); raise exception 'SAI';
  exception when others then assert sqlerrm like '%cột BOM trỏ về%', sqlerrm; end;
  select p.id into u from public.profiles p where p.role <> 'admin' and not coalesce(p.locked, false) limit 1;
  if u is not null then
    perform public.dq_gan(u, array['Cắt Laser THCK', 'Chấn THCK', 'không có']);
    assert (select stages = array['Cắt Laser THCK', 'Chấn THCK'] and stage = 'Cắt Laser THCK' from public.profiles where id = u), 'gán nhiều điểm';
    update public.profiles set perms = jsonb_set(coalesce(perms, '{}'), '{r}', '["scan.x","scan.t"]'), must_change_pw = false where id = u;
    assert (select k.n >= 1 from public.dq_dem() k where k.stage = 'Chấn THCK'), 'đếm người quét';
  end if;
  raise notice 'ĐẠT 4: điểm quét cũ, cột ngừng dùng, gán người quét';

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
