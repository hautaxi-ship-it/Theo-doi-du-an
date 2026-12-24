// Khung menu theo phân hệ (chốt cấu trúc 23/12/2026, docs/cau-truc-phan-mem.md).
// Cấp 1 = phân hệ, cấp 2 = mục. Mục đã làm có `href` tới trang thật và `right` (quyền xem); mục chưa làm trỏ tới /sap-co/<phân hệ>/<mục>.
// Đây là nguồn duy nhất cho Sidebar và trang "Sắp có": thêm / đổi mục chỉ sửa ở đây.

export type MenuStage = 'GD1' | 'GD2' | 'GD3';

export interface MenuItem {
  id: string;
  label: string;
  /** Trang thật (đã làm). Không có = "Sắp có" */
  href?: string;
  /** Quyền xem (can) của trang thật; 'admin' = chỉ quản trị viên; không có = ai đăng nhập cũng thấy */
  right?: string;
  /** Mô tả ngắn hiện ở trang "Sắp có" */
  desc?: string;
  /** Phân hệ con bật / tắt được (app_settings 'sub_modules'); tắt thì mục hiện mờ */
  sub?: 'bao_gia';
}

export interface MenuModule {
  id: string;
  /** Số phân hệ trong tài liệu (0 = nền tảng, 'TT' = trung tâm điều hành) */
  no: string;
  label: string;
  short: string;
  stage: MenuStage;
  /** Dashboard riêng của phân hệ hiện gì (ghi ở trang "Sắp có") */
  dash?: string;
  items: MenuItem[];
}

