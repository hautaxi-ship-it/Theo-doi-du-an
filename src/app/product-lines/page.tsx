'use client';

import React, { useMemo, useState } from 'react';
import { useRouter } from 'next/navigation';
import { AppShell } from '@/components/layout/AppShell';
import { useApp } from '@/context/AppContext';
import {
  PRODUCT_LINE_OPTIONS,
  ProductLineCode,
  MO_DETAIL_PHASE_META,
  ORDER_STATUS_LABELS,
} from '@/types';
import { getMOProgressSnapshot, getProgressWarningMeta } from '@/lib/mo-utils';
import { formatDateVN, cn } from '@/lib/utils';
import {
  ResponsiveContainer,
  BarChart,
  Bar,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  Legend,
} from 'recharts';
import { Package, ExternalLink, Factory as FactoryIcon, Layers } from 'lucide-react';

export default function ProductLinesPage() {
  const router = useRouter();
  const {
    orders,
    manufacturingOrders,
    internalOrders,
    setSelectedOrderId,
    setSelectedMOId,
    setActiveView,
  } = useApp();

  const [selectedLine, setSelectedLine] = useState<ProductLineCode | null>(null);

  const lineStats = useMemo(() => {
    return PRODUCT_LINE_OPTIONS.map((opt) => {
      const mos = manufacturingOrders.filter(
        (mo) => (mo.productLineCode || mo.productLine) === opt.code
      );
      const poIds = Array.from(
        new Set(mos.map((mo) => mo.poId || mo.orderId).filter(Boolean))
      );
      const linkedPOs = orders.filter((o) => poIds.includes(o.id));
      const moIdSet = new Set(mos.map((m) => m.id));
      const linkedIOs = internalOrders.filter(
        (io) => io.manufacturingOrderId && moIdSet.has(io.manufacturingOrderId)
      );

      const typeCounts = { L: 0, M: 0, F: 0 };
      let sumProgress = 0;
      let runningCount = 0;

      mos.forEach((mo) => {
        const t = (mo.moType || mo.type || 'L') as 'L' | 'M' | 'F';
        if (typeCounts[t] !== undefined) typeCounts[t] += 1;
        const snap = getMOProgressSnapshot(mo);
        sumProgress += snap.overallProgress;
        if (mo.status !== 'HOAN_THANH' && snap.phaseStatus !== 'HOAN_THANH') {
          runningCount += 1;
        }
      });

      const avgProgress =
        mos.length > 0 ? Math.round((sumProgress / mos.length) * 10) / 10 : 0;

      return {
        code: opt.code,
        label: opt.label,
        poCount: linkedPOs.length,
        moCount: mos.length,
        runningCount,
        ioCount: linkedIOs.length,
        typeCounts,
        avgProgress,
        mos,
        linkedPOs,
      };
    });
  }, [orders, manufacturingOrders, internalOrders]);

  const activeLineDetail = useMemo(() => {
    if (selectedLine) {
      return lineStats.find((l) => l.code === selectedLine) || null;
    }
    return lineStats.find((l) => l.moCount > 0) || lineStats[0] || null;
  }, [lineStats, selectedLine]);

  const chartData = lineStats.map((item) => ({
    code: item.code,
    'Số PO': item.poCount,
    'Số LSX': item.moCount,
    'Tiến độ TB (%)': item.avgProgress,
  }));

  return (
    <AppShell>
      <div className="p-6 space-y-6 max-w-[1440px] mx-auto">
        {/* Header */}
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
          <div>
            <h1 className="text-xl font-black text-slate-900 tracking-tight flex items-center gap-2">
              <Package className="w-5 h-5 text-purple-600" />
              <span>Thống Kê Theo 12 Dòng Sản Phẩm Khối Cơ Khí &amp; TBCD</span>
            </h1>
            <p className="text-xs text-slate-500 mt-0.5">
              Tổng hợp số lượng PO, Lệnh sản xuất (L/M/F), IO liên kết và % tiến độ trung bình theo từng mã dòng sản phẩm
            </p>
          </div>
        </div>

        {/* Chart */}
        <div className="bg-white rounded-2xl border border-slate-200 shadow-xs p-5 space-y-3">
          <div className="flex items-center justify-between">
            <h2 className="text-sm font-bold text-slate-900">
              Biểu Đồ Phân Bổ PO, LSX &amp; Tiến Độ Trung Bình Theo Dòng Sản Phẩm
            </h2>
          </div>
          <div className="h-72 w-full">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={chartData} margin={{ top: 10, right: 16, left: -12, bottom: 0 }}>
                <CartesianGrid strokeDasharray="3 3" stroke="#e2e8f0" />
                <XAxis dataKey="code" tick={{ fontSize: 11, fontWeight: 700 }} />
                <YAxis tick={{ fontSize: 11 }} />
                <Tooltip
                  contentStyle={{
                    borderRadius: '12px',
                    border: '1px solid #cbd5e1',
                    fontSize: '12px',
                  }}
                />
                <Legend wrapperStyle={{ fontSize: '11px' }} />
                <Bar dataKey="Tiến độ TB (%)" fill="#0A3D78" radius={[4, 4, 0, 0]} />
                <Bar dataKey="Số LSX" fill="#d97706" radius={[4, 4, 0, 0]} />
                <Bar dataKey="Số PO" fill="#7c3aed" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </div>

        {/* 12 Product Lines Table */}
        <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
          <div className="px-5 py-3.5 border-b border-slate-200 bg-slate-50/70 flex items-center justify-between">
            <h2 className="text-sm font-bold text-slate-900">
              Bảng Thống Kê Chi Tiết 12 Mã Dòng Sản Phẩm
            </h2>
            <span className="text-[11px] text-slate-500">
              Bấm vào dòng bất kỳ để xem PO &amp; LSX thuộc dòng sản phẩm đó
            </span>
          </div>

          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs border-collapse">
              <thead>
                <tr className="bg-slate-100/80 text-slate-600 font-bold border-b border-slate-200 text-[11px] uppercase">
                  <th className="py-3 px-4">Mã Dòng SP</th>
                  <th className="py-3 px-4">Tên Dòng Sản Phẩm</th>
                  <th className="py-3 px-3 text-center">Số PO</th>
                  <th className="py-3 px-3 text-center">Tổng LSX</th>
                  <th className="py-3 px-3 text-center">Phân Loại (L / M / F)</th>
                  <th className="py-3 px-3 text-center">Đang Chạy</th>
                  <th className="py-3 px-3 text-center">IO Liên Kết</th>
                  <th className="py-3 px-4 text-center">Tiến Độ TB (%)</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100 text-slate-700">
                {lineStats.map((row) => {
                  const isSelected = activeLineDetail?.code === row.code;
                  const warn = getProgressWarningMeta(row.avgProgress);

                  return (
                    <tr
                      key={row.code}
                      onClick={() => setSelectedLine(row.code)}
                      className={cn(
                        'cursor-pointer transition',
                        isSelected ? 'bg-blue-50/70' : 'hover:bg-slate-50'
                      )}
                    >
                      <td className="py-3 px-4 font-mono font-black text-indigo-900">
                        {row.code}
                      </td>
                      <td className="py-3 px-4 font-bold text-slate-900">{row.label}</td>
                      <td className="py-3 px-3 text-center font-bold text-blue-700">
                        {row.poCount}
                      </td>
                      <td className="py-3 px-3 text-center font-bold text-slate-900">
                        {row.moCount}
                      </td>
                      <td className="py-3 px-3 text-center font-mono text-[11px]">
                        <span className="text-emerald-700 font-bold">{row.typeCounts.L}</span> /{' '}
                        <span className="text-sky-700 font-bold">{row.typeCounts.M}</span> /{' '}
                        <span className="text-rose-700 font-bold">{row.typeCounts.F}</span>
                      </td>
                      <td className="py-3 px-3 text-center font-semibold text-amber-700">
                        {row.runningCount}
                      </td>
                      <td className="py-3 px-3 text-center font-semibold text-indigo-700">
                        {row.ioCount}
                      </td>
                      <td className="py-3 px-4 text-center">
                        {row.moCount > 0 ? (
                          <div className="inline-flex items-center gap-2">
                            <span className={cn('px-2.5 py-0.5 rounded-full text-[11px] font-black border', warn.badgeClass)}>
                              {row.avgProgress}%
                            </span>
                          </div>
                        ) : (
                          <span className="text-slate-400 text-[11px]">Chưa có LSX</span>
                        )}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </div>

        {/* Drilldown Panel for Selected Product Line */}
        {activeLineDetail && (
          <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
            <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
              <div className="px-5 py-3.5 border-b border-slate-200 bg-slate-50/70 flex items-center justify-between">
                <h3 className="text-xs font-bold text-slate-900 flex items-center gap-2">
                  <Layers className="w-4 h-4 text-blue-600" />
                  <span>
                    PO thuộc dòng {activeLineDetail.code} — {activeLineDetail.label} ({activeLineDetail.linkedPOs.length})
                  </span>
                </h3>
              </div>
              <div className="divide-y divide-slate-100">
                {activeLineDetail.linkedPOs.map((po) => {
                  const st = ORDER_STATUS_LABELS[po.status];
                  return (
                    <div
                      key={po.id}
                      onClick={() => {
                        setSelectedOrderId(po.id);
                        setActiveView('order-detail');
                        router.push(`/orders?poId=${po.id}`);
                      }}
                      className="p-3.5 hover:bg-blue-50/40 cursor-pointer flex items-center justify-between gap-3 transition"
                    >
                      <div className="min-w-0">
                        <div className="font-bold text-xs text-blue-700 flex items-center gap-1">
                          <span>{po.orderCode}</span>
                          <ExternalLink className="w-3 h-3" />
                        </div>
                        <div className="text-[11px] text-slate-700 font-semibold truncate">
                          {po.customerName}
                        </div>
                        <div className="text-[10px] text-slate-400 truncate">{po.projectName}</div>
                      </div>
                      <div className="text-right shrink-0 space-y-1">
                        <span className={cn('text-[10px] font-bold px-2 py-0.5 rounded-full border', st.badgeClass)}>
                          {st.label}
                        </span>
                        <div className="text-[11px] font-black text-slate-800">{po.progressPercent}%</div>
                      </div>
                    </div>
                  );
                })}
                {activeLineDetail.linkedPOs.length === 0 && (
                  <div className="p-6 text-center text-xs text-slate-400">
                    Chưa có PO nào phát hành LSX thuộc dòng {activeLineDetail.code}.
                  </div>
                )}
              </div>
            </div>

            <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
              <div className="px-5 py-3.5 border-b border-slate-200 bg-slate-50/70 flex items-center justify-between">
                <h3 className="text-xs font-bold text-slate-900 flex items-center gap-2">
                  <FactoryIcon className="w-4 h-4 text-amber-600" />
                  <span>
                    LSX thuộc dòng {activeLineDetail.code} ({activeLineDetail.mos.length})
                  </span>
                </h3>
              </div>
              <div className="divide-y divide-slate-100">
                {activeLineDetail.mos.map((mo) => {
                  const snap = getMOProgressSnapshot(mo);
                  const phaseMeta = MO_DETAIL_PHASE_META[snap.phaseStatus];
                  const warn = getProgressWarningMeta(snap.overallProgress);
                  return (
                    <div
                      key={mo.id}
                      onClick={() => {
                        setSelectedMOId(mo.id);
                        setActiveView('mo-detail');
                        router.push(`/manufacturing-orders?moId=${mo.id}`);
                      }}
                      className="p-3.5 hover:bg-amber-50/40 cursor-pointer flex items-center justify-between gap-3 transition"
                    >
                      <div className="min-w-0">
                        <div className="font-mono font-black text-xs text-amber-900 flex items-center gap-1.5">
                          <span>{mo.moCode}</span>
                          <ExternalLink className="w-3 h-3 text-amber-500" />
                        </div>
                        <div className="text-[11px] text-slate-700 truncate">{mo.productPartName}</div>
                        <div className="text-[10px] text-slate-400">
                          PO: {mo.orderCode} • NM: {mo.factory} • Hạn: {formatDateVN(mo.targetEndDate)}
                        </div>
                      </div>
                      <div className="text-right shrink-0 space-y-1">
                        <span className={cn('text-[10px] font-bold px-2 py-0.5 rounded-full border block', warn.badgeClass)}>
                          {snap.overallProgress}%
                        </span>
                        <span className="text-[10px] text-slate-500 block">{phaseMeta.label}</span>
                      </div>
                    </div>
                  );
                })}
                {activeLineDetail.mos.length === 0 && (
                  <div className="p-6 text-center text-xs text-slate-400">
                    Chưa có Lệnh sản xuất nào thuộc dòng {activeLineDetail.code}.
                  </div>
                )}
              </div>
            </div>
          </div>
        )}
      </div>
    </AppShell>
  );
}
