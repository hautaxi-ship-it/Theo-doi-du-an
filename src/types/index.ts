export type Factory = 'THCK' | 'TBCD' | 'NMK';

export const FACTORY_NAMES: Record<Factory, string> = {
  THCK: 'Tổ hợp Cơ khí (THCK)',
  TBCD: 'Thiết bị Chuyên dụng (TBCD)',
  NMK: 'Nhà máy Khuôn (NMK)',
};

export type OrderType = 'XUAT_KHAU' | 'TRONG_NUOC';

export type ExportMarket = 'MY' | 'UC' | 'CHAU_AU' | 'CHAU_A_KHAC';
export type DomesticRegion = 'MIEN_NAM' | 'MIEN_BAC' | 'MIEN_TRUNG';

export const EXPORT_MARKET_LABELS: Record<ExportMarket, string> = {
  MY: 'Thị trường Mỹ (USA)',
  UC: 'Thị trường Úc (Australia)',
  CHAU_AU: 'Thị trường Châu Âu (EU)',
  CHAU_A_KHAC: 'Châu Á & Thị trường khác',
};

export const DOMESTIC_REGION_LABELS: Record<DomesticRegion, string> = {
  MIEN_NAM: 'Miền Nam',
  MIEN_BAC: 'Miền Bắc',
  MIEN_TRUNG: 'Miền Trung',
};

export type OrderStatus =
  | 'TIEP_NHAN_PO'
  | 'CHUAN_BI_KT_VAT_TU'
  | 'DANG_SAN_XUAT'
  | 'NGHIEM_THU_DONG_GOI'
  | 'DANG_GIAO_HANG'
  | 'HOAN_THANH'
  | 'TAM_DUNG_TRE_HAN';

export const ORDER_STATUS_LABELS: Record<OrderStatus, { label: string; color: string; badgeClass: string }> = {
  TIEP_NHAN_PO: { label: 'Tiếp nhận PO', color: 'blue', badgeClass: 'bg-blue-100 text-blue-800 border-blue-300' },
  CHUAN_BI_KT_VAT_TU: { label: 'Chuẩn bị KT & Vật tư', color: 'indigo', badgeClass: 'bg-indigo-100 text-indigo-800 border-indigo-300' },
  DANG_SAN_XUAT: { label: 'Đang sản xuất', color: 'amber', badgeClass: 'bg-amber-100 text-amber-800 border-amber-300' },
  NGHIEM_THU_DONG_GOI: { label: 'Nghiệm thu / Đóng gói', color: 'purple', badgeClass: 'bg-purple-100 text-purple-800 border-purple-300' },
  DANG_GIAO_HANG: { label: 'Đang giao hàng', color: 'cyan', badgeClass: 'bg-cyan-100 text-cyan-800 border-cyan-300' },
  HOAN_THANH: { label: 'Hoàn thành', color: 'emerald', badgeClass: 'bg-emerald-100 text-emerald-800 border-emerald-300' },
  // Mã giữ nguyên để tương thích dữ liệu cũ; chỉ mang nghĩa "Tạm dừng".
  // Trễ hạn được tính tự động từ hạn giao (xem src/lib/delay-utils.ts), không dựa vào trạng thái này.
  TAM_DUNG_TRE_HAN: { label: 'Tạm dừng', color: 'slate', badgeClass: 'bg-slate-200 text-slate-800 border-slate-400' },
};

export type Priority = 'BINH_THUONG' | 'CAO' | 'KHAN_CAP';

export interface CustomerOrder {
  id: string;
  orderCode: string; // VD: PO-US-2026-001
  customerName: string;
  customerCode?: string;
  projectName: string;
  orderType: OrderType;
  market?: ExportMarket;
  region?: DomesticRegion;
  poDate: string; // YYYY-MM-DD
  deliveryDeadline: string; // YYYY-MM-DD
  actualDeliveryDate?: string;
  status: OrderStatus;
  progressPercent: number; // 0-100
  primaryFactory: Factory;
  participatingFactories?: Factory[];
  manager: string; // Kỹ sư phụ trách
  totalQuantity: number;
  unit: string;
  totalValue: number; // VND
  currency: string;
  priority: Priority;
  notes?: string;
  createdAt: string;
  updatedAt: string;
}

export interface TechnicalDocument {
  id: string;
  orderId: string;
  docCode: string;
  title: string;
  category: 'BAN_VE' | 'BOM' | 'QUY_TRINH_CN' | 'TIEU_CHUAN_KCS' | 'KHAC';
  version: string; // e.g. "v1.0", "v1.2", "v2.0"
  status: 'DU_THAO' | 'CHO_DUYET' | 'DA_PHE_DUYET' | 'CAN_CHINH_SUA';
  approver?: string;
  approvedDate?: string;
  fileUrl?: string;
  fileName?: string;
  changeLog?: string;
  updatedAt: string;
}

