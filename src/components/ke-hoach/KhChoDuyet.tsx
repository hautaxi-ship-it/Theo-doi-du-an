'use client';

// Kế hoạch giai đoạn đang chờ kiểm tra / duyệt (0066)
import React from 'react';
import Link from 'next/link';
import { Card, PlantBadge, StatusChip } from '@/components/chung';
import { ErrorBox, fmtDate } from '@/components/common/ui';
import { useRpc } from '@/components/don-hang/common';

interface Cho { code: string; order_name: string; plant: string; buoc: 'CHO_KT' | 'CHO_DUYET'; loai: 'SO_BO' | 'DE_XUAT'; han_giao: string; gui_ten: string; gui_luc: string; ly_do_dc: string | null; cua_toi: boolean }

export function KhChoDuyet({ trongPv }: { trongPv: (plant: string) => boolean }) {
  const { data, error } = useRpc<Cho[]>('kh_cho_duyet');
  const ds = (data || []).filter((x) => trongPv(x.plant));
  if (error) return <ErrorBox message={error} />;
  if (!ds.length) return null;
  return (
    <Card className="p-3 mb-3">
      <b className="text-xs text-slate-900">Kế hoạch chờ kiểm tra / duyệt ({ds.length})</b>
      <ul className="mt-1 divide-y divide-slate-100">
        {ds.map((x) => (
          <li key={x.code} className="py-1.5 flex flex-wrap items-center gap-2 text-xs text-slate-800">
            <PlantBadge plant={x.plant} />
            <Link href={`/ke-hoach/lsx/${encodeURIComponent(x.code)}?tab=kh`} className="font-bold text-blue-700">{x.code}</Link>
            <span>{x.order_name}</span>
            <StatusChip tone="cam">{x.buoc === 'CHO_KT' ? 'Chờ kiểm tra' : 'Chờ duyệt'}</StatusChip>
            {x.cua_toi && <StatusChip tone="do">Chờ bạn</StatusChip>}
            <span className="text-slate-500">
              {x.loai === 'DE_XUAT' ? (x.ly_do_dc ? `Điều chỉnh: ${x.ly_do_dc}` : 'Kế hoạch chi tiết') : 'Kế hoạch sơ bộ'} · hạn {fmtDate(x.han_giao)} · {x.gui_ten} gửi {fmtDate(x.gui_luc)}
            </span>
          </li>
        ))}
      </ul>
    </Card>
  );
}
