-- =====================================================================
-- Kiểm thử lệnh F (0050). CHỈ chạy trên Supabase thử nghiệm; cả file ROLLBACK.
-- Chạy: node scripts/chay-sql.mjs --chi supabase/tests/lenh_f.sql
-- =====================================================================
begin;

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
-- số đã báo ở một công đoạn
create function pg_temp.da(p_item uuid, p_stage text) returns numeric language sql as $$
  select coalesce((select sum(qty) from public.item_stage_summary where item_id = p_item and stage = p_stage), 0) $$;
create function pg_temp.quet(p_item uuid, p_stage text, p_q numeric) returns void language sql as $$
  insert into public.progress (item_id, stage, qty, visit) values (p_item, p_stage, p_q, 1) $$;

do $$
declare a uuid; td date := public.v8_today(); kh bigint; po bigint; ln bigint; o text; it uuid; f1 text; f2 text; f3 text; fit uuid; r jsonb;
  c1 text := 'Cắt Laser THCK'; c2 text := 'Chấn THCK'; c3 text; pct0 numeric; stage0 text;
begin
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw and email not like '9999%' order by email limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  select name into c3 from public.stages where (public.stage_plant(name)).plant = 'TBCD' order by seq limit 1;
  if not exists (select 1 from public.stages where name = c2) then select name into c2 from public.stages where (public.stage_plant(name)).plant = 'THCK' and name <> c1 order by seq limit 1; end if;
  insert into public.customer (node_id, code, name) select min(id), 'TF-KH', 'Khách thử F' from public.customer_node returning id into kh;
  perform public.sp_save('{"code":"TF-A","name":"Sản phẩm F","line":"LKPT","bo_kien":10,"kien_20":40,"kien_40":100}');
  po := (public.po_save(jsonb_build_object('customer_id', kh, 'po_no', 'TF-PO', 'po_date', td::text, 'plant', 'THCK',
          'lines', jsonb_build_array(jsonb_build_object('name', 'Bộ F', 'code', 'TF-A', 'qty', 100, 'unit', 'bộ', 'due', (td + 40)::text)))) ->> 'id')::bigint;
  select id into ln from public.po_line where po_id = po;
  o := public.lsx_lap('THUONG', jsonb_build_object('src', 'PO', 'plant', 'THCK', 'line', 'LKPT', 'kind', 'L', 'start_date', td,
         'lines', jsonb_build_array(jsonb_build_object('line_id', ln, 'qty', 100, 'due', td + 40)), 'stages', jsonb_build_array(c1, c2, c3)), 'DUYET') ->> 'code';
  insert into public.items (lsx, po, po_line_id, item_no, part_code, part_name, qty_required, steps)
  values (o, 'TF-PO', ln, '1', 'TF-CT', 'Chi tiết thử F', 100, jsonb_build_array(c1, c2, c3)) returning id into it;
  perform pg_temp.quet(it, c1, 50);
  perform pg_temp.quet(it, c2, 30);
  stage0 := public.po_stage_auto(po);

  -- ===== 1. Chặn =====
  perform pg_temp.phai_loi(format($q$select public.lsx_f_tao('{"origin":"%s","item_id":"%s","qty":31,"stage_ph":"%s","stage_gay":"%s","cach":"MOI","nhom":"MAY","mo_ta":"x"}')$q$, o, it, c2, c2), 'vượt số đã làm', 'SL lỗi vượt đã làm');
  perform pg_temp.phai_loi(format($q$select public.lsx_f_tao('{"origin":"%s","item_id":"%s","qty":1,"stage_ph":"%s","stage_gay":"%s","cach":"MOI","nhom":"MAY","mo_ta":"x"}')$q$, o, it, c1, c2), 'nằm sau', 'gây lỗi sau phát hiện');
  perform pg_temp.phai_loi(format($q$select public.lsx_lap('THUONG', '{"src":"PO","plant":"THCK","line":"LKPT","kind":"F","origin":"%s"}')$q$, o), 'form', 'lsx_lap không lập F');
  raise notice 'ĐẠT 1: chặn SL vượt, thứ tự công đoạn, đường lập khác';

  -- ===== 2. Làm mới từ phôi: cấp số, phát hành, trừ LSX gốc, không tính PO =====
  f1 := public.lsx_f_tao(jsonb_build_object('origin', o, 'item_id', it, 'qty', 10, 'stage_ph', c2, 'stage_gay', c2, 'cach', 'MOI', 'nhom', 'MAY', 'mo_ta', 'chấn sai góc')) ->> 'code';
  assert f1 like 'THCK-LKPT-%-F', f1;
  assert (select duyet = 'PHAT_HANH' and origin_code = o and qty = 10 and order_name like 'F của ' || o || '%' from public.lsx_plan where code = f1), 'F phát hành ngay';
  select id into fit from public.items where lsx = f1;
  assert (select steps = jsonb_build_array(c1, c2) and qty_required = 10 from public.items where id = fit), 'F làm mới: từ đầu đến bước lỗi';
  assert pg_temp.da(it, c1) = 40 and pg_temp.da(it, c2) = 20, format('LSX gốc bị trừ: %s / %s', pg_temp.da(it, c1), pg_temp.da(it, c2));
  assert (public.lsx_line_sl(ln) ->> 'lai')::numeric = 10 and (public.lsx_line_sl(ln) ->> 'da')::numeric = 100, public.lsx_line_sl(ln)::text;
  assert public.po_stage_auto(po) = stage0 and not exists (select 1 from public.po_lsx_codes(po) z where z = f1), 'F không tính tiến độ PO';
  assert (public.po_get(po) -> 'lsx_n' ->> 'f')::int = 1, 'PO vẫn đếm lệnh F';
  assert (public.lsx_f_nhan() -> 'goc' -> o ->> 'dang')::int = 1, 'nhãn F đang làm';
  raise notice 'ĐẠT 2: F làm mới cấp số, phát hành ngay, trừ LSX gốc, không tính PO';

  -- ===== 3. F xong → cộng trả; hoàn tác → trừ lại =====
  perform pg_temp.quet(fit, c1, 10);
  assert pg_temp.da(it, c2) = 20, 'F chưa xong thì chưa bù';
  perform pg_temp.quet(fit, c2, 10);
  assert pg_temp.da(it, c1) = 50 and pg_temp.da(it, c2) = 30, format('bù lại: %s / %s', pg_temp.da(it, c1), pg_temp.da(it, c2));
  assert (public.lsx_f_nhan() -> 'goc' -> o) is null, 'xong thì hết nhãn';
  perform pg_temp.quet(fit, c2, -1);
  assert pg_temp.da(it, c2) = 20, 'hoàn tác F thì trừ lại';
  perform pg_temp.quet(fit, c2, 1);
  assert pg_temp.da(it, c2) = 30, 'xong lại thì bù lại';
  raise notice 'ĐẠT 3: F xong cộng trả đúng, hoàn tác trừ lại';

  -- ===== 4. Sửa từ công đoạn; cảnh báo trễ; không đổi SL; hủy thì cộng trả =====
  f2 := public.lsx_f_tao(jsonb_build_object('origin', o, 'item_id', it, 'qty', 5, 'stage_ph', c3, 'stage_gay', c2, 'cach', 'SUA', 'tu_stage', c2, 'nhom', 'CON_NGUOI', 'mo_ta', 'sửa', 'due_date', td + 200)) ->> 'code';
  perform pg_temp.phai_loi(format($q$select public.lsx_f_tao('%s'::jsonb)$q$, jsonb_build_object('origin', o, 'item_id', it, 'qty', 1, 'stage_ph', c3, 'stage_gay', c2, 'cach', 'SUA', 'tu_stage', c3, 'nhom', 'KHAC', 'mo_ta', 'x')), 'sau công đoạn gây lỗi', 'sửa từ công đoạn sau công đoạn gây lỗi');
  assert (select steps = jsonb_build_array(c2) from public.items where lsx = f2), 'sửa từ công đoạn: chỉ các bước phải làm lại: ' || (select steps::text from public.items where lsx = f2);
  assert pg_temp.da(it, c1) = 50 and pg_temp.da(it, c2) = 25, 'chỉ trừ từ công đoạn sửa';
  assert public.lsx_canh_bao(o)::text like '%làm trễ LSX gốc%', public.lsx_canh_bao(o)::text;
  perform pg_temp.phai_loi(format($q$update public.lsx_plan set qty = 6 where code = '%s'$q$, f2), 'không đổi được số lượng', 'đổi SL lệnh F');
  update public.lsx_plan set status = 'HUY' where code = f2;
  assert pg_temp.da(it, c2) = 30, 'hủy F thì cộng trả';
  r := public.lsx_f_bc(td, td);
  assert exists (select 1 from jsonb_array_elements(r) z where z ->> 'code' = f1 and z ->> 'nm_gay' = 'THCK' and (z ->> 'qty')::numeric = 10), 'báo cáo có F1';
  assert not exists (select 1 from jsonb_array_elements(r) z where z ->> 'code' = f2), 'F hủy không vào báo cáo';
  raise notice 'ĐẠT 4: sửa từ công đoạn, cảnh báo trễ, chặn đổi SL, hủy cộng trả, báo cáo';

  -- ===== 5. LSX gốc dừng vẫn cộng trả được; nhà máy gây lỗi khác đầu mối → cần IO =====
  perform pg_temp.quet(it, c3, 20);
  f3 := public.lsx_f_tao(jsonb_build_object('origin', o, 'item_id', it, 'qty', 2, 'stage_ph', c3, 'stage_gay', c3, 'cach', 'SUA', 'tu_stage', c3, 'nhom', 'VAT_TU', 'mo_ta', 'x')) ->> 'code';
  assert pg_temp.da(it, c3) = 18, 'trừ ở công đoạn TBCD';
  assert (public.lsx_f_cua(f3) -> 'f' ->> 'can_io')::boolean and public.lsx_f_cua(f3) -> 'f' ->> 'nm_gay' = 'TBCD', 'cần IO khi gây lỗi khác đầu mối';
  update public.lsx_plan set status = 'TAM_DUNG' where code = o;
  select id into fit from public.items where lsx = f3;
  perform pg_temp.quet(fit, c3, 2);
  assert pg_temp.da(it, c3) = 20, 'LSX gốc đang dừng vẫn cộng trả';
  raise notice 'ĐẠT 5: LSX gốc dừng vẫn cộng trả, nhãn cần IO';
end $$;

rollback;
