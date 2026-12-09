import {
  CustomerOrder,
  Factory,
  InternalOrder,
  MODetailPhaseStatus,
  MOExecutionProgress,
  MOMigrationPreviewItem,
  MOPreparationProgress,
  MOType,
  ManufacturingOrder,
  PRODUCT_LINE_OPTIONS,
  ProductLineCode,
  UserProfile,
} from '@/types';

export const STANDARD_MO_CODE_REGEX =
  /^(THCK|TBCD|NMK)-(THUG|CHAS|SMRM|DBUS|TBCN|TBNN|CKXD|LKPT|KDNG|TTRD|DHRO|MOLD)-\d{6}-\d{4}-(M|L|F)$/;

/**
 * Kiểm tra mã LSX đã tuân thủ định dạng chuẩn mới hay chưa:
 * [NHÀ_MÁY]-[MÃ_DÒNG_SP]-[YYYYMM]-[STT 4 số]-[LOẠI]
 */
export function isStandardMOCode(moCode?: string): boolean {
  if (!moCode) return false;
  return STANDARD_MO_CODE_REGEX.test(moCode.trim());
}

/**
 * Lấy chuỗi YYYYMM từ ngày (YYYY-MM-DD) hoặc tháng hiện tại
 */
export function getYearMonthFromDate(dateStr?: string): string {
  if (dateStr && /^\d{4}-\d{2}/.test(dateStr)) {
    return dateStr.slice(0, 7).replace('-', '');
  }
  const now = new Date();
  const year = now.getFullYear();
  const month = String(now.getMonth() + 1).padStart(2, '0');
  return `${year}${month}`;
}

/**
 * Trích xuất số thứ tự (4 chữ số) từ mã LSX chuẩn hoặc trường sequenceNumber
 * Định dạng chuẩn: [NHÀ_MÁY]-[MÃ_DÒNG_SP]-[YYYYMM]-[STT 4 số]-[LOẠI]
 */
function extractSequenceFromMO(mo: ManufacturingOrder, prefix: string): number {
  if (typeof mo.sequenceNumber === 'number' && !Number.isNaN(mo.sequenceNumber)) {
    return mo.sequenceNumber;
  }
  if (mo.moCode && mo.moCode.startsWith(prefix)) {
    const parts = mo.moCode.split('-');
    // parts: [FACTORY, LINE, YYYYMM, STT, TYPE]
    if (parts.length >= 4) {
      const parsed = parseInt(parts[3], 10);
      if (!Number.isNaN(parsed)) return parsed;
    }
  }
  return 0;
}

/**
 * Tự động sinh mã Lệnh sản xuất (LSX) theo đúng quy tắc:
 * [NHÀ_MÁY]-[MÃ_DÒNG_SP]-[YYYYMM]-[STT 4 số]-[LOẠI]
 * Ví dụ: TBCD-CHAS-202612-0001-L
 *
 * Số thứ tự luôn 4 chữ số (0001, 0002...), tự tăng theo (Nhà máy + Dòng sản phẩm + Tháng YYYYMM).
 */
export function generateNextMOCode(params: {
  factory: Factory;
  productLineCode: ProductLineCode;
  moType: MOType;
  startDate?: string;
  existingMOs: ManufacturingOrder[];
}): {
  moCode: string;
  yearMonth: string;
  sequenceNumber: number;
} {
  const { factory, productLineCode, moType, startDate, existingMOs } = params;
  const yearMonth = getYearMonthFromDate(startDate);
  const prefix = `${factory}-${productLineCode}-${yearMonth}-`;

  let maxSeq = 0;
  for (const mo of existingMOs) {
    const moYearMonth = mo.yearMonth || (mo.moCode?.startsWith(prefix) ? yearMonth : getYearMonthFromDate(mo.startDate));
    const matchesBucket =
      (mo.factory === factory && mo.productLineCode === productLineCode && moYearMonth === yearMonth) ||
      Boolean(mo.moCode && mo.moCode.startsWith(prefix));

    if (matchesBucket) {
      const seq = extractSequenceFromMO(mo, prefix);
      if (seq > maxSeq) {
        maxSeq = seq;
      }
    }
  }

  const nextSeq = maxSeq + 1;
  const seqPadded = String(nextSeq).padStart(4, '0');
  return {
    moCode: `${prefix}${seqPadded}-${moType}`,
    yearMonth,
    sequenceNumber: nextSeq,
  };
}

