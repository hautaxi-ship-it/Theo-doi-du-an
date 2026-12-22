/**
 * Logic dùng chung cho mô hình LSX CHUNG + BOM (chạy giống nhau ở chế độ dữ liệu mẫu và Firestore).
 *
 * Các quy tắc nghiệp vụ được gom ở BOM_RULES để dễ chỉnh:
 * - Nhà máy đầu mối = NM thực hiện bước cuối (trong 3 NM) của dòng Level 1.
 * - Kho ở bước 1 = nhận vật tư/tồn kho, không sinh IO.
 * - Đoạn tuyến do NM KHÁC đầu mối làm (có bước sản xuất) → 1 dòng IO; đầu mối là bên đặt.
 * - Đầu mối chuyển vật tư/BTP sang NM khác → phiếu cấp vật tư gia công (không tính tiền, không phải IO).
 * - Chuyển NM ngầm (bước cuối chi tiết con khác NM bước đầu cụm cha) vẫn tính là chuyển NM, kèm cảnh báo.
 * - Tiến độ: chỉ tính bước SAN_XUAT và BEN_NGOAI; trọng số chi tiết = KL/ĐH (nếu 0 thì SL/ĐH);
 *   các bước trong một chi tiết chia đều; Giao hàng là mốc riêng.
 */
import type {
  BOMItem,
  BOMRouteStep,
  BOMStepProgress,
  BOMVersion,
  Factory,
  ManufacturingOrder,
  ProcessStage,
  ProcessStageKind,
} from '@/types';

export const BOM_RULES = {
  /** Các loại bước được tính vào % tiến độ LSX */
  PROGRESS_KINDS: ['SAN_XUAT', 'BEN_NGOAI'] as ProcessStageKind[],
  /** Loại bước là mốc giao khách (không tính %, theo dõi riêng) */
  DELIVERY_KIND: 'GIAO_KHACH' as ProcessStageKind,
  /** Các loại bước là Kho (điểm bàn giao, không phải công đoạn sản xuất) */
  WAREHOUSE_KINDS: ['KHO_NHAN', 'KHO_XUAT', 'KHO_CHUYEN'] as ProcessStageKind[],
  /** Trọng số chi tiết: dùng KL/ĐH, nếu bằng 0 thì dùng SL/ĐH, nếu vẫn 0 thì dùng 1 */
  WEIGHT_FALLBACK: 1,
  /** Bước bên ngoài hoàn thành khi nhận hàng về: SL hoàn thành của bước = SL đã nhận về */
  EXTERNAL_DONE_ON_RECEIVE: true,
} as const;

export const THREE_FACTORIES: Factory[] = ['THCK', 'NMK', 'TBCD'];

export function isSharedMO(mo?: Pick<ManufacturingOrder, 'moModel'> | null): boolean {
  return mo?.moModel === 'LSX_CHUNG';
}

export function isWarehouseKind(kind?: ProcessStageKind): boolean {
  return !!kind && BOM_RULES.WAREHOUSE_KINDS.includes(kind);
}

export function isProgressKind(kind?: ProcessStageKind): boolean {
  return !!kind && BOM_RULES.PROGRESS_KINDS.includes(kind);
}

// ==================== Ô CÔNG ĐOẠN ====================

export interface ParsedStepCell {
  seqs: number[];
  error?: string;
}

/**
 * Đọc ô công đoạn: số thứ tự bước, có thể ghi nhiều lần "2,4" / "2;4" / "2 4".
 * `formattedText` (chữ hiển thị trong Excel) dùng khi Excel máy tiếng Việt hiểu "2,4" là số thập phân 2.4.
 */
