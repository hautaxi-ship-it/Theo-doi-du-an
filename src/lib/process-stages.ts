/**
 * Bảng ánh xạ công đoạn: tiêu đề cột trong file BOM chuẩn (bom-mau/BOM_CHUAN.xlsx, sheet ĐMVT(CHÍNH))
 * → mã công đoạn chuẩn.
 *
 * - Tiêu đề được so khớp theo ĐƯỜNG DẪN ĐẦY ĐỦ "Khối/NM > Xưởng > Công đoạn" (hàng 4 → 7, đã tách ô gộp),
 *   vì nhiều tên lá bị trùng: "Cưa Vòng" (2 lần trong THCK), "Phun bi", "Sơn màu", "CCCD", "Kho"...
 * - So khớp không phân biệt hoa/thường, dấu tiếng Việt và khoảng trắng thừa.
 * - Bảng mặc định nằm trong code. ADMIN sửa trên phần mềm thì chỉ những mã bị sửa/thêm mới được lưu
 *   (localStorage hoặc Firestore collection `processStages`) và đè lên bảng mặc định theo `id`.
 * - Các khối không phải công đoạn (Part list, Nguồn gốc, Phôi quy cách, Giao nhận...) không nằm trong bảng.
 */
import type { Factory, ProcessStage, ProcessStageKind } from '@/types';

/** Chuẩn hóa tiêu đề để so khớp: thường, bỏ dấu, gộp khoảng trắng, bỏ khoảng trắng quanh "/" và ">" */
export function normalizeHeaderText(value: unknown): string {
  return String(value ?? '')
    .toLowerCase()
    .replace(/đ/g, 'd')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/\s+/g, ' ')
    .replace(/\s*\/\s*/g, '/')
    .replace(/\s*>\s*/g, ' > ')
    .trim();
}

/** Ghép các đoạn tiêu đề thành đường dẫn "A > B > C" (bỏ đoạn rỗng và đoạn lặp liền kề) */
export function buildHeaderPath(parts: unknown[]): string {
  const out: string[] = [];
  for (const p of parts) {
    const t = String(p ?? '').replace(/\s+/g, ' ').trim();
    if (!t) continue;
    if (out.length > 0 && normalizeHeaderText(out[out.length - 1]) === normalizeHeaderText(t)) continue;
    out.push(t);
  }
  return out.join(' > ');
}

// ---------- Khai báo bảng mặc định theo từng khối của file BOM chuẩn ----------

interface StageSpec {
  code: string; // phần sau dấu chấm
  name: string;
  path: string; // đường dẫn sau tên khối (hàng 5 → 7)
  kind?: ProcessStageKind;
  aliases?: string[]; // tên gọi khác (đường dẫn sau tên khối)
  note?: string;
}

interface BlockSpec {
  header: string; // tiêu đề hàng 4 của khối (tên hiện tại trong file chuẩn)
  headerAliases?: string[]; // tên cũ/tên khác của khối
  prefix: string; // tiền tố mã
  factory: Factory | null;
  externalUnit?: string;
  defaultKind: ProcessStageKind;
  note?: string;
  stages: StageSpec[];
}