// 'TRE_HAN' chỉ còn để đọc dữ liệu cũ; trễ hạn được tính tự động (src/lib/delay-utils.ts)
export type MOStatus = 'CHUA_BAT_DAU' | 'DANG_GIAO_CONG' | 'KIEM_TRA_KCS' | 'HOAN_THANH' | 'TRE_HAN';

export interface MOPreparationProgress {
  technicalDocsProgress: number; // Tiến độ ra hồ sơ sản xuất (0-100%)
  materialFeedbackProgress: number; // Tiến độ phản hồi vật tư (0-100%)
}

export interface MOExecutionProgress {
  materialArrivalProgress: number; // Tiến độ vật tư về (0-100%)
  productionStartProgress: number; // Tiến độ triển khai sản xuất (0-100%)
  productionProgress: number; // Tiến độ sản xuất (0-100%)
}

export type MOMilestoneKey =
  | 'technicalDocsProgress'
  | 'materialFeedbackProgress'
  | 'materialArrivalProgress'
  | 'productionStartProgress'
  | 'productionProgress';

export const MO_MILESTONE_LABELS: Record<MOMilestoneKey, string> = {
  technicalDocsProgress: 'Tiến độ ra hồ sơ sản xuất',
  materialFeedbackProgress: 'Tiến độ phản hồi vật tư',
  materialArrivalProgress: 'Tiến độ vật tư về',
  productionStartProgress: 'Tiến độ triển khai sản xuất',
  productionProgress: 'Tiến độ sản xuất',
};

export interface MOAttachment {
  id: string;
  fileName: string;
  url: string;
  storagePath?: string;
  fileType?: string;
  fileSize?: number;
  uploadedByUid: string;
  uploadedByName: string;
  uploadedAt: string;
}

export interface MOMilestoneMeta {
  note?: string; // Ghi chú ngắn tối đa 500 ký tự
  attachments?: MOAttachment[];
}

export interface MOProgressHistoryEntry {
  id: string;
  milestoneKey: MOMilestoneKey;
  milestoneLabel: string;
  oldValue: number;
  newValue: number;
  note?: string;
  actionType?: 'PROGRESS_UPDATE' | 'ATTACHMENT_ADDED' | 'ATTACHMENT_REMOVED';
  attachmentName?: string;
  updatedByUid: string;
  updatedByName: string;
  updatedByRole: string;
  updatedAt: string;
}

export type MODetailPhaseStatus =
  | 'DANG_CHUAN_BI'
  | 'DU_DIEU_KIEN_SAN_XUAT'
  | 'DANG_SAN_XUAT'
  | 'HOAN_THANH';

export const MO_DETAIL_PHASE_META: Record<
  MODetailPhaseStatus,
  { label: string; badgeClass: string; description: string }
> = {
  DANG_CHUAN_BI: {
    label: 'Đang chuẩn bị',
    badgeClass: 'bg-slate-100 text-slate-700 border-slate-300',
    description: 'Chưa hoàn tất 100% Hồ sơ sản xuất và Phản hồi vật tư',
  },
  DU_DIEU_KIEN_SAN_XUAT: {
    label: 'Đủ điều kiện sản xuất',
    badgeClass: 'bg-sky-100 text-sky-800 border-sky-300',
    description: 'Tiến độ chuẩn bị đạt 100%, sẵn sàng triển khai sản xuất',
  },
  DANG_SAN_XUAT: {
    label: 'Đang sản xuất',
    badgeClass: 'bg-amber-100 text-amber-800 border-amber-300',
    description: 'Đang triển khai và gia công sản xuất trên chuyền',
  },
  HOAN_THANH: {
    label: 'Hoàn thành',
    badgeClass: 'bg-emerald-100 text-emerald-800 border-emerald-300',
    description: 'Hoàn thành 100% chuẩn bị và sản xuất',
  },
};

/**
 * Danh sách mã dòng sản phẩm cố định cho Lệnh sản xuất (LSX)
 */
export type ProductLineCode =
  | 'THUG'
  | 'CHAS'
  | 'SMRM'
  | 'DBUS'
  | 'TBCN'
  | 'TBNN'
  | 'CKXD'
  | 'LKPT'
  | 'KDNG'
  | 'TTRD'
  | 'DHRO'
  | 'MOLD';

export const PRODUCT_LINE_OPTIONS: Array<{ code: ProductLineCode; label: string }> = [
  { code: 'THUG', label: 'Thùng xe' },
  { code: 'CHAS', label: 'Chassis' },
  { code: 'SMRM', label: 'Sơ mi rơ moóc' },
  { code: 'DBUS', label: 'Xe bus' },
  { code: 'TBCN', label: 'Thiết bị công nghiệp' },
  { code: 'TBNN', label: 'Thiết bị nông nghiệp' },
  { code: 'CKXD', label: 'Cơ khí xây dựng' },
  { code: 'LKPT', label: 'Linh kiện phụ tùng' },
  { code: 'KDNG', label: 'Kinh doanh ngoài' },
  { code: 'TTRD', label: 'Đh TTRD' },
  { code: 'DHRO', label: 'Đơn hàng rời' },
  { code: 'MOLD', label: 'Gia công khuôn' },
];

