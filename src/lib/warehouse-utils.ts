import * as XLSX from 'xlsx';
import {
  BOMAnalyzedItem,
  BOMImportRow,
  MOMaterialFeedbackItem,
  MaterialFeedbackConfirmStatus,
  MaterialSubstituteProposal,
  WarehouseStockItem,
  WarehouseThresholdConfig,
} from '@/types';

export const WAREHOUSE_SHEET_ID = '1XQEye5NBpLzWOaQGiE06jKyncQ3vXKveBLe3zo9syQ4';
export const WAREHOUSE_SHEET_NAME = 'TỒN CHI TIẾT';

export const DEFAULT_THRESHOLD_CONFIG: WarehouseThresholdConfig = {
  id: 'thresholds',
  defaultMinQty: 10,
  perMaterialMinQty: {},
};

export function parseNumberSafe(val: unknown): number {
  if (typeof val === 'number') return Number.isFinite(val) ? val : 0;
  if (typeof val !== 'string') return 0;
  const trimmed = val.trim();
  if (!trimmed) return 0;
  // Loại bỏ khoảng trắng và ký tự đơn vị, chuẩn hóa dấu phẩy thập phân
  const cleaned = trimmed.replace(/\s+/g, '').replace(/,/g, '');
  const num = Number(cleaned);
  return Number.isFinite(num) ? num : 0;
}

export function parseThicknessNumber(val: unknown): number | null {
  if (typeof val === 'number' && Number.isFinite(val)) return val;
  if (typeof val !== 'string') return null;
  const m = val.replace(',', '.').match(/(\d+(?:\.\d+)?)/);
  if (!m) return null;
  const n = Number(m[1]);
  return Number.isFinite(n) ? n : null;
}

export function getWarehouseThreshold(
  materialCode: string,
  config?: WarehouseThresholdConfig | null
): number {
  if (!config) return DEFAULT_THRESHOLD_CONFIG.defaultMinQty;
  const codeKey = materialCode.trim().toUpperCase();
  if (codeKey && config.perMaterialMinQty && typeof config.perMaterialMinQty[codeKey] === 'number') {
    return config.perMaterialMinQty[codeKey];
  }
  return typeof config.defaultMinQty === 'number'
    ? config.defaultMinQty
    : DEFAULT_THRESHOLD_CONFIG.defaultMinQty;
}

export function isWarehouseItemLowStock(
  item: WarehouseStockItem,
  config?: WarehouseThresholdConfig | null
): boolean {
  const threshold = getWarehouseThreshold(item.materialCode, config);
  return item.closingQty < threshold;
}

export function findWarehouseStockForMaterial(
  materialCode: string,
  specOrName: string,
  stockItems: WarehouseStockItem[]
): {
  exactMatches: WarehouseStockItem[];
  totalQty: number;
  totalWeight: number;
  warehouses: string[];
} {
  const normCode = materialCode.trim().toUpperCase();
  const exactMatches = stockItems.filter(
    (s) => s.materialCode.trim().toUpperCase() === normCode
  );

  let matches = exactMatches;
  if (matches.length === 0 && specOrName.trim()) {
    const tokens = specOrName
      .toLowerCase()
      .split(/[\s,;/-]+/)
      .filter((t) => t.length >= 3);
    matches = stockItems.filter((s) => {
      const target = `${s.materialName} ${s.materialGrade} ${s.thicknessRaw}`.toLowerCase();
      return tokens.length > 0 && tokens.every((tk) => target.includes(tk));
    });
  }

  const totalQty = matches.reduce((sum, m) => sum + (m.closingQty || 0), 0);
  const totalWeight =
    Math.round(matches.reduce((sum, m) => sum + (m.closingWeight || 0), 0) * 100) / 100;
  const warehouses = Array.from(new Set(matches.map((m) => m.warehouse).filter(Boolean)));

  return {
    exactMatches: matches,
    totalQty,
    totalWeight,
    warehouses,
  };
}

const EQUIVALENT_GRADE_GROUPS: string[][] = [
  ['SS400', 'CT3', 'A36', 'Q235', 'Q235B', 'S235', 'SPHC', 'SPHC PO', 'SAPH440', 'ST37', 'ST3.7'],
  ['Q345', 'Q345B', 'Q345D', 'Q355', 'Q355B', 'SM490', 'S355', 'S355J2', 'A572', 'SS490'],
  ['SPCC', 'DC04', 'DC-04', 'DC03', 'DC-03', 'SECC', 'SGCC', 'Z80', 'AZ100', 'AZ150'],
  ['API5L', 'API 5L', 'A106', 'GRB', 'STKM11A', 'STKM12C', 'STKM13B'],
  ['SUS304', '304', 'INOX304', 'INOX 304', 'AISI304', 'SUS 304'],
  ['SUS316', '316', '316L', 'INOX316', 'INOX 316', 'SUS 316'],
  ['SUS430', '430', 'INOX430', 'INOX 430'],
  ['5083', 'AL5083', 'A5052', 'AL5052', 'A6061', 'AL6061', 'NHOM 5083', 'AA5083'],
  ['C45', 'S45C', 'S50C', '1045'],
  ['SKD11', 'D2', 'CR12MOV'],
];

function findGradeGroup(text: string): number {
  const upper = text.toUpperCase().replace(/\s+/g, ' ');
  for (let i = 0; i < EQUIVALENT_GRADE_GROUPS.length; i++) {
    if (EQUIVALENT_GRADE_GROUPS[i].some((g) => upper.includes(g))) {
      return i;
    }
  }
  return -1;
}

const SHAPE_KEYWORDS = [
  'tấm',
  'lá',
  'cuộn',
  'ống',
  'hộp',
  'v',
  'u',
  'i',
  'h-beam',
  'chữ i',
  'tròn',
  'láp',
  'thanh',
  'bản mã',
  'khuôn',
];

