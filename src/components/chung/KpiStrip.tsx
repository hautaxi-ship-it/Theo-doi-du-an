'use client';

import React from 'react';
import { cn } from '@/lib/utils';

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
}

export function KpiStrip({ items, loading }: { items: Kpi[]; loading?: boolean }) {
  return (
    <div className={cn('grid grid-cols-2 gap-2 mb-3', items.length >= 5 ? 'lg:grid-cols-5' : 'lg:grid-cols-4')}>
      {items.map((k) => {
        const body = (
          <>
            <div className="text-[10px] font-bold uppercase text-slate-500 tracking-wide">{k.label}</div>
            {loading ? (
              <div className="h-7 w-16 rounded bg-slate-100 animate-pulse mt-1" />
            ) : (
              <div className={cn('text-xl font-black mt-0.5', k.tone === 'do' ? 'text-rose-600' : k.tone === 'cam' ? 'text-amber-600' : k.tone === 'xong' ? 'text-emerald-600' : 'text-slate-900')}>
                {k.value}
              </div>
            )}
            {k.sub && !loading && <div className="text-[11px] text-slate-500">{k.sub}</div>}
          </>
        );
        const cls = cn(
          'block text-left bg-white border rounded-xl shadow-2xs p-3 h-full w-full',
          k.active ? 'border-blue-600 ring-2 ring-blue-500/30' : 'border-slate-200',
          (k.onClick || k.href) && 'hover:border-blue-400 transition'
        );
        if (k.href)
          return (
            <a key={k.id} href={k.href} className={cls}>
              {body}
            </a>
          );
        return k.onClick ? (
          <button key={k.id} type="button" className={cls} onClick={k.onClick} aria-pressed={k.active}>
            {body}
          </button>
        ) : (
          <div key={k.id} className={cls}>
            {body}
          </div>
        );
      })}
    </div>
  );
}