export function parseStepCell(raw: unknown, formattedText?: string): ParsedStepCell {
  if (raw === null || raw === undefined) return { seqs: [] };
  if (typeof raw === 'number') {
    if (Number.isInteger(raw) && raw > 0) return { seqs: [raw] };
    if (formattedText && /[,;]/.test(formattedText)) return parseStepCell(formattedText);
    return { seqs: [], error: `"${raw}" không phải số thứ tự bước hợp lệ` };
  }
  const text = String(raw).trim();
  if (!text) return { seqs: [] };
  const tokens = text.split(/[,;\s]+/).filter(Boolean);
  const seqs: number[] = [];
  for (const t of tokens) {
    if (!/^\d+$/.test(t) || Number(t) <= 0) {
      return { seqs: [], error: `"${text}" không phải số thứ tự bước` };
    }
    seqs.push(Number(t));
  }
  return { seqs };
}

/** Kiểm tra thứ tự bước của một chi tiết phải là 1..n, không trùng, không thiếu */
export function validateRouteSequence(route: BOMRouteStep[]): { duplicates: number[]; missing: number[] } {
  const count = new Map<number, number>();
  route.forEach((s) => count.set(s.seq, (count.get(s.seq) ?? 0) + 1));
  const duplicates = Array.from(count.entries())
    .filter(([, c]) => c > 1)
    .map(([seq]) => seq)
    .sort((a, b) => a - b);
  const max = route.reduce((m, s) => Math.max(m, s.seq), 0);
  const missing: number[] = [];
  for (let i = 1; i <= max; i++) if (!count.has(i)) missing.push(i);
  return { duplicates, missing };
}

export function sortRoute(route: BOMRouteStep[]): BOMRouteStep[] {
  return [...route].sort((a, b) => a.seq - b.seq);
}

// ==================== PHIÊN BẢN BOM ====================

function compareCode(a: string, b: string): number {
  const na = Number(a);
  const nb = Number(b);
  if (!Number.isNaN(na) && !Number.isNaN(nb)) return na - nb;
  return a.localeCompare(b);
}

/** Phiên bản BOM = Lần ban hành và Lần sửa đổi lớn nhất trong file (vẫn giữ giá trị từng dòng) */
export function getBOMRevisionInfo(items: Pick<BOMItem, 'issue' | 'revision'>[]): { issue: string; revision: string } {
  let issue = '';
  let revision = '';
  items.forEach((it) => {
    const i = (it.issue ?? '').trim();
    const r = (it.revision ?? '').trim();
    if (i && (!issue || compareCode(i, issue) > 0)) issue = i;
    if (r && (!revision || compareCode(r, revision) > 0)) revision = r;
  });
  return { issue: issue || '00', revision: revision || '00' };
}

// ==================== CHỦ THỂ BƯỚC & ĐẦU MỐI ====================

/** Chủ thể thực hiện một bước: mã NM, hoặc 'NGOAI' (đơn vị bên ngoài), hoặc null nếu mã công đoạn không có */
export type StepOwner = Factory | 'NGOAI';

export function getStepOwner(stage: ProcessStage | undefined): StepOwner | null {
  if (!stage) return null;
  if (stage.factory) return stage.factory;
  return 'NGOAI';
}

function isFactoryOwner(owner: StepOwner | 'KHACH' | null | undefined): owner is Factory {
  return !!owner && owner !== 'NGOAI' && owner !== 'KHACH';
}

export interface LeadFactoryResult {
  leadFactory: Factory | null;
  sourceItemId: string | null;
  /** Các dòng Level 1 cho ra đầu mối khác nhau (cần Kỹ thuật kiểm tra) */
  conflicts: Array<{ itemId: string; factory: Factory }>;
}

