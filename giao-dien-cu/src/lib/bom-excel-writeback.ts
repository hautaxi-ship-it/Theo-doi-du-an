import * as XLSX from 'xlsx';
import type { BOMAnalyzedItem, BOMImportRow } from '@/types';
import {
  formatPHVTPreviewText,
  normalizeWarehouseSearchText,
  parseNumberSafe,
  parseThicknessNumber,
} from '@/lib/warehouse-utils';

// Kiểu tối thiểu cho Browser File System Access API (Chrome / Edge desktop)
export interface BrowserFileSystemWritable {
  write: (data: Blob | BufferSource | string) => Promise<void>;
  close: () => Promise<void>;
  abort: () => Promise<void>;
}

export interface BrowserFileSystemFileHandle {
  name: string;
  getFile: () => Promise<File>;
  createWritable: () => Promise<BrowserFileSystemWritable>;
  queryPermission?: (desc: { mode: 'read' | 'readwrite' }) => Promise<'granted' | 'denied' | 'prompt'>;
  requestPermission?: (desc: { mode: 'read' | 'readwrite' }) => Promise<'granted' | 'denied' | 'prompt'>;
}

export interface BOMParsedWorkbookContext {
  fileName: string;
  originalBuffer: ArrayBuffer;
  fileHandle: BrowserFileSystemFileHandle | null;
  sheetName: string;
  headerRowIndex: number;
  phvtColIndex: number;
  phvtHeaderCreated: boolean;
  existingPhvtColLabel: string;
  rows: BOMImportRow[];
  skippedAssemblyCount: number;
}

export interface WritePHVTResult {
  success: boolean;
  mode: 'OVERWRITE_ORIGINAL' | 'DOWNLOAD_COPY';
  backupCreated: boolean;
  backupFileName?: string;
  outputFileName: string;
  writtenCount: number;
  message: string;
  errorType?: 'FILE_LOCKED' | 'PERMISSION_DENIED' | 'NOT_FOUND' | 'WRITE_FAILED';
  fallbackBlob?: Blob;
}

interface DetectedBOMColumns {
  headerTopRow: number;
  headerBottomRow: number;
  dataStartRow: number;
  materialCodeCol: number;
  partCodeCol: number;
  materialNameCol: number;
  partNameCol: number;
  gradeCol: number;
  lengthCol: number;
  widthCol: number;
  thicknessCol: number;
  profileCol: number;
  dnCol: number;
  dtCol: number;
  specCol: number;
  unitCol: number;
  qtyCol: number;
  qtyFallbackCol: number;
  noteCol: number;
  phvtCol: number;
  phvtHeaderRow: number;
  lastHeaderCol: number;
}

