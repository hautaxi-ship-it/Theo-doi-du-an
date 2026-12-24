'use client';

// Nhãn và chỉ báo thống nhất cho mọi phân hệ (docs/chuan-giao-dien.md mục 6, 7).
import React from 'react';
import { Check, Inbox, X } from 'lucide-react';
import { cn } from '@/lib/utils';

export const PLANT_TEXT: Record<string, string> = { THCK: 'text-plant-thck', TBCD: 'text-plant-tbcd', NMK: 'text-plant-nmk' };
/** Màu tô cho biểu đồ (đã kiểm bằng bộ kiểm tra bảng màu); ngoài 3 nhà máy là xám */
export const plantFill = (p: string) => (p === 'THCK' ? 'var(--plant-thck-fill)' : p === 'TBCD' ? 'var(--plant-tbcd-fill)' : p === 'NMK' ? 'var(--plant-nmk-fill)' : '#94a3b8');

export function PlantBadge({ plant }: { plant: string }) {
  const c = PLANT_TEXT[plant];
  return (
    <span className={cn('inline-flex items-center px-1.5 py-0.5 rounded border text-[10px] font-bold whitespace-nowrap border-current', c || 'text-slate-500')}>
      {c ? plant : 'Bên ngoài'}
    </span>
  );
}

export type Tone = 'xam' | 'xanh' | 'xong' | 'cam' | 'do' | 'mo';
const TONE: Record<Tone, string> = {
  xam: 'bg-slate-100 text-slate-700',
  xanh: 'bg-blue-100 text-blue-700',
  xong: 'bg-emerald-100 text-emerald-700',
  cam: 'bg-amber-100 text-amber-800',
  do: 'bg-rose-100 text-rose-700',
  mo: 'bg-slate-200 text-slate-500',
};
export function StatusChip({ tone = 'xam', children }: { tone?: Tone; children: React.ReactNode }) {
  return <span className={cn('inline-flex items-center px-2 py-0.5 rounded-full text-[10px] font-bold whitespace-nowrap', TONE[tone])}>{children}</span>;
}

/** Cảnh báo: Trễ hạn đỏ, Nguy cơ trễ cam; mức khác không hiện */
export function WarningChip({ level }: { level: string | null | undefined }) {
  if (level === 'TRE') return <StatusChip tone="do">Trễ hạn</StatusChip>;
  if (level === 'NGUY_CO') return <StatusChip tone="cam">Nguy cơ trễ</StatusChip>;
  return null;
}

export const soNgay = (due: string, today: string) => Math.round((Date.parse(due) - Date.parse(today)) / 86400000);
export function Countdown({ due, done, today }: { due: string | null | undefined; done?: boolean; today: string }) {
  if (!due || done) return null;
  const n = soNgay(due, today);
  return (
    <span className={cn('text-[11px] font-semibold whitespace-nowrap', n < 0 ? 'text-rose-600' : n <= 7 ? 'text-amber-600' : 'text-slate-500')}>
      {n < 0 ? `Trễ ${-n} ngày` : n === 0 ? 'Đến hạn hôm nay' : `Còn ${n} ngày`}
    </span>
  );
}

export interface Part {
  label: string;
  value: number;
  /** lớp nền Tailwind hoặc màu CSS */
  className?: string;
  color?: string;
}
/** Một thanh (value/total) hoặc thanh nhiều phần (parts); phần còn lại để trống */
export function ProgressBar({ value, total = 100, parts, className, title }: { value?: number; total?: number; parts?: Part[]; className?: string; title?: string }) {
  const ps: Part[] = parts || [{ label: '', value: value || 0, className: (value || 0) >= total ? 'bg-emerald-500' : 'bg-blue-600' }];
  const tip = title ?? ps.map((p) => (p.label ? `${p.label}: ${p.value.toLocaleString('vi-VN', { maximumFractionDigits: 2 })}` : '')).filter(Boolean).join(' · ');
  return (
    <div className={cn('flex gap-[2px] h-2 w-full rounded-full bg-slate-200 overflow-hidden', className)} title={tip || undefined} role="img" aria-label={tip || `${value} / ${total}`}>
      {ps.map((p, i) =>
        p.value > 0 && total > 0 ? (
          <div key={i} className={cn('h-full', p.className)} style={{ width: `${Math.min(100, (100 * p.value) / total)}%`, background: p.color }} />
        ) : null
      )}
    </div>
  );
}