/** Nhà máy đầu mối = NM thực hiện bước cuối (trong 3 NM, bỏ qua bước bên ngoài) của dòng Level 1 */
export function determineLeadFactory(items: BOMItem[], stageByCode: Map<string, ProcessStage>): LeadFactoryResult {
  const candidates: Array<{ itemId: string; factory: Factory }> = [];
  items
    .filter((it) => it.level === 1)
    .forEach((it) => {
      const route = sortRoute(it.route);
      for (let i = route.length - 1; i >= 0; i--) {
        const owner = getStepOwner(stageByCode.get(route[i].stageCode));
        if (isFactoryOwner(owner)) {
          candidates.push({ itemId: it.id, factory: owner });
          break;
        }
      }
    });
  if (candidates.length === 0) return { leadFactory: null, sourceItemId: null, conflicts: [] };
  const first = candidates[0];
  return {
    leadFactory: first.factory,
    sourceItemId: first.itemId,
    conflicts: candidates.filter((c) => c.factory !== first.factory),
  };
}

// ==================== PHÂN TÍCH LUỒNG CHUYỂN NHÀ MÁY ====================

export type BOMFlowWarningCode =
  | 'KHONG_XAC_DINH_DAU_MOI'
  | 'NHIEU_DAU_MOI'
  | 'MA_CONG_DOAN_KHONG_CO'
  | 'CHUYEN_NM_KHONG_QUA_KHO'
  | 'THIEU_KHO_NHAN'
  | 'BUOC_BEN_NGOAI'
  | 'NM_KHONG_PHAI_DAU_MOI_CAP_VT';

export interface BOMFlowWarning {
  code: BOMFlowWarningCode;
  itemId?: string;
  excelRow?: number;
  message: string;
}

/** Đích đến của một đoạn tuyến: NM, đơn vị bên ngoài, khách hàng, hoặc chưa rõ */
export type FlowDestination = Factory | 'NGOAI' | 'KHACH' | null;

export interface PlannedIOLine {
  itemId: string;
  partCode: string;
  partName: string;
  executingFactory: Factory;
  deliverTo: FlowDestination;
  stepSeqs: number[];
  stageCodes: string[];
  quantity: number;
  unit: string;
  /** true = chuyển NM ngầm (chi tiết con → cụm cha khác NM, thiếu bước Kho nhận) */
  implicitTransfer: boolean;
  /** Đầu mối đã cấp vật tư/BTP cho đoạn này */
  materialSuppliedByLead: boolean;
}

export interface PlannedSupplyLine {
  itemId: string;
  partCode: string;
  partName: string;
  fromFactory: Factory;
  toFactory: Factory;
  stepSeqs: number[];
  quantity: number;
  unit: string;
}

export interface BOMFlowAnalysis {
  leadFactory: Factory | null;
  participatingFactories: Factory[];
  ioLines: PlannedIOLine[];
  supplyLines: PlannedSupplyLine[];
  warnings: BOMFlowWarning[];
}

interface RouteSegment {
  owner: StepOwner;
  steps: Array<BOMRouteStep & { stage: ProcessStage }>;
}

function buildSegments(item: BOMItem, stageByCode: Map<string, ProcessStage>, warnings: BOMFlowWarning[]): RouteSegment[] {
  const segments: RouteSegment[] = [];
  sortRoute(item.route).forEach((step) => {
    const stage = stageByCode.get(step.stageCode);
    const owner = getStepOwner(stage);
    if (!stage || !owner) {
      warnings.push({
        code: 'MA_CONG_DOAN_KHONG_CO',
        itemId: item.id,
        excelRow: item.excelRow,
        message: `${item.partCode || item.partName}: bước ${step.seq} dùng mã công đoạn "${step.stageCode}" không có trong bảng ánh xạ`,
      });
      return;
    }
    const last = segments[segments.length - 1];
    if (last && last.owner === owner) last.steps.push({ ...step, stage });
    else segments.push({ owner, steps: [{ ...step, stage }] });
  });
  return segments;
}

