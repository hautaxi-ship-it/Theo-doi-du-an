'use client';

// Thanh phạm vi ở đầu mọi trang có số liệu.
import React from 'react';
import { cn } from '@/lib/utils';
import { PLANT_TEXT } from './badges';
import { PhamVi, usePhamVi } from './pham-vi';

export function ScopeSwitcher() {
  const { nm, chon, duoc, toanKhoi } = usePhamVi();
  const muc: PhamVi[] = [...(toanKhoi ? ([''] as PhamVi[]) : []), ...duoc];
  if (!muc.length) return null;
  return (
    <div className="flex items-center gap-2 mb-3" role="group" aria-label="Phạm vi nhà máy">
      <span className="text-[10px] font-bold uppercase text-slate-400 hidden sm:inline">Phạm vi</span>
      <div className="inline-flex max-w-full overflow-x-auto rounded-lg border border-slate-200 bg-white p-0.5 gap-0.5">
        {muc.map((p) => (
          <button
            key={p || 'khoi'}
            type="button"
            aria-pressed={nm === p}
            onClick={() => chon(p)}
            className={cn(
              'px-3 py-1 rounded-md text-xs font-bold whitespace-nowrap border',
              PLANT_TEXT[p] || 'text-slate-700',
              nm === p ? 'border-current bg-slate-100' : 'border-transparent hover:bg-slate-50'
            )}
          >
            {p || 'Toàn khối'}
          </button>
        ))}
      </div>
    </div>
  );
}