function extractDimensionsFromText(text: string): number[] {
  const normalized = text.replace(/,/g, '.');
  const m = normalized.match(
    /(\d+(?:\.\d+)?)\s*[xX×*]\s*(\d+(?:\.\d+)?)(?:\s*[xX×*]\s*(\d+(?:\.\d+)?))?/
  );
  if (!m) return [];
  const nums = [m[1], m[2], m[3]]
    .filter((v): v is string => Boolean(v))
    .map((v) => Number(v))
    .filter((n) => Number.isFinite(n) && n > 0);
  return nums;
}

function getPlaneDimensions(dims: number[], knownThickness: number | null): [number, number] | null {
  if (dims.length >= 3) {
    // Thường dạng Dày x Rộng x Dài -> lấy 2 chiều lớn
    const sorted = [...dims].sort((a, b) => a - b);
    return [sorted[1], sorted[2]];
  }
  if (dims.length === 2) {
    // Nếu 1 chiều trùng độ dày thì bỏ qua nếu là mặt cắt, ngược lại coi là Rộng x Dài
    if (knownThickness !== null && (dims[0] === knownThickness || dims[1] === knownThickness)) {
      return null;
    }
    const sorted = [...dims].sort((a, b) => a - b);
    return [sorted[0], sorted[1]];
  }
  return null;
}

export interface SubstituteSearchOptions {
  maxThicknessDiffMm?: number;
  requireMaterialMatchWhenSpecified?: boolean;
  maxResults?: number;
}

type MaterialShapeCategory = 'FLAT' | 'HOLLOW' | 'PROFILE';

function detectShapeCategory(text: string): MaterialShapeCategory | null {
  const lower = text.toLowerCase();
  if (/(ống|hộp|tròn|láp|dn\d|ø\d)/.test(lower)) return 'HOLLOW';
  if (/(chữ\s*[uihv]|h-beam|\bu\d|\bv\d|\bi\d|thanh\s*[uv]|thép hình)/.test(lower)) return 'PROFILE';
  if (/(tấm|lá|cuộn|bản mã|phẳng)/.test(lower)) return 'FLAT';
  return null;
}

function isMaterialGradeCompatible(
  reqGrade: string | undefined,
  reqGroup: number,
  candGrade: string | undefined,
  candGroup: number
): boolean {
  const reqNorm = (reqGrade || '').trim().toUpperCase();
  const candNorm = (candGrade || '').trim().toUpperCase();
  if (reqNorm && candNorm && reqNorm === candNorm) return true;
  if (reqGroup !== -1 && candGroup === reqGroup) return true;
  if (reqNorm && candNorm) {
    const reqToken = reqNorm.replace(/[^A-Z0-9]/g, '');
    const candToken = candNorm.replace(/[^A-Z0-9]/g, '');
    if (
      reqToken.length >= 3 &&
      candToken.length >= 3 &&
      (candToken.includes(reqToken) || reqToken.includes(candToken))
    ) {
      return true;
    }
  }
  return false;
}

/**
 * AI đề xuất vật tư thay thế dựa trên quy cách, mác vật liệu, độ dày, kích thước và tồn kho hiện tại.
 * CHỈ ĐỀ XUẤT, KHÔNG TỰ ĐỘNG QUYẾT ĐỊNH THAY THẾ.
 */
