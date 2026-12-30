// Đọc BOM chuẩn (sheet ĐMVT(CHÍNH), mẫu QT.KTCN.KTSP/05-BM04) thành các dòng chi tiết để nhập vào một LSX.
// Chuyển từ bộ đọc BOM của hệ thống cũ (readBom / checkRows / bomIssues, BaoCaoTienDoSanXuat/web/core/chunks) và giữ cách làm:
//  · Hàng 4–7 là tiêu đề có ô gộp, dữ liệu từ hàng 8 (hàng 8 trống / hàng đánh số cột thì bắt đầu từ hàng 9).
//  · Level ở các cột dưới tiêu đề "Level" (D–M, hàng 7 ghi 1…10), ô đánh "x" = cấp của dòng. Cụm cha = dòng gần nhất phía trên có cấp nhỏ hơn.
//  · Khối công đoạn: hàng 4 = nhà máy (ô gộp, trống thì lấy theo cột bên trái), hàng 5 = nhóm / xưởng, hàng 7 (hoặc 6) = tên công đoạn.
//  · Số trong ô công đoạn là thứ tự bước; một ô ghi "2,4" = đi qua công đoạn đó 2 lần. Sắp theo số → trình tự công đoạn.
// Khác hệ thống cũ: vị trí cột đọc theo chữ ở hàng tiêu đề (chỉ dùng chữ cái cột cố định khi không đọc được tiêu đề);
// mã chi tiết bắt buộc; nguồn gốc (khối "Nguồn gốc") được đọc kèm.
// Bản dùng cho Mốc 5B: công đoạn quét và lỗi dòng do máy chủ quyết theo danh mục "Công đoạn BOM" (bom_nhap, 0055);
// ô công đoạn chỉ có dấu "x" được giữ lại (lấy thứ tự theo cột). Đọc thêm màu sơn, diện tích sơn/ED, chiều dài đường hàn.
// File này KHÔNG import gì khác.

export interface BomMerge {
  s: { r: number; c: number };
  e: { r: number; c: number };
}
export interface BomSheet {
  name: string;
  aoa: unknown[][];
  merges: BomMerge[];
  hidden?: boolean;
}

export type BomField =
  | 'item_no' | 'part_code' | 'part_name' | 'material' | 'material2' | 'dim_l' | 'dim_w' | 'dim_t' | 'shape' | 'dn' | 'dt'
  | 'sp' | 'qty' | 'kl' | 'mdesc' | 'tech_note' | 'ver_rev' | 'ver_issue' | 'paint' | 'paint_area' | 'ed_area' | 'weld_len';

export interface BomStageCol {
  c: number;          // chỉ số cột (0 = A)
  L: string;          // chữ cái cột
  st: string;         // tên công đoạn ở hàng 7 (hoặc 6)
  f: string;          // nhà máy ở hàng 4
  g: string;          // nhóm / xưởng ở hàng 5
  key: string;        // khóa ghép: tên|nhà máy|nhóm
  fb: boolean;        // tên lấy từ hàng 6 vì hàng 7 trống
  noF: boolean;       // ô nhà máy trống, lấy theo cột bên trái
  n: number;          // số dòng có số thứ tự ở cột này
  marks: number;      // số ô chỉ có dấu (ví dụ "x"), không có số
}

export interface BomOriginCol {
  c: number;
  L: string;
  grp: 'gc' | 'kh' | 'mua' | 'phoi' | 'khac';
  grpName: string;
  sub: string;        // tên nhà máy (TCT THCK, NM Khuôn, TBCD…) hoặc mục khác
}

export interface BomIssue {
  row: number | null;
  lv: 'e' | 'w';      // e = lỗi (dòng không nhập được), w = cảnh báo (vẫn nhập)
  f: string;
  m: string;
}

export interface BomRawRow {
  row: number;        // số hàng trong Excel
  a: string;          // cột A như trong file
  item_no: string;
  parent_no: string;
  lvl: number | null;
  part_code: string;
  part_name: string;
  material: string;
  dim_l: string;
  dim_w: string;
  dim_t: string;
  shape: string;
  dn: string;
  dt: string;
  mat_desc: string;
  sp: unknown;
  qty: unknown;
  kl: unknown;
  tech_note: string;
  paint: string;
  paint_area: string;
  ed_area: string;
  weld_len: string;
  ver_rev: string;
  ver_issue: string;
  cells: Record<number, string>;      // cột công đoạn → nội dung ô (đã gọn khoảng trắng)
  origin: Record<string, string[] | boolean>;
}