export interface Step {
  label: string;
  state: 'xong' | 'dang' | 'tu_choi' | 'cho';
  who?: string | null;
  at?: string | null;
}
const gio = (s: string) => new Date(s).toLocaleString('vi-VN', { hour: '2-digit', minute: '2-digit', day: '2-digit', month: '2-digit' });
/** Các bước duyệt. gon = chỉ chấm tròn (trong bảng), rê chuột xem ai làm, lúc nào */
export function ApprovalStepper({ steps, gon }: { steps: Step[]; gon?: boolean }) {
  const dot = (s: Step, i: number) => (
    <span
      className={cn(
        'inline-flex items-center justify-center rounded-full border-2 font-bold shrink-0',
        gon ? 'w-5 h-5 text-[9px]' : 'w-7 h-7 text-[11px]',
        s.state === 'xong' && 'bg-emerald-500 border-emerald-500 text-white',
        s.state === 'dang' && 'border-amber-500 text-amber-600',
        s.state === 'tu_choi' && 'bg-rose-500 border-rose-500 text-white',
        s.state === 'cho' && 'border-slate-300 text-slate-400'
      )}
    >
      {s.state === 'xong' ? <Check className="w-3 h-3" /> : s.state === 'tu_choi' ? <X className="w-3 h-3" /> : i + 1}
    </span>
  );
  const mo = (s: Step) => `${s.label}: ${s.state === 'cho' ? 'chưa làm' : s.state === 'dang' ? 'đang chờ' : `${s.who || ''}${s.at ? ' · ' + gio(s.at) : ''}`}`;
  if (gon)
    return (
      <span className="inline-flex items-center" aria-label={steps.map(mo).join('; ')}>
        {steps.map((s, i) => (
          <React.Fragment key={s.label}>
            {i > 0 && <span className={cn('w-3 h-0.5', s.state === 'cho' ? 'bg-slate-200' : 'bg-emerald-500')} />}
            <span title={mo(s)}>{dot(s, i)}</span>
          </React.Fragment>
        ))}
      </span>
    );
  return (
    <ol className="flex items-start">
      {steps.map((s, i) => (
        <li key={s.label} className="flex-1 min-w-0 text-center relative">
          {i > 0 && <span className={cn('absolute top-3.5 right-1/2 w-full h-0.5', s.state === 'cho' ? 'bg-slate-200' : 'bg-emerald-500')} />}
          <span className="relative z-[1] bg-white rounded-full inline-flex">{dot(s, i)}</span>
          <div className="text-[11px] font-bold text-slate-800 mt-1">{s.label}</div>
          <div className="text-[10px] text-slate-500 px-1">{s.who || (s.state === 'dang' ? 'Đang chờ' : '')}</div>
          {s.at && <div className="text-[10px] text-slate-400">{gio(s.at)}</div>}
        </li>
      ))}
    </ol>
  );
}

export function EmptyState({ text, hint, action }: { text: string; hint?: string; action?: React.ReactNode }) {
  return (
    <div className="py-10 px-4 text-center">
      <Inbox className="w-8 h-8 mx-auto text-slate-300 mb-2" />
      <div className="text-xs font-semibold text-slate-500">{text}</div>
      {hint && <div className="text-[11px] text-slate-400 mt-1">{hint}</div>}
      {action && <div className="mt-3">{action}</div>}
    </div>
  );
}

export function Skeleton({ rows = 5, className }: { rows?: number; className?: string }) {
  return (
    <div className={cn('p-3 space-y-2 animate-pulse', className)} aria-busy="true" aria-label="Đang tải">
      {Array.from({ length: rows }, (_, i) => (
        <div key={i} className="h-7 rounded-md bg-slate-100" />
      ))}
    </div>
  );
}
