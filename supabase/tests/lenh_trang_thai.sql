-- Kiểm thử 0060: trạng thái, cột PO, chặn in nhãn LSX chưa phát hành, phạm vi nhà máy. Mọi thay đổi đều rollback.
begin;
do $$
declare adm uuid; u uuid; it record; j jsonb; r jsonb; n int; c record;
begin
  select id into adm from profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);

  r := lsx_plan_list(null, 500);
  -- ĐẠT 1: trạng thái trùng trang Kế hoạch (lsx_gon); cột PO không còn trống với LSX gom / dự báo
  if exists (select 1 from jsonb_array_elements(r) x join lsx_gon(array(select code from lsx_plan)) g on g.code = x ->> 'code' where x ->> 'tt' is distinct from g.tt)
    then raise exception 'HỎNG 1: trạng thái khác'; end if;
  for c in select x ->> 'code' as code, x ->> 'po_nhan' as nhan, (x ->> 'gom')::boolean as gom, x ->> 'src' as src, jsonb_array_length(x -> 'pos') as npo
             from jsonb_array_elements(r) x loop
    if coalesce(c.nhan, '') = '' then raise exception 'HỎNG 1: % không có nhãn PO', c.code; end if;
    if c.src = 'DU_BAO' and c.nhan <> 'Theo dự báo' then raise exception 'HỎNG 1: % %', c.code, c.nhan; end if;
    if c.src <> 'DU_BAO' and c.gom and c.npo > 0 and c.nhan <> 'Gom ' || c.npo || ' PO' then raise exception 'HỎNG 1: % %', c.code, c.nhan; end if;
  end loop;
  raise notice 'ĐẠT 1: trạng thái và cột PO (% LSX, % gom, % theo dự báo)', jsonb_array_length(r),
    (select count(*) from jsonb_array_elements(r) x where (x ->> 'gom')::boolean), (select count(*) from jsonb_array_elements(r) x where x ->> 'src' = 'DU_BAO');

  -- ĐẠT 2: chặn in theo trạng thái duyệt; “cho phép sản xuất trước” thì in được
  select i.id, i.lsx into it from items i join lsx_plan x on x.code = i.lsx where x.duyet = 'PHAT_HANH' and x.kind = 'L' and i.cancel_at is null order by i.lsx, i.item_no limit 1;
  perform qr_log_add(jsonb_build_array(jsonb_build_object('id', it.id, 'n', 1)));
  foreach j in array array['"NHAP"'::jsonb, '"CHO_DUYET"'::jsonb] loop
    update lsx_plan set duyet = j #>> '{}', sx_truoc = false where code = it.lsx;
    begin
      perform qr_log_add(jsonb_build_array(jsonb_build_object('id', it.id, 'n', 1)));
      raise exception 'HỎNG 2: % vẫn in được', j;
    exception when others then if sqlerrm not like 'Không in được nhãn%' then raise; end if; end;
    if lsx_in_tt(array[it.lsx]) -> it.lsx ->> 'chan' is null then raise exception 'HỎNG 2: không báo lý do'; end if;
  end loop;
  update lsx_plan set sx_truoc = true where code = it.lsx;
  perform qr_log_add(jsonb_build_array(jsonb_build_object('id', it.id, 'n', 1)));
  raise notice 'ĐẠT 2: Nháp / Chờ duyệt không in được, cho phép sản xuất trước thì in được';

  -- ĐẠT 3: phạm vi nhà máy
  select id into u from profiles where role <> 'admin' order by id limit 1;
  update profiles set perms = '{"r":["data.x"]}', xem_nm = array['NMK'], locked = false, must_change_pw = false where id = u;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  select count(*) into n from jsonb_array_elements(lsx_plan_list(null, 500)) x where x ->> 'plant' <> 'NMK';
  if n > 0 then raise exception 'HỎNG 3: thấy % LSX nhà máy khác', n; end if;
  if lsx_in_tt(array(select code from lsx_plan where plant <> 'NMK')) <> '{}'::jsonb then raise exception 'HỎNG 3: lsx_in_tt'; end if;
  raise notice 'ĐẠT 3: chỉ thấy LSX của nhà máy được xem';
end $$;
rollback;
