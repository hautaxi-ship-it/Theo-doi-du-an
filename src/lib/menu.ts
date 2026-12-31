// Khung menu theo phân hệ (chốt cấu trúc 23/12/2026, docs/cau-truc-phan-mem.md).
// Cấp 1 = phân hệ, cấp 2 = mục. Mục đã làm có `href` tới trang thật và `right` (quyền xem); mục chưa làm trỏ tới /sap-co/<phân hệ>/<mục>.
// Đây là nguồn duy nhất cho Sidebar và trang "Sắp có": thêm / đổi mục chỉ sửa ở đây.

import { ScanLine, ListTree,
  ArrowLeftRight,
  Ban,
  Bell,
  Boxes,
  Calculator,
  CalendarClock,
  CalendarDays,
  ChartColumn,
  ChartGantt,
  CirclePause,
  ClipboardList,
  Coins,
  Cpu,
  FileCheck,
  FileClock,
  FilePlus,
  FileSpreadsheet,
  FileText,
  FileWarning,
  GitCompare,
  History,
  Inbox,
  KeyRound,
  LayoutDashboard,
  ListChecks,
  ListTodo,
  Package,
  PackageMinus,
  PackagePlus,
  PenLine,
  Printer,
  QrCode,
  Receipt,
  RefreshCw,
  Scale,
  Send,
  Settings,
  Shapes,
  ShieldCheck,
  ShoppingCart,
  Timer,
  Tags,
  TriangleAlert,
  Truck,
  Upload,
  Users,
  Wrench,
  type LucideIcon,
} from 'lucide-react';

export type MenuStage = 'GD1' | 'GD2' | 'GD3';

