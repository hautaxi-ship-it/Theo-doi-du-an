-- Kiểm thử 0064: đề xuất kế hoạch từ BOM. Mọi thay đổi đều rollback.
begin;
do $$
declare adm uuid; r jsonb; r2 jsonb; c text := 'THCK-SMRM-202612-0008-L'; o text; n int; luot numeric; a jsonb; b jsonb; v_gd jsonb; bd8 date;
  -- lấy một giai đoạn trong kết quả
begin
  select id into adm from profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  delete from progress p using items i where i.id = p.item_id and i.lsx = c;
  delete from kh_lsx;
  delete from vt_ton where lsx = c;
  update items set m_han = null, dt_son = null where lsx = c;

  -- ĐẠT 1: số ngày theo khối lượng; Hàn theo cụm, Bề mặt theo lượt khi BOM thiếu số
  r := kh_so_bo(c, '{"che_do":"DE_XUAT"}');
  select sum(s.req) into luot from sx_buoc(array[c]) s where s.gd = 5;
  select z into a from jsonb_array_elements(r -> 'gd') z where z ->> 'gd' = '5';
  if (a -> 'kl' ->> 'luot')::numeric <> luot or (a ->> 'ngay')::int <> greatest(2, ceil(luot / 400)) then raise exception 'HỎNG 1: tạo phôi %', a; end if;
  select z into a from jsonb_array_elements(r -> 'gd') z where z ->> 'gd' = '8';
  if a -> 'kl' ->> 'dv' <> 'CUM' or (a -> 'kl' ->> 'thieu')::int = 0 or jsonb_array_length(a -> 'kl' -> 'cd') = 0 then raise exception 'HỎNG 1: hàn %', a; end if;
  if (select z -> 'kl' ->> 'dv' from jsonb_array_elements(r -> 'gd') z where z ->> 'gd' = '9') <> 'LUOT' then raise exception 'HỎNG 1: bề mặt'; end if;
  update items i set m_han = 1000, dt_son = 2000 where i.lsx = c and i.cancel_at is null;
  r := kh_so_bo(c, '{"che_do":"DE_XUAT"}');
  select z into a from jsonb_array_elements(r -> 'gd') z where z ->> 'gd' = '8';
  if a -> 'kl' ->> 'dv' <> 'MET' or (a ->> 'ngay')::int <> greatest(2, ceil((a -> 'kl' ->> 'sl')::numeric / 200)) then raise exception 'HỎNG 1: hàn mét %', a; end if;
  select z into b from jsonb_array_elements(r -> 'gd') z where z ->> 'gd' = '9';
  if b -> 'kl' ->> 'dv' <> 'M2' or (b ->> 'ngay')::int <> greatest(2, ceil((b -> 'kl' ->> 'sl')::numeric / 400)) then raise exception 'HỎNG 1: m² %', b; end if;
  raise notice 'ĐẠT 1: Tạo phôi % lượt; Hàn % m → % ngày; Bề mặt % m² → % ngày', luot, a -> 'kl' ->> 'sl', a ->> 'ngay', b -> 'kl' ->> 'sl', b ->> 'ngay';
  update items set m_han = null, dt_son = null where lsx = c;

  -- ĐẠT 2: tải của kế hoạch khác đã lưu: còn chỗ trước hạn thì dời, hết chỗ thì báo quá tải
  r := kh_so_bo(c, jsonb_build_object('che_do', 'DE_XUAT', 'han_giao', (v8_today() + 90)::text));
  select (z ->> 'bd')::date into bd8 from jsonb_array_elements(r -> 'gd') z where z ->> 'gd' = '8';
  select y.code into o from lsx_plan y where y.plant = 'THCK' and y.code <> c and y.status = 'DANG_CHAY' order by y.code limit 1;
  insert into kh_lsx (lsx_code, han_giao, gap, du_phong, trang_thai) values (o, v8_today() + 60, 30, 2, 'DE_XUAT');
  insert into kh_lsx_gd (lsx_code, gd, ngay, bd, kt, tai) values (o, 8, 5, bd8, bd8 + 6, 1);
  r2 := kh_so_bo(c, jsonb_build_object('che_do', 'DE_XUAT', 'han_giao', (v8_today() + 90)::text));
  select z into a from jsonb_array_elements(r2 -> 'gd') z where z ->> 'gd' = '8';
  if (a ->> 'bd')::date <= bd8 + 6 or (a ->> 'qua_tai')::boolean then raise exception 'HỎNG 2: không tránh tải % %', bd8, a; end if;
  update kh_lsx_gd set bd = v8_today(), kt = v8_today() + 200 where lsx_code = o;
  select z into a from jsonb_array_elements(kh_so_bo(c, jsonb_build_object('che_do', 'DE_XUAT', 'han_giao', (v8_today() + 90)::text)) -> 'gd') z where z ->> 'gd' = '8';
  if not (a ->> 'qua_tai')::boolean then raise exception 'HỎNG 2: không báo quá tải %', a; end if;
  raise notice 'ĐẠT 2: Hàn dời từ % để tránh tải; hết chỗ thì báo % %% năng lực', bd8, round((a ->> 'pt')::numeric * 100);
  delete from kh_lsx where lsx_code = o;

  -- ĐẠT 3: chờ vật tư
  update items set material = 'THU', kl_dh = 100 where lsx = c and cancel_at is null;
  insert into vt_ton (lsx, vat_lieu, quy_cach, ton, ngay_ve)
  select c, t.material, concat_ws(' · ', nullif(t.shape, ''), 'Ø' || nullif(t.dn, ''), 'DT ' || nullif(t.dt, ''), 'dày ' || nullif(t.dim_t, '')), 0, v8_today() + 20
    from items t where t.lsx = c and t.cancel_at is null and not exists (select 1 from items k where k.parent_id = t.id and k.cancel_at is null)
   group by 1, 2, 3;
  r := kh_so_bo(c, jsonb_build_object('che_do', 'DE_XUAT', 'han_giao', (v8_today() + 90)::text));
  if (r -> 'vat_tu' ->> 'thieu')::int = 0 or (select (z ->> 'bd')::date from jsonb_array_elements(r -> 'gd') z where z ->> 'gd' = '5') <= v8_today() + 20
    then raise exception 'HỎNG 3: %', r -> 'vat_tu'; end if;
  raise notice 'ĐẠT 3: thiếu vật tư về ngày % thì Tạo phôi bắt đầu sau đó', r -> 'vat_tu' ->> 've';
  delete from vt_ton where lsx = c;

  -- ĐẠT 4: lưu đề xuất, giữ bản sơ bộ; ngày sửa tay không bị tính đè
  r := kh_so_bo(c, jsonb_build_object('che_do', 'DE_XUAT', 'han_giao', (v8_today() + 90)::text));
  v_gd := (select jsonb_agg(case when z ->> 'gd' = '8' then z || jsonb_build_object('tay', true, 'bd_tay', (v8_today() + 30)::text, 'kt_tay', (v8_today() + 33)::text) else z - 'bd' - 'kt' end)
             from jsonb_array_elements(r -> 'gd') z);
  r := kh_so_bo_luu(c, jsonb_build_object('che_do', 'DE_XUAT', 'han_giao', (v8_today() + 90)::text, 'gd', v_gd));
  if r ->> 'trang_thai' <> 'DE_XUAT' or jsonb_array_length(r -> 'so_bo') <> 13 then raise exception 'HỎNG 4: lưu %', r ->> 'trang_thai'; end if;
  r := kh_so_bo(c);
  select z into a from jsonb_array_elements(r -> 'gd') z where z ->> 'gd' = '8';
  select z into b from jsonb_array_elements(r -> 'gd') z where z ->> 'gd' = '9';
  if r ->> 'che_do' <> 'DE_XUAT' or not (a ->> 'tay')::boolean or (a ->> 'bd')::date <> v8_today() + 30 or (b ->> 'bd')::date <= v8_today() + 30
    then raise exception 'HỎNG 4: sửa tay % %', a, b; end if;
  select count(*) into n from kh_lsx_gd where lsx_code = c and tai > 0;
  if n = 0 then raise exception 'HỎNG 4: không lưu phần năng lực'; end if;
  -- tính lại theo đề xuất: bỏ ngày sửa tay
  v_gd := (select jsonb_agg(z || '{"tay":false,"bd_tay":null,"kt_tay":null}') from jsonb_array_elements(r -> 'gd') z);
  r := kh_so_bo(c, jsonb_build_object('che_do', 'DE_XUAT', 'gd', v_gd));
  if exists (select 1 from jsonb_array_elements(r -> 'gd') z where (z ->> 'tay')::boolean) then raise exception 'HỎNG 4: không bỏ được sửa tay'; end if;
  raise notice 'ĐẠT 4: lưu đề xuất, giữ sơ bộ và ngày sửa tay; tính lại thì bỏ';

  -- ĐẠT 5: chưa có chi tiết thì không đề xuất
  select y.code into o from lsx_plan y where y.status = 'DANG_CHAY' and not exists (select 1 from items i where i.lsx = y.code) limit 1;
  begin perform kh_so_bo(o, '{"che_do":"DE_XUAT"}'); raise exception 'HỎNG 5: đề xuất không chi tiết';
  exception when others then if sqlerrm like 'HỎNG%' then raise; end if; end;
  raise notice 'ĐẠT 5: LSX chưa có chi tiết không đề xuất được';
end $$;
rollback;
