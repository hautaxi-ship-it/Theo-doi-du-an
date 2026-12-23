import { CustomerOrder, Factory, InternalOrder, ManufacturingOrder } from '@/types';
import { calculatePOProgressFromMOs, getMOProgressSnapshot } from '@/lib/mo-utils';

/**
 * Ngưỡng cảnh báo trễ hạn dùng chung cho PO, LSX và IO.
 * Chỉnh tại đây để thay đổi toàn bộ hệ thống.
 */
export const DELAY_RULES = {
  /** Số ngày còn lại đến hạn để bắt đầu xét "nguy cơ trễ" (điều kiện a) */
  RISK_WINDOW_DAYS: 7,
  /** Tiến độ thấp hơn mức này (%) trong cửa sổ RISK_WINDOW_DAYS là "nguy cơ trễ" (điều kiện a) */
  RISK_PROGRESS_THRESHOLD: 80,
  /** Tiến độ thực tế thấp hơn tiến độ kế hoạch quá số điểm % này là "nguy cơ trễ" (điều kiện b) */
  PLAN_GAP_THRESHOLD: 15,
} as const;

export type DelayLevel = 'TRE' | 'NGUY_CO' | 'DUNG_TIEN_DO' | 'HOAN_THANH';

export interface DelayStatus {
  level: DelayLevel;
  /** Số ngày đã quá hạn (> 0 khi level = 'TRE') */
  daysLate: number;
  /** Số ngày còn lại đến hạn (âm nếu đã quá hạn, null nếu không có hạn) */
  daysLeft: number | null;
  deadline?: string;
  /** Tiến độ thực tế (0-100) */
  progress: number;
  /** Tiến độ kế hoạch theo thời gian (0-100), null nếu thiếu ngày bắt đầu */
  plannedProgress: number | null;
  /** Lý do cảnh báo (hiển thị trong tooltip) */
  reasons: string[];
  /** Đã hoàn thành nhưng sau hạn (chỉ có ý nghĩa khi có ngày hoàn thành thực tế) */
  completedLate: boolean;
}

export interface DelayInput {
  deadline?: string;
  startDate?: string;
  isCompleted: boolean;
  progress: number;
  completedDate?: string;
}

const DAY_MS = 24 * 60 * 60 * 1000;