/** Chủ thể bước đầu tiên của chi tiết gần nhất phía trên (cha, ông...) có tuyến công đoạn */
function findParentEntryOwner(
  item: BOMItem,
  byId: Map<string, BOMItem>,
  stageByCode: Map<string, ProcessStage>
): StepOwner | 'KHACH' | null {
  let parentId = item.parentId;
  while (parentId) {
    const parent = byId.get(parentId);
    if (!parent) return null;
    const first = sortRoute(parent.route).find((s) => stageByCode.has(s.stageCode));
    if (first) return getStepOwner(stageByCode.get(first.stageCode));
    parentId = parent.parentId;
  }
  return 'KHACH';
}

/**
 * Phân tích toàn bộ BOM: đầu mối, NM tham gia, các dòng IO dự kiến, phiếu cấp vật tư và cảnh báo.
 * Hàm thuần, không ghi dữ liệu.
 */
export function analyzeBOMFlows(items: BOMItem[], stageByCode: Map<string, ProcessStage>): BOMFlowAnalysis {
  const warnings: BOMFlowWarning[] = [];
  const lead = determineLeadFactory(items, stageByCode);
  if (!lead.leadFactory) {
    warnings.push({
      code: 'KHONG_XAC_DINH_DAU_MOI',
      message: 'Không xác định được nhà máy đầu mối: dòng Level 1 chưa có bước nào thuộc THCK/NMK/TBCD',
    });
  }
  lead.conflicts.forEach((c) => {
    const it = items.find((x) => x.id === c.itemId);
    warnings.push({
      code: 'NHIEU_DAU_MOI',
      itemId: c.itemId,
      excelRow: it?.excelRow,
      message: `Dòng Level 1 "${it?.partName ?? c.itemId}" kết thúc ở ${c.factory}, khác đầu mối ${lead.leadFactory}`,
    });
  });

  const leadFactory = lead.leadFactory;
  const byId = new Map(items.map((it) => [it.id, it]));
  const ioLines: PlannedIOLine[] = [];
  const supplyLines: PlannedSupplyLine[] = [];
  const factories = new Set<Factory>();

  items.forEach((item) => {
    const segments = buildSegments(item, stageByCode, warnings);
    if (segments.length === 0) return;
    const label = item.partCode || item.partName;
    let externalWarned = false;
    let suppliedByLead = false;

    segments.forEach((seg, idx) => {
      if (isFactoryOwner(seg.owner)) factories.add(seg.owner);
      const next = segments[idx + 1];
      const isLast = !next;
      let destination: FlowDestination;
      let implicit = false;
      if (next) {
        destination = next.owner;
      } else {
        const parentEntry = findParentEntryOwner(item, byId, stageByCode);
        destination = parentEntry;
        implicit = isFactoryOwner(seg.owner) && isFactoryOwner(parentEntry) && parentEntry !== seg.owner;
      }

      // Cảnh báo bước bên ngoài (1 lần mỗi chi tiết)
      if (seg.owner === 'NGOAI' && !externalWarned) {
        externalWarned = true;
        const names = seg.steps.map((s) => s.stage.name).join(', ');
        warnings.push({
          code: 'BUOC_BEN_NGOAI',
          itemId: item.id,
          excelRow: item.excelRow,
          message: `${label}: có bước bên ngoài 3 NM (${names}), chưa theo dõi chi tiết`,
        });
      }

      // Chuyển sang NM khác mà bước cuối của đoạn không phải Kho
      const lastStep = seg.steps[seg.steps.length - 1];
      if (
        isFactoryOwner(seg.owner) &&
        isFactoryOwner(destination) &&
        destination !== seg.owner &&
        !isLast &&
        !isWarehouseKind(lastStep.stage.kind)
      ) {
        warnings.push({
          code: 'CHUYEN_NM_KHONG_QUA_KHO',
          itemId: item.id,
          excelRow: item.excelRow,
          message: `${label}: chuyển từ ${seg.owner} sang ${destination} sau bước ${lastStep.seq} (${lastStep.stage.name}) mà không qua Kho`,
        });
      }
      if (implicit) {
        warnings.push({
          code: 'THIEU_KHO_NHAN',
          itemId: item.id,
          excelRow: item.excelRow,
          message: `${label}: bước cuối ở ${seg.owner} nhưng cụm cha bắt đầu ở ${destination} – thiếu bước Kho nhận (vẫn tính là chuyển NM)`,
        });
      }

      if (!isFactoryOwner(seg.owner)) return;
      const hasProduction = seg.steps.some((s) => !isWarehouseKind(s.stage.kind) && s.stage.kind !== BOM_RULES.DELIVERY_KIND);
      const stepSeqs = seg.steps.map((s) => s.seq);

      if (seg.owner === leadFactory) {
        // Đầu mối chuyển vật tư/BTP cho NM khác gia công → phiếu cấp vật tư (không phải IO)
        if (isFactoryOwner(destination) && destination !== leadFactory) {
          suppliedByLead = true;
          supplyLines.push({
            itemId: item.id,
            partCode: item.partCode,
            partName: item.partName,
            fromFactory: leadFactory,
            toFactory: destination,
            stepSeqs,
            quantity: item.qtyPerOrder,
            unit: item.unit,
          });
        }
        return;
      }

      if (hasProduction) {
        ioLines.push({
          itemId: item.id,
          partCode: item.partCode,
          partName: item.partName,
          executingFactory: seg.owner,
          deliverTo: destination,
          stepSeqs,
          stageCodes: seg.steps.map((s) => s.stageCode),
          quantity: item.qtyPerOrder,
          unit: item.unit,
          implicitTransfer: implicit,
          materialSuppliedByLead: suppliedByLead,
        });
        suppliedByLead = false;
      } else if (isFactoryOwner(destination) && destination !== seg.owner) {
        // Đoạn chỉ có bước Kho ở NM không phải đầu mối, chuyển sang NM khác
        warnings.push({
          code: 'NM_KHONG_PHAI_DAU_MOI_CAP_VT',
          itemId: item.id,
          excelRow: item.excelRow,
          message: `${label}: ${seg.owner} (không phải đầu mối) chuyển vật tư sang ${destination} ở bước ${stepSeqs.join(',')}`,
        });
      }
    });
  });

  return {
    leadFactory,
    participatingFactories: THREE_FACTORIES.filter((f) => factories.has(f)),
    ioLines,
    supplyLines,
    warnings,
  };
}