function normCell(val: unknown): string {
  return normalizeWarehouseSearchText(String(val ?? ''))
    .replace(/\r?\n+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function findColumnMatches(
  matrix: unknown[][],
  topRow: number,
  bottomRow: number,
  predicate: (text: string, col: number) => boolean
): number[] {
  const maxCols = matrix
    .slice(topRow, bottomRow + 1)
    .reduce((max, r) => Math.max(max, Array.isArray(r) ? r.length : 0), 0);

  const cols: number[] = [];
  for (let c = 0; c < maxCols; c++) {
    let hit = false;
    for (let r = topRow; r <= bottomRow; r++) {
      const txt = normCell(matrix[r]?.[c]);
      if (txt && predicate(txt, c)) {
        hit = true;
        break;
      }
    }
    if (hit) cols.push(c);
  }
  return cols;
}

function pickNearestAfter(candidates: number[], minCol: number, maxCol: number): number {
  const filtered = candidates.filter((c) => c >= minCol && c <= maxCol);
  return filtered.length > 0 ? filtered[0] : -1;
}

function pickLastInRange(candidates: number[], minCol: number, maxCol: number): number {
  const filtered = candidates.filter((c) => c >= minCol && c <= maxCol);
  return filtered.length > 0 ? filtered[filtered.length - 1] : -1;
}

function detectBOMHeaderLayout(matrix: unknown[][]): DetectedBOMColumns | null {
  const scanLimit = Math.min(20, matrix.length);
  let anchorRow = -1;

  // Tìm dòng chứa tiêu đề cột vật tư / chi tiết (hỗ trợ tiêu đề gộp 2-4 dòng như QT.KTCN.KTSP/05-BM04)
  for (let r = 0; r < scanLimit; r++) {
    const row = matrix[r];
    if (!Array.isArray(row)) continue;
    const normalized = row.map((c) => normCell(c));
    const hasCode = normalized.some(
      (t) =>
        t === 'ma vat tu' ||
        t === 'ma vt' ||
        t === 'ma so chi tiet' ||
        t === 'material code'
    );
    const hasName = normalized.some(
      (t) =>
        t === 'ten vat tu' ||
        t === 'ten vt' ||
        t === 'ten chi tiet' ||
        t === 'material name'
    );
    const hasGrade = normalized.some((t) => t === 'vat lieu' || t === 'material grade');
    if ((hasCode && hasName) || (hasCode && hasGrade) || (hasName && hasGrade)) {
      anchorRow = r;
      break;
    }
  }

  if (anchorRow === -1) return null;

  // Mở rộng vùng tiêu đề lên trên (nếu PHVT/Vật liệu nằm ở dòng cha) và xuống dưới (Dài/Rộng/Dày/SL/ĐH)
  let headerTopRow = anchorRow;
  for (let r = Math.max(0, anchorRow - 2); r < anchorRow; r++) {
    const row = matrix[r];
    if (!Array.isArray(row)) continue;
    const hasParentHeader = row.some((c) => {
      const t = normCell(c);
      return (
        t === 'phvt' ||
        t.includes('stt') ||
        t === 'vat lieu' ||
        t === 'so luong' ||
        t.includes('quy cach')
      );
    });
    if (hasParentHeader) {
      headerTopRow = r;
      break;
    }
  }

  let headerBottomRow = anchorRow;
  for (let r = anchorRow + 1; r < Math.min(matrix.length, anchorRow + 4); r++) {
    const row = matrix[r];
    if (!Array.isArray(row)) continue;
    const normalized = row.map((c) => normCell(c));
    const looksLikeSubHeader = normalized.some(
      (t) =>
        t === 'dai' ||
        t === 'rong' ||
        t === 'day' ||
        t === 'cao' ||
        t === 'dn' ||
        t === 'dt' ||
        t === 'sl/dh' ||
        t === 'sl/bo' ||
        t === 'lan ban hanh' ||
        t === 'ten vat tu' ||
        t === 'yeu cau' ||
        t === 'cat tam' ||
        t === 'laser'
    );
    if (looksLikeSubHeader) {
      headerBottomRow = r;
    }
  }

  // Xác định cột neo bên trái là "Mã vật tư" / "Mã số chi tiết" / "Vật liệu"
  const matCodeCols = findColumnMatches(matrix, headerTopRow, headerBottomRow, (t) =>
    t === 'ma vat tu' || t === 'ma vt' || t === 'material code' || t === 'part code'
  );
  const partCodeCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'ma so chi tiet' || t === 'ma chi tiet'
  );
  const matNameCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'ten vat tu' || t === 'ten vt' || t === 'material name'
  );
  const partNameCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'ten chi tiet'
  );

  const materialCodeCol = matCodeCols[0] ?? -1;
  const partCodeCol = partCodeCols[0] ?? -1;
  const materialNameCol = matNameCols[0] ?? -1;
  const partNameCol = partNameCols[0] ?? -1;

  const minMaterialZoneCol = Math.max(
    0,
    ...[materialCodeCol, partCodeCol, materialNameCol, partNameCol].filter((c) => c >= 0)
  );

  // Tìm cột Vật liệu (nằm sau vùng mã/tên nếu có, và bỏ qua cột Vật liệu ở khu sản phẩm/phụ)
  const gradeCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'vat lieu' || t === 'mac thep' || t === 'grade' || t === 'material grade'
  );
  const gradeCol =
    pickNearestAfter(gradeCols, Math.max(0, partCodeCol), 1000) !== -1
      ? pickNearestAfter(gradeCols, Math.max(0, partCodeCol), 1000)
      : gradeCols[0] ?? -1;

  // Tìm cột PHVT
  const phvtCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) =>
      t === 'phvt' ||
      t === 'phan hoi vat tu' ||
      t === 'phan hoi vt' ||
      t === 'ket qua phvt'
  );
  const phvtCol = phvtCols[0] ?? -1;

  // Tìm vùng Số lượng BOM (nằm sau vùng vật tư/vật liệu, và TRƯỚC cột PHVT nếu có)
  const upperBoundCol = phvtCol !== -1 ? phvtCol - 1 : 9999;
  const searchAfterCol = Math.max(minMaterialZoneCol, gradeCol, 0);

  const sldhCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'sl/dh' || t === 'sl_dh' || t === 'sl can' || t === 'so luong can'
  );
  const slboCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'sl/bo' || t === 'so luong' || t === 'qty' || t === 'quantity' || t === 'sl'
  );

  let qtyCol = pickNearestAfter(sldhCols, searchAfterCol, upperBoundCol);
  const qtyFallbackCol = pickNearestAfter(slboCols, searchAfterCol, upperBoundCol);
  if (qtyCol === -1) qtyCol = qtyFallbackCol;

  const qtyBoundaryCol = qtyCol !== -1 ? qtyCol : upperBoundCol;

  // Vùng Quy cách (Dài, Rộng, Dày, Hình/Hộp, Dn, Dt) nằm sau mã/tên/vật liệu và TRƯỚC Số lượng!
  // Lưu ý mẫu TBNN.819-10 có 2 cụm: "Quy cách chi tiết" (Dài, Rộng, Cao) và "Quy cách trải phôi" (Dài, Rộng, Dày) -> ưu tiên cụm gần SL nhất (cụm trải phôi có cột Dày)
  const dimMinCol = gradeCol !== -1 ? gradeCol : minMaterialZoneCol;

  const thicknessCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'day' || t === 'do day' || t === 'day (mm)' || t === 'thickness'
  );
  const thicknessCol = pickLastInRange(thicknessCols, dimMinCol, qtyBoundaryCol);

  const dimClusterStart = thicknessCol !== -1 ? Math.max(dimMinCol, thicknessCol - 3) : dimMinCol;

  const lengthCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'dai' || t === 'chieu dai' || t === 'length'
  );
  const lengthCol =
    pickLastInRange(lengthCols, dimClusterStart, qtyBoundaryCol) !== -1
      ? pickLastInRange(lengthCols, dimClusterStart, qtyBoundaryCol)
      : pickLastInRange(lengthCols, dimMinCol, qtyBoundaryCol);

  const widthCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'rong' || t === 'chieu rong' || t === 'width'
  );
  const widthCol =
    pickLastInRange(widthCols, dimClusterStart, qtyBoundaryCol) !== -1
      ? pickLastInRange(widthCols, dimClusterStart, qtyBoundaryCol)
      : pickLastInRange(widthCols, dimMinCol, qtyBoundaryCol);

  const profileCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'hinh/ hop' || t === 'hinh/hop' || t === 'hinh hop'
  );
  const profileCol = pickLastInRange(profileCols, dimMinCol, qtyBoundaryCol);

  const dnCols = findColumnMatches(matrix, headerTopRow, headerBottomRow, (t) => t === 'dn');
  const dnCol = pickLastInRange(dnCols, dimMinCol, qtyBoundaryCol);

  const dtCols = findColumnMatches(matrix, headerTopRow, headerBottomRow, (t) => t === 'dt');
  const dtCol = pickLastInRange(dtCols, dimMinCol, qtyBoundaryCol);

  const specCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'quy cach' || t === 'thong so' || t === 'spec' || t === 'specification'
  );
  const specCol = pickNearestAfter(specCols, dimMinCol, qtyBoundaryCol);

  const unitCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'dvt' || t === 'don vi tinh' || t === 'don vi' || t === 'unit'
  );
  const unitCol = pickNearestAfter(unitCols, dimMinCol, upperBoundCol);

  const noteCols = findColumnMatches(
    matrix,
    headerTopRow,
    headerBottomRow,
    (t) => t === 'ghi chu ky thuat' || t === 'ghi chu' || t === 'note'
  );
  const noteCol = pickNearestAfter(noteCols, qtyBoundaryCol, upperBoundCol);

  // Kiểm tra dòng đánh số cột dạng [1, 2, 3, ...] ngay dưới tiêu đề
  let dataStartRow = headerBottomRow + 1;
  if (dataStartRow < matrix.length && Array.isArray(matrix[dataStartRow])) {
    const candidateRow = matrix[dataStartRow] as unknown[];
    const numericCells = candidateRow.filter((v) => {
      const n = Number(v);
      return v !== '' && Number.isInteger(n) && n >= 1 && n <= 200;
    });
    if (numericCells.length >= 6) {
      dataStartRow += 1;
    }
  }

  let phvtHeaderRow = headerTopRow;
  if (phvtCol !== -1) {
    for (let r = headerTopRow; r <= headerBottomRow; r++) {
      if (normCell(matrix[r]?.[phvtCol]).includes('phvt')) {
        phvtHeaderRow = r;
        break;
      }
    }
  }

  let lastHeaderCol = 0;
  for (let r = headerTopRow; r <= headerBottomRow; r++) {
    const row = matrix[r];
    if (!Array.isArray(row)) continue;
    for (let c = row.length - 1; c >= 0; c--) {
      if (String(row[c] ?? '').trim() !== '') {
        lastHeaderCol = Math.max(lastHeaderCol, c);
        break;
      }
    }
  }

  return {
    headerTopRow,
    headerBottomRow,
    dataStartRow,
    materialCodeCol,
    partCodeCol,
    materialNameCol,
    partNameCol,
    gradeCol,
    lengthCol,
    widthCol,
    thicknessCol,
    profileCol,
    dnCol,
    dtCol,
    specCol,
    unitCol,
    qtyCol,
    qtyFallbackCol,
    noteCol,
    phvtCol,
    phvtHeaderRow,
    lastHeaderCol,
  };
}