export interface MenuItem {
  id: string;
  /** Nhóm trong khung mục con (các mục cùng nhóm đứng liền nhau) */
  group: string;
  icon: LucideIcon;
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
      { id: 'lanh-dao', group: 'Tổng quan', icon: LayoutDashboard, label: 'Dashboard lãnh đạo khối', desc: 'Toàn cảnh đơn hàng, LSX, IO, tiến độ, chất lượng, kho của 3 nhà máy.' },
      { id: 'ban-lam-viec', group: 'Thực hiện', icon: ListTodo, label: 'Bàn làm việc của tôi', desc: 'Việc chờ mình xử lý ở mọi phân hệ, theo quyền và phạm vi.' },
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
      { id: 'tong-quan', group: 'Tổng quan', icon: LayoutDashboard, label: 'Tổng quan đơn hàng', href: '/don-hang', right: 'po.x' },
      { id: 'khach-hang', group: 'Danh mục', icon: Users, label: 'Khách hàng', href: '/khach-hang', right: 'po.x' },
      { id: 'san-pham', group: 'Danh mục', icon: Boxes, label: 'Sản phẩm & đóng kiện', href: '/danh-muc/san-pham', right: 'po.x' },
      { id: 'du-bao', group: 'Giao dịch', icon: ChartColumn, label: 'Dự báo / Hợp đồng khung', href: '/du-bao', right: 'po.x' },
      { id: 'po', group: 'Giao dịch', icon: FileText, label: 'PO khách hàng', href: '/po', right: 'po.x' },
      { id: 'bao-gia', group: 'Giao dịch', icon: Calculator, label: 'Báo giá', href: '/bao-gia', right: 'po.x', sub: 'bao_gia' },
      { id: 'bbgh', group: 'Giao dịch', icon: FileCheck, label: 'Biên bản giao hàng', href: '/bbgh', right: 'bbgh.x' },
      { id: 'giao-hang', group: 'Theo dõi', icon: Truck, label: 'Theo dõi giao hàng', href: '/giao-hang', right: 'po.x' },
      { id: 'chuyen-cont', group: 'Theo dõi', icon: Package, label: 'Chuyến cont', href: '/giao-hang/cont', right: 'po.x' },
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
      { id: 'tong-quan', group: 'Tổng quan', icon: LayoutDashboard, label: 'Tổng quan kế hoạch', href: '/ke-hoach', right: 'lsx.x' },
      { id: 'kh-sx', group: 'Tổng quan', icon: CalendarClock, label: 'Kế hoạch sản xuất', href: '/ke-hoach/san-xuat', right: 'kh.xem' },
      { id: 'lsx', group: 'Giao dịch', icon: ClipboardList, label: 'Lệnh sản xuất', href: '/ke-hoach/lsx', right: 'lsx.x' },
      { id: 'de-xuat', group: 'Giao dịch', icon: FileClock, label: 'Đề xuất LSX chờ duyệt', href: '/ke-hoach/de-xuat', right: 'lsx.x' },
      { id: 'dung-huy', group: 'Giao dịch', icon: CirclePause, label: 'Dừng / tiếp tục / hủy LSX', href: '/ke-hoach/dung-huy', right: 'lsx.x' },
      { id: 'tuan', group: 'Theo dõi', icon: CalendarClock, label: 'Kế hoạch tuần theo sản phẩm', href: '/ke-hoach/tuan', right: 'lsx.x' },
      { id: 'gantt', group: 'Theo dõi', icon: ChartGantt, label: 'Gantt', href: '/ke-hoach/gantt', right: 'lsx.x' },
      { id: 'can-tai', group: 'Theo dõi', icon: Scale, label: 'Cân tải', href: '/ke-hoach/can-tai', right: 'lsx.x' },
      { id: 'canh-bao', group: 'Theo dõi', icon: TriangleAlert, label: 'Cảnh báo trễ', href: '/ke-hoach/canh-bao', right: 'lsx.x' },
      { id: 'bao-cao-loi', group: 'Theo dõi', icon: FileWarning, label: 'Báo cáo lỗi (lệnh F)', href: '/ke-hoach/bao-cao-loi', right: 'lsx.x' },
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
      { id: 'tong-quan', group: 'Tổng quan', icon: LayoutDashboard, label: 'Tổng quan kỹ thuật' },
      { id: 'ten-tuong-duong', group: 'Danh mục', icon: Tags, label: 'Tên tương đương công đoạn', desc: 'Ghép tên công đoạn trong BOM với danh mục.' },
      { id: 'up-bom', group: 'Thực hiện', icon: Upload, label: 'Up BOM', desc: 'Đọc BOM chuẩn (sheet ĐMVT(CHÍNH)), lấy cách đọc của hệ thống cũ.' },
      { id: 'kiem-tra-bom', group: 'Thực hiện', icon: ListChecks, label: 'Kiểm tra cấu trúc BOM', desc: 'Cấp cụm, mã, số lượng, trình tự công đoạn, điểm chuyển nhà máy.' },
      { id: 'phat-hanh', group: 'Thực hiện', icon: Send, label: 'Phát hành BOM vào LSX', desc: 'Đưa BOM đã kiểm vào LSX thành chi tiết + trình tự công đoạn.' },
      { id: 'doi-bom', group: 'Thực hiện', icon: GitCompare, label: 'So sánh / đổi BOM', desc: 'So 2 lần sửa đổi, áp thay đổi lên LSX đang chạy.' },
      { id: 'cong-nghe-may', group: 'Thực hiện', icon: Cpu, label: 'Công nghệ máy', desc: 'Phân máy theo vật liệu, độ dày, chiều dài; phiếu QT.KTCN.KTSP/05-BM04.' },
      { id: 'nesting', group: 'Thực hiện', icon: Shapes, label: 'Nesting', desc: 'Xếp hình cắt, gợi ý dùng remnant trước tấm mới.' },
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
      { id: 'tong-quan', group: 'Tổng quan', icon: LayoutDashboard, label: 'Tổng quan IO' },
      { id: 'danh-sach', group: 'Giao dịch', icon: FilePlus, label: 'Tạo / danh sách IO', desc: 'IO chỉ phát sinh nơi mã nhà máy đổi trên trình tự công đoạn; không tự sinh.' },
      { id: 'ky', group: 'Giao dịch', icon: PenLine, label: 'Ký 5 cấp', desc: 'CV KH → TBP KH → TP KH → Kế toán → Lãnh đạo, tại nhà máy đặt.' },
      { id: 'nhan', group: 'Giao dịch', icon: Inbox, label: 'Nhận / từ chối IO', desc: 'Nhà máy nhận xác nhận hoặc từ chối, cam kết ngày giao.' },
      { id: 'bbgh', group: 'Giao dịch', icon: FileCheck, label: 'Biên bản giao hàng (BBGH)', desc: 'Lập, in, ký BBGH giữa các nhà máy (hệ thống cũ: Tạo BBGH).' },
      { id: 'doi-chieu', group: 'Theo dõi', icon: GitCompare, label: 'Đối chiếu', desc: 'Đối chiếu số đặt / giao / nhận theo IO.' },
      { id: 'hoa-don', group: 'Theo dõi', icon: Receipt, label: 'Hóa đơn nội bộ', desc: 'Theo dõi xuất hóa đơn nội bộ theo IO.' },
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
      { id: 'tong-quan', group: 'Tổng quan', icon: LayoutDashboard, label: 'Tổng quan kho' },
      { id: 'ton-kho', group: 'Danh mục', icon: Boxes, label: 'Vật tư & tồn kho', desc: 'Mọi loại vật tư, thay Google Sheet đang dùng.' },
      { id: 'remnant', group: 'Danh mục', icon: Shapes, label: 'Remnant (tấm dư)', desc: 'Mã + nhãn QR riêng, vật liệu, độ dày, kích thước còn lại, vị trí, sinh từ LSX nào.' },
      { id: 'nhap', group: 'Giao dịch', icon: PackagePlus, label: 'Nhập kho' },
      { id: 'cap-phat', group: 'Giao dịch', icon: PackageMinus, label: 'Cấp phát theo định mức BOM', desc: 'Cấp vật tư cho LSX theo định mức BOM.' },
      { id: 'cap-phoi', group: 'Giao dịch', icon: Package, label: 'Cấp phôi gia công', desc: 'Cấp phôi / BTP sang nhà máy khác gia công (không tính tiền).' },
      { id: 'de-nghi-mua', group: 'Giao dịch', icon: ShoppingCart, label: 'Đề nghị mua (tạm)' },
      { id: 'kiem-ke', group: 'Giao dịch', icon: ListChecks, label: 'Kiểm kê' },
      { id: 'ton-dau-ky', group: 'Giao dịch', icon: FileSpreadsheet, label: 'Nhập tồn đầu kỳ từ Excel' },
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
      { id: 'tong-quan', group: 'Tổng quan', icon: LayoutDashboard, label: 'Tổng quan sản xuất', href: '/tong-quan', right: 'ovw.x' },
      { id: 'quet', group: 'Thực hiện', icon: QrCode, label: 'Quét QR tiến độ', href: '/quet', right: 'scan.x' },
      { id: 'nhap-excel', group: 'Thực hiện', icon: FileSpreadsheet, label: 'Nhập tiến độ từ Excel', desc: 'Như "Nhập tiến độ" Excel của hệ thống cũ.' },
      { id: 'chuyen-giao', group: 'Thực hiện', icon: ArrowLeftRight, label: 'Chuyển giao', href: '/chuyen-giao', right: 'scan.x' },
      { id: 'lenh', group: 'Thực hiện', icon: Printer, label: 'Lệnh & In QR', href: '/lenh', right: 'data.x' },
      { id: 'bao-huy', group: 'Thực hiện', icon: Ban, label: 'Báo hủy chi tiết', desc: 'Báo hủy / khôi phục / giảm số lượng như hệ thống cũ (0018).' },
      { id: 'lich-su', group: 'Báo cáo', icon: History, label: 'Lịch sử quét', href: '/lich-su', right: 'his.x' },
      { id: 'bao-cao', group: 'Báo cáo', icon: ChartColumn, label: 'Báo cáo tiến độ', href: '/bao-cao', right: 'rep.x' },
      { id: 'dong-bo', group: 'Báo cáo', icon: RefreshCw, label: 'Báo cáo đồng bộ', desc: 'Như "Báo cáo đồng bộ" của hệ thống cũ (syn.x).' },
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
      { id: 'tong-quan', group: 'Tổng quan', icon: LayoutDashboard, label: 'Tổng quan chất lượng' },
      { id: 'danh-muc', group: 'Danh mục', icon: Tags, label: 'Danh mục chất lượng' },
      { id: 'scan-kiem-tra', group: 'Thực hiện', icon: QrCode, label: 'Scan kiểm tra', desc: 'Quét chi tiết, ghi đạt / lỗi (cùng màn hình quét, chế độ Kiểm tra).' },
      { id: 'phieu-loi', group: 'Thực hiện', icon: FileWarning, label: 'Phiếu lỗi', desc: 'Phiếu lỗi sinh lệnh F.' },
      { id: 'xu-ly', group: 'Thực hiện', icon: Wrench, label: 'Xử lý phiếu lỗi' },
      { id: 'lo-cho-kiem', group: 'Thực hiện', icon: Boxes, label: 'Lô chờ kiểm' },
    ],
  },
  {
    id: 'mua-hang',
    no: '8',
    label: 'Mua hàng & gia công ngoài',
    short: 'Mua hàng',
    stage: 'GD2',
    items: [
      { id: 'tong-quan', group: 'Tổng quan', icon: LayoutDashboard, label: 'Tổng quan mua hàng' },
      { id: 'de-nghi', group: 'Giao dịch', icon: ShoppingCart, label: 'Đề nghị mua → đơn mua' },
      { id: 'gia-cong-ngoai', group: 'Giao dịch', icon: Truck, label: 'Gia công ngoài' },
    ],
  },
  {
    id: 'thiet-bi',
    no: '9',
    label: 'Thiết bị & bảo trì',
    short: 'Thiết bị',
    stage: 'GD2',
    items: [
      { id: 'tong-quan', group: 'Tổng quan', icon: LayoutDashboard, label: 'Tổng quan thiết bị' },
      { id: 'danh-sach', group: 'Danh mục', icon: Wrench, label: 'Danh sách thiết bị' },
      { id: 'bao-tri', group: 'Thực hiện', icon: CalendarClock, label: 'Kế hoạch bảo trì' },
    ],
  },
  {
    id: 'gia-thanh',
    no: '10',
    label: 'Giá thành sản xuất',
    short: 'Giá thành',
    stage: 'GD3',
    items: [
      { id: 'tong-quan', group: 'Tổng quan', icon: Coins, label: 'Giá thành theo LSX' },
    ],
  },
  {
    id: 'nen-tang',
    no: '0',
    label: 'Nền tảng dùng chung',
    short: 'Nền tảng',
    stage: 'GD1',
    items: [
      { id: 'danh-muc', group: 'Danh mục', icon: Tags, label: 'Danh mục sản xuất', href: '/danh-muc', right: 'cat.x' },
      { id: 'thoi-gian-chuan', group: 'Danh mục', icon: Timer, label: 'Thời gian chuẩn & năng lực', href: '/danh-muc/thoi-gian-chuan', right: 'danhmuc.x' },
      { id: 'mau-ke-hoach', group: 'Danh mục', icon: CalendarClock, label: 'Mẫu kế hoạch giai đoạn', href: '/danh-muc/mau-ke-hoach', right: 'kh.xem' },
      { id: 'cong-doan-bom', group: 'Danh mục', icon: ListTree, label: 'Công đoạn BOM', href: '/danh-muc/cong-doan-bom', right: 'danhmuc.x' },
      { id: 'nhan-su', group: 'Danh mục', icon: Users, label: 'Nhân sự', href: '/nhan-su', right: 'admin' },
      { id: 'nguoi-quet', group: 'Danh mục', icon: ScanLine, label: 'Gán người quét', href: '/danh-muc/nguoi-quet', right: 'admin' },
      { id: 'phan-quyen', group: 'Quản trị', icon: ShieldCheck, label: 'Phân quyền', desc: 'Ba chiều: phân hệ × chức năng × phạm vi (nhà máy / công đoạn).' },
      { id: 'esign', group: 'Quản trị', icon: PenLine, label: 'E-Sign', desc: 'Ký điện tử dùng chung cho IO, BBGH, phiếu lỗi…' },
      { id: 'nhat-ky', group: 'Quản trị', icon: History, label: 'Nhật ký hệ thống' },
      { id: 'thiet-lap', group: 'Quản trị', icon: Settings, label: 'Thiết lập', href: '/thiet-lap', right: 'admin' },
      { id: 'lich-lam-viec', group: 'Quản trị', icon: CalendarDays, label: 'Lịch làm việc', href: '/thiet-lap/lich-lam-viec', right: 'kh.xem' },
      { id: 'thong-bao', group: 'Cá nhân', icon: Bell, label: 'Thông báo' },
      { id: 'doi-mat-khau', group: 'Cá nhân', icon: KeyRound, label: 'Đổi mật khẩu', href: '/doi-mat-khau' },
    ],
  },
];

