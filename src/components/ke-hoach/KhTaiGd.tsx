'use client';

// Cân tải theo giai đoạn × nhà máy theo tuần (đặc tả F.4)
import React, { useEffect, useRef, useState } from 'react';
import { ChevronLeft, ChevronRight, FileSpreadsheet } from 'lucide-react';
import { Card, EmptyState, PageHeader, PlantBadge, ScopeSwitcher, Skeleton, usePhamVi } from '@/components/chung';
import { ErrorBox, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { useRpc } from '@/components/don-hang/common';
import { cn } from '@/lib/utils';
import { GD_MAU } from './gd-mau';
import { GDS, GD_TEN, mauTai, tinhBu, type Tai } from './kh-bang';

const cong = (d: string, n: number) => new Date(Date.parse(d) + n * 86400000).toISOString().slice(0, 10);

export function KhTaiGd({ chonKieu }: { chonKieu: React.ReactNode }) {
  const pv = usePhamVi();
  const [tu, setTu] = useState('');
  const [so, setSo] = useState(8);
  const { data, error, reload } = useRpc<Tai>('kh_tai_tuan', { ...(tu ? { p_tu: tu } : {}), p_so: so });
  // phần chưa tính xong được tính bù ở nền rồi đọc lại
  const daTinh = useRef('');
  useEffect(() => {
    const khoa = `${tu}|${so}`;
    if (!data?.con || daTinh.current === khoa) return;
    daTinh.current = khoa;
    let song = true;
    void tinhBu(data.con, () => song, reload).catch(() => {});
    return () => void (song = false);
  }, [data, reload, tu, so]);
  const plants = pv.duoc.filter(pv.trongPv);
  const weeks = data ? Array.from({ length: data.so }, (_, i) => cong(data.tu, i * 7)) : [];
  const tim = (g: number, p: string, w: number) => data?.rows.find((o) => o.gd === g && o.plant === p && o.w === w);
  const hang = GDS.flatMap((g) => plants.filter((p) => data?.rows.some((o) => o.gd === g && o.plant === p)).map((p) => ({ g, p })));

  const xuat = async () => {
    const xl = await import('@/lib/dh-excel');
    xl.exportSheet(
      hang.map(({ g, p }) => ({ 'Nhà máy': p, 'Giai đoạn': GD_TEN[g], ...Object.fromEntries(weeks.map((w, i) => [`% tuần ${fmtDate(w)}`, Math.round((tim(g, p, i)?.tai || 0) * 100)])) })),
      'Tai giai doan',
      `Tai-giai-doan${pv.nm ? `-${pv.nm}` : ''}-${data!.tu}.xlsx`
    );
  };

  return (
    <>
      <ScopeSwitcher />
      <PageHeader
        title="Cân tải"
        subtitle="% năng lực theo tuần. Cộng mọi LSX đã phát hành / đang sản xuất: theo đề xuất đã lưu, chưa lưu thì đề xuất tự động."
        actions={
          <button type="button" className={btnSecondary} disabled={!hang.length} onClick={() => void xuat()}>
            <FileSpreadsheet className="w-3.5 h-3.5" /> Xuất Excel
          </button>
        }
      />
      {chonKieu}
      <ErrorBox message={error} />
      <div className="flex flex-wrap items-center gap-2 mb-3">
        <button type="button" className={btnSecondary} disabled={!data} onClick={() => setTu(cong(data!.tu, -7 * so))} aria-label="Kỳ trước"><ChevronLeft className="w-3.5 h-3.5" /></button>
        <button type="button" className={btnSecondary} onClick={() => setTu('')}>Tuần này</button>
        <button type="button" className={btnSecondary} disabled={!data} onClick={() => setTu(cong(data!.tu, 7 * so))} aria-label="Kỳ sau"><ChevronRight className="w-3.5 h-3.5" /></button>
        <select className={cn(inputCls, 'w-auto')} aria-label="Số tuần" value={so} onChange={(e) => setSo(Number(e.target.value))}>
          {[4, 8, 12, 16].map((n) => <option key={n} value={n}>{n} tuần</option>)}
        </select>
        <span className="flex gap-3 text-[11px] text-slate-700 ml-auto">
          <span className="inline-flex items-center gap-1"><span className="w-3 h-3 rounded bg-rose-100 border border-rose-400" /> trên 100%</span>
          <span className="inline-flex items-center gap-1"><span className="w-3 h-3 rounded bg-amber-100 border border-amber-500" /> 85–100%</span>
        </span>
      </div>
      {!!data?.con && <div role="status" className="text-xs text-amber-800 mb-2">Đang tính lại ở nền, còn {data.con} LSX. Số đang hiện là của lần tính trước.</div>}
      {!!data?.khong_ct && <div className="text-xs text-amber-800 mb-2">{data.khong_ct} LSX đang chạy chưa có chi tiết (BOM) nên chưa tính được vào tải.</div>}
      {!data ? (
        <Skeleton />
      ) : !hang.length ? (
        <Card><EmptyState text="Không có tải trong kỳ" /></Card>
      ) : (
        <Card>
          <div className="overflow-x-auto">
            <table className="w-full border-collapse">
              <thead>
                <tr className="border-b border-slate-200 bg-slate-50">
                  <th className="sticky left-0 bg-slate-50 text-left text-[10px] font-bold uppercase text-slate-500 px-3 py-2 min-w-[180px]">Giai đoạn · nhà máy</th>
                  {weeks.map((w) => <th key={w} className="text-center text-[10px] font-bold text-slate-500 px-1 py-2 whitespace-nowrap min-w-[58px]">{fmtDate(w).slice(0, 5)}</th>)}
                </tr>
              </thead>
              <tbody>
                {hang.map(({ g, p }, i) => (
                  <tr key={`${g}-${p}`} className={cn('border-b border-slate-100', i > 0 && hang[i - 1].g !== g && 'border-t-2 border-t-slate-200')}>
                    <td className="sticky left-0 bg-white px-3 py-1.5 text-xs whitespace-nowrap">
                      <span aria-hidden="true" className="inline-block w-2.5 h-2.5 rounded-sm mr-1.5 align-middle" style={{ background: GD_MAU[g] }} />
                      <span className="font-semibold text-slate-800 mr-1.5">{GD_TEN[g]}</span>
                      <PlantBadge plant={p} />
                    </td>
                    {weeks.map((w, j) => {
                      const o = tim(g, p, j);
                      return (
                        <td key={w} className="p-0.5 text-center">
                          {o ? (
                            <span className={cn('block rounded px-1 py-1.5 text-xs tabular-nums', mauTai(o.tai))} title={`${GD_TEN[g]} ${p}, tuần ${fmtDate(w)}: ${o.lsx} LSX`}>{fmtNum(o.tai * 100, 0)}%</span>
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
    </>
  );
}