export interface PlannedIOGroup {
  orderingFactory: Factory; // Chỉ đầu mối được đặt IO
  executingFactory: Factory;
  deliveryBatchNo: number;
  lines: PlannedIOLine[];
}

/** Gom dòng IO: mỗi IO = 1 LSX × 1 NM thực hiện × 1 đợt giao (xem trước dùng đợt 1) */
export function groupPlannedIOs(analysis: BOMFlowAnalysis, deliveryBatchNo = 1): PlannedIOGroup[] {
  if (!analysis.leadFactory) return [];
  const groups = new Map<Factory, PlannedIOGroup>();
  analysis.ioLines.forEach((line) => {
    const g = groups.get(line.executingFactory) ?? {
      orderingFactory: analysis.leadFactory as Factory,
      executingFactory: line.executingFactory,
      deliveryBatchNo,
      lines: [],
    };
    g.lines.push(line);
    groups.set(line.executingFactory, g);
  });
  return THREE_FACTORIES.filter((f) => groups.has(f)).map((f) => groups.get(f) as PlannedIOGroup);
}

// ==================== TIẾN ĐỘ ====================

export function buildStepProgressId(bomVersionId: string, bomItemId: string, seq: number): string {
  return `${bomVersionId}__${bomItemId}__${seq}`;
}

/** Trọng số chi tiết: KL/ĐH, nếu bằng 0 thì SL/ĐH */
export function getBOMItemWeight(item: Pick<BOMItem, 'weightPerOrder' | 'qtyPerOrder'>): number {
  const kl = Number(item.weightPerOrder) || 0;
  if (kl > 0) return kl;
  const sl = Number(item.qtyPerOrder) || 0;
  if (sl > 0) return sl;
  return BOM_RULES.WEIGHT_FALLBACK;
}