/**
 * Tính % tiến độ của Đơn hàng khách (PO) CHỈ TỪ các LSX loại L (Hàng loạt).
 * Các LSX loại M (Mẫu) và loại F (Lỗi) KHÔNG được tính vào tiến độ PO.
 * Trả về `null` nếu PO chưa có LSX loại L nào.
 */
export function calculatePOProgressFromMOs(
  poId: string,
  allMOs: ManufacturingOrder[]
): number | null {
  if (!poId) return null;

  const batchMOs = allMOs.filter(
    (mo) => (mo.poId === poId || mo.orderId === poId) && mo.moType === 'L'
  );

  if (batchMOs.length === 0) {
    return null;
  }

  const total = batchMOs.reduce(
    (sum, mo) => sum + (Number(mo.overallProgress ?? mo.progressPercent) || 0),
    0
  );
  return Math.min(100, Math.max(0, Math.round(total / batchMOs.length)));
}

/**
 * Chuẩn hóa giá trị phần trăm (0 - 100), mặc định 0 nếu chưa có dữ liệu
 */
export function clampProgressValue(val: unknown): number {
  const num = Number(val);
  if (Number.isNaN(num)) return 0;
  return Math.min(100, Math.max(0, Math.round(num)));
}

/**
 * Công thức tiến độ tổng hợp LSX:
 * overallProgress = (technicalDocsProgress * 0.15) + (materialFeedbackProgress * 0.25) + (productionProgress * 0.60)
 */
export function calculateOverallMOProgress(
  prep: MOPreparationProgress,
  exec: MOExecutionProgress
): number {
  const raw =
    prep.technicalDocsProgress * 0.15 +
    prep.materialFeedbackProgress * 0.25 +
    exec.productionProgress * 0.6;
  return Math.min(100, Math.max(0, Math.round(raw * 10) / 10));
}

export interface MOProgressSnapshot {
  preparationProgress: MOPreparationProgress;
  preparationPercent: number;
  isPreparationComplete: boolean;
  executionProgress: MOExecutionProgress;
  executionPercent: number;
  overallProgress: number;
  phaseStatus: MODetailPhaseStatus;
}

/**
 * Đọc và chuẩn hóa đầy đủ các mốc tiến độ của LSX (tương thích dữ liệu cũ: mặc định = 0)
 */
export function getMOProgressSnapshot(mo?: Partial<ManufacturingOrder>): MOProgressSnapshot {
  const preparationProgress: MOPreparationProgress = {
    technicalDocsProgress: clampProgressValue(mo?.preparationProgress?.technicalDocsProgress),
    materialFeedbackProgress: clampProgressValue(mo?.preparationProgress?.materialFeedbackProgress),
  };

  const executionProgress: MOExecutionProgress = {
    materialArrivalProgress: clampProgressValue(mo?.executionProgress?.materialArrivalProgress),
    productionStartProgress: clampProgressValue(mo?.executionProgress?.productionStartProgress),
    productionProgress: clampProgressValue(mo?.executionProgress?.productionProgress),
  };

  const preparationPercent = Math.round(
    (preparationProgress.technicalDocsProgress + preparationProgress.materialFeedbackProgress) / 2
  );
  const isPreparationComplete =
    preparationProgress.technicalDocsProgress >= 100 &&
    preparationProgress.materialFeedbackProgress >= 100;

  const executionPercent = Math.round(
    (executionProgress.materialArrivalProgress +
      executionProgress.productionStartProgress +
      executionProgress.productionProgress) /
      3
  );

  const overallProgress = calculateOverallMOProgress(preparationProgress, executionProgress);

  let phaseStatus: MODetailPhaseStatus = 'DANG_CHUAN_BI';
  if (isPreparationComplete && executionProgress.productionProgress >= 100) {
    phaseStatus = 'HOAN_THANH';
  } else if (!isPreparationComplete) {
    phaseStatus = 'DANG_CHUAN_BI';
  } else if (
    executionProgress.productionStartProgress > 0 ||
    executionProgress.productionProgress > 0 ||
    mo?.status === 'DANG_GIAO_CONG' ||
    mo?.status === 'KIEM_TRA_KCS'
  ) {
    phaseStatus = 'DANG_SAN_XUAT';
  } else {
    phaseStatus = 'DU_DIEU_KIEN_SAN_XUAT';
  }

  return {
    preparationProgress,
    preparationPercent,
    isPreparationComplete,
    executionProgress,
    executionPercent,
    overallProgress,
    phaseStatus,
  };
}

