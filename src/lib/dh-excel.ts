// Nhập / xuất PO bằng Excel. File mẫu có danh sách thả xuống: SheetJS bản miễn phí không ghi được "data validation",
// nên ghi file rồi chèn thẻ <dataValidations> vào XML của sheet (dùng bộ nén CFB có sẵn trong xlsx).
import * as XLSX from 'xlsx';

export const IMPORT_COLS = [
  ['po_no', 'Số PO *'],
  ['customer_code', 'Mã khách hàng *'],
  ['po_date', 'Ngày đặt hàng *'],
  ['plant', 'Nhà máy đầu mối *'],
  ['project', 'Dự án'],
  ['line_no', 'STT hạng mục *'],
  ['name', 'Tên hạng mục *'],
  ['code', 'Mã hạng mục'],
  ['qty', 'Số lượng *'],
  ['unit', 'ĐVT *'],
  ['price_usd', 'Đơn giá USD'],
  ['price_vnd', 'Đơn giá VNĐ'],
  ['batch_no', 'Đợt giao'],
  ['due', 'Hạn giao *'],
  ['batch_qty', 'Số lượng đợt'],
  ['received_date', 'Ngày nhận PO'],
  ['contract_due', 'Hạn giao theo hợp đồng'],
  ['sales', 'NV kinh doanh (MSNV hoặc tên)'],
  ['planner', 'CV kế hoạch (MSNV)'],
  ['directive', 'Chỉ đạo / lưu ý'],
  ['legal_only', 'NM chỉ đứng pháp nhân (x)'],
] as const;

/** Các cột thêm ở 0035, 0037: file mẫu cũ không có vẫn nhập được */
const TUY_CHON = new Set(['received_date', 'contract_due', 'sales', 'planner', 'directive', 'legal_only']);
const TEN_CU: Record<string, string> = { po_date: 'Ngày PO *' };

export type ImportRow = Record<(typeof IMPORT_COLS)[number][0], string> & { r: number };

const SO_DONG = 1000; // số dòng có sẵn danh sách thả xuống

export function buildTemplate(lists: { units: string[]; customers: { code: string; name: string }[] }): Uint8Array {
  const wb = XLSX.utils.book_new();
  const hd = XLSX.utils.aoa_to_sheet([
    ['HƯỚNG DẪN NHẬP PO TỪ EXCEL'],
    ['1. Nhập ở sheet "DuLieu", mỗi dòng là một hạng mục (hoặc một đợt giao của hạng mục). Không đổi dòng tiêu đề. Cột có dấu * là bắt buộc.'],
    ['2. Các dòng cùng Mã khách hàng + Số PO gộp thành một PO; Ngày đặt hàng, Nhà máy đầu mối, Dự án và các cột người phụ trách, chỉ đạo phải giống nhau.'],
    ['3. Mã khách hàng, Nhà máy, ĐVT chọn trong danh sách thả xuống. Khách chưa có thì tạo ở mục "Khách hàng" rồi tải lại file mẫu.'],
    ['4. Ngày ghi dạng dd/mm/yyyy. Số lượng và đơn giá ghi số (không gõ dấu ngăn hàng nghìn). USD và VNĐ không quy đổi, không bắt buộc.'],
    ['5. Một hạng mục giao nhiều đợt: lặp lại dòng với cùng STT hạng mục, ghi Đợt giao (1, 2…), Hạn giao và Số lượng đợt; tổng số lượng đợt = Số lượng.'],
    ['6. Bỏ trống Đợt giao: các hạng mục cùng hạn giao được gộp thành một đợt.'],
    ['7. Ngày nhận PO bỏ trống = hôm nhập. NV kinh doanh ghi MSNV (có trong Nhân sự) hoặc họ tên. CV kế hoạch ghi MSNV, bỏ trống = người nhập.'],
    ['8. NM chỉ đứng pháp nhân: ghi x khi nhà máy đầu mối đứng tên nhưng không sản xuất; bỏ trống = đầu mối có sản xuất.'],
    [],
    ['Ví dụ (không nhập ở sheet này):'],
    IMPORT_COLS.map((c) => c[1]),
    ['PO-2027-001', 'KH001', '05/01/2027', 'TBCD', 'Rơ moóc xuất khẩu', 1, 'Sơ mi rơ moóc 40ft', 'SMRM-40', 10, 'xe', 18500, '', 1, '15/03/2027', 4, '08/01/2027', '15/04/2027', 'Nguyễn Văn A', '', 'Ưu tiên đợt 1', ''],
    ['PO-2027-001', 'KH001', '05/01/2027', 'TBCD', 'Rơ moóc xuất khẩu', 1, 'Sơ mi rơ moóc 40ft', 'SMRM-40', 10, 'xe', 18500, '', 2, '15/04/2027', 6, '08/01/2027', '15/04/2027', 'Nguyễn Văn A', '', 'Ưu tiên đợt 1', ''],
  ]);
  hd['!cols'] = [{ wch: 16 }, { wch: 18 }, { wch: 12 }, { wch: 18 }, { wch: 22 }, { wch: 14 }, { wch: 26 }];
  const dl = XLSX.utils.aoa_to_sheet([IMPORT_COLS.map((c) => c[1])]);
  dl['!cols'] = IMPORT_COLS.map(([k]) => ({ wch: k === 'name' || k === 'project' ? 30 : 17 }));
  const n = Math.max(lists.customers.length, lists.units.length, 3);
  const plants = ['THCK', 'NMK', 'TBCD'];
  const dm = XLSX.utils.aoa_to_sheet([
    ['Mã khách hàng', 'Tên khách hàng', 'ĐVT', 'Nhà máy'],
    ...Array.from({ length: n }, (_, i) => [lists.customers[i]?.code ?? '', lists.customers[i]?.name ?? '', lists.units[i] ?? '', plants[i] ?? '']),
  ]);
  dm['!cols'] = [{ wch: 18 }, { wch: 40 }, { wch: 10 }, { wch: 10 }];
  XLSX.utils.book_append_sheet(wb, hd, 'HuongDan');
  XLSX.utils.book_append_sheet(wb, dl, 'DuLieu');
  XLSX.utils.book_append_sheet(wb, dm, 'DanhMuc');

  const zip = XLSX.CFB.read(new Uint8Array(XLSX.write(wb, { type: 'array', bookType: 'xlsx' })), { type: 'array' });
  const entry = XLSX.CFB.find(zip, '/xl/worksheets/sheet2.xml');
  if (!entry) throw new Error('Không tạo được file mẫu');
  const col = (key: string) => XLSX.utils.encode_col(IMPORT_COLS.findIndex((c) => c[0] === key));
  const dv = (key: string, ref: string) =>
    `<dataValidation type="list" allowBlank="1" showErrorMessage="1" sqref="${col(key)}2:${col(key)}${SO_DONG + 1}"><formula1>${ref}</formula1></dataValidation>`;
  const rules = [
    dv('customer_code', `DanhMuc!$A$2:$A$${Math.max(lists.customers.length, 1) + 1}`),
    dv('unit', `DanhMuc!$C$2:$C$${Math.max(lists.units.length, 1) + 1}`),
    dv('plant', 'DanhMuc!$D$2:$D$4'),
    dv('legal_only', '"x"'),
  ];
  const xml = new TextDecoder().decode(new Uint8Array(entry.content as ArrayLike<number>));
  const moi = xml.replace('</sheetData>', `</sheetData><dataValidations count="${rules.length}">${rules.join('')}</dataValidations>`);
  if (moi === xml) throw new Error('Không tạo được danh sách thả xuống cho file mẫu');
  const bytes = new TextEncoder().encode(moi);
  entry.content = bytes as never;
  entry.size = bytes.length;
  return new Uint8Array(XLSX.CFB.write(zip, { fileType: 'zip', type: 'array' }) as unknown as ArrayLike<number>);
}