function buildSpecificationText(parts: {
  rawSpec: string;
  length: number | null;
  width: number | null;
  thickness: number | null;
  profile: string;
  dn: string;
  dt: string;
}): string {
  if (parts.rawSpec) return parts.rawSpec;

  const chunks: string[] = [];
  if (parts.profile) {
    chunks.push(parts.profile);
  }
  if (parts.dn) {
    chunks.push(parts.dt ? `Ø${parts.dn}/${parts.dt}` : `Ø${parts.dn}`);
  }
  const dims: string[] = [];
  if (parts.length !== null) dims.push(`Dài ${parts.length}`);
  if (parts.width !== null) dims.push(`Rộng ${parts.width}`);
  if (parts.thickness !== null) dims.push(`Dày ${parts.thickness}`);
  if (dims.length > 0) chunks.push(dims.join(' x '));

  return chunks.join(' • ');
}

function parseRowsFromMatrix(
  matrix: unknown[][],
  layout: DetectedBOMColumns
): { rows: BOMImportRow[]; skippedAssemblyCount: number } {
  const rows: BOMImportRow[] = [];
  let skippedAssemblyCount = 0;

  for (let r = layout.dataStartRow; r < matrix.length; r++) {
    const row = matrix[r];
    if (!Array.isArray(row)) continue;

    const firstCellNorm = normCell(row[0]);
    if (
      firstCellNorm === 'tong' ||
      firstCellNorm === 'tong cong' ||
      firstCellNorm === 'cong' ||
      normCell(row[1]) === 'tong'
    ) {
      break;
    }

    const matCode =
      layout.materialCodeCol >= 0 ? String(row[layout.materialCodeCol] ?? '').trim() : '';
    const partCode =
      layout.partCodeCol >= 0 ? String(row[layout.partCodeCol] ?? '').trim() : '';
    const matName =
      layout.materialNameCol >= 0 ? String(row[layout.materialNameCol] ?? '').trim() : '';
    const partName =
      layout.partNameCol >= 0 ? String(row[layout.partNameCol] ?? '').trim() : '';

    const materialGrade =
      layout.gradeCol >= 0 ? String(row[layout.gradeCol] ?? '').trim() : '';

    const length =
      layout.lengthCol >= 0 ? parseThicknessNumber(row[layout.lengthCol]) : null;
    const width =
      layout.widthCol >= 0 ? parseThicknessNumber(row[layout.widthCol]) : null;
    const rawSpec =
      layout.specCol >= 0 ? String(row[layout.specCol] ?? '').trim() : '';
    const profile =
      layout.profileCol >= 0 ? String(row[layout.profileCol] ?? '').trim() : '';
    const dn = layout.dnCol >= 0 ? String(row[layout.dnCol] ?? '').trim() : '';
    const dt = layout.dtCol >= 0 ? String(row[layout.dtCol] ?? '').trim() : '';

    const materialCode = matCode || partCode;
    const fallbackSpecLabel = [materialGrade, profile || (dn ? `Ø${dn}` : '')]
      .filter(Boolean)
      .join(' • ');
    const materialName = matName || partName || fallbackSpecLabel || materialCode;

    const thickness =
      (layout.thicknessCol >= 0 ? parseThicknessNumber(row[layout.thicknessCol]) : null) ??
      parseThicknessNumber(rawSpec) ??
      parseThicknessNumber(materialName);

    if (!materialCode && !materialName && !materialGrade && thickness === null && !profile) {
      continue;
    }

    const qtyMain = layout.qtyCol >= 0 ? parseNumberSafe(row[layout.qtyCol]) : 0;
    const qtyAlt =
      layout.qtyFallbackCol >= 0 ? parseNumberSafe(row[layout.qtyFallbackCol]) : 0;
    const requiredQty = qtyMain > 0 ? qtyMain : qtyAlt;

    const note = layout.noteCol >= 0 ? String(row[layout.noteCol] ?? '').trim() : '';
    const phvtExisting =
      layout.phvtCol >= 0 ? String(row[layout.phvtCol] ?? '').trim() : '';

    // Loại bỏ dòng cụm/nhóm cha trong cấu trúc cây BOM (không có vật liệu/kích thước/mã VT và có dòng con bên dưới)
    const nextRowStt = String(matrix[r + 1]?.[0] ?? '').trim();
    const curStt = String(row[0] ?? '').trim();
    const findBulletLevel = (rArr: unknown): number => {
      if (!Array.isArray(rArr)) return -1;
      return rArr.slice(2, 15).findIndex((c) => String(c ?? '').trim() === '•');
    };
    const curLvl = findBulletLevel(row);
    const nextLvl = findBulletLevel(matrix[r + 1]);
    const hasDeeperChild =
      (Boolean(curStt) && Boolean(nextRowStt) && nextRowStt.startsWith(`${curStt}.`)) ||
      (curLvl >= 0 && nextLvl > curLvl);

    const isParentNodeByTree =
      hasDeeperChild &&
      !materialGrade &&
      thickness === null &&
      length === null &&
      width === null &&
      !matCode &&
      !normCell(note).includes('mua ngoai');

    if (isParentNodeByTree) {
      skippedAssemblyCount += 1;
      continue;
    }

    if (requiredQty <= 0 && !materialGrade && thickness === null && !matCode) {
      continue;
    }

    const unit =
      (layout.unitCol >= 0 ? String(row[layout.unitCol] ?? '').trim() : '') ||
      (thickness !== null || materialGrade ? 'Chi tiết' : 'Cái');

    const specification = buildSpecificationText({
      rawSpec,
      length,
      width,
      thickness,
      profile,
      dn,
      dt,
    });

    rows.push({
      rowIndex: r + 1,
      excelRowIndex: r,
      materialCode: materialCode || `BOM-${r + 1}`,
      materialName: materialName || materialCode || `Dòng ${r + 1}`,
      specification,
      materialGrade,
      length,
      width,
      thickness,
      unit,
      requiredQty: requiredQty > 0 ? requiredQty : 1,
      phvtExisting: phvtExisting || undefined,
      note: note || undefined,
    });
  }

  return { rows, skippedAssemblyCount };
}

