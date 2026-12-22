-- =====================================================================
-- 0022_kiem_tra_bom · Baocaotiendo SG · 21/12/2026. Chạy SAU 0021_tong_quan_nhieu_cong_doan. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0021.
--   · Quyền mới “Kiểm tra BOM · Xem” cho tab Kiểm tra BOM (chỉ xem trên máy tính, đọc file BOM trên máy, không lưu dữ liệu).
--     Mặc định bật cho Quản trị, Kế hoạch, Kỹ thuật, Kỹ thuật công nghệ.
--   · Chức vụ mới “Kỹ thuật công nghệ” (mã cn): Tổng quan; Lệnh & In QR xem, in công nghệ máy, cấu hình công nghệ máy;
--     Nesting xem, xuất Excel; Kiểm tra BOM; Danh mục sản xuất xem. Chỉnh thêm ở Nhân sự › Phân quyền như các chức vụ khác.
-- Không đổi cách tính của hàm nào. Import theo BOM nhận cụm khi cột A đánh số nguyên: chỉ đổi ở giao diện, không cần SQL.
-- =====================================================================
do $mig$
declare v text := '0022'; nm text := 'kiem_tra_bom'; old record; ck text;
  b text := $m0022$
do $$ begin
  if to_regclass('public.role_rights') is null or to_regprocedure('public.perm_role_put(text, text[])') is null
     or to_regprocedure('public.ecum_pf(uuid)') is null or to_regprocedure('public.ino_nat(text, smallint)') is null then
    raise exception 'Thiếu 0021_tong_quan_nhieu_cong_doan: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
  if exists (select 1 from public.role_rights where cv = 'cn' and name <> 'Kỹ thuật công nghệ') then
    raise exception 'Mã chức vụ cn đã dùng cho “%”. Không có gì thay đổi — báo người lập trình.', (select name from public.role_rights where cv = 'cn');
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- Mã quyền: như 0020, thêm “Kiểm tra BOM · Xem” (tab chỉ đọc file BOM trên máy, không gọi hàm nào ghi dữ liệu).
-- ---------------------------------------------------------------------------------------------------------------------
create or replace function public.perm_codes() returns table (o int, code text, label text)
language sql immutable set search_path = public, pg_temp as $$
  select row_number() over ()::int, c, l from (values
    ('ovw.x', 'Tổng quan · Xem'),
    ('rep.x', 'Báo cáo tiến độ · Xem'), ('rep.xl', 'Báo cáo tiến độ · Xuất Excel'),
    ('syn.x', 'Báo cáo đồng bộ · Xem'), ('syn.xl', 'Báo cáo đồng bộ · Xuất Excel'),
    ('his.x', 'Lịch sử · Xem'), ('his.xl', 'Lịch sử · Xuất Excel'),
    ('scan.x', 'Nhập tiến độ · Xem'), ('scan.t', 'Nhập tiến độ · Báo tiến độ'), ('scan.d', 'Nhập tiến độ · Hoàn tác lần báo của mình'),
    ('scan.cg', 'Nhập tiến độ · Nhận / trả chuyển giao'),
    ('data.x', 'Lệnh & In QR · Xem'), ('data.t', 'Lệnh & In QR · Import lệnh'), ('data.s', 'Lệnh & In QR · Sửa chi tiết'), ('data.d', 'Lệnh & In QR · Xóa chi tiết'),
    ('data.huy', 'Lệnh & In QR · Báo hủy / khôi phục'), ('data.qr', 'Lệnh & In QR · In nhãn QR'), ('data.cn', 'Lệnh & In QR · In công nghệ máy'),
    ('data.cfg', 'Lệnh & In QR · Cấu hình công nghệ máy'), ('data.xl', 'Lệnh & In QR · Xuất Excel'),
    ('nest.x', 'Nesting · Xem'), ('nest.xl', 'Nesting · Xuất Excel'),
    ('bom.x', 'Kiểm tra BOM · Xem'),                                                                           -- 0022
    ('bb.x', 'Tạo BBGH · Xem'), ('bb.t', 'Tạo BBGH · Lập biên bản'), ('bb.s', 'Tạo BBGH · Sửa biên bản'), ('bb.in', 'Tạo BBGH · In biên bản'),
    ('esign.x', 'Ký E-Sign · Xem'), ('esign.t', 'Ký E-Sign · Tạo hồ sơ'), ('esign.d', 'Ký E-Sign · Hủy hồ sơ'), ('esign.ky', 'Ký E-Sign · Ký / từ chối'),
    ('chk.x', 'Scan kiểm tra · Xem'), ('chk.loi', 'Scan kiểm tra · Ghi lỗi'), ('chk.dat', 'Scan kiểm tra · Ghi đạt'),
    ('qc.x', 'Kiểm soát chất lượng · Xem'), ('qc.t', 'Kiểm soát chất lượng · Ghi lỗi từ lô'), ('qc.s', 'Kiểm soát chất lượng · Sửa phiếu'),
    ('qc.d', 'Kiểm soát chất lượng · Xóa phiếu'), ('qc.xp', 'Kiểm soát chất lượng · Xử lý phiếu'), ('qc.lo', 'Kiểm soát chất lượng · Xác nhận lô đạt'),
    ('qc.ht', 'Kiểm soát chất lượng · Hoàn tác xử lý'), ('qc.xl', 'Kiểm soát chất lượng · Xuất Excel'),
    ('qcat.x', 'Danh mục chất lượng · Xem'), ('qcat.t', 'Danh mục chất lượng · Thêm'), ('qcat.s', 'Danh mục chất lượng · Sửa'), ('qcat.d', 'Danh mục chất lượng · Xóa'),
    ('cat.x', 'Danh mục sản xuất · Xem'), ('cat.t', 'Danh mục sản xuất · Thêm'), ('cat.s', 'Danh mục sản xuất · Sửa'), ('cat.d', 'Danh mục sản xuất · Xóa'),
    ('cat.xl', 'Danh mục sản xuất · Nhập / xuất Excel')) v(c, l)