/** Đọc sheet "DuLieu". Ngày dạng số của Excel đổi sang yyyy-mm-dd; còn lại giữ nguyên chữ để máy chủ kiểm. */
export function parseImport(data: ArrayBuffer | Uint8Array): ImportRow[] {
  const wb = XLSX.read(data, { type: 'array' });
  const ws = wb.Sheets['DuLieu'];
  if (!ws) throw new Error('File không có sheet "DuLieu". Hãy dùng file mẫu.');
  const aoa = XLSX.utils.sheet_to_json<unknown[]>(ws, { header: 1, raw: true, defval: '', blankrows: true });
  const head = (aoa[0] || []).map((x) => String(x).trim());
  const idx = IMPORT_COLS.map(([key, label]) => {
    let i = head.indexOf(label);
    if (i < 0 && TEN_CU[key]) i = head.indexOf(TEN_CU[key]);
    if (i < 0 && !TUY_CHON.has(key)) throw new Error(`Thiếu cột "${label}". Hãy dùng file mẫu.`);
    return [key, i] as const;
  });
  const out: ImportRow[] = [];
  aoa.slice(1).forEach((cells, n) => {
    if (!cells.some((x) => String(x ?? '').trim() !== '')) return;
    const row = { r: n + 2 } as ImportRow;
    for (const [key, i] of idx) {
      const v = cells[i];
      if (typeof v === 'number' && (key === 'due' || key === 'po_date' || key === 'received_date' || key === 'contract_due')) {
        const d = XLSX.SSF.parse_date_code(v);
        row[key] = d ? `${d.y}-${String(d.m).padStart(2, '0')}-${String(d.d).padStart(2, '0')}` : String(v);
      } else if (typeof v === 'number') row[key] = String(Math.round(v * 1e6) / 1e6);
      else row[key] = String(v ?? '').trim();
    }
    out.push(row);
  });
  return out;
}

export function downloadBytes(bytes: Uint8Array, name: string) {
  const url = URL.createObjectURL(new Blob([bytes as BlobPart], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' }));
  const a = document.createElement('a');
  a.href = url;
  a.download = name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

export function exportSheets(sheets: [string, Record<string, unknown>[]][], file: string) {
  const wb = XLSX.utils.book_new();
  for (const [ten, rows] of sheets) XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(rows), ten);
  XLSX.writeFile(wb, file);
}

export function exportSheet(rows: Record<string, unknown>[], sheet: string, file: string) {
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(rows), sheet);
  XLSX.writeFile(wb, file);
}
