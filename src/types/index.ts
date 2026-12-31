// Kiểu dữ liệu trả về từ các hàm SQL (RPC) trên Supabase. Tên trường giữ nguyên như SQL.

export type PlantCode = 'THCK' | 'NMK' | 'TBCD' | 'KHOI';

export const PLANT_OPTIONS: { code: PlantCode; label: string }[] = [
  { code: 'THCK', label: 'THCK' },
  { code: 'NMK', label: 'NMK' },
  { code: 'TBCD', label: 'TBCD' },
  { code: 'KHOI', label: 'Khối (Ban Kế hoạch Khối)' },
];

export type IoTitle = 'CV_KH' | 'TBP_KH' | 'TP_KH' | 'KE_TOAN' | 'LANH_DAO';

export const IO_TITLE_OPTIONS: { code: IoTitle; label: string }[] = [
  { code: 'CV_KH', label: 'Chuyên viên KH (lập IO)' },
  { code: 'TBP_KH', label: 'TBP Kế hoạch (kiểm tra kế hoạch, ký nháy IO)' },
  { code: 'TP_KH', label: 'TP Kế hoạch (duyệt LSX và kế hoạch, kiểm tra IO)' },
  { code: 'KE_TOAN', label: 'Kế toán nhà máy' },
  { code: 'LANH_DAO', label: 'Lãnh đạo (duyệt)' },
];

export function ioTitleLabel(code: string | null | undefined): string {
  return IO_TITLE_OPTIONS.find((o) => o.code === code)?.label || '—';
}

export function plantLabel(code: string | null | undefined): string {
  return code === 'KHOI' ? 'Khối' : code || '—';
}

/** my_profile() */
export interface MyProfile {
  /** nhà máy được xem số liệu (0036) */
  nm: string[];
  id: string;
  msnv: string;
  full_name: string;
  role: 'admin' | 'user' | 'manager' | 'qc';
  cv: string | null;
  plant: PlantCode;
  io_title: IoTitle | null;
  locked: boolean;
  must_change_pw: boolean;
  rights: string[];
}

/** app_boot() — chỉ các phần đang dùng */
export interface AppBoot {
  now?: string;
  stages: { name: string; seq: number }[];
  settings?: Record<string, unknown>;
}

/** cat_view() */
export interface CatPlant {
  code: string;
  name: string;
  internal: boolean;
  active: boolean;
  seq: number;
  aliases: { alias: string; workshop: string | null; workshop_name: string | null; note: string | null }[];
}
export type StageKind = 'SAN_XUAT' | 'KHO' | 'GIAO_HANG' | 'BEN_NGOAI';
export const STAGE_KIND_LABEL: Record<StageKind, string> = {
  SAN_XUAT: 'Sản xuất',
  KHO: 'Kho',
  GIAO_HANG: 'Giao hàng',
  BEN_NGOAI: 'Bên ngoài',
};
export interface CatStage {
  name: string;
  seq: number;
  fac: string | null;
  plant: string | null;
  internal: boolean | null;
  workshop: string | null;
  workshop_name: string | null;
  kind: StageKind;
  kind_auto: StageKind;
  group: string | null;
}
export interface CatView {
  plants: CatPlant[];
  fac_names: { name: string; plant: string | null; workshop: string | null }[];
  groups: { id: string; name: string; n_stages: number }[];
  stages: CatStage[];
  units: { name: string; tax?: string; [k: string]: unknown }[];
  lines: { code: string; name: string }[];
  cat_map: { old_code: string; new_code: string; note: string | null; updated_at: string; updated_by: string | null }[];
  processes: { id: string; name: string; stages: string[]; seq: number }[];
}

