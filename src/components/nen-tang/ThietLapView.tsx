'use client';

// Nền tảng › Thiết lập (chỉ quản trị viên). Hiện có: dung lượng hồ sơ đính kèm.
import React from 'react';
import { PageHeader, Skeleton } from '@/components/chung';
import { Card, ErrorBox, fmtNum } from '@/components/common/ui';
import { useRpc } from '@/components/don-hang/common';
import { cn } from '@/lib/utils';

export function ThietLapView() {
  const { data, error } = useRpc<{ used: number; quota: number; pct: number; warn_pct: number }>('dh_storage');
  const day = !!data && data.pct >= data.warn_pct;
  return (
    <div className="max-w-3xl">
      <PageHeader title="Thiết lập" subtitle="Cấu hình chung của phần mềm." />
      <ErrorBox message={error} />
      {!data && !error && <Skeleton />}
      {data && (
        <Card className={cn('p-3', day && 'border-amber-200 bg-amber-50')}>
          <div className="flex flex-wrap justify-between gap-2 text-xs mb-1">
            <span className="font-semibold">
              Dung lượng file đã dùng: {(data.used / 1048576).toFixed(1)} MB / {fmtNum(data.quota / 1048576)} MB
            </span>
            <span className={day ? 'text-amber-700 font-bold' : 'text-slate-500'}>
              {data.pct}%{day && ' · Sắp đầy, hãy dọn hoặc nâng gói'}
            </span>
          </div>
          <div className="h-1.5 rounded-full bg-slate-100 overflow-hidden">
            <div className={cn('h-full', day ? 'bg-amber-500' : 'bg-blue-600')} style={{ width: `${Math.min(100, data.pct)}%` }} />
          </div>
          <div className="text-[11px] text-slate-500 mt-2">Giới hạn mỗi file và tổng dung lượng gói chỉnh ở Quản trị đơn hàng › Tổng quan đơn hàng › Thiết lập.</div>
        </Card>
      )}
    </div>
  );
}