export interface BomRead {
  ok: boolean;
  err?: string;
  sheet: string;
  how: 'header' | 'fixed';
  cols: Partial<Record<BomField, number>>;
  levelCols: number[];
  stageCols: BomStageCol[];
  originCols: BomOriginCol[];
  rows: BomRawRow[];
  issues: BomIssue[];
  order_name: string;
  ver_rev: string;
  ver_issue: string;
  first: number;
  nBlank: number;
  mode: '' | 'rom' | 'pre' | 'lv' | 'dot';
  groups: string[];
}

// ---------------------------------------------------------------------------------------------------------------------
// Tiện ích
// ---------------------------------------------------------------------------------------------------------------------
export const cellText = (v: unknown): string => String(v ?? '').replace(/\s+/g, ' ').trim();
export const fold = (v: unknown): string =>
  String(v ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[đĐ]/g, 'd').toLowerCase().replace(/\s+/g, ' ').trim();
export function colName(c: number): string {
  let s = '';
  for (let n = c + 1; n > 0; n = Math.floor((n - 1) / 26)) s = String.fromCharCode(65 + ((n - 1) % 26)) + s;
  return s;
}
export function colIndex(L: string): number {
  let a = 0;
  for (const ch of L.toUpperCase()) a = a * 26 + (ch.charCodeAt(0) - 64);
  return a - 1;
}
/** Số thứ tự trong một ô công đoạn: "2,4" → [2, 4]; số thực trong ô số → làm tròn không nhận */
export function stepNums(v: unknown): number[] {
  if (typeof v === 'number') return Number.isInteger(v) && v > 0 ? [v] : [];
  return String(v ?? '').split(/[^0-9]+/).filter(Boolean).map(Number).filter((n) => n > 0);
}
/** Kích thước: giữ như file, làm tròn 2 chữ số (dim2 của hệ thống cũ) */
export function dim2(v: unknown): string {
  const r2 = (n: number) => {
    const x = Number(Math.round(Number(n + 'e2')) + 'e-2');
    return Number.isNaN(x) ? Math.round(n * 100) / 100 : x;
  };
  if (v == null) return '';
  if (typeof v === 'number') return Number.isFinite(v) ? String(r2(v)) : '';
  return String(v).trim().replace(/[\d.,]+/g, (t) => {
    const m = /^(\d+)([.,])(\d{3,})$/.exec(t);
    if (!m || (m[3].length === 3 && m[3].endsWith('0') && m[1].length < 4)) return t;
    return String(r2(Number(m[1] + '.' + m[3]))).replace('.', m[2]);
  });
}
/** Khối lượng (kg) — kgN của hệ thống cũ */
export function kgN(v: unknown): number | null {
  if (typeof v === 'number') return Number.isFinite(v) && v >= 0 ? Math.round(v * 1e3) / 1e3 : null;
  let a = String(v ?? '').replace(/\s|kg$/gi, '');
  if (!a) return null;
  const g = a.lastIndexOf(','), h = a.lastIndexOf('.');
  if (g >= 0 && h >= 0) a = g > h ? a.replace(/\./g, '').replace(',', '.') : a.replace(/,/g, '');
  else if (g >= 0) a = a.replace(',', '.');
  return /^\d{1,9}(\.\d+)?$/.test(a) ? Math.round(Number(a) * 1e3) / 1e3 : null;
}
const numOf = (v: unknown): number => {
  if (typeof v === 'number') return v;
  const s = cellText(v).replace(/\s/g, '');
  if (!s) return NaN;
  if (/^\d+([.,]\d+)?$/.test(s)) return Number(s.replace(',', '.'));
  return NaN;
};
const blankish = (v: unknown) => /^[-–]?$/.test(cellText(v));
const bomV = (v: unknown) => (/^[-–]$/.test(cellText(v)) ? '' : cellText(v));
const ROMAN = /^X{0,3}(IX|IV|V?I{0,3})$/;
const ORIGIN_GRP: [RegExp, BomOriginCol['grp']][] = [
  [/^gia cong/, 'gc'],
  [/khach hang cap/, 'kh'],
  [/mua ngoai/, 'mua'],
  [/phoi tho/, 'phoi'],
];