export const PRODUCT_LINE_LABELS: Record<ProductLineCode, string> = {
  THUG: 'Thùng xe',
  CHAS: 'Chassis',
  SMRM: 'Sơ mi rơ moóc',
  DBUS: 'Xe bus',
  TBCN: 'Thiết bị công nghiệp',
  TBNN: 'Thiết bị nông nghiệp',
  CKXD: 'Cơ khí xây dựng',
  LKPT: 'Linh kiện phụ tùng',
  KDNG: 'Kinh doanh ngoài',
  TTRD: 'Đh TTRD',
  DHRO: 'Đơn hàng rời',
  MOLD: 'Gia công khuôn',
};

/**
 * Phân loại Lệnh sản xuất:
 * - M: Mẫu
 * - L: Hàng loạt (chỉ loại L được tính vào % tiến độ PO)
 * - F: Lỗi (bắt buộc nhập nguyên nhân & nhà máy chịu trách nhiệm)
 */
export type MOType = 'M' | 'L' | 'F';

export const MO_TYPE_LABELS: Record<MOType, { label: string; shortLabel: string; badgeClass: string; description: string }> = {
  M: {
    label: 'M - Mẫu',
    shortLabel: 'Mẫu',
    badgeClass: 'bg-sky-100 text-sky-800 border-sky-300',
    description: 'Sản xuất thử nghiệm / mẫu đầu (không tính vào tiến độ PO)',
  },
  L: {
    label: 'L - Hàng loạt',
    shortLabel: 'Hàng loạt',
    badgeClass: 'bg-emerald-100 text-emerald-800 border-emerald-300',
    description: 'Sản xuất hàng loạt (tính trực tiếp vào % tiến độ PO)',
  },
  F: {
    label: 'F - Lỗi',
    shortLabel: 'Lỗi',
    badgeClass: 'bg-rose-100 text-rose-800 border-rose-300',
    description: 'Khắc phục lỗi (bắt buộc nhập nguyên nhân & nhà máy chịu trách nhiệm)',
  },
};

export interface ManufacturingOrder {
  id: string;
  poId: string; // Bắt buộc: Khóa ngoại liên kết Đơn hàng khách (PO)
  orderId: string; // Đồng bộ với poId để giữ tương thích toàn hệ thống
  orderCode: string;
  moCode: string; // Định dạng: [NHÀ_MÁY]-[MÃ_DÒNG_SP]-[YYYYMM]-[STT 4 số]-[LOẠI] (VD: TBCD-CHAS-202612-0001-L)
  legacyMoCode?: string; // Lưu mã LSX cũ trước khi chuyển đổi (nếu có)
  factory: Factory; // THCK, TBCD, hoặc NMK
  productLineCode: ProductLineCode; // Mã dòng sản phẩm
  productLine?: ProductLineCode; // Alias tương thích
  moType: MOType; // M (Mẫu), L (Hàng loạt), F (Lỗi)
  type?: MOType; // Alias tương thích
  yearMonth?: string; // YYYYMM (VD: 202612)
  sequenceNumber?: number; // STT tự tăng theo nhà máy + dòng SP + tháng
  defectReason?: string; // Bắt buộc khi moType === 'F'
  reason?: string; // Alias tương thích
  responsibleFactory?: Factory; // Bắt buộc khi moType === 'F'
  productPartName: string; // Cụm chi tiết/kết cấu
  quantity: number;
  unit: string;
  startDate: string;
  targetEndDate: string;
  actualEndDate?: string;
  progressPercent: number;
  preparationProgress?: MOPreparationProgress;
  executionProgress?: MOExecutionProgress;
  milestoneDetails?: Partial<Record<MOMilestoneKey, MOMilestoneMeta>>;
  progressHistory?: MOProgressHistoryEntry[];
  overallProgress?: number; // = (technicalDocsProgress * 0.15) + (materialFeedbackProgress * 0.25) + (productionProgress * 0.60)
  status: MOStatus;
  leadEngineer: string;
  workstation?: string; // Xưởng hàn, dập, sơn, lắp ráp...
  notes?: string;
  // ===== Mô hình LSX chung (xem src/lib/bom-model.ts) =====
  // Có giá trị 'LSX_CHUNG' = LSX chung chạy xuyên các nhà máy, `factory` là NHÀ MÁY ĐẦU MỐI.
  // Không có = LSX kiểu cũ (mỗi nhà máy một LSX), vẫn đọc và hiển thị bình thường.
  moModel?: MOModel;
  participatingFactories?: Factory[]; // Các nhà máy có bước công đoạn trong BOM
  activeBomVersionId?: string; // Bản BOM đang khóa cho LSX này
  defect?: MODefectInfo; // Chỉ dùng cho LSX loại F theo mô hình mới
  createdAt?: string;
  updatedAt?: string;
}

