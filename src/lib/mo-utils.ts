import {
  CustomerOrder,
  Factory,
  MOMigrationPreviewItem,
  MOType,
  ManufacturingOrder,
  PRODUCT_LINE_OPTIONS,
  ProductLineCode,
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

  const total = batchMOs.reduce((sum, mo) => sum + (Number(mo.progressPercent) || 0), 0);
  return Math.min(100, Math.max(0, Math.round(total / batchMOs.length)));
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
