// Cân tải (lsx_can_tai): tỷ lệ tải của một công đoạn trong một tuần.
export interface TaiRow {
  stage: string;
  plant: string | null;
  workshop: string | null;
  cap: number | null;
  cells: { w: number; lsx: string; h: number }[];
}
export interface CanTai {
  tu: string;
  tuan: number;
  today: string;
  rows: TaiRow[];
}
export const gioTuan = (r: TaiRow, w: number) => r.cells.filter((c) => c.w === w).reduce((s, c) => s + Number(c.h), 0);
/** % tải; null khi công đoạn chưa nhập năng lực */
export const tyLe = (r: TaiRow, w: number) => (r.cap ? Math.round((100 * gioTuan(r, w)) / Number(r.cap)) : null);
