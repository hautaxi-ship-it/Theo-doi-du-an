'use client';

import React, { useState } from 'react';
import { Bookmark, Filter, Save, Search, Trash2, X } from 'lucide-react';
import { btnSecondary, inputCls } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import { useLuu } from './luu';

export type Filters = Record<string, string>;
export interface FilterDef {
  key: string;
  label: string;
  type?: 'select' | 'date' | 'text';
  /** [giá trị, nhãn] cho type select; dòng "tất cả" tự thêm theo label */
  options?: [string, string][];
  /** ô ít dùng: ẩn sau nút "Lọc thêm" để hàng lọc chính không rớt dòng (đang có giá trị thì luôn hiện) */
  phu?: boolean;
}

/** Bộ lọc của một trang: nhớ theo người dùng trên máy */
export function useFilters<T extends Filters>(page: string, macDinh: T) {
  const [luu, setLuu] = useLuu<Partial<T>>(`${page}:loc`, {});
  const filters = { ...macDinh, ...luu } as T;
  return {
    filters,
    set: (k: keyof T, v: string) => setLuu((c) => ({ ...c, [k]: v })),
    /** thay toàn bộ (bấm thẻ KPI, chọn bộ lọc đã lưu) */
    replace: (f: Partial<T>) => setLuu(f),
    reset: () => setLuu({}),
  };
}

export function FilterBar<T extends Filters>({
  page,
  defs,
  filters,
  set,
  replace,
  reset,
  search,
  children,
}: {
  page: string;
  defs: FilterDef[];
  filters: T;
  set: (k: keyof T, v: string) => void;
  replace: (f: Partial<T>) => void;
  reset: () => void;
  search?: { key: keyof T; placeholder: string };
  children?: React.ReactNode;
}) {
  const [open, setOpen] = useState(false);
  const [them, setThem] = useState(false);
  const [saved, setSaved] = useLuu<{ name: string; filters: Partial<T> }[]>(`${page}:bo-loc`, []);
  const n = defs.filter((d) => filters[d.key]).length;
  const dirty = n > 0 || (search && !!filters[search.key]);

  const luuBoLoc = () => {
    const name = window.prompt('Đặt tên cho bộ lọc đang áp:')?.trim();
    if (name) setSaved((s) => [...s.filter((x) => x.name !== name), { name, filters }]);
  };
  const chosen = saved.find((s) => JSON.stringify({ ...filters }) === JSON.stringify({ ...filters, ...s.filters }))?.name || '';

  return (
    <div className="mb-3 space-y-2">
      <div className="flex gap-2">
        {search && (
          <div className="relative flex-1 sm:max-w-xs">
            <Search className="w-3.5 h-3.5 absolute left-2.5 top-1/2 -translate-y-1/2 text-slate-400" />
            <input className={cn(inputCls, 'pl-8')} placeholder={search.placeholder} value={filters[search.key] || ''} onChange={(e) => set(search.key, e.target.value)} />
          </div>
        )}
        <button type="button" className={cn(btnSecondary, 'sm:hidden shrink-0')} onClick={() => setOpen(!open)} aria-expanded={open}>
          <Filter className="w-3.5 h-3.5" /> Bộ lọc{n > 0 && ` (${n})`}
        </button>
        {children}
      </div>
      <div className={cn('flex-col sm:flex-row sm:flex-wrap sm:items-center gap-2', open ? 'flex' : 'hidden sm:flex')}>
        {defs
          .filter((d) => !d.phu || them || open || filters[d.key])
          .map((d) =>
          d.type === 'date' || d.type === 'text' ? (
            <label key={d.key} className="flex items-center gap-1.5 text-[11px] text-slate-500">
              <span className="whitespace-nowrap w-20 sm:w-auto">{d.label}</span>
              <input type={d.type} className={cn(inputCls, 'sm:w-36')} value={filters[d.key] || ''} onChange={(e) => set(d.key, e.target.value)} />
            </label>
          ) : (
            <select key={d.key} aria-label={d.label} className={cn(inputCls, 'sm:w-auto sm:max-w-[190px]', filters[d.key] && 'border-blue-500')} value={filters[d.key] || ''} onChange={(e) => set(d.key, e.target.value)}>
              <option value="">{d.label}: tất cả</option>
              {d.options?.map(([v, l]) => (
                <option key={v} value={v}>
                  {l}
                </option>
              ))}
            </select>
          )
        )}
        {defs.some((d) => d.phu) && !open && (
          <button type="button" className={cn(btnSecondary, 'hidden sm:inline-flex')} aria-expanded={them} onClick={() => setThem(!them)}>
            <Filter className="w-3.5 h-3.5" /> {them ? 'Ẩn lọc thêm' : 'Lọc thêm'}
          </button>
        )}
        {dirty && (
          <>
            <button type="button" className={btnSecondary} onClick={reset}>
              <X className="w-3.5 h-3.5" /> Xóa lọc
            </button>
            <button type="button" className={btnSecondary} onClick={luuBoLoc}>
              <Save className="w-3.5 h-3.5" /> Lưu bộ lọc
            </button>
          </>
        )}
        {saved.length > 0 && (
          <span className="flex items-center gap-1">
            <Bookmark className="w-3.5 h-3.5 text-slate-400" />
            <select aria-label="Bộ lọc đã lưu" className={cn(inputCls, 'sm:w-auto')} value={chosen} onChange={(e) => replace(saved.find((s) => s.name === e.target.value)?.filters || {})}>
              <option value="">Bộ lọc đã lưu…</option>
              {saved.map((s) => (
                <option key={s.name}>{s.name}</option>
              ))}
            </select>
            {chosen && (
              <button type="button" className="p-1.5 text-slate-400 hover:text-rose-600" title="Xóa bộ lọc đã lưu" onClick={() => setSaved((s) => s.filter((x) => x.name !== chosen))}>
                <Trash2 className="w-3.5 h-3.5" />
              </button>
            )}
          </span>
        )}
      </div>
    </div>
  );
}
