'use client';

import React from 'react';
import { cn } from '@/lib/utils';

interface ThacoLogoProps {
  variant?: 'light' | 'dark';
  compact?: boolean;
  className?: string;
}

export const ThacoLogo: React.FC<ThacoLogoProps> = ({
  variant = 'dark',
  compact = false,
  className,
}) => {
  const isLightText = variant === 'light';

  return (
    <div className={cn('inline-flex items-center gap-2.5 select-none', className)}>
      {/* THACO Industries Geometric Emblem with crisp ring for contrast on any theme */}
      <div
        className={cn(
          'relative w-9 h-9 rounded-xl bg-gradient-to-br from-[#0A3D78] to-[#082f5e] flex items-center justify-center shadow-sm shrink-0 overflow-hidden border',
          isLightText ? 'border-white/40 ring-1 ring-white/20' : 'border-blue-300/60'
        )}
      >
        <svg viewBox="0 0 36 36" className="w-7 h-7" fill="none" aria-hidden="true">
          <path d="M5 10H31V14H20.5V27H15.5V14H5V10Z" fill="#FFFFFF" />
          <path d="M5 25.5H13.5V28H5V25.5Z" fill="#C8102E" />
          <path d="M22.5 25.5H31V28H22.5V25.5Z" fill="#38BDF8" />
        </svg>
      </div>

      {!compact && (
        <div className="leading-tight text-left">
          <div className="flex items-center gap-1.5">
            <span
              className={cn(
                'font-black text-sm tracking-wide uppercase',
                isLightText ? 'text-white' : 'text-[#0A3D78]'
              )}
            >
              THACO
            </span>
            <span
              className={cn(
                'font-extrabold text-xs tracking-wider uppercase px-1.5 py-0.2 rounded',
                isLightText
                  ? 'bg-white/15 text-sky-200 border border-white/20'
                  : 'text-[#C8102E]'
              )}
            >
              INDUSTRIES
            </span>
          </div>
          <div
            className={cn(
              'text-[10px] font-semibold tracking-tight mt-0.5',
              isLightText ? 'text-white/80' : 'text-slate-600'
            )}
          >
            Ban Kế hoạch • Cơ khí &amp; TBCD
          </div>
        </div>
      )}
    </div>
  );
};
