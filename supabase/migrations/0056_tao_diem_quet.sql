-- =====================================================================
-- 0056 (Mốc 5B): tạo 84 điểm quét mới cho các cột BOM "làm trong" / "gia công ngoài" chưa có điểm quét,
-- theo bảng tên "Công đoạn – Đơn vị" đã duyệt. Chỉ chạy phần tạo một lần (sau đó sửa được trên màn hình).
-- Kèm sửa bom_diem_tao: cột thuộc SMRM tạo điểm quét ở nhà máy SMRM. Chạy lại an toàn.
-- =====================================================================
do $$
declare v record; c public.bom_cd; nha text; co text;
begin
  if exists (select 1 from public.app_migrations where version = '0056') then return; end if;
  for v in select * from (values
    ('AY', 'Cắt Tấm – Tạo phôi THCK'),
    ('BA', 'Cắt nhiệt – Tạo phôi THCK'),
    ('BB', 'PLM tay TP – Tạo phôi THCK'),
    ('BC', 'VM – Tạo phôi THCK'),
    ('BD', 'Mài – Tạo phôi THCK'),
    ('BE', 'Cắt NC ống, hộp – Tạo phôi THCK'),
    ('BF', 'Laser ống/hộp/hình – Tạo phôi THCK'),
    ('BG', 'Cưa Vòng – Tạo phôi THCK'),
    ('BH', 'PLM tay – Tạo phôi THCK'),
    ('BI', 'Uốn/Lốc – Tạo phôi THCK'),
    ('BJ', 'Đột/dập – Định hình THCK'),
    ('BL', 'Lắp ráp LKCK ô tô – Định hình THCK'),
    ('BM', 'Cán kệ kho lạnh – Định hình THCK'),
    ('BN', 'Đúc nhôm – Cắt gọt THCK'),
    ('BO', 'Cưa Vòng – Cắt gọt THCK'),
    ('BP', 'Tiện – Cắt gọt THCK'),
    ('BQ', 'Phay – Cắt gọt THCK'),
    ('BR', 'Nguội – Cắt gọt THCK'),
    ('BS', 'Nhiệt luyện – Cắt gọt THCK'),
    ('BT', 'Cán Tole-Diềm – Thùng xe THCK'),
    ('BU', 'PLM tay HT – Thùng xe THCK'),
    ('BV', 'Hàn Thùng tải – Thùng xe THCK'),
    ('BW', 'Hàn Thùng Ben – Thùng xe THCK'),
    ('BX', 'Lắp ráp Thùng – Thùng xe THCK'),
    ('BY', 'XH LKR – Hàn SMRM THCK'),
    ('BZ', 'XH KX – Hàn SMRM THCK'),
    ('CA', 'Lốc – LKCK THCK'),
    ('CB', 'Hàn LK NĐH ghế – LKCK THCK'),
    ('CC', 'Hàn LK Tải/Bus – LKCK THCK'),
    ('CD', 'Hàn SP trong nước – LKCK THCK'),
    ('CE', 'Hàn SP xuất khẩu – LKCK THCK'),
    ('CF', 'Lắp ráp LKCK – LKCK THCK'),
    ('CG', 'Plasma tay – LKCK THCK'),
    ('CH', 'SX ĐĨA – Mâm xe THCK'),
    ('CI', 'SX VÀNH – Mâm xe THCK'),
    ('CJ', 'Hàn Mâm xe – Mâm xe THCK'),
    ('CK', 'Phun bi – Bề mặt THCK'),
    ('CL', 'Phốt phát – Bề mặt THCK'),
    ('CM', 'ED – Bề mặt THCK'),
    ('CN', 'Xi mạ – Bề mặt THCK'),
    ('CO', 'Sơn bột – Bề mặt THCK'),
    ('CP', 'Sơn màu – Bề mặt THCK'),
    ('CQ', 'Gác Thùng – THCK'),
    ('CS', 'Phay cơ – NMK'),
    ('CU', 'Khoan lỗ sâu CNC – NMK'),
    ('CW', 'Làm nguội – NMK'),
    ('CX', 'Nhiệt luyện SKD – NMK'),
    ('CZ', 'Cắt dây – NMK'),
    ('DA', 'Bắn điện – NMK'),
    ('DB', 'Kiểm tra – NMK'),
    ('DC', 'Lắp ráp – NMK'),
    ('DD', 'Thử Khuôn – NMK'),
    ('DP', 'Laser thép tấm – Tạo phôi TBCD'),
    ('DQ', 'Laser thép hình – Tạo phôi TBCD'),
    ('DR', 'Cắt oxy-gas – Tạo phôi TBCD'),
    ('DS', 'Cưa vòng – Tạo phôi TBCD'),
    ('DT', 'Plasma tay – Tạo phôi TBCD'),
    ('DU', 'Vát mép – Tạo phôi TBCD'),
    ('DV', 'Khoan Taro – Tạo phôi TBCD'),
    ('DW', 'Chấn – Tạo phôi TBCD'),
    ('DX', 'Lốc/Uốn/Ống gió – Tạo phôi TBCD'),
    ('DY', 'Loe ống – Tạo phôi TBCD'),
    ('DZ', 'CNN – Hàn TBCD'),
    ('EA', 'CCCD – Hàn TBCD'),
    ('EB', 'KLM – Hàn TBCD'),
    ('ED', 'TBNC – Hàn TBCD'),
    ('EE', 'Phun bi – Sơn TBCD'),
    ('EF', 'Phun thuỷ tinh – Sơn TBCD'),
    ('EI', 'Tóp ống – Lắp ráp TBCD'),
    ('EJ', 'Nối băng tải – Lắp ráp TBCD'),
    ('EK', 'TB CNN – Lắp ráp TBCD'),
    ('EO', 'Lắp đặt – TBCD'),
    ('EP', 'Hàn KX Ghế DL – LKCK TBDD'),
    ('EQ', 'Hàn Ống xả – LKCK TBDD'),
    ('ER', 'Hàn LK Tải/Bus, Lốc – LKCK TBDD'),
    ('ES', 'Hàn kết cấu kim loại & TBCN – SP trong nước TBDD'),
    ('ET', 'Hàn Kim loại màu – SP trong nước TBDD'),
    ('EU', 'Hàn SP xuất khẩu – SP xuất khẩu TBDD'),
    ('EV', 'Lắp ráp SP nước ngoài – SP xuất khẩu TBDD'),
    ('EZ', 'XH LKR – SMRM'),
    ('FA', 'XH KX – SMRM'),
    ('FB', 'X-Lắp ráp – SMRM'),
    ('FC', 'Kiểm định – SMRM'),
    ('FD', 'Đóng kiện – SMRM')
  ) t(cot, ten) loop
    select * into c from public.bom_cd where cot = v.cot;
    if not found or c.ngung or c.stage is not null or c.loai not in ('TRONG', 'GC_NGOAI') then continue; end if;
    nha := case when c.h_nm = 'SMRM' then 'SMRM'
                when c.xuong ilike '%TBDD%' or c.xuong ilike '%dân dụng%' then 'TỔNG CÔNG TY THIẾT BỊ CƠ KHÍ DÂN DỤNG'
                when c.plant = 'THCK' then 'THCK' when c.plant = 'NMK' then 'NMK' when c.plant = 'TBCD' then 'Thiết Bị Chuyên Dụng'
                else 'NCC Ngoài' end;
    select s.name into co from public.stages s where lower(s.name) = lower(v.ten);
    if co is null then
      co := v.ten;
      insert into public.stages (name, seq) select co, coalesce(max(s.seq), 0) + 1 from public.stages s;
      update public.app_settings set value = jsonb_set(coalesce(value, '{}'::jsonb), array['map', co], to_jsonb(nha)), updated_at = now()
       where key = 'stage_groups';
      insert into public.diem_quet (stage, cu, gd, xuong) values (co, false, c.gd, c.xuong) on conflict (stage) do nothing;
    end if;
    update public.bom_cd set stage = co, updated_at = now() where cot = c.cot;
  end loop;
end $$;

do $$ declare d text := pg_get_functiondef('public.bom_diem_tao(text, text)'::regprocedure);
  cu text := 'nha := case when c.xuong ilike';
begin
  if position('c.h_nm = ''SMRM''' in d) = 0 then
    if position(cu in d) = 0 then raise exception 'bom_diem_tao không còn dòng mong đợi'; end if;
    execute replace(d, cu, 'nha := case when c.h_nm = ''SMRM'' then ''SMRM'' when c.xuong ilike');
  end if;
end $$;

insert into public.app_migrations (version, name) values ('0056', 'Tạo điểm quét cho các cột BOM còn lại') on conflict (version) do nothing;
notify pgrst, 'reload schema';
