// Tài khoản đăng nhập bằng MSNV (chỉ chữ số). Bên trong Supabase Auth lưu dạng <MSNV>@nhanvien.vn
// (giống hệ thống cũ). Đuôi này là chi tiết nội bộ: KHÔNG hiển thị, KHÔNG yêu cầu người dùng nhập.
const DUOI_NOI_BO = '@nhanvien.vn';

export const MSNV_REGEX = /^[0-9]{3,20}$/;

/** Giữ lại chữ số (dùng cho ô nhập MSNV). */
export function chiChuSo(v: string): string {
  return v.replace(/\D+/g, '').slice(0, 20);
}

export function laMsnvHopLe(v: string): boolean {
  return MSNV_REGEX.test(v);
}

/** MSNV → email nội bộ để gọi Supabase Auth. */
export function msnvToEmail(msnv: string): string {
  return `${msnv.trim()}${DUOI_NOI_BO}`;
}

/** Email nội bộ → MSNV (cắt đuôi). Email khác giữ nguyên. */
export function msnvOf(email: string | null | undefined): string {
  const e = (email || '').trim();
  return e.toLowerCase().endsWith(DUOI_NOI_BO) ? e.slice(0, -DUOI_NOI_BO.length) : e;
}

/** Cách hiển thị chung một người: "MSNV · Họ tên". */
export function tenNguoiDung(msnv: string | null | undefined, hoTen: string | null | undefined): string {
  const ms = (msnv || '').trim();
  const ten = (hoTen || '').trim();
  if (ms && ten && ten !== ms) return `${ms} · ${ten}`;
  return ms || ten || '—';
}