// 'CHAM_TRE' chỉ còn để đọc dữ liệu cũ; trễ hạn được tính tự động (src/lib/delay-utils.ts)
export type IOStatus =
  | 'CHO_TIEP_NHAN'
  | 'DANG_SAN_XUAT'
  | 'DA_GIAO_SANG_NM'
  | 'NGHIEM_THU_DAT'
  | 'NGHIEM_THU_KHONG_DAT'
  | 'CHAM_TRE';

export const IO_STATUS_LABELS: Record<IOStatus, { label: string; badgeClass: string }> = {
  CHO_TIEP_NHAN: { label: 'Chờ xác nhận', badgeClass: 'bg-slate-100 text-slate-700 border-slate-300' },
  DANG_SAN_XUAT: { label: 'Đang sản xuất', badgeClass: 'bg-amber-100 text-amber-800 border-amber-300' },
  DA_GIAO_SANG_NM: { label: 'Đã giao sang NM', badgeClass: 'bg-sky-100 text-sky-800 border-sky-300' },
  NGHIEM_THU_DAT: { label: 'Nghiệm thu đạt', badgeClass: 'bg-emerald-100 text-emerald-800 border-emerald-300' },
  NGHIEM_THU_KHONG_DAT: { label: 'Nghiệm thu không đạt', badgeClass: 'bg-rose-100 text-rose-800 border-rose-300' },
  CHAM_TRE: { label: 'Chậm trễ (trạng thái cũ)', badgeClass: 'bg-slate-100 text-slate-500 border-slate-300' },
};

/** Các trạng thái IO được chọn tay (CHAM_TRE chỉ còn để đọc dữ liệu cũ) */
export const SELECTABLE_IO_STATUSES: IOStatus[] = [
  'CHO_TIEP_NHAN',
  'DANG_SAN_XUAT',
  'DA_GIAO_SANG_NM',
  'NGHIEM_THU_DAT',
  'NGHIEM_THU_KHONG_DAT',
];

/**
 * Một dòng chi tiết trong IO theo mô hình mới.
 * Mỗi IO = 1 LSX × 1 nhà máy thực hiện × 1 đợt giao, gồm nhiều dòng chi tiết.
 */
export interface InternalOrderLine {
  id: string;
  bomItemId: string;
  partCode: string;
  partName: string;
  stepSeqs: number[]; // Các bước trong tuyến của chi tiết do NM thực hiện đảm nhận
  stageCodes: string[]; // Mã công đoạn tương ứng
  quantity: number; // SL đặt (= SL/ĐH của chi tiết)
  unit: string;
  deliverToFactory?: Factory; // NM nhận hàng thực tế (có thể khác đầu mối, VD THCK giao thẳng NMK)
  deliveredQty?: number;
  acceptedQty?: number; // SL nghiệm thu đạt (căn cứ xuất hóa đơn nội bộ)
  rejectedQty?: number; // SL nghiệm thu không đạt
  inspectedByFactory?: Factory; // NM kiểm tra đầu vào và xác nhận nghiệm thu
  note?: string;
}

export interface InternalOrder {
  id: string;
  ioCode: string; // VD: IO-2026-NMK-THCK-01
  sourceFactory: Factory; // Nhà máy phát sinh nhu cầu / đặt hàng
  targetFactory: Factory; // Nhà máy thực hiện gia công
  customerOrderId: string; // BẮT BUỘC: Đơn hàng khách gốc (hoặc suy ra từ Lệnh SX)
  customerOrderCode: string;
  manufacturingOrderId?: string; // Tùy chọn: Lệnh sản xuất trực tiếp
  moCode?: string;
  itemDescription: string; // Chi tiết/Khuôn/Bộ phận cần gia công
  quantity: number;
  unit: string;
  requestDate: string;
  requiredDate: string; // Hạn cần giao sang NM bạn
  committedDate: string; // NM bạn cam kết giao
  actualDate?: string;
  status: IOStatus;
  progressPercent: number;
  urgencyLevel: Priority;
  impactOnCustomerOrder: string; // Ảnh hưởng nếu trễ
  contactPerson: string;
  invoiceStatus?: 'CHUA_XUAT_HD' | 'DA_XUAT_HD_NOI_BO';
  invoiceNumber?: string;
  invoicedAt?: string;
  invoicedAmount?: number;
  // ===== Mô hình LSX chung =====
  bomVersionId?: string;
  deliveryBatchNo?: number; // Đợt giao (1, 2, ...)
  lines?: InternalOrderLine[]; // Có giá trị = IO theo mô hình mới
  createdAt?: string;
  updatedAt?: string;
}

export interface MaterialItem {
  id: string;
  orderId: string;
  materialCode: string;
  materialName: string;
  specifications: string;
  unit: string;
  requiredQty: number;
  availableStock: number;
  requestedQty: number; // Đã lập PR
  arrivedQty: number; // Đã về kho
  shortageQty: number; // Còn thiếu = requiredQty - (availableStock + arrivedQty)
  status: 'DU_VAT_TU' | 'CHO_HANG_VE' | 'CANH_BAO_THIEU';
  leadTimeDays?: number;
  supplier?: string;
  expectedDate?: string;
  createdAt?: string;
  updatedAt?: string;
}

