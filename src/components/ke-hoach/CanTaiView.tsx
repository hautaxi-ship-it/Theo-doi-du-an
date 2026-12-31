'use client';

// Cân tải theo tuần: giờ công của các LSX đã phát hành so với năng lực công đoạn. >100% đỏ, 85–100% vàng.
import React, { useState } from 'react';
import Link from 'next/link';
import { ChevronLeft, ChevronRight, FileSpreadsheet } from 'lucide-react';
import { StatusChip, Card, EmptyState, PageHeader, PlantBadge, ScopeSwitcher, Skeleton, usePhamVi } from '@/components/chung';
import { ErrorBox, Modal, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { KhTaiGd } from './KhTaiGd';
import { useRpc } from '@/components/don-hang/common';
import { cn } from '@/lib/utils';
import { trangLsx } from './common';
import { CanTai, TaiRow, gioTuan, tyLe } from './can-tai-tinh';

const cong = (d: string, n: number) => {
  const x = new Date(`${d}T00:00:00`);
  x.setDate(x.getDate() + n);
  return x.toLocaleDateString('en-CA');
};
const ngan = (d: string) => `${d.slice(8, 10)}/${d.slice(5, 7)}`;
const mau = (p: number | null) => (p === null ? 'text-slate-700' : p > 100 ? 'bg-rose-100 text-rose-700 font-bold' : p >= 85 ? 'bg-amber-100 text-amber-800 font-bold' : 'text-slate-800');

export function CanTaiView() {
  const { can } = useAuth();
  const [kieu, setKieu] = useState<'gd' | 'cd'>(() => (can('kh.xem') ? 'gd' : 'cd'));
  const chon = can('kh.xem') && (
    <div role="group" aria-label="Cách cân tải" className="inline-flex flex-wrap rounded-lg border border-slate-200 bg-white p-0.5 mb-3">
      {([['gd', 'Giai đoạn × nhà máy'], ['cd', 'Công đoạn (giờ công)']] as const).map(([id, ten]) => (
        <button key={id} type="button" aria-pressed={kieu === id} onClick={() => setKieu(id)} className={cn('px-3 py-1.5 rounded-md text-xs font-bold', kieu === id ? 'bg-blue-600 text-white' : 'text-slate-700 hover:bg-slate-100')}>
          {ten}
        </button>
      ))}
    </div>
  );
  return kieu === 'gd' ? <KhTaiGd chonKieu={chon} /> : <TaiCongDoan chonKieu={chon} />;
}

function TaiCongDoan({ chonKieu }: { chonKieu: React.ReactNode }) {
  const pv = usePhamVi();
  const [tu, setTu] = useState('');
  const [tuan, setTuan] = useState(8);
  const { data, error, setError } = useRpc<CanTai>('lsx_can_tai', { ...(tu ? { p_tu: tu } : {}), p_tuan: tuan });
  const [o, setO] = useState<{ r: TaiRow; w: number } | null>(null);
  const rows = (data?.rows || []).filter((r) => !pv.nm || r.plant === pv.nm);
  const weeks = data ? Array.from({ length: data.tuan }, (_, i) => cong(data.tu, i * 7)) : [];

  const xuat = async () => {
    const xl = await import('@/lib/dh-excel');
    const dong = (ds: TaiRow[]) =>
      ds.map((r) =>
        Object.fromEntries([
          ['Nhà máy', r.plant || ''],
          ['Công đoạn', r.stage],
          ['Năng lực (giờ/tuần)', r.cap ?? ''],
          ...weeks.flatMap((w, i) => [
            [`Giờ tuần ${fmtDate(w)}`, gioTuan(r, i)],
            [`% tuần ${fmtDate(w)}`, tyLe(r, i) ?? ''],
          ]),
        ])
      );
    const ten = `Can-tai${pv.nm ? `-${pv.nm}` : ''}-${data!.tu}.xlsx`;
    if (!pv.nm && pv.duoc.length > 1) xl.exportSheets(pv.duoc.map((p) => [p, dong(rows.filter((r) => r.plant === p))]), ten);
    else xl.exportSheet(dong(rows), 'Can tai', ten);
  };

  return (
    <>
      <ScopeSwitcher />
      <PageHeader
        title="Cân tải"
        subtitle="Giờ công = số lượng LSX × giờ chuẩn, rải đều các ngày làm việc của công đoạn (LSX đã phát hành, đang chạy)."
        actions={
          <button type="button" className={btnSecondary} disabled={!rows.length} onClick={xuat}>
            <FileSpreadsheet className="w-3.5 h-3.5" /> Xuất Excel
          </button>
        }
      />
      {chonKieu}
      <ErrorBox message={error} onClose={() => setError(null)} />
      <div className="flex flex-wrap items-center gap-2 mb-3">
        <button type="button" className={btnSecondary} disabled={!data} onClick={() => setTu(cong(data!.tu, -7 * tuan))} aria-label="Kỳ trước">
          <ChevronLeft className="w-3.5 h-3.5" />
        </button>
        <button type="button" className={btnSecondary} onClick={() => setTu('')}>
          Tuần này
        </button>
        <button type="button" className={btnSecondary} disabled={!data} onClick={() => setTu(cong(data!.tu, 7 * tuan))} aria-label="Kỳ sau">
          <ChevronRight className="w-3.5 h-3.5" />
        </button>
        <select className={cn(inputCls, 'w-auto')} aria-label="Số tuần" value={tuan} onChange={(e) => setTuan(Number(e.target.value))}>
          {[4, 8, 12, 16].map((n) => (
            <option key={n} value={n}>
              {n} tuần
            </option>
          ))}
        </select>
        <span className="flex gap-3 text-[11px] text-slate-700 ml-auto">
          <span className="inline-flex items-center gap-1">
            <span className="w-3 h-3 rounded bg-rose-100 border border-rose-400" /> trên 100%
          </span>
          <span className="inline-flex items-center gap-1">
            <span className="w-3 h-3 rounded bg-amber-100 border border-amber-500" /> 85–100%
          </span>
        </span>
      </div>
      {!data ? (
        <Skeleton />
      ) : !rows.length ? (
        <Card>
          <EmptyState text="Chưa có năng lực công đoạn hoặc tải trong kỳ" hint="Nhập thời gian chuẩn và năng lực ở Danh mục › Thời gian chuẩn & năng lực." />
        </Card>
      ) : (
        <Card>
          <div className="overflow-x-auto">
            <table className="w-full border-collapse">
              <thead>
                <tr className="border-b border-slate-200 bg-slate-50">
                  <th className="sticky left-0 bg-slate-50 text-left text-[10px] font-bold uppercase text-slate-500 px-3 py-2 min-w-[180px]">Công đoạn</th>
                  <th className="text-right text-[10px] font-bold uppercase text-slate-500 px-2 py-2 whitespace-nowrap">Giờ/tuần</th>
                  {weeks.map((w) => (
                    <th key={w} className="text-center text-[10px] font-bold text-slate-500 px-1 py-2 whitespace-nowrap min-w-[58px]">
                      {ngan(w)}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {rows.map((r) => (
                  <tr key={r.stage} className="border-b border-slate-100">
                    <td className="sticky left-0 bg-white px-3 py-1.5 text-xs">
                      <div className="font-semibold text-slate-800">{r.stage}</div>
                      <div className="flex items-center gap-1 text-[11px] text-slate-500">
                        {r.plant && <PlantBadge plant={r.plant} />} {r.workshop}
                      </div>
                    </td>
                    <td className="text-right text-xs tabular-nums px-2">{r.cap ? fmtNum(r.cap) : '—'}</td>
                    {weeks.map((w, i) => {
                      const h = gioTuan(r, i);
                      const p = tyLe(r, i);
                      return (
                        <td key={w} className="p-0.5 text-center">
                          {h > 0 ? (
                            <button
                              type="button"
                              onClick={() => setO({ r, w: i })}
                              className={cn('w-full rounded px-1 py-1.5 text-xs tabular-nums hover:ring-2 hover:ring-blue-500', mau(p))}
                              title={`${r.stage}, tuần ${fmtDate(w)}: ${fmtNum(h, 1)} giờ`}
                            >
                              {p === null ? `${fmtNum(h)}h` : `${p}%`}
                            </button>
                          ) : (
                            <span className="text-slate-400 text-xs">·</span>
                          )}
                        </td>
                      );
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Card>
      )}
      {o && data && (
        <Modal open title={`${o.r.stage} · tuần ${fmtDate(weeks[o.w])}`} onClose={() => setO(null)}>
          <div className="text-xs text-slate-700">
            {fmtNum(gioTuan(o.r, o.w), 1)} giờ / {o.r.cap ? `${fmtNum(o.r.cap)} giờ năng lực (${tyLe(o.r, o.w)}%)` : 'chưa nhập năng lực'}
          </div>
          <ul>
            {o.r.cells
              .filter((c) => c.w === o.w)
              .sort((a, b) => Number(b.lsx.endsWith('-F')) - Number(a.lsx.endsWith('-F')))
              .map((c) => (
                <li key={c.lsx} className="flex justify-between gap-2 border-b border-slate-100 py-1.5 text-xs">
                  <Link href={trangLsx(c.lsx)} className="font-bold text-blue-700 hover:underline">
                    {c.lsx}
                  </Link>
                  {c.lsx.endsWith('-F') && <StatusChip tone="do">Ưu tiên</StatusChip>}
                  <span className="tabular-nums">{fmtNum(c.h, 1)} giờ</span>
                </li>
              ))}
          </ul>
        </Modal>
      )}
    </>
  );
}
