'use client';

import React from 'react';
import { AlertTriangle, Clock, Handshake } from 'lucide-react';
import { cn } from '@/lib/utils';
import { DelayStatus } from '@/lib/delay-utils';

interface DelayBadgeProps {
  status: DelayStatus;
  className?: string;
}

/**
 * Nhãn cảnh báo trễ hạn dùng chung:
 * - "Trễ X ngày" (đỏ)
 * - "Nguy cơ trễ" (cam)
 * Không hiển thị gì khi đúng tiến độ hoặc đã hoàn thành.
 */
export const DelayBadge: React.FC<DelayBadgeProps> = ({ status, className }) => {
  if (status.level === 'TRE') {
    return (
      <span
        title={status.reasons.join('\n')}
        className={cn(
          'inline-flex items-center gap-1 text-[10px] font-bold px-1.5 py-0.5 rounded border whitespace-nowrap',
          'bg-rose-100 text-rose-800 border-rose-300',
          className
        )}
      >
        <Clock className="w-3 h-3" />
        Trễ {status.daysLate} ngày
      </span>
    );
  }

  if (status.level === 'NGUY_CO') {
    return (
      <span
        title={status.reasons.join('\n')}
        className={cn(
          'inline-flex items-center gap-1 text-[10px] font-bold px-1.5 py-0.5 rounded border whitespace-nowrap',
          'bg-orange-100 text-orange-800 border-orange-300',
          className
        )}
      >
        <AlertTriangle className="w-3 h-3" />
        Nguy cơ trễ
      </span>
    );
  }

  return null;
};

interface CommitmentLateBadgeProps {
  days: number;
  className?: string;
}

/** Cảnh báo IO: nhà máy thực hiện cam kết giao muộn hơn hạn cần */
export const CommitmentLateBadge: React.FC<CommitmentLateBadgeProps> = ({ days, className }) => {
  if (days <= 0) return null;
  return (
    <span
      title="Ngày nhà máy thực hiện cam kết giao muộn hơn hạn cần giao"
      className={cn(
        'inline-flex items-center gap-1 text-[10px] font-bold px-1.5 py-0.5 rounded border whitespace-nowrap',
        'bg-orange-50 text-orange-700 border-orange-300 border-dashed',
        className
      )}
    >
      <Handshake className="w-3 h-3" />
      Cam kết trễ {days} ngày
    </span>
  );
};
