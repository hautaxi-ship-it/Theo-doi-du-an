'use client';

import React from 'react';
import { X } from 'lucide-react';
import { cn } from '@/lib/utils';

/** Khung chi tiết trượt từ bên phải; điện thoại chiếm cả màn hình. Modal (z-60) mở chồng lên được. */
export function DetailDrawer({
  title,
  subtitle,
  onClose,
  children,
  footer,
  width = 'sm:max-w-3xl',
}: {
  title: React.ReactNode;
  subtitle?: React.ReactNode;
  onClose: () => void;
  children: React.ReactNode;
  footer?: React.ReactNode;
  width?: string;
}) {
  return (
    <div className="fixed inset-0 z-[55] flex justify-end" role="dialog" aria-modal="true">
      <div className="absolute inset-0 bg-slate-950/40" onClick={onClose} />
      <div className={cn('relative w-full h-full bg-white border-l border-slate-200 shadow-2xl flex flex-col', width)}>
        <div className="flex items-start justify-between gap-3 px-4 py-3 border-b border-slate-200">
          <div className="min-w-0">
            <h3 className="text-sm font-black text-slate-900 break-words">{title}</h3>
            {subtitle && <div className="text-[11px] text-slate-500">{subtitle}</div>}
          </div>
          <button type="button" onClick={onClose} className="p-1.5 text-slate-400 hover:text-slate-800 rounded shrink-0" aria-label="Đóng">
            <X className="w-5 h-5" />
          </button>
        </div>
        <div className="flex-1 overflow-y-auto px-4 py-3 space-y-3">{children}</div>
        {footer && <div className="px-4 py-3 border-t border-slate-200 flex flex-wrap justify-end gap-2">{footer}</div>}
      </div>
    </div>
  );
}