export function suggestSubstituteMaterials(
  target: {
    materialCode: string;
    materialName: string;
    specification: string;
    materialGrade?: string;
    thickness?: number | null;
    length?: number | null;
    width?: number | null;
    profile?: string;
    requiredQty: number;
  },
  stockItems: WarehouseStockItem[],
  options?: SubstituteSearchOptions
): MaterialSubstituteProposal[] {
  const reqText = `${target.materialName} ${target.specification} ${target.materialGrade || ''} ${target.profile || ''}`;
  const reqGroup = findGradeGroup(reqText);
  const reqShape = detectShapeCategory(reqText);
  const reqDims = extractDimensionsFromText(`${target.specification} ${target.materialName}`);
  const reqThickness =
    typeof target.thickness === 'number' && Number.isFinite(target.thickness)
      ? target.thickness
      : parseThicknessNumber(target.specification) ??
        (reqDims.length >= 3 ? Math.min(...reqDims) : parseThicknessNumber(target.materialName));

  let reqPlane = getPlaneDimensions(reqDims, reqThickness);
  if (
    !reqPlane &&
    typeof target.length === 'number' &&
    target.length > 0 &&
    typeof target.width === 'number' &&
    target.width > 0
  ) {
    reqPlane = [Math.min(target.length, target.width), Math.max(target.length, target.width)];
  }

  const targetCodeUpper = target.materialCode.trim().toUpperCase();
  const reqLower = reqText.toLowerCase();
  const maxDiff = options?.maxThicknessDiffMm;
  const requireGradeMatch = Boolean(options?.requireMaterialMatchWhenSpecified);
  const maxResults = options?.maxResults ?? 5;

  const scored: Array<{ score: number; proposal: MaterialSubstituteProposal }> = [];

  for (const item of stockItems) {
    if (item.closingQty <= 0) continue;
    if (targetCodeUpper && item.materialCode.trim().toUpperCase() === targetCodeUpper) continue;

    let score = 0;
    const reasons: string[] = [];

    const candText = `${item.materialName} ${item.materialGrade} ${item.thicknessRaw}`;
    const candGroup = findGradeGroup(candText);
    const candShape = detectShapeCategory(candText);
    const candDims = extractDimensionsFromText(`${item.materialName} ${item.thicknessRaw}`);
    const candThickness = item.thicknessNum ?? parseThicknessNumber(item.thicknessRaw);
    const candPlane = getPlaneDimensions(candDims, candThickness);

    // Không đề xuất tấm phẳng thay cho ống/hộp hoặc ngược lại khi xác định rõ chủng loại
    if (reqShape && candShape && reqShape !== candShape) {
      continue;
    }

    // 1. Khớp mác vật liệu hoặc nhóm mác tương đương
    const hasExactGrade =
      Boolean(target.materialGrade && item.materialGrade) &&
      target.materialGrade!.trim().toUpperCase() === item.materialGrade.trim().toUpperCase();
    const isGradeCompatible = isMaterialGradeCompatible(
      target.materialGrade,
      reqGroup,
      item.materialGrade,
      candGroup
    );

    if (requireGradeMatch && (target.materialGrade?.trim() || reqGroup !== -1) && !isGradeCompatible) {
      continue;
    }

    if (hasExactGrade) {
      score += 40;
      reasons.push(`Cùng mác vật liệu ${item.materialGrade}`);
    } else if (reqGroup !== -1 && candGroup === reqGroup) {
      score += 34;
      reasons.push(`Mác tương đương (${item.materialGrade || 'cùng nhóm cơ tính'})`);
    } else if (isGradeCompatible) {
      score += 30;
      reasons.push(`Mác phù hợp (${item.materialGrade || target.materialGrade})`);
    }

    // 2. Độ dày: kiểm tra giới hạn chênh lệch (ví dụ <= 0.5mm cho đối chiếu BOM)
    if (maxDiff !== undefined && reqThickness !== null) {
      if (candThickness === null) continue;
      const diff = Math.round(Math.abs(candThickness - reqThickness) * 1000) / 1000;
      if (diff > maxDiff) continue;

      if (diff === 0) {
        score += 30;
        reasons.push(`Đúng độ dày ${candThickness}mm`);
      } else {
        score += candThickness > reqThickness ? 22 : 16;
        reasons.push(`Chênh lệch ${diff}mm (${candThickness}mm vs ${reqThickness}mm)`);
      }
    } else if (reqThickness !== null && candThickness !== null) {
      if (candThickness === reqThickness) {
        score += 28;
        reasons.push(`Đúng độ dày ${candThickness}mm`);
      } else if (candThickness > reqThickness && candThickness <= reqThickness * 1.5) {
        score += 18;
        reasons.push(`Dày hơn (${candThickness}mm vs ${reqThickness}mm, đảm bảo chịu lực)`);
      } else if (candThickness >= reqThickness * 0.85 && candThickness < reqThickness) {
        score += 8;
        reasons.push(`Độ dày tiệm cận (${candThickness}mm, cần KT thẩm định)`);
      }
    }

    // 3. Kích thước quy cách (dài x rộng)
    if (reqPlane && candPlane) {
      if (candPlane[0] === reqPlane[0] && candPlane[1] === reqPlane[1]) {
        score += 16;
        reasons.push(`Cùng kích thước ${candPlane[0]}x${candPlane[1]}`);
      } else if (candPlane[0] >= reqPlane[0] && candPlane[1] >= reqPlane[1]) {
        score += 10;
        reasons.push(
          `Kích thước ${candPlane[0]}x${candPlane[1]} (đủ cắt từ ${reqPlane[0]}x${reqPlane[1]})`
        );
      } else if (candPlane[0] >= reqPlane[0] * 0.85 && candPlane[1] >= reqPlane[1] * 0.85) {
        score += 5;
        reasons.push(`Kích thước gần đúng ${candPlane[0]}x${candPlane[1]}`);
      }
    }

    // 4. Khớp chủng loại / hình dạng (tấm, ống, hộp, hình...)
    const candLower = candText.toLowerCase();
    const matchedShape = SHAPE_KEYWORDS.find(
      (kw) => reqLower.includes(kw) && candLower.includes(kw)
    );
    if (matchedShape) {
      score += 10;
      reasons.push(`Cùng dạng "${matchedShape}"`);
    }

    // 5. Đáp ứng số lượng tồn kho
    if (item.closingQty >= target.requiredQty) {
      score += 14;
      reasons.push(`Đủ tồn kho (${item.closingQty} tại ${item.warehouse || 'Kho'})`);
    } else {
      score += 4;
      reasons.push(`Còn ${item.closingQty} tại ${item.warehouse || 'Kho'}`);
    }

    if (score >= 25) {
      scored.push({
        score,
        proposal: {
          materialCode: item.materialCode,
          materialName: `${item.materialName}${item.materialGrade ? ` (${item.materialGrade})` : ''}${
            item.thicknessRaw ? ` - Dày ${item.thicknessRaw}` : ''
          }`,
          materialGrade: item.materialGrade,
          thickness: candThickness,
          warehouse: item.warehouse,
          availableQty: item.closingQty,
          availableWeight: item.closingWeight,
          reason: `AI đề xuất: ${reasons.join(' • ')}`,
          aiConfidence: Math.min(98, score),
          isAISuggested: true,
        },
      });
    }
  }

  return scored
    .sort((a, b) => b.score - a.score)
    .slice(0, maxResults)
    .map((s) => s.proposal);
}

/**
 * Tính materialFeedbackProgress (%) từ danh sách dòng Phản hồi vật tư của LSX
 */
export function calculateMaterialFeedbackPercent(items: MOMaterialFeedbackItem[]): number {
  if (items.length === 0) return 0;
  let scoreSum = 0;
  for (const item of items) {
    if (item.status === 'DU') {
      scoreSum += 100;
    } else if (item.status === 'CHO_MUA') {
      scoreSum += 80;
    } else if (item.status === 'DE_XUAT_THAY_THE') {
      if (item.confirmationStatus === 'DA_XAC_NHAN') scoreSum += 100;
      else if (item.confirmationStatus === 'TU_CHOI') scoreSum += 20;
      else scoreSum += 50;
    } else {
      scoreSum += 0; // THIEU
    }
  }
  return Math.min(100, Math.max(0, Math.round(scoreSum / items.length)));
}

/**
 * Xuất danh sách cảnh báo tồn kho dưới ngưỡng ra file Excel (.xlsx)
 */
