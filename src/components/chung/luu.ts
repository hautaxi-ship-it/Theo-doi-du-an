'use client';

// Nhớ lựa chọn giao diện (bộ lọc, cột hiển thị…) theo NGƯỜI DÙNG trên máy này. Không lưu dữ liệu nghiệp vụ.
import { useCallback, useEffect, useState } from 'react';
import { useAuth } from '@/context/AuthContext';

export function useLuu<T>(key: string, macDinh: T): [T, (v: T | ((cu: T) => T)) => void] {
  const { profile } = useAuth();
  const k = `thaco_ui:${profile?.id || 'chung'}:${key}`;
  const [v, setV] = useState<T>(() => doc(k, macDinh));
  useEffect(() => {
    setV(doc(k, macDinh));
    // macDinh là giá trị khởi tạo, không theo dõi
  }, [k]); // eslint-disable-line react-hooks/exhaustive-deps
  const set = useCallback(
    (x: T | ((cu: T) => T)) =>
      setV((cu) => {
        const moi = typeof x === 'function' ? (x as (c: T) => T)(cu) : x;
        try {
          localStorage.setItem(k, JSON.stringify(moi));
        } catch {
          /* đầy bộ nhớ hoặc bị chặn: bỏ qua */
        }
        return moi;
      }),
    [k]
  );
  return [v, set];
}

function doc<T>(k: string, macDinh: T): T {
  if (typeof window === 'undefined') return macDinh;
  try {
    const s = localStorage.getItem(k);
    return s ? (JSON.parse(s) as T) : macDinh;
  } catch {
    return macDinh;
  }
}