const BLOCKS: BlockSpec[] = [
  {
    header: 'THCK',
    prefix: 'THCK',
    factory: 'THCK',
    defaultKind: 'SAN_XUAT',
    stages: [
      { code: 'CAT_TAM', name: 'Cắt tấm', path: 'X.GC TẠO PHÔI THÉP TẤM > Cắt Tấm' },
      { code: 'LASER', name: 'Laser', path: 'X.GC TẠO PHÔI THÉP TẤM > Laser' },
      { code: 'CAT_NHIET', name: 'Cắt nhiệt', path: 'X.GC TẠO PHÔI THÉP TẤM > Cắt nhiệt' },
      { code: 'PLM_TAY_TP', name: 'PLM tay TP', path: 'X.GC TẠO PHÔI THÉP TẤM > PLM tay TP' },
      {
        code: 'VAT_MEP',
        name: 'Vát mép (VM)',
        path: 'X.GC TẠO PHÔI THÉP TẤM > VM',
        aliases: ['X.GC TẠO PHÔI THÉP TẤM > Vát mép'],
      },
      { code: 'MAI', name: 'Mài', path: 'X.GC TẠO PHÔI THÉP TẤM > Mài' },
      { code: 'CAT_NC_ONG', name: 'Cắt NC ống, hộp', path: 'X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH > Cắt NC ống, hộp' },
      { code: 'LASER_ONG', name: 'Laser ống/hộp/hình', path: 'X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH > Laser ống/ hộp/ hình' },
      { code: 'CUA_VONG_PHOI', name: 'Cưa vòng (tạo phôi)', path: 'X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH > Cưa Vòng' },
      { code: 'PLM_TAY', name: 'PLM tay', path: 'X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH > PLM tay' },
      { code: 'UON_LOC', name: 'Uốn/Lốc', path: 'X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH > Uốn/Lốc' },
      { code: 'DOT_DAP', name: 'Đột/dập', path: 'X.GC ĐỊNH HÌNH > Đột/ dập' },
      { code: 'CHAN_NC', name: 'Chấn NC/CNC', path: 'X.GC ĐỊNH HÌNH > Chấn NC/ CNC' },
      { code: 'LR_LKCK_OTO', name: 'Lắp ráp LKCK ô tô', path: 'X.GC ĐỊNH HÌNH > Lắp ráp LKCK ô tô' },
      { code: 'CAN_KE_KHO_LANH', name: 'Cán kệ kho lạnh', path: 'X.GC ĐỊNH HÌNH > Cán kệ kho lạnh' },
      { code: 'DUC_NHOM', name: 'Đúc nhôm', path: 'X.GC CẮT GỌT > Đúc nhôm' },
      { code: 'CUA_VONG_CG', name: 'Cưa vòng (cắt gọt)', path: 'X.GC CẮT GỌT > Cưa Vòng' },
      { code: 'TIEN', name: 'Tiện', path: 'X.GC CẮT GỌT > Tiện' },
      { code: 'PHAY', name: 'Phay', path: 'X.GC CẮT GỌT > Phay' },
      { code: 'NGUOI', name: 'Nguội', path: 'X.GC CẮT GỌT > Nguội' },
      { code: 'NHIET_LUYEN', name: 'Nhiệt luyện', path: 'X.GC CẮT GỌT > Nhiệt luyện' },
      { code: 'CAN_TOLE', name: 'Cán Tole-Diềm', path: 'X.HÀN THÙNG XE > Cán Tole-Diềm' },
      { code: 'PLM_TAY_HT', name: 'PLM tay HT', path: 'X.HÀN THÙNG XE > PLM tay HT' },
      { code: 'HAN_THUNG_TAI', name: 'Hàn thùng tải', path: 'X.HÀN THÙNG XE > Hàn Thùng tải' },
      { code: 'HAN_THUNG_BEN', name: 'Hàn thùng ben', path: 'X.HÀN THÙNG XE > Hàn Thùng Ben' },
      { code: 'LR_THUNG', name: 'Lắp ráp thùng', path: 'X.HÀN THÙNG XE > Lắp ráp Thùng' },
      { code: 'XH_LKR', name: 'XH LKR', path: 'X. HÀN SMRM > XH LKR' },
      { code: 'XH_KX', name: 'XH KX', path: 'X. HÀN SMRM > XH KX' },
      { code: 'LOC', name: 'Lốc', path: 'X. HÀN LINH KIỆN CƠ KHÍ > Lốc' },
      { code: 'HAN_LK_NDH_GHE', name: 'Hàn LK NĐH ghế', path: 'X. HÀN LINH KIỆN CƠ KHÍ > Hàn LK NĐH ghế' },
      { code: 'HAN_LK_TAI_BUS', name: 'Hàn LK Tải/Bus', path: 'X. HÀN LINH KIỆN CƠ KHÍ > Hàn LK Tải/ Bus' },
      { code: 'HAN_SP_TN', name: 'Hàn SP trong nước', path: 'X. HÀN LINH KIỆN CƠ KHÍ > Hàn SP trong nước' },
      { code: 'HAN_SP_XK', name: 'Hàn SP xuất khẩu', path: 'X. HÀN LINH KIỆN CƠ KHÍ > Hàn SP xuất khẩu' },
      { code: 'LR_LKCK', name: 'Lắp ráp LKCK', path: 'X. HÀN LINH KIỆN CƠ KHÍ > Lắp ráp LKCK' },
      { code: 'PLASMA_TAY', name: 'Plasma tay', path: 'X. HÀN LINH KIỆN CƠ KHÍ > Plasma tay' },
      { code: 'SX_DIA', name: 'SX đĩa', path: 'X. SẢN XUẤT MÂM XE > SX ĐĨA' },
      { code: 'SX_VANH', name: 'SX vành', path: 'X. SẢN XUẤT MÂM XE > SX VÀNH' },
      { code: 'HAN_MAM', name: 'Hàn mâm xe', path: 'X. SẢN XUẤT MÂM XE > Hàn Mâm xe' },
      { code: 'PHUN_BI', name: 'Phun bi', path: 'X. XỬ LÝ BỀ MẶT > Phun bi' },
      { code: 'PHOT_PHAT', name: 'Phốt phát', path: 'X. XỬ LÝ BỀ MẶT > Phốt phát' },
      { code: 'ED', name: 'ED', path: 'X. XỬ LÝ BỀ MẶT > ED' },
      { code: 'XI_MA', name: 'Xi mạ', path: 'X. XỬ LÝ BỀ MẶT > Xi mạ' },
      { code: 'SON_BOT', name: 'Sơn bột', path: 'X. XỬ LÝ BỀ MẶT > Sơn bột' },
      { code: 'SON_MAU', name: 'Sơn màu', path: 'X. XỬ LÝ BỀ MẶT > Sơn màu' },
      { code: 'GAC_THUNG', name: 'Gác thùng', path: 'Gác Thùng' },
      { code: 'KHO', name: 'Kho THCK', path: 'Kho THCK', kind: 'KHO_CHUYEN' },
    ],
  },
  {
    header: 'NMK',
    prefix: 'NMK',
    factory: 'NMK',
    defaultKind: 'SAN_XUAT',
    stages: [
      { code: 'PHAY_CO', name: 'Phay cơ', path: 'Gia công > Phay cơ' },
      { code: 'TIEN_CO', name: 'Tiện cơ', path: 'Gia công > Tiện cơ' },
      { code: 'KHOAN_LO_SAU', name: 'Khoan lỗ sâu CNC', path: 'Gia công > Khoan lỗ sâu CNC' },
      { code: 'PHAY_CNC', name: 'Phay CNC', path: 'Gia công > Phay CNC' },
      { code: 'LAM_NGUOI', name: 'Làm nguội', path: 'Gia công > Làm nguội' },
      { code: 'NHIET_LUYEN', name: 'Nhiệt luyện SKD', path: 'Gia công > Nhiệt luyện SKD' },
      { code: 'MAI_PHANG', name: 'Mài mặt phẳng', path: 'Gia công > Mài mặt phẳng' },
      { code: 'CAT_DAY', name: 'Cắt dây', path: 'Gia công > Cắt dây' },
      { code: 'BAN_DIEN', name: 'Bắn điện', path: 'Gia công > Bắn điện' },
      { code: 'KIEM_TRA', name: 'Kiểm tra', path: 'Gia công > Kiểm tra' },
      { code: 'LAP_RAP', name: 'Lắp ráp', path: 'Gia công > Lắp ráp' },
      { code: 'THU_KHUON', name: 'Thử khuôn', path: 'Gia công > Thử Khuôn' },
      { code: 'KHO', name: 'Kho NMK', path: 'Kho', kind: 'KHO_CHUYEN' },
    ],
  },
  {
    header: 'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO',
    prefix: 'KTV',
    factory: null,
    externalUnit: 'KTV',
    defaultKind: 'BEN_NGOAI',
    note: 'Giai đoạn 1: Khung thân vỏ (KTV) là đơn vị bên ngoài',
    stages: [
      { code: 'DOT_CNC', name: 'Đột CNC', path: 'Gia Công > Đột CNC' },
      { code: 'DAP', name: 'Dập', path: 'Gia Công > Dập' },
      { code: 'LASER_3D', name: 'Laser 3D', path: 'Gia Công > Laser 3D' },
      { code: 'HAN_DAI_OC', name: 'Hàn đai ốc', path: 'Gia Công > Hàn > Hàn đai ốc' },
      { code: 'HAN_BAM', name: 'Hàn bấm', path: 'Gia Công > Hàn > Hàn Bấm' },
      { code: 'HAN_CO2', name: 'Hàn CO2', path: 'Gia Công > Hàn > Hàn CO2' },
      { code: 'TAN_CHASSIS', name: 'Chuyền tán chassis', path: 'Gia Công > Chuyền tán chassis' },
      { code: 'GAP_MI', name: 'Gấp mí', path: 'Gấp mí' },
      { code: 'KHO', name: 'Kho KTV', path: 'Kho KTV', kind: 'KHO_CHUYEN' },
    ],
  },
  {
    header: 'Thiết Bị Chuyên Dụng',
    prefix: 'TBCD',
    factory: 'TBCD',
    defaultKind: 'SAN_XUAT',
    stages: [
      { code: 'KHO_NHAN', name: 'Kho (VT đầu vào)', path: 'Kho (VT đầu vào)', kind: 'KHO_NHAN' },
      { code: 'LASER_TAM', name: 'Laser thép tấm', path: 'Processing billet/ Tạo phôi > Laser thép tấm' },
      { code: 'LASER_HINH', name: 'Laser thép hình', path: 'Processing billet/ Tạo phôi > Laser thép hình' },
      { code: 'CAT_OXY', name: 'Cắt oxy-gas', path: 'Processing billet/ Tạo phôi > Cắt oxy-gas' },
      { code: 'CUA_VONG', name: 'Cưa vòng', path: 'Processing billet/ Tạo phôi > Cưa vòng' },
      { code: 'PLASMA_TAY', name: 'Plasma tay', path: 'Processing billet/ Tạo phôi > Plasma tay' },
      { code: 'VAT_MEP', name: 'Vát mép', path: 'Processing billet/ Tạo phôi > Vát mép', aliases: ['Processing billet/ Tạo phôi > VM'] },
      { code: 'KHOAN_TARO', name: 'Khoan taro', path: 'Processing billet/ Tạo phôi > Khoan Taro' },
      { code: 'CHAN', name: 'Chấn', path: 'Processing billet/ Tạo phôi > Chấn' },
      { code: 'LOC_UON', name: 'Lốc/Uốn/Ống gió', path: 'Processing billet/ Tạo phôi > Lốc/ Uốn/Ống gió' },
      { code: 'LOE_ONG', name: 'Loe ống', path: 'Processing billet/ Tạo phôi > Loe ống' },
      { code: 'HAN_CNN', name: 'Hàn CNN (công nông nghiệp)', path: 'Weld/ Hàn > CNN & CCCD > CNN' },
      { code: 'HAN_CCCD', name: 'Hàn CCCD (cơ cấu chuyên dụng)', path: 'Weld/ Hàn > CNN & CCCD > CCCD' },
      { code: 'HAN_KLM', name: 'Hàn KLM (kim loại màu)', path: 'Weld/ Hàn > CNN & CCCD > KLM' },
      { code: 'HAN_KCT', name: 'Hàn KCT (kết cấu thép)', path: 'Weld/ Hàn > KCT & TBNC > KCT' },
      { code: 'HAN_TBNC', name: 'Hàn TBNC (thiết bị nâng chuyển)', path: 'Weld/ Hàn > KCT & TBNC > TBNC' },
      { code: 'PHUN_BI', name: 'Phun bi', path: 'Paint/ Sơn > Phun bi' },
      { code: 'PHUN_THUY_TINH', name: 'Phun thủy tinh', path: 'Paint/ Sơn > Phun thuỷ tinh', aliases: ['Paint/ Sơn > Phun thủy tinh'] },
      { code: 'SON_MAU', name: 'Sơn màu', path: 'Paint/ Sơn > Sơn màu' },
      {
        code: 'KHO_XUAT',
        name: 'Kho (xuất vật tư gia công ngoài NM)',
        path: 'Kho (Xuất vật tư gia công ngoài nhà máy)',
        kind: 'KHO_XUAT',
      },
      { code: 'TOP_ONG', name: 'Tóp ống', path: 'Assembly workshop/ X. Lắp Ráp > Tóp ống' },
      { code: 'NOI_BANG_TAI', name: 'Nối băng tải', path: 'Assembly workshop/ X. Lắp Ráp > Nối băng tải' },
      { code: 'LR_CNN', name: 'Lắp ráp TB CNN', path: 'Assembly workshop/ X. Lắp Ráp > TB CNN' },
      { code: 'LR_CCCD', name: 'Lắp ráp CCCD', path: 'Assembly workshop/ X. Lắp Ráp > CCCD' },
      {
        code: 'DONG_KIEN',
        name: 'Đóng kiện',
        path: 'Warehouse/ Kho > Đóng kiện',
        kind: 'SAN_XUAT',
        note: 'Là công đoạn thực, có tính vào % tiến độ',
      },
      {
        code: 'GIAO_KHACH',
        name: 'Giao hàng',
        path: 'Warehouse/ Kho > Giao hàng',
        kind: 'GIAO_KHACH',
        note: 'Mốc giao khách, không tính vào %',
      },
      { code: 'LAP_DAT', name: 'Lắp đặt', path: 'Lắp đặt' },
    ],
  },
  {
    // Xưởng SX Thiết bị dân dụng (trước là Tổng công ty TBCK Dân dụng) nay thuộc THCK
    // → các bước của khối này tính là bước THCK
    header: 'Xưởng Sản xuất Thiết bị dân dụng',
    headerAliases: ['TỔNG CÔNG TY THIẾT BỊ CƠ KHÍ DÂN DỤNG'],
    prefix: 'THCK',
    factory: 'THCK',
    defaultKind: 'SAN_XUAT',
    note: 'Xưởng SX Thiết bị dân dụng (trước là TCT TBCK Dân dụng) nay thuộc THCK',
    stages: [
      {
        code: 'DD_HAN_KX_GHE',
        name: 'Hàn KX ghế DL (DD)',
        path: 'TỔ SẢN XUẤT LKCK Ô TÔ > Hàn KX Ghế DL',
        aliases: ['X. SẢN XUẤT LKCK Ô TÔ > Hàn KX Ghế DL'],
      },
      {
        code: 'DD_HAN_ONG_XA',
        name: 'Hàn ống xả (DD)',
        path: 'TỔ SẢN XUẤT LKCK Ô TÔ > Hàn Ống xả',
        aliases: ['X. SẢN XUẤT LKCK Ô TÔ > Hàn Ống xả'],
      },
      {
        code: 'DD_HAN_LK_TAI',
        name: 'Hàn LK Tải/Bus, Lốc (DD)',
        path: 'TỔ SẢN XUẤT LKCK Ô TÔ > Hàn LK Tải/Bus, Lốc',
        aliases: ['X. SẢN XUẤT LKCK Ô TÔ > Hàn LK Tải/Bus, Lốc'],
      },
      {
        code: 'DD_HAN_KCKL',
        name: 'Hàn KC kim loại & TBCN (DD)',
        path: 'Tổ. SẢN XUẤT SP TRONG NƯỚC > Hàn kết cấu kim loại & TBCN',
        aliases: ['X. SẢN XUẤT SP TRONG NƯỚC > Hàn kết cấu kim loại & TBCN'],
      },
      {
        code: 'DD_HAN_KLM',
        name: 'Hàn kim loại màu (DD)',
        path: 'Tổ. SẢN XUẤT SP TRONG NƯỚC > Hàn Kim loại màu',
        aliases: ['X. SẢN XUẤT SP TRONG NƯỚC > Hàn Kim loại màu'],
      },
      {
        code: 'DD_HAN_SP_XK',
        name: 'Hàn SP xuất khẩu (DD)',
        path: 'Tổ. SẢN XUẤT SP NƯỚC NGOÀI > Hàn SP xuất khẩu',
        aliases: ['X. SẢN XUẤT SP NƯỚC NGOÀI > Hàn SP xuất khẩu'],
      },
      {
        code: 'DD_LR_SP_NN',
        name: 'Lắp ráp SP nước ngoài (DD)',
        path: 'Tổ. SẢN XUẤT SP NƯỚC NGOÀI > Lắp ráp SP nước ngoài',
        aliases: ['X. SẢN XUẤT SP NƯỚC NGOÀI > Lắp ráp SP nước ngoài'],
      },
      { code: 'DD_SON_BOT', name: 'Sơn bột (DD)', path: 'Xưởng Sơn > Sơn bột' },
      { code: 'DD_SON_MAU', name: 'Sơn màu (DD)', path: 'Xưởng Sơn > Sơn màu' },
      { code: 'KHO_TBDD', name: 'Kho TBDD', path: 'Kho TBDD', kind: 'KHO_CHUYEN' },
    ],
  },
  {
    header: 'SMRM',
    prefix: 'SMRM',
    factory: null,
    externalUnit: 'SMRM',
    defaultKind: 'BEN_NGOAI',
    note: 'Giai đoạn 1: NM Sơ mi rơ moóc (SMRM) là đơn vị bên ngoài',
    stages: [
      { code: 'XH_LKR', name: 'XH LKR (SMRM)', path: 'XH LKR' },
      { code: 'XH_KX', name: 'XH KX (SMRM)', path: 'XH KX' },
      { code: 'LAP_RAP', name: 'X-Lắp ráp (SMRM)', path: 'X-Lắp ráp' },
      { code: 'KIEM_DINH', name: 'Kiểm định (SMRM)', path: 'Kiểm định' },
      { code: 'DONG_KIEN', name: 'Đóng kiện (SMRM)', path: 'Đóng kiện' },
      { code: 'KHO', name: 'Kho SMRM', path: 'Kho', kind: 'KHO_CHUYEN' },
    ],
  },
  {
    header: 'NM KHÁC',
    prefix: 'NGOAI',
    factory: null,
    externalUnit: 'NM khác',
    defaultKind: 'BEN_NGOAI',
    stages: [
      { code: 'COMPOSITE', name: 'NM Composite', path: 'NM Composite' },
      { code: 'CO_DIEN', name: 'NM Cơ điện', path: 'NM Cơ điện' },
      { code: 'NOI_THAT', name: 'NM Nội thất', path: 'NM Nội thất' },
      { code: 'KHO_NM_KHAC', name: 'Kho NM khác', path: 'Kho NM khác', kind: 'KHO_CHUYEN' },
    ],
  },
  {
    header: 'NCC Ngoài',
    prefix: 'NGOAI',
    factory: null,
    externalUnit: 'NCC ngoài',
    defaultKind: 'BEN_NGOAI',
    stages: [
      {
        code: 'MA_KEM',
        name: 'Mạ kẽm nhúng nóng',
        path: 'Mã kẽm Nhúng nóng', // file chuẩn đang ghi "Mã kẽm"
        aliases: ['Mạ kẽm nhúng nóng'],
      },
      { code: 'GIA_CONG', name: 'Gia công ngoài (NCC)', path: 'Gia công…', aliases: ['Gia công...', 'Gia công'] },
    ],
  },
];

