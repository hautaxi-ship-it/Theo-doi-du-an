-- Kiểm thử 0065, 0066: tải tự động, đơn vị, duyệt kế hoạch 3 bước, kế hoạch gốc. Mọi thay đổi đều rollback.
begin;
update public.app_settings set value = '{"on": false}' where key = 'qtv_duyet';
create function pg_temp.vai(p_msnv text) returns void language plpgsql as $$
declare u uuid;
begin
  if p_msnv = 'QTV' then
    select id into u from public.profiles where role = 'admin' and not locked and not must_change_pw and email not like '9999%' order by email limit 1;
  else
    select id into u from public.profiles where email = p_msnv || '@nhanvien.vn';
  end if;
  if u is null then raise exception 'KHÔNG ĐẠT: không có tài khoản %', p_msnv; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.phai_loi(p_sql text, p_expect text, p_label text) returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm not ilike '%' || p_expect || '%' then raise exception 'KHÔNG ĐẠT (%): lỗi khác mong đợi — "%"', p_label, sqlerrm; end if;
    return;
  end;
  raise exception 'KHÔNG ĐẠT (%): lẽ ra phải bị chặn', p_label;
end $$;
create function pg_temp.d(n int) returns text language sql as $$ select (public.v8_today() + n)::text $$;
do $$ declare x record; begin
  perform pg_temp.vai('QTV');
  for x in select * from (values ('99990051', 'kh', 'THCK'), ('99990052', 'kh', 'THCK'), ('99990053', 'kh', 'THCK'), ('99990054', 'kh', 'NMK')) v(ms, cv, nm) loop
    perform public.nv_create(jsonb_build_object('msnv', x.ms, 'full_name', 'Thử ' || x.ms, 'plant', x.nm, 'cv', x.cv));
  end loop;
  update public.profiles set must_change_pw = false where email like '9999005%@nhanvien.vn';
  update public.profiles set io_title = 'TBP_KH' where email in ('99990052@nhanvien.vn', '99990054@nhanvien.vn');
  update public.profiles set io_title = 'TP_KH' where email = '99990053@nhanvien.vn';
end $$;