export function exportWarehouseAlertsToExcel(
  items: WarehouseStockItem[],
  thresholdConfig: WarehouseThresholdConfig
) {
  const alertRows = items
    .filter((item) => isWarehouseItemLowStock(item, thresholdConfig))
    .map((item, index) => {
      const minQty = getWarehouseThreshold(item.materialCode, thresholdConfig);
      return {
        STT: index + 1,
        'Mã vật tư (B)': item.materialCode,
        'Tên vật tư (C)': item.materialName,
        'Vật liệu (D)': item.materialGrade,
        'Độ dày (G)': item.thicknessRaw,
        'SL tồn cuối (P)': item.closingQty,
        'KL tồn cuối (Q)': item.closingWeight,
        'Ngưỡng tối thiểu': minQty,
        'Thiếu hụt so với ngưỡng': Math.max(0, minQty - item.closingQty),
        'Kho (R)': item.warehouse,
        'Cảnh báo': item.closingQty <= 0 ? 'Hết hàng' : 'Dưới ngưỡng tối thiểu',
      };
    });

  const ws = XLSX.utils.json_to_sheet(alertRows);
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, 'CanhBaoTonKho');
  const dateStr = new Date().toISOString().split('T')[0];
  XLSX.writeFile(wb, `Canh_bao_ton_kho_${dateStr}.xlsx`);
}

/**
 * Xuất danh sách phản hồi & đề xuất thay thế vật tư của LSX ra Excel (.xlsx)
 */
export function exportMOFeedbackToExcel(
  moCode: string,
  items: MOMaterialFeedbackItem[],
  stockItems: WarehouseStockItem[],
  thresholdConfig?: WarehouseThresholdConfig | null
) {
  const rows = items.map((item, idx) => {
    const stockInfo = findWarehouseStockForMaterial(
      item.materialCode,
      item.specification || item.materialName,
      stockItems
    );
    const threshold = getWarehouseThreshold(item.materialCode, thresholdConfig);

    return {
      STT: idx + 1,
      ID_DONG: item.id,
      MA_LSX: item.moCode,
      MA_VT: item.materialCode,
      TEN_VAT_TU: item.materialName,
      QUY_CACH: item.specification,
      DVT: item.unit,
      SL_CAN: item.requiredQty,
      TON_KHO_HIEN_TAI: stockInfo.totalQty,
      NGUONG_TOI_THIEU: threshold,
      TRANG_THAI: item.status,
      MA_VT_DE_XUAT_THAY_THE: item.proposedSubstitute?.materialCode || '',
      TEN_VT_DE_XUAT: item.proposedSubstitute?.materialName || '',
      TON_KHO_VT_DE_XUAT: item.proposedSubstitute?.availableQty ?? '',
      LY_DO_DE_XUAT: item.proposedSubstitute?.reason || item.note || '',
      KET_QUA_XAC_NHAN: item.confirmationStatus || 'CHO_XAC_NHAN',
      NGUOI_XAC_NHAN: item.confirmedBy || '',
      GHI_CHU_XAC_NHAN: item.confirmationNote || '',
    };
  });

  const ws = XLSX.utils.json_to_sheet(rows);
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, 'PhanHoiVatTu');
  XLSX.writeFile(wb, `Phan_hoi_vat_tu_${moCode}.xlsx`);
}

export interface ImportedConfirmationRow {
  rowId?: string;
  materialCode?: string;
  confirmationStatus: MaterialFeedbackConfirmStatus;
  confirmedBy?: string;
  confirmationNote?: string;
}

/**
 * Đọc file Excel kết quả xác nhận từ khách hàng / kỹ thuật
 */
export async function parseMOFeedbackImportExcel(
  file: File
): Promise<ImportedConfirmationRow[]> {
  const buffer = await file.arrayBuffer();
  const wb = XLSX.read(buffer, { type: 'array' });
  const firstSheet = wb.Sheets[wb.SheetNames[0]];
  const rawRows = XLSX.utils.sheet_to_json<Record<string, unknown>>(firstSheet, { defval: '' });

  const results: ImportedConfirmationRow[] = [];

  for (const r of rawRows) {
    const rowId = String(r['ID_DONG'] || r['id'] || '').trim();
    const materialCode = String(r['MA_VT'] || r['Mã vật tư'] || r['materialCode'] || '').trim();
    const rawConfirm = String(
      r['KET_QUA_XAC_NHAN'] || r['Kết quả xác nhận'] || r['confirmationStatus'] || ''
    )
      .trim()
      .toUpperCase();

    let confirmationStatus: MaterialFeedbackConfirmStatus = 'CHO_XAC_NHAN';
    if (
      rawConfirm.includes('DA_XAC_NHAN') ||
      rawConfirm.includes('DUYET') ||
      rawConfirm === 'OK' ||
      rawConfirm === 'YES' ||
      rawConfirm.includes('ĐỒNG Ý') ||
      rawConfirm.includes('DONG Y')
    ) {
      confirmationStatus = 'DA_XAC_NHAN';
    } else if (
      rawConfirm.includes('TU_CHOI') ||
      rawConfirm.includes('KHONG') ||
      rawConfirm === 'NO' ||
      rawConfirm.includes('REJECT') ||
      rawConfirm.includes('TỪ CHỐI')
    ) {
      confirmationStatus = 'TU_CHOI';
    }

    if (!rowId && !materialCode) continue;

    results.push({
      rowId: rowId || undefined,
      materialCode: materialCode || undefined,
      confirmationStatus,
      confirmedBy: String(r['NGUOI_XAC_NHAN'] || r['Người xác nhận'] || '').trim() || undefined,
      confirmationNote:
        String(r['GHI_CHU_XAC_NHAN'] || r['Ghi chú xác nhận'] || '').trim() || undefined,
    });
  }

  return results;
}

