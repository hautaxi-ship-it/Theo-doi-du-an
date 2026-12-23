// BOM thử cho Mốc 3: lấy ĐÚNG sheet ĐMVT(CHÍNH) của bom-mau/BOM_CHUAN.xlsx (giữ hàng tiêu đề 1–7 và ô gộp),
// điền vài chi tiết mẫu từ hàng 8. Dùng cho scripts/test-nhap-bom.mjs và scripts/tao-bom-thu.mjs.
// Tên công đoạn trong BOM khớp danh mục demo qua tên tương đương (seed/04_bom_demo.sql, BOM_ALIAS bên dưới).

export const SHEET = 'ĐMVT(CHÍNH)';

/** Tên tương đương (tên ở hàng tiêu đề BOM + nhà máy ở hàng 4 → công đoạn trong danh mục demo) */
export const BOM_ALIAS = [
  { alias: 'Laser', fac: 'THCK', stage: 'Cắt Laser THCK' },
  { alias: 'Chấn NC/ CNC', fac: 'THCK', stage: 'Chấn THCK' },
  { alias: 'Hàn LK Tải/ Bus', fac: 'THCK', stage: 'Hàn THCK' },
  { alias: 'Sơn bột', fac: 'THCK', stage: 'Sơn THCK' },
  { alias: 'Tiện cơ', fac: 'NMK', stage: 'Tiện NMK' },
  { alias: 'Phay CNC', fac: 'NMK', stage: 'Phay CNC NMK' },
  { alias: 'Mài mặt phẳng', fac: 'NMK', stage: 'Mài NMK' },
  { alias: 'Kho', fac: 'NMK', stage: 'Kho NMK' },
  { alias: 'Kho (VT đầu vào)', fac: 'Thiết Bị Chuyên Dụng', stage: 'Kho TBCD' },
  { alias: 'Plasma tay', fac: 'Thiết Bị Chuyên Dụng', stage: 'Cắt Plasma TBCD' },
  { alias: 'KCT', fac: 'Thiết Bị Chuyên Dụng', stage: 'Hàn KCT TBCD' },
  { alias: 'CCCD', fac: 'Thiết Bị Chuyên Dụng', stage: 'Lắp ráp CCCD TBCD' },
  { alias: 'Sơn màu', fac: 'Thiết Bị Chuyên Dụng', stage: 'Sơn TBCD' },
  { alias: 'Đóng kiện', fac: 'Thiết Bị Chuyên Dụng', stage: 'Đóng kiện TBCD' },
  { alias: 'Giao hàng', fac: 'Thiết Bị Chuyên Dụng', stage: 'Giao hàng TBCD' },
  { alias: 'Hàn kết cấu kim loại & TBCN', fac: 'Xưởng Sản xuất Thiết bị dân dụng', stage: 'Hàn Dân dụng' },
  { alias: 'Lắp ráp SP nước ngoài', fac: 'Xưởng Sản xuất Thiết bị dân dụng', stage: 'Lắp ráp Dân dụng' },
  { alias: 'Mã kẽm Nhúng nóng', fac: 'NCC Ngoài', stage: 'Mạ kẽm nhúng nóng' },
];

