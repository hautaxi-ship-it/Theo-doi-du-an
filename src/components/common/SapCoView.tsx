'use client';

import React from 'react';
import { useRouter } from 'next/navigation';
import { Hourglass } from 'lucide-react';
import { MENU, STAGE_LABEL, itemHref } from '@/lib/menu';
import { Card, PageHeader } from '@/components/common/ui';
import { cn } from '@/lib/utils';

// Trang "Sắp có" dùng chung cho mọi mục chưa làm (/sap-co/<phân hệ>/<mục>), đọc nội dung từ src/lib/menu.ts.
// Kế hoạch các mốc: docs/doi-chieu-chuc-nang.md; cấu trúc phân hệ: docs/cau-truc-phan-mem.md.
export function SapCoView({ slug }: { slug: string[] }) {
  const router = useRouter();
  const m = MENU.find((x) => x.id === slug[0]);
  const i = m?.items.find((x) => x.id === slug[1]);
  if (!m) return <PageHeader title="Không tìm thấy trang" subtitle="Đường dẫn không có trong menu." />;
  return (
    <div className="max-w-3xl space-y-4">
      <PageHeader title={i?.label || m.label} subtitle={`${m.no === 'TT' ? '' : `Phân hệ ${m.no} · `}${m.label} · ${STAGE_LABEL[m.stage]}`} />
      <Card className="p-5 flex gap-4 items-start">
        <Hourglass className="w-8 h-8 text-amber-500 shrink-0" />
        <div className="text-sm text-slate-700 space-y-2">
          <div className="font-bold text-slate-900">Sắp có</div>
          {i?.desc && <p>{i.desc}</p>}
          {m.dash && i?.id === 'tong-quan' && <p>Dashboard sẽ hiện: {m.dash}</p>}
          <p className="text-xs text-slate-500">Chức năng này đang chờ làm theo kế hoạch các mốc. Mã LSX là khóa nối dữ liệu giữa các phân hệ.</p>
        </div>
      </Card>
      <Card className="p-4">
        <div className="text-xs font-bold text-slate-700 mb-2">Các mục của phân hệ {m.label}</div>
        <div className="flex flex-wrap gap-1.5">
          {m.items.map((x) => (
            <button
              key={x.id}
              type="button"
              onClick={() => router.push(itemHref(m, x))}
              className={cn(
                'px-2.5 py-1 rounded-full border text-[11px] font-semibold',
                x.id === i?.id ? 'bg-slate-800 text-white border-slate-800' : x.href ? 'bg-blue-50 text-blue-700 border-blue-200' : 'bg-white text-slate-500 border-slate-200'
              )}
            >
              {x.label}
              {!x.href && ' · sắp có'}
            </button>
          ))}
        </div>
      </Card>
    </div>
  );
}