/** lsx_plan_list() */
export interface LsxPlanRow {
  code: string;
  /** nhà máy pháp nhân mà LSX đang chờ IO (PO chỉ đứng pháp nhân) */
  cho_io?: string | null;
  yyyymm: string;
  seq: number;
  plant: string;
  line: string;
  kind: 'L' | 'M' | 'F';
  po: string;
  order_name: string;
  origin_code: string | null;
  status: 'DANG_CHAY' | 'TAM_DUNG' | 'HUY' | 'HOAN_THANH';
  created_at: string;
  created_name: string | null;
  n_items: number;
  pct: number | null;
  /** 0027: nguồn phát sinh */
  src: LsxSrc;
  req_no: string | null;
  req_approver: string | null;
  req_date: string | null;
  req_file: string | null;
  purpose: string | null;
  note: string | null;
  /** Nguồn BLD: TP KH đã duyệt đề xuất */
  approved_name: string | null;
  approved_at: string | null;
  n_po_changes: number;
  /** 0060: trạng thái như trang Kế hoạch, cột PO, lý do chưa in được nhãn */
  tt: 'NHAP' | 'CHO_DUYET' | 'PHAT_HANH' | 'DANG_SX' | 'HOAN_THANH' | 'DUNG' | 'HUY';
  gom: boolean;
  sx_truoc: boolean;
  chan: string | null;
  po_nhan: string;
  pos: string[];
}
/** lsx_in_tt: thông tin LSX theo mã cho danh sách chi tiết */
export type LsxInTt = Pick<LsxPlanRow, 'tt' | 'chan' | 'po_nhan' | 'pos'>;
export type LsxSrc = 'PO' | 'PHIEU' | 'BLD' | 'DU_BAO';
export const LSX_SRC_LABEL: Record<LsxSrc, string> = {
  PO: 'PO khách hàng',
  PHIEU: 'Phiếu yêu cầu BLĐ',
  BLD: 'Chỉ đạo BLĐ',
  DU_BAO: 'Theo dự báo',
};
export const LSX_KIND_LABEL: Record<string, string> = { L: 'Hàng loạt', M: 'Mẫu', F: 'Lỗi (F)' };
export const LSX_STATUS_LABEL: Record<string, string> = {
  DANG_CHAY: 'Đang chạy',
  TAM_DUNG: 'Tạm dừng',
  HUY: 'Đã hủy',
  HOAN_THANH: 'Hoàn thành',
};

/** data_page() */
export type StepStatus = 'todo' | 'doing' | 'late' | 'done';
export interface DataStep {
  k: number;
  stage: string;
  visit: number;
  cum: number;
  due: string | null;
  status: StepStatus;
}
export interface DataRow {
  id: string;
  lsx: string;
  po: string;
  item_no: string;
  part_code: string;
  part_name: string | null;
  qty: number;
  sp: number | null;
  rem: number;
  order_name: string | null;
  material: string | null;
  mat_desc: string | null;
  kl_dh: number | null;
  delivery_date: string | null;
  due: string | null;
  imp_name: string | null;
  imp_at: string | null;
  steps: DataStep[];
  lbl_qty: number;
}
export interface DataPage {
  rows: DataRow[];
  next: string | null;
  total: number;
  facets: { st: Record<StepStatus, number>; dl: { dl: number; wip: number; nw: number } };
}
export const STEP_STATUS_LABEL: Record<StepStatus, string> = {
  todo: 'Chưa làm',
  doing: 'Đang làm',
  late: 'Trễ hạn',
  done: 'Hoàn thành',
};

/** nv_list() */
export interface NhanSuRow {
  /** phạm vi được cấp riêng; null = theo nhà máy của người dùng */
  xem_nm: string[] | null;
  id: string;
  msnv: string;
  full_name: string;
  plant: PlantCode;
  cv: string | null;
  cv_name: string | null;
  role: string;
  io_title: IoTitle | null;
  locked: boolean;
  must_change_pw: boolean;
  msnv_ok: boolean;
}
export interface NhanSuList {
  rows: NhanSuRow[];
  roles: { cv: string; name: string }[];
}

/* ---------------------------------------------------------------------------------------------------------------
 * Mốc 2 — tiến độ sản xuất (0029). Tên trường giữ đúng như SQL.
 * ------------------------------------------------------------------------------------------------------------- */