export interface PurchaseRequest {
  id: string;
  orderId: string;
  prCode: string; // VD: PR-2026-042
  requestDate: string;
  itemsSummary: string;
  factory: Factory;
  requester: string;
  expectedArrivalDate: string;
  actualArrivalDate?: string;
  supplier: string;
  status: 'CHO_DUYET' | 'DA_DUYET_PO' | 'DANG_GIAO' | 'DA_NHAP_KHO' | 'TRE_HAN';
  totalCostEstimate?: number;
  createdAt?: string;
  updatedAt?: string;
}

export interface Issue {
  id: string;
  orderId: string;
  orderCode: string;
  issueCode: string; // VD: ISS-2026-015
  title: string;
  description: string;
  severity: 'THAP' | 'TRUNG_BINH' | 'NGHIEM_TRONG_DUNG_CHUYEN';
  category: 'KY_THUAT_BAN_VE' | 'THIEU_VAT_TU' | 'LOI_GIA_CONG' | 'THIET_BI_HONG' | 'KHACH_HANG_THAY_DOI';
  relatedFactory?: Factory;
  assignee: string;
  solutionPlan?: string;
  reportedDate: string;
  resolvedDate?: string;
  status: 'MOI_GHI_NHAN' | 'DANG_XU_LY' | 'DA_KHAC_PHUC' | 'DONG';
  delayDaysImpact: number; // Số ngày ảnh hưởng
  createdAt?: string;
  updatedAt?: string;
}

export interface CustomerCommunication {
  id: string;
  orderId: string;
  datetime: string;
  channel: 'EMAIL' | 'HOP_ONLINE' | 'GAP_TRUC_TIEP' | 'DIEN_THOAI' | 'ZALO_WHATSAPP';
  contactPerson: string;
  ourRepresentative: string;
  subject: string;
  summary: string;
  actionItems?: string;
  attachments?: string[];
  createdAt?: string;
  updatedAt?: string;
}

export interface DeliveryBatch {
  id: string;
  orderId: string;
  batchNumber: number;
  plannedDate: string;
  actualDate?: string;
  quantity: number;
  destination: string;
  status: 'KE_HOACH' | 'DANG_DONG_GOI' | 'DA_XUAT_KHO' | 'DA_GIAO_THANH_CONG';
  trackingNumber?: string;
  createdAt?: string;
  updatedAt?: string;
}

export interface AuditLogEntry {
  id: string;
  orderId: string;
  timestamp: string;
  userName: string;
  userRole: string;
  action: string;
  fieldChanged?: string;
  oldValue?: string;
  newValue?: string;
}

export type UserRole =
  | 'KE_HOACH_KHOI'
  | 'KY_THUAT'
  | 'MUA_HANG'
  | 'NHA_MAY_THCK'
  | 'NHA_MAY_TBCD'
  | 'NHA_MAY_NMK'
  | 'LANH_DAO';

export const USER_ROLES: Record<UserRole, { title: string; description: string; badge: string }> = {
  KE_HOACH_KHOI: {
    title: 'Ban Kế hoạch Khối',
    description: 'Toàn quyền điều phối đơn hàng, phân bổ nhà máy, lập tiến độ tổng thể',
    badge: 'bg-blue-600 text-white'
  },
  KY_THUAT: {
    title: 'Bộ phận Kỹ thuật & R&D',
    description: 'Quản lý bản vẽ, BOM, quy trình công nghệ, duyệt hồ sơ kỹ thuật',
    badge: 'bg-indigo-600 text-white'
  },
  MUA_HANG: {
    title: 'Phòng Cung ứng / Mua hàng',
    description: 'Quản lý đề nghị mua vật tư, theo dõi tiến độ hàng về',
    badge: 'bg-emerald-600 text-white'
  },
  NHA_MAY_THCK: {
    title: 'Nhà máy Tổ hợp Cơ khí (THCK)',
    description: 'Theo dõi LSX cơ khí kết cấu, tạo & nhận đơn nội bộ',
    badge: 'bg-amber-600 text-white'
  },
  NHA_MAY_TBCD: {
    title: 'Nhà máy TB Chuyên dụng (TBCD)',
    description: 'Theo dõi LSX thiết bị chuyên dùng, sơ mi rơ moóc, bồn...',
    badge: 'bg-teal-600 text-white'
  },
  NHA_MAY_NMK: {
    title: 'Nhà máy Khuôn (NMK)',
    description: 'Chế tạo khuôn mẫu, đồ gá, gia công chính xác phục vụ khối',
    badge: 'bg-purple-600 text-white'
  },
  LANH_DAO: {
    title: 'Ban Lãnh đạo Khối',
    description: 'Xem báo cáo tổng hợp, KPI, rủi ro và các điểm nghẽn chuỗi sản xuất',
    badge: 'bg-slate-800 text-white'
  },
};

/**
 * Vai trò phân quyền người dùng lưu trong Firestore collection `users`
 */