export const MENU: MenuModule[] = [
  {
    id: 'dieu-hanh',
    no: 'TT',
    label: 'Trung tâm điều hành',
    short: 'Điều hành',
    stage: 'GD1',
    dash: 'Bàn làm việc theo người đăng nhập (việc chờ mình: ký, duyệt, nhận hàng, xử lý lỗi) và dashboard lãnh đạo khối (đơn hàng, tiến độ, trễ hạn, tải các nhà máy).',
    items: [
      { id: 'ban-lam-viec', label: 'Bàn làm việc của tôi', desc: 'Việc chờ mình xử lý ở mọi phân hệ, theo quyền và phạm vi.' },
      { id: 'lanh-dao', label: 'Dashboard lãnh đạo khối', desc: 'Toàn cảnh đơn hàng, LSX, IO, tiến độ, chất lượng, kho của 3 nhà máy.' },
    ],
  },
  {
    id: 'don-hang',
    no: '1',
    label: 'Quản trị đơn hàng',
    short: 'Đơn hàng',
    stage: 'GD1',
    dash: 'Số PO đang mở, giá trị, PO sắp đến hạn / trễ giao, tỷ lệ giao đúng hạn, báo giá chờ phản hồi.',
    items: [
      { id: 'tong-quan', label: 'Tổng quan đơn hàng', href: '/don-hang', right: 'po.x' },
      { id: 'khach-hang', label: 'Khách hàng', href: '/khach-hang', right: 'po.x' },
      { id: 'po', label: 'PO khách hàng', href: '/po', right: 'po.x' },
      { id: 'bao-gia', label: 'Báo giá', href: '/bao-gia', right: 'po.x', sub: 'bao_gia' },
      { id: 'bbgh', label: 'Biên bản giao hàng', href: '/bbgh', right: 'bbgh.x' },
      { id: 'giao-hang', label: 'Theo dõi giao hàng', href: '/giao-hang', right: 'po.x' },
    ],
  },
  {
    id: 'ke-hoach',
    no: '2',
    label: 'Kế hoạch & lệnh sản xuất',
    short: 'Kế hoạch & LSX',
    stage: 'GD1',
    dash: 'LSX theo trạng thái và nhà máy đầu mối, đề xuất LSX chờ duyệt, LSX trễ / nguy cơ trễ, tải các nhà máy.',
    items: [
      { id: 'tong-quan', label: 'Tổng quan kế hoạch' },
      { id: 'lsx', label: 'Lệnh sản xuất (tạo LSX 3 nguồn)', desc: 'Tạo LSX từ PO khách hàng / Phiếu yêu cầu BLĐ / Chỉ đạo BLĐ (đã chốt), lệnh M / L / F.' },
      { id: 'de-xuat', label: 'Đề xuất LSX chờ duyệt', desc: 'Chỉ đạo BLĐ: CV KH lập, TP KH nhà máy đầu mối duyệt thì mới cấp số.' },
      { id: 'dung-huy', label: 'Dừng / tiếp tục / hủy LSX', desc: 'Dừng, tiếp tục, hủy hoặc giảm số lượng giữa chừng, có nhật ký.' },
      { id: 'gantt', label: 'Gantt', desc: 'Biểu đồ thời gian LSX theo nhà máy và công đoạn.' },
      { id: 'can-tai', label: 'Cân tải', desc: 'Tải công đoạn / nhà máy theo tuần, phát hiện quá tải.' },
      { id: 'canh-bao', label: 'Cảnh báo trễ', desc: 'Trễ, nguy cơ trễ, đúng tiến độ cho PO, LSX, IO.' },
    ],
  },
  {
    id: 'ky-thuat',
    no: '3',
    label: 'Kỹ thuật',
    short: 'Kỹ thuật',
    stage: 'GD1',
    dash: 'BOM chờ kiểm tra / chờ phát hành, BOM có lỗi cấu trúc, công đoạn chưa có tên tương đương, phiếu công nghệ máy, nesting.',
    items: [
      { id: 'tong-quan', label: 'Tổng quan kỹ thuật' },
      { id: 'up-bom', label: 'Up BOM', desc: 'Đọc BOM chuẩn (sheet ĐMVT(CHÍNH)), lấy cách đọc của hệ thống cũ.' },
      { id: 'kiem-tra-bom', label: 'Kiểm tra cấu trúc BOM', desc: 'Cấp cụm, mã, số lượng, trình tự công đoạn, điểm chuyển nhà máy.' },
      { id: 'ten-tuong-duong', label: 'Tên tương đương công đoạn', desc: 'Ghép tên công đoạn trong BOM với danh mục.' },
      { id: 'phat-hanh', label: 'Phát hành BOM vào LSX', desc: 'Đưa BOM đã kiểm vào LSX thành chi tiết + trình tự công đoạn.' },
      { id: 'doi-bom', label: 'So sánh / đổi BOM', desc: 'So 2 lần sửa đổi, áp thay đổi lên LSX đang chạy.' },
      { id: 'cong-nghe-may', label: 'Công nghệ máy', desc: 'Phân máy theo vật liệu, độ dày, chiều dài; phiếu QT.KTCN.KTSP/05-BM04.' },
      { id: 'nesting', label: 'Nesting', desc: 'Xếp hình cắt, gợi ý dùng remnant trước tấm mới.' },
    ],
  },
  {
    id: 'io',
    no: '4',
    label: 'Đơn hàng nội bộ (IO)',
    short: 'IO',
    stage: 'GD1',
    dash: 'IO theo trạng thái, IO chờ mình ký, IO trễ cam kết, giá trị đặt / nhận giữa các nhà máy.',
    items: [
      { id: 'tong-quan', label: 'Tổng quan IO' },
      { id: 'danh-sach', label: 'Tạo / danh sách IO', desc: 'IO chỉ phát sinh nơi mã nhà máy đổi trên trình tự công đoạn; không tự sinh.' },
      { id: 'ky', label: 'Ký 5 cấp', desc: 'CV KH → TBP KH → TP KH → Kế toán → Lãnh đạo, tại nhà máy đặt.' },
      { id: 'nhan', label: 'Nhận / từ chối IO', desc: 'Nhà máy nhận xác nhận hoặc từ chối, cam kết ngày giao.' },
      { id: 'bbgh', label: 'Biên bản giao hàng (BBGH)', desc: 'Lập, in, ký BBGH giữa các nhà máy (hệ thống cũ: Tạo BBGH).' },
      { id: 'doi-chieu', label: 'Đối chiếu', desc: 'Đối chiếu số đặt / giao / nhận theo IO.' },
      { id: 'hoa-don', label: 'Hóa đơn nội bộ', desc: 'Theo dõi xuất hóa đơn nội bộ theo IO.' },
    ],
  },
  {
    id: 'kho',
    no: '5',
    label: 'Kho vật tư',
    short: 'Kho vật tư',
    stage: 'GD1',
    dash: 'Tồn kho theo loại / nhà máy, vật tư dưới ngưỡng, remnant có thể dùng, cấp phát theo LSX, đề nghị mua đang chờ.',
    items: [
      { id: 'tong-quan', label: 'Tổng quan kho' },
      { id: 'ton-kho', label: 'Vật tư & tồn kho', desc: 'Mọi loại vật tư, thay Google Sheet đang dùng.' },
      { id: 'nhap', label: 'Nhập kho' },
      { id: 'cap-phat', label: 'Cấp phát theo định mức BOM', desc: 'Cấp vật tư cho LSX theo định mức BOM.' },
      { id: 'cap-phoi', label: 'Cấp phôi gia công', desc: 'Cấp phôi / BTP sang nhà máy khác gia công (không tính tiền).' },
      { id: 'kiem-ke', label: 'Kiểm kê' },
      { id: 'remnant', label: 'Remnant (tấm dư)', desc: 'Mã + nhãn QR riêng, vật liệu, độ dày, kích thước còn lại, vị trí, sinh từ LSX nào.' },
      { id: 'de-nghi-mua', label: 'Đề nghị mua (tạm)' },
      { id: 'ton-dau-ky', label: 'Nhập tồn đầu kỳ từ Excel' },
    ],
  },
  {
    id: 'tien-do',
    no: '6',
    label: 'Tiến độ sản xuất',
    short: 'Tiến độ SX',
    stage: 'GD1',
    dash: 'Tổng quan sản xuất đã có: đang làm / trễ / xong theo nhà máy, hàng chờ nhận, sản lượng 14 ngày, công đoạn chậm nhất.',
    items: [
      { id: 'tong-quan', label: 'Tổng quan sản xuất', href: '/tong-quan', right: 'ovw.x' },
      { id: 'quet', label: 'Quét QR tiến độ', href: '/quet', right: 'scan.x' },
      { id: 'nhap-excel', label: 'Nhập tiến độ từ Excel', desc: 'Như "Nhập tiến độ" Excel của hệ thống cũ.' },
      { id: 'chuyen-giao', label: 'Chuyển giao', href: '/chuyen-giao', right: 'scan.x' },
      { id: 'lenh', label: 'Lệnh & In QR', href: '/lenh', right: 'data.x' },
      { id: 'bao-huy', label: 'Báo hủy chi tiết', desc: 'Báo hủy / khôi phục / giảm số lượng như hệ thống cũ (0018).' },
      { id: 'lich-su', label: 'Lịch sử quét', href: '/lich-su', right: 'his.x' },
      { id: 'bao-cao', label: 'Báo cáo tiến độ', href: '/bao-cao', right: 'rep.x' },
      { id: 'dong-bo', label: 'Báo cáo đồng bộ', desc: 'Như "Báo cáo đồng bộ" của hệ thống cũ (syn.x).' },
    ],
  },
  {
    id: 'chat-luong',
    no: '7',
    label: 'Chất lượng',
    short: 'Chất lượng',
    stage: 'GD1',
    dash: 'Phiếu lỗi mở / đã xử lý, lô chờ kiểm, tỷ lệ lỗi theo công đoạn / nhà máy, lệnh F phát sinh.',
    items: [
      { id: 'tong-quan', label: 'Tổng quan chất lượng' },
      { id: 'scan-kiem-tra', label: 'Scan kiểm tra', desc: 'Quét chi tiết, ghi đạt / lỗi (cùng màn hình quét, chế độ Kiểm tra).' },
      { id: 'phieu-loi', label: 'Phiếu lỗi', desc: 'Phiếu lỗi sinh lệnh F.' },
      { id: 'xu-ly', label: 'Xử lý phiếu lỗi' },
      { id: 'lo-cho-kiem', label: 'Lô chờ kiểm' },
      { id: 'danh-muc', label: 'Danh mục chất lượng' },
    ],
  },
  {
    id: 'mua-hang',
    no: '8',
    label: 'Mua hàng & gia công ngoài',
    short: 'Mua hàng',
    stage: 'GD2',
    items: [
      { id: 'tong-quan', label: 'Tổng quan mua hàng' },
      { id: 'de-nghi', label: 'Đề nghị mua → đơn mua' },
      { id: 'gia-cong-ngoai', label: 'Gia công ngoài' },
    ],
  },
  {
    id: 'thiet-bi',
    no: '9',
    label: 'Thiết bị & bảo trì',
    short: 'Thiết bị',
    stage: 'GD2',
    items: [
      { id: 'tong-quan', label: 'Tổng quan thiết bị' },
      { id: 'danh-sach', label: 'Danh sách thiết bị' },
      { id: 'bao-tri', label: 'Kế hoạch bảo trì' },
    ],
  },
  {
    id: 'gia-thanh',
    no: '10',
    label: 'Giá thành sản xuất',
    short: 'Giá thành',
    stage: 'GD3',
    items: [{ id: 'tong-quan', label: 'Giá thành theo LSX' }],
  },
  {
    id: 'nen-tang',
    no: '0',
    label: 'Nền tảng dùng chung',
    short: 'Nền tảng',
    stage: 'GD1',
    items: [
      { id: 'danh-muc', label: 'Danh mục sản xuất', href: '/danh-muc', right: 'cat.x' },
      { id: 'nhan-su', label: 'Nhân sự', href: '/nhan-su', right: 'admin' },
      { id: 'phan-quyen', label: 'Phân quyền', desc: 'Ba chiều: phân hệ × chức năng × phạm vi (nhà máy / công đoạn).' },
      { id: 'esign', label: 'E-Sign', desc: 'Ký điện tử dùng chung cho IO, BBGH, phiếu lỗi…' },
      { id: 'thong-bao', label: 'Thông báo' },
      { id: 'nhat-ky', label: 'Nhật ký hệ thống' },
      { id: 'thiet-lap', label: 'Thiết lập', href: '/thiet-lap', right: 'admin' },
      { id: 'doi-mat-khau', label: 'Đổi mật khẩu', href: '/doi-mat-khau' },
    ],
  },
];

export const STAGE_LABEL: Record<MenuStage, string> = { GD1: 'Giai đoạn 1', GD2: 'Giai đoạn 2', GD3: 'Giai đoạn 3' };

export const itemHref = (m: MenuModule, i: MenuItem) => i.href || `/sap-co/${m.id}/${i.id}`;

/** Tìm phân hệ / mục theo đường dẫn (cả trang thật lẫn /sap-co/...) */
export function findMenu(pathname: string): { m: MenuModule; i: MenuItem } | null {
  for (const m of MENU) {
    for (const i of m.items) {
      const h = itemHref(m, i);
      if (pathname === h || pathname.startsWith(h + '/')) return { m, i };
    }
  }
  return null;
}

/** Mục có được hiện cho người dùng không: trang thật theo quyền, mục "Sắp có" luôn hiện */
export function itemVisible(i: MenuItem, can: (r: string) => boolean, isAdmin: boolean): boolean {
  if (!i.href || !i.right) return true;
  return i.right === 'admin' ? isAdmin : can(i.right);
}