export interface MOProgressPermissions {
  canEditTechDocs: boolean;
  canEditMaterialFeedback: boolean;
  canEditExecution: boolean;
  isReceivingIOFactory: boolean;
  receivingIOs: InternalOrder[];
  linkedIOs: InternalOrder[];
  roleDeniedReason: string | null;
  executionBlockedReason: string | null;
}

/**
 * Kiểm tra quyền cập nhật từng mốc tiến độ trên LSX theo vai trò & quy tắc liên kết IO
 */
export function getMOProgressPermissions(
  mo: ManufacturingOrder,
  internalOrders: InternalOrder[],
  userProfile: UserProfile | null
): MOProgressPermissions {
  const snapshot = getMOProgressSnapshot(mo);
  const linkedIOs = internalOrders.filter(
    (io) => io.manufacturingOrderId === mo.id || (mo.moCode && io.moCode === mo.moCode)
  );

  const role = userProfile?.role;
  const userFactory: Factory | undefined =
    userProfile?.factory ||
    (role === 'NHA_MAY_THCK'
      ? 'THCK'
      : role === 'NHA_MAY_TBCD'
      ? 'TBCD'
      : role === 'NHA_MAY_NMK'
      ? 'NMK'
      : undefined);

  const receivingIOs = userFactory
    ? linkedIOs.filter((io) => io.targetFactory === userFactory && mo.factory !== userFactory)
    : [];
  const isReceivingIOFactory = receivingIOs.length > 0;

  let roleDeniedReason: string | null = null;
  let canEditPrep = false;
  let canEditExecByRole = false;

  if (!userProfile) {
    // Chế độ demo offline
    canEditPrep = true;
    canEditExecByRole = true;
  } else if (role === 'VIEWER') {
    roleDeniedReason = 'Tài khoản Viewer chỉ có quyền xem, không được cập nhật tiến độ LSX.';
  } else if (role === 'ADMIN' || role === 'KE_HOACH_KHOI' || (role as string) === 'KE_HOACH') {
    canEditPrep = true;
    canEditExecByRole = true;
  } else if (isReceivingIOFactory) {
    roleDeniedReason = `LSX này có Đơn nội bộ (${receivingIOs
      .map((i) => i.ioCode)
      .join(', ')}). Tiến độ của nhà máy nhận (${userFactory}) phải cập nhật trực tiếp trên IO, không cập nhật trên LSX.`;
  } else if (userFactory && mo.factory === userFactory) {
    canEditPrep = true;
    canEditExecByRole = true;
  } else {
    roleDeniedReason = `Chỉ nhà máy phụ trách (${mo.factory}), ADMIN hoặc Kế hoạch Khối mới được cập nhật LSX này.`;
  }

  let executionBlockedReason: string | null = roleDeniedReason;
  if (!executionBlockedReason && !snapshot.isPreparationComplete) {
    executionBlockedReason =
      'Chỉ cho phép cập nhật Tiến độ thực hiện khi Tiến độ chuẩn bị (Hồ sơ sản xuất & Phản hồi vật tư) đạt 100%.';
  }

  return {
    canEditTechDocs: canEditPrep,
    canEditMaterialFeedback: canEditPrep,
    canEditExecution: canEditExecByRole && snapshot.isPreparationComplete,
    isReceivingIOFactory,
    receivingIOs,
    linkedIOs,
    roleDeniedReason,
    executionBlockedReason,
  };
}

export interface ProgressWarningMeta {
  level: 'danger' | 'warning' | 'success';
  label: string;
  badgeClass: string;
  barClass: string;
  textClass: string;
  hexBg: string;
  hexProgress: string;
}

/**
 * Màu cảnh báo tiến độ LSX:
 * - Đỏ: < 50%
 * - Vàng: 50% - 80%
 * - Xanh: > 80%
 */
