-- =====================================================================
-- seed/07_demo_phap_nhan.sql · DỮ LIỆU DEMO — CHỈ chạy trên Supabase thử nghiệm. Chạy SAU 0038 và seed/06.
-- Một PO do TBCD chủ trì nhưng "chỉ đứng pháp nhân, không sản xuất": LSX mở tại THCK, NMK làm một số công đoạn.
-- Chạy lại an toàn (đã có thì bỏ qua). Xóa: seed/xoa_demo.sql
-- =====================================================================
begin;

do $$
declare a uuid; cus bigint; td date := public.v8_today(); p bigint; l bigint; c text;
begin
  if not exists (select 1 from public.app_migrations x where x.version = '0038') then raise exception 'Chạy migrations đến 0038 trước'; end if;
  if exists (select 1 from public.po o join public.lsx_plan z on z.po_id = o.id where o.po_no = 'DEMO-PO-PN-01' and z.plant = 'THCK' and z.status <> 'HUY') then
    raise notice 'Đã có — bỏ qua'; return;
  end if;
  -- bản cũ (LSX mang mã TBCD, trái quy tắc 0038): xóa LSX demo đó rồi tạo lại
  delete from public.handover where item_id in (select id from public.items where po = 'DEMO-PO-PN-01');
  delete from public.items where po = 'DEMO-PO-PN-01';
  delete from public.lsx_po_line where lsx_code in (select code from public.lsx_plan where po = 'DEMO-PO-PN-01');
  delete from public.lsx_summary where lsx in (select code from public.lsx_plan where po = 'DEMO-PO-PN-01');
  delete from public.lsx_plan where po = 'DEMO-PO-PN-01';
  select customer_id into cus from public.po where po_no = 'DEMO-PO-SMRM-01';
  if cus is null then raise exception 'Chạy seed/04 trước'; end if;
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  if a is null then raise exception 'Cần một quản trị viên đang hoạt động'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);

  select id into p from public.po where po_no = 'DEMO-PO-PN-01';
  if p is null then
  p := (public.po_save(jsonb_build_object('customer_id', cus, 'po_no', 'DEMO-PO-PN-01', 'po_date', (td - 12)::text, 'received_date', (td - 11)::text,
          'plant', 'TBCD', 'chi_phap_nhan', true, 'project', 'Cụm khung gầm xuất khẩu (demo)',
          'directive', 'TBCD đứng tên hợp đồng; THCK gia công khung, NMK gia công chi tiết chính xác.',
          'lines', jsonb_build_array(jsonb_build_object('name', 'Cụm khung gầm', 'code', 'KG-01', 'qty', 20, 'unit', 'bộ', 'price_usd', 1200, 'due', (td + 45)::text)))) ->> 'id')::bigint;
  end if;
  select id into l from public.po_line where po_id = p;
  c := public.lsx_create(jsonb_build_object('plant', 'THCK', 'line', 'SMRM', 'kind', 'L', 'order_name', 'Cụm khung gầm (demo)',
         'lines', jsonb_build_array(jsonb_build_object('line_id', l, 'qty', 20)))) ->> 'code';
  insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, qty_per_product, steps, delivery_date, order_name) values
    (c, 'DEMO-PO-PN-01', '1', 'KG-01-01', 'Dầm dọc', 40, 2, '["Cắt Laser THCK","Chấn THCK","Hàn THCK","Sơn THCK"]', td + 30, 'Cụm khung gầm (demo)'),
    (c, 'DEMO-PO-PN-01', '2', 'KG-01-02', 'Bạc lót', 80, 4, '["Kho NMK","Tiện NMK","Phay CNC NMK"]', td + 30, 'Cụm khung gầm (demo)');
end $$;

commit;

select x.po_no, x.plant, x.chi_phap_nhan from public.po x where x.po_no = 'DEMO-PO-PN-01';