function scoreSheetCandidate(
  sheetName: string,
  matrix: unknown[][],
  layout: DetectedBOMColumns | null,
  parsedRowCount: number
): number {
  if (!layout) return -1;
  let score = 0;
  const normName = normCell(sheetName);
  if (
    normName.includes('tbnn') ||
    normName.includes('bom') ||
    normName.includes('dmvt') ||
    normName.includes('dinh muc')
  ) {
    score += 30;
  }
  if (normName.includes('danh muc') || normName.includes('tra cuu')) {
    score -= 20;
  }
  if (normName.includes('tam')) {
    score -= 10;
  }
  if (layout.phvtCol !== -1) score += 25;
  if (layout.qtyCol !== -1) score += 20;
  if (layout.gradeCol !== -1) score += 15;
  if (layout.thicknessCol !== -1 || layout.lengthCol !== -1) score += 15;
  score += Math.min(80, parsedRowCount);
  // Kiểm tra dòng đầu trang có tiêu đề ĐỊNH MỨC VẬT TƯ hay mã TBNN
  const topText = matrix
    .slice(0, 6)
    .map((r) => (Array.isArray(r) ? r.map(normCell).join(' ') : ''))
    .join(' ');
  if (topText.includes('dinh muc vat tu')) score += 20;
  if (topText.includes('tbnn')) score += 15;
  return score;
}