/** tdq_stages() */
export interface TdqStage {
  name: string;
  seq: number;
  plant: string | null;
  internal: boolean | null;
  workshop: string | null;
  workshop_name: string | null;
  kind: string;
  /** thuộc nhà máy đang theo dõi (cấu hình tracked_plants) */
  tracked: boolean;
}
export interface TdqStages {
  stages: TdqStage[];
  mine: string[];
  /** nhà máy theo dõi chi tiết (app_settings 'tracked_plants', mặc định THCK, NMK, TBCD) */
  tracked: string[];
  plants: { code: string; name: string; internal: boolean; tracked: boolean }[];
}

/** Mã lọc chung cho mọi đơn vị không theo dõi (bên ngoài) */
export const PLANT_NGOAI = 'NGOAI';
export function plantTqLabel(code: string | null | undefined): string {
  return code === PLANT_NGOAI ? 'Bên ngoài' : code || '—';
}

/** Loại chuyển giao (cg_kind) */
export type CgKind = 'NHA_MAY' | 'BEN_NGOAI' | 'XUONG' | 'CUNG';
export const CG_KIND_LABEL: Record<CgKind, string> = {
  NHA_MAY: 'Chuyển nhà máy',
  BEN_NGOAI: 'Bước bên ngoài',
  XUONG: 'THCK ↔ Xưởng Dân dụng',
  CUNG: 'Cùng xưởng',
};
export const CG_KIND_CLS: Record<CgKind, string> = {
  NHA_MAY: 'bg-orange-50 text-orange-700',
  BEN_NGOAI: 'bg-fuchsia-50 text-fuchsia-700',
  XUONG: 'bg-sky-50 text-sky-700',
  CUNG: 'bg-slate-100 text-slate-500',
};

export interface ScanItem {
  id: string;
  lsx: string;
  po: string;
  item_no: string;
  part_code: string;
  part_name: string;
  qty: number;
  order_name?: string | null;
  tech_note?: string | null;
}
export interface ScanStepState {
  stage: string;
  visit: number;
  k: number;
  cum: number;
  status: StepStatus;
  due: string | null;
  auto?: number;
}
/** scan_lookup() = resolve_scan() của hệ thống cũ + số đã báo thật, số tối đa được ghi, nhãn cũ */
export interface ScanLookup {
  ok: boolean;
  err?: string;
  dup?: boolean;
  off?: boolean;
  old_label?: boolean;
  code_new?: string;
  item?: ScanItem;
  step?: { visit: number; k: number; cum: number; remaining: number; auto?: number };
  prev?: { stage: string; visit: number; cum: number } | null;
  next?: { stage: string; visit: number } | null;
  /** SL/ĐH − lũy kế hiệu lực (gợi ý của hệ thống cũ) */
  suggest?: number;
  /** SL/ĐH − số đã báo thật (máy chủ chặn theo số này) */
  max?: number;
  /** số đã báo thật ở bước này (không gồm phần tự bù) */
  raw?: number;
  /** loại chuyển giao từ bước liền trước */
  kind?: CgKind | null;
  steps?: ScanStepState[];
}

/** ho_list / cg_list */
export interface CgItem {
  id: string;
  lsx: string;
  po: string;
  item_no: string;
  part_code: string;
  part_name: string;
  qty: number;
}
export interface CgRow {
  id: number;
  item: CgItem;
  from_stage: string;
  from_visit?: number;
  to_stage: string;
  to_visit: number;
  qty?: number;
  pend?: number;
  cap?: number;
  rcv_qty?: number;
  ret_qty?: number;
  last_note?: string | null;
  last_at?: string | null;
  last_by_name?: string | null;
  next?: { stage: string; visit: number } | null;
  kind: CgKind;
  /** nhà máy của bước nhận (tab Bị trả lại: bước giao); 'NGOAI' = bên ngoài */
  plant: string;
}
export interface CgBatch {
  batch_id: string;
  created_at: string;
  from_stage: string;
  to_stage: string;
  created_by_name: string | null;
  n: number;
  qty_pend: number;
  rows: CgRow[];
}
export interface CgListIn {
  batches: CgBatch[];
  next: string | null;
  stages: string[];
  total_rows?: number | null;
}
export interface CgListRows {
  rows: CgRow[];
  next: string | null;
  stages: string[];
  total?: number | null;
}

