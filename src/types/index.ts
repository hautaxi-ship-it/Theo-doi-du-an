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
