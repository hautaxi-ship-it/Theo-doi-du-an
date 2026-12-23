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
  { code: 'TBP_KH', label: 'TBP Kế hoạch (ký nháy)' },
  { code: 'TP_KH', label: 'TP Kế hoạch (kiểm tra)' },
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
}
export type LsxSrc = 'PO' | 'PHIEU' | 'BLD';
export const LSX_SRC_LABEL: Record<LsxSrc, string> = {
  PO: 'PO khách hàng',
  PHIEU: 'Phiếu yêu cầu BLĐ',
  BLD: 'Chỉ đạo BLĐ',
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

/** tq_nha_may() */
export interface TqPlant {
  plant: string;
  name: string | null;
  internal: boolean | null;
  total: number;
  done: number;
  doing: number;
  late: number;
  todo: number;
  ho_wait: number;
}
export interface TqNhaMay {
  plants: TqPlant[];
  items: { total: number; done: number; doing: number; late: number; todo: number };
  handover: { plant: string; kind: CgKind; n: number; qty: number }[];
  tracked: string[];
  today: string;
}

/** ovw_stats() của hệ thống cũ */
export interface OvwStats {
  days: { d: string; q: number }[];
  slow: { stage: string; pct: number; q: number; r: number; late: number }[];
}

/* ---------------------------------------------------------------------------------------------------------------
 * Mốc 3 — quản lý lệnh (0031 + hàm cũ 0018 báo hủy, công nghệ máy). Tên trường giữ đúng như SQL.
 * ------------------------------------------------------------------------------------------------------------- */

/** tq_slow() — công đoạn chậm nhất, chỉ nhà máy theo dõi */
export interface TqSlow {
  stage: string;
  plant: string;
  pct: number;
  q: number;
  r: number;
  late: number;
}

/** lsx_proposal_list() */
export interface LsxProposal {
  id: string;
  plant: string;
  line: string;
  kind: 'L' | 'M';
  order_name: string;
  purpose: string;
  note: string | null;
  status: 'CHO_DUYET' | 'DA_DUYET' | 'TU_CHOI';
  created_at: string;
  created_by: string | null;
  created_name: string | null;
  decided_at: string | null;
  decided_name: string | null;
  decide_note: string | null;
  reject_reason: string | null;
  lsx_code: string | null;
  can_decide: boolean;
  can_approve: boolean;
  mine: boolean;
}
export const PROPOSAL_STATUS_LABEL: Record<LsxProposal['status'], string> = {
  CHO_DUYET: 'Chờ duyệt',
  DA_DUYET: 'Đã duyệt',
  TU_CHOI: 'Từ chối',
};

/** bom_stage_match() */
export interface BomMatchCol {
  key: string;
  plant: string | null;
  workshop: string | null;
  workshop_name: string | null;
  internal: boolean | null;
  stage: string | null;
  why: 'ok' | 'none' | 'fac' | 'many' | 'noplant';
  cand: string[];
  via?: string;
  stage_plant?: string | null;
  stage_kind?: string | null;
}
export interface BomMatch {
  cols: BomMatchCol[];
  stages: { name: string; plant: string | null; kind: string; group: string | null }[];
}
/** lsx_bom_import() */
export interface BomImportErr {
  row: number | string;
  err: string;
}
export interface BomImportCheck {
  ok: boolean;
  mode: 'check';
  n: number;
  n_new: number;
  n_existing: number;
  errors: BomImportErr[];
  lsx: string;
  po: string;
  dup: { n: number; at: string | null; by: string | null } | null;
}
export interface BomImportWrite {
  ok: boolean;
  mode: 'write';
  n: number;
  inserted: number;
  skipped: number;
  n_cum: number;
  lsx: string;
}
export interface LsxBomInfo {
  ver_rev: string | null;
  ver_issue: string | null;
  file_name: string | null;
  n_items: number;
  imported_at: string | null;
  imported_name: string | null;
}

/** data_page_off(): data_page + chi tiết đã hủy (off) */
export interface DataRowOff extends DataRow {
  off?: boolean;
  cancel_at?: string | null;
  cancel_name?: string | null;
  cancel_note?: string | null;
}

/** item_cancel() */
export interface CancelPreview {
  n: number;
  applied: boolean;
  locked: number;
  busy: number;
  why: Record<string, number>;
  ids?: string[];
  rows?: { id: string; lsx: string; item_no: string; part_code: string; part_name: string | null; qty: number; why: string[]; lock: boolean }[];
  lsx: { lsx: string; n: number; all: number; up: string | null; own: boolean }[];
}
/** Lý do không hủy được (item_busy) */
export const CANCEL_WHY_LABEL: Record<string, string> = {
  prog: 'đã có sản lượng',
  ho: 'đã chuyển giao / đang chờ nhận',
  bb: 'đã vào biên bản giao hàng',
  qc: 'đang có phiếu QC mở',
};

/** item_hist() */
export interface ItemHist {
  st?: string;
  log?: { a: 'import' | 'cancel' | 'restore' | 'gone'; at: string; by?: string | null; note?: string | null }[];
  qty_log: { at: string; by: string | null; old: number; new: number; done: number; reason: string }[];
  can_qty: boolean;
}

/** qr_log_get() */
export type QrLog = Record<string, { n: number; labels: number; last_at: string; last_by: string | null }>;