/** prog_log() */
export interface ProgLogRow {
  id: number;
  at: string;
  stage: string;
  visit: number;
  qty: number;
  plant: string | null;
  /** công đoạn của đơn vị bên ngoài */
  ext: boolean;
  user_msnv: string | null;
  user_name: string | null;
  mine: boolean;
  kind: 'QUET' | 'NHAN' | 'TRA_LAI';
  can_undo: boolean;
  item: { id: string; lsx: string; lsx_old: string | null; item_no: string; part_code: string; part_name: string; qty: number; cancelled: boolean };
}
export const PROG_KIND_LABEL: Record<ProgLogRow['kind'], string> = { QUET: 'Quét', NHAN: 'Nhận chuyển giao', TRA_LAI: 'Trả lại (trừ)' };

/** bc_tien_do() */
export interface BcRow {
  lsx: string;
  /** nhà máy tính tiến độ (bước bên ngoài tính vào nhà máy gửi đi) */
  plant: string | null;
  /** đơn vị thật của công đoạn */
  plant_real: string;
  /** bước của đơn vị bên ngoài */
  ext: boolean;
  /** phần tự bù theo công đoạn sau / cụm (lũy kế hiệu lực − đã báo thật) */
  auto: number;
  /** số lượt có tự bù (có thể đã quên quét) */
  n_auto: number;
  workshop_name: string | null;
  stage: string;
  kind: string;
  seq: number;
  n_items: number;
  req: number;
  done: number;
  pct: number;
  n_done: number;
  n_doing: number;
  n_todo: number;
  /** số LƯỢT công đoạn trễ hạn */
  n_late: number;
}
export interface BcTienDo {
  rows: BcRow[];
  lsx: { code: string; plant: string; kind: string; order_name: string; po: string }[];
  tracked: string[];
  today: string;
}

/** sx_tong_quan() (0057): khối lượng, giờ công chuẩn, lượt công đoạn của một LSX (toàn lệnh hoặc phần của một nhà máy) */
export interface SxSo {
  kg: number;
  kg_xong: number;
  thieu_kg: number;
  gio: number;
  gio_xong: number;
  thieu_gio: number;
  luot: number;
  luot_xong: number;
  /** giai đoạn sản xuất sớm nhất còn việc; null = đã xong */
  gd: number | null;
}
export interface SxLsx {
  code: string;
  plant: string;
  order_name: string | null;
  kind: string;
  tt: 'CHAY' | 'DUNG';
  delay: string | null;
  due: string | null;
  pct_kh: number;
  /** được mở trang chi tiết LSX */
  xem: boolean;
  n_items: number;
  tong: SxSo | null;
  nm: Record<string, SxSo>;
}
export interface SxBuoc {
  stage: string;
  plant: string;
  xuong: string | null;
  gd: number | null;
  cho_luot: number;
  cho_kg: number;
  cho_thieu_kg: number;
  nhan_luot: number;
  nhan_kg: number;
  nhan_thieu_kg: number;
  gio: number;
  thieu_gio: number;
  nang_luc: number | null;
}
export interface SxTongQuan {
  today: string;
  ds: SxLsx[];
  buoc: SxBuoc[];
  gd: { id: number; ten: string }[];
}

/** ovw_stats() của hệ thống cũ */
export interface OvwStats {
  days: { d: string; q: number }[];
  slow: { stage: string; pct: number; q: number; r: number; late: number }[];
}

