'use client';

import React, { useCallback, useEffect, useState } from 'react';
import { RefreshCw } from 'lucide-react';
import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { rpc } from '@/lib/supabase';
import { btnSecondary, Card, Empty, ErrorBox, fmtNum, Loading, PageHeader } from '@/components/common/ui';
import { KpiStrip, PlantCompareTable, ScopeSwitcher, tachNhaMay, usePhamVi } from '@/components/chung';
import type { SoSanhHang } from '@/components/chung';
import { cn } from '@/lib/utils';
import { CG_KIND_LABEL, plantTqLabel, type OvwStats, type TqNhaMay } from '@/types';
import { KindBadge, Pct } from './common';

// Tổng quan sản xuất: số chi tiết đang làm / trễ hạn / hoàn thành theo nhà máy (tq_nha_may 0029),
// hàng chờ nhận giữa nhà máy / xưởng, sản lượng ghi nhận 14 ngày và công đoạn chậm nhất (ovw_stats của hệ thống cũ).
// Chỉ các nhà máy theo dõi (cấu hình app_settings 'tracked_plants': THCK, NMK, TBCD); bước của đơn vị bên ngoài tính vào nhà máy gửi đi.
// Đơn vị đếm là CHI TIẾT: một chi tiết đi qua 2 nhà máy được tính ở cả 2 nhà máy (theo các công đoạn của nhà máy đó).

const PLANT_CLS: Record<string, string> = {
  THCK: 'border-t-plant-thck-soft',
  TBCD: 'border-t-plant-tbcd-soft',
  NMK: 'border-t-plant-nmk-soft',
};

