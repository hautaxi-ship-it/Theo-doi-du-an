-- Kiểm thử 0055: import BOM (hoàn tác sau khi chạy)
begin;
do $$
declare a uuid; u uuid; c text; sl numeric; r jsonb; t jsonb; rows jsonb; v2 jsonb; iid uuid; n int;
begin
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  select p.code, p.qty into c, sl from public.lsx_plan p where p.kind = 'L' and p.status = 'DANG_CHAY' and not p.gom and p.qty > 0
     and (select count(*) from public.lsx_po_line k where k.lsx_code = p.code) < 2 order by p.code limit 1;
  delete from public.items where lsx = c;
  update public.bom_cd set stage = null where cot in ('BN', 'BO', 'BP');          -- dựng cột chưa có điểm quét
  delete from public.stages where name = 'Đúc nhôm – Cắt gọt THCK';

  -- dòng lỗi
  rows := '[{"row":8,"item_no":"1","part_code":"A","sp":"1","qty":"2","cells":{"AZ":"1","BK":"1"}},
            {"row":9,"item_no":"2","part_code":"","sp":"1","qty":"","cells":{"AZ":"1"}},
            {"row":10,"item_no":"3","part_code":"C","sp":"1","qty":"2","cells":{}},
            {"row":11,"item_no":"4","part_code":"D","sp":"1","qty":"2","cells":{"EW":"1"}},
            {"row":12,"item_no":"4","part_code":"E","sp":"1","qty":"2","cells":{"BN":"1"}},
            {"row":13,"item_no":"6","part_code":"M","sp":"1","qty":"2","cells":{"FU":"x"}}]';
  r := public.bom_nhap(jsonb_build_array(jsonb_build_object('lsx', c)), rows);
  assert r #>> '{dong,0,errors}' like '%trùng%', r #>> '{dong,0,errors}';
  assert r #>> '{dong,1,errors}' like '%thiếu mã%' and r #>> '{dong,1,errors}' like '%SL/ĐH%', r #>> '{dong,1,errors}';
  assert r #>> '{dong,2,errors}' like '%không có công đoạn%';
  assert r #>> '{dong,3,errors}' like '%ngừng sử dụng%' and r #>> '{dong,3,errors}' like '%trùng số Mục%', r #>> '{dong,3,errors}';
  assert r #>> '{dong,4,errors}' like '%chưa có điểm quét%';
  assert (r #>> '{dong,5,mua}')::boolean and r #>> '{dong,5,errors}' = '[]', 'mua ngoài';
  begin perform public.bom_nhap(jsonb_build_array(jsonb_build_object('lsx', c)), rows, '{}', 'write'); raise exception 'SAI';
  exception when others then assert sqlerrm like '%còn lỗi%', sqlerrm; end;
  raise notice 'ĐẠT 1: bắt lỗi theo dòng, không ghi khi còn lỗi';

  -- v1
  rows := '[{"row":8,"item_no":"1","lvl":1,"part_code":"KT-00","part_name":"Khung","sp":"1","qty":"2","kl":"900","cells":{"EC":"1","EG":"2"}},
            {"row":9,"item_no":"1.1","parent_no":"1","lvl":2,"part_code":"KT-10","paint_area":"1.5","weld_len":"0.5","sp":"2","qty":"4","kl":"40","material":"SS400","dim_t":"8","cells":{"AZ":"1","BK":"2,4","CR":"3"}},
            {"row":10,"item_no":"1.2","parent_no":"1","lvl":2,"part_code":"KT-20","ed_area":"6","sp":"1","qty":"2","material":"S45C","cells":{"CT":"x","CV":"x"}},
            {"row":11,"item_no":"1.3","parent_no":"1","lvl":2,"part_code":"BL-M12","sp":"8","qty":"16","cells":{},"origin":{"mua":["THCK"]}}]';
  r := public.bom_nhap(jsonb_build_array(jsonb_build_object('lsx', c)), rows, '{"file_name":"v1.xlsx"}', 'write');
  t := r #> '{targets,0}';
  assert (t ->> 'ver')::int = 1 and (t ->> 'n')::int = 3 and jsonb_array_length(t -> 'them') = 3, t::text;
  assert (select count(*) from public.items where lsx = c) = 3, 'tạo 3 chi tiết, bỏ dòng mua ngoài';
  select id into iid from public.items where lsx = c and part_code = 'KT-10';
  assert (select qty_required = sl * 2 and qty_per_product = 2 and steps = '["Cắt Laser THCK","Chấn THCK","Kho THCK","Chấn THCK"]'::jsonb
            and parent_id = (select id from public.items where lsx = c and part_code = 'KT-00') and kl_dh = 40 * sl * 2 / 4
            from public.items where id = iid), 'SL theo lệnh, 2 lượt chấn, cụm cha, khối lượng';
  -- đơn vị: sơn, đường hàn là m²/CT, m/CT; ED là m²/ĐH (file ghi SL/ĐH = 2)
  assert (select dt_son = 1.5 * qty_required and m_han = 0.5 * qty_required from public.items where id = iid), 'đơn vị m²/CT, m/CT';
  assert (select dt_son = 6.0 / 2 * qty_required from public.items where lsx = c and part_code = 'KT-20'), 'ED quy về /CT';
  assert (select steps = '["Tiện NMK","Phay CNC NMK"]'::jsonb from public.items where lsx = c and part_code = 'KT-20'), 'ô x theo thứ tự cột';
  raise notice 'ĐẠT 2: v1 tạo chi tiết đúng';

  -- đã quét 3 ở Chấn lượt 2 → v2 không được bỏ lượt 2 hoặc giảm dưới số đã làm
  update public.lsx_plan set sx_truoc = true where code = c;
  insert into public.progress (item_id, stage, visit, qty, user_id) values (iid, 'Chấn THCK', 2, 3, a);
  v2 := jsonb_set(rows, '{1,cells}', '{"AZ":"1","BK":"2","CR":"3"}');
  r := public.bom_nhap(jsonb_build_array(jsonb_build_object('lsx', c)), v2);
  assert r #>> '{targets,0,errors}' like '%bỏ công đoạn này%', r #>> '{targets,0,errors}';
  v2 := jsonb_set(jsonb_set(rows, '{1,sp}', '"0.01"'), '{1,cells}', '{"AZ":"1","BK":"2,4","CR":"3"}');
  r := public.bom_nhap(jsonb_build_array(jsonb_build_object('lsx', c)), v2);
  assert sl * 0.01 >= 3 or r #>> '{targets,0,errors}' like '%nhiều hơn số cần mới%', r #>> '{targets,0,errors}';

  -- v2: đổi Mục + SL, bỏ KT-20, thêm KT-30
  v2 := jsonb_build_array(rows -> 0, jsonb_set(jsonb_set(rows -> 1, '{item_no}', '"1.2"'), '{sp}', '"3"'),
          '{"row":10,"item_no":"1.1","parent_no":"1","lvl":2,"part_code":"KT-30","sp":"1","qty":"2","cells":{"AZ":"1"}}'::jsonb);
  r := public.bom_nhap(jsonb_build_array(jsonb_build_object('lsx', c)), v2, '{"file_name":"v2.xlsx"}', 'write');
  t := r #> '{targets,0}';
  assert (t ->> 'ver')::int = 2 and jsonb_array_length(t -> 'them') = 1 and jsonb_array_length(t -> 'bot') = 1
     and jsonb_array_length(t -> 'doi_sl') = 1 and jsonb_array_length(t -> 'doi_cd') = 0, t::text;
  assert (select id = iid and item_no = '1.2' and qty_required = sl * 3 from public.items where lsx = c and part_code = 'KT-10'), 'giữ chi tiết đã quét';
  assert (select cancel_at is not null from public.items where lsx = c and part_code = 'KT-20'), 'bỏ = hủy, không xóa';
  -- import lại bản có KT-20: tạo lại được
  r := public.bom_nhap(jsonb_build_array(jsonb_build_object('lsx', c)), rows, '{}', 'write');
  assert (select count(*) from public.items where lsx = c and part_code = 'KT-20' and cancel_at is null) = 1, 'thêm lại';
  raise notice 'ĐẠT 3: v2 so thay đổi, giữ số đã quét';

  r := public.bom_ds(c);
  assert jsonb_array_length(r -> 'phien_ban') = 3 and jsonb_array_length(r -> 'vat_tu') = 2, r::text;
  perform public.bom_vt_put(c, 'SS400', 'dày 8', 5, current_date + 3);
  r := public.bom_ds(c);
  assert exists (select 1 from jsonb_array_elements(r -> 'vat_tu') v where v ->> 'vat_lieu' = 'SS400' and (v ->> 'ton')::numeric = 5), r ->> 'vat_tu';
  raise notice 'ĐẠT 4: phiên bản và cân đối vật tư';

  -- tạo điểm quét từ màn hình import
  perform public.bom_diem_tao('BN', 'Đúc nhôm – Cắt gọt THCK');
  assert (select stage = 'Đúc nhôm – Cắt gọt THCK' from public.bom_cd where cot = 'BN') and (select plant = 'THCK' from public.stage_plant('Đúc nhôm – Cắt gọt THCK')), 'tạo điểm quét';
  begin perform public.bom_diem_tao('BO', 'Hàn THCK'); raise exception 'SAI'; exception when others then assert sqlerrm like '%điểm quét cũ%', sqlerrm; end;

  select id into u from public.profiles where role <> 'admin' and not locked limit 1;
  if u is not null then
    update public.profiles set perms = '{"r":["lsx.x"]}', must_change_pw = false where id = u;
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
    begin perform public.bom_nhap(jsonb_build_array(jsonb_build_object('lsx', c)), rows); raise exception 'SAI';
    exception when others then assert sqlerrm <> 'SAI', 'thiếu quyền phải bị chặn'; end;
    begin perform public.bom_diem_tao('BP', 'x'); raise exception 'SAI'; exception when others then assert sqlerrm <> 'SAI'; end;
  end if;
  raise notice 'ĐẠT 5: tạo điểm quét, chặn thiếu quyền';
  -- LSX nhiều hạng mục: phải chọn hạng mục, Mục đánh số theo hạng mục, hai hạng mục không giẫm nhau
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  declare m text; l1 bigint; l2 bigint; q2 numeric; c2 text; begin
    select k.lsx_code into m from public.lsx_po_line k join public.lsx_plan p on p.code = k.lsx_code
     where not p.gom and p.kind <> 'F' and p.status = 'DANG_CHAY' group by k.lsx_code having count(*) > 1 order by 1 limit 1;
    if m is null then raise notice 'BỎ QUA: không có LSX nhiều hạng mục';
    else
      delete from public.items where lsx = m;
      select k.line_id into l1 from public.lsx_po_line k join public.po_line pl on pl.id = k.line_id where k.lsx_code = m order by pl.seq, k.line_id limit 1;
      select k.line_id, k.qty into l2, q2 from public.lsx_po_line k join public.po_line pl on pl.id = k.line_id where k.lsx_code = m order by pl.seq, k.line_id offset 1 limit 1;
      begin perform public.bom_nhap(jsonb_build_array(jsonb_build_object('lsx', m)), rows); raise exception 'SAI';
      exception when others then assert sqlerrm like '%chọn hạng mục%', sqlerrm; end;
      perform public.bom_nhap(jsonb_build_array(jsonb_build_object('lsx', m, 'line_id', l1)), rows, '{}', 'write');
      perform public.bom_nhap(jsonb_build_array(jsonb_build_object('lsx', m, 'line_id', l2)), rows, '{}', 'write');
      assert (select count(*) from public.items where lsx = m and cancel_at is null) = 6, 'mỗi hạng mục 3 chi tiết';
      assert (select po_line_id = l2 and qty_required = q2 * 2 from public.items where lsx = m and item_no = '2.1.1'), 'Mục theo hạng mục, SL theo hạng mục';
      raise notice 'ĐẠT 6: LSX nhiều hạng mục';
    end if;
    -- nhiều LSX cùng PO (dựng trong giao dịch thử)
    select min(p.code), max(p.code) into m, c2 from (select p.code from public.lsx_plan p where p.kind <> 'F' and p.status = 'DANG_CHAY' and not p.gom
       and (select count(*) from public.lsx_po_line k where k.lsx_code = p.code) < 2 order by p.code limit 2) p;
    update public.lsx_plan set po_id = (select id from public.po order by id limit 1) where code in (m, c2);
    if m is null then raise notice 'BỎ QUA: không có hai LSX cùng PO';
    else
      delete from public.items where lsx in (m, c2);
      r := public.bom_nhap(jsonb_build_array(jsonb_build_object('lsx', m), jsonb_build_object('lsx', c2)), rows, '{}', 'write');
      assert jsonb_array_length(r -> 'targets') = 2 and (select count(*) from public.items where lsx in (m, c2)) = 6, 'hai LSX';
      raise notice 'ĐẠT 7: nhiều LSX cùng PO';
    end if;
  end;
end $$;
rollback;
