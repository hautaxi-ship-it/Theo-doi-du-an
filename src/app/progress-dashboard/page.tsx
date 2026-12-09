'use client';

import React, { useState, useEffect, useMemo } from 'react';
import { useRouter } from 'next/navigation';
import { useAuth } from '@/context/AuthContext';
import { useApp } from '@/context/AppContext';
import { Sidebar } from '@/components/layout/Sidebar';
import { Header } from '@/components/layout/Header';
import { MOGanttChart } from '@/components/manufacturing/MOGanttChart';
import { CreateOrderModal } from '@/components/orders/CreateOrderModal';
import { CreateManufacturingOrderModal } from '@/components/orders/CreateManufacturingOrderModal';
import { CreateInternalOrderModal } from '@/components/orders/CreateInternalOrderModal';
import { FirebaseConfigModal } from '@/components/config/FirebaseConfigModal';
import { MO_DETAIL_PHASE_META, MO_TYPE_LABELS, MOType } from '@/types';
import {
  getMOProgressSnapshot,
  getProgressWarningMeta,
  isMOVisibleInProgressDashboard,
} from '@/lib/mo-utils';
import { formatDateVN, cn } from '@/lib/utils';
import {
  BarChart3,
  ArrowUpDown,
  ArrowUp,
  ArrowDown,
  ExternalLink,
  Loader2,
  AlertTriangle,
  CheckCircle2,
  Clock,
  Search,
} from 'lucide-react';

