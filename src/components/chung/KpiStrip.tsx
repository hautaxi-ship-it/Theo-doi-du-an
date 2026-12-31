'use client';

import React from 'react';
import { cn } from '@/lib/utils';
import { PLANT_TEXT } from './badges';

export interface Kpi {
  id: string;
  label: string;
  value: React.ReactNode;
  sub?: React.ReactNode;
  tone?: 'do' | 'cam' | 'xong';
  active?: boolean;
  /** Bấm thẻ để áp bộ lọc tương ứng */
  onClick?: () => void;
  href?: string;
  /** Dòng tách theo nhà máy (chỉ ở Toàn khối) */
  tach?: { plant: string; value: React.ReactNode }[];
  /** So với kỳ trước; thiếu một trong hai số thì không hiện */
  soSanh?: SoSanh;
}

export interface SoSanh {
  nay: number | null | undefined;
  truoc: number | null | undefined;
  /** tăng là tốt / xấu; bỏ trống thì không tô màu */
  tot?: 'tang' | 'giam';
  dinhDang?: (chenh: number) => string;
}

export function MuiTen({ nay, truoc, tot, dinhDang }: SoSanh) {
  if (nay === null || nay === undefined || truoc === null || truoc === undefined) return null;
  const d = nay - truoc;
  const mau = !d || !tot ? 'text-slate-500' : d > 0 === (tot === 'tang') ? 'text-emerald-600' : 'text-rose-600';
  const so = dinhDang ? dinhDang(Math.abs(d)) : Math.abs(d).toLocaleString('vi-VN', { maximumFractionDigits: 2 });
  return (
    <span className={cn('text-[11px] font-bold whitespace-nowrap', mau)} title={`Kỳ trước: ${dinhDang ? dinhDang(truoc) : truoc.toLocaleString('vi-VN')}`}>
      {d > 0 ? `▲ ${so}` : d < 0 ? `▼ ${so}` : '= 0'}
    </span>
  );
}

export function KpiCard({ label, value, sub, tone, active, onClick, href, tach, soSanh, loading }: Kpi & { loading?: boolean }) {
  const body = (
    <>
      <div className="text-[10px] font-bold uppercase text-slate-500 tracking-wide">{label}</div>
      {loading ? (
        <div className="h-7 w-16 rounded bg-slate-100 animate-pulse mt-1" />
      ) : (
        <div className="flex flex-wrap items-baseline gap-x-2 mt-0.5">
          <span className={cn('text-xl font-black', tone === 'do' ? 'text-rose-600' : tone === 'cam' ? 'text-amber-600' : tone === 'xong' ? 'text-emerald-600' : 'text-slate-900')}>{value}</span>
          {soSanh && <MuiTen {...soSanh} />}
        </div>
      )}
      {sub && !loading && <div className="text-[11px] text-slate-500">{sub}</div>}
      {tach && !loading && (
        <div className="grid grid-cols-3 gap-1 mt-2 pt-1.5 border-t border-slate-100">
          {tach.map((t) => (
            <div key={t.plant} className="min-w-0">
              <div className={cn('text-[9px] font-bold', PLANT_TEXT[t.plant])}>{t.plant}</div>
              <div className="text-[11px] font-bold text-slate-800 truncate">{t.value}</div>
            </div>
          ))}
        </div>
      )}
    </>
  );
  const cls = cn(
    'block text-left bg-white border rounded-xl shadow-2xs p-3 h-full w-full min-w-0',
    active ? 'border-blue-600 ring-2 ring-blue-500/30' : 'border-slate-200',
    (onClick || href) && 'hover:border-blue-400 transition'
  );
  if (href)
    return (
      <a href={href} className={cls}>
        {body}
      </a>
    );
  return onClick ? (
    <button type="button" className={cls} onClick={onClick} aria-pressed={active}>
      {body}
    </button>
  ) : (
    <div className={cls}>{body}</div>
  );
}

export function KpiStrip({ items, loading }: { items: Kpi[]; loading?: boolean }) {
  return (
    <div className={cn('grid grid-cols-2 gap-2 mb-3', items.length === 5 ? 'lg:grid-cols-5' : items.length === 6 ? 'lg:grid-cols-3' : 'lg:grid-cols-4')}>
      {items.map(({ id, ...k }) => (
        <KpiCard key={id} id={id} {...k} loading={loading} />
      ))}
    </div>
  );
}