/**
 * Đọc file Excel BOM (hỗ trợ chuẩn TBNN.819-10 / QT.KTCN.KTSP/05-BM04 và BOM thông thường),
 * tự động chọn sheet chính, xác định đúng dòng bắt đầu dữ liệu và vị trí cột PHVT để ghi ngược.
 */
export async function parseBOMWorkbookForWriteback(
  file: File,
  fileHandle: BrowserFileSystemFileHandle | null = null
): Promise<BOMParsedWorkbookContext> {
  const originalBuffer = await file.arrayBuffer();
  const wb = XLSX.read(originalBuffer.slice(0), { type: 'array' });

  let bestSheetName = wb.SheetNames[0] || '';
  let bestScore = -999;
  let bestLayout: DetectedBOMColumns | null = null;
  let bestParsed: { rows: BOMImportRow[]; skippedAssemblyCount: number } = {
    rows: [],
    skippedAssemblyCount: 0,
  };

  for (let i = 0; i < wb.SheetNames.length; i++) {
    const sName = wb.SheetNames[i];
    const sheetMeta = wb.Workbook?.Sheets?.[i];
    if (sheetMeta?.Hidden) continue;

    const ws = wb.Sheets[sName];
    if (!ws) continue;

    const matrix = XLSX.utils.sheet_to_json<unknown[]>(ws, {
      header: 1,
      raw: true,
      defval: '',
    });

    const layout = detectBOMHeaderLayout(matrix);
    const parsed = layout ? parseRowsFromMatrix(matrix, layout) : { rows: [], skippedAssemblyCount: 0 };
    const score = scoreSheetCandidate(sName, matrix, layout, parsed.rows.length);

    if (score > bestScore) {
      bestScore = score;
      bestSheetName = sName;
      bestLayout = layout;
      bestParsed = parsed;
    }
  }

  if (!bestLayout) {
    throw new Error(
      'Không nhận diện được cấu trúc bảng BOM trong file Excel. Vui lòng kiểm tra sheet chính có các cột Mã vật tư / Tên vật tư / Vật liệu / Số lượng.'
    );
  }

  const phvtHeaderCreated = bestLayout.phvtCol === -1;
  const phvtColIndex =
    bestLayout.phvtCol !== -1 ? bestLayout.phvtCol : bestLayout.lastHeaderCol + 1;

  return {
    fileName: file.name,
    originalBuffer,
    fileHandle,
    sheetName: bestSheetName,
    headerRowIndex: bestLayout.phvtHeaderRow,
    phvtColIndex,
    phvtHeaderCreated,
    existingPhvtColLabel: phvtHeaderCreated ? 'PHVT (Tạo mới)' : 'PHVT',
    rows: bestParsed.rows,
    skippedAssemblyCount: bestParsed.skippedAssemblyCount,
  };
}

