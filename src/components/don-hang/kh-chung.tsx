'use client';

// Chỉ số dùng chung của màn hình Khách hàng.
import React from 'react';
import { cn } from '@/lib/utils';
import type { DeliveryRow, PoRow } from '@/types';
import { PLANTS } from './common';

export type ChiSo = 'po' | 'usd' | 'vnd';
export const CHI_SO: Record<ChiSo, string> = { po: 'Số PO', usd: 'Giá trị USD', vnd: 'Giá trị VNĐ' };
export const NM_NHOM = [...PLANTS, 'Ngoài'];
/** Không bao giờ cộng lẫn USD với VNĐ */
export const giaTri = (rs: PoRow[], m: ChiSo) => (m === 'po' ? rs.length : rs.reduce((s, r) => s + Number((m === 'usd' ? r.value_usd : r.value_vnd) || 0), 0));
export const soGon = (v: number) =>
  v >= 1e9
    ? `${(v / 1e9).toLocaleString('vi-VN', { maximumFractionDigits: 2 })} tỷ`
    : v >= 1e6
    ? `${(v / 1e6).toLocaleString('vi-VN', { maximumFractionDigits: 1 })} tr`
    : v.toLocaleString('vi-VN', { maximumFractionDigits: 0 });

/** Đợt đã giao đủ từ ngày `tu` */
export function tiLeDungHan(dots: DeliveryRow[], tu = '') {
  const xong = dots.filter((b) => b.done && (b.done_date || '') >= tu);
  const dung = xong.filter((b) => b.on_time).length;
  return { tong: xong.length, dung, pct: xong.length ? Math.round((100 * dung) / xong.length) : null };
}

export function ChiSoChon({ value, onChange }: { value: ChiSo; onChange: (v: ChiSo) => void }) {
  return (
    <span className="inline-flex rounded-lg border border-slate-200 overflow-hidden" role="group" aria-label="Chỉ số">
      {(Object.keys(CHI_SO) as ChiSo[]).map((k) => (
        <button
          key={k}
          type="button"
          aria-pressed={value === k}
          onClick={() => onChange(k)}
          className={cn('px-2 py-1 text-[11px] font-semibold', value === k ? 'bg-blue-600 text-white' : 'text-slate-600 hover:bg-slate-50')}
        >
          {CHI_SO[k]}
        </button>
      ))}
    </span>
  );
}