// Mỗi dòng: STT, cấp (1 = cột D), mã, tên, SL/bộ, SL/ĐH, vật liệu, dài, rộng, dày, KL/ĐH, ô công đoạn {cột: số}, nguồn gốc [cột]
export const ROWS = [
  { a: 1, lv: 1, code: 'KT-00', name: 'Cụm khung thùng (cụm cha)', sp: 1, qty: 2, kl: 900, st: { EC: 1, EG: 2, EM: 3, EN: 4 }, ng: ['FP'] },
  { a: 2, lv: 2, code: 'KT-10', name: 'Dầm dọc (THCK cắt, chấn → TBCD hàn)', sp: 2, qty: 4, mat: 'SS400', l: 6000, w: 300, t: 8, kl: 480, st: { AZ: 1, BK: 2, CR: 3, DO: 4, EC: 5 }, ng: ['FM'] },
  { a: 3, lv: 2, code: 'KT-20', name: 'Chốt kingpin (NMK tiện, phay → TBCD lắp)', sp: 1, qty: 2, mat: 'S45C', l: 120, t: 50, kl: 12, st: { CT: 1, CV: 2, DE: 3, DO: 4, EL: 5 }, ng: ['FN'] },
  { a: 4, lv: 2, code: 'KT-30', name: 'Bản mã (chấn 2 lần, ô “2,4”)', sp: 3, qty: 6, mat: 'SS400', l: 400, w: 200, t: 10, kl: 38, st: { AZ: 1, BK: '2,4', CC: 3, CO: 5 }, ng: ['FM', 'FU'] },
  { a: 5, lv: 2, code: 'KT-40', name: 'Tấm ốp (THCK → mạ kẽm ngoài → TBCD)', sp: 2, qty: 4, mat: 'SPHC', l: 1200, w: 600, t: 3, kl: 70, st: { AZ: 1, CR: 2, FK: 3, DO: 4, EC: 5 }, ng: ['FM'] },
  { a: 6, lv: 1, code: 'KT-50', name: 'Giá đỡ (THCK → Xưởng Dân dụng)', sp: 3, qty: 3, kl: 45, st: { CR: 1, EY: 2, ES: 3, EV: 4 }, ng: ['FQ'] },
  // Các dòng lỗi để thử màn hình xem trước
  { a: 7, lv: 1, code: '', name: 'Chi tiết thiếu mã', sp: 1, qty: 5, st: { AZ: 1 } },
  { a: 8, lv: 1, code: 'KT-70', name: 'Số lượng sai', sp: 1, qty: 'abc', st: { AZ: 1 } },
  { a: 9, lv: 1, code: 'KT-80', name: 'Công đoạn chưa có trong danh mục (Đúc nhôm)', sp: 1, qty: 2, st: { BN: 1, AZ: 2 } },
  { a: 10, lv: 1, code: 'KT-90', name: 'Thứ tự bước trùng', sp: 1, qty: 2, st: { AZ: 1, BK: 1 } },
];

/** Trình tự công đoạn mong đợi sau khi nhập (theo danh mục demo) */
export const EXPECT = {
  'KT-10': ['Cắt Laser THCK', 'Chấn THCK', 'Kho THCK', 'Kho TBCD', 'Hàn KCT TBCD'],
  'KT-20': ['Tiện NMK', 'Phay CNC NMK', 'Kho NMK', 'Kho TBCD', 'Lắp ráp CCCD TBCD'],
  'KT-40': ['Cắt Laser THCK', 'Kho THCK', 'Mạ kẽm nhúng nóng', 'Kho TBCD', 'Hàn KCT TBCD'],
  'KT-30': ['Cắt Laser THCK', 'Chấn THCK', 'Hàn THCK', 'Chấn THCK', 'Sơn THCK'],
  'KT-50': ['Kho THCK', 'Kho TBDD', 'Hàn Dân dụng', 'Lắp ráp Dân dụng'],
  'KT-00': ['Hàn KCT TBCD', 'Sơn TBCD', 'Đóng kiện TBCD', 'Giao hàng TBCD'],
};

/** Workbook chỉ có sheet ĐMVT(CHÍNH) của mẫu, đã điền ROWS */
export function taoBomThu(XLSX, templatePath, orderName = 'Thùng tải thử Mốc 3') {
  const src = XLSX.readFile(templatePath);
  const ws = src.Sheets[SHEET];
  if (!ws) throw new Error(`Không thấy sheet ${SHEET} trong ${templatePath}`);
  const C = (L) => XLSX.utils.decode_col(L);
  const put = (r, L, v) => {
    const addr = XLSX.utils.encode_cell({ r: r - 1, c: typeof L === 'number' ? L : C(L) });
    if (v === '' || v == null) delete ws[addr];
    else ws[addr] = typeof v === 'number' ? { t: 'n', v } : { t: 's', v: String(v) };
  };
  // Hàng 1: tên đơn hàng (ô AB1 gộp tới GC2)
  put(1, 'AB', `CÔNG TY TNHH TẬP ĐOÀN CÔNG NGHIỆP TRƯỜNG HẢI\nĐỊNH MỨC VẬT TƯ ĐƠN HÀNG: ${orderName}`);
  ROWS.forEach((x, i) => {
    const r = 8 + i;
    put(r, 'A', x.a);
    put(r, 'B', '00');
    put(r, 'C', '01');
    for (let k = 0; k < 10; k++) put(r, C('D') + k, k === x.lv - 1 ? 'x' : '');
    put(r, 'AB', x.code);
    put(r, 'AC', x.name);
    put(r, 'AE', x.mat || '');
    put(r, 'AM', x.l ?? '');
    put(r, 'AN', x.w ?? '');
    put(r, 'AO', x.t ?? '');
    put(r, 'AT', x.sp);
    put(r, 'AU', x.qty);
    put(r, 'AX', x.kl ?? '');
    for (const [L, v] of Object.entries(x.st)) put(r, L, v);
    for (const L of x.ng || []) put(r, L, 'x');
  });
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, SHEET);
  return wb;
}
