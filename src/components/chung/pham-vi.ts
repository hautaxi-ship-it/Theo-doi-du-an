'use client';

// Phạm vi xem số liệu theo nhà máy (docs/quy-tac-nghiep-vu.md mục 11): một lựa chọn cho cả phần mềm,
// nhớ theo người dùng. Danh sách được xem do máy chủ trả (my_profile.nm); máy chủ cũng tự lọc dữ liệu.
import { useCallback, useSyncExternalStore } from 'react';
import { useAuth } from '@/context/AuthContext';

export const NHA_MAY = ['THCK', 'NMK', 'TBCD'] as const;
/** '' = Toàn khối */
export type PhamVi = '' | (typeof NHA_MAY)[number];

const nghe = new Set<() => void>();
const dangKy = (f: () => void) => {
  nghe.add(f);
  return () => void nghe.delete(f);
};
const doc = (k: string) => (typeof window === 'undefined' ? null : localStorage.getItem(k));

export function usePhamVi() {
  const { profile } = useAuth();
  const k = `thaco_ui:${profile?.id || 'chung'}:pham-vi`;
  const luu = useSyncExternalStore(
    dangKy,
    () => doc(k),
    () => null
  );
  const duoc = NHA_MAY.filter((p) => (profile?.nm || []).includes(p));
  const toanKhoi = duoc.length === NHA_MAY.length;
  const hopLe = (v: string | null): v is PhamVi => v !== null && (v === '' ? toanKhoi : duoc.includes(v as (typeof NHA_MAY)[number]));
  // mặc định: thuộc nhà máy nào thì thấy nhà máy đó, người của Khối thấy Toàn khối
  const macDinh: PhamVi = hopLe(profile?.plant || null) ? (profile!.plant as PhamVi) : toanKhoi ? '' : duoc[0] || '';
  const nm: PhamVi = hopLe(luu) ? luu : macDinh;
  const chon = useCallback(
    (v: PhamVi) => {
      localStorage.setItem(k, v);
      nghe.forEach((f) => f());
    },
    [k]
  );
  return {
    nm,
    chon,
    /** các nhà máy được xem */
    duoc,
    toanKhoi,
    /** nhà máy đang hiển thị: 1 nhà máy, hoặc mọi nhà máy được xem */
    hien: nm ? [nm] : duoc,
    trongPv: (p: string) => !nm || p === nm,
  };
}

/** Dòng tách theo nhà máy của một thẻ chỉ số; chỉ có ở Toàn khối */
export function tachNhaMay(pv: { nm: PhamVi; duoc: readonly string[] }, tinh: (p: string) => React.ReactNode) {
  return pv.nm || pv.duoc.length < 2 ? undefined : pv.duoc.map((p) => ({ plant: p, value: tinh(p) }));
}
