-- =====================================================================
-- Kiểm thử Mốc 5C: dự báo, LSX gom nhiều PO, phân bổ thành phẩm, chuyến cont (0045–0047).
-- CHỈ chạy trên Supabase thử nghiệm. Cả file nằm trong MỘT giao dịch và ROLLBACK: không để lại dữ liệu.
-- Chạy: node scripts/chay-sql.mjs --chi supabase/tests/gom.sql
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
create function pg_temp.po(p_no text, p_cus bigint, p_qty numeric, p_due date, p_sp text default 'T5C-A', p_plant text default 'THCK') returns bigint
language plpgsql as $$
begin
  return (public.po_save(jsonb_build_object('customer_id', p_cus, 'po_no', p_no, 'po_date', public.v8_today()::text, 'plant', p_plant,
    'lines', jsonb_build_array(jsonb_build_object('name', 'Bộ ' || p_sp, 'code', p_sp, 'qty', p_qty, 'unit', 'bộ', 'due', p_due::text)))) ->> 'id')::bigint;
end $$;
create function pg_temp.dong(p_po bigint) returns bigint language sql as $$ select id from public.po_line where po_id = p_po order by seq limit 1 $$;
create function pg_temp.pb(c text, p_po bigint) returns numeric language sql as $$
  select coalesce((select qty from public.lsx_po_line where lsx_code = c and line_id = pg_temp.dong(p_po)), 0) $$;
-- làm xong n bộ ở công đoạn cuối của chi tiết đầu tiên
create function pg_temp.xong(c text, n numeric) returns void language sql as $$
  insert into public.item_stage_summary (item_id, stage, visit, k, qty)
  select id, 'Hàn THCK', 1, 0, n from public.items where lsx = c limit 1
  on conflict (item_id, stage, visit) do update set qty = excluded.qty $$;

-- cảnh báo hạn giao (bỏ cảnh báo "chưa có người quét", 0054)
create function pg_temp.cb(p text) returns jsonb language sql as
$f$ select coalesce(jsonb_agg(e order by o), '[]'::jsonb) from jsonb_array_elements(public.lsx_canh_bao(p)) with ordinality t(e, o) where e::text not like '%người quét%' $f$;

do $$
declare a uuid; td date := public.v8_today(); t0 date := public.tuan_dau(public.v8_today()); kh bigint; kh2 bigint; p1 bigint; p2 bigint; p3 bigint; p4 bigint; p5 bigint;
  pk bigint; psp bigint; c text; c2 text; f4 text; f2 text; r jsonb; h bigint; h2 bigint; n int; w date; m date; m2 date; fc numeric; x public.lsx_plan;
