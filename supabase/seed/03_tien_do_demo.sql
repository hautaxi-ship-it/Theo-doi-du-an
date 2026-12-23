-- =====================================================================
-- seed/03_tien_do_demo.sql · DỮ LIỆU DEMO — CHỈ chạy trên Supabase thử nghiệm (ke-hoach-sx-dev). KHÔNG chạy trên máy chủ thật.
-- Chạy SAU 0030, seed/01 và seed/02. Chạy lại an toàn: chi tiết demo đã có tiến độ thì bỏ qua.
-- Chạy: node scripts/chay-sql.mjs --chi supabase/seed/03_tien_do_demo.sql
-- Ghi tiến độ bằng đúng các hàm của giao diện (save_scans = quét, confirm_handovers = nhận chuyển giao), đóng vai quản trị viên:
--   · Đang làm dở: dầm dọc, cột thép (trễ hạn), loạt 10 xe.
--   · Đã chuyển nhà máy, đã nhận: bản mã kingpin THCK → Kho TBCD.
--   · Đã giao, CHỜ NHẬN: chốt kingpin NMK → Kho TBCD; tấm đế THCK → Kho NMK; chân chống TBCD → mạ kẽm (bước bên ngoài).
--   · THCK → Xưởng Dân dụng (cùng nhà máy, không tính chuyển nhà máy): kèo thép đã nhận ở Kho TBDD, đang hàn.
--   · Hoàn thành: thân đồ gá (NMK).
--   · Mã LSX cũ cho nhãn QR cũ: LSX loạt kết cấu thép = CKXD.45/11, LSX loạt SMRM = THUNG.12/11.
-- =====================================================================
begin;

do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0030') then raise exception 'Chạy migrations đến 0030 trước'; end if;
end $$;

create function pg_temp.ct(p_po text, p_kind text, p_part text) returns uuid language sql as $$
  select i.id from public.items i join public.lsx_plan x on x.code = i.lsx
   where i.part_code = p_part and x.kind = p_kind and i.po = p_po
   order by x.seq limit 1
$$;
create function pg_temp.quet(p_item uuid, p_stage text, p_qty numeric) returns void language plpgsql as $$
begin
  perform set_config('app.ho_skip', '', true);
  perform public.save_scans(jsonb_build_array(jsonb_build_object('item_id', p_item, 'stage', p_stage, 'visit', 1, 'qty', p_qty)));
end $$;
-- Nhận chuyển giao ở bước p_to (ns = bước tiếp theo trong trình tự)
create function pg_temp.nhan(p_item uuid, p_to text, p_qty numeric, p_ns text) returns void language plpgsql as $$
declare h bigint;
begin
  select id into h from public.handover where item_id = p_item and to_stage = p_to and pend >= p_qty order by id limit 1;
  if h is null then raise exception 'Không có dòng chuyển giao chờ nhận ở % cho chi tiết %', p_to, p_item; end if;
  perform public.confirm_handovers(jsonb_build_array(jsonb_build_object('id', h, 'qty', p_qty, 'ns', p_ns, 'nv', 1)));
  perform set_config('app.ho_skip', '', true);
end $$;

-- Mã LSX CŨ (items.lsx_old) cho 2 LSX demo để thử quét nhãn QR cũ (định dạng cũ HẠNG_MỤC.STT/THÁNG). Chạy lại an toàn.
do $$ declare n int; begin
  update public.items i set lsx_old = 'CKXD.45/11'
   where i.lsx_old is null and i.po = 'DEMO-PO-KCT-01' and i.lsx = (select x.code from public.lsx_plan x where x.po = 'DEMO-PO-KCT-01' and x.kind = 'L' order by x.seq limit 1);
  update public.items i set lsx_old = 'THUNG.12/11'
   where i.lsx_old is null and i.po = 'DEMO-PO-SMRM-01' and i.lsx = (select x.code from public.lsx_plan x where x.po = 'DEMO-PO-SMRM-01' and x.kind = 'L' order by x.seq limit 1);
  select count(*) into n from public.items where lsx_old in ('CKXD.45/11', 'THUNG.12/11');
  raise notice 'Chi tiết demo có mã LSX cũ: %', n;
end $$;

do $$
declare a uuid;
  m10 uuid; m20 uuid; m30 uuid; m40 uuid; l10 uuid; kc uuid; kk uuid; g1 uuid; g2 uuid;
