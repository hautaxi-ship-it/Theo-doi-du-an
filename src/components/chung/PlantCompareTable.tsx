'use client';

// So sánh các nhà máy: chỉ số theo hàng × THCK / NMK / TBCD / Toàn khối. Ô tốt nhất nền xanh nhạt, kém nhất đỏ nhạt.
import React from 'react';
import { FileSpreadsheet } from 'lucide-react';
import { btnSecondary } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import { PLANT_TEXT } from './badges';
import { usePhamVi } from './pham-vi';

export interface SoSanhHang {
  id: string;
  label: string;
  /** theo nhà máy và 'TONG'; null = không có số */
  values: Record<string, number | null | undefined>;
  /** số nào là tốt; bỏ trống (quy mô, giá trị) thì không tô */
  tot?: 'cao' | 'thap';
  dinhDang?: (v: number) => string;
  ghiChu?: string;
}

export function PlantCompareTable({ rows, exportName, title = 'So sánh các nhà máy' }: { rows: SoSanhHang[]; exportName?: string; title?: string }) {
  const { nm, duoc, toanKhoi } = usePhamVi();
  const cot = [...duoc, ...(toanKhoi ? ['TONG'] : [])];
  const ten = (c: string) => (c === 'TONG' ? 'Toàn khối' : c);
  const xuat = async () => {
    const xl = await import('@/lib/dh-excel');
    // mỗi nhà máy một dòng để có cột Nhà máy
    xl.exportSheet(
      cot.map((c) => Object.fromEntries([['Nhà máy', ten(c)], ...rows.map((r) => [r.label, r.values[c] ?? ''])])),
      'So sanh',
      `${exportName}-${new Date().toLocaleDateString('en-CA')}.xlsx`
    );
  };
  return (
    <div className="bg-white border border-slate-200 rounded-xl shadow-2xs mb-3">
      <div className="flex items-center justify-between gap-2 px-3 py-2 border-b border-slate-100">
        <span className="text-xs font-bold text-slate-800">{title}</span>
        {exportName && (
          <button type="button" className={btnSecondary} onClick={xuat}>
            <FileSpreadsheet className="w-3.5 h-3.5" /> Xuất Excel
          </button>
        )}
      </div>
      <div className="overflow-x-auto">
        <table className="w-full min-w-[440px]">
          <thead>
            <tr className="border-b border-slate-200">
              <th className="text-left text-[10px] font-bold uppercase text-slate-500 px-3 py-1.5 sticky left-0 bg-white">Chỉ số</th>
              {cot.map((c) => (
                <th key={c} className={cn('text-right text-[11px] font-bold px-3 py-1.5', PLANT_TEXT[c] || 'text-slate-600', c === nm && 'underline underline-offset-4')}>
                  {ten(c)}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => {
              const so = duoc.map((p) => r.values[p]).filter((v): v is number => v !== null && v !== undefined);
              const co = r.tot && so.length > 1 && Math.min(...so) !== Math.max(...so);
              const tot = co ? (r.tot === 'cao' ? Math.max(...so) : Math.min(...so)) : null;
              const kem = co ? (r.tot === 'cao' ? Math.min(...so) : Math.max(...so)) : null;
              return (
                <tr key={r.id} className="border-b border-slate-100">
                  <td className="text-xs text-slate-700 px-3 py-1.5 sticky left-0 bg-white">
                    {r.label}
                    {r.ghiChu && <div className="text-[10px] text-slate-400">{r.ghiChu}</div>}
                  </td>
                  {cot.map((c) => {
                    const v = r.values[c];
                    const muc = c === 'TONG' || v === null || v === undefined ? '' : v === tot ? 'tot' : v === kem ? 'kem' : '';
                    return (
                      <td
                        key={c}
                        title={muc === 'tot' ? 'Tốt nhất' : muc === 'kem' ? 'Kém nhất' : undefined}
                        className={cn('text-right text-xs tabular-nums whitespace-nowrap px-3 py-1.5', c === 'TONG' && 'font-bold', muc === 'tot' && 'bg-emerald-50 text-emerald-800 font-bold', muc === 'kem' && 'bg-rose-50 text-rose-800 font-bold')}
                      >
                        {v === null || v === undefined ? '—' : r.dinhDang ? r.dinhDang(v) : v.toLocaleString('vi-VN', { maximumFractionDigits: 2 })}
                      </td>
                    );
                  })}
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </div>
  );
}