export type SystemUserRole =
  | 'ADMIN'
  | 'KE_HOACH_KHOI'
  | 'NHA_MAY_THCK'
  | 'NHA_MAY_TBCD'
  | 'NHA_MAY_NMK'
  | 'VIEWER';

export const SYSTEM_USER_ROLES: Record<
  SystemUserRole,
  { label: string; description: string; badgeClass: string; defaultFactory?: Factory }
> = {
  ADMIN: {
    label: 'Quản trị viên (ADMIN)',
    description: 'Toàn quyền hệ thống, quản lý tài khoản và phân quyền người dùng',
    badgeClass: 'bg-rose-100 text-rose-800 border-rose-300',
  },
  KE_HOACH_KHOI: {
    label: 'Ban Kế hoạch Khối',
    description: 'Điều phối đơn hàng (PO), phát hành LSX (MO), đơn nội bộ (IO) và quản lý người dùng',
    badgeClass: 'bg-blue-100 text-blue-800 border-blue-300',
  },
  NHA_MAY_THCK: {
    label: 'Nhà máy THCK',
    description: 'Quản lý sản xuất & đơn nội bộ tại Tổ hợp Cơ khí',
    badgeClass: 'bg-amber-100 text-amber-800 border-amber-300',
    defaultFactory: 'THCK',
  },
  NHA_MAY_TBCD: {
    label: 'Nhà máy TBCD',
    description: 'Quản lý sản xuất & đơn nội bộ tại Nhà máy TB Chuyên dụng',
    badgeClass: 'bg-cyan-100 text-cyan-800 border-cyan-300',
    defaultFactory: 'TBCD',
  },
  NHA_MAY_NMK: {
    label: 'Nhà máy NMK',
    description: 'Quản lý sản xuất & đơn nội bộ tại Nhà máy Khuôn',
    badgeClass: 'bg-purple-100 text-purple-800 border-purple-300',
    defaultFactory: 'NMK',
  },
  VIEWER: {
    label: 'Người xem (Viewer)',
    description: 'Chỉ xem báo cáo, tiến độ đơn hàng và dashboard tổng quan',
    badgeClass: 'bg-slate-100 text-slate-700 border-slate-300',
  },
};

export function getSystemRoleMeta(role?: string) {
  if (role === 'KE_HOACH') {
    return SYSTEM_USER_ROLES.KE_HOACH_KHOI;
  }
  if (role && role in SYSTEM_USER_ROLES) {
    return SYSTEM_USER_ROLES[role as SystemUserRole];
  }
  return SYSTEM_USER_ROLES.VIEWER;
}

export interface UserProfile {
  id: string;
  uid: string;
  email: string;
  displayName: string;
  role: SystemUserRole;
  factory?: Factory;
  isActive: boolean;
  createdAt: string;
  updatedAt?: string;
}

export type MOAdjustmentStatus = 'CHO_DUYET' | 'DA_DUYET' | 'TU_CHOI';

export interface MOAdjustmentChanges {
  quantity?: number;
  startDate?: string;
  targetEndDate?: string;
  productPartName?: string;
  workstation?: string;
  leadEngineer?: string;
  notes?: string;
}

export interface MOAdjustmentRequest {
  id: string;
  moId: string;
  moCode: string;
  poId: string;
  orderCode: string;
  factory: Factory;
  status: MOAdjustmentStatus;
  reason: string;
  beforeSnapshot: MOAdjustmentChanges;
  proposedChanges: MOAdjustmentChanges;
  requestedByUid: string;
  requestedByName: string;
  requestedByRole: string;
  requestedAt: string;
  reviewedByUid?: string;
  reviewedByName?: string;
  reviewedByRole?: string;
  reviewedAt?: string;
  reviewNote?: string;
  createdAt?: string;
  updatedAt?: string;
}

export interface MOMigrationPreviewItem {
  moId: string;
  oldMoCode: string;
  newMoCode: string;
  factory: Factory;
  productLineCode: ProductLineCode;
  yearMonth: string;
  sequenceNumber: number;
  moType: MOType;
  poId: string;
  orderCode: string;
  productPartName: string;
}

export interface SystemMigrationRecord {
  id: string;
  executed: boolean;
  executedAt: string;
  executedByUid: string;
  executedByName: string;
  migratedCount: number;
  mappings: Array<{ moId: string; oldMoCode: string; newMoCode: string }>;
  createdAt?: string;
  updatedAt?: string;
}

export type MaterialFeedbackStatus = 'DU' | 'THIEU' | 'DE_XUAT_THAY_THE' | 'CHO_MUA';

export type MaterialFeedbackConfirmStatus = 'CHO_XAC_NHAN' | 'DA_XAC_NHAN' | 'TU_CHOI';

export interface MaterialSubstituteProposal {
  materialCode: string;
  materialName: string;
  materialGrade?: string;
  thickness?: number | null;
  warehouse?: string;
  availableQty?: number;
  availableWeight?: number;
  reason: string;
  aiConfidence?: number;
  isAISuggested?: boolean;
}