function buildDefaultStages(): ProcessStage[] {
  const out: ProcessStage[] = [];
  let order = 0;
  for (const block of BLOCKS) {
    for (const st of block.stages) {
      order += 1;
      const code = `${block.prefix}.${st.code}`;
      const workshop = st.path.includes('>') ? st.path.split('>')[0].trim() : undefined;
      out.push({
        id: code,
        code,
        name: st.name,
        factory: block.factory,
        externalUnit: block.externalUnit,
        workshop,
        kind: st.kind ?? block.defaultKind,
        aliases: [block.header, ...(block.headerAliases ?? [])].flatMap((h) =>
          [st.path, ...(st.aliases ?? [])].map((p) => `${h} > ${p}`)
        ),
        sortOrder: order * 10,
        active: true,
        note: st.note ?? block.note,
      });
    }
  }
  return out;
}

/** Bảng ánh xạ mặc định (khớp với tiêu đề file BOM_CHUAN.xlsx) */
export const DEFAULT_PROCESS_STAGES: ProcessStage[] = buildDefaultStages();

/** Tiêu đề hàng 4 của các khối công đoạn (dùng khi đọc file BOM để biết cột nào thuộc khối công đoạn) */
export const PROCESS_BLOCK_HEADERS: string[] = BLOCKS.flatMap((b) => [b.header, ...(b.headerAliases ?? [])]);