/** Ngày hôm nay theo giờ máy (giờ Việt Nam), định dạng YYYY-MM-DD */
export function getTodayISO(now: Date = new Date()): string {
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  const d = String(now.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

/** Cộng/trừ số ngày vào ngày YYYY-MM-DD (mặc định tính từ hôm nay) */
export function addDaysISO(offsetDays: number, base: string = getTodayISO()): string {
  const serial = toDaySerial(base);
  if (serial === null) return base;
  const dt = new Date((serial + offsetDays) * DAY_MS);
  return `${dt.getUTCFullYear()}-${String(dt.getUTCMonth() + 1).padStart(2, '0')}-${String(
    dt.getUTCDate()
  ).padStart(2, '0')}`;
}

/** Đổi chuỗi ngày (YYYY-MM-DD hoặc ISO) thành số thứ tự ngày, không phụ thuộc múi giờ */
function toDaySerial(dateStr?: string): number | null {
  if (!dateStr) return null;
  const match = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(dateStr).trim());
  if (!match) return null;
  const [, y, m, d] = match;
  const utc = Date.UTC(Number(y), Number(m) - 1, Number(d));
  if (Number.isNaN(utc)) return null;
  return Math.round(utc / DAY_MS);
}

/** Số ngày từ `from` đến `to` (to - from), null nếu thiếu ngày */
export function diffDays(from?: string, to?: string): number | null {
  const a = toDaySerial(from);
  const b = toDaySerial(to);
  if (a === null || b === null) return null;
  return b - a;
}

function clampPercent(val: unknown): number {
  const num = Number(val);
  if (Number.isNaN(num)) return 0;
  return Math.min(100, Math.max(0, Math.round(num * 10) / 10));
}

/**
 * Tiến độ kế hoạch = (số ngày đã qua / tổng số ngày từ ngày bắt đầu đến hạn) × 100
 */
export function calculatePlannedProgress(
  startDate: string | undefined,
  deadline: string | undefined,
  today: string = getTodayISO()
): number | null {
  const total = diffDays(startDate, deadline);
  const elapsed = diffDays(startDate, today);
  if (total === null || elapsed === null || total <= 0) return null;
  const ratio = Math.min(1, Math.max(0, elapsed / total));
  return Math.round(ratio * 1000) / 10;
}

/**
 * Hàm lõi tính trạng thái trễ hạn.
 * - Trễ: hạn < hôm nay và chưa hoàn thành.
 * - Nguy cơ trễ: (a) còn ≤ RISK_WINDOW_DAYS ngày và tiến độ < RISK_PROGRESS_THRESHOLD, HOẶC
 *                (b) tiến độ kế hoạch − tiến độ thực tế > PLAN_GAP_THRESHOLD.
 */
export function getDelayStatus(input: DelayInput, today: string = getTodayISO()): DelayStatus {
  const progress = clampPercent(input.progress);
  const deadline = input.deadline || undefined;
  const daysLeft = diffDays(today, deadline);

  if (input.isCompleted) {
    const lateBy = diffDays(deadline, input.completedDate);
    return {
      level: 'HOAN_THANH',
      daysLate: 0,
      daysLeft,
      deadline,
      progress,
      plannedProgress: null,
      reasons: [],
      completedLate: lateBy !== null && lateBy > 0,
    };
  }

  const plannedProgress = calculatePlannedProgress(input.startDate, deadline, today);

  if (daysLeft !== null && daysLeft < 0) {
    return {
      level: 'TRE',
      daysLate: -daysLeft,
      daysLeft,
      deadline,
      progress,
      plannedProgress,
      reasons: [`Quá hạn ${-daysLeft} ngày, tiến độ mới đạt ${progress}%`],
      completedLate: false,
    };
  }

  const reasons: string[] = [];
  if (
    daysLeft !== null &&
    daysLeft <= DELAY_RULES.RISK_WINDOW_DAYS &&
    progress < DELAY_RULES.RISK_PROGRESS_THRESHOLD
  ) {
    reasons.push(
      `Còn ${daysLeft} ngày đến hạn, tiến độ ${progress}% < ${DELAY_RULES.RISK_PROGRESS_THRESHOLD}%`
    );
  }
  if (plannedProgress !== null && plannedProgress - progress > DELAY_RULES.PLAN_GAP_THRESHOLD) {
    const gap = Math.round((plannedProgress - progress) * 10) / 10;
    reasons.push(`Chậm ${gap} điểm % so với kế hoạch (KH ${plannedProgress}%, thực tế ${progress}%)`);
  }

  return {
    level: reasons.length > 0 ? 'NGUY_CO' : 'DUNG_TIEN_DO',
    daysLate: 0,
    daysLeft,
    deadline,
    progress,
    plannedProgress,
    reasons,
    completedLate: false,
  };
}

// ==================== PO / LSX / IO ====================

export function isPOCompleted(po: CustomerOrder): boolean {
  return po.status === 'HOAN_THANH';
}

/** Tiến độ PO: tính từ LSX loại L nếu có, ngược lại dùng progressPercent (giống bảng PO) */
export function getPOProgress(po: CustomerOrder, allMOs: ManufacturingOrder[]): number {
  const computed = calculatePOProgressFromMOs(po.id, allMOs);
  return computed !== null ? computed : Number(po.progressPercent) || 0;
}

export function getPODelayStatus(
  po: CustomerOrder,
  allMOs: ManufacturingOrder[],
  today: string = getTodayISO()
): DelayStatus {
  const completed = isPOCompleted(po);
  return getDelayStatus(
    {
      deadline: po.deliveryDeadline,
      startDate: po.poDate,
      isCompleted: completed,
      progress: completed ? 100 : getPOProgress(po, allMOs),
      completedDate: po.actualDeliveryDate,
    },
    today
  );
}

export function isMOCompleted(mo: ManufacturingOrder): boolean {
  return mo.status === 'HOAN_THANH' || getMOProgressSnapshot(mo).phaseStatus === 'HOAN_THANH';
}

export function getMODelayStatus(mo: ManufacturingOrder, today: string = getTodayISO()): DelayStatus {
  const completed = isMOCompleted(mo);
  return getDelayStatus(
    {
      deadline: mo.targetEndDate,
      startDate: mo.startDate,
      isCompleted: completed,
      progress: completed ? 100 : getMOProgressSnapshot(mo).overallProgress,
      completedDate: mo.actualEndDate,
    },
    today
  );
}

export function isIOCompleted(io: InternalOrder): boolean {
  // Nghiệm thu không đạt = phải làm lại phần lỗi → chưa xong, kể cả khi đã có ngày giao
  if (io.status === 'NGHIEM_THU_KHONG_DAT') return false;
  return io.status === 'DA_GIAO_SANG_NM' || io.status === 'NGHIEM_THU_DAT' || !!io.actualDate;
}

export function getIODelayStatus(io: InternalOrder, today: string = getTodayISO()): DelayStatus {
  const completed = isIOCompleted(io);
  return getDelayStatus(
    {
      deadline: io.requiredDate,
      startDate: io.requestDate,
      isCompleted: completed,
      progress: completed ? 100 : Number(io.progressPercent) || 0,
      completedDate: io.actualDate,
    },
    today
  );
}

/**
 * Số ngày nhà máy thực hiện cam kết giao muộn hơn hạn cần (committedDate − requiredDate).
 * Trả về 0 nếu cam kết đúng/sớm hơn hạn, thiếu ngày, hoặc IO đã hoàn thành.
 */
export function getIOCommitmentLateDays(io: InternalOrder): number {
  if (isIOCompleted(io)) return 0;
  const days = diffDays(io.requiredDate, io.committedDate);
  return days !== null && days > 0 ? days : 0;
}

// ==================== SẮP XẾP & TỔNG HỢP ====================

const LEVEL_RANK: Record<DelayLevel, number> = {
  TRE: 0,
  NGUY_CO: 1,
  DUNG_TIEN_DO: 2,
  HOAN_THANH: 3,
};

/**
 * Thứ tự: Trễ (nhiều ngày nhất trước) → Nguy cơ trễ (ít ngày còn lại trước)
 * → Đúng tiến độ (hạn gần trước) → Hoàn thành.
 */
export function compareByDelay(a: DelayStatus, b: DelayStatus): number {
  const rankDiff = LEVEL_RANK[a.level] - LEVEL_RANK[b.level];
  if (rankDiff !== 0) return rankDiff;
  if (a.level === 'TRE') return b.daysLate - a.daysLate;
  const aLeft = a.daysLeft ?? Number.POSITIVE_INFINITY;
  const bLeft = b.daysLeft ?? Number.POSITIVE_INFINITY;
  if (a.level === 'HOAN_THANH') return bLeft - aLeft;
  return aLeft - bLeft;
}

export interface OnTimeRateResult {
  /** Tỷ lệ % (1 chữ số thập phân), null nếu chưa có PO hoàn thành nào có ngày giao thực tế */
  rate: number | null;
  onTimeCount: number;
  measuredCount: number;
  /** Số PO đã hoàn thành nhưng chưa có ngày giao thực tế (không tính vào mẫu số) */
  missingDateCount: number;
}

/** Tỷ lệ PO hoàn thành đúng hạn = PO hoàn thành có ngày giao thực tế ≤ hạn / PO hoàn thành có ngày giao thực tế */
export function calculateOnTimeRate(orders: CustomerOrder[]): OnTimeRateResult {
  let onTimeCount = 0;
  let measuredCount = 0;
  let missingDateCount = 0;

  orders.filter(isPOCompleted).forEach((po) => {
    const lateBy = diffDays(po.deliveryDeadline, po.actualDeliveryDate);
    if (lateBy === null) {
      missingDateCount += 1;
      return;
    }
    measuredCount += 1;
    if (lateBy <= 0) onTimeCount += 1;
  });

  return {
    rate: measuredCount > 0 ? Math.round((onTimeCount / measuredCount) * 1000) / 10 : null,
    onTimeCount,
    measuredCount,
    missingDateCount,
  };
}

export interface FactoryDelaySummary {
  /** LSX của nhà máy chưa hoàn thành */
  runningMOs: number;
  /** IO nhà máy đang thực hiện (targetFactory) chưa hoàn thành */
  activeIOs: number;
  /** LSX + IO (nhà máy thực hiện) đang trễ */
  lateCount: number;
  /** LSX + IO (nhà máy thực hiện) có nguy cơ trễ */
  riskCount: number;
}

export function summarizeFactoryDelays(
  manufacturingOrders: ManufacturingOrder[],
  internalOrders: InternalOrder[],
  today: string = getTodayISO()
): Record<Factory, FactoryDelaySummary> {
  const result: Record<Factory, FactoryDelaySummary> = {
    THCK: { runningMOs: 0, activeIOs: 0, lateCount: 0, riskCount: 0 },
    TBCD: { runningMOs: 0, activeIOs: 0, lateCount: 0, riskCount: 0 },
    NMK: { runningMOs: 0, activeIOs: 0, lateCount: 0, riskCount: 0 },
  };

  const tally = (bucket: FactoryDelaySummary, status: DelayStatus) => {
    if (status.level === 'TRE') bucket.lateCount += 1;
    if (status.level === 'NGUY_CO') bucket.riskCount += 1;
  };

  manufacturingOrders.forEach((mo) => {
    const bucket = result[mo.factory];
    if (!bucket) return;
    const status = getMODelayStatus(mo, today);
    if (status.level === 'HOAN_THANH') return;
    bucket.runningMOs += 1;
    tally(bucket, status);
  });

  internalOrders.forEach((io) => {
    const bucket = result[io.targetFactory];
    if (!bucket) return;
    const status = getIODelayStatus(io, today);
    if (status.level === 'HOAN_THANH') return;
    bucket.activeIOs += 1;
    tally(bucket, status);
  });

  return result;
}