/** Ô có ô gộp: giá trị ô góc trên trái. r tính từ 1 (như Excel), c từ 0. */
function mergedGetter(sh: BomSheet) {
  const m = new Map<number, unknown>();
  for (const g of sh.merges || []) {
    const v = (sh.aoa[g.s.r] ?? [])[g.s.c];
    for (let r = g.s.r; r <= g.e.r; r++) for (let c = g.s.c; c <= g.e.c; c++) m.set(r * 1e5 + c, v);
  }
  return (r: number, c: number) => {
    const k = (r - 1) * 1e5 + c;
    return m.has(k) ? cellText(m.get(k)) : cellText((sh.aoa[r - 1] ?? [])[c]);
  };
}

// Bố cục cố định của hệ thống cũ (khi không đọc được tiêu đề): bản đầy đủ và bản thiếu cột AL
const FIXED: { cols: Record<string, string>; st0: string; st1: string }[] = [
  { cols: { item_no: 'A', part_code: 'AB', part_name: 'AC', material: 'AE', material2: 'AF', dim_l: 'AM', dim_w: 'AN', dim_t: 'AO', shape: 'AP', dn: 'AQ', dt: 'AR', sp: 'AT', qty: 'AU', kl: 'AX', mdesc: 'AA', ver_rev: 'B', ver_issue: 'C' }, st0: 'AY', st1: 'FL' },
  { cols: { item_no: 'A', part_code: 'AB', part_name: 'AC', material: 'AE', material2: 'AF', dim_l: 'AL', dim_w: 'AM', dim_t: 'AN', shape: 'AO', dn: 'AP', dt: 'AQ', sp: 'AS', qty: 'AT', kl: 'AW', mdesc: 'AA', ver_rev: 'B', ver_issue: 'C' }, st0: 'AX', st1: 'FK' },
];
const SP_RE = /^sl\s*\/?\s*b/;
const QTY_RE = /^sl\s*\/?\s*(dh)/;

/** Các sheet giống BOM chuẩn (sheet ẩn xếp sau) — ưu tiên tên "ĐMVT(CHÍNH)" */
export function bomSheets(sheets: BomSheet[]): BomSheet[] {
  const ok = sheets.filter((s) => detectLayout(s) !== null);
  const score = (s: BomSheet) => (fold(s.name).replace(/[^a-z]/g, '') === 'dmvtchinh' ? 0 : s.hidden ? 2 : 1);
  return ok.sort((a, b) => score(a) - score(b));
}

