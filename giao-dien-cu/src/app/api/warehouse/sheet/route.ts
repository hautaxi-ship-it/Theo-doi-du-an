import { NextResponse } from 'next/server';
import * as XLSX from 'xlsx';
import {
  WAREHOUSE_SHEET_ID,
  WAREHOUSE_SHEET_NAME,
  parseNumberSafe,
  parseThicknessNumber,
} from '@/lib/warehouse-utils';
import type { WarehouseStockItem } from '@/types';

export const dynamic = 'force-dynamic';

function normalizeSheetName(name: string): string {
  return name.normalize('NFC').trim().toUpperCase();
}

function mapRowsToStockItems(rows: unknown[][]): WarehouseStockItem[] {
  const items: WarehouseStockItem[] = [];
  // Dữ liệu từ dòng 7 (0-based index 6)
  for (let i = 6; i < rows.length; i++) {
    const row = rows[i];
    if (!Array.isArray(row)) continue;

    // Cột: B (1), C (2), D (3), G (6), P (15), Q (16), R (17)
    const materialCode = String(row[1] ?? '').trim();
    const materialName = String(row[2] ?? '').trim();
    const materialGrade = String(row[3] ?? '').trim();
    const thicknessRaw = String(row[6] ?? '').trim();
    const closingQty = parseNumberSafe(row[15]);
    const closingWeight = parseNumberSafe(row[16]);
    const warehouse = String(row[17] ?? '').trim();

    if (!materialCode && !materialName) continue;

    items.push({
      id: `wh-${i + 1}-${materialCode || 'row'}`,
      rowNumber: i + 1,
      materialCode: materialCode || `ROW-${i + 1}`,
      materialName: materialName || '(Chưa có tên)',
      materialGrade,
      thicknessRaw,
      thicknessNum: parseThicknessNumber(row[6]),
      closingQty,
      closingWeight,
      warehouse: warehouse || 'Chưa phân kho',
    });
  }
  return items;
}

export async function GET() {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 15000);

  try {
    // Chỉ đọc (read-only) qua endpoint export xlsx của Google Sheets
    const exportUrl = `https://docs.google.com/spreadsheets/d/${WAREHOUSE_SHEET_ID}/export?format=xlsx`;
    const response = await fetch(exportUrl, {
      method: 'GET',
      cache: 'no-store',
      signal: controller.signal,
    });

    if (!response.ok) {
      const msg =
        response.status === 401 || response.status === 403
          ? 'Google Sheet đang ở chế độ riêng tư. Vui lòng chia sẻ Sheet ở chế độ "Bất kỳ ai có liên kết đều có thể xem (Viewer)".'
          : `Không thể đọc Google Sheet (HTTP ${response.status}).`;
      return NextResponse.json(
        {
          success: false,
          error: msg,
          items: [],
        },
        { status: response.status === 401 || response.status === 403 ? 403 : 502 }
      );
    }

    const contentType = response.headers.get('content-type') || '';
    if (contentType.includes('text/html')) {
      return NextResponse.json(
        {
          success: false,
          error:
            'Google Sheet yêu cầu đăng nhập hoặc chưa mở quyền xem công khai ("Anyone with the link - Viewer").',
          items: [],
        },
        { status: 403 }
      );
    }

    const arrayBuffer = await response.arrayBuffer();
    const workbook = XLSX.read(arrayBuffer, { type: 'array' });

    const targetNorm = normalizeSheetName(WAREHOUSE_SHEET_NAME);
    const matchedSheetName =
      workbook.SheetNames.find((s) => normalizeSheetName(s) === targetNorm) ||
      workbook.SheetNames.find((s) => normalizeSheetName(s).includes('TON CHI TIET')) ||
      workbook.SheetNames[0];

    if (!matchedSheetName) {
      return NextResponse.json(
        {
          success: false,
          error: `Không tìm thấy sheet "${WAREHOUSE_SHEET_NAME}" trong Google Sheet.`,
          items: [],
        },
        { status: 404 }
      );
    }

    const worksheet = workbook.Sheets[matchedSheetName];
    const rows = XLSX.utils.sheet_to_json<unknown[]>(worksheet, {
      header: 1,
      raw: true,
      defval: '',
    });

    const items = mapRowsToStockItems(rows);

    return NextResponse.json({
      success: true,
      sheetId: WAREHOUSE_SHEET_ID,
      sheetName: matchedSheetName,
      fetchedAt: new Date().toISOString(),
      totalRows: items.length,
      items,
    });
  } catch (err) {
    const isAbort = err instanceof Error && err.name === 'AbortError';
    const message = isAbort
      ? 'Hết thời gian kết nối tới Google Sheet (timeout 15s). Vui lòng thử lại.'
      : err instanceof Error
      ? `Lỗi kết nối Google Sheet: ${err.message}`
      : 'Không thể kết nối Google Sheet.';

    return NextResponse.json(
      {
        success: false,
        error: message,
        items: [],
      },
      { status: 502 }
    );
  } finally {
    clearTimeout(timeout);
  }
}
