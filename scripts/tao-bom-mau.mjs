// Tạo file BOM mẫu nhỏ để thử màn hình Import BOM: node scripts/tao-bom-mau.mjs
// Lấy đúng hàng tiêu đề 1–7 (và ô gộp) của sheet ĐMVT(CHÍNH) trong bom-mau/BOM_CHUAN.xlsx. Kết quả nằm trong bom-mau/ (không commit).
import XLSX from 'xlsx';

const SHEET = 'ĐMVT(CHÍNH)';
// STT, cấp, mã, tên, SL/bộ, SL/ĐH, vật liệu, dài, rộng, dày, KL/ĐH, ô công đoạn {cột: số}, nguồn gốc [cột]
const R = (a, lv, code, name, sp, qty, mat, l, w, t, kl, st, ng = []) => ({ a, lv, code, name, sp, qty, mat, l, w, t, kl, st, ng });
const DUNG = [
  R(1, 1, 'KT-00', 'Cụm khung thùng', 1, 2, '', '', '', '', 900, { EC: 1, EG: 2, EM: 3, EN: 4 }),
  R(2, 2, 'KT-10', 'Dầm dọc', 2, 4, 'SS400', 6000, 300, 8, 480, { AZ: 1, BK: 2, CR: 3, DO: 4, EC: 5 }, ['FM']),
  R(3, 2, 'KT-20', 'Chốt kingpin', 1, 2, 'S45C', 120, '', 50, 12, { CT: 1, CV: 2, DE: 3, DO: 4, EL: 5 }, ['FN']),
  R(4, 2, 'KT-30', 'Bản mã (chấn 2 lần)', 3, 6, 'SS400', 400, 200, 10, 38, { AZ: 1, BK: '2,4', CC: 3, CO: 5 }, ['FM']),
  R(5, 2, 'KT-40', 'Tấm ốp mạ kẽm', 2, 4, 'SPHC', 1200, 600, 3, 70, { AZ: 1, CR: 2, FK: 3, DO: 4, EC: 5 }, ['FM']),
  R(6, 2, 'BL-M12', 'Bu lông M12 mua ngoài', 8, 16, '', '', '', '', 2, {}, ['FU']),
];
const LOI = [
  ...DUNG,
  R(7, 1, '', 'Chi tiết thiếu mã', 1, 5, '', '', '', '', '', { AZ: 1 }),
  R(8, 1, 'KT-70', 'Số lượng sai', 1, 'abc', '', '', '', '', '', { AZ: 1 }),
  R(9, 1, 'KT-80', 'Sơn tại xưởng đã ngừng (EW)', 1, 2, '', '', '', '', '', { EW: 1 }),
  R(10, 1, 'KT-90', 'Thứ tự bước trùng', 1, 2, '', '', '', '', '', { AZ: 1, BK: 1 }),
];

const C = (L) => XLSX.utils.decode_col(L);
function tao(file, rows, order) {
  const ws = XLSX.readFile('bom-mau/BOM_CHUAN.xlsx').Sheets[SHEET];
  const put = (r, c, v) => {
    const at = XLSX.utils.encode_cell({ r: r - 1, c: typeof c === 'number' ? c : C(c) });
    if (v === '' || v == null) delete ws[at];
    else ws[at] = typeof v === 'number' ? { t: 'n', v } : { t: 's', v: String(v) };
  };
  put(1, 'AB', 'ĐỊNH MỨC VẬT TƯ ĐƠN HÀNG: ' + order);
  put(4, 'FZ', 'Diện tích sơn (m²/ĐH)');
  put(4, 'GB', 'Chiều dài đường hàn (m/CT)');
  rows.forEach((x, i) => {
    const r = 8 + i;
    put(r, 'A', x.a);
    for (let k = 0; k < 10; k++) put(r, C('D') + k, k === x.lv - 1 ? 'x' : '');
    for (const [c, v] of [['AB', x.code], ['AC', x.name], ['AE', x.mat], ['AM', x.l], ['AN', x.w], ['AO', x.t], ['AT', x.sp], ['AU', x.qty], ['AX', x.kl]]) put(r, c, v);
    for (const [L, v] of Object.entries(x.st)) put(r, L, v);
    for (const L of x.ng) put(r, L, 'x');
  });
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, SHEET);
  XLSX.writeFile(wb, file);
  console.log('đã tạo', file);
}
tao('bom-mau/BOM_MAU_5B.xlsx', DUNG, 'Thùng tải mẫu 5B');
tao('bom-mau/BOM_MAU_5B_LOI.xlsx', LOI, 'Thùng tải mẫu 5B (có lỗi)');