begin
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  if a is null then raise exception 'Cần một quản trị viên đang hoạt động'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);

  m10 := pg_temp.ct('DEMO-PO-SMRM-01', 'M', 'KG40-10'); m20 := pg_temp.ct('DEMO-PO-SMRM-01', 'M', 'KG40-20');
  m30 := pg_temp.ct('DEMO-PO-SMRM-01', 'M', 'KG40-30'); m40 := pg_temp.ct('DEMO-PO-SMRM-01', 'M', 'KG40-40');
  l10 := pg_temp.ct('DEMO-PO-SMRM-01', 'L', 'KG40-10');
  kc := pg_temp.ct('DEMO-PO-KCT-01', 'L', 'KL-C01'); kk := pg_temp.ct('DEMO-PO-KCT-01', 'L', 'KL-K01');
  g1 := (select i.id from public.items i join public.lsx_plan x on x.code = i.lsx where x.line = 'MOLD' and x.src = 'BLD' and i.part_code = 'DG-01' order by x.seq limit 1);
  g2 := (select i.id from public.items i join public.lsx_plan x on x.code = i.lsx where x.line = 'MOLD' and x.src = 'BLD' and i.part_code = 'DG-02' order by x.seq limit 1);
  if m10 is null or m20 is null or m30 is null or m40 is null or l10 is null or kc is null or kk is null or g1 is null or g2 is null then
    raise exception 'Không thấy đủ chi tiết demo của seed/01 và seed/02';
  end if;
  if exists (select 1 from public.progress where item_id in (m10, m20, m30, m40, l10, kc, kk, g1, g2)) then
    raise notice 'Chi tiết demo đã có tiến độ — bỏ qua'; return;
  end if;

  -- LSX mẫu SMRM
  perform pg_temp.quet(m10, 'Kho TBCD', 2); perform pg_temp.quet(m10, 'Cắt Plasma TBCD', 2); perform pg_temp.quet(m10, 'Hàn KCT TBCD', 1);
  perform pg_temp.quet(m20, 'Kho THCK', 1); perform pg_temp.quet(m20, 'Cắt Laser THCK', 1); perform pg_temp.quet(m20, 'Chấn THCK', 1);
  perform pg_temp.nhan(m20, 'Kho TBCD', 1, 'Hàn KCT TBCD');                       -- THCK → TBCD: đã nhận
  perform pg_temp.quet(m30, 'Kho NMK', 1); perform pg_temp.quet(m30, 'Tiện NMK', 1); perform pg_temp.quet(m30, 'Phay CNC NMK', 1);   -- NMK → Kho TBCD: chờ nhận
  perform pg_temp.quet(m40, 'Kho TBCD', 2); perform pg_temp.quet(m40, 'Cắt Plasma TBCD', 2);                                       -- → mạ kẽm: chờ nhận
  -- LSX loạt SMRM
  perform pg_temp.quet(l10, 'Kho TBCD', 20); perform pg_temp.quet(l10, 'Cắt Plasma TBCD', 12);
  -- Kết cấu thép kho lạnh (THCK): cột trễ hạn đang hàn; kèo qua Xưởng Dân dụng
  perform pg_temp.quet(kc, 'Kho THCK', 24); perform pg_temp.quet(kc, 'Cắt Laser THCK', 24); perform pg_temp.quet(kc, 'Hàn THCK', 10);
  perform pg_temp.quet(kk, 'Kho THCK', 12); perform pg_temp.quet(kk, 'Cắt Laser THCK', 12);
  perform pg_temp.nhan(kk, 'Kho TBDD', 12, 'Hàn Dân dụng');                        -- THCK → Xưởng Dân dụng: đã nhận
  perform pg_temp.quet(kk, 'Hàn Dân dụng', 6);
  -- Đồ gá (NMK): thân xong; tấm đế THCK cắt xong, chờ Kho NMK nhận
  perform pg_temp.quet(g1, 'Kho NMK', 2); perform pg_temp.quet(g1, 'Phay CNC NMK', 2); perform pg_temp.quet(g1, 'Mài NMK', 2);
  perform pg_temp.quet(g2, 'Kho THCK', 2); perform pg_temp.quet(g2, 'Cắt Laser THCK', 2);

  raise notice 'Đã ghi tiến độ demo: % dòng tiến độ, % dòng chuyển giao đang chờ nhận',
    (select count(*) from public.progress where item_id in (m10, m20, m30, m40, l10, kc, kk, g1, g2)),
    (select count(*) from public.handover h join public.items i on i.id = h.item_id
      where h.item_id in (m10, m20, m30, m40, l10, kc, kk, g1, g2) and h.pend > 0
        and public.ecum_step(h.item_id, h.to_stage, h.to_visit) < i.qty_required);
end $$;

commit;