function detectLayout(sh: BomSheet): { cols: Partial<Record<BomField, number>>; st0: number; st1: number; how: 'header' | 'fixed'; levelCols: number[]; originCols: BomOriginCol[] } | null {
  const N = mergedGetter(sh);
  const width = Math.max(0, ...sh.aoa.slice(0, 8).map((r) => (r || []).length));
  const H = (r: number, c: number) => fold(N(r, c));
  const cols: Partial<Record<BomField, number>> = {};
  const set = (k: BomField, c: number) => {
    if (cols[k] === undefined) cols[k] = c;
  };
  let ctA = -1, ctB = -1, ngA = -1;
  for (let c = 0; c < width; c++) {
    const h4 = H(4, c), h5 = H(5, c), h7 = H(7, c);
    if (/^stt/.test(h4)) set('item_no', c);
    if (/lan sua doi/.test(h7)) set('ver_rev', c);
    if (/lan ban hanh/.test(h7)) set('ver_issue', c);
    if (/ghi chu ky thuat/.test(h4) || /ghi chu ky thuat/.test(h5)) set('tech_note', c);
    if (/mo ta thong tin ky thuat vat tu/.test(h5)) set('mdesc', c);
    if (/^mau son/.test(h4)) set('paint', c);
    if (/^dien tich son/.test(h4)) set('paint_area', c);
    if (/^dien tich ed/.test(h4)) set('ed_area', c);
    if (/chieu dai duong han/.test(h4)) set('weld_len', c);
    if (h4 === 'chi tiet') {
      if (ctA < 0) ctA = c;
      ctB = c;
      if (/^ma so chi tiet/.test(h5)) set('part_code', c);
      if (/^ten chi tiet/.test(h5)) set('part_name', c);
      if (/^vat lieu/.test(h5) && /yeu cau/.test(h7)) set('material', c);
      if (/^vat lieu/.test(h5) && /de xuat/.test(h7)) set('material2', c);
      if (/trai phoi/.test(h5)) {
        if (h7 === 'dai') set('dim_l', c);
        else if (h7 === 'rong') set('dim_w', c);
        else if (h7 === 'day') set('dim_t', c);
        else if (/^hinh/.test(h7)) set('shape', c);
        else if (h7 === 'dn') set('dn', c);
        else if (h7 === 'dt') set('dt', c);
      }
      if (/^so luong/.test(h5) && SP_RE.test(h7)) set('sp', c);
      if (/^so luong/.test(h5) && QTY_RE.test(h7)) set('qty', c);
      if (/^khoi luong/.test(h5) && /^kl\s*\/?\s*dh/.test(h7)) set('kl', c);
    }
    if (/^nguon goc/.test(h4) && ngA < 0) ngA = c;
  }
  const levelCols: number[] = [];
  for (let c = 0; c < width; c++) if (H(4, c) === 'level' && /^\d+$/.test(N(7, c))) levelCols.push(c);
  const originCols: BomOriginCol[] = [];
  if (ngA >= 0) {
    for (let c = ngA; c < width && /^nguon goc/.test(H(4, c)); c++) {
      const gn = N(5, c);
      const grp = ORIGIN_GRP.find(([re]) => re.test(fold(gn)))?.[1] || 'khac';
      originCols.push({ c, L: colName(c), grp, grpName: gn, sub: N(7, c) || N(6, c) || gn });
    }
  }
  const byHeader = cols.qty !== undefined && cols.sp !== undefined && cols.part_code !== undefined && cols.item_no !== undefined && ctB >= 0;
  if (byHeader) {
    // Khối công đoạn: sau khối "Chi tiết", trước khối "Nguồn gốc" (không có thì đến hết cột có tiêu đề nhà máy)
    const st0 = ctB + 1;
    let st1 = ngA > 0 ? ngA - 1 : cols.paint !== undefined ? cols.paint - 1 : width - 1;
    while (st1 > st0 && !N(4, st1) && !N(7, st1) && !N(6, st1)) st1--;
    return { cols, st0, st1, how: 'header', levelCols, originCols };
  }
  // Không đọc được tiêu đề: thử bố cục cố định của hệ thống cũ (kiểm tra chữ SL/bộ, SL/ĐH ở hàng 7)
  const r7 = sh.aoa[6] ?? [];
  for (const L of FIXED) {
    if (SP_RE.test(fold(r7[colIndex(L.cols.sp)])) && QTY_RE.test(fold(r7[colIndex(L.cols.qty)]))) {
      const fc: Partial<Record<BomField, number>> = {};
      for (const [k, v] of Object.entries(L.cols)) fc[k as BomField] = colIndex(v);
      if (cols.tech_note !== undefined) fc.tech_note = cols.tech_note;
      const lv = levelCols.length ? levelCols : Array.from({ length: 10 }, (_, i) => 3 + i).filter((c, i) => N(7, c) === String(i + 1));
      return { cols: fc, st0: colIndex(L.st0), st1: colIndex(L.st1), how: 'fixed', levelCols: lv, originCols };
    }
  }
  return null;
}

