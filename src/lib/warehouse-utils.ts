import * as XLSX from 'xlsx';
import {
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
  ['SS400', 'CT3', 'A36', 'Q235', 'S235', 'SPHC'],
  ['Q345', 'Q355', 'SM490', 'S355', 'A572', 'SS490'],
  ['SUS304', '304', 'INOX304', 'INOX 304', 'AISI304'],
  ['SUS316', '316', '316L', 'INOX316', 'INOX 316'],
  ['5083', 'AL5083', 'NHOM 5083', 'AA5083'],
  ['C45', 'S45C', '1045'],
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

/**
 * AI đề xuất vật tư thay thế dựa trên quy cách, mác vật liệu, độ dày và tồn kho hiện tại.
 * CHỈ ĐỀ XUẤT, KHÔNG TỰ ĐỘNG QUYẾT ĐỊNH THAY THẾ.
 */
export function suggestSubstituteMaterials(
  target: {
    materialCode: string;
    materialName: string;
    specification: string;
    materialGrade?: string;
    thickness?: number | null;
    requiredQty: number;
  },
  stockItems: WarehouseStockItem[]
): MaterialSubstituteProposal[] {
  const reqText = `${target.materialName} ${target.specification} ${target.materialGrade || ''}`;
  const reqGroup = findGradeGroup(reqText);
  const reqThickness =
    typeof target.thickness === 'number'
      ? target.thickness
      : parseThicknessNumber(target.specification);
  const targetCodeUpper = target.materialCode.trim().toUpperCase();
  const reqLower = reqText.toLowerCase();

  const scored: Array<{ score: number; proposal: MaterialSubstituteProposal }> = [];

  for (const item of stockItems) {
    if (item.closingQty <= 0) continue;
    if (item.materialCode.trim().toUpperCase() === targetCodeUpper) continue;

    let score = 0;
    const reasons: string[] = [];

    const candText = `${item.materialName} ${item.materialGrade} ${item.thicknessRaw}`;
    const candGroup = findGradeGroup(candText);

    // 1. Khớp mác vật liệu hoặc nhóm mác tương đương
    if (
      target.materialGrade &&
      item.materialGrade &&
      item.materialGrade.trim().toUpperCase() === target.materialGrade.trim().toUpperCase()
    ) {
      score += 45;
      reasons.push(`Cùng mác vật liệu ${item.materialGrade}`);
    } else if (reqGroup !== -1 && candGroup === reqGroup) {
      score += 38;
      reasons.push(`Mác tương đương (${item.materialGrade || 'cùng nhóm cơ tính'})`);
    }

    // 2. Độ dày (bằng hoặc dày hơn tối đa +50%)
    if (reqThickness !== null && item.thicknessNum !== null) {
      if (item.thicknessNum === reqThickness) {
        score += 30;
        reasons.push(`Đúng độ dày ${item.thicknessNum}mm`);
      } else if (item.thicknessNum > reqThickness && item.thicknessNum <= reqThickness * 1.5) {
        score += 20;
        reasons.push(`Dày hơn (${item.thicknessNum}mm vs ${reqThickness}mm, đảm bảo chịu lực)`);
      } else if (item.thicknessNum >= reqThickness * 0.85 && item.thicknessNum < reqThickness) {
        score += 8;
        reasons.push(`Độ dày tiệm cận (${item.thicknessNum}mm, cần KT thẩm định)`);
      }
    }

    // 3. Khớp chủng loại / hình dạng (tấm, ống, hộp, hình...)
    const candLower = candText.toLowerCase();
    const matchedShape = SHAPE_KEYWORDS.find(
      (kw) => reqLower.includes(kw) && candLower.includes(kw)
    );
    if (matchedShape) {
      score += 12;
      reasons.push(`Cùng dạng "${matchedShape}"`);
    }

    // 4. Đáp ứng số lượng tồn kho
    if (item.closingQty >= target.requiredQty) {
      score += 15;
      reasons.push(`Đủ tồn kho (${item.closingQty} tại ${item.warehouse || 'Kho'})`);
    } else {
      score += 5;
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
          thickness: item.thicknessNum,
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
    .slice(0, 5)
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