do $$
declare c text := 'THCK-SMRM-202612-0008-L'; r jsonb; a jsonb; v_gd jsonb; han text := pg_temp.d(90); p jsonb; n int; o text;
begin
  perform pg_temp.vai('QTV');
  delete from progress pr using items i where i.id = pr.item_id and i.lsx = c;
  delete from kh_lsx; delete from kh_goc; delete from kh_tai_tam; delete from vt_ton where lsx = c;

  -- 1. tải tự động: LSX đã phát hành chưa lưu kế hoạch được cộng, ghi “chưa lưu”
  select y.code into o from lsx_plan y where y.plant = 'THCK' and y.code <> c and y.status = 'DANG_CHAY' and y.duyet = 'PHAT_HANH'
     and exists (select 1 from items i where i.lsx = y.code and i.cancel_at is null) order by y.code limit 1;
  r := kh_so_bo(c, jsonb_build_object('che_do', 'DE_XUAT', 'han_giao', han));
  select count(*) into n from kh_tai_tam;
  if (r ->> 'tai_con')::int <> 0 or (o is not null and n = 0) then raise exception 'KHÔNG ĐẠT 1: tai_con % cache %', r ->> 'tai_con', n; end if;
  raise notice 'ĐẠT 1: tính tự động % LSX đã phát hành; % dòng tải chưa lưu', n, (select count(*) from kh_tai_ct('THCK', c) t where not t.luu);

  -- 2. năng suất m, m² là số tạm cho tới khi lưu
  if (select count(*) from kh_nang_suat where tam) <> 2 then raise exception 'KHÔNG ĐẠT 2: số tạm'; end if;
  perform kh_ns_luu('{"plant":"THCK","gd":8,"dv":"MET","nang_suat":200,"toi_thieu":2}');
  if not (select tam from kh_nang_suat where plant = 'THCK' and gd = 8 and dv = 'MET') then raise exception 'KHÔNG ĐẠT 2: chép số tạm'; end if;
  perform kh_ns_luu('{"plant":"*","gd":8,"dv":"MET","nang_suat":220,"toi_thieu":2}');
  if (select tam from kh_nang_suat where plant = '*' and gd = 8 and dv = 'MET') then raise exception 'KHÔNG ĐẠT 2: đã sửa vẫn tạm'; end if;
  raise notice 'ĐẠT 2: số tạm bỏ khi người dùng lưu';

  -- 3. gửi → TBP kiểm tra → TP duyệt; sai người bị chặn
  perform pg_temp.vai('99990051');
  r := kh_so_bo(c, jsonb_build_object('han_giao', han));
  r := kh_so_bo_luu(c, jsonb_build_object('che_do', 'SO_BO', 'han_giao', han, 'gd', r -> 'gd'));
  if r -> 'duyet' ->> 'tt' <> 'SO_BO' then raise exception 'KHÔNG ĐẠT 3: %', r -> 'duyet'; end if;
  r := kh_so_bo(c, '{"che_do":"DE_XUAT"}');
  p := jsonb_build_object('che_do', 'DE_XUAT', 'han_giao', han, 'gd', r -> 'gd');
  r := kh_so_bo_luu(c, p);
  if r -> 'duyet' ->> 'tt' <> 'DE_XUAT' then raise exception 'KHÔNG ĐẠT 3: %', r -> 'duyet'; end if;
  r := kh_duyet_gui(c);
  if r -> 'duyet' ->> 'tt' <> 'CHO_KT' or (r ->> 'duoc_sua')::boolean then raise exception 'KHÔNG ĐẠT 3: gửi %', r -> 'duyet'; end if;
  perform pg_temp.phai_loi(format('select public.kh_so_bo_luu(%L, %L)', c, p), 'đang chờ', 'sửa khi đang chờ');
  perform pg_temp.phai_loi(format('select public.kh_duyet_xu_ly(%L, ''CHO_KT'', true)', c), 'Trưởng bộ phận', 'CV tự kiểm tra');
  perform pg_temp.vai('99990054');
  perform pg_temp.phai_loi(format('select public.kh_duyet_xu_ly(%L, ''CHO_KT'', true)', c), 'Không tìm thấy', 'TBP nhà máy khác');
  perform pg_temp.vai('99990053');
  perform pg_temp.phai_loi(format('select public.kh_duyet_xu_ly(%L, ''CHO_DUYET'', true)', c), 'không còn ở bước', 'duyệt khi chưa kiểm tra');
  perform pg_temp.vai('99990052');
  if jsonb_array_length(kh_cho_duyet()) <> 1 or not (kh_cho_duyet() -> 0 ->> 'cua_toi')::boolean then raise exception 'KHÔNG ĐẠT 3: danh sách chờ'; end if;
  perform pg_temp.phai_loi(format('select public.kh_duyet_xu_ly(%L, ''CHO_KT'', false, '' '')', c), 'lý do', 'từ chối không lý do');
  r := kh_duyet_xu_ly(c, 'CHO_KT', false, 'Thiếu ngày');
  if r -> 'duyet' ->> 'tt' <> 'DE_XUAT' or r -> 'duyet' ->> 'tu_choi' not like '%Thiếu ngày' then raise exception 'KHÔNG ĐẠT 3: trả về %', r -> 'duyet'; end if;
  perform pg_temp.vai('99990051');
  perform kh_duyet_gui(c);
  perform pg_temp.vai('99990052');
  r := kh_duyet_xu_ly(c, 'CHO_KT', true);
  perform pg_temp.phai_loi(format('select public.kh_duyet_xu_ly(%L, ''CHO_DUYET'', true)', c), 'TP kế hoạch', 'TBP duyệt');
  perform pg_temp.vai('99990053');
  r := kh_duyet_xu_ly(c, 'CHO_DUYET', true);
  if r -> 'duyet' ->> 'tt' <> 'DA_DUYET' or (r -> 'duyet' ->> 'lan')::int <> 1 or jsonb_array_length(r -> 'goc') <> 13 then raise exception 'KHÔNG ĐẠT 3: duyệt %', r -> 'duyet'; end if;
  raise notice 'ĐẠT 3: đủ 3 bước, sai người / sai bước bị chặn, trả về kèm lý do';

  -- 4. điều chỉnh phải có lý do, đi lại 3 bước; kế hoạch gốc không đổi
  a := r -> 'goc';
  perform pg_temp.vai('99990051');
  r := kh_so_bo(c);
  v_gd := (select jsonb_agg(case when z ->> 'gd' = '8' then z || jsonb_build_object('tay', true, 'bd_tay', pg_temp.d(40), 'kt_tay', pg_temp.d(44)) else z end) from jsonb_array_elements(r -> 'gd') z);
  p := jsonb_build_object('che_do', 'DE_XUAT', 'han_giao', han, 'gd', v_gd);
  perform pg_temp.phai_loi(format('select public.kh_so_bo_luu(%L, %L)', c, p), 'lý do', 'điều chỉnh không lý do');
  perform pg_temp.phai_loi(format('select public.kh_so_bo_luu(%L, %L)', c, p || '{"che_do":"SO_BO","ly_do_dc":"x"}'), 'kế hoạch gốc', 'quay về sơ bộ');
  r := kh_so_bo_luu(c, p || '{"ly_do_dc":"Vật tư về trễ"}');
  if r -> 'duyet' ->> 'tt' <> 'DIEU_CHINH' or r -> 'goc' <> a then raise exception 'KHÔNG ĐẠT 4: %', r -> 'duyet'; end if;
  perform kh_duyet_gui(c);
  perform pg_temp.vai('99990052'); perform kh_duyet_xu_ly(c, 'CHO_KT', true);
  perform pg_temp.vai('99990053'); r := kh_duyet_xu_ly(c, 'CHO_DUYET', true);
  if (r -> 'duyet' ->> 'lan')::int <> 2 or r -> 'goc' <> a then raise exception 'KHÔNG ĐẠT 4: lần 2 % ', r -> 'duyet'; end if;
  perform pg_temp.phai_loi('update public.kh_goc set chup = ''{}'' where lan = 1', 'không sửa được', 'sửa bản gốc');
  raise notice 'ĐẠT 4: điều chỉnh có lý do, bản gốc giữ nguyên';

  -- 5. quản trị viên duyệt thay cả hai bước, chỉ khi công tắc bật
  perform pg_temp.vai('99990051');
  r := kh_so_bo_luu(c, p || '{"ly_do_dc":"Lần nữa"}'); perform kh_duyet_gui(c);
  perform pg_temp.vai('QTV');
  perform pg_temp.phai_loi(format('select public.kh_duyet_xu_ly(%L, ''CHO_KT'', true)', c), 'Trưởng bộ phận', 'công tắc tắt');
  perform public.qtv_duyet_put(true);
  perform kh_duyet_xu_ly(c, 'CHO_KT', true); r := kh_duyet_xu_ly(c, 'CHO_DUYET', true);
  if r -> 'duyet' ->> 'dy_ten' is null or (r -> 'duyet' ->> 'lan')::int <> 3 then raise exception 'KHÔNG ĐẠT 5'; end if;
  raise notice 'ĐẠT 5: quản trị viên duyệt thay khi bật công tắc';
end $$;
rollback;
