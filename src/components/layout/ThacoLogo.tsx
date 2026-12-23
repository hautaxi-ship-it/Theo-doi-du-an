'use client';

import React from 'react';
import { cn } from '@/lib/utils';

// Logo chữ "THACO ID TECH & AUTO" + dòng phụ. Màu chữ theo giao diện (biến --brand*, src/app/globals.css).
// variant 'light' = chữ trắng, dùng trên nền màu đậm.
export const BRAND_NAME = 'THACO ID TECH & AUTO';

interface ThacoLogoProps {
  variant?: 'auto' | 'light';
  compact?: boolean;
  /** Màn hình hẹp: tên xếp 2 dòng, ẩn dòng phụ để vừa thanh trên cùng */
  gonTrenDienThoai?: boolean;
  className?: string;
}

export const ThacoLogo: React.FC<ThacoLogoProps> = ({ variant = 'auto', compact = false, gonTrenDienThoai = false, className }) => {
  const light = variant === 'light';
  return (
    <div className={cn('inline-flex items-center gap-2.5 select-none', className)} aria-label={BRAND_NAME}>
      <div className="relative w-9 h-9 rounded-xl bg-gradient-to-br from-[#0A3D78] to-[#082f5e] flex items-center justify-center shadow-sm shrink-0 overflow-hidden border border-white/40">
        <svg viewBox="0 0 36 36" className="w-7 h-7" fill="none" aria-hidden="true">
          <path d="M5 10H31V14H20.5V27H15.5V14H5V10Z" fill="#FFFFFF" />
          <path d="M5 25.5H13.5V28H5V25.5Z" fill="#C8102E" />
          <path d="M22.5 25.5H31V28H22.5V25.5Z" fill="#38BDF8" />
        </svg>
      </div>

      {!compact && (
        <div className="leading-tight text-left min-w-0">
          <div className={cn('flex whitespace-nowrap', gonTrenDienThoai ? 'flex-col sm:flex-row sm:items-baseline sm:gap-1' : 'items-baseline gap-1')}>
            <span className={cn('font-black text-sm tracking-wide uppercase', light ? 'text-white' : 'text-brand')}>THACO</span>
            <span className={cn('font-extrabold text-[11px] tracking-wide uppercase', light ? 'text-sky-200' : 'text-brand-accent')}>ID TECH &amp; AUTO</span>
          </div>
          <div className={cn('text-[10px] font-semibold tracking-tight mt-0.5', light ? 'text-white/80' : 'text-brand-sub', gonTrenDienThoai && 'hidden sm:block')}>Ban Kế hoạch • Cơ khí &amp; TBCD</div>
        </div>
      )}
    </div>
  );
};