export const STAGE_LABEL: Record<MenuStage, string> = { GD1: 'Giai đoạn 1', GD2: 'Giai đoạn 2', GD3: 'Giai đoạn 3' };

export const itemHref = (m: MenuModule, i: MenuItem) => i.href || `/sap-co/${m.id}/${i.id}`;

/** Tìm phân hệ / mục theo đường dẫn (cả trang thật lẫn /sap-co/...) */
export function findMenu(pathname: string): { m: MenuModule; i: MenuItem } | null {
  // nhiều mục khớp tiền tố (/ke-hoach và /ke-hoach/lsx) thì lấy đường dẫn dài nhất
  let kq: { m: MenuModule; i: MenuItem } | null = null;
  let dai = 0;
  for (const m of MENU) {
    for (const i of m.items) {
      const h = itemHref(m, i);
      if ((pathname === h || pathname.startsWith(h + '/')) && h.length > dai) {
        kq = { m, i };
        dai = h.length;
      }
    }
  }
  return kq;
}

/** Mục có được hiện cho người dùng không: trang thật theo quyền, mục "Sắp có" luôn hiện */
export function itemVisible(i: MenuItem, can: (r: string) => boolean, isAdmin: boolean): boolean {
  if (!i.href || !i.right) return true;
  return i.right === 'admin' ? isAdmin : can(i.right);
}