/** Đọc một sheet BOM chuẩn */
export function readBomSheet(sh: BomSheet): BomRead {
  const empty: BomRead = {
    ok: false, sheet: sh.name, how: 'header', cols: {}, levelCols: [], stageCols: [], originCols: [], rows: [], issues: [],
    order_name: '', ver_rev: '', ver_issue: '', first: 8, nBlank: 0, mode: '', groups: [],
  };
  const lay = detectLayout(sh);
  if (!lay) return { ...empty, err: `Sheet “${sh.name}” không giống BOM chuẩn: không thấy tiêu đề "Mã số chi tiết", "SL/bộ", "SL/ĐH" ở hàng 4–7.` };
  const N = mergedGetter(sh);
  const b = sh.aoa;
  const get = (row: unknown[], k: BomField) => (lay.cols[k] === undefined ? '' : (row[lay.cols[k] as number] ?? ''));
  const issues: BomIssue[] = [];

  // Cột công đoạn
  const stageCols: BomStageCol[] = [];
  let lastF = '';
  for (let c = lay.st0; c <= lay.st1; c++) {
    const f4 = N(4, c), g = N(5, c), st7 = N(7, c), st6 = N(6, c);
    const st = st7 || st6;
    if (f4) lastF = f4;
    const f = f4 || lastF;
    stageCols.push({ c, L: colName(c), st, f, g, key: [st.toLowerCase(), fold(f), fold(g)].join('|'), fb: !st7 && !!st6, noF: !f4, n: 0, marks: 0 });
  }
  const stIdx = stageCols.map((s) => s.c);

  const isBlank = (row: unknown[]) => {
    const keys: BomField[] = ['part_code', 'part_name', 'material', 'material2', 'mdesc', 'dim_l', 'dim_w', 'dim_t', 'shape', 'dn', 'dt', 'sp'];
    if (!keys.every((k) => blankish(get(row, k)))) return false;
    if (numOf(get(row, 'qty')) > 0) return false;
    return !stIdx.some((c) => /\d/.test(cellText(row[c])));
  };
  const isNumRow = (row: unknown[]) => {
    const t = (k: BomField) => cellText(get(row, k));
    if (/[A-Za-zÀ-ỹĐđ]/.test(t('part_code') + t('part_name') + t('material') + t('material2'))) return false;
    const n = stIdx.filter((c) => /^\d+$/.test(cellText(row[c]))).length;
    return n * 2 > stIdx.length || (/^\d+$/.test(t('part_code')) && Number(t('part_name')) === Number(t('part_code')) + 1);
  };
  const r8 = b[7] || [];
  const first = isBlank(r8) || isNumRow(r8) ? 9 : 8;

  // Tên đơn hàng ở hàng 1 ("ĐỊNH MỨC VẬT TƯ ĐƠN HÀNG: …")
  let order_name = '';
  for (const v of (b[0] || []).concat(b[1] || [])) {
    const m = /đơn\s*hàng[\s:]*([^\s:].*)$/i.exec(cellText(v));
    if (m) {
      order_name = m[1].trim();
      break;
    }
  }

  // Lượt 1: dòng có dữ liệu
  type P = { w: number; c: unknown[]; A: string; rom: boolean; num: boolean; lr: number; qn: number };
  const pass: P[] = [];
  let nBlank = 0;
  for (let w = first; w <= b.length; w++) {
    const c = b[w - 1] || [];
    if (isBlank(c)) {
      if (cellText(get(c, 'item_no'))) nBlank++;
      continue;
    }
    const A = cellText(get(c, 'item_no')).toUpperCase();
    const rom = A !== '' && ROMAN.test(A);
    pass.push({ w, c, A, rom, num: rom || /^\d+(\.\d+)*$/.test(A), lr: lay.levelCols.findIndex((x) => cellText(c[x]) !== ''), qn: numOf(get(c, 'qty')) });
  }
  const anyRom = pass.some((r) => r.rom);
  const marked = pass.some((r) => r.num && r.lr >= 0);
  const seenA = new Set<string>();
  let dupA = false;
  for (const r of pass) if (r.num && !r.rom) seenA.has(r.A) ? (dupA = true) : seenA.add(r.A);
  const pre = !anyRom && marked && dupA;
  let mode: BomRead['mode'] = anyRom ? 'rom' : pre ? 'pre' : marked ? 'lv' : '';

  const rows: BomRawRow[] = [];
  type Node = { lv: number; ino: string; q: number; kid?: boolean };
  const stk: Node[] = [];
  const nodes: Node[] = [];
  let grp = '';
  let tree = false;
  let vRev = '', vIss = '';
  const maxVer = (a: string, v: string) => (v && (!a || v.localeCompare(a, undefined, { numeric: true }) > 0) ? v : a);

  for (const { w, c, A, rom, num, lr, qn } of pass) {
    if (!num) {
      const code = bomV(get(c, 'part_code'));
      const hasData = (['part_code', 'part_name', 'material', 'material2', 'dim_l'] as BomField[]).some((f) => bomV(get(c, f)));
      if (qn > 0 && hasData) {
        issues.push(A === ''
          ? { row: w, lv: 'e', f: 'item_no', m: `Có SL/ĐH nhưng cột STT (Mục) trống${code ? ` — mã ${code}` : ''}: dòng không nhập được` }
          : { row: w, lv: 'w', f: 'item_no', m: `Cột STT “${cellText(get(c, 'item_no'))}” không phải số thứ tự — dòng không được nhập` });
      }
      continue;
    }
    const lv = lr >= 0 ? lr + 1 : (grp && !rom ? 1 : 0) + A.split('.').length;
    let ino: string;
    if (rom || (pre && lv === 1)) {
      grp = A;
      ino = A;
    } else ino = grp ? grp + '.' + A : A;
    while (stk.length && stk[stk.length - 1].lv >= lv) stk.pop();
    const par = stk[stk.length - 1];
    if (par) par.kid = true;
    if (rom || par || A.includes('.')) tree = true;
    if (par && lv > par.lv + 1) issues.push({ row: w, lv: 'w', f: 'lvl', m: `Cấp ${lv} ngay dưới cấp ${par.lv} (cụm ${par.ino}) — nhảy cóc, kiểm tra lại cụm cha` });
    if (par && qn > 0 && par.q > 0 && qn % par.q !== 0) issues.push({ row: w, lv: 'w', f: 'qty', m: `SL/ĐH ${qn} không chia hết SL/ĐH cụm ${par.ino} (${par.q}) — vẫn nhập, phần tự xong theo cụm làm tròn xuống` });
    const spv = numOf(get(c, 'sp'));
    if (spv > 0 && !Number.isInteger(spv) && Math.round(spv * 100) >= 1) issues.push({ row: w, lv: 'w', f: 'sp', m: `SL/bộ ${Math.round(spv * 100) / 100} không phải số nguyên — vẫn nhập, lưu làm tròn 2 chữ số` });
    if (marked && lr < 0 && !(rom && !(qn > 0))) issues.push({ row: w, lv: 'w', f: 'lvl', m: 'Không đánh dấu cấp ở cột Level, cấp tính theo số chấm trong Mục' });
    const nd: Node = { lv, ino, q: qn };
    stk.push(nd);
    nodes.push(nd);
    if (rom && !(qn > 0)) continue;     // dòng tiêu đề cụm (I, II…) không có số lượng: không nhập
    const cells: Record<number, string> = {};
    let mk = 0;
    for (const s of stageCols) {
      const v = c[s.c];
      if (v === '' || v == null) continue;
      const t = cellText(v);
      if (!t) continue;
      if (/^[-–]$/.test(t)) continue;
      if (!/\d/.test(t)) {
        mk++;
        s.marks++;
      }
      cells[s.c] = t;
      s.n++;
    }
    if (mk) issues.push({ row: w, lv: 'w', f: 'stage', m: `${mk} ô công đoạn chỉ có dấu (ví dụ “x”), không có số — lấy thứ tự theo cột` });
    const origin: Record<string, string[] | boolean> = {};
    for (const o of lay.originCols) {
      const t = cellText(c[o.c]);
      if (!t || /^[-–0]$/.test(t)) continue;
      if (o.grp === 'kh') origin.kh = true;
      else (origin[o.grp] = (origin[o.grp] as string[]) || []).push(o.sub);
    }
    const vr = cellText(get(c, 'ver_rev')), vi = cellText(get(c, 'ver_issue'));
    vRev = maxVer(vRev, vr);
    vIss = maxVer(vIss, vi);
    rows.push({
      row: w, a: cellText(get(c, 'item_no')), item_no: ino, parent_no: par ? par.ino : '', lvl: lv,
      part_code: bomV(get(c, 'part_code')), part_name: cellText(get(c, 'part_name')),
      material: bomV(get(c, 'material2')) || bomV(get(c, 'material')),
      dim_l: dim2(get(c, 'dim_l')), dim_w: dim2(get(c, 'dim_w')), dim_t: dim2(get(c, 'dim_t')), shape: dim2(get(c, 'shape')),
      dn: dim2(get(c, 'dn')), dt: dim2(get(c, 'dt')), mat_desc: bomV(get(c, 'mdesc')),
      sp: get(c, 'sp'), qty: get(c, 'qty'), kl: get(c, 'kl'), tech_note: cellText(get(c, 'tech_note')),
      paint: bomV(get(c, 'paint')), paint_area: bomV(get(c, 'paint_area')), ed_area: bomV(get(c, 'ed_area')), weld_len: bomV(get(c, 'weld_len')),
      ver_rev: vr, ver_issue: vi, cells, origin,
    });
  }
  if (!tree) {
    mode = '';
    for (const r of rows) {
      r.parent_no = '';
      r.lvl = null;
    }
  } else if (!mode) mode = 'dot';
  // Cột có số nhưng không có tên công đoạn
  for (const s of stageCols) if (!s.st && s.n > 0) issues.push({ row: null, lv: 'e', f: 'stage', m: `Cột ${s.L} có số thứ tự ở ${s.n} dòng nhưng không có tên công đoạn ở hàng 6–7` });
  const groups = nodes.filter((n) => n.lv === 1 && (n.kid || ROMAN.test(n.ino))).map((n) => n.ino);
  return {
    ok: true, sheet: sh.name, how: lay.how, cols: lay.cols, levelCols: lay.levelCols, stageCols, originCols: lay.originCols,
    rows, issues, order_name, ver_rev: vRev, ver_issue: vIss, first, nBlank, mode, groups,
  };
}

