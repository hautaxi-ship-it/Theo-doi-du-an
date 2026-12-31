'use client';

// Dữ liệu dùng chung cho trang Kế hoạch sản xuất, Gantt LSX → giai đoạn (0068)
import { useCallback, useEffect, useRef, useState } from 'react';
import { rpc } from '@/lib/supabase';
import type { Duyet } from './KhDuyet';

export const GD_TEN = ['', 'Hồ sơ kỹ thuật SX', 'Kiểm tra vật tư', 'Nesting', 'Giao việc máy', 'Tạo phôi', 'Định hình', 'Gia công cắt gọt', 'Hàn', 'Xử lý bề mặt', 'Vật tư mua ngoài', 'Lắp ráp', 'Đóng kiện', 'Giao hàng'];
export const GD_NGAN = ['', 'Hồ sơ', 'KT vật tư', 'Nesting', 'Giao máy', 'Tạo phôi', 'Định hình', 'Cắt gọt', 'Hàn', 'Bề mặt', 'Mua ngoài', 'Lắp ráp', 'Đóng kiện', 'Giao hàng'];
export const GDS = Array.from({ length: 13 }, (_, i) => i + 1);

export interface OGd { bd?: string | null; kt?: string | null; qua?: boolean; pct?: number; xong?: boolean; kt_kh?: string; dai?: boolean }
export interface Hang {
  code: string; plant: string; line: string; kind: string; name: string; dd: boolean; tt: string; delay: string | null; pct: number;
  han: string | null; kt: string | null; du: number | null; kh: Duyet['tt']; gd: Record<string, OGd>;
}
export interface Bang { today: string; con: number; rows: Hang[] }

export type TinhTrang = 'DUNG_KH' | 'NGUY_CO' | 'TRE' | 'DUNG';
export const TINH_TRANG: Record<TinhTrang, { ten: string; tone: 'xanh' | 'cam' | 'do' | 'xam' }> = {
  DUNG_KH: { ten: 'Đúng KH', tone: 'xanh' }, NGUY_CO: { ten: 'Nguy cơ', tone: 'cam' }, TRE: { ten: 'Trễ', tone: 'do' }, DUNG: { ten: 'Đang dừng', tone: 'xam' },
};
export const tinhTrang = (x: Hang): TinhTrang =>
  x.tt === 'DUNG' ? 'DUNG' : x.delay === 'TRE' || (x.du ?? 0) < 0 ? 'TRE' : x.delay === 'NGUY_CO' || x.du === 0 ? 'NGUY_CO' : 'DUNG_KH';

export type KieuO = 'xong' | 'dung' | 'tre' | 'dang' | 'cho' | 'khong';
export function kieuO(x: Hang, g: number, today: string): KieuO {
  const o = x.gd[g];
  if (!o) return 'khong';
  if (o.xong || o.qua || (o.pct ?? 0) >= 100) return 'xong';
  if (x.tt === 'DUNG') return 'dung';
  if (o.kt_kh && o.kt_kh < today) return 'tre';
  return (o.pct ?? 0) > 0 || (!!o.bd && o.bd <= today) ? 'dang' : 'cho';
}
/** Giai đoạn đang làm: giai đoạn xa nhất đã có số quét mà chưa xong; chưa quét thì giai đoạn chưa xong đầu tiên */
export function gdHienTai(x: Hang, today: string): number | null {
  const chua = GDS.filter((g) => !['khong', 'xong'].includes(kieuO(x, g, today)));
  const lam = chua.filter((g) => (x.gd[g]?.pct ?? 0) > 0);
  return lam.length ? lam[lam.length - 1] : (chua[0] ?? null);
}

/** Tính bù ở nền từng đợt; vai đợt báo một lần để đọc lại, dừng khi không giảm được nữa */
export async function tinhBu(con: number, conSong: () => boolean, nap: (con: number) => Promise<void>) {
  let truoc = con;
  for (let dot = 1; conSong() && truoc > 0; dot++) {
    const c = await rpc<number>('kh_tinh');
    const het = c === 0 || c >= truoc;
    if (het || dot % 5 === 0) await nap(c);
    if (het) return;
    truoc = c;
  }
}

/** Trang đọc ngay kết quả đã tính sẵn (kể cả của hôm trước), phần còn thiếu tính bù ở nền */
export function useKhBang() {
  const [data, setData] = useState<Bang | null>(null);
  const [error, setError] = useState<string | null>(null);
  const lan = useRef(0);
  const nap = useCallback(async (moi = false) => {
    const id = ++lan.current;
    const conSong = () => id === lan.current;
    setError(null);
    try {
      const doc = async (p: boolean) => {
        const r = await rpc<Bang>('kh_bang', { p_moi: p });
        if (conSong()) setData(r);
        return r;
      };
      const r = await doc(moi);
      await tinhBu(r.con, conSong, async () => void (await doc(false)));
    } catch (e) {
      if (conSong()) setError((e as Error).message);
    }
  }, []);
  useEffect(() => {
    void nap();
    return () => void lan.current++;
  }, [nap]);
  return { data, error, nap };
}

export interface OTai { plant: string; gd: number; w: number; tai: number; lsx: number }
export interface Tai { tu: string; so: number; con: number; khong_ct: number; rows: OTai[] }
export const mauTai = (p: number) => (p > 1 ? 'bg-rose-100 text-rose-700 font-bold' : p >= 0.85 ? 'bg-amber-100 text-amber-800 font-bold' : 'text-slate-800');