export function getProgressWarningMeta(percent: number): ProgressWarningMeta {
  const val = Number(percent) || 0;
  if (val < 50) {
    return {
      level: 'danger',
      label: 'Cảnh báo chậm (<50%)',
      badgeClass: 'bg-rose-100 text-rose-800 border-rose-300',
      barClass: 'bg-rose-500',
      textClass: 'text-rose-700',
      hexBg: '#fecdd3',
      hexProgress: '#e11d48',
    };
  }
  if (val <= 80) {
    return {
      level: 'warning',
      label: 'Đang theo dõi (50-80%)',
      badgeClass: 'bg-amber-100 text-amber-800 border-amber-300',
      barClass: 'bg-amber-500',
      textClass: 'text-amber-700',
      hexBg: '#fde68a',
      hexProgress: '#d97706',
    };
  }
  return {
    level: 'success',
    label: 'Tốt (>80%)',
    badgeClass: 'bg-emerald-100 text-emerald-800 border-emerald-300',
    barClass: 'bg-emerald-500',
    textClass: 'text-emerald-700',
    hexBg: '#a7f3d0',
    hexProgress: '#059669',
  };
}

/**
 * Chỉ hiển thị trên Dashboard Tiến độ các LSX:
 * - Chưa hoàn thành, HOẶC
 * - Hoàn thành trong vòng 30 ngày gần nhất
 */
export function isMOVisibleInProgressDashboard(
  mo: ManufacturingOrder,
  referenceNow: Date = new Date()
): boolean {
  const snapshot = getMOProgressSnapshot(mo);
  const isCompleted = mo.status === 'HOAN_THANH' || snapshot.phaseStatus === 'HOAN_THANH';
  if (!isCompleted) return true;

  const refDateStr = mo.actualEndDate || mo.updatedAt || mo.targetEndDate || mo.createdAt;
  if (!refDateStr) return true;

  const refTime = new Date(refDateStr).getTime();
  if (Number.isNaN(refTime)) return true;

  const diffDays = (referenceNow.getTime() - refTime) / (1000 * 60 * 60 * 24);
  return diffDays <= 30;
}

/**
 * Gợi ý mã dòng sản phẩm mặc định dựa trên thông tin PO cha
 */
export function inferProductLineFromOrder(order?: CustomerOrder): ProductLineCode {
  if (!order) return 'CHAS';
  const text = `${order.projectName} ${order.notes || ''}`.toLowerCase();
  if (text.includes('khuôn') || order.primaryFactory === 'NMK') return 'MOLD';
  if (text.includes('rơ moóc') || text.includes('romooc') || text.includes('moóc')) return 'SMRM';
  if (text.includes('bus')) return 'DBUS';
  if (text.includes('thùng')) return 'THUG';
  if (text.includes('chassis') || text.includes('khung gầm')) return 'CHAS';
  if (text.includes('bồn') || text.includes('phễu') || text.includes('cuốn ép rác')) return 'TBCN';
  if (text.includes('cột') || text.includes('kết cấu') || text.includes('gầu xúc')) return 'CKXD';
  return 'TBCN';
}

const VALID_PRODUCT_LINES = new Set<string>(PRODUCT_LINE_OPTIONS.map((o) => o.code));

/**
 * Xác định mã dòng sản phẩm phù hợp nhất cho một LSX cũ dựa trên dữ liệu hiện có
 */
export function inferProductLineFromMO(
  mo: Partial<ManufacturingOrder>,
  order?: CustomerOrder
): ProductLineCode {
  const existingCode = mo.productLineCode || mo.productLine;
  if (existingCode && VALID_PRODUCT_LINES.has(existingCode)) {
    return existingCode as ProductLineCode;
  }

  const text = `${mo.productPartName || ''} ${mo.workstation || ''} ${mo.notes || ''} ${order?.projectName || ''} ${order?.notes || ''}`.toLowerCase();
  if (text.includes('khuôn') || text.includes('đồ gá') || mo.factory === 'NMK') return 'MOLD';
  if (text.includes('rơ moóc') || text.includes('romooc') || text.includes('moóc') || text.includes('smrm')) return 'SMRM';
  if (text.includes('bus')) return 'DBUS';
  if (text.includes('thùng')) return 'THUG';
  if (text.includes('chassis') || text.includes('khung gầm') || text.includes('sát xi')) return 'CHAS';
  if (text.includes('nông nghiệp')) return 'TBNN';
  if (text.includes('linh kiện') || text.includes('phụ tùng')) return 'LKPT';
  if (text.includes('xây dựng') || text.includes('kết cấu') || text.includes('dầm') || text.includes('gầu xúc')) return 'CKXD';
  if (text.includes('bồn') || text.includes('ép rác') || text.includes('công nghiệp')) return 'TBCN';
  if (text.includes('ttrd')) return 'TTRD';
  if (text.includes('đơn hàng rời')) return 'DHRO';
  if (text.includes('kinh doanh ngoài')) return 'KDNG';
  return order ? inferProductLineFromOrder(order) : 'CHAS';
}