/**
 * Gộp bảng mặc định với các mã ADMIN đã sửa/thêm (đè theo `id`).
 * Mã ADMIN đã tắt (`active: false`) vẫn nằm trong danh sách nhưng không được dùng để so khớp.
 */
export function mergeProcessStages(defaults: ProcessStage[], overrides: ProcessStage[]): ProcessStage[] {
  const map = new Map<string, ProcessStage>();
  defaults.forEach((s) => map.set(s.id, s));
  overrides.forEach((o) => {
    const base = map.get(o.id);
    map.set(o.id, base ? { ...base, ...o, isCustom: base.isCustom } : { ...o, isCustom: true });
  });
  return Array.from(map.values()).sort((a, b) => a.sortOrder - b.sortOrder || a.code.localeCompare(b.code));
}

export interface ProcessStageMatcher {
  /** Tìm mã công đoạn theo đường dẫn tiêu đề đầy đủ; null nếu không khớp */
  match: (headerPath: string) => ProcessStage | null;
  byCode: Map<string, ProcessStage>;
}

function firstAndLast(path: string): string | null {
  const parts = normalizeHeaderText(path).split(' > ').filter(Boolean);
  if (parts.length < 2) return null;
  return `${parts[0]} > ${parts[parts.length - 1]}`;
}