/** Dạng xem nguồn gốc: "Gia công: TCT THCK · Mua ngoài: TBCD" */
export function originText(o: Record<string, string[] | boolean> | null | undefined): string {
  if (!o) return '';
  const L: Record<string, string> = { gc: 'Gia công', mua: 'Mua ngoài', phoi: 'Phôi thô', khac: 'Khác' };
  const parts: string[] = [];
  for (const k of ['gc', 'mua', 'phoi', 'khac']) {
    const v = o[k];
    if (Array.isArray(v) && v.length) parts.push(`${L[k]}: ${v.join(', ')}`);
  }
  if (o.kh) parts.push('Khách hàng cấp');
  return parts.join(' · ');
}

/** Cột của danh mục "Công đoạn BOM" (bom_cot) */
export interface BomCot {
  cot: string;
  h_ten: string | null;
  h_nm: string | null;
  h_nhom: string | null;
}

/** Ghép cột công đoạn trong file với cột danh mục: đúng chữ cái và tên; file lệch cột thì tìm theo tên + nhà máy + nhóm */
export function ghepCot(r: BomRead, ds: BomCot[]): Map<number, string> {
  const m = new Map<number, string>();
  const k = (...a: (string | null)[]) => a.map(fold).join('|');
  const mot = (a: BomCot[]) => (a.length === 1 ? a[0] : undefined);
  for (const s of r.stageCols) {
    const cung = ds.find((d) => d.cot === s.L);
    const d =
      (cung && fold(cung.h_ten) === fold(s.st) ? cung : undefined) ||
      mot(ds.filter((x) => k(x.h_ten, x.h_nm, x.h_nhom) === k(s.st, s.f, s.g))) ||
      mot(ds.filter((x) => k(x.h_ten, x.h_nm) === k(s.st, s.f)));
    m.set(s.c, d ? d.cot : `${s.L}?`); // "?" = máy chủ báo cột chưa có trong danh mục
  }
  return m;
}

/** Dòng gửi lên bom_nhap */
export function dongNhap(r: BomRead, cot: Map<number, string>) {
  return r.rows.map((x) => {
    const cells: Record<string, string> = {};
    for (const [c, v] of Object.entries(x.cells)) cells[cot.get(Number(c)) || colName(Number(c))] = v;
    const kl = kgN(x.kl);
    return {
      row: x.row, item_no: x.item_no, parent_no: x.parent_no, lvl: x.lvl, part_code: x.part_code, part_name: x.part_name,
      material: x.material, dim_l: x.dim_l, dim_w: x.dim_w, dim_t: x.dim_t, shape: x.shape, dn: x.dn, dt: x.dt, mat_desc: x.mat_desc,
      sp: cellText(x.sp), qty: cellText(x.qty), kl: kl == null ? '' : String(kl), tech_note: x.tech_note,
      paint: x.paint, paint_area: x.paint_area, ed_area: x.ed_area, weld_len: x.weld_len, origin: x.origin, cells,
    };
  });
}
