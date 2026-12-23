'use client';

import React, { useMemo } from 'react';
import { useRouter } from 'next/navigation';
import { useApp } from '@/context/AppContext';
import { AppShell } from '@/components/layout/AppShell';
import { FACTORY_NAMES, Factory, ORDER_STATUS_LABELS } from '@/types';
import { getMOProgressSnapshot, getProgressWarningMeta } from '@/lib/mo-utils';
import { formatVND, formatDateVN, cn } from '@/lib/utils';
import {
  calculateOnTimeRate,
  compareByDelay,
  getIOCommitmentLateDays,
  getIODelayStatus,
  getMODelayStatus,
  getPODelayStatus,
  getPOProgress,
  getTodayISO,
  summarizeFactoryDelays,
} from '@/lib/delay-utils';
import { DelayBadge } from '@/components/common/DelayBadge';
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
import {
  Layers,
  Factory as FactoryIcon,
  TrendingUp,
  AlertTriangle,
  Clock,
  ExternalLink,
  CheckCircle2,
  Boxes,
  ArrowRight,
  ClipboardCheck,
  Warehouse,
} from 'lucide-react';

export default function DashboardPage() {
  const router = useRouter();
  const {
    orders,
    manufacturingOrders,
    internalOrders,
    materials,
    issues,
    moAdjustments,
    warehouseAlertCount,
    warehouseStock,
    setSelectedOrderId,
    setSelectedMOId,
    setActiveView,
  } = useApp();

  const today = getTodayISO();

  const metrics = useMemo(() => {
    const totalPO = orders.length;
    const activePOValue = orders
      .filter((o) => o.status !== 'HOAN_THANH')
      .reduce((sum, o) => sum + (o.totalValue || 0), 0);

    const runningMOs = manufacturingOrders.filter((mo) => {
      const snap = getMOProgressSnapshot(mo);
      return mo.status !== 'HOAN_THANH' && snap.phaseStatus !== 'HOAN_THANH';
    });

    const moTypeCounts = { L: 0, M: 0, F: 0 };
    let totalOverall = 0;
    manufacturingOrders.forEach((mo) => {
      const t = (mo.moType || mo.type || 'L') as 'L' | 'M' | 'F';
      if (moTypeCounts[t] !== undefined) moTypeCounts[t] += 1;
      totalOverall += getMOProgressSnapshot(mo).overallProgress;
    });

    const avgCompletion =
      manufacturingOrders.length > 0
        ? Math.round((totalOverall / manufacturingOrders.length) * 10) / 10
        : orders.length > 0
        ? Math.round(
            (orders.reduce((s, o) => s + (o.progressPercent || 0), 0) / orders.length) * 10
          ) / 10
        : 0;

    const openIssues = issues.filter((i) => i.status !== 'DA_KHAC_PHUC' && i.status !== 'DONG');
    const criticalIssues = openIssues.filter((i) => i.severity === 'NGHIEM_TRONG_DUNG_CHUYEN');

    // Trễ hạn / nguy cơ trễ tính tự động từ hạn giao và tiến độ
    const poDelays = orders
      .map((o) => ({ item: o, status: getPODelayStatus(o, manufacturingOrders, today) }))
      .sort((a, b) => compareByDelay(a.status, b.status));
    const moDelays = manufacturingOrders
      .map((m) => ({ item: m, status: getMODelayStatus(m, today) }))
      .sort((a, b) => compareByDelay(a.status, b.status));
    const ioDelays = internalOrders
      .map((io) => ({ item: io, status: getIODelayStatus(io, today) }))
      .sort((a, b) => compareByDelay(a.status, b.status));

    const delayedPOs = poDelays.filter((r) => r.status.level === 'TRE');
    const riskPOs = poDelays.filter((r) => r.status.level === 'NGUY_CO');
    const delayedMOs = moDelays.filter((r) => r.status.level === 'TRE');
    const riskMOs = moDelays.filter((r) => r.status.level === 'NGUY_CO');
    const delayedIOs = ioDelays.filter((r) => r.status.level === 'TRE');
    const riskIOs = ioDelays.filter((r) => r.status.level === 'NGUY_CO');
    const missingMaterials = materials.filter((m) => m.status === 'CANH_BAO_THIEU');
    const pendingAdjustments = moAdjustments.filter((r) => r.status === 'CHO_DUYET');

    const totalDelayAlerts =
      delayedPOs.length + delayedMOs.length + delayedIOs.length + missingMaterials.length;

    return {
      totalPO,
      activePOValue,
      runningMOCount: runningMOs.length,
      totalMOCount: manufacturingOrders.length,
      moTypeCounts,
      avgCompletion,
      openIssuesCount: openIssues.length,
      criticalIssuesCount: criticalIssues.length,
      totalDelayAlerts,
      delayedPOs,
      riskPOs,
      delayedMOs,
      riskMOs,
      delayedIOs,
      riskIOs,
      poDelays,
      onTime: calculateOnTimeRate(orders),
      missingMaterials,
      openIssues,
      pendingAdjustments,
    };
  }, [orders, manufacturingOrders, internalOrders, issues, materials, moAdjustments, today]);

  // Biểu đồ tổng hợp tiến độ theo nhà máy
  const factoryChartData = useMemo(() => {
    const factories: Factory[] = ['THCK', 'TBCD', 'NMK'];
    const delaySummary = summarizeFactoryDelays(manufacturingOrders, internalOrders, today);
    return factories.map((f) => {
      const mos = manufacturingOrders.filter((m) => m.factory === f);
      const completed = mos.filter(
        (m) => m.status === 'HOAN_THANH' || getMOProgressSnapshot(m).phaseStatus === 'HOAN_THANH'
      ).length;
      const running = mos.length - completed;
      const avgProgress =
        mos.length > 0
          ? Math.round(
              (mos.reduce((sum, m) => sum + getMOProgressSnapshot(m).overallProgress, 0) /
                mos.length) *
                10
            ) / 10
          : 0;
      const ioCount = internalOrders.filter(
        (io) => io.sourceFactory === f || io.targetFactory === f
      ).length;

      return {
        factory: f,
        name: FACTORY_NAMES[f],
        'Tiến độ TB (%)': avgProgress,
        'LSX đang chạy': running,
        'LSX hoàn thành': completed,
        'Đơn nội bộ (IO)': ioCount,
        totalMO: mos.length,
        lateCount: delaySummary[f].lateCount,
        riskCount: delaySummary[f].riskCount,
      };
    });
  }, [manufacturingOrders, internalOrders, today]);

  // Danh sách cảnh báo ưu tiên (đỏ / vàng)
  const priorityAlerts = useMemo(() => {
    const items: Array<{
      id: string;
      severity: 'red' | 'yellow';
      category: string;
      title: string;
      detail: string;
      actionLabel: string;
      onClick: () => void;
    }> = [];

    metrics.delayedPOs.forEach(({ item: po, status }) => {
      items.push({
        id: `po-delay-${po.id}`,
        severity: 'red',
        category: `PO trễ ${status.daysLate} ngày`,
        title: `${po.orderCode} • ${po.customerName}`,
        detail: `${po.projectName} • Hạn giao: ${formatDateVN(po.deliveryDeadline)} • Tiến độ ${status.progress}%`,
        actionLabel: 'Mở PO',
        onClick: () => {
          setSelectedOrderId(po.id);
          router.push(`/orders?poId=${po.id}`);
        },
      });
    });

    metrics.delayedMOs.forEach(({ item: mo, status }) => {
      items.push({
        id: `mo-delay-${mo.id}`,
        severity: 'red',
        category: `LSX trễ ${status.daysLate} ngày`,
        title: `${mo.moCode} (${mo.factory})`,
        detail: `${mo.productPartName} • Hạn: ${formatDateVN(mo.targetEndDate)} • Tiến độ ${status.progress}%`,
        actionLabel: 'Xem LSX',
        onClick: () => {
          setSelectedMOId(mo.id);
          setActiveView('mo-detail');
          router.push(`/manufacturing-orders?moId=${mo.id}`);
        },
      });
    });

    metrics.openIssues
      .filter((i) => i.severity === 'NGHIEM_TRONG_DUNG_CHUYEN')
      .forEach((iss) => {
        items.push({
          id: `iss-${iss.id}`,
          severity: 'red',
          category: 'Dừng chuyền',
          title: `${iss.issueCode} • ${iss.orderCode}`,
          detail: `${iss.title} (Chậm ${iss.delayDaysImpact} ngày)`,
          actionLabel: 'Xem PO',
          onClick: () => {
            setSelectedOrderId(iss.orderId);
            router.push(`/orders?poId=${iss.orderId}`);
          },
        });
      });

    metrics.missingMaterials.forEach((mat) => {
      items.push({
        id: `mat-${mat.id}`,
        severity: 'red',
        category: 'Thiếu vật tư',
        title: `${mat.materialCode} • ${mat.materialName}`,
        detail: `Thiếu ${mat.shortageQty} ${mat.unit} (${mat.supplier || 'Chưa chốt NCC'})`,
        actionLabel: 'Vật tư',
        onClick: () => router.push('/materials'),
      });
    });

    metrics.delayedIOs.forEach(({ item: io, status }) => {
      items.push({
        id: `io-delay-${io.id}`,
        severity: 'red',
        category: `IO trễ ${status.daysLate} ngày`,
        title: `${io.ioCode} (${io.sourceFactory} ➔ ${io.targetFactory})`,
        detail: `${io.itemDescription} • Hạn cần: ${formatDateVN(io.requiredDate)} • PO ${io.customerOrderCode}`,
        actionLabel: 'Mở PO',
        onClick: () => {
          setSelectedOrderId(io.customerOrderId);
          router.push(`/orders?poId=${io.customerOrderId}`);
        },
      });
    });

    metrics.riskPOs.forEach(({ item: po, status }) => {
      items.push({
        id: `po-risk-${po.id}`,
        severity: 'yellow',
        category: 'PO nguy cơ trễ',
        title: `${po.orderCode} • ${po.customerName}`,
        detail: status.reasons.join(' • '),
        actionLabel: 'Mở PO',
        onClick: () => {
          setSelectedOrderId(po.id);
          router.push(`/orders?poId=${po.id}`);
        },
      });
    });

    metrics.riskMOs.forEach(({ item: mo, status }) => {
      items.push({
        id: `mo-risk-${mo.id}`,
        severity: 'yellow',
        category: 'LSX nguy cơ trễ',
        title: `${mo.moCode} (${mo.factory})`,
        detail: status.reasons.join(' • '),
        actionLabel: 'Xem LSX',
        onClick: () => {
          setSelectedMOId(mo.id);
          setActiveView('mo-detail');
          router.push(`/manufacturing-orders?moId=${mo.id}`);
        },
      });
    });

    metrics.riskIOs.forEach(({ item: io, status }) => {
      const commitLate = getIOCommitmentLateDays(io);
      items.push({
        id: `io-risk-${io.id}`,
        severity: 'yellow',
        category: 'IO nguy cơ trễ',
        title: `${io.ioCode} (${io.sourceFactory} ➔ ${io.targetFactory})`,
        detail: [...status.reasons, commitLate > 0 ? `Cam kết trễ ${commitLate} ngày` : '']
          .filter(Boolean)
          .join(' • '),
        actionLabel: 'Mở PO',
        onClick: () => {
          setSelectedOrderId(io.customerOrderId);
          router.push(`/orders?poId=${io.customerOrderId}`);
        },
      });
    });

    metrics.pendingAdjustments.forEach((adj) => {
      items.push({
        id: `adj-${adj.id}`,
        severity: 'yellow',
        category: 'Chờ duyệt ĐC',
        title: `Điều chỉnh ${adj.moCode}`,
        detail: `${adj.requestedByName}: ${adj.reason}`,
        actionLabel: 'Duyệt ĐC',
        onClick: () => router.push('/manufacturing-orders?tab=adjustments'),
      });
    });

    if (warehouseAlertCount > 0) {
      items.push({
        id: 'wh-low-stock',
        severity: 'red',
        category: 'Tồn kho thấp',
        title: `${warehouseAlertCount} vật tư dưới ngưỡng tối thiểu`,
        detail: `Phát hiện trên tổng ${warehouseStock.length} mã vật tư đồng bộ từ Google Sheet TỒN CHI TIẾT`,
        actionLabel: 'Xem kho',
        onClick: () => router.push('/warehouse?filter=alert'),
      });
    }

    return items;
  }, [metrics, warehouseAlertCount, warehouseStock.length, router, setActiveView, setSelectedMOId, setSelectedOrderId]);

  const avgWarn = getProgressWarningMeta(metrics.avgCompletion);

  return (
    <AppShell>
      <div className="p-6 space-y-6 max-w-[1440px] mx-auto">
        {/* Top Hero Bar */}
        <div className="bg-gradient-to-r from-[#0A3D78] via-[#0d4a91] to-slate-900 rounded-2xl p-6 text-white shadow-lg flex flex-col lg:flex-row lg:items-center justify-between gap-4">
          <div className="space-y-1.5">
            <div className="inline-flex items-center gap-2 px-2.5 py-1 rounded-full bg-white/10 text-sky-200 text-[11px] font-bold border border-white/20">
              <span>BAN KẾ HOẠCH KHỐI CƠ KHÍ &amp; TBCD</span>
            </div>
            <h1 className="text-2xl font-black tracking-tight">
              Tổng Quan Điều Hành Kế Hoạch Khối
            </h1>
            <p className="text-xs text-blue-100/90 max-w-2xl">
              Liên kết dữ liệu trực tiếp giữa Đơn hàng khách (PO) ➔ Lệnh sản xuất (LSX) ➔ Đơn nội bộ (IO) ➔ Vật tư &amp; Tiến độ 3 nhà máy THCK, TBCD, NMK.
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-2 shrink-0">
            <button
              type="button"
              onClick={() => router.push('/progress')}
              className="px-3.5 py-2 rounded-xl bg-white text-[#0A3D78] hover:bg-blue-50 text-xs font-bold inline-flex items-center gap-1.5 shadow-sm transition"
            >
              <span>Xem Tiến độ &amp; Gantt</span>
              <ArrowRight className="w-3.5 h-3.5" />
            </button>
            <button
              type="button"
              onClick={() => router.push('/product-lines')}
              className="px-3.5 py-2 rounded-xl bg-white/10 hover:bg-white/20 text-white border border-white/25 text-xs font-bold transition"
            >
              Thống kê 12 dòng SP
            </button>
          </div>
        </div>

        {/* 5 KPI Cards */}
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-5 gap-4">
          <button
            type="button"
            onClick={() => router.push('/orders')}
            className="text-left bg-white rounded-2xl p-4 border border-slate-200 shadow-xs hover:border-blue-400 transition group"
          >
            <div className="flex items-center justify-between">
              <span className="text-xs font-semibold text-slate-500">Tổng PO khách</span>
              <div className="w-8 h-8 rounded-lg bg-blue-50 text-blue-600 flex items-center justify-center">
                <Layers className="w-4 h-4" />
              </div>
            </div>
            <div className="mt-2 text-2xl font-black text-slate-900">{metrics.totalPO}</div>
            <div className="mt-1 text-[11px] text-slate-500 truncate">
              Đang SX: <b>{formatVND(metrics.activePOValue)}</b>
            </div>
          </button>

          <button
            type="button"
            onClick={() => router.push('/manufacturing-orders')}
            className="text-left bg-white rounded-2xl p-4 border border-slate-200 shadow-xs hover:border-amber-400 transition group"
          >
            <div className="flex items-center justify-between">
              <span className="text-xs font-semibold text-slate-500">LSX đang chạy</span>
              <div className="w-8 h-8 rounded-lg bg-amber-50 text-amber-600 flex items-center justify-center">
                <FactoryIcon className="w-4 h-4" />
              </div>
            </div>
            <div className="mt-2 text-2xl font-black text-slate-900">
              {metrics.runningMOCount}{' '}
              <span className="text-xs font-semibold text-slate-400">/ {metrics.totalMOCount}</span>
            </div>
            <div className="mt-1 text-[11px] text-slate-500">
              L: <b>{metrics.moTypeCounts.L}</b> • M: <b>{metrics.moTypeCounts.M}</b> • F: <b>{metrics.moTypeCounts.F}</b>
            </div>
          </button>

          <button
            type="button"
            onClick={() => router.push('/progress')}
            className="text-left bg-white rounded-2xl p-4 border border-slate-200 shadow-xs hover:border-emerald-400 transition group"
          >
            <div className="flex items-center justify-between">
              <span className="text-xs font-semibold text-slate-500">% Hoàn thành TB</span>
              <div className="w-8 h-8 rounded-lg bg-emerald-50 text-emerald-600 flex items-center justify-center">
                <TrendingUp className="w-4 h-4" />
              </div>
            </div>
            <div className={cn('mt-2 text-2xl font-black', avgWarn.textClass)}>
              {metrics.avgCompletion}%
            </div>
            <div className="w-full bg-slate-100 rounded-full h-1.5 mt-2 overflow-hidden">
              <div className={cn('h-1.5 rounded-full', avgWarn.barClass)} style={{ width: `${metrics.avgCompletion}%` }} />
            </div>
          </button>

          <button
            type="button"
            onClick={() => {
              setActiveView('issues');
              router.push('/');
            }}
            className="text-left bg-white rounded-2xl p-4 border border-slate-200 shadow-xs hover:border-rose-400 transition group"
          >
            <div className="flex items-center justify-between">
              <span className="text-xs font-semibold text-slate-500">Bất cập đang mở</span>
              <div className="w-8 h-8 rounded-lg bg-rose-50 text-rose-600 flex items-center justify-center">
                <AlertTriangle className="w-4 h-4" />
              </div>
            </div>
            <div className="mt-2 text-2xl font-black text-rose-600">{metrics.openIssuesCount}</div>
            <div className="mt-1 text-[11px] text-slate-500">
              Dừng chuyền: <b className="text-rose-600">{metrics.criticalIssuesCount}</b>
            </div>
          </button>

          <button
            type="button"
            onClick={() => router.push('/warehouse?filter=alert')}
            className="text-left bg-white rounded-2xl p-4 border border-slate-200 shadow-xs hover:border-rose-400 transition group"
          >
            <div className="flex items-center justify-between">
              <span className="text-xs font-semibold text-slate-500">Cảnh báo trễ &amp; Tồn kho</span>
              <div className="w-8 h-8 rounded-lg bg-rose-50 text-rose-600 flex items-center justify-center">
                <Warehouse className="w-4 h-4" />
              </div>
            </div>
            <div className="mt-2 text-2xl font-black text-amber-600">
              {metrics.totalDelayAlerts + warehouseAlertCount}
            </div>
            <div className="mt-1 text-[11px] text-slate-500">
              Kho dưới ngưỡng: <b className="text-rose-600">{warehouseAlertCount}</b> • Trễ PO/LSX/IO:{' '}
              <b className="text-rose-600">
                {metrics.delayedPOs.length}/{metrics.delayedMOs.length}/{metrics.delayedIOs.length}
              </b>
            </div>
            <div className="text-[11px] text-slate-500">
              Nguy cơ trễ:{' '}
              <b className="text-orange-600">
                {metrics.riskPOs.length + metrics.riskMOs.length + metrics.riskIOs.length}
              </b>{' '}
              • Đúng hạn:{' '}
              <b className="text-emerald-700">{metrics.onTime.rate === null ? '—' : `${metrics.onTime.rate}%`}</b>
            </div>
          </button>
        </div>

        {/* Chart + Priority Alerts Grid */}
        <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
          {/* Biểu đồ tổng hợp tiến độ theo nhà máy */}
          <div className="lg:col-span-7 bg-white rounded-2xl border border-slate-200 shadow-xs p-5 space-y-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div>
                <h2 className="text-sm font-bold text-slate-900">
                  Biểu Đồ Tổng Hợp Tiến Độ Theo Nhà Máy (THCK • TBCD • NMK)
                </h2>
                <p className="text-[11px] text-slate-500">
                  So sánh % tiến độ tổng hợp trung bình và khối lượng LSX / IO tại 3 nhà máy
                </p>
              </div>
              <button
                type="button"
                onClick={() => router.push('/progress')}
                className="text-xs font-bold text-blue-600 hover:underline inline-flex items-center gap-1"
              >
                <span>Mở Gantt chi tiết</span>
                <ExternalLink className="w-3 h-3" />
              </button>
            </div>

            <div className="h-72 w-full">
              <ResponsiveContainer width="100%" height="100%">
                <BarChart data={factoryChartData} margin={{ top: 10, right: 16, left: -12, bottom: 0 }}>
                  <CartesianGrid strokeDasharray="3 3" stroke="#e2e8f0" />
                  <XAxis dataKey="factory" tick={{ fontSize: 12, fontWeight: 700 }} />
                  <YAxis tick={{ fontSize: 11 }} />
                  <Tooltip
                    contentStyle={{
                      borderRadius: '12px',
                      border: '1px solid #cbd5e1',
                      fontSize: '12px',
                    }}
                  />
                  <Legend wrapperStyle={{ fontSize: '11px' }} />
                  <Bar dataKey="Tiến độ TB (%)" fill="#0A3D78" radius={[6, 6, 0, 0]} />
                  <Bar dataKey="LSX đang chạy" fill="#d97706" radius={[6, 6, 0, 0]} />
                  <Bar dataKey="LSX hoàn thành" fill="#059669" radius={[6, 6, 0, 0]} />
                </BarChart>
              </ResponsiveContainer>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-3 gap-3 pt-2 border-t border-slate-100">
              {factoryChartData.map((row) => {
                const warn = getProgressWarningMeta(row['Tiến độ TB (%)']);
                return (
                  <button
                    key={row.factory}
                    type="button"
                    onClick={() => router.push(`/manufacturing-orders?factory=${row.factory}`)}
                    className="p-3 rounded-xl border border-slate-200 bg-slate-50/70 hover:bg-blue-50/50 text-left transition"
                  >
                    <div className="flex items-center justify-between">
                      <span className="font-black text-xs text-slate-900">{row.factory}</span>
                      <span className={cn('text-[10px] font-bold px-2 py-0.5 rounded-full border', warn.badgeClass)}>
                        {row['Tiến độ TB (%)']}%
                      </span>
                    </div>
                    <div className="text-[11px] text-slate-500 mt-1">
                      Tổng {row.totalMO} LSX • {row['Đơn nội bộ (IO)']} IO liên kết
                    </div>
                    <div className="text-[11px] mt-0.5">
                      <span className={row.lateCount > 0 ? 'text-rose-600 font-bold' : 'text-slate-400'}>
                        Trễ: {row.lateCount}
                      </span>
                      <span className="text-slate-300"> • </span>
                      <span className={row.riskCount > 0 ? 'text-orange-600 font-bold' : 'text-slate-400'}>
                        Nguy cơ: {row.riskCount}
                      </span>
                    </div>
                  </button>
                );
              })}
            </div>
          </div>

          {/* Danh sách cảnh báo ưu tiên */}
          <div className="lg:col-span-5 bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden flex flex-col">
            <div className="px-5 py-4 border-b border-slate-200 bg-slate-50/70 flex items-center justify-between">
              <div>
                <h2 className="text-sm font-bold text-slate-900 flex items-center gap-2">
                  <AlertTriangle className="w-4 h-4 text-rose-600" />
                  <span>Danh Sách Cảnh Báo Ưu Tiên ({priorityAlerts.length})</span>
                </h2>
                <p className="text-[11px] text-slate-500">
                  Đỏ: Trễ hạn / Thiếu VT • Vàng: Nguy cơ trễ / Duyệt ĐC
                </p>
              </div>
              {metrics.pendingAdjustments.length > 0 && (
                <button
                  type="button"
                  onClick={() => router.push('/manufacturing-orders?tab=adjustments')}
                  className="text-[11px] font-bold px-2.5 py-1 rounded-lg bg-amber-100 text-amber-800 border border-amber-300 inline-flex items-center gap-1"
                >
                  <ClipboardCheck className="w-3 h-3" />
                  <span>{metrics.pendingAdjustments.length} ĐC chờ duyệt</span>
                </button>
              )}
            </div>

            <div className="divide-y divide-slate-100 overflow-y-auto max-h-[420px] flex-1">
              {priorityAlerts.map((alert) => (
                <div
                  key={alert.id}
                  className="p-3.5 hover:bg-slate-50 transition flex items-start justify-between gap-3"
                >
                  <div className="space-y-1 min-w-0">
                    <div className="flex items-center gap-2">
                      <span
                        className={cn(
                          'text-[10px] font-bold px-2 py-0.5 rounded-full border shrink-0',
                          alert.severity === 'red'
                            ? 'bg-rose-100 text-rose-800 border-rose-300'
                            : 'bg-amber-100 text-amber-800 border-amber-300'
                        )}
                      >
                        {alert.category}
                      </span>
                      <span className="font-bold text-xs text-slate-900 truncate">{alert.title}</span>
                    </div>
                    <p className="text-[11px] text-slate-600 line-clamp-2">{alert.detail}</p>
                  </div>

                  <button
                    type="button"
                    onClick={alert.onClick}
                    className="px-2.5 py-1 rounded-lg bg-slate-100 hover:bg-blue-600 hover:text-white text-slate-700 text-[11px] font-bold shrink-0 transition"
                  >
                    {alert.actionLabel}
                  </button>
                </div>
              ))}

              {priorityAlerts.length === 0 && (
                <div className="p-10 text-center space-y-2 text-slate-500">
                  <CheckCircle2 className="w-8 h-8 text-emerald-500 mx-auto" />
                  <div className="text-xs font-bold text-emerald-700">
                    Hệ thống ổn định — Không có cảnh báo trễ hạn hay thiếu vật tư.
                  </div>
                </div>
              )}
            </div>
          </div>
        </div>

        {/* Quick Cross-Module Table: PO -> LSX -> IO */}
        <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
          <div className="px-5 py-3.5 border-b border-slate-200 bg-slate-50/70 flex items-center justify-between">
            <h2 className="text-sm font-bold text-slate-900">
              Liên Kết Tổng Hợp PO ➔ LSX ➔ Đơn Nội Bộ (IO)
            </h2>
            <button
              type="button"
              onClick={() => router.push('/orders')}
              className="text-xs font-bold text-blue-600 hover:underline inline-flex items-center gap-1"
            >
              <span>Quản trị đơn hàng</span>
              <ExternalLink className="w-3 h-3" />
            </button>
          </div>
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs border-collapse">
              <thead>
                <tr className="bg-slate-100/80 text-slate-600 font-bold border-b border-slate-200 text-[11px] uppercase">
                  <th className="py-3 px-4">Mã PO &amp; Khách hàng</th>
                  <th className="py-3 px-3 text-center">Nhà máy chính</th>
                  <th className="py-3 px-3 text-center">Số LSX (Loại L)</th>
                  <th className="py-3 px-3 text-center">Số IO liên kết</th>
                  <th className="py-3 px-3 text-center">Vật tư thiếu</th>
                  <th className="py-3 px-3 text-center">Tiến độ PO</th>
                  <th className="py-3 px-3">Trạng thái</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {metrics.poDelays.slice(0, 6).map(({ item: ord, status: poDelay }) => {
                  const mos = manufacturingOrders.filter((m) => (m.poId || m.orderId) === ord.id);
                  const batchCount = mos.filter((m) => (m.moType || m.type || 'L') === 'L').length;
                  const ios = internalOrders.filter((io) => io.customerOrderId === ord.id);
                  const shortMats = materials.filter(
                    (m) => m.orderId === ord.id && m.status === 'CANH_BAO_THIEU'
                  ).length;
                  const progress = getPOProgress(ord, manufacturingOrders);
                  const warn = getProgressWarningMeta(progress);
                  const stMeta = ORDER_STATUS_LABELS[ord.status];

                  return (
                    <tr
                      key={ord.id}
                      onClick={() => router.push(`/orders?poId=${ord.id}`)}
                      className="hover:bg-blue-50/40 cursor-pointer transition"
                    >
                      <td className="py-3 px-4">
                        <div className="font-bold text-blue-700">{ord.orderCode}</div>
                        <div className="text-[11px] text-slate-500">{ord.customerName}</div>
                      </td>
                      <td className="py-3 px-3 text-center font-bold">{ord.primaryFactory}</td>
                      <td className="py-3 px-3 text-center font-semibold">
                        {mos.length} <span className="text-slate-400">({batchCount} L)</span>
                      </td>
                      <td className="py-3 px-3 text-center font-semibold text-indigo-700">{ios.length}</td>
                      <td className="py-3 px-3 text-center">
                        {shortMats > 0 ? (
                          <span className="px-2 py-0.5 rounded bg-rose-100 text-rose-700 font-bold text-[10px] inline-flex items-center gap-1">
                            <Boxes className="w-3 h-3" /> {shortMats} thiếu
                          </span>
                        ) : (
                          <span className="text-emerald-600 font-semibold text-[11px]">Đủ</span>
                        )}
                      </td>
                      <td className="py-3 px-3 text-center">
                        <span className={cn('px-2 py-0.5 rounded-full text-[11px] font-bold border', warn.badgeClass)}>
                          {progress}%
                        </span>
                      </td>
                      <td className="py-3 px-3">
                        <div className="flex flex-wrap items-center gap-1">
                          <span className={cn('text-[10px] font-bold px-2 py-0.5 rounded-full border', stMeta.badgeClass)}>
                            {stMeta.label}
                          </span>
                          <DelayBadge status={poDelay} />
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </div>
      </div>
    </AppShell>
  );
}