export function TongQuanView() {
  const [tq, setTq] = useState<TqNhaMay | null>(null);
  const [ov, setOv] = useState<OvwStats | null>(null);
  const [loading, setLoading] = useState(true);
  const [err, setErr] = useState<string | null>(null);

  const pv = usePhamVi();
  const load = useCallback(async () => {
    setLoading(true);
    setErr(null);
    try {
      const [a, b] = await Promise.all([rpc<TqNhaMay>('tq_nha_may'), pv.nm ? rpc<OvwStats>('tq_san_luong', { p_nm: pv.nm }) : rpc<OvwStats>('ovw_stats', {})]);
      setTq(a);
      setOv(b);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setLoading(false);
    }
  }, [pv.nm]);
  useEffect(() => {
    load();
  }, [load]);

  // chỉ số của phạm vi đang chọn: một nhà máy lấy dòng của nhà máy đó, Toàn khối lấy số chung (chi tiết đếm một lần)
  const cuaNm = (p: string) => tq?.plants.find((x) => x.plant === p);
  const it = pv.nm ? cuaNm(pv.nm) : tq?.items;
  const nhaMay = (tq?.plants || []).filter((p) => pv.trongPv(p.plant));
  const hoCho = (tq?.handover || []).filter((h) => pv.trongPv(h.plant));
  type So = 'total' | 'doing' | 'late' | 'done' | 'todo' | 'ho_wait';
  const CHI_SO: [So, string, ('do' | 'cam' | 'xong')?][] = [
    ['total', 'Tổng chi tiết'],
    ['doing', 'Chi tiết đang làm', 'cam'],
    ['late', 'Chi tiết trễ hạn', 'do'],
    ['done', 'Chi tiết hoàn thành', 'xong'],
    ['todo', 'Chi tiết chưa bắt đầu'],
  ];
  const tong = (k: So) => (k === 'ho_wait' ? (tq?.plants || []).reduce((s, p) => s + p.ho_wait, 0) : tq?.items[k]);
  const hang = (id: string, label: string, lay: (p: string) => number | undefined, ca: number | undefined, them: Partial<SoSanhHang> = {}): SoSanhHang => ({
    id,
    label,
    values: { ...Object.fromEntries(pv.duoc.map((p) => [p, lay(p)])), TONG: ca },
    ...them,
  });
  const tyLe = (x?: { total: number; done: number }) => (x?.total ? Math.round((100 * x.done) / x.total) : undefined);
  const soSanh: SoSanhHang[] = [
    ...CHI_SO.map(([k, t]) => hang(k, t, (p) => cuaNm(p)?.[k], tong(k), k === 'late' ? { tot: 'thap' } : {})),
    hang('pct', 'Tỷ lệ hoàn thành', (p) => tyLe(cuaNm(p)), tyLe(tq?.items), { tot: 'cao', dinhDang: (v) => `${v}%` }),
    hang('ho', 'Dòng chờ nhận từ nơi khác', (p) => cuaNm(p)?.ho_wait, tong('ho_wait'), { tot: 'thap' }),
  ];
  const days = (ov?.days || []).map((d) => ({ ...d, n: d.d.slice(8, 10) + '/' + d.d.slice(5, 7) }));

  return (
    <div className="max-w-6xl">
      <ScopeSwitcher />
      <PageHeader
        title="Tổng quan sản xuất"
        subtitle={`Theo các công đoạn bạn được xem. Ngày ${tq?.today ? tq.today.split('-').reverse().join('/') : '—'}.`}
        actions={
          <button type="button" className={btnSecondary} onClick={load} disabled={loading}>
            <RefreshCw className={cn('w-3.5 h-3.5', loading && 'animate-spin')} /> Tải lại
          </button>
        }
      />
      <ErrorBox message={err} onClose={() => setErr(null)} />
      {loading && !tq ? (
        <Loading />
      ) : !tq ? null : (
        <div className="space-y-4">
          {it && (
            <KpiStrip
              items={CHI_SO.map(([k, label, tone]) => ({ id: k, label, tone, value: fmtNum(it[k as keyof typeof it] as number), tach: tachNhaMay(pv, (p) => fmtNum(cuaNm(p)?.[k] ?? 0)) }))}
            />
          )}
          <PlantCompareTable rows={soSanh} exportName="Tien-do-so-sanh-nha-may" title="So sánh các nhà máy (số chi tiết; một chi tiết qua 2 nhà máy tính ở cả 2)" />

          <div>
            <div className="text-xs font-bold text-slate-700 mb-2">
              Theo nhà máy <span className="font-normal text-slate-500">(số chi tiết; trễ hạn = chi tiết có công đoạn của nhà máy đã quá hạn mà chưa xong)</span>
            </div>
            {nhaMay.length === 0 ? (
              <Card>
                <Empty text="Chưa có chi tiết nào." />
              </Card>
            ) : (
              <div className="grid sm:grid-cols-2 lg:grid-cols-3 gap-3">
                {nhaMay.map((p) => (
                  <Card key={p.plant} className={cn('p-4 border-t-4', PLANT_CLS[p.plant] || 'border-t-slate-300')}>
                    <div className="flex items-baseline justify-between gap-2">
                      <div className="text-sm font-black text-slate-900">{p.plant}</div>
                      <div className="text-[10px] text-slate-500 truncate">{p.name}</div>
                    </div>
                    <div className="mt-2">
                      <Pct value={p.total ? (100 * p.done) / p.total : 0} />
                    </div>
                    <div className="grid grid-cols-4 gap-1 mt-3 text-center">
                      {[
                        ['Đang làm', p.doing, 'text-amber-700'],
                        ['Trễ hạn', p.late, 'text-rose-700'],
                        ['Xong', p.done, 'text-emerald-700'],
                        ['Chưa làm', p.todo, 'text-slate-500'],
                      ].map(([t, v, c]) => (
                        <div key={String(t)}>
                          <div className={cn('text-base font-black', String(c))}>{fmtNum(Number(v))}</div>
                          <div className="text-[9px] text-slate-500">CT {String(t).toLowerCase()}</div>
                        </div>
                      ))}
                    </div>
                    {p.ho_wait > 0 && <div className="mt-2 text-[11px] text-orange-700">Chờ nhận từ nhà máy / xưởng khác: {fmtNum(p.ho_wait)} dòng</div>}
                  </Card>
                ))}
              </div>
            )}
          </div>

          <div className="grid lg:grid-cols-2 gap-3">
            <Card className="p-4">
              <div className="text-xs font-bold text-slate-700 mb-2">Sản lượng ghi nhận 14 ngày</div>
              <div className="h-48">
                <ResponsiveContainer width="100%" height="100%">
                  <BarChart data={days} margin={{ top: 4, right: 4, left: -16, bottom: 0 }}>
                    <CartesianGrid strokeDasharray="3 3" vertical={false} stroke="#e2e8f0" />
                    <XAxis dataKey="n" tick={{ fontSize: 10 }} interval={1} />
                    <YAxis tick={{ fontSize: 10 }} allowDecimals={false} />
                    <Tooltip formatter={(v: number) => [fmtNum(v), 'Số lượng']} labelFormatter={(l) => `Ngày ${l}`} />
                    <Bar dataKey="q" fill="rgb(var(--acc-600))" radius={[3, 3, 0, 0]} />
                  </BarChart>
                </ResponsiveContainer>
              </div>
            </Card>
            <Card className="p-4">
              <div className="text-xs font-bold text-slate-700 mb-2">Công đoạn chậm nhất (theo LSX đang mở)</div>
              {(ov?.slow || []).length === 0 ? (
                <Empty text="Không có công đoạn nào đang dở." />
              ) : (
                <ul className="space-y-2">
                  {(ov?.slow || []).map((s) => (
                    <li key={s.stage} className="text-xs">
                      <div className="flex justify-between gap-2">
                        <span className="font-semibold text-slate-800">{s.stage}</span>
                        <span className="text-slate-500">
                          {fmtNum(s.q)}/{fmtNum(s.r)}
                          {s.late > 0 && <span className="text-rose-600"> · {s.late} LSX trễ</span>}
                        </span>
                      </div>
                      <Pct value={s.pct} />
                    </li>
                  ))}
                </ul>
              )}
            </Card>
          </div>

          <Card className="p-4">
            <div className="text-xs font-bold text-slate-700 mb-2">Hàng đang chờ nhận</div>
            {hoCho.length === 0 ? (
              <Empty text="Không có hàng chờ nhận." />
            ) : (
              <table className="w-full text-xs">
                <thead className="text-[10px] text-slate-500 uppercase">
                  <tr className="border-b border-slate-100">
                    <th className="text-left py-1.5">Nhà máy nhận</th>
                    <th className="text-left">Loại</th>
                    <th className="text-right">Số dòng</th>
                    <th className="text-right">Số lượng</th>
                  </tr>
                </thead>
                <tbody>
                  {hoCho.map((h) => (
                    <tr key={`${h.plant}-${h.kind}`} className="border-b border-slate-50">
                      <td className="py-1.5 font-semibold">{plantTqLabel(h.plant)}</td>
                      <td title={CG_KIND_LABEL[h.kind]}>
                        <KindBadge kind={h.kind} />
                      </td>
                      <td className="text-right">{fmtNum(h.n)}</td>
                      <td className="text-right">{fmtNum(h.qty, 3)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Card>
        </div>
      )}
    </div>
  );
}