export interface WarehouseFilterCriteria {
  materialCode: string;
  materialName: string;
  materialGrade: string;
  thicknessMin: string;
  thicknessMax: string;
  warehouse: string;
  onlyAlerts: boolean;
}

/** Chuẩn hóa chuỗi tiếng Việt không dấu, chữ thường để tìm kiếm gần đúng. */
export function normalizeWarehouseSearchText(value: string): string {
  return value
    .toLowerCase()
    .replace(/đ/g, 'd')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .trim();
}

function buildSearchTokens(query: string): string[] {
  const norm = normalizeWarehouseSearchText(query);
  return norm ? norm.split(/\s+/).filter(Boolean) : [];
}

function matchesSearchTokens(target: string, tokens: string[]): boolean {
  if (tokens.length === 0) return true;
  const normTarget = normalizeWarehouseSearchText(target);
  const compactTarget = normTarget.replace(/[\s\-_./,]+/g, '');
  return tokens.every((tk) => {
    if (normTarget.includes(tk)) return true;
    const compactTk = tk.replace(/[\s\-_./,]+/g, '');
    return compactTk.length > 0 && compactTarget.includes(compactTk);
  });
}

/** Kiểm tra tìm kiếm gần đúng (không dấu, đa từ khóa, bỏ qua dấu gạch/khoảng trắng ở mã). */
export function fuzzyMatchWarehouseText(target: string, query: string): boolean {
  return matchesSearchTokens(target, buildSearchTokens(query));
}

export function parseOptionalFilterNumber(value: string): number | null {
  const trimmed = value.trim().replace(',', '.');
  if (!trimmed) return null;
  const num = Number(trimmed);
  return Number.isFinite(num) ? num : null;
}

/**
 * Lọc danh sách tồn kho cục bộ theo nhiều cột đồng thời (AND),
 * hoàn toàn trên dữ liệu đã tải về.
 */
export function filterWarehouseStockItems(
  items: WarehouseStockItem[],
  criteria: WarehouseFilterCriteria,
  thresholds?: WarehouseThresholdConfig | null
): WarehouseStockItem[] {
  const codeTokens = buildSearchTokens(criteria.materialCode);
  const nameTokens = buildSearchTokens(criteria.materialName);
  const minThickness = parseOptionalFilterNumber(criteria.thicknessMin);
  const maxThickness = parseOptionalFilterNumber(criteria.thicknessMax);
  const hasThicknessRange = minThickness !== null || maxThickness !== null;

  return items.filter((item) => {
    if (criteria.warehouse !== 'ALL' && item.warehouse !== criteria.warehouse) return false;
    if (criteria.materialGrade !== 'ALL' && item.materialGrade !== criteria.materialGrade) {
      return false;
    }
    if (criteria.onlyAlerts && !isWarehouseItemLowStock(item, thresholds)) return false;

    if (hasThicknessRange) {
      const thickness = item.thicknessNum ?? parseThicknessNumber(item.thicknessRaw);
      if (thickness === null) return false;
      if (minThickness !== null && thickness < minThickness) return false;
      if (maxThickness !== null && thickness > maxThickness) return false;
    }

    if (codeTokens.length > 0 && !matchesSearchTokens(item.materialCode, codeTokens)) return false;
    if (nameTokens.length > 0 && !matchesSearchTokens(item.materialName, nameTokens)) return false;

    return true;
  });
}

function normalizeHeaderKey(key: string): string {
  return normalizeWarehouseSearchText(key).replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '');
}

function pickColumnValue(row: Record<string, unknown>, aliases: string[]): unknown {
  const entries = Object.entries(row);
  for (const alias of aliases) {
    const found = entries.find(([k]) => normalizeHeaderKey(k) === alias);
    if (found && String(found[1] ?? '').trim() !== '') return found[1];
  }
  for (const alias of aliases) {
    const found = entries.find(([k]) => normalizeHeaderKey(k).includes(alias));
    if (found && String(found[1] ?? '').trim() !== '') return found[1];
  }
  return '';
}

/**
 * Đọc file BOM (Excel / CSV) của Lệnh sản xuất, hỗ trợ tiêu đề tiếng Việt có dấu / không dấu / tiếng Anh.
 */