// ---------------------------------------------------------------------------------------------------------------------
// Quản trị đơn hàng (0032). Số tiền = null khi người dùng không có quyền po.gia (máy chủ không trả).
// ---------------------------------------------------------------------------------------------------------------------
/** Giai đoạn vòng đời PO (mục 10.8) */
export type PoStage = 'TIEP_NHAN' | 'CHUAN_BI' | 'SAN_XUAT' | 'NGHIEM_THU' | 'GIAO_HANG' | 'HOAN_THANH';
export type PoStatus = PoStage | 'TAM_DUNG' | 'HUY';
/** Người phụ trách: id rỗng khi chỉ gõ tên (chưa có tài khoản) */
export interface PoNguoi {
  id: string | null;
  msnv: string | null;
  name: string;
}
export interface PoPerson {
  id: string;
  msnv: string;
  name: string;
  planner: boolean;
  me: boolean;
}
export type RiskLevel = 'THAP' | 'TB' | 'CAO';
export type RiskStatus = 'MO' | 'DANG_XL' | 'XONG';
export interface PoRisk {
  id: number;
  content: string;
  level: RiskLevel;
  owner: PoNguoi | null;
  due: string | null;
  status: RiskStatus;
  note: string | null;
  at: string;
  by_name: string | null;
}
export type DelayLevel = 'TRE' | 'NGUY_CO' | 'DUNG' | 'HOAN_THANH';
export type BbStatus = 'NHAP' | 'CHO_KT' | 'CHO_DUYET' | 'DA_DUYET' | 'TRA_LAI' | 'HUY';
export type QuoteStatus = 'NHAP' | 'DA_GUI' | 'CHAP_NHAN' | 'TU_CHOI';