$$;

-- ---------------------------------------------------------------------------------------------------------------------
-- Chức vụ Kỹ thuật công nghệ, xếp ngay sau Kỹ thuật (Chất lượng, Nhân viên lùi một bậc). Tài khoản đang có không đổi.
-- ---------------------------------------------------------------------------------------------------------------------
do $$ begin
  if not exists (select 1 from public.role_rights where cv = 'cn') then
    update public.role_rights set o = o + 1 where o >= 5;
    insert into public.role_rights (cv, o, name, base, r)
    values ('cn', 5, 'Kỹ thuật công nghệ', 'user', '{ovw.x,data.x,data.cn,data.cfg,nest.x,nest.xl,bom.x,cat.x}');
  end if;
end $$;

-- Quyền mẫu “Kiểm tra BOM · Xem”: Quản trị (luôn đủ mọi quyền), Kế hoạch, Kỹ thuật. perm_role_put dựng lại quyền của mọi người
-- giữ chức vụ đó; phần thêm / bớt riêng từng người giữ nguyên.
update public.role_rights set r = array(select c.code from public.perm_codes() c order by c.o) where cv = 'qt';
do $$ declare k text; n int; begin
  foreach k in array array['kh', 'kt'] loop
    n := public.perm_role_put(k, (select g.r from public.role_rights g where g.cv = k) || '{bom.x}'::text[]);
    raise notice '0022: thêm Kiểm tra BOM cho chức vụ % (% người)', k, n;
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0022$;
begin
  if to_regclass('public.app_migrations') is null then raise exception 'Chưa có bảng app_migrations: chạy 0000_baseline.sql trước'; end if;
  perform pg_advisory_xact_lock(hashtext('public.app_migrations'));
  ck := md5(replace(b, chr(13), ''));
  select m.name, m.checksum into old from public.app_migrations m where m.version = v;
  if found then
    if old.name is distinct from nm then
      raise exception 'Số % trên máy chủ này đã dùng cho bản “%” nên “%” chưa được chạy. Không có gì thay đổi — báo người lập trình cấp số mới.', v, old.name, nm; end if;
    if old.checksum is distinct from ck then
      raise exception 'Bản % (%) đã chạy có nội dung khác file này. Không có gì thay đổi — báo người lập trình trước khi chạy tiếp.', v, nm; end if;
    raise notice 'Bỏ qua % (%): đã chạy', v, nm;
    return;
  end if;
  execute b;
  insert into public.app_migrations (version, name, checksum) values (v, nm, ck);
  raise notice 'Đã chạy % (%)', v, nm;
end $mig$;