/**
 * Tạo bộ so khớp tiêu đề → mã công đoạn.
 * Thứ tự: (1) khớp nguyên đường dẫn; (2) khớp "Khối > tên công đoạn" nếu tên đó là duy nhất trong khối
 * (giúp file có thêm/bớt tầng xưởng vẫn nhận đúng).
 */
export function createProcessStageMatcher(stages: ProcessStage[]): ProcessStageMatcher {
  const exact = new Map<string, ProcessStage>();
  const shortCount = new Map<string, number>();
  const shortMap = new Map<string, ProcessStage>();
  const byCode = new Map<string, ProcessStage>();

  stages.forEach((s) => byCode.set(s.code, s));
  stages
    .filter((s) => s.active)
    .forEach((s) => {
      const shortKeysOfStage = new Set<string>();
      s.aliases.forEach((a) => {
        const key = normalizeHeaderText(a);
        if (key && !exact.has(key)) exact.set(key, s);
        const sk = firstAndLast(a);
        if (sk) shortKeysOfStage.add(sk);
      });
      shortKeysOfStage.forEach((sk) => {
        shortCount.set(sk, (shortCount.get(sk) ?? 0) + 1);
        shortMap.set(sk, s);
      });
    });

  return {
    byCode,
    match: (headerPath: string) => {
      const key = normalizeHeaderText(headerPath);
      if (!key) return null;
      const hit = exact.get(key);
      if (hit) return hit;
      const sk = firstAndLast(headerPath);
      if (sk && shortCount.get(sk) === 1) return shortMap.get(sk) ?? null;
      return null;
    },
  };
}

/** Nhãn hiển thị chủ thể thực hiện của một mã công đoạn */
export function getStageOwnerLabel(stage: Pick<ProcessStage, 'factory' | 'externalUnit'>): string {
  return stage.factory ?? `Ngoài: ${stage.externalUnit || 'không rõ'}`;
}