begin
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw and email not like '9999%' order by email limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  insert into public.customer (node_id, code, name) select min(id), 'T5C-KH', 'Khách thử 5C' from public.customer_node returning id into kh;
  insert into public.customer (node_id, code, name) select min(id), 'T5C-KH2', 'Khách khác 5C' from public.customer_node returning id into kh2;
  perform public.sp_save('{"code":"T5C-A","name":"Sản phẩm A","line":"LKPT","bo_kien":10,"kien_20":40,"kien_40":100}');
  perform public.sp_save('{"code":"T5C-B","name":"Sản phẩm B","line":"LKPT","bo_kien":5,"kien_20":40,"kien_40":100}');

  -- ===== 0. Dòng sản phẩm: bắt buộc, chỉ 12 dòng, không đổi khi đã có LSX =====
  perform pg_temp.phai_loi($q$select public.sp_save('{"code":"T5C-X","name":"X","line":"CCTR"}')$q$, 'dòng sản phẩm', 'mã dòng tự đặt');
  perform pg_temp.phai_loi($q$select public.sp_save('{"code":"T5C-X","name":"X"}')$q$, 'dòng sản phẩm', 'thiếu dòng');

  -- ===== 1. Gom đúng điều kiện; chặn khác khách / khác sản phẩm ở máy chủ =====
  p1 := pg_temp.po('T5C-1', kh, 300, t0 + 20);
  p2 := pg_temp.po('T5C-2', kh, 200, t0 + 16);
  p3 := pg_temp.po('T5C-3', kh, 500, t0 + 24);
  pk := pg_temp.po('T5C-K', kh2, 100, t0 + 18);
  psp := pg_temp.po('T5C-S', kh, 100, t0 + 18, 'T5C-B');
  perform pg_temp.phai_loi(format($q$select public.lsx_gom_tao(jsonb_build_object('nguon','PO','plant','THCK','customer_id',%s,'sp_code','T5C-A','tuan','%s',
    'lines', jsonb_build_array(jsonb_build_object('line_id',%s,'qty',300), jsonb_build_object('line_id',%s,'qty',50))))$q$, kh, t0 + 7, pg_temp.dong(p1), pg_temp.dong(pk)),
    'khác khách hàng', 'gom khác khách');
  perform pg_temp.phai_loi(format($q$select public.lsx_gom_tao(jsonb_build_object('nguon','PO','plant','THCK','customer_id',%s,'sp_code','T5C-A','tuan','%s',
    'lines', jsonb_build_array(jsonb_build_object('line_id',%s,'qty',50))))$q$, kh, t0 + 7, pg_temp.dong(psp)), 'khác sản phẩm', 'gom khác sản phẩm');
  perform pg_temp.phai_loi(format($q$select public.lsx_gom_tao(jsonb_build_object('nguon','PO','plant','THCK','customer_id',%s,'sp_code','T5C-A','tuan','%s','qty',600,
    'lines', jsonb_build_array(jsonb_build_object('line_id',%s,'qty',300))))$q$, kh, t0 + 7, pg_temp.dong(p1)), 'lý do', 'làm dư phải có lý do');
  c := public.lsx_gom_tao(jsonb_build_object('nguon', 'PO', 'plant', 'THCK', 'customer_id', kh, 'sp_code', 'T5C-A', 'tuan', t0 + 7, 'qty', 1100,
         'vuot_ly_do', 'DU_PHONG', 'vuot_ghi_chu', 'làm dư 100', 'lines', jsonb_build_array(
           jsonb_build_object('line_id', pg_temp.dong(p1), 'qty', 300), jsonb_build_object('line_id', pg_temp.dong(p2), 'qty', 200),
           jsonb_build_object('line_id', pg_temp.dong(p3), 'qty', 500)))) ->> 'code';
  select * into x from public.lsx_plan where code = c;
  assert x.due_date = t0 + 16, format('hạn LSX = hạn sớm nhất, đang %s', x.due_date);
  assert x.order_name like 'Sản phẩm A · Tuần %', x.order_name;
  assert (select count(*) from public.lsx_dot where lsx_code = c) = 3, 'mỗi hạn giao một đợt';
  assert (select count(*) from public.po_lsx_codes(p1)) = 1, 'PO thấy lệnh gom';
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, qty_per_product, steps) values (c, '', '1', 'T5C-CT', 'Chi tiết A', 1, 2, '["Hàn THCK"]');
  assert (select qty_required from public.items where lsx = c) = 2200, 'BOM chung: SL cần = SL lệnh × định mức';
  perform public.lsx_trinh(c);
  perform public.lsx_duyet(c, true);
  raise notice 'ĐẠT 1: gom đúng điều kiện, chặn khác khách / khác sản phẩm, làm dư cần lý do';

  -- ===== 1b. Chặn khác dòng (lệnh gom và lệnh thường); cảnh báo tuần sau hạn giao, hạn PO cách xa =====
  perform pg_temp.phai_loi(format($q$select public.lsx_gom_tao(jsonb_build_object('nguon','PO','plant','THCK','customer_id',%s,'sp_code','T5C-B','tuan','%s','line','CHAS',
    'lines', jsonb_build_array(jsonb_build_object('line_id',%s,'qty',100))))$q$, kh, t0 + 7, pg_temp.dong(psp)), 'thuộc dòng', 'gom khác dòng');
  perform pg_temp.phai_loi(format($q$select public.lsx_tao(jsonb_build_object('src','PO','plant','THCK','line','CHAS','kind','L',
    'lines', jsonb_build_array(jsonb_build_object('line_id',%s,'qty',100,'due','%s')), 'start_date','%s'))$q$, pg_temp.dong(psp), t0 + 18, td), 'thuộc dòng', 'lệnh thường khác dòng');
  perform pg_temp.phai_loi($q$select public.sp_save('{"code":"T5C-A","name":"Sản phẩm A","line":"CHAS"}')$q$, 'không đổi sang dòng', 'đổi dòng khi đã có LSX');
  assert jsonb_array_length(pg_temp.cb(c)) = 0, pg_temp.cb(c)::text;
  update public.lsx_plan set tuan = t0 + 21 where code = c;      -- hạn sớm nhất t0 + 16
  assert pg_temp.cb(c) ->> 0 like 'Tuần sản xuất bắt đầu%sau hạn giao%', pg_temp.cb(c)::text;
  update public.lsx_plan set tuan = t0 + 7 where code = c;
  update public.po_line set due = t0 + 45 where id = pg_temp.dong(p3);
  assert pg_temp.cb(c) ->> 0 like '%cách nhau 29 ngày%', pg_temp.cb(c)::text;
  update public.po_line set due = t0 + 24 where id = pg_temp.dong(p3);
  r := public.lsx_gom_ung(jsonb_build_object('plant', 'THCK', 'customer_id', kh, 'sp_code', 'T5C-A', 'tuan', t0 + 7, 'code', c));
  assert (select count(*) from jsonb_array_elements(r -> 'lines') z where (z ->> 'cua_lenh')::boolean and (z ->> 'con')::numeric = (z ->> 'qty')::numeric and (z -> 'sl' ->> 'da')::numeric = 0) = 3,
         'sửa lệnh: số đã lập không tính lệnh này: ' || (r -> 'lines')::text;
  raise notice 'ĐẠT 1b: chặn khác dòng, cảnh báo đúng';

  -- ===== 2. Phân bổ thành phẩm theo hạn giao: PO2 (hạn sớm) trước, rồi PO1, PO3 =====
  perform pg_temp.xong(c, 700);                     -- 700 chi tiết = 350 bộ
  assert public.po_line_co(pg_temp.dong(p2)) = 200, format('PO2 đủ 200, đang %s', public.po_line_co(pg_temp.dong(p2)));
  assert public.po_line_co(pg_temp.dong(p1)) = 150, format('PO1 được 150, đang %s', public.po_line_co(pg_temp.dong(p1)));
  assert public.po_line_co(pg_temp.dong(p3)) = 0, 'PO3 chưa có hàng';
  r := public.lsx_chi_tiet(c);
  assert jsonb_array_length(r -> 'lines') = 3, 'chi tiết lệnh gom có 3 dòng';
  assert (select count(*) from jsonb_array_elements(r -> 'lsx' -> 'hm') e(v) where (v ->> 'pct')::numeric >= 100) = 1, 'chỉ dòng đủ hàng là 100%';
  r := public.lsx_gom_chi_tiet(c);
  assert (r ->> 'chua_pb')::numeric = 100 and (r ->> 'xong')::numeric = 350, r::text;
  assert (public.po_get(p2) -> 'lines' -> 0 ->> 'co')::numeric = 200, 'trang PO hiện đúng số đã có';
  raise notice 'ĐẠT 2: phân bổ theo hạn giao đúng, trang PO đúng';

  -- ===== 3. PO mới gắn vào phần còn dư; hết dư thì không gắn =====
  p4 := pg_temp.po('T5C-4', kh, 80, t0 + 30);
  assert pg_temp.pb(c, p4) = 80, format('PO4 tự nhận 80 từ phần dư, đang %s', pg_temp.pb(c, p4));
  p5 := pg_temp.po('T5C-5', kh, 90, t0 + 31);
  assert pg_temp.pb(c, p5) = 20, format('PO5 chỉ còn 20, đang %s', pg_temp.pb(c, p5));
  -- sửa PO (đổi hạn) giữ nguyên phân bổ
  perform public.po_save(jsonb_build_object('id', p4, 'customer_id', kh, 'po_no', 'T5C-4', 'po_date', td::text, 'plant', 'THCK',
    'lines', jsonb_build_array(jsonb_build_object('id', pg_temp.dong(p4), 'name', 'Bộ T5C-A', 'code', 'T5C-A', 'qty', 80, 'unit', 'bộ', 'due', (t0 + 33)::text))));
  assert pg_temp.pb(c, p4) = 80 and pg_temp.pb(c, p5) = 20, 'sửa PO không xáo phân bổ';
  perform pg_temp.phai_loi(format($q$select public.lsx_gom_gan('%s', jsonb_build_array(jsonb_build_object('line_id',%s,'qty',300),
    jsonb_build_object('line_id',%s,'qty',200), jsonb_build_object('line_id',%s,'qty',500), jsonb_build_object('line_id',%s,'qty',80),
    jsonb_build_object('line_id',%s,'qty',50)))$q$, c, pg_temp.dong(p1), pg_temp.dong(p2), pg_temp.dong(p3), pg_temp.dong(p4), pg_temp.dong(p5)),
    'vượt số lượng của LSX', 'phân bổ quá SL lệnh');
  raise notice 'ĐẠT 3: PO mới gắn vào phần dư, không vượt SL lệnh';

  -- ===== 4. Khóa kế hoạch: đóng băng phải đề nghị; chắc chắn sửa thẳng =====
  update public.lsx_plan set tuan = t0 where code = c;
  perform pg_temp.phai_loi(format($q$select public.lsx_ke_hoach_put('%s', '{"qty": 1200}')$q$, c), 'ĐÓNG BĂNG', 'đóng băng');
  perform public.lsx_gom_de_nghi(c, '{"qty": 1200, "reason": "khách cần thêm"}');
  perform public.lsx_de_nghi_duyet((select id from public.lsx_request where lsx_code = c and status = 'CHO_DUYET'), true);
  assert (select qty from public.lsx_plan where code = c) = 1200 and (select qty_required from public.items where lsx = c) = 2400, 'duyệt đề nghị thì đổi SL và BOM';
  assert pg_temp.pb(c, p5) = 20, 'đổi SL không tự đổi phân bổ';
  update public.lsx_plan set tuan = t0 + 7 where code = c;
  perform public.lsx_ke_hoach_put(c, '{"qty": 1120}');
  perform pg_temp.phai_loi(format($q$select public.lsx_ke_hoach_put('%s', '{"qty": 900}')$q$, c), 'đã phân bổ', 'giảm dưới số đã phân bổ');
  perform pg_temp.phai_loi(format($q$select public.lsx_ke_hoach_put('%s', '{"qty": 1500}')$q$, c), 'đề nghị', 'tăng vượt số có PO');
  raise notice 'ĐẠT 4: vùng đóng băng / chắc chắn đúng';

  -- sửa số lượng và phân bổ trong một lần lưu (giảm SL: ghi phân bổ trước)
  perform public.lsx_ke_hoach_put(c, jsonb_build_object('qty', 1000, 'lines', jsonb_build_array(
    jsonb_build_object('line_id', pg_temp.dong(p1), 'qty', 300), jsonb_build_object('line_id', pg_temp.dong(p2), 'qty', 200), jsonb_build_object('line_id', pg_temp.dong(p3), 'qty', 500))));
  assert (select qty from public.lsx_plan where code = c) = 1000 and (select sum(qty) from public.lsx_po_line where lsx_code = c) = 1000, 'sửa SL + phân bổ';

  -- ===== 5. Dự báo: phiên bản, cảnh báo, đề nghị đúng vùng =====
  m := public.tuan_thang(t0 + 35); m2 := public.tuan_thang(t0 + 7);
  r := public.du_bao_save(jsonb_build_object('customer_id', kh, 'plant', 'THCK', 'rows', jsonb_build_array(
         jsonb_build_object('sp_code', 'T5C-B', 'thang', m, 'qty', 400), jsonb_build_object('sp_code', 'T5C-B', 'thang', m2, 'qty', 400))));
  h := (r ->> 'id')::bigint;
  fc := ceil(400.0 / public.thang_so_tuan(m));
  f4 := public.lsx_gom_tao(jsonb_build_object('nguon', 'DU_BAO', 'plant', 'THCK', 'customer_id', kh, 'sp_code', 'T5C-B', 'tuan', t0 + 35, 'qty', fc)) ->> 'code';
  f2 := public.lsx_gom_tao(jsonb_build_object('nguon', 'DU_BAO', 'plant', 'THCK', 'customer_id', kh, 'sp_code', 'T5C-B', 'tuan', t0 + 7,
          'qty', ceil(400.0 / public.thang_so_tuan(m2)))) ->> 'code';
  assert (select duyet from public.lsx_plan where code = f4) = 'NHAP', 'lệnh theo dự báo phải qua duyệt';
  perform pg_temp.phai_loi(format($q$select public.du_bao_save(jsonb_build_object('customer_id',%s,'plant','THCK','rows',
    jsonb_build_array(jsonb_build_object('sp_code','T5C-B','thang','%s','qty',600))))$q$, kh, m), 'lý do', 'phiên bản mới phải có lý do');
  r := public.du_bao_save(jsonb_build_object('customer_id', kh, 'plant', 'THCK', 'reason', 'khách tăng', 'rows', jsonb_build_array(
         jsonb_build_object('sp_code', 'T5C-B', 'thang', m, 'qty', 600), jsonb_build_object('sp_code', 'T5C-B', 'thang', m2, 'qty', 600))));
  assert (r ->> 'ver')::int = 2, r::text;
  assert (select qty from public.lsx_plan where code = f4) > fc, 'lệnh nháp vùng Dự kiến tự cập nhật';
  assert exists (select 1 from public.lsx_request where lsx_code = f2 and kind = 'DOI_KH' and status = 'CHO_DUYET'), 'vùng Chắc chắn: tạo đề nghị';
  assert not exists (select 1 from public.lsx_request where lsx_code = f4 and status = 'CHO_DUYET'), 'đã tự sửa thì không tạo đề nghị';
  assert jsonb_array_length(public.du_bao_lich_su(h)) = 2, 'đủ 2 phiên bản';
  select count(*) into n from jsonb_array_elements(public.du_bao_bang(jsonb_build_object('tu', date_trunc('month', td), 'thang', 4)) -> 'rows') z
   where z ->> 'sp_code' = 'T5C-B' and (z ->> 'du_bao')::numeric = 600;
  assert n >= 1, 'bảng dự báo hiện phiên bản mới';
  raise notice 'ĐẠT 5: dự báo có phiên bản, đề nghị đúng vùng';

  -- ===== 6. Chuyến cont: lấp đầy, đủ hàng, BBGH theo từng PO =====
  h2 := (public.chuyen_save(jsonb_build_object('customer_id', kh, 'plant', 'THCK', 'loai', '40', 'ngay_dong', td::text, 'etd', (td + 2)::text,
          'lines', jsonb_build_array(jsonb_build_object('line_id', pg_temp.dong(p2), 'qty', 200), jsonb_build_object('line_id', pg_temp.dong(p1), 'qty', 300)))) ->> 'id')::bigint;
  select public.chuyen_row(z) into r from public.chuyen z where z.id = h2;
  assert (r ->> 'lap_day')::numeric = 50 and (r ->> 'kien')::numeric = 50, 'lấp đầy 50/100 kiện: ' || (r ->> 'lap_day');
  assert not (r ->> 'du_hang')::boolean and r ->> 'tt' = 'DU_KIEN', 'PO1 mới có 150/300';
  assert jsonb_array_length(r -> 'canh_bao') > 0, 'cảnh báo chưa đủ hàng sát ngày đóng';
  perform pg_temp.phai_loi(format('select public.chuyen_status(%s, ''DA_DONG'')', h2), 'chưa đủ hàng', 'đóng cont khi thiếu hàng');
  perform pg_temp.phai_loi(format($q$select public.chuyen_save(jsonb_build_object('customer_id',%s,'plant','THCK','ngay_dong','%s',
    'lines', jsonb_build_array(jsonb_build_object('line_id',%s,'qty',1))))$q$, kh, td, pg_temp.dong(p2)), 'chưa ghép', 'ghép quá số PO');
  perform pg_temp.xong(c, 1100);                    -- 550 bộ
  select public.chuyen_row(z) into r from public.chuyen z where z.id = h2;
  assert r ->> 'tt' = 'DU_HANG', r ->> 'tt';
  r := public.chuyen_bbgh(h2);
  assert jsonb_array_length(r) = 2, 'mỗi PO một BBGH: ' || r::text;
  assert (select sum(l.qty) from public.bb_note_line l join public.bb_note b on b.id = l.note_id where b.chuyen_id = h2 and b.po_id = p1) = 300, 'BBGH PO1 đúng SL';
  assert (select sum(l.qty) from public.bb_note_line l join public.bb_note b on b.id = l.note_id where b.chuyen_id = h2 and b.po_id = p2) = 200, 'BBGH PO2 đúng SL';
  perform pg_temp.phai_loi(format('select public.chuyen_bbgh(%s)', h2), 'đã có BBGH', 'không lập trùng');
  -- BBGH vẫn chặn giao vượt SL PO
  perform pg_temp.phai_loi(format($q$select public.bbgh_save(jsonb_build_object('delivery_id',%s,'doc_no','T5C-VUOT','deliver_date','%s',
    'lines', jsonb_build_array(jsonb_build_object('line_id',%s,'qty',201))))$q$, (select id from public.po_delivery where po_id = p2 limit 1), td, pg_temp.dong(p2)),
    'vượt số còn lại', 'BBGH vượt PO');
  perform public.chuyen_status(h2, 'DA_DONG');
  perform public.chuyen_status(h2, 'DA_XUAT');
  raise notice 'ĐẠT 6: chuyến cont tính đúng, BBGH theo từng PO, chặn vượt';

  -- ===== 7. Hủy PO trả lại phần phân bổ; số theo nhà máy khớp toàn khối; các màn kế hoạch chạy được =====
  perform public.po_set_status(p5, 'HUY', 'khách hủy');
  assert pg_temp.pb(c, p5) = 0, 'hủy PO thì trả phần phân bổ';
  r := public.lsx_tuan_bang(jsonb_build_object('tu', t0, 'so_tuan', 8));
  assert jsonb_array_length(r -> 'tuan') = 8 and jsonb_array_length(r -> 'rows') >= 2, 'lưới tuần';
  assert (select coalesce(sum((v ->> 'lsx')::numeric), 0) from jsonb_array_elements(r -> 'rows') z cross join lateral jsonb_each(z -> 'o') e(k, v))
       = (select coalesce(sum(qty), 0) from public.lsx_plan where gom and status <> 'HUY' and tuan between t0 and t0 + 49), 'tổng 3 nhà máy = toàn khối';
  assert (select sum(jsonb_array_length(public.lsx_tuan_bang(jsonb_build_object('tu', t0, 'nm', p)) -> 'rows')) from unnest(array['THCK','NMK','TBCD']) p) = jsonb_array_length(r -> 'rows'), 'tách nhà máy khớp toàn khối';
  assert exists (select 1 from jsonb_array_elements(public.lsx_ds(jsonb_build_object('q', 'Khách thử 5C')) -> 'lsx') z where z ->> 'code' = c), 'danh sách LSX tìm theo khách';
  perform public.lsx_gantt(jsonb_build_object('q', c));
  perform public.lsx_can_tai();
  perform public.lsx_tq();
  perform public.lsx_bang();
  perform public.po_list('{}');
  perform public.lsx_gom_ung(jsonb_build_object('plant', 'THCK', 'customer_id', kh, 'sp_code', 'T5C-A', 'tuan', t0 + 7));
  perform public.lsx_gom_chon('THCK');
  perform public.chuyen_list();
  perform public.chuyen_goi_y(kh, 'THCK');
  raise notice 'ĐẠT 7: hủy PO, số theo nhà máy, các màn kế hoạch';
  -- ===== 8. Lưu nháp / trình / duyệt luôn trong một lần (0049) =====
  perform public.sp_save('{"code":"T5C-C","name":"Sản phẩm C","line":"LKPT","bo_kien":10,"kien_20":40,"kien_40":100}');
  p4 := pg_temp.po('T5C-8', kh, 40, t0 + 30, 'T5C-C');
  r := public.lsx_gom_ung(jsonb_build_object('plant', 'THCK', 'customer_id', kh, 'sp_code', 'T5C-C', 'tuan', t0 + 14));
  assert exists (select 1 from jsonb_array_elements(r -> 'lines') z where z ->> 'name' = 'Bộ T5C-C'), 'dòng PO có tên hạng mục: ' || (r -> 'lines')::text;
  declare pj jsonb := jsonb_build_object('nguon', 'PO', 'plant', 'THCK', 'customer_id', kh, 'sp_code', 'T5C-C', 'tuan', t0 + 14,
      'lines', jsonb_build_array(jsonb_build_object('line_id', pg_temp.dong(p4), 'qty', 10)));
    pt jsonb := jsonb_build_object('src', 'PO', 'plant', 'THCK', 'line', 'LKPT', 'kind', 'M', 'start_date', td,
      'lines', jsonb_build_array(jsonb_build_object('line_id', pg_temp.dong(p4), 'qty', 1, 'due', t0 + 30)));
    m1 text;
  begin
    m1 := public.lsx_lap('GOM', pj, 'NHAP') ->> 'code';
    assert (select duyet from public.lsx_plan where code = m1) = 'NHAP', 'lưu nháp';
    m1 := public.lsx_lap('GOM', pj, 'TRINH') ->> 'code';
    assert (select duyet from public.lsx_plan where code = m1) = 'CHO_DUYET', 'tạo và trình';
    m1 := public.lsx_lap('GOM', pj, 'DUYET') ->> 'code';
    assert (select duyet from public.lsx_plan where code = m1) = 'PHAT_HANH', 'tạo và duyệt luôn';
    m1 := public.lsx_lap('THUONG', pt, 'DUYET') ->> 'code';
    assert (select duyet from public.lsx_plan where code = m1) = 'PHAT_HANH', 'lệnh thường duyệt luôn';
    m1 := public.lsx_lap('CHUYEN_L', jsonb_build_object('code', m1, 'due_date', t0 + 30,
        'lines', jsonb_build_array(jsonb_build_object('line_id', pg_temp.dong(p4), 'qty', 5))), 'TRINH') ->> 'code';
    assert (select duyet from public.lsx_plan where code = m1) = 'CHO_DUYET', 'chuyển L và trình';
    r := public.lsx_lap('THUONG', jsonb_build_object('src', 'BLD', 'plant', 'THCK', 'line', 'LKPT', 'kind', 'L', 'purpose', 'thử 0049'), 'DUYET');
    assert (select duyet from public.lsx_plan where code = r ->> 'code') is not null, 'đề xuất duyệt luôn cấp số: ' || r::text;
    update public.app_settings set value = '{"on": false}' where key = 'qtv_duyet';
    select count(*) into n from public.lsx_plan;
    perform pg_temp.phai_loi(format($q$select public.lsx_lap('GOM', '%s'::jsonb, 'DUYET')$q$, pj), 'duyệt thay', 'tắt công tắc thì không duyệt luôn');
    assert (select count(*) from public.lsx_plan) = n, 'bị chặn thì không sinh lệnh nháp';
    update public.app_settings set value = '{"on": true}' where key = 'qtv_duyet';
  end;
  raise notice 'ĐẠT 8: lưu nháp / trình / duyệt luôn đúng';
end $$;

rollback;
