-- Kiểm thử 0061: kế hoạch sơ bộ. Mọi thay đổi đều rollback.
begin;
do $$
declare adm uuid; u uuid; r jsonb; r2 jsonb; c text; x record; han date := '2027-03-31'; n int; v_gd jsonb;
begin
  select id into adm from profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  delete from ngay_nghi;

  -- ĐẠT 1: lùi lịch — đủ 13 giai đoạn, chuỗi chuẩn bị nối cứng, song song 6/7, mua ngoài trước Lắp ráp, đúng hạn
  create temp table _l on commit drop as
    select * from kh_lui(han, '{"1":4,"2":1,"3":2,"4":1,"5":4,"6":3,"7":3,"8":5,"9":4,"10":15,"11":3,"12":2,"13":1}', 30, 2);
  if (select count(*) from _l) <> 13 then raise exception 'HỎNG 1: thiếu giai đoạn'; end if;
  if exists (select 1 from _l where kh_nghi(bd) or kh_nghi(kt) or bd > kt) then raise exception 'HỎNG 1: ngày nghỉ / ngược'; end if;
  if exists (select 1 from _l a join _l b on (a.gd, b.gd) in ((1,2),(2,3),(3,4),(4,5)) where a.kt >= b.bd) then raise exception 'HỎNG 1: chuẩn bị không nối cứng'; end if;
  if (select kt from _l where gd = 13) <> han or (select kt from _l where gd = 12) >= (select bd from _l where gd = 13) then raise exception 'HỎNG 1: giao hàng'; end if;
  if (select kt from _l where gd = 12) > kh_truoc(kh_ngay(han, -2)) then raise exception 'HỎNG 1: dự phòng'; end if;
  if (select kt from _l where gd = 10) >= (select bd from _l where gd = 11) or (select bd from _l where gd = 10) <= (select kt from _l where gd = 2)
    then raise exception 'HỎNG 1: mua ngoài'; end if;
  if (select kt from _l where gd = 6) <> (select kt from _l where gd = 7) then raise exception 'HỎNG 1: 6 và 7 không song song'; end if;
  if (select kt from _l where gd = 8) < (select bd from _l where gd = 9) then raise exception 'HỎNG 1: không gối đầu'; end if;
  if (select kt from _l where gd = 8) >= (select kt from _l where gd = 9) then raise exception 'HỎNG 1: bước trước kết thúc không sớm hơn bước sau'; end if;
  raise notice 'ĐẠT 1: lùi lịch: bắt đầu %, giao %', (select min(bd) from _l), han;

  -- ĐẠT 2: thêm ngày nghỉ làm lịch lùi sớm hơn; bỏ giai đoạn thì chuỗi vẫn liền
  select min(bd) into x from _l;
  insert into ngay_nghi values ('2027-03-22', 'thử'), ('2027-03-23', 'thử');
  if (select min(bd) from kh_lui(han, '{"1":4,"2":1,"3":2,"4":1,"5":4,"6":3,"7":3,"8":5,"9":3,"10":15,"11":3,"12":2,"13":1}', 30, 2)) >= x.min
    then raise exception 'HỎNG 2: ngày nghỉ không tính'; end if;
  delete from ngay_nghi;
  if (select count(*) from kh_lui(han, '{"1":4,"2":0,"3":0,"4":1,"5":2,"8":2,"12":1,"13":1}', 0, 0)) <> 6 then raise exception 'HỎNG 2: bỏ giai đoạn'; end if;
  raise notice 'ĐẠT 2: ngày nghỉ và giai đoạn bỏ qua';

  -- ĐẠT 3: LSX L: lấy mẫu, lưu, đọc lại; “Không cần” phải có lý do; số ngày sai bị chặn
  select code into c from lsx_plan where kind = 'L' and not gom and status = 'DANG_CHAY' and duyet = 'PHAT_HANH' order by code limit 1;
  delete from kh_lsx where lsx_code = c;
  r := kh_so_bo(c);
  if r ->> 'trang_thai' <> 'CHUA_CO' or r ->> 'bd' is null or r ->> 'tu' not like 'Mẫu%' then raise exception 'HỎNG 3: %', r; end if;
  v_gd := (select jsonb_agg(case when z ->> 'gd' = '3' then z || '{"khong_can":true,"ly_do":""}' else z end) from jsonb_array_elements(r -> 'gd') z);
  begin perform kh_so_bo_luu(c, jsonb_build_object('gd', v_gd)); raise exception 'HỎNG 3: không lý do vẫn lưu';
  exception when others then if sqlerrm like 'HỎNG%' then raise; end if; end;
  v_gd := (select jsonb_agg(case when z ->> 'gd' = '3' then z || '{"khong_can":true,"ly_do":"Không cắt tấm"}' when z ->> 'gd' = '1' then z || '{"ngay":7}' else z end)
           from jsonb_array_elements(r -> 'gd') z);
  r2 := kh_so_bo_luu(c, jsonb_build_object('gd', v_gd, 'ghi_chu', 'thử'));
  if r2 ->> 'trang_thai' <> 'SO_BO' or (r2 -> 'gd' -> 0 ->> 'ngay')::int <> 7 or not (r2 -> 'gd' -> 2 ->> 'khong_can')::boolean
     or r2 -> 'gd' -> 2 ->> 'bd' is not null then raise exception 'HỎNG 3: đọc lại %', r2; end if;
  begin perform kh_so_bo(c, '{"gd":[{"gd":1,"ngay":999}]}'); raise exception 'HỎNG 3: nhận 999 ngày';
  exception when others then if sqlerrm like 'HỎNG%' then raise; end if; end;
  raise notice 'ĐẠT 3: % lưu kế hoạch sơ bộ, “Không cần” cần lý do', c;

  -- ĐẠT 4: lệnh F chỉ giai đoạn của bước làm lại, ưu tiên, hạn theo ngày LSX gốc cần; lệnh gom hạn theo PO sớm nhất
  select f.lsx_code, f.ngay_can into x from lsx_f f join lsx_plan y on y.code = f.lsx_code where y.status <> 'HUY' and y.status <> 'HOAN_THANH' limit 1;
  if x.lsx_code is not null then
    r := kh_so_bo(x.lsx_code);
    if not (r ->> 'uu_tien')::boolean then raise exception 'HỎNG 4: F không ưu tiên'; end if;
    if x.ngay_can is not null and r ->> 'han_giao' <> x.ngay_can::text then raise exception 'HỎNG 4: hạn F %', r ->> 'han_giao'; end if;
    if exists (select 1 from jsonb_array_elements(r -> 'gd') z where (z ->> 'ngay')::int > 0 and (z ->> 'gd')::int not in (
        select sx_gd(t.stage) from items i cross join lateral v8_steps(i.steps) t where i.lsx = x.lsx_code and sx_gd(t.stage) is not null))
      then raise exception 'HỎNG 4: F có giai đoạn thừa'; end if;
  end if;
  select y.code, (select min(k.due) from lsx_po_line k join po_line l on l.id = k.line_id where k.lsx_code = y.code and bb_done(l.id) < l.qty) as due into x
    from lsx_plan y where y.gom and y.status = 'DANG_CHAY' and exists (select 1 from lsx_po_line k where k.lsx_code = y.code)
     and (select g.tt from lsx_gon(array[y.code]) g) <> 'HOAN_THANH' order by y.code limit 1;
  r := kh_so_bo(x.code);
  if (r ->> 'han_giao')::date > x.due then raise exception 'HỎNG 4: gom hạn % sau PO sớm nhất %', r ->> 'han_giao', x.due; end if;
  raise notice 'ĐẠT 4: lệnh F và lệnh gom (% hạn %, %)', x.code, r ->> 'han_giao', r ->> 'han_tu';

  -- ĐẠT 5: hạn gần quá thì báo thiếu ngày, không tự dời hạn
  r := kh_so_bo(c, jsonb_build_object('han_giao', (v8_today() - 1)::text));
  if (r ->> 'thieu')::int <= 0 or r ->> 'han_giao' <> (v8_today() - 1)::text then raise exception 'HỎNG 5: %', r ->> 'thieu'; end if;
  raise notice 'ĐẠT 5: báo thiếu % ngày làm việc', r ->> 'thieu';

  -- LSX đã hoàn thành: không báo thiếu ngày, không cho lưu
  select y.code into x from lsx_plan y where (select g.tt from lsx_gon(array[y.code]) g) = 'HOAN_THANH' limit 1;
  if x.code is not null then
    r := kh_so_bo(x.code);
    if (r ->> 'duoc_sua')::boolean or (r ->> 'thieu')::int <> 0 then raise exception 'HỎNG 5: LSX xong vẫn sửa được / báo thiếu'; end if;
    begin perform kh_so_bo_luu(x.code, jsonb_build_object('gd', v_gd)); raise exception 'HỎNG 5: lưu được LSX xong';
    exception when others then if sqlerrm like 'HỎNG%' then raise; end if; end;
    raise notice 'ĐẠT 5b: LSX % đã hoàn thành thì không lập kế hoạch', x.code;
  end if;

  -- ĐẠT 7: theo tiến độ thực tế, hai cách xếp
  for x in select y.code from lsx_plan y where (select g.tt from lsx_gon(array[y.code]) g) = 'DANG_SX' loop
    delete from kh_lsx where lsx_code = x.code;
    r := kh_so_bo(x.code, '{"cach":"SOM"}'); r2 := kh_so_bo(x.code, '{"cach":"MUON"}');
    if exists (select 1 from jsonb_array_elements((r -> 'gd') || (r2 -> 'gd')) z where z ->> 'nguon' = 'KH' and (z ->> 'bd')::date < v8_today())
      then raise exception 'HỎNG 7: % xếp trước hôm nay', x.code; end if;
    if exists (select 1 from jsonb_each(kh_tien_do(x.code)) t join jsonb_array_elements(r -> 'gd') z on z ->> 'gd' = t.key where z ->> 'nguon' = 'KH')
      then raise exception 'HỎNG 7: % giai đoạn có tiến độ bị xếp lại', x.code; end if;
    if exists (select 1 from jsonb_array_elements(r -> 'gd') z join jsonb_array_elements(r2 -> 'gd') m on m ->> 'gd' = z ->> 'gd'
                where z ->> 'nguon' = 'KH' and (z ->> 'bd')::date > (m ->> 'bd')::date)
      then raise exception 'HỎNG 7: % sớm nhất lại muộn hơn muộn nhất', x.code; end if;
    if (r ->> 'du')::int < (r2 ->> 'du')::int then raise exception 'HỎNG 7: % dự phòng', x.code; end if;
  end loop;
  r := kh_so_bo(c, jsonb_build_object('han_giao', (v8_today() + 90)::text, 'cach', 'SOM'));
  if (r ->> 'du')::int <= 0 then raise exception 'HỎNG 7: hạn xa mà không dư'; end if;
  r := kh_so_bo_luu(c, jsonb_build_object('han_giao', (v8_today() + 90)::text, 'cach', 'MUON', 'gd', v_gd));
  if r ->> 'cach' <> 'MUON' or kh_so_bo(c) ->> 'cach' <> 'MUON' then raise exception 'HỎNG 7: không lưu cách xếp'; end if;
  raise notice 'ĐẠT 7: theo tiến độ thực tế; sớm nhất dư % ngày, muộn nhất dư % (hạn +90)', r ->> 'du_som', r ->> 'du';

  -- ĐẠT 8: lịch làm việc theo nhà máy; Tết; giai đoạn ẩn; tốc độ thực tế
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  delete from ngay_nghi where d between '2027-03-01' and '2027-03-31';
  if lich_so_ngay('2027-02-28', '2027-03-07', null) <> 6 then raise exception 'HỎNG 8: tuần thường % ngày', lich_so_ngay('2027-02-28', '2027-03-07', null); end if;
  perform lich_luu('{"d":"2027-03-02","ten":"thử"}');
  perform lich_luu('{"d":"2027-03-02","nm":"NMK","loai":"LAM"}');
  perform lich_luu('{"d":"2027-03-07","loai":"LAM","ten":"làm bù"}');
  if lich_so_ngay('2027-02-28', '2027-03-07', 'THCK') <> 6 or lich_so_ngay('2027-02-28', '2027-03-07', 'NMK') <> 7
     or lich_so_ngay('2027-03-07', '2027-02-28', 'NMK') <> -7 then raise exception 'HỎNG 8: lịch riêng nhà máy'; end if;
  if (select count(*) from generate_series(date '2027-03-01', '2027-03-07', interval '1 day') g where not lich_nghi(g::date, 'THCK')) <> 6 then raise exception 'HỎNG 8: đếm từng ngày lệch'; end if;
  delete from ngay_nghi where nhom = 'TET';
  r := kh_so_bo(c, jsonb_build_object('han_giao', '2027-02-20'));
  if not (r -> 'thieu_tet') @> '[2027]' then raise exception 'HỎNG 8: không cảnh báo Tết %', r -> 'thieu_tet'; end if;
  perform lich_luu('{"d":"2027-02-05","den":"2027-02-10","nhom":"TET","ten":"Tết"}');
  if (kh_so_bo(c, jsonb_build_object('han_giao', '2027-02-20')) -> 'thieu_tet') @> '[2027]' then raise exception 'HỎNG 8: đã nhập Tết vẫn cảnh báo'; end if;
  select f.lsx_code into x from lsx_f f where f.lsx_code like '%-0042-F';
  if x.lsx_code is not null and exists (select 1 from jsonb_array_elements(kh_so_bo(x.lsx_code) -> 'gd') z where not (z ->> 'an')::boolean
       and (z ->> 'gd')::int not in (select sx_gd(t.stage) from items i cross join lateral v8_steps(i.steps) t where i.lsx = x.lsx_code and sx_gd(t.stage) is not null))
    then raise exception 'HỎNG 8: lệnh F còn giai đoạn thừa'; end if;
  -- lùi lần quét đầu 5 ngày (rollback): bắt đầu = ngày quét đầu, xong theo tốc độ
  update progress p set created_at = p.created_at - interval '5 days' from items i where i.id = p.item_id and i.lsx = 'THCK-SMRM-202612-0008-L';
  -- thêm một ngày quét nữa (đủ 2 ngày khác nhau mới lấy tốc độ thực tế)
  update progress p set created_at = p.created_at + interval '3 days' where p.id in (select distinct on (public.sx_gd(q.stage)) q.id from progress q join items i on i.id = q.item_id where i.lsx = 'THCK-SMRM-202612-0008-L' and q.qty > 0 order by public.sx_gd(q.stage), q.id) and (select count(*) from progress q join items i on i.id = q.item_id where i.lsx = 'THCK-SMRM-202612-0008-L' and public.sx_gd(q.stage) = public.sx_gd(p.stage) and q.qty > 0) > 1;
  if found then
    r := kh_so_bo('THCK-SMRM-202612-0008-L');
    select z ->> 'bd' as bd, z ->> 'theo' as theo, z ->> 'kt' as kt, (z ->> 'pct')::numeric as pct into x from jsonb_array_elements(r -> 'gd') z where (z ->> 'dang_lam')::boolean limit 1;
    if x.bd::date >= v8_today() or x.theo <> 'TOC_DO' then raise exception 'HỎNG 8: thực tế % %', x.bd, x.theo; end if;
    raise notice 'ĐẠT 8: lịch nhà máy, Tết, ẩn giai đoạn; quét từ % (% %%) xong dự kiến %', x.bd, x.pct, x.kt;
  end if;

  -- ĐẠT 6: quyền và phạm vi
  select id into u from profiles where role <> 'admin' order by id limit 1;
  update profiles set perms = '{"r":["lsx.x","kh.xem"]}', xem_nm = array['THCK','NMK','TBCD'], locked = false, must_change_pw = false where id = u;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  if (kh_so_bo(c) ->> 'duoc_sua')::boolean then raise exception 'HỎNG 6: xem mà sửa được'; end if;
  begin perform kh_so_bo_luu(c, jsonb_build_object('gd', v_gd)); raise exception 'HỎNG 6: không quyền vẫn lưu';
  exception when others then if sqlerrm like 'HỎNG%' then raise; end if; end;
  begin perform kh_mau_luu('{"line":"SMRM","ngay":{"1":3}}'); raise exception 'HỎNG 6: sửa mẫu';
  exception when others then if sqlerrm like 'HỎNG%' then raise; end if; end;
  update profiles set xem_nm = array['NMK'] where id = u;
  begin perform kh_so_bo((select code from lsx_plan where plant = 'THCK' limit 1)); raise exception 'HỎNG 6: xem nhà máy khác';
  exception when others then if sqlerrm like 'HỎNG%' then raise; end if; end;
  raise notice 'ĐẠT 6: quyền kh.xem / kh.lap và phạm vi nhà máy';
end $$;
rollback;
