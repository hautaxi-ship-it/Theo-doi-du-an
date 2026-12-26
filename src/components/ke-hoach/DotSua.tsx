'use client';

// Đợt sản xuất: ngày của đợt và SL; LSX nhiều hạng mục thì ghi SL theo từng hạng mục (không cộng chung).
import React from 'react';
import { Plus, Trash2 } from 'lucide-react';
import { btnSecondary, fmtNum, inputCls } from '@/components/common/ui';
import { cn } from '@/lib/utils';

export interface DotNhap {
  start_date: string;
  due_date: string;
  qty: string;
  sl: Record<number, string>;
}
export interface DongHm {
  line_id: number;
  name: string;
  unit: string;
  qty: number;
}

export const soHopLe = (v: string) => Number((v || '').replace(',', '.'));

/** Dữ liệu gửi máy chủ */
export const dotGui = (dots: DotNhap[], hm: DongHm[]) =>
  dots.map((d) => ({
    start_date: d.start_date,
    due_date: d.due_date,
    ...(hm.length > 1
      ? { lines: hm.map((h) => ({ line_id: h.line_id, qty: String(soHopLe(d.sl[h.line_id]) || 0) })) }
      : { qty: String(soHopLe(d.qty)) }),
  }));

export function DotSua({
  dots,
  set,
  hm,
  tong,
  bd,
  han,
}: {
  dots: DotNhap[];
  set: (f: (a: DotNhap[]) => DotNhap[]) => void;
  /** Hạng mục của LSX; rỗng = LSX không theo hạng mục PO */
  hm: DongHm[];
  /** SL phải chia hết vào các đợt khi không nhiều hạng mục */
  tong: number;
  bd: string;
  han: string;
}) {
  const nhieu = hm.length > 1;
  const da = (l?: number) => dots.reduce((s, d) => s + (soHopLe(l === undefined ? d.qty : d.sl[l]) || 0), 0);
  const doi = (i: number, v: Partial<DotNhap>) => set((a) => a.map((x, j) => (j === i ? { ...x, ...v } : x)));
  const them = () =>
    set((a) => [
      ...a,
      {
        start_date: han && bd > han ? han : bd, // hạng mục đã quá hạn: đợt không bắt đầu sau hạn
        due_date: han,
        qty: String(Math.max(0, tong - da()) || ''),
        sl: Object.fromEntries(hm.map((h) => [h.line_id, String(Math.max(0, h.qty - da(h.line_id)) || '')])),
      },
    ]);
  return (
    <>
      <div className="text-xs font-bold text-slate-800 pt-1">Đợt sản xuất (không bắt buộc)</div>
      {dots.map((d, i) => (
        <div key={i} className={cn(nhieu && 'border border-slate-200 rounded-lg p-2 space-y-1.5')}>
          <div className={cn('grid gap-2 items-center', nhieu ? 'grid-cols-[auto_1fr_1fr_auto]' : 'grid-cols-[70px_1fr_1fr_auto]')}>
            {nhieu ? (
              <span className="text-xs font-bold text-slate-700 whitespace-nowrap">Đợt {i + 1}</span>
            ) : (
              <input className={inputCls} inputMode="decimal" placeholder="SL" aria-label={`Số lượng đợt ${i + 1}`} value={d.qty} onChange={(e) => doi(i, { qty: e.target.value })} />
            )}
            <input type="date" className={cn(inputCls, 'min-w-0')} aria-label={`Bắt đầu đợt ${i + 1}`} value={d.start_date} onChange={(e) => doi(i, { start_date: e.target.value })} />
            <input type="date" className={cn(inputCls, 'min-w-0')} aria-label={`Hạn đợt ${i + 1}`} value={d.due_date} onChange={(e) => doi(i, { due_date: e.target.value })} />
            <button type="button" className="p-1.5 text-slate-500 hover:text-rose-600" title="Bỏ đợt" onClick={() => set((a) => a.filter((_, j) => j !== i))}>
              <Trash2 className="w-4 h-4" />
            </button>
          </div>
          {nhieu &&
            hm.map((h) => (
              <label key={h.line_id} className="flex items-center gap-2 text-xs text-slate-700">
                <span className="flex-1 min-w-0 break-words">{h.name}</span>
                <input
                  className={cn(inputCls, 'w-24')}
                  inputMode="decimal"
                  aria-label={`Đợt ${i + 1}: số lượng ${h.name}`}
                  value={d.sl[h.line_id] || ''}
                  onChange={(e) => doi(i, { sl: { ...d.sl, [h.line_id]: e.target.value } })}
                />
                <span className="w-8 text-slate-500">{h.unit}</span>
              </label>
            ))}
        </div>
      ))}
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <button type="button" className={btnSecondary} onClick={them}>
          <Plus className="w-3.5 h-3.5" /> Thêm đợt
        </button>
        {dots.length > 0 &&
          (nhieu ? (
            hm.map((h) => (
              <span key={h.line_id} className={cn('text-[11px] font-semibold', da(h.line_id) === h.qty ? 'text-emerald-700' : 'text-rose-700')}>
                {h.name}: {fmtNum(da(h.line_id), 2)} / {fmtNum(h.qty, 2)}
              </span>
            ))
          ) : (
            <span className={cn('text-[11px] font-semibold', da() === tong ? 'text-emerald-700' : 'text-rose-700')}>
              Tổng các đợt {fmtNum(da(), 2)} / {fmtNum(tong, 2)}
            </span>
          ))}
      </div>
    </>
  );
}

/** Thứ tự công đoạn mặc định khi xếp lịch */
const TRINH_TU = ['cắt', 'chấn', 'tiện', 'phay', 'gia công', 'mài', 'hàn', 'mạ', 'sơn', 'lắp', 'đóng kiện'];
export const hangCd = (ten: string) => {
  const i = TRINH_TU.findIndex((k) => ten.toLowerCase().startsWith(k));
  return i < 0 ? TRINH_TU.length : i;
};