export interface KhAttrs {
  path: string;
  thaco: boolean;
  xk: boolean | null;
  thi_truong: string | null;
  mien: string | null;
  tap_doan: string | null;
}
export interface KhNode {
  id: number;
  parent_id: number | null;
  name: string;
  tag: string | null;
  sort: number;
  n_po: number;
  n_late: number;
  usd: number | null;
  vnd: number | null;
}
export interface Customer {
  id: number;
  node_id: number;
  code: string;
  name: string;
  tax_code: string | null;
  address: string | null;
  contact: string | null;
  phone: string | null;
  email: string | null;
  is_node: boolean;
  active: boolean;
  is_demo: boolean;
  created_at: string;
  attrs: KhAttrs;
  n_po: number;
}
export interface KhTree {
  can_gia: boolean;
  nodes: KhNode[];
  customers: Customer[];
}
export interface DhLists {
  units: string[];
  customers: { id: number; code: string; name: string }[];
}
export interface DhFile {
  id: number;
  kind: 'FILE' | 'LINK';
  path: string | null;
  url: string | null;
  name: string;
  size: number | null;
  at: string;
  by_name: string | null;
  mine: boolean;
}
export interface DhLog {
  id: number;
  action: string;
  detail: string;
  money: string | null;
  at: string;
  by_name: string | null;
}
export interface PoRow {
  id: number;
  po_no: string;
  po_date: string;
  plant: string;
  project: string;
  customer_id: number;
  customer_code: string;
  customer_name: string;
  node_id: number;
  attrs: KhAttrs;
  status: PoStatus;
  status_reason: string | null;
  delay: DelayLevel | null;
  n_lines: number;
  qty: number;
  delivered: number;
  pct: number;
  due_min: string | null;
  due_max: string | null;
  next_due: string | null;
  n_batch: number;
  n_done: number;
  n_on_time: number;
  value_usd: number | null;
  value_vnd: number | null;
  stage: PoStage;
  stage_auto: PoStage;
  stage_manual: PoStage | null;
  received_date: string;
  contract_due: string | null;
  /** hạn giao hiển thị: theo hợp đồng, không có thì hạn muộn nhất của hạng mục */
  due: string | null;
  done_date: string | null;
  sales: PoNguoi | null;
  planner: PoNguoi | null;
  directive: string | null;
  /** NM đầu mối chỉ đứng pháp nhân, không sản xuất (0037) */
  chi_phap_nhan: boolean;
  units: { unit: string; qty: number }[];
  main_line: string | null;
  lsx_n: { n: number; l: number; m: number; f: number };
  n_risk_open: number;
  /** số hạng mục đã đủ thành phẩm */
  n_du_hang: number;
}
export interface PoLine {
  id: number;
  seq: number;
  name: string;
  code: string | null;
  qty: number;
  unit: string;
  due: string;
  price_usd: number | null;
  price_vnd: number | null;
  delivered: number;
  noted: number;
  prod: number;
  ready: number;
  qty_l: number;
  /** thành phẩm đã có cho dòng này (gồm phần phân bổ từ lệnh gom) */
  co: number;
}
export interface PoBatchLine {
  line_id: number;
  seq: number;
  name: string;
  unit: string;
  qty: number;
  delivered: number;
  noted: number;
  ready: number;
}
export interface PoBatch {
  id: number;
  no: number;
  due: string;
  note: string | null;
  lines: PoBatchLine[];
  qty: number;
  delivered: number;
  done: boolean;
  done_date: string | null;
  on_time: boolean | null;
  delay: DelayLevel | null;
}
export interface PoDetailData extends PoRow {
  can_gia: boolean;
  note: string | null;
  created_name: string | null;
  input_usd: number | null;
  input_vnd: number | null;
  lines: PoLine[];
  batches: PoBatch[];
  stage_reason: string | null;
  stage_at: string | null;
  stage_by_name: string | null;
  stage_suggest: boolean;
  stage_dates: Partial<Record<PoStage, string>>;
  co_plants: string[];
  risks: PoRisk[];
  lsx: {
    code: string;
    kind: string;
    src: string;
    status: string;
    order_name: string | null;
    plant: string;
    pct: number;
    n_items: number;
    late: boolean;
    lines: { line_id: number; qty: number }[];
  }[];
  notes: { id: number; doc_no: string; status: BbStatus; deliver_date: string; qty: number; created_name: string | null }[];
  comms: { id: number; content: string; at: string; by_name: string | null }[];
  files: DhFile[];
  logs: DhLog[];
}
export interface DeliveryRow extends PoBatch {
  po_id: number;
  po_no: string;
  customer_name: string;
  plant: string;
  status_manual: string | null;
}
export interface QuoteRow {
  id: number;
  quote_no: string;
  quote_date: string;
  valid_to: string | null;
  plant: string;
  project: string;
  status: QuoteStatus;
  reject_reason: string | null;
  po_id: number | null;
  note: string | null;
  customer_id: number;
  customer_name: string;
  customer_code: string;
  n_lines: number;
  value_usd: number | null;
  value_vnd: number | null;
}
export interface QuoteDetailData extends QuoteRow {
  can_gia: boolean;
  input_usd: number | null;
  input_vnd: number | null;
  lines: { id: number; name: string; code: string | null; qty: number; unit: string; due: string | null; price_usd: number | null; price_vnd: number | null }[];
  files: DhFile[];
  logs: DhLog[];
}
export interface BbRow {
  id: number;
  doc_no: string;
  status: BbStatus;
  deliver_date: string;
  note: string | null;
  po_id: number;
  po_no: string;
  plant: string;
  customer_name: string;
  delivery_id: number;
  batch_no: number;
  batch_due: string;
  reject_reason: string | null;
  created_name: string | null;
  created_at: string;
  checked_name: string | null;
  checked_at: string | null;
  approved_name: string | null;
  approved_at: string | null;
  qty: number;
  mine: boolean;
  can_check: boolean;
  can_approve: boolean;
  can_edit: boolean;
  customer_id: number;
  node_id: number;
  truck_no: string | null;
  driver: string | null;
  receiver: string | null;
  place: string | null;
  n_files: number;
  items: { name: string; unit: string; qty: number }[];
}
export interface BbDetailData extends BbRow {
  customer: { name: string; code: string; tax_code: string | null; address: string | null; contact: string | null; phone: string | null };
  lines: { line_id: number; seq: number; name: string; code: string | null; unit: string; qty: number; po_qty: number; before: number }[];
  files: DhFile[];
  logs: DhLog[];
}
export interface Contact {
  id?: number;
  customer_id?: number;
  is_demo?: boolean;
  name: string;
  title: string | null;
  phone: string | null;
  email: string | null;
}
export interface KhHoSo {
  comms: { id: number; content: string; at: string; by_name: string | null; po_id: number; po_no: string }[];
  files: (DhFile & { po_id: number; po_no: string })[];
  notes: BbRow[];
}