export interface BOMProgressResult {
  /** % tiến độ LSX (0-100), null nếu BOM chưa có bước nào được tính */
  percent: number | null;
  /** % theo từng NM (chỉ các bước của NM đó) */
  byFactory: Partial<Record<Factory, number>>;
  /** Mốc giao khách: SL đã giao / SL cần giao của các bước Giao hàng; null nếu không có bước này */
  deliveryPercent: number | null;
  countedItems: number;
  countedSteps: number;
}

/**
 * Tính tiến độ LSX từ SL hoàn thành từng bước.
 * Mỗi chi tiết: trung bình tỉ lệ hoàn thành của các bước được tính (chia đều), rồi bình quân gia quyền theo trọng số chi tiết.
 */
export function calculateBOMProgress(
  version: Pick<BOMVersion, 'id' | 'items'>,
  stageByCode: Map<string, ProcessStage>,
  progressRecords: BOMStepProgress[]
): BOMProgressResult {
  const progressById = new Map(progressRecords.map((p) => [p.id, p]));
  let sumW = 0;
  let sumWP = 0;
  let countedItems = 0;
  let countedSteps = 0;
  const factoryAcc: Partial<Record<Factory, { w: number; wp: number }>> = {};
  let deliveryPlanned = 0;
  let deliveryDone = 0;
  let hasDelivery = false;

  const stepRatio = (item: BOMItem, step: BOMRouteStep): number => {
    const rec = progressById.get(buildStepProgressId(version.id, item.id, step.seq));
    const planned = rec?.plannedQty || item.qtyPerOrder || 0;
    const done = rec?.completedQty || 0;
    if (planned <= 0) return 0;
    return Math.min(1, Math.max(0, done / planned));
  };

  version.items.forEach((item) => {
    const steps = sortRoute(item.route);
    const counted = steps.filter((s) => isProgressKind(stageByCode.get(s.stageCode)?.kind));
    steps
      .filter((s) => stageByCode.get(s.stageCode)?.kind === BOM_RULES.DELIVERY_KIND)
      .forEach((s) => {
        hasDelivery = true;
        const rec = progressById.get(buildStepProgressId(version.id, item.id, s.seq));
        deliveryPlanned += rec?.plannedQty || item.qtyPerOrder || 0;
        deliveryDone += rec?.completedQty || 0;
      });
    if (counted.length === 0) return;

    const w = getBOMItemWeight(item);
    const ratios = counted.map((s) => stepRatio(item, s));
    const itemRatio = ratios.reduce((a, b) => a + b, 0) / ratios.length;
    sumW += w;
    sumWP += w * itemRatio;
    countedItems += 1;
    countedSteps += counted.length;

    // Theo NM: mỗi bước mang phần trọng số w / số bước được tính
    counted.forEach((s, i) => {
      const f = stageByCode.get(s.stageCode)?.factory;
      if (!f) return;
      const acc = factoryAcc[f] ?? { w: 0, wp: 0 };
      acc.w += w / counted.length;
      acc.wp += (w / counted.length) * ratios[i];
      factoryAcc[f] = acc;
    });
  });

  const byFactory: Partial<Record<Factory, number>> = {};
  (Object.keys(factoryAcc) as Factory[]).forEach((f) => {
    const acc = factoryAcc[f];
    if (acc && acc.w > 0) byFactory[f] = Math.round((acc.wp / acc.w) * 100);
  });

  return {
    percent: sumW > 0 ? Math.round((sumWP / sumW) * 100) : null,
    byFactory,
    deliveryPercent: hasDelivery && deliveryPlanned > 0 ? Math.round(Math.min(1, deliveryDone / deliveryPlanned) * 100) : null,
    countedItems,
    countedSteps,
  };
}