/**
 * Tạo kế hoạch chuyển đổi toàn bộ các LSX có mã cũ sang chuẩn mới:
 * [NHÀ_MÁY]-[MÃ_DÒNG_SP]-[YYYYMM]-[STT 4 số]-[LOẠI]
 * Đảm bảo STT không trùng với các LSX đã chuẩn hóa sẵn.
 */
export function buildLegacyMOMigrationPlan(
  mos: ManufacturingOrder[],
  orders: CustomerOrder[],
  overrides: Record<string, { productLineCode?: ProductLineCode; moType?: MOType }> = {}
): MOMigrationPreviewItem[] {
  const bucketMaxSeq: Record<string, number> = {};

  // Bước 1: Ghi nhận STT lớn nhất của các LSX đã đúng định dạng mới
  for (const mo of mos) {
    if (isStandardMOCode(mo.moCode)) {
      const parts = mo.moCode.trim().split('-');
      const key = `${parts[0]}-${parts[1]}-${parts[2]}`;
      const seq = parseInt(parts[3], 10) || 0;
      if (seq > (bucketMaxSeq[key] || 0)) {
        bucketMaxSeq[key] = seq;
      }
    }
  }

  // Bước 2: Lọc ra các LSX cần chuyển đổi và sắp xếp ổn định theo ngày tạo / mã cũ
  const legacyMOs = mos
    .filter((mo) => !isStandardMOCode(mo.moCode))
    .slice()
    .sort((a, b) => {
      const timeA = a.createdAt || a.startDate || '';
      const timeB = b.createdAt || b.startDate || '';
      if (timeA !== timeB) return timeA.localeCompare(timeB);
      return (a.moCode || a.id).localeCompare(b.moCode || b.id);
    });

  const plan: MOMigrationPreviewItem[] = [];

  for (const mo of legacyMOs) {
    const poId = mo.poId || mo.orderId || '';
    const parentOrder = orders.find((o) => o.id === poId);

    let factory: Factory = mo.factory;
    if (factory !== 'THCK' && factory !== 'TBCD' && factory !== 'NMK') {
      const upperCode = (mo.moCode || '').toUpperCase();
      if (upperCode.includes('THCK')) factory = 'THCK';
      else if (upperCode.includes('NMK')) factory = 'NMK';
      else factory = 'TBCD';
    }

    const override = overrides[mo.id];
    const productLineCode: ProductLineCode =
      override?.productLineCode && VALID_PRODUCT_LINES.has(override.productLineCode)
        ? override.productLineCode
        : inferProductLineFromMO(mo, parentOrder);

    const yearMonth =
      mo.yearMonth && /^\d{6}$/.test(mo.yearMonth)
        ? mo.yearMonth
        : getYearMonthFromDate(mo.startDate || mo.createdAt);

    const rawType = override?.moType || mo.moType || mo.type || 'L';
    const moType: MOType = rawType === 'M' || rawType === 'F' ? rawType : 'L';

    const bucketKey = `${factory}-${productLineCode}-${yearMonth}`;
    const nextSeq = (bucketMaxSeq[bucketKey] || 0) + 1;
    bucketMaxSeq[bucketKey] = nextSeq;

    const seqPadded = String(nextSeq).padStart(4, '0');
    const newMoCode = `${factory}-${productLineCode}-${yearMonth}-${seqPadded}-${moType}`;

    plan.push({
      moId: mo.id,
      oldMoCode: mo.moCode || '(Trống)',
      newMoCode,
      factory,
      productLineCode,
      yearMonth,
      sequenceNumber: nextSeq,
      moType,
      poId,
      orderCode: mo.orderCode || parentOrder?.orderCode || '',
      productPartName: mo.productPartName || '',
    });
  }

  return plan;
}