export async function parseBOMImportExcel(file: File): Promise<BOMImportRow[]> {
  const buffer = await file.arrayBuffer();
  const wb = XLSX.read(buffer, { type: 'array' });
  const firstSheet = wb.Sheets[wb.SheetNames[0]];
  const matrix = XLSX.utils.sheet_to_json<unknown[]>(firstSheet, {
    header: 1,
    defval: '',
  });

  // Tự tìm dòng tiêu đề trong 10 dòng đầu tiên nếu có dòng tiêu đề phụ phía trên
  let headerRowIdx = 0;
  for (let i = 0; i < Math.min(10, matrix.length); i++) {
    const cells = (matrix[i] || []).map((c) => normalizeHeaderKey(String(c ?? '')));
    const hasCodeOrName = cells.some(
      (c) =>
        c.includes('ma_vt') ||
        c.includes('ma_vat_tu') ||
        c.includes('ten_vat_tu') ||
        c.includes('material_code') ||
        c.includes('material_name')
    );
    if (hasCodeOrName) {
      headerRowIdx = i;
      break;
    }
  }

  const rawRows = XLSX.utils.sheet_to_json<Record<string, unknown>>(firstSheet, {
    range: headerRowIdx,
    defval: '',
  });

  const rows: BOMImportRow[] = [];

  rawRows.forEach((r, idx) => {
    const materialCode = String(
      pickColumnValue(r, [
        'ma_vt',
        'ma_vat_tu',
        'material_code',
        'materialcode',
        'code',
        'ma_hang',
        'part_code',
      ])
    ).trim();

    const materialName = String(
      pickColumnValue(r, [
        'ten_vat_tu',
        'ten_vt',
        'ten_hang',
        'ten_chi_tiet',
        'material_name',
        'materialname',
        'name',
        'description',
      ])
    ).trim();

    const specification = String(
      pickColumnValue(r, [
        'quy_cach',
        'kich_thuoc',
        'thong_so',
        'spec',
        'specification',
        'size',
        'dimension',
      ])
    ).trim();

    const materialGrade = String(
      pickColumnValue(r, [
        'vat_lieu',
        'mac',
        'mac_thep',
        'chat_lieu',
        'material_grade',
        'materialgrade',
        'grade',
      ])
    ).trim();

    const thicknessRaw = pickColumnValue(r, ['day', 'do_day', 'day_mm', 'thickness']);
    const parsedThickness =
      parseThicknessNumber(thicknessRaw) ??
      parseThicknessNumber(specification) ??
      parseThicknessNumber(materialName);

    const unit =
      String(pickColumnValue(r, ['dvt', 'don_vi', 'don_vi_tinh', 'unit', 'uom'])).trim() || 'Tấm';

    const qtyRaw = pickColumnValue(r, [
      'sl_can',
      'so_luong_can',
      'so_luong',
      'sl',
      'dinh_muc',
      'required_qty',
      'requiredqty',
      'quantity',
      'qty',
    ]);
    const requiredQty = Math.max(0, parseNumberSafe(qtyRaw));
    const note = String(pickColumnValue(r, ['ghi_chu', 'note', 'notes'])).trim();

    if (!materialCode && !materialName) return;

    rows.push({
      rowIndex: idx + 1,
      materialCode: materialCode || `BOM-${idx + 1}`,
      materialName: materialName || materialCode || `Vật tư dòng ${idx + 1}`,
      specification,
      materialGrade,
      thickness: parsedThickness,
      unit,
      requiredQty: requiredQty > 0 ? requiredQty : 1,
      note: note || undefined,
    });
  });

  return rows;
}

/**
 * Xuất file Excel BOM mẫu để người dùng điền và import nhanh vào LSX.
 */
export function exportBOMSampleTemplate(moCode: string) {
  const sampleRows = [
    {
      MA_VT: 'TH-SS400-10',
      TEN_VAT_TU: 'Thép tấm cán nóng SS400 10x1500x6000',
      QUY_CACH: '10x1500x6000',
      VAT_LIEU: 'SS400',
      DAY: 10,
      DVT: 'Tấm',
      SL_CAN: 12,
      GHI_CHU: 'Gia công khung gầm chính',
    },
    {
      MA_VT: 'TH-Q355-8',
      TEN_VAT_TU: 'Thép tấm chịu lực Q355 8x1500x6000',
      QUY_CACH: '8x1500x6000',
      VAT_LIEU: 'Q355',
      DAY: 8,
      DVT: 'Tấm',
      SL_CAN: 20,
      GHI_CHU: 'Cần kiểm tra vật tư thay thế nếu thiếu',
    },
    {
      MA_VT: 'PK-DACBIET-01',
      TEN_VAT_TU: 'Xy lanh thủy lực chuyên dụng P250',
      QUY_CACH: 'D120x850',
      VAT_LIEU: 'Thép hợp kim',
      DAY: '',
      DVT: 'Bộ',
      SL_CAN: 4,
      GHI_CHU: 'Hàng đặt ngoài nếu kho không có',
    },
  ];

  const ws = XLSX.utils.json_to_sheet(sampleRows);
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, 'BOM_Mau');
  XLSX.writeFile(wb, `BOM_Mau_${moCode}.xlsx`);
}

function findDirectWarehouseMatches(
  materialCode: string,
  stockItems: WarehouseStockItem[]
): WarehouseStockItem[] {
  const rawUpper = materialCode.trim().toUpperCase();
  if (!rawUpper) return [];
  const exact = stockItems.filter((s) => s.materialCode.trim().toUpperCase() === rawUpper);
  if (exact.length > 0) return exact;

  const compactCode = rawUpper.replace(/[\s\-_./]+/g, '');
  if (compactCode.length < 3) return [];
  return stockItems.filter(
    (s) => s.materialCode.trim().toUpperCase().replace(/[\s\-_./]+/g, '') === compactCode
  );
}

function findExactSpecWarehouseMatches(
  row: BOMImportRow,
  stockItems: WarehouseStockItem[]
): WarehouseStockItem[] {
  const reqThickness =
    typeof row.thickness === 'number' && Number.isFinite(row.thickness)
      ? row.thickness
      : parseThicknessNumber(row.specification);
  const reqGrade = (row.materialGrade || '').trim().toUpperCase();
  if (!reqGrade && reqThickness === null) return [];

  const reqText = `${row.materialName} ${row.specification} ${row.materialGrade || ''}`;
  const reqGroup = findGradeGroup(reqText);
  const reqShape = detectShapeCategory(reqText);
  const reqDims = extractDimensionsFromText(`${row.specification} ${row.materialName}`);
  let reqPlane = getPlaneDimensions(reqDims, reqThickness);
  if (!reqPlane && row.length && row.width) {
    reqPlane = [Math.min(row.length, row.width), Math.max(row.length, row.width)];
  }

  return stockItems.filter((item) => {
    if (item.closingQty <= 0) return false;
    const candText = `${item.materialName} ${item.materialGrade} ${item.thicknessRaw}`;
    const candShape = detectShapeCategory(candText);
    if (reqShape && candShape && reqShape !== candShape) return false;

    const candThickness = item.thicknessNum ?? parseThicknessNumber(item.thicknessRaw);
    if (reqThickness !== null) {
      if (candThickness === null || candThickness !== reqThickness) return false;
    }

    const candGroup = findGradeGroup(candText);
    if (reqGrade) {
      const candGrade = (item.materialGrade || '').trim().toUpperCase();
      if (candGrade !== reqGrade && !(reqGroup !== -1 && candGroup === reqGroup)) {
        return false;
      }
    }

    if (reqPlane) {
      const candDims = extractDimensionsFromText(`${item.materialName} ${item.thicknessRaw}`);
      const candPlane = getPlaneDimensions(candDims, candThickness);
      if (candPlane && (candPlane[0] < reqPlane[0] || candPlane[1] < reqPlane[1])) {
        return false;
      }
    }
    return true;
  });
}

