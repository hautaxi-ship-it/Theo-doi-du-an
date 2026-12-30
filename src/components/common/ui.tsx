'use client';

import React from 'react';
import { AlertCircle, CheckCircle2, Loader2, X } from 'lucide-react';
import { cn } from '@/lib/utils';

// Thành phần giao diện nhỏ dùng chung (Tailwind, cùng phong cách bố cục cũ).

export const inputCls =
  'w-full px-3 py-2 bg-slate-50 focus:bg-white border border-slate-200 rounded-lg text-xs font-medium focus:outline-none focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 transition disabled:opacity-60';

export const btnPrimary =
  'thaco-btn-primary inline-flex items-center justify-center gap-1.5 px-3.5 py-2 bg-blue-600 hover:bg-blue-700 disabled:opacity-60 text-white rounded-lg text-xs font-bold transition';
export const btnSecondary =
  'inline-flex items-center justify-center gap-1.5 px-3 py-2 bg-white hover:bg-slate-50 disabled:opacity-60 border border-slate-200 text-slate-700 rounded-lg text-xs font-semibold transition';
export const btnDanger =
  'inline-flex items-center justify-center gap-1.5 px-3 py-2 bg-rose-600 hover:bg-rose-700 disabled:opacity-60 text-white rounded-lg text-xs font-bold transition';

export function PageHeader({ title, subtitle, actions }: { title: string; subtitle?: React.ReactNode; actions?: React.ReactNode }) {
  return (
    <div className="flex flex-col sm:flex-row sm:items-end justify-between gap-3 mb-4">
      <div>
        <h1 className="text-lg font-black text-slate-900 tracking-tight">{title}</h1>
        {subtitle && <div className="text-xs text-slate-500 mt-0.5">{subtitle}</div>}
      </div>
      {actions && <div className="flex flex-wrap gap-2">{actions}</div>}
    </div>
  );
}

export function Card({ className, children }: { className?: string; children: React.ReactNode }) {
  return <div className={cn('bg-white border border-slate-200 rounded-xl shadow-2xs', className)}>{children}</div>;
}

export function ErrorBox({ message, onClose }: { message: string | null | undefined; onClose?: () => void }) {
  if (!message) return null;
  return (
    <div className="p-3 bg-rose-50 border border-rose-200 rounded-xl flex items-start justify-between gap-2 text-xs text-rose-800">
      <div className="flex items-start gap-2 font-medium leading-relaxed">
        <AlertCircle className="w-4 h-4 text-rose-600 shrink-0 mt-0.5" />
        <span>{message}</span>
      </div>
      {onClose && (
        <button type="button" onClick={onClose} className="text-rose-500 hover:text-rose-800 p-0.5" aria-label="Đóng">
          <X className="w-4 h-4" />
        </button>
      )}
    </div>
  );
}

export function SuccessBox({ message, onClose }: { message: string | null | undefined; onClose?: () => void }) {
  if (!message) return null;
  return (
    <div className="p-3 bg-emerald-50 border border-emerald-200 rounded-xl flex items-start justify-between gap-2 text-xs text-emerald-800">
      <div className="flex items-start gap-2 font-medium leading-relaxed">
        <CheckCircle2 className="w-4 h-4 text-emerald-600 shrink-0 mt-0.5" />
        <span>{message}</span>
      </div>
      {onClose && (
        <button type="button" onClick={onClose} className="text-emerald-600 hover:text-emerald-900 p-0.5" aria-label="Đóng">
          <X className="w-4 h-4" />
        </button>
      )}
    </div>
  );
}

export function Loading({ text = 'Đang tải…' }: { text?: string }) {
  return (
    <div className="flex items-center justify-center gap-2 py-10 text-xs text-slate-500">
      <Loader2 className="w-4 h-4 animate-spin text-blue-600" />
      <span>{text}</span>
    </div>
  );
}

export function Empty({ text }: { text: string }) {
  return <div className="py-10 text-center text-xs text-slate-400">{text}</div>;
}

export function Field({ label, required, hint, children }: { label: string; required?: boolean; hint?: React.ReactNode; children: React.ReactNode }) {
  return (
    <label className="block">
      <span className="text-xs font-semibold text-slate-700 block mb-1.5">
        {label} {required && <span className="text-rose-600">*</span>}
      </span>
      {children}
      {hint && <span className="text-[11px] text-slate-400 block mt-1">{hint}</span>}
    </label>
  );
}

export function Badge({ className, children }: { className?: string; children: React.ReactNode }) {
  return (
    <span className={cn('inline-flex items-center px-2 py-0.5 rounded-full text-[10px] font-bold whitespace-nowrap', className || 'bg-slate-100 text-slate-600')}>
      {children}
    </span>
  );
}

export function Modal({
  open,
  title,
  onClose,
  children,
  footer,
  width = 'max-w-lg',
}: {
  open: boolean;
  title: string;
  onClose: () => void;
  children: React.ReactNode;
  footer?: React.ReactNode;
  width?: string;
}) {
  if (!open) return null;
  return (
    <div className="fixed inset-0 z-[60] flex items-center justify-center p-4">
      <div className="fixed inset-0 bg-slate-950/50" onClick={onClose} />
      <div className={cn('relative z-10 w-full bg-white rounded-2xl border border-slate-200 shadow-xl flex flex-col max-h-[90vh]', width)}>
        <div className="flex items-center justify-between px-5 py-3.5 border-b border-slate-100">
          <h3 className="text-sm font-black text-slate-900">{title}</h3>
          <button type="button" onClick={onClose} className="p-1 text-slate-400 hover:text-slate-800 rounded" aria-label="Đóng">
            <X className="w-4 h-4" />
          </button>
        </div>
        <div className="px-5 py-4 overflow-y-auto space-y-3">{children}</div>
        {footer && <div className="px-5 py-3 border-t border-slate-100 flex flex-wrap justify-end gap-2">{footer}</div>}
      </div>
    </div>
  );
}

export function Tabs<T extends string>({
  tabs,
  value,
  onChange,
  cuon,
}: {
  tabs: { id: T; label: string; count?: number }[];
  value: T;
  onChange: (id: T) => void;
  /** một hàng, cuộn ngang (nhiều tab) */
  cuon?: boolean;
}) {
  return (
    <div className={cn('flex gap-1 bg-slate-100 p-1 rounded-xl border border-slate-200 mb-4', cuon ? 'overflow-x-auto' : 'flex-wrap')}>
      {tabs.map((t) => (
        <button
          key={t.id}
          type="button"
          onClick={() => onChange(t.id)}
          className={cn(
            'px-3 py-1.5 text-xs font-bold rounded-lg transition flex items-center gap-1.5 whitespace-nowrap',
            value === t.id ? 'bg-white text-slate-900 shadow-xs' : 'text-slate-500 hover:text-slate-900'
          )}
        >
          <span>{t.label}</span>
          {t.count !== undefined && (
            <span className={cn('text-[10px] px-1.5 rounded-full', value === t.id ? 'bg-blue-100 text-blue-700' : 'bg-slate-200 text-slate-500')}>
              {t.count}
            </span>
          )}
        </button>
      ))}
    </div>
  );
}

export function fmtDate(d: string | null | undefined): string {
  if (!d) return '—';
  const s = d.slice(0, 10);
  const [y, m, day] = s.split('-');
  return y && m && day ? `${day}/${m}/${y}` : d;
}

export function fmtNum(n: number | null | undefined, digits = 0): string {
  if (n === null || n === undefined || Number.isNaN(Number(n))) return '—';
  return Number(n).toLocaleString('vi-VN', { maximumFractionDigits: digits });
}
