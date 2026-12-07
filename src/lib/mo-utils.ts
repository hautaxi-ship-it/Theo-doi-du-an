import { CustomerOrder, Factory, MOType, ManufacturingOrder, ProductLineCode } from '@/types';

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
