-- =====================================================================
-- seed/02_nguon_lsx_demo.sql · DỮ LIỆU DEMO — CHỈ chạy trên Supabase thử nghiệm (ke-hoach-sx-dev). KHÔNG chạy trên máy chủ thật.
-- Chạy SAU 0027 và seed/01_danh_muc_lenh.sql. Chạy lại an toàn: đã chuyển rồi thì bỏ qua.
-- Chạy: node scripts/chay-sql.mjs --chi supabase/seed/02_nguon_lsx_demo.sql
-- Cho 4 LSX demo đủ 3 nguồn phát sinh (docs/quy-tac-nghiep-vu.md mục 2.1), giữ nguyên mã và số thứ tự đã cấp:
--   · TBCD-SMRM-…-M và TBCD-SMRM-…-L: nguồn PO khách hàng (DEMO-PO-SMRM-01; LSX M là PO mẫu).
--   · THCK-CKXD-…-L: nguồn Phiếu yêu cầu BLĐ đã duyệt (DEMO-PYC-2026-015); sau đó khách gửi PO → gắn PO bổ sung DEMO-PO-KCT-01.
--   · NMK-MOLD-…-L: nguồn Chỉ đạo BLĐ, có đề xuất đã được TP KH NMK duyệt; chưa có PO.
--   · Thêm 2 đề xuất LSX không tốn số: 1 chờ duyệt (TBCD), 1 bị từ chối (THCK).
-- Người duyệt demo ghi tên "DEMO · …" (không tạo tài khoản thật).
-- =====================================================================
begin;

do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0027') then raise exception 'Chạy migrations đến 0027 trước'; end if;
end $$;

do $$
declare a uuid; an text; c3 text; c4 text; pid uuid; td date := public.v8_today();
begin
  if exists (select 1 from public.lsx_proposal where purpose like 'DEMO%') then raise notice 'Đã chuyển nguồn demo — bỏ qua'; return; end if;
  select id, public.msnv_of(email) || coalesce(' · ' || nullif(full_name, ''), '') into a, an
    from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1;
  select code into c3 from public.lsx_plan where po = 'DEMO-PO-KCT-01' and kind = 'L' and src = 'PO' order by seq limit 1;
  select code into c4 from public.lsx_plan where po = 'DEMO-PO-DOGA-01' and kind = 'L' and src = 'PO' order by seq limit 1;
  if c3 is null or c4 is null then raise exception 'Không thấy LSX demo của seed/01 (DEMO-PO-KCT-01, DEMO-PO-DOGA-01)'; end if;

  -- LSX 3: phiếu yêu cầu BLĐ đã duyệt, sau đó gắn PO bổ sung
  update public.lsx_plan set src = 'PHIEU', req_no = 'DEMO-PYC-2026-015', req_approver = 'DEMO · Phó Tổng giám đốc Khối',
         req_date = td - 5, req_file = null, po = '' where code = c3;
  delete from public.lsx_src_log where lsx_code = c3;
  insert into public.lsx_src_log (lsx_code, action, old_val, new_val, note, at, by_id, by_name) values
    (c3, 'TAO', null, jsonb_build_object('src', 'PHIEU', 'req_no', 'DEMO-PYC-2026-015', 'req_approver', 'DEMO · Phó Tổng giám đốc Khối',
         'req_date', td - 5), 'Demo', now() - interval '3 days', a, an),
    (c3, 'GAN_PO', jsonb_build_object('src', 'PHIEU', 'po', null), jsonb_build_object('src', 'PHIEU', 'po', 'DEMO-PO-KCT-01'),
         'Demo: khách gửi PO chính thức', now() - interval '1 day', a, an);
  update public.lsx_plan set po = 'DEMO-PO-KCT-01' where code = c3;

  -- LSX 4: chỉ đạo BLĐ, đề xuất đã được TP KH NMK duyệt; chưa có PO
  insert into public.lsx_proposal (plant, line, kind, order_name, purpose, note, status, created_at, created_by, created_name,
                                   decided_at, decided_name, decide_note, lsx_code)
  values ('NMK', 'MOLD', 'L', 'Đồ gá hàn khung', 'DEMO · Phục vụ hạng mục dây chuyền hàn khung mới', 'Demo', 'DA_DUYET',
          now() - interval '4 days', a, an, now() - interval '4 days' + interval '2 hours', 'DEMO · TP kế hoạch NMK', 'Demo', c4)
  returning id into pid;
  update public.lsx_plan set src = 'BLD', purpose = 'DEMO · Phục vụ hạng mục dây chuyền hàn khung mới', proposal_id = pid,
         note = 'Theo yêu cầu BLĐ · Demo', po = '' where code = c4;
  update public.items set po = '' where lsx = c4 and po = 'DEMO-PO-DOGA-01';
  delete from public.lsx_src_log where lsx_code = c4;
  insert into public.lsx_src_log (lsx_code, action, new_val, note, at, by_id, by_name)
  values (c4, 'TAO', jsonb_build_object('src', 'BLD', 'purpose', 'DEMO · Phục vụ hạng mục dây chuyền hàn khung mới', 'proposal', pid),
          'Demo', now() - interval '4 days' + interval '2 hours', a, an);

  -- Đề xuất chưa cấp số
  insert into public.lsx_proposal (plant, line, kind, order_name, purpose, note, created_by, created_name)
  values ('TBCD', 'SMRM', 'M', 'Sơ mi rơ moóc trưng bày (mẫu)', 'DEMO · Phục vụ triển lãm sản phẩm quý 1/2027', 'Demo', a, an);
  insert into public.lsx_proposal (plant, line, kind, order_name, purpose, note, status, created_at, created_by, created_name,
                                   decided_at, decided_name, reject_reason)
  values ('THCK', 'THUG', 'L', 'Thùng xe tải thử nghiệm', 'DEMO · Phục vụ hạng mục nghiên cứu thùng nhẹ', 'Demo', 'TU_CHOI',
          now() - interval '2 days', a, an, now() - interval '1 day', 'DEMO · TP kế hoạch THCK', 'DEMO · Chưa đủ thông tin kỹ thuật');

  raise notice 'Đã chuyển nguồn demo: % = PHIEU (+ PO bổ sung), % = BLD', c3, c4;
end $$;

commit;

select x.code, x.src, coalesce(nullif(x.po, ''), '—') as po, coalesce(x.req_no, x.purpose, '') as chi_tiet_nguon
  from public.lsx_plan x where x.code in (select lsx from public.items where part_code like 'KG40-%' or part_code like 'KL-%' or part_code like 'DG-%')
 order by x.seq;