export default function ProgressDashboardPage() {
  const router = useRouter();
  const { currentUser, loading: authLoading } = useAuth();
  const {
    manufacturingOrders,
    selectedOrderId,
    setSelectedOrderId,
    setSelectedMOId,
    setActiveView,
  } = useApp();

  // Bộ lọc & sắp xếp
  const [filterFactory, setFilterFactory] = useState<string>('ALL');
  const [filterStatus, setFilterStatus] = useState<string>('ALL');
  const [filterMonth, setFilterMonth] = useState<string>('ALL');
  const [search, setSearch] = useState<string>('');
  const [sortOrder, setSortOrder] = useState<'asc' | 'desc'>('asc');

  // Modals cho Header
  const [isCreateOrderOpen, setIsCreateOrderOpen] = useState(false);
  const [isCreateMOOpen, setIsCreateMOOpen] = useState(false);
  const [isCreateIOOpen, setIsCreateIOOpen] = useState(false);
  const [isFirebaseConfigOpen, setIsFirebaseConfigOpen] = useState(false);

  useEffect(() => {
    if (!authLoading && !currentUser) {
      router.replace('/login');
    }
  }, [authLoading, currentUser, router]);

  // Chỉ lấy LSX chưa hoàn thành hoặc hoàn thành trong 30 ngày gần nhất
  const activeOrRecentMOs = useMemo(
    () => manufacturingOrders.filter((mo) => isMOVisibleInProgressDashboard(mo)),
    [manufacturingOrders]
  );

  const monthOptions = useMemo(
    () =>
      Array.from(
        new Set(
          activeOrRecentMOs
            .map((mo) => mo.yearMonth || (mo.startDate ? mo.startDate.slice(0, 7).replace('-', '') : ''))
            .filter(Boolean)
        )
      ).sort((a, b) => b.localeCompare(a)),
    [activeOrRecentMOs]
  );

  const filteredAndSorted = useMemo(() => {
    const filtered = activeOrRecentMOs.filter((mo) => {
      const snapshot = getMOProgressSnapshot(mo);
      const moMonth = mo.yearMonth || (mo.startDate ? mo.startDate.slice(0, 7).replace('-', '') : '');

      if (filterFactory !== 'ALL' && mo.factory !== filterFactory) return false;
      if (filterMonth !== 'ALL' && moMonth !== filterMonth) return false;

      if (filterStatus !== 'ALL') {
        if (filterStatus === 'TRE_HAN') {
          if (mo.status !== 'TRE_HAN') return false;
        } else if (snapshot.phaseStatus !== filterStatus) {
          return false;
        }
      }

      if (search.trim()) {
        const q = search.toLowerCase();
        const match =
          mo.moCode.toLowerCase().includes(q) ||
          mo.orderCode.toLowerCase().includes(q) ||
          mo.productPartName.toLowerCase().includes(q);
        if (!match) return false;
      }

      return true;
    });

    return filtered.sort((a, b) => {
      const progA = getMOProgressSnapshot(a).overallProgress;
      const progB = getMOProgressSnapshot(b).overallProgress;
      if (progA !== progB) {
        return sortOrder === 'asc' ? progA - progB : progB - progA;
      }
      return (a.targetEndDate || '').localeCompare(b.targetEndDate || '');
    });
  }, [activeOrRecentMOs, filterFactory, filterStatus, filterMonth, search, sortOrder]);

  // Thống kê cảnh báo theo tổng số LSX sau bộ lọc
  const kpiStats = useMemo(() => {
    let red = 0;
    let yellow = 0;
    let green = 0;
    let sum = 0;
    filteredAndSorted.forEach((mo) => {
      const prog = getMOProgressSnapshot(mo).overallProgress;
      sum += prog;
      if (prog < 50) red += 1;
      else if (prog <= 80) yellow += 1;
      else green += 1;
    });
    const avg =
      filteredAndSorted.length > 0 ? Math.round((sum / filteredAndSorted.length) * 10) / 10 : 0;
    return { total: filteredAndSorted.length, red, yellow, green, avg };
  }, [filteredAndSorted]);

  const handleOpenMODetail = (moId: string) => {
    setSelectedMOId(moId);
    setActiveView('mo-detail');
    router.push('/');
  };

  const handleOpenPODetail = (poId: string) => {
    if (!poId) return;
    setSelectedOrderId(poId);
    setActiveView('order-detail');
    router.push('/');
  };

  if (authLoading || !currentUser) {
    return (
      <div className="min-h-screen bg-slate-100 flex flex-col items-center justify-center p-4">
        <Loader2 className="w-8 h-8 text-blue-600 animate-spin mb-3" />
        <p className="text-xs font-semibold text-slate-600">
          {authLoading ? 'Đang kiểm tra phiên đăng nhập...' : 'Đang chuyển hướng...'}
        </p>
      </div>
    );
  }

  return (
    <div className="flex h-screen bg-slate-100 overflow-hidden font-sans">
      <Sidebar onOpenFirebaseConfig={() => setIsFirebaseConfigOpen(true)} />

      <div className="flex-1 flex flex-col min-w-0 overflow-hidden">
        <Header
          onOpenCreateOrder={() => setIsCreateOrderOpen(true)}
          onOpenCreateMO={() => setIsCreateMOOpen(true)}
          onOpenCreateIO={() => setIsCreateIOOpen(true)}
          onOpenFirebaseConfig={() => setIsFirebaseConfigOpen(true)}
        />

        <main className="flex-1 overflow-y-auto bg-slate-100/70 pb-12">
          <div className="p-6 space-y-6 max-w-[1440px] mx-auto">
            {/* Header & KPI Cards */}
            <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-4">
              <div>
                <h1 className="text-xl font-black text-slate-900 tracking-tight flex items-center gap-2">
                  <BarChart3 className="w-5 h-5 text-blue-600" />
                  <span>Dashboard Tiến Độ Tổng Hợp &amp; Biểu Đồ Gantt LSX</span>
                </h1>
                <p className="text-xs text-slate-500 mt-0.5">
                  Theo dõi toàn bộ Lệnh sản xuất chưa hoàn thành hoặc hoàn thành trong 30 ngày gần nhất • Cảnh báo theo tiến độ tổng hợp
                </p>
              </div>

              <div className="flex flex-wrap items-center gap-2 text-xs">
                <span className="px-3 py-1.5 rounded-xl bg-white border border-slate-200 font-bold text-slate-700 shadow-2xs">
                  Đang theo dõi: {kpiStats.total} LSX (TB: {kpiStats.avg}%)
                </span>
                <span className="px-3 py-1.5 rounded-xl bg-rose-50 border border-rose-200 font-bold text-rose-700 inline-flex items-center gap-1">
                  <AlertTriangle className="w-3.5 h-3.5" />
                  Đỏ (&lt;50%): {kpiStats.red}
                </span>
                <span className="px-3 py-1.5 rounded-xl bg-amber-50 border border-amber-200 font-bold text-amber-800 inline-flex items-center gap-1">
                  <Clock className="w-3.5 h-3.5" />
                  Vàng (50-80%): {kpiStats.yellow}
                </span>
                <span className="px-3 py-1.5 rounded-xl bg-emerald-50 border border-emerald-200 font-bold text-emerald-700 inline-flex items-center gap-1">
                  <CheckCircle2 className="w-3.5 h-3.5" />
                  Xanh (&gt;80%): {kpiStats.green}
                </span>
              </div>
            </div>

            {/* Filter & Sort Bar */}
            <div className="bg-white rounded-2xl border border-slate-200 p-4 shadow-xs flex flex-wrap items-center justify-between gap-3">
              <div className="flex flex-wrap items-center gap-2.5">
                <div className="flex items-center gap-1.5">
                  <span className="text-xs font-semibold text-slate-500">Nhà máy:</span>
                  {['ALL', 'THCK', 'TBCD', 'NMK'].map((f) => (
                    <button
                      key={f}
                      type="button"
                      onClick={() => setFilterFactory(f)}
                      className={cn(
                        'px-3 py-1.5 rounded-lg text-xs font-semibold transition',
                        filterFactory === f
                          ? 'bg-blue-600 text-white shadow-xs'
                          : 'bg-slate-100 text-slate-600 hover:bg-slate-200'
                      )}
                    >
                      {f === 'ALL' ? 'Tất cả' : f}
                    </button>
                  ))}
                </div>

                <select
                  value={filterStatus}
                  onChange={(e) => setFilterStatus(e.target.value)}
                  className="py-1.5 px-3 bg-slate-50 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-blue-500/20 outline-none"
                >
                  <option value="ALL">Tất cả trạng thái</option>
                  <option value="DANG_CHUAN_BI">Đang chuẩn bị</option>
                  <option value="DU_DIEU_KIEN_SAN_XUAT">Đủ điều kiện sản xuất</option>
                  <option value="DANG_SAN_XUAT">Đang sản xuất</option>
                  <option value="HOAN_THANH">Hoàn thành</option>
                  <option value="TRE_HAN">Đang trễ hạn</option>
                </select>

                <select
                  value={filterMonth}
                  onChange={(e) => setFilterMonth(e.target.value)}
                  className="py-1.5 px-3 bg-slate-50 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-blue-500/20 outline-none"
                >
                  <option value="ALL">Tất cả tháng (YYYYMM)</option>
                  {monthOptions.map((m) => (
                    <option key={m} value={m}>
                      Tháng {m.slice(4, 6)}/{m.slice(0, 4)} ({m})
                    </option>
                  ))}
                </select>
              </div>

              <div className="flex flex-wrap items-center gap-2.5">
                <div className="relative">
                  <Search className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 top-1/2 -translate-y-1/2" />
                  <input
                    type="text"
                    placeholder="Tìm mã LSX, PO, chi tiết..."
                    value={search}
                    onChange={(e) => setSearch(e.target.value)}
                    className="pl-8 pr-3 py-1.5 bg-slate-50 border border-slate-200 rounded-lg text-xs w-52 focus:ring-2 focus:ring-blue-500/20 outline-none"
                  />
                </div>

                <button
                  type="button"
                  onClick={() => setSortOrder((prev) => (prev === 'asc' ? 'desc' : 'asc'))}
                  className="px-3 py-1.5 rounded-lg border border-slate-200 bg-slate-50 hover:bg-slate-100 text-xs font-bold text-slate-700 inline-flex items-center gap-1.5 transition"
                >
                  <ArrowUpDown className="w-3.5 h-3.5 text-blue-600" />
                  <span>
                    Tiến độ tổng hợp: {sortOrder === 'asc' ? 'Thấp ➔ Cao' : 'Cao ➔ Thấp'}
                  </span>
                </button>
              </div>
            </div>

            {/* Bảng tất cả LSX đang chạy */}
            <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
              <div className="px-5 py-3.5 border-b border-slate-200 bg-slate-50/70 flex items-center justify-between">
                <h2 className="text-sm font-bold text-slate-900">
                  Bảng Tổng Hợp Tiến Độ Chi Tiết Các Lệnh Sản Xuất ({filteredAndSorted.length})
                </h2>
                <span className="text-[11px] text-slate-500">
                  Màu cảnh báo: <b className="text-rose-600">Đỏ (&lt;50%)</b> •{' '}
                  <b className="text-amber-600">Vàng (50–80%)</b> •{' '}
                  <b className="text-emerald-600">Xanh (&gt;80%)</b>
                </span>
              </div>

              <div className="overflow-x-auto">
                <table className="w-full text-left text-xs border-collapse">
                  <thead>
                    <tr className="bg-slate-100/90 text-slate-600 font-bold border-b border-slate-200 text-[11px] uppercase tracking-wider">
                      <th className="py-3 px-3">Mã LSX</th>
                      <th className="py-3 px-3">PO Gốc</th>
                      <th className="py-3 px-2.5 text-center">Nhà Máy</th>
                      <th className="py-3 px-2.5 text-center">Hồ Sơ SX (%)</th>
                      <th className="py-3 px-2.5 text-center">Phản Hồi VT (%)</th>
                      <th className="py-3 px-2.5 text-center">Vật Tư Về (%)</th>
                      <th className="py-3 px-2.5 text-center">Triển Khai SX (%)</th>
                      <th className="py-3 px-2.5 text-center">Sản Xuất (%)</th>
                      <th className="py-3 px-3 text-center">
                        <button
                          type="button"
                          onClick={() => setSortOrder((prev) => (prev === 'asc' ? 'desc' : 'asc'))}
                          className="inline-flex items-center gap-1 font-bold hover:text-slate-900"
                        >
                          <span>Tổng Hợp (%)</span>
                          {sortOrder === 'asc' ? (
                            <ArrowUp className="w-3 h-3 text-blue-600" />
                          ) : (
                            <ArrowDown className="w-3 h-3 text-blue-600" />
                          )}
                        </button>
                      </th>
                      <th className="py-3 px-3">Trạng Thái</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100 text-slate-700">
                    {filteredAndSorted.map((mo) => {
                      const snap = getMOProgressSnapshot(mo);
                      const warn = getProgressWarningMeta(snap.overallProgress);
                      const phaseMeta = MO_DETAIL_PHASE_META[snap.phaseStatus];
                      const moType: MOType = mo.moType || mo.type || 'L';
                      const typeMeta = MO_TYPE_LABELS[moType];

                      return (
                        <tr key={mo.id} className="hover:bg-blue-50/30 transition">
                          <td className="py-3 px-3 whitespace-nowrap">
                            <button
                              type="button"
                              onClick={() => handleOpenMODetail(mo.id)}
                              className="font-mono font-black text-amber-900 hover:text-blue-700 hover:underline inline-flex items-center gap-1"
                              title="Mở trang chi tiết LSX"
                            >
                              <span>{mo.moCode}</span>
                              <ExternalLink className="w-3 h-3 text-amber-500" />
                            </button>
                            <div className="flex items-center gap-1.5 mt-0.5">
                              <span className={cn('text-[10px] font-bold px-1.5 py-0.2 rounded border', typeMeta.badgeClass)}>
                                {moType}
                              </span>
                              <span className="text-[10px] text-slate-400">
                                Hạn: {formatDateVN(mo.targetEndDate)}
                              </span>
                            </div>
                          </td>

                          <td className="py-3 px-3 whitespace-nowrap">
                            <button
                              type="button"
                              onClick={() => handleOpenPODetail(mo.poId || mo.orderId)}
                              className="font-bold text-blue-600 hover:text-blue-800 hover:underline inline-flex items-center gap-1"
                            >
                              <span>{mo.orderCode}</span>
                              <ExternalLink className="w-3 h-3 text-blue-400" />
                            </button>
                            <div className="text-[10px] text-slate-400 truncate max-w-[160px]">
                              {mo.productPartName}
                            </div>
                          </td>

                          <td className="py-3 px-2.5 text-center whitespace-nowrap">
                            <span
                              className={cn(
                                'font-bold text-[11px] px-2 py-0.5 rounded border',
                                mo.factory === 'THCK'
                                  ? 'bg-amber-50 text-amber-900 border-amber-300'
                                  : mo.factory === 'TBCD'
                                  ? 'bg-cyan-50 text-cyan-900 border-cyan-300'
                                  : 'bg-purple-50 text-purple-900 border-purple-300'
                              )}
                            >
                              {mo.factory}
                            </span>
                          </td>

                          <td className="py-3 px-2.5 text-center font-semibold">
                            {snap.preparationProgress.technicalDocsProgress}%
                          </td>
                          <td className="py-3 px-2.5 text-center font-semibold">
                            {snap.preparationProgress.materialFeedbackProgress}%
                          </td>
                          <td className="py-3 px-2.5 text-center font-semibold">
                            {snap.executionProgress.materialArrivalProgress}%
                          </td>
                          <td className="py-3 px-2.5 text-center font-semibold">
                            {snap.executionProgress.productionStartProgress}%
                          </td>
                          <td className="py-3 px-2.5 text-center font-semibold">
                            {snap.executionProgress.productionProgress}%
                          </td>

                          <td className="py-3 px-3 text-center whitespace-nowrap">
                            <div className="inline-flex flex-col items-center gap-1">
                              <span
                                className={cn(
                                  'px-2.5 py-0.5 rounded-full text-xs font-black border',
                                  warn.badgeClass
                                )}
                              >
                                {snap.overallProgress}%
                              </span>
                              <div className="w-16 bg-slate-100 rounded-full h-1.5 overflow-hidden">
                                <div
                                  className={cn('h-1.5 rounded-full', warn.barClass)}
                                  style={{ width: `${snap.overallProgress}%` }}
                                />
                              </div>
                            </div>
                          </td>

                          <td className="py-3 px-3 whitespace-nowrap">
                            <span
                              className={cn(
                                'inline-block text-[10px] font-bold px-2 py-0.5 rounded-full border',
                                phaseMeta.badgeClass
                              )}
                            >
                              {phaseMeta.label}
                            </span>
                            {mo.status === 'TRE_HAN' && (
                              <div className="text-[10px] font-bold text-rose-600 mt-0.5">
                                Đang trễ hạn
                              </div>
                            )}
                          </td>
                        </tr>
                      );
                    })}

                    {filteredAndSorted.length === 0 && (
                      <tr>
                        <td colSpan={10} className="py-8 text-center text-slate-400 text-xs">
                          Không có Lệnh sản xuất nào phù hợp điều kiện lọc.
                        </td>
                      </tr>
                    )}
                  </tbody>
                </table>
              </div>
            </div>

            {/* Biểu đồ Gantt */}
            <MOGanttChart mos={filteredAndSorted} onSelectMO={handleOpenMODetail} />
          </div>
        </main>
      </div>

      <CreateOrderModal
        isOpen={isCreateOrderOpen}
        onClose={() => setIsCreateOrderOpen(false)}
      />
      <CreateManufacturingOrderModal
        isOpen={isCreateMOOpen}
        onClose={() => setIsCreateMOOpen(false)}
        defaultOrderId={selectedOrderId || undefined}
      />
      <CreateInternalOrderModal
        isOpen={isCreateIOOpen}
        onClose={() => setIsCreateIOOpen(false)}
        defaultOrderId={selectedOrderId || undefined}
      />
      <FirebaseConfigModal
        isOpen={isFirebaseConfigOpen}
        onClose={() => setIsFirebaseConfigOpen(false)}
      />
    </div>
  );
}