/**
 * Chuẩn hóa chuỗi PHVT ghi vào cột PHVT của file BOM gốc (dùng chung cho preview & writeback).
 */
export function formatPHVTPreviewText(
  item: Pick<
    BOMAnalyzedItem,
    | 'aiRecommendation'
    | 'userDecision'
    | 'directStockQty'
    | 'directWarehouses'
    | 'selectedSubstitute'
    | 'requiredQty'
    | 'unit'
    | 'phvtText'
  >
): string {
  if (item.phvtText && item.phvtText.trim()) {
    return item.phvtText.trim();
  }

  if (
    item.userDecision === 'CHAP_NHAN_CO_SAN' ||
    (item.userDecision === 'CHUA_DUYET' && item.aiRecommendation === 'CO_SAN')
  ) {
    const stockTag =
      item.directStockQty > 0
        ? `Tồn ${item.directStockQty} (${item.directWarehouses.join(', ') || 'Kho'})`
        : item.selectedSubstitute
        ? `${item.selectedSubstitute.materialCode} - Tồn ${item.selectedSubstitute.availableQty ?? 0}`
        : 'Đủ tồn kho';
    return `Có sẵn (${stockTag})`;
  }

  if (
    item.userDecision === 'CHAP_NHAN_TUONG_DUONG' ||
    (item.userDecision === 'CHUA_DUYET' && item.aiRecommendation === 'DE_XUAT_TUONG_DUONG')
  ) {
    const sub = item.selectedSubstitute;
    if (sub) {
      return `Đề xuất thay thế: ${sub.materialCode}${
        sub.thickness !== null && sub.thickness !== undefined ? ` (${sub.thickness}mm` : ' ('
      }${sub.materialGrade ? ` ${sub.materialGrade}` : ''}, Tồn ${sub.availableQty ?? 0} - ${
        sub.warehouse || 'Kho'
      })`;
    }
    return 'Đề xuất tương đương';
  }

  const shortage = Math.max(0, Math.round((item.requiredQty - item.directStockQty) * 100) / 100);
  return item.directStockQty > 0
    ? `Chờ mua (Kho còn ${item.directStockQty}, thiếu ${shortage})`
    : `Chờ mua (Cần ${item.requiredQty} ${item.unit}, tồn 0)`;
}

export interface AnalyzeBOMOptions {
  maxThicknessDiffMm?: number;
  maxSubstitutes?: number;
}

/**
 * AI phân tích từng dòng BOM đối chiếu với tồn kho Google Sheet.
 * Đưa ra 1 trong 3 đề xuất: CO_SAN | DE_XUAT_TUONG_DUONG (<= 0.5mm, tối đa 3 gợi ý) | CHO_MUA.
 * AI CHỈ ĐỀ XUẤT — userDecision luôn mặc định là 'CHUA_DUYET'.
 */
export function analyzeBOMAgainstWarehouse(
  bomRows: BOMImportRow[],
  stockItems: WarehouseStockItem[],
  options?: AnalyzeBOMOptions
): BOMAnalyzedItem[] {
  const maxThicknessDiffMm = options?.maxThicknessDiffMm ?? 0.5;
  const maxSubstitutes = options?.maxSubstitutes ?? 3;

  return bomRows.map((row, idx) => {
    const codeMatches = findDirectWarehouseMatches(row.materialCode, stockItems);
    const specMatches =
      codeMatches.length === 0 ? findExactSpecWarehouseMatches(row, stockItems) : [];
    const directMatches = codeMatches.length > 0 ? codeMatches : specMatches;

    const directStockQty =
      Math.round(directMatches.reduce((sum, m) => sum + (m.closingQty || 0), 0) * 100) / 100;
    const directStockWeight =
      Math.round(directMatches.reduce((sum, m) => sum + (m.closingWeight || 0), 0) * 100) / 100;
    const directWarehouses = Array.from(
      new Set(directMatches.map((m) => m.warehouse).filter(Boolean))
    );

    const hasSufficientDirectStock = directMatches.length > 0 && directStockQty >= row.requiredQty;

    if (hasSufficientDirectStock) {
      const baseItem: BOMAnalyzedItem = {
        ...row,
        id: `bom-ai-${row.rowIndex}-${idx}`,
        aiRecommendation: 'CO_SAN',
        aiReason:
          codeMatches.length > 0
            ? `Đủ tồn kho theo mã (${directStockQty} ${row.unit} >= ${row.requiredQty} ${row.unit} tại ${
                directWarehouses.join(', ') || 'Kho'
              }).`
            : `Đủ tồn kho đúng mác & độ dày (${directStockQty} >= ${row.requiredQty} với mã kho ${
                specMatches[0]?.materialCode || ''
              } tại ${directWarehouses.join(', ') || 'Kho'}).`,
        directStockQty,
        directStockWeight,
        directWarehouses,
        directStockMatches: directMatches,
        substituteCandidates: [],
        selectedSubstitute:
          codeMatches.length === 0 && specMatches[0]
            ? {
                materialCode: specMatches[0].materialCode,
                materialName: specMatches[0].materialName,
                materialGrade: specMatches[0].materialGrade,
                thickness: specMatches[0].thicknessNum,
                warehouse: specMatches[0].warehouse,
                availableQty: specMatches[0].closingQty,
                availableWeight: specMatches[0].closingWeight,
                reason: 'Khớp đúng vật liệu & độ dày trong kho',
                aiConfidence: 98,
                isAISuggested: true,
              }
            : undefined,
        userDecision: 'CHUA_DUYET',
        confirmationStatus: 'CHO_XAC_NHAN',
      };
      return {
        ...baseItem,
        phvtText: formatPHVTPreviewText(baseItem),
      };
    }

    const substituteCandidates = suggestSubstituteMaterials(
      {
        materialCode: row.materialCode,
        materialName: row.materialName,
        specification: row.specification,
        materialGrade: row.materialGrade,
        thickness: row.thickness,
        length: row.length,
        width: row.width,
        requiredQty: row.requiredQty,
      },
      stockItems,
      {
        maxThicknessDiffMm,
        requireMaterialMatchWhenSpecified: true,
        maxResults: maxSubstitutes,
      }
    );

    if (substituteCandidates.length > 0) {
      const top = substituteCandidates[0];
      const prefix =
        directStockQty > 0
          ? `Mã/quy cách gốc chỉ còn ${directStockQty}/${row.requiredQty} ${row.unit}. `
          : 'Không đủ tồn kho trực tiếp. ';
      const baseItem: BOMAnalyzedItem = {
        ...row,
        id: `bom-ai-${row.rowIndex}-${idx}`,
        aiRecommendation: 'DE_XUAT_TUONG_DUONG',
        aiReason: `${prefix}AI tìm thấy ${substituteCandidates.length} gợi ý tương đương (chênh lệch <= ${maxThicknessDiffMm}mm, ưu tiên ${top.materialCode} - ${top.aiConfidence ?? 0}%).`,
        directStockQty,
        directStockWeight,
        directWarehouses,
        directStockMatches: directMatches,
        substituteCandidates,
        selectedSubstitute: top,
        userDecision: 'CHUA_DUYET',
        confirmationStatus: 'CHO_XAC_NHAN',
      };
      return {
        ...baseItem,
        phvtText: formatPHVTPreviewText(baseItem),
      };
    }

    const shortage = Math.max(0, Math.round((row.requiredQty - directStockQty) * 100) / 100);
    const baseItem: BOMAnalyzedItem = {
      ...row,
      id: `bom-ai-${row.rowIndex}-${idx}`,
      aiRecommendation: 'CHO_MUA',
      aiReason:
        stockItems.length === 0
          ? 'Chưa tải được dữ liệu tồn kho Google Sheet; đề xuất Chờ mua hoặc làm mới kho để phân tích lại.'
          : directStockQty > 0
          ? `Kho hiện còn ${directStockQty} ${row.unit} (thiếu ${shortage} ${row.unit}) và không có vật tư tương đương (<= ${maxThicknessDiffMm}mm) -> Đề xuất Chờ mua.`
          : `Không có sẵn trong kho và không tìm thấy vật tư tương đương cùng nhóm mác (chênh lệch <= ${maxThicknessDiffMm}mm) -> Đề xuất Chờ mua.`,
      directStockQty,
      directStockWeight,
      directWarehouses,
      directStockMatches: directMatches,
      substituteCandidates: [],
      selectedSubstitute: undefined,
      userDecision: 'CHUA_DUYET',
      confirmationStatus: 'CHO_XAC_NHAN',
    };
    return {
      ...baseItem,
      phvtText: formatPHVTPreviewText(baseItem),
    };
  });
}

const BOM_RECOMMENDATION_LABELS: Record<BOMAnalyzedItem['aiRecommendation'], string> = {
  CO_SAN: 'Có sẵn tồn kho',
  DE_XUAT_TUONG_DUONG: 'Đề xuất tương đương',
  CHO_MUA: 'Chờ mua',
};

const BOM_DECISION_LABELS: Record<BOMAnalyzedItem['userDecision'], string> = {
  CHUA_DUYET: 'Chưa chọn (AI chỉ đề xuất)',
  CHAP_NHAN_CO_SAN: 'Dùng tồn kho',
  CHAP_NHAN_TUONG_DUONG: 'Chấp nhận tương đương',
  CHUYEN_CHO_MUA: 'Chờ mua',
};

/**
 * Xuất kết quả phân tích BOM & đề xuất AI ra file Excel để gửi Kỹ thuật / Khách hàng xác nhận.
 */
export function exportBOMAnalysisToExcel(moCode: string, items: BOMAnalyzedItem[]) {
  const rows = items.map((item, idx) => ({
    STT: idx + 1,
    ID_DONG: item.id,
    MA_LSX: moCode,
    MA_VT: item.materialCode,
    TEN_VAT_TU: item.materialName,
    QUY_CACH: item.specification,
    VAT_LIEU: item.materialGrade,
    DAY_MM: item.thickness ?? '',
    DVT: item.unit,
    SL_CAN: item.requiredQty,
    TON_KHO_MA_GOC: item.directStockQty,
    KHO_CHUA_MA_GOC: item.directWarehouses.join(', '),
    AI_DE_XUAT: BOM_RECOMMENDATION_LABELS[item.aiRecommendation],
    QUYET_DINH_NGUOI_DUNG: BOM_DECISION_LABELS[item.userDecision],
    MA_VT_DE_XUAT_THAY_THE: item.selectedSubstitute?.materialCode || '',
    TEN_VT_DE_XUAT: item.selectedSubstitute?.materialName || '',
    TON_KHO_VT_DE_XUAT: item.selectedSubstitute?.availableQty ?? '',
    KHO_VT_DE_XUAT: item.selectedSubstitute?.warehouse || '',
    LY_DO_DE_XUAT: item.selectedSubstitute?.reason || item.aiReason,
    KET_QUA_XAC_NHAN: item.confirmationStatus || 'CHO_XAC_NHAN',
    NGUOI_XAC_NHAN: item.confirmedBy || '',
    GHI_CHU_XAC_NHAN: item.confirmationNote || '',
  }));

  const ws = XLSX.utils.json_to_sheet(rows);
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, 'AI_DeXuat_BOM');
  XLSX.writeFile(wb, `AI_DeXuat_BOM_${moCode}.xlsx`);
}