export interface MOMaterialFeedbackItem {
  id: string;
  moId: string;
  moCode: string;
  poId: string;
  orderCode: string;
  materialCode: string;
  materialName: string;
  specification: string;
  materialGrade?: string;
  thickness?: number | null;
  unit: string;
  requiredQty: number;
  status: MaterialFeedbackStatus;
  proposedSubstitute?: MaterialSubstituteProposal;
  confirmationStatus?: MaterialFeedbackConfirmStatus;
  confirmedBy?: string;
  confirmedAt?: string;
  confirmationNote?: string;
  note?: string;
  updatedByName?: string;
  updatedAt?: string;
  createdAt?: string;
}

export interface WarehouseStockItem {
  id: string;
  rowNumber: number;
  materialCode: string; // Cột B
  materialName: string; // Cột C
  materialGrade: string; // Cột D
  thicknessRaw: string; // Cột G
  thicknessNum: number | null;
  closingQty: number; // Cột P
  closingWeight: number; // Cột Q
  warehouse: string; // Cột R
}

export interface WarehouseThresholdConfig {
  id: string;
  defaultMinQty: number;
  perMaterialMinQty: Record<string, number>;
  updatedBy?: string;
  updatedAt?: string;
}

export type BOMAIRecommendationType = 'CO_SAN' | 'DE_XUAT_TUONG_DUONG' | 'CHO_MUA';

export type BOMUserDecisionStatus =
  | 'CHUA_DUYET'
  | 'CHAP_NHAN_CO_SAN'
  | 'CHAP_NHAN_TUONG_DUONG'
  | 'CHUYEN_CHO_MUA';

export interface BOMImportRow {
  rowIndex: number;
  excelRowIndex?: number; // 0-based row index trong sheet gốc để ghi ngược cột PHVT
  materialCode: string;
  materialName: string;
  specification: string;
  materialGrade: string;
  length?: number | null;
  width?: number | null;
  thickness: number | null;
  unit: string;
  requiredQty: number;
  phvtExisting?: string;
  note?: string;
}

export interface BOMAnalyzedItem extends BOMImportRow {
  id: string;
  aiRecommendation: BOMAIRecommendationType;
  aiReason: string;
  directStockQty: number;
  directStockWeight: number;
  directWarehouses: string[];
  directStockMatches: WarehouseStockItem[];
  substituteCandidates: MaterialSubstituteProposal[];
  selectedSubstitute?: MaterialSubstituteProposal;
  userDecision: BOMUserDecisionStatus;
  phvtText?: string; // Nội dung sẽ ghi vào cột PHVT của file Excel gốc
  confirmationStatus: MaterialFeedbackConfirmStatus;
  confirmedBy?: string;
  confirmationNote?: string;
}

// ==================== MÔ HÌNH LSX CHUNG + BOM ====================

export type MOModel = 'LSX_CHUNG';

/** Thông tin lệnh F (lỗi) theo mô hình mới. Mã lệnh F dùng tiền tố NM đầu mối của LSX gốc. */
export interface MODefectInfo {
  originMOId: string; // LSX gốc
  originMOCode?: string;
  bomItemId?: string;
  partCode?: string;
  partName?: string;
  stepSeq?: number; // Bước công đoạn bị lỗi
  stageCode?: string;
  causingFactory: Factory; // Tự lấy từ NM thực hiện công đoạn lỗi
  repairFactory: Factory; // NM sửa
  costBearingFactory: Factory; // NM chịu chi phí
  defectQty: number;
  relatedIOId?: string; // IO gốc (khi lỗi thuộc phần gia công của NM khác)
  reimbursement?: {
    amount?: number;
    status: 'CHUA_BOI_HOAN' | 'DA_BOI_HOAN' | 'KHONG_AP_DUNG';
    note?: string;
  };
}

/**
 * Loại mã công đoạn chuẩn:
 * - SAN_XUAT: công đoạn sản xuất trong 3 NM (tính tiến độ)
 * - KHO_NHAN: kho nhận vật tư đầu vào
 * - KHO_XUAT: kho xuất vật tư đi gia công ngoài NM
 * - KHO_CHUYEN: kho chung của NM (nhận đầu vào ở bước 1, hoặc điểm bàn giao sang NM khác)
 * - GIAO_KHACH: giao hàng cho khách (mốc riêng, không tính %)
 * - BEN_NGOAI: bước do đơn vị ngoài 3 NM thực hiện (tính %, hoàn thành khi nhận hàng về)
 */
export type ProcessStageKind =
  | 'SAN_XUAT'
  | 'KHO_NHAN'
  | 'KHO_XUAT'
  | 'KHO_CHUYEN'
  | 'GIAO_KHACH'
  | 'BEN_NGOAI';