/**
 * Tạo nội dung chuỗi phản hồi vật tư ngắn gọn, chuẩn hóa để ghi vào cột PHVT trên file Excel gốc.
 */
export function formatPHVTWritebackText(item: BOMAnalyzedItem): string {
  return formatPHVTPreviewText(item);
}

function buildTimestampSuffix(): string {
  const now = new Date();
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${now.getFullYear()}${pad(now.getMonth() + 1)}${pad(now.getDate())}_${pad(
    now.getHours()
  )}${pad(now.getMinutes())}${pad(now.getSeconds())}`;
}

function splitFileNameExt(fileName: string): { base: string; ext: string } {
  const dot = fileName.lastIndexOf('.');
  if (dot <= 0) return { base: fileName, ext: 'xlsx' };
  return {
    base: fileName.slice(0, dot),
    ext: fileName.slice(dot + 1) || 'xlsx',
  };
}

function triggerBlobDownload(blob: Blob, fileName: string) {
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = fileName;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  setTimeout(() => URL.revokeObjectURL(url), 5000);
}

function classifyWriteError(err: unknown): {
  errorType: WritePHVTResult['errorType'];
  message: string;
} {
  const name = err instanceof Error ? err.name : '';
  const msg = err instanceof Error ? err.message.toLowerCase() : String(err).toLowerCase();

  if (
    name === 'NoModificationAllowedError' ||
    name === 'InvalidStateError' ||
    msg.includes('lock') ||
    msg.includes('ebusy') ||
    msg.includes('in use') ||
    msg.includes('another process')
  ) {
    return {
      errorType: 'FILE_LOCKED',
      message:
        'Không thể ghi vào file gốc vì file đang được mở trong Excel hoặc đang bị khóa bởi tiến trình khác. Vui lòng đóng file Excel và thử lại, hoặc tải file đã cập nhật bên dưới.',
    };
  }

  if (
    name === 'NotAllowedError' ||
    name === 'SecurityError' ||
    msg.includes('permission') ||
    msg.includes('read-only')
  ) {
    return {
      errorType: 'PERMISSION_DENIED',
      message:
        'Không có quyền ghi đè file gốc (trình duyệt chưa được cấp quyền ghi hoặc file đang ở chế độ Chỉ đọc / Read-only). Vui lòng cấp quyền ghi hoặc tải bản đã cập nhật.',
    };
  }

  if (name === 'NotFoundError') {
    return {
      errorType: 'NOT_FOUND',
      message: 'Không tìm thấy file gốc tại vị trí cũ (file có thể đã bị di chuyển hoặc đổi tên).',
    };
  }

  return {
    errorType: 'WRITE_FAILED',
    message: `Ghi file thất bại: ${err instanceof Error ? err.message : 'Lỗi không xác định'}.`,
  };
}

/**
 * Ghi ngược kết quả xác nhận vào cột PHVT của file Excel gốc.
 * - Tạo bản sao lưu (backup) file gốc trước khi ghi đè nếu bật tùy chọn.
 * - Nếu có Browser FileSystemFileHandle: ghi đè trực tiếp vào file gốc và xử lý lỗi khi file đang mở.
 * - Nếu không có FileHandle (upload chuẩn / trình duyệt không hỗ trợ): xuất file mới kèm giữ nguyên toàn bộ cấu trúc sheet gốc.
 */
export async function writePHVTToOriginalWorkbook(
  ctx: BOMParsedWorkbookContext,
  items: BOMAnalyzedItem[],
  options: { createBackup: boolean }
): Promise<WritePHVTResult> {
  const stamp = buildTimestampSuffix();
  const { base, ext } = splitFileNameExt(ctx.fileName);
  const safeWriteExt = ext.toLowerCase() === 'xls' ? 'xls' : 'xlsx';
  const backupFileName = `${base}_backup_${stamp}.${ext}`;

  // 1. Tạo bản sao lưu file gốc (không thay đổi nội dung gốc)
  let backupCreated = false;
  if (options.createBackup) {
    const backupBlob = new Blob([ctx.originalBuffer.slice(0)], {
      type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    });
    triggerBlobDownload(backupBlob, backupFileName);
    backupCreated = true;
  }

  // 2. Mở workbook gốc và ghi giá trị vào đúng tọa độ cột PHVT & dòng thực tế
  const wb = XLSX.read(ctx.originalBuffer.slice(0), {
    type: 'array',
    cellStyles: true,
    cellNF: true,
    cellDates: true,
  });
  const ws = wb.Sheets[ctx.sheetName];
  if (!ws) {
    return {
      success: false,
      mode: ctx.fileHandle ? 'OVERWRITE_ORIGINAL' : 'DOWNLOAD_COPY',
      backupCreated,
      backupFileName: backupCreated ? backupFileName : undefined,
      outputFileName: ctx.fileName,
      writtenCount: 0,
      errorType: 'WRITE_FAILED',
      message: `Không tìm thấy sheet "${ctx.sheetName}" trong workbook gốc.`,
    };
  }

  const ref = ws['!ref'] ? XLSX.utils.decode_range(ws['!ref']) : { s: { r: 0, c: 0 }, e: { r: 0, c: 0 } };
  let maxRow = ref.e.r;

  if (ctx.phvtHeaderCreated) {
    const hdrAddr = XLSX.utils.encode_cell({ r: ctx.headerRowIndex, c: ctx.phvtColIndex });
    ws[hdrAddr] = { t: 's', v: 'PHVT' };
    maxRow = Math.max(maxRow, ctx.headerRowIndex);
  }

  let writtenCount = 0;
  for (const item of items) {
    if (typeof item.excelRowIndex !== 'number') continue;
    const text = formatPHVTWritebackText(item);
    const addr = XLSX.utils.encode_cell({ r: item.excelRowIndex, c: ctx.phvtColIndex });
    ws[addr] = { t: 's', v: text };
    maxRow = Math.max(maxRow, item.excelRowIndex);
    writtenCount += 1;
  }

  ref.e.c = Math.max(ref.e.c, ctx.phvtColIndex);
  ref.e.r = maxRow;
  ws['!ref'] = XLSX.utils.encode_range(ref);

  if (!Array.isArray(ws['!cols'])) ws['!cols'] = [];
  ws['!cols'][ctx.phvtColIndex] = { wch: 44 };

  const outBytes = XLSX.write(wb, {
    type: 'array',
    bookType: safeWriteExt === 'xls' ? 'xls' : 'xlsx',
    cellStyles: true,
  }) as ArrayBuffer;

  const updatedBlob = new Blob([outBytes], {
    type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  });

  // 3. Nếu có FileSystemFileHandle -> ghi trực tiếp vào file gốc
  if (ctx.fileHandle) {
    try {
      if (ctx.fileHandle.queryPermission && ctx.fileHandle.requestPermission) {
        const perm = await ctx.fileHandle.queryPermission({ mode: 'readwrite' });
        if (perm !== 'granted') {
          const req = await ctx.fileHandle.requestPermission({ mode: 'readwrite' });
          if (req !== 'granted') {
            return {
              success: false,
              mode: 'OVERWRITE_ORIGINAL',
              backupCreated,
              backupFileName: backupCreated ? backupFileName : undefined,
              outputFileName: ctx.fileName,
              writtenCount: 0,
              errorType: 'PERMISSION_DENIED',
              message:
                'Bạn chưa cấp quyền ghi trực tiếp lên file gốc. Có thể tải xuống bản đã cập nhật cột PHVT bên dưới.',
              fallbackBlob: updatedBlob,
            };
          }
        }
      }

      const writable = await ctx.fileHandle.createWritable();
      try {
        await writable.write(updatedBlob);
        await writable.close();
      } catch (innerErr) {
        try {
          await writable.abort();
        } catch {
          // Bỏ qua lỗi khi abort stream
        }
        throw innerErr;
      }

      return {
        success: true,
        mode: 'OVERWRITE_ORIGINAL',
        backupCreated,
        backupFileName: backupCreated ? backupFileName : undefined,
        outputFileName: ctx.fileName,
        writtenCount,
        message: `Đã ghi thành công ${writtenCount} dòng vào cột PHVT của file gốc "${ctx.fileName}"${
          backupCreated ? ` (đã sao lưu bản gốc: "${backupFileName}")` : ''
        }.`,
      };
    } catch (err) {
      const classified = classifyWriteError(err);
      return {
        success: false,
        mode: 'OVERWRITE_ORIGINAL',
        backupCreated,
        backupFileName: backupCreated ? backupFileName : undefined,
        outputFileName: ctx.fileName,
        writtenCount: 0,
        errorType: classified.errorType,
        message: classified.message,
        fallbackBlob: updatedBlob,
      };
    }
  }

  // 4. Fallback tải xuống bản file gốc đã ghi cột PHVT (giữ nguyên toàn bộ sheet/dữ liệu gốc)
  const outputFileName = `${base}_PHVT_${stamp}.${safeWriteExt}`;
  triggerBlobDownload(updatedBlob, outputFileName);
  return {
    success: true,
    mode: 'DOWNLOAD_COPY',
    backupCreated,
    backupFileName: backupCreated ? backupFileName : undefined,
    outputFileName,
    writtenCount,
    message: `Đã ghi ${writtenCount} dòng vào cột PHVT và tải xuống file "${outputFileName}" (giữ nguyên toàn bộ cấu trúc file gốc)${
      backupCreated ? ` kèm bản sao lưu "${backupFileName}"` : ''
    }.`,
  };
}

/**
 * Kiểm tra trình duyệt có hỗ trợ File System Access API để ghi đè trực tiếp file gốc hay không.
 */
export function supportsDirectFileWriteBack(): boolean {
  return typeof window !== 'undefined' && 'showOpenFilePicker' in window;
}

/**
 * Mở hộp thoại chọn file gốc có hỗ trợ ghi trực tiếp (Chrome / Edge).
 */
export async function pickBOMExcelFileWithHandle(): Promise<{
  file: File;
  handle: BrowserFileSystemFileHandle;
} | null> {
  const win = window as unknown as {
    showOpenFilePicker?: (opts?: unknown) => Promise<BrowserFileSystemFileHandle[]>;
  };
  if (!win.showOpenFilePicker) return null;

  const handles = await win.showOpenFilePicker({
    multiple: false,
    types: [
      {
        description: 'Excel BOM (.xlsx, .xlsm, .xls)',
        accept: {
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': ['.xlsx'],
          'application/vnd.ms-excel.sheet.macroEnabled.12': ['.xlsm'],
          'application/vnd.ms-excel': ['.xls'],
        },
      },
    ],
  });
  const handle = handles?.[0];
  if (!handle) return null;
  const file = await handle.getFile();
  return { file, handle };
}

/**
 * Tạo file Excel BOM mẫu chuẩn TBNN.819-10 (QT.KTCN.KTSP/05-BM04) để thử nghiệm import và ghi ngược PHVT.
 */
export function exportTBNN81910SampleTemplate() {
  const aoa: unknown[][] = [
    ['CÔNG TY TNHH TẬP ĐOÀN CÔNG NGHIỆP TRƯỜNG HẢI', '', '', '', '', '', '', '', '', '', '', '', 'QT.KTCN.KTSP/05-BM04'],
    ['ĐỊNH MỨC VẬT TƯ ĐƠN HÀNG - MẪU TBNN.819-10', '', '', '', '', '', '', '', '', '', '', '', ''],
    ['STT', 'Mã vật tư', 'Tên vật tư', 'Vật liệu', 'Quy cách trải phôi (mm)', '', '', 'Hình/Hộp', 'Đơn vị tính', 'Số lượng', 'Ghi chú kỹ thuật', 'PHVT', 'XÁC NHẬN PHVT'],
    ['No', 'Mã vật tư', 'Tên vật tư', 'Vật liệu', 'Dài', 'Rộng', 'Dày', 'Hình/Hộp', 'ĐVT', 'SL/ĐH', 'Ghi chú', 'PHVT', 'XÁC NHẬN PHVT'],
    ['1.1.1', '8314002001', 'KHBD-01 - Thép tấm SS400', 'SS400', 120, 60, 2, '', 'Chi tiết', 2, 'Laser bv', '', ''],
    ['1.1.2', 'CLV-01-03', 'Tấm gân tăng cứng', 'SS400', 113, 50, 3, '', 'Chi tiết', 10, 'Laser bv - chấn', '', ''],
    ['1.1.3', 'KHBD-16', 'Bản mã chịu lực', 'Q355B', 292, 22, 18, '', 'Chi tiết', 4, 'Laser bv - phay', '', ''],
    ['1.1.4', 'PK-DACBIET-01', 'Xy lanh thủy lực P250', 'Thép hợp kim', '', '', '', 'D120x850', 'Bộ', 4, 'Mua ngoài', '', ''],
  ];

  const ws = XLSX.utils.aoa_to_sheet(aoa);
  ws['!merges'] = [
    { s: { r: 2, c: 4 }, e: { r: 2, c: 6 } }, // Quy cách trải phôi (mm) gộp 3 cột Dài, Rộng, Dày
  ];
  ws['!cols'] = [
    { wch: 10 },
    { wch: 16 },
    { wch: 28 },
    { wch: 14 },
    { wch: 10 },
    { wch: 10 },
    { wch: 10 },
    { wch: 14 },
    { wch: 12 },
    { wch: 10 },
    { wch: 22 },
    { wch: 40 },
    { wch: 16 },
  ];

  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, 'TBNN.819-10');
  XLSX.writeFile(wb, 'BOM_Mau_TBNN.819-10.xlsx');
}
