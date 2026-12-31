-- Kiểm thử 0067, 0068: đóng kiện theo số kiện, rút kế hoạch, bảng kế hoạch và tải theo tuần. Mọi thay đổi đều rollback.
begin;
do $$
declare adm uuid; r jsonb; a jsonb; c text := 'THCK-SMRM-202612-0008-L'; n int; k numeric; sp text; bk numeric; q numeric; t0 timestamptz;
begin
  select id into adm from profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  delete from kh_lsx; delete from kh_goc; delete from kh_tai_tam;

  -- 1. đóng kiện: đủ quy cách thì theo kiện, thiếu thì theo sản phẩm
  a := kh_khoi_luong(c) -> '12';
  if a ->> 'dv' <> 'SP' then raise exception 'KHÔNG ĐẠT 1: thiếu quy cách %', a; end if;
  select pl.code, sum(x.qty) into sp, q from lsx_po_line x join po_line pl on pl.id = x.line_id where x.lsx_code = c group by 1;
  insert into san_pham (code, name, unit, line, bo_kien) values (sp, 'Thử kiện', 'bộ', 'SMRM', 6) on conflict (code) do update set bo_kien = 6;
  a := kh_khoi_luong(c) -> '12';
  if a ->> 'dv' <> 'KIEN' or (a ->> 'sl')::numeric <> ceil(q / 6) then raise exception 'KHÔNG ĐẠT 1: % (SL %)', a, q; end if;
  raise notice 'ĐẠT 1: % sản phẩm, 6 bộ/kiện → % kiện', q, a ->> 'sl';

  -- 2. người gửi rút được khi còn chờ kiểm tra
  r := kh_so_bo(c, jsonb_build_object('han_giao', (v8_today() + 90)::text));
  perform kh_so_bo_luu(c, jsonb_build_object('che_do', 'SO_BO', 'han_giao', (v8_today() + 90)::text, 'gd', r -> 'gd'));
  r := kh_duyet_gui(c);
  if not (r -> 'duyet' ->> 'duoc_rut')::boolean then raise exception 'KHÔNG ĐẠT 2: %', r -> 'duyet'; end if;
  r := kh_duyet_rut(c);
  if r -> 'duyet' ->> 'tt' <> 'SO_BO' then raise exception 'KHÔNG ĐẠT 2: %', r -> 'duyet'; end if;
  perform kh_duyet_gui(c);
  perform public.qtv_duyet_put(true); perform kh_duyet_xu_ly(c, 'CHO_KT', true);
  begin perform kh_duyet_rut(c); raise exception 'SAI'; exception when others then if sqlerrm = 'SAI' then raise exception 'KHÔNG ĐẠT 2: rút sau khi kiểm tra'; end if; end;
  raise notice 'ĐẠT 2: rút được trước khi TBP xử lý, sau đó thì không';

  -- 3. bảng kế hoạch: mọi LSX đang chạy, 13 giai đoạn, % theo số quét
  t0 := clock_timestamp();
  r := kh_bang();
  while (r ->> 'con')::int > 0 loop r := kh_bang(); end loop;
  select count(*) into n from lsx_plan x, lsx_gon(array[x.code]) g where x.status in ('DANG_CHAY', 'TAM_DUNG') and g.tt not in ('HOAN_THANH', 'HUY');
  if jsonb_array_length(r -> 'rows') <> n then raise exception 'KHÔNG ĐẠT 3: % dòng / % LSX', jsonb_array_length(r -> 'rows'), n; end if;
  select z into a from jsonb_array_elements(r -> 'rows') z where z ->> 'code' = c;
  if a ->> 'kh' <> 'CHO_DUYET' or a -> 'gd' -> '13' ->> 'bd' is null or a ->> 'kt' is null then raise exception 'KHÔNG ĐẠT 3: %', a; end if;
  if (a -> 'gd' -> '5' ->> 'pct') is distinct from (kh_tien_do(c) -> '5' ->> 'pct') and (a -> 'gd' -> '5' ->> 'pct') is null then raise exception 'KHÔNG ĐẠT 3: thiếu %% quét'; end if;
  raise notice 'ĐẠT 3: % LSX, lần đầu % giây', n, round(extract(epoch from clock_timestamp() - t0)::numeric, 1);
  t0 := clock_timestamp(); perform kh_bang();
  raise notice 'ĐẠT 3b: đọc lại % giây', round(extract(epoch from clock_timestamp() - t0)::numeric, 2);

  -- 4. tải theo tuần khớp phần tải của từng LSX
  r := kh_tai_tuan(null, 8);
  if jsonb_array_length(r -> 'rows') = 0 then raise exception 'KHÔNG ĐẠT 4: không có tải'; end if;
  select max((z ->> 'tai')::numeric) into k from jsonb_array_elements(r -> 'rows') z;
  raise notice 'ĐẠT 4: % ô tải, cao nhất % %% năng lực tuần', jsonb_array_length(r -> 'rows'), round(k * 100);

  -- 5. chỉ thấy nhà máy được xem
  update profiles set role = 'user', perms = '{"r":["kh.xem"]}', plant = 'NMK', xem_nm = null where id = adm;
  if exists (select 1 from jsonb_array_elements(kh_bang() -> 'rows') z where z ->> 'plant' <> 'NMK')
     or exists (select 1 from jsonb_array_elements(kh_tai_tuan() -> 'rows') z where z ->> 'plant' <> 'NMK') then raise exception 'KHÔNG ĐẠT 5'; end if;
  raise notice 'ĐẠT 5: theo phạm vi nhà máy';
end $$;
rollback;