export const PROCESS_STAGE_KIND_META: Record<ProcessStageKind, { label: string; badgeClass: string }> = {
  SAN_XUAT: { label: 'Sản xuất', badgeClass: 'bg-emerald-50 text-emerald-700 border-emerald-200' },
  KHO_NHAN: { label: 'Kho nhận', badgeClass: 'bg-sky-50 text-sky-700 border-sky-200' },
  KHO_XUAT: { label: 'Kho xuất GC', badgeClass: 'bg-indigo-50 text-indigo-700 border-indigo-200' },
  KHO_CHUYEN: { label: 'Kho NM', badgeClass: 'bg-cyan-50 text-cyan-700 border-cyan-200' },
  GIAO_KHACH: { label: 'Giao khách', badgeClass: 'bg-purple-50 text-purple-700 border-purple-200' },
  BEN_NGOAI: { label: 'Bên ngoài', badgeClass: 'bg-orange-50 text-orange-700 border-orange-200' },
};

/** Một mã công đoạn chuẩn trong bảng ánh xạ (tiêu đề BOM → mã chuẩn) */
export interface ProcessStage {
  id: string; // = code
  code: string; // VD: THCK.LASER, NMK.PHAY_CNC, TBCD.KHO_NHAN, NGOAI.MA_KEM
  name: string;
  factory: Factory | null; // null = đơn vị bên ngoài
  externalUnit?: string; // Tên đơn vị bên ngoài (SMRM, KTV, NCC ngoài...)
  workshop?: string; // Xưởng / nhóm công đoạn
  kind: ProcessStageKind;
  aliases: string[]; // Các đường dẫn tiêu đề BOM, VD "THCK > X.GC TẠO PHÔI THÉP TẤM > VM"
  sortOrder: number;
  active: boolean;
  isCustom?: boolean; // Do ADMIN thêm (không có trong bảng mặc định)
  note?: string;
  updatedBy?: string;
  updatedAt?: string;
}

/** Một bước trong tuyến công đoạn của chi tiết */
export interface BOMRouteStep {
  seq: number;
  stageCode: string;
  headerLabel?: string; // Tiêu đề cột gốc trong file BOM
}

export type BOMItemKind = 'SAN_PHAM' | 'CUM' | 'CHI_TIET' | 'VAT_TU';

export interface BOMItemOrigin {
  processedAt?: string[]; // Khối "Nguồn gốc > Gia công"
  customerSupplied?: boolean;
  purchased?: boolean; // Mua ngoài
  rawBlank?: boolean; // Phôi thô
}

/** Một dòng chi tiết/cụm trong BOM */
export interface BOMItem {
  id: string;
  excelRow?: number; // Số hàng trong file Excel
  stt?: number;
  level: number; // 1-10
  parentId: string | null;
  kind: BOMItemKind;
  revision?: string; // Lần sửa đổi của dòng
  issue?: string; // Lần ban hành của dòng
  partCode: string;
  partName: string;
  productCode?: string;
  productName?: string;
  materialCode?: string;
  materialName?: string;
  materialGrade?: string;
  unit: string;
  qtyPerSet: number; // SL/bộ: trên 1 sản phẩm hoàn chỉnh, KHÔNG nhân theo cụm cha
  qtyPerOrder: number; // SL/ĐH = SL/bộ × Lô SX
  weightPerPart?: number; // KL/CT (kg)
  weightPerOrder?: number; // KL/ĐH (kg)
  origin?: BOMItemOrigin;
  route: BOMRouteStep[];
  note?: string;
}

/** Một bản BOM khóa cho đúng 1 LSX (LSX M và L không dùng chung bản ghi) */
export interface BOMVersion {
  id: string;
  moId: string;
  moCode?: string;
  poId: string;
  revision: string; // Lần sửa đổi lớn nhất trong file
  issue: string; // Lần ban hành lớn nhất trong file
  lotSize: number; // Lô SX
  sourceFileName?: string;
  importedAt: string;
  importedBy?: string;
  status: 'HIEU_LUC' | 'THAY_THE';
  leadFactory: Factory | null;
  items: BOMItem[];
  warnings?: string[];
  note?: string; // VD ghi chú lựa chọn cột Hàn/Lắp ráp trong dữ liệu demo
  createdAt?: string;
  updatedAt?: string;
}

/** Tiến độ một bước công đoạn (tách riêng để mỗi NM tự cập nhật phần của mình) */
export interface BOMStepProgress {
  id: string; // `${bomVersionId}__${bomItemId}__${seq}`
  bomVersionId: string;
  moId: string;
  bomItemId: string;
  seq: number;
  stageCode: string;
  factory: Factory | null;
  plannedQty: number;
  completedQty: number;
  updatedBy?: string;
  updatedAt?: string;
}

/** Phiếu cấp vật tư gia công: đầu mối cấp vật tư/BTP cho NM gia công (không tính tiền, không phải IO) */
export interface MaterialSupplySlip {
  id: string;
  slipCode?: string;
  moId: string;
  bomVersionId?: string;
  fromFactory: Factory;
  toFactory: Factory;
  lines: Array<{ bomItemId: string; partCode: string; partName: string; quantity: number; unit: string; stepSeqs: number[] }>;
  status: 'CHO_CAP' | 'DA_CAP';
  issuedAt?: string;
  createdAt?: string;
  updatedAt?: string;
}
