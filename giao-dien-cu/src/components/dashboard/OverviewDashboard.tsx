'use client';

import React, { useMemo } from 'react';
import { useApp } from '@/context/AppContext';
import { FACTORY_NAMES, Factory, ORDER_STATUS_LABELS } from '@/types';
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
import { CommitmentLateBadge, DelayBadge } from '@/components/common/DelayBadge';
import {
  TrendingUp,
  AlertTriangle,
  Clock,
  ArrowLeftRight,
  Boxes,
  CheckCircle2,
  Factory as FactoryIcon,
  ChevronRight,
  ArrowUpRight,
  Layers,
  Sparkles,
  ShieldAlert,
  Flame,
} from 'lucide-react';

const FACTORY_CARDS: Array<{
  factory: Factory;
  shortName: string;
  description: string;
  boxClass: string;
  tagClass: string;
  nameClass: string;
  valueClass: string;
  dividerClass: string;
}> = [
  {
    factory: 'THCK',
    shortName: 'Tổ hợp Cơ khí',
    description: 'Gia công kết cấu thép, cắt laser CNC, chấn dập, mạ kẽm & hàn robot.',
    boxClass: 'bg-amber-50/50 border-amber-200/80',
    tagClass: 'text-amber-900 bg-amber-200/80',
    nameClass: 'text-amber-800',
    valueClass: 'text-amber-900',
    dividerClass: 'border-amber-200/60',
  },
  {
    factory: 'TBCD',
    shortName: 'TB Chuyên dụng',
    description: 'Sơ mi rơ moóc, xe bồn xitec xăng dầu hóa chất, xe môi trường & bồn áp lực.',
    boxClass: 'bg-cyan-50/50 border-cyan-200/80',
    tagClass: 'text-cyan-900 bg-cyan-200/80',
    nameClass: 'text-cyan-800',
    valueClass: 'text-cyan-900',
    dividerClass: 'border-cyan-200/60',
  },
  {
    factory: 'NMK',
    shortName: 'Nhà máy Khuôn',
    description: 'Khuôn dập kim loại, đồ gá hàn/kiểm tra, gia công phay CNC chính xác 5 trục.',
    boxClass: 'bg-purple-50/50 border-purple-200/80',
    tagClass: 'text-purple-900 bg-purple-200/80',
    nameClass: 'text-purple-800',
    valueClass: 'text-purple-900',
    dividerClass: 'border-purple-200/60',
  },
];

interface OverviewDashboardProps {
  onOpenCreateOrder: () => void;
  onOpenCreateIO: () => void;
}

export const OverviewDashboard: React.FC<OverviewDashboardProps> = ({ onOpenCreateOrder, onOpenCreateIO }) => {
  const {
    orders,
    manufacturingOrders,
    internalOrders,
    purchaseRequests,
    issues,
    materials,
    setSelectedOrderId,
    setActiveView,
  } = useApp();

  const today = getTodayISO();

  // Trạng thái trễ hạn tính tự động (không dựa vào trạng thái chọn tay)
  const delay = useMemo(() => {
    const poRows = orders
      .map((o) => ({ item: o, status: getPODelayStatus(o, manufacturingOrders, today) }))
      .sort((a, b) => compareByDelay(a.status, b.status));
    const moStatuses = manufacturingOrders.map((m) => getMODelayStatus(m, today));
    const ioRows = internalOrders
      .map((io) => ({ item: io, status: getIODelayStatus(io, today) }))
      .sort((a, b) => compareByDelay(a.status, b.status));

    return {
      poRows,
      ioRows,
      latePOs: poRows.filter((r) => r.status.level === 'TRE'),
      riskPOCount: poRows.filter((r) => r.status.level === 'NGUY_CO').length,
      lateMOCount: moStatuses.filter((st) => st.level === 'TRE').length,
      lateIOCount: ioRows.filter((r) => r.status.level === 'TRE').length,
      onTime: calculateOnTimeRate(orders),
      factory: summarizeFactoryDelays(manufacturingOrders, internalOrders, today),
    };
  }, [orders, manufacturingOrders, internalOrders, today]);

  // Metrics
  const activeOrders = orders.filter((o) => o.status !== 'HOAN_THANH');
  const pendingPRs = purchaseRequests.filter((pr) => pr.status === 'CHO_DUYET');
  const openIssues = issues.filter((i) => i.status !== 'DA_KHAC_PHUC' && i.status !== 'DONG');
  const criticalIssues = issues.filter(
    (i) => i.severity === 'NGHIEM_TRONG_DUNG_CHUYEN' && i.status !== 'DONG'
  );
  const openInternalOrders = internalOrders.filter((io) => io.status !== 'NGHIEM_THU_DAT');
  const materialShortages = materials.filter((m) => m.status === 'CANH_BAO_THIEU');

  // Total value in progress
  const totalInProductionValue = activeOrders.reduce((sum, o) => sum + (o.totalValue || 0), 0);

  // Status breakdown
  const statusCounts = orders.reduce((acc, curr) => {
    acc[curr.status] = (acc[curr.status] || 0) + 1;
    return acc;
  }, {} as Record<string, number>);

  const mostLatePO = delay.latePOs[0];

  return (
    <div className="p-6 space-y-6 max-w-7xl mx-auto">
      {/* Top Banner / Welcome */}
      <div className="bg-gradient-to-r from-slate-900 via-blue-950 to-slate-900 rounded-2xl p-6 text-white shadow-xl flex flex-col md:flex-row md:items-center justify-between gap-4 border border-slate-800">
        <div className="space-y-1.5">
          <div className="inline-flex items-center gap-2 px-2.5 py-1 rounded-full bg-blue-500/20 text-blue-300 text-xs font-semibold border border-blue-400/30">
            <Sparkles className="w-3.5 h-3.5" />
            <span>Khối Cơ khí & TBCD • Hệ thống Điều hành Sản xuất Đa Nhà Máy</span>
          </div>
          <h1 className="text-2xl font-black tracking-tight text-white">
            Trung tâm Giám sát Tiến độ & Chuỗi Cung ứng
          </h1>
          <p className="text-slate-300 text-xs max-w-2xl leading-relaxed">
            Kiểm soát chuỗi phân cấp <span className="text-blue-300 font-semibold">Đơn hàng khách (PO)</span> →{' '}
            <span className="text-amber-300 font-semibold">Lệnh sản xuất (MO)</span> →{' '}
            <span className="text-indigo-300 font-semibold">Đơn hàng nội bộ (IO)</span> giữa 3 nhà máy THCK, TBCD và NMK.
          </p>
        </div>

        <div className="flex items-center gap-3 shrink-0">
          <button
            onClick={onOpenCreateOrder}
            className="px-4 py-2.5 bg-blue-600 hover:bg-blue-500 text-white rounded-xl text-xs font-bold shadow-lg shadow-blue-500/30 transition flex items-center gap-2"
          >
            <Layers className="w-4 h-4" />
            <span>Tiếp nhận PO mới</span>
          </button>
          <button
            onClick={onOpenCreateIO}
            className="px-4 py-2.5 bg-indigo-600 hover:bg-indigo-500 text-white rounded-xl text-xs font-bold shadow-lg shadow-indigo-500/30 transition flex items-center gap-2"
          >
            <ArrowLeftRight className="w-4 h-4" />
            <span>Khởi tạo Đơn nội bộ</span>
          </button>
        </div>
      </div>

      {/* 5 Primary KPI Cards */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-5 gap-4">
        {/* KPI 1 */}
        <div
          onClick={() => setActiveView('orders')}
          className="bg-white p-4 rounded-xl border border-slate-200 shadow-xs hover:border-blue-400 hover:shadow-md transition cursor-pointer group"
        >
          <div className="flex items-center justify-between text-slate-500 mb-2">
            <span className="text-xs font-semibold">Đơn hàng đang chạy</span>
            <div className="w-8 h-8 rounded-lg bg-blue-50 text-blue-600 flex items-center justify-center group-hover:scale-110 transition">
              <TrendingUp className="w-4 h-4" />
            </div>
          </div>
          <div className="flex items-baseline gap-2">
            <span className="text-2xl font-black text-slate-900">{activeOrders.length}</span>
            <span className="text-[11px] text-slate-500 font-medium">/ {orders.length} đơn</span>
          </div>
          <div className="mt-2 text-[11px] text-blue-600 font-medium truncate">
            Giá trị: {formatVND(totalInProductionValue)}
          </div>
        </div>

        {/* KPI 2 */}
        <div
          onClick={() => setActiveView('orders')}
          className="bg-white p-4 rounded-xl border border-slate-200 shadow-xs hover:border-rose-400 hover:shadow-md transition cursor-pointer group"
        >
          <div className="flex items-center justify-between text-slate-500 mb-2">
            <span className="text-xs font-semibold">Đơn hàng trễ hạn</span>
            <div className="w-8 h-8 rounded-lg bg-rose-50 text-rose-600 flex items-center justify-center group-hover:scale-110 transition">
              <Clock className="w-4 h-4" />
            </div>
          </div>
          <div className="flex items-baseline gap-2">
            <span className="text-2xl font-black text-rose-600">{delay.latePOs.length}</span>
            <span className="text-[11px] text-orange-600 font-medium">+{delay.riskPOCount} nguy cơ trễ</span>
          </div>
          <div className="mt-2 text-[11px] text-slate-500 truncate">
            {mostLatePO
              ? `${mostLatePO.item.orderCode} trễ ${mostLatePO.status.daysLate} ngày`
              : 'Không có PO quá hạn'}
          </div>
          <div className="text-[10px] text-slate-400 truncate">
            LSX trễ: <b className="text-rose-600">{delay.lateMOCount}</b> • IO trễ:{' '}
            <b className="text-rose-600">{delay.lateIOCount}</b>
          </div>
        </div>

        {/* KPI 3 */}
        <div
          onClick={() => setActiveView('materials')}
          className="bg-white p-4 rounded-xl border border-slate-200 shadow-xs hover:border-amber-400 hover:shadow-md transition cursor-pointer group"
        >
          <div className="flex items-center justify-between text-slate-500 mb-2">
            <span className="text-xs font-semibold">Đề nghị mua chờ duyệt</span>
            <div className="w-8 h-8 rounded-lg bg-amber-50 text-amber-600 flex items-center justify-center group-hover:scale-110 transition">
              <Boxes className="w-4 h-4" />
            </div>
          </div>
          <div className="flex items-baseline gap-2">
            <span className="text-2xl font-black text-amber-600">{pendingPRs.length}</span>
            <span className="text-[11px] text-slate-500 font-medium">bản PR</span>
          </div>
          <div className="mt-2 text-[11px] text-amber-700 font-medium truncate">
            {materialShortages.length > 0 ? `⚠️ ${materialShortages.length} mã vật tư thiếu` : 'Đủ vật tư thiết yếu'}
          </div>
        </div>

        {/* KPI 4 */}
        <div
          onClick={() => setActiveView('issues')}
          className="bg-white p-4 rounded-xl border border-slate-200 shadow-xs hover:border-red-400 hover:shadow-md transition cursor-pointer group"
        >
          <div className="flex items-center justify-between text-slate-500 mb-2">
            <span className="text-xs font-semibold">Bất cập chưa xử lý</span>
            <div className="w-8 h-8 rounded-lg bg-red-50 text-red-600 flex items-center justify-center group-hover:scale-110 transition">
              <AlertTriangle className="w-4 h-4" />
            </div>
          </div>
          <div className="flex items-baseline gap-2">
            <span className="text-2xl font-black text-slate-900">{openIssues.length}</span>
            {criticalIssues.length > 0 && (
              <span className="text-[10px] bg-red-500 text-white font-bold px-1.5 py-0.5 rounded-full">
                {criticalIssues.length} Dừng chuyền
              </span>
            )}
          </div>
          <div className="mt-2 text-[11px] text-slate-500 truncate">
            {criticalIssues.length > 0 ? criticalIssues[0].title : 'Không có sự cố nghiêm trọng'}
          </div>
        </div>

        {/* KPI 5 */}
        <div
          onClick={() => setActiveView('internal-orders')}
          className="bg-white p-4 rounded-xl border border-slate-200 shadow-xs hover:border-indigo-400 hover:shadow-md transition cursor-pointer group"
        >
          <div className="flex items-center justify-between text-slate-500 mb-2">
            <span className="text-xs font-semibold">Đơn nội bộ đang mở</span>
            <div className="w-8 h-8 rounded-lg bg-indigo-50 text-indigo-600 flex items-center justify-center group-hover:scale-110 transition">
              <ArrowLeftRight className="w-4 h-4" />
            </div>
          </div>
          <div className="flex items-baseline gap-2">
            <span className="text-2xl font-black text-indigo-700">{openInternalOrders.length}</span>
            <span className="text-[11px] text-slate-500 font-medium">chuỗi gia công</span>
          </div>
          <div className="mt-2 text-[11px] text-indigo-600 font-medium truncate">
            Giữa THCK ⇄ TBCD ⇄ NMK
          </div>
        </div>
      </div>

      {/* Middle Row: Workload by Factory & Order Status Distribution */}
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
        {/* Factory Workload Breakdown (2 Columns) */}
        <div className="lg:col-span-2 bg-white rounded-2xl border border-slate-200 p-5 shadow-xs">
          <div className="flex items-center justify-between pb-4 border-b border-slate-100">
            <div>
              <h2 className="text-sm font-bold text-slate-900 flex items-center gap-2">
                <FactoryIcon className="w-4 h-4 text-blue-600" />
                Tải Công Việc & Điều Phối 3 Nhà Máy
              </h2>
              <p className="text-xs text-slate-500">Giám sát năng lực sản xuất và luồng giao nhận nội bộ</p>
            </div>
            <button
              onClick={() => setActiveView('manufacturing')}
              className="text-xs text-blue-600 hover:text-blue-800 font-semibold flex items-center gap-1"
            >
              <span>Xem tất cả LSX</span>
              <ChevronRight className="w-3.5 h-3.5" />
            </button>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-3 gap-4 pt-4">
            {FACTORY_CARDS.map((card) => {
              const summary = delay.factory[card.factory];
              return (
                <div key={card.factory} className={cn('rounded-xl p-4 border space-y-3', card.boxClass)}>
                  <div className="flex items-center justify-between">
                    <span className={cn('text-xs font-black px-2 py-0.5 rounded', card.tagClass)}>{card.factory}</span>
                    <span className={cn('text-xs font-bold', card.nameClass)}>{card.shortName}</span>
                  </div>
                  <p className="text-[11px] text-slate-600 leading-tight">{card.description}</p>

                  <div className={cn('space-y-1.5 pt-2 border-t text-xs', card.dividerClass)}>
                    <div className="flex justify-between text-slate-700">
                      <span>LSX đang chạy:</span>
                      <span className={cn('font-bold', card.valueClass)}>{summary.runningMOs} LSX</span>
                    </div>
                    <div className="flex justify-between text-slate-700">
                      <span>IO đang xử lý (NM thực hiện):</span>
                      <span className={cn('font-bold', card.valueClass)}>{summary.activeIOs} đơn</span>
                    </div>
                    <div className="flex justify-between text-slate-700">
                      <span>Đang trễ hạn (LSX + IO):</span>
                      <span className={cn('font-bold', summary.lateCount > 0 ? 'text-rose-600' : 'text-slate-500')}>
                        {summary.lateCount}
                      </span>
                    </div>
                    <div className="flex justify-between text-slate-700">
                      <span>Nguy cơ trễ (LSX + IO):</span>
                      <span className={cn('font-bold', summary.riskCount > 0 ? 'text-orange-600' : 'text-slate-500')}>
                        {summary.riskCount}
                      </span>
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        </div>

        {/* Status Distribution (1 Column) */}
        <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs flex flex-col justify-between">
          <div>
            <h2 className="text-sm font-bold text-slate-900 mb-1">Phân Bố Trạng Thái Đơn Hàng</h2>
            <p className="text-xs text-slate-500 mb-4">Tổng cộng {orders.length} đơn hàng trong hệ thống</p>

            <div className="space-y-2.5">
              {Object.entries(ORDER_STATUS_LABELS).map(([k, meta]) => {
                const count = statusCounts[k] || 0;
                const percent = Math.round((count / (orders.length || 1)) * 100);

                return (
                  <div key={k} className="text-xs">
                    <div className="flex justify-between items-center mb-1">
                      <span className="text-slate-700 font-medium flex items-center gap-1.5">
                        <span
                          className={cn(
                            'w-2 h-2 rounded-full',
                            k === 'HOAN_THANH'
                              ? 'bg-emerald-500'
                              : k === 'TAM_DUNG_TRE_HAN'
                              ? 'bg-slate-500'
                              : k === 'DANG_SAN_XUAT'
                              ? 'bg-amber-500'
                              : 'bg-blue-500'
                          )}
                        />
                        {meta.label}
                      </span>
                      <span className="font-bold text-slate-800">
                        {count} ({percent}%)
                      </span>
                    </div>
                    <div className="w-full bg-slate-100 rounded-full h-1.5 overflow-hidden">
                      <div
                        className={cn(
                          'h-1.5 rounded-full',
                          k === 'HOAN_THANH'
                            ? 'bg-emerald-500'
                            : k === 'TAM_DUNG_TRE_HAN'
                            ? 'bg-slate-500'
                            : k === 'DANG_SAN_XUAT'
                            ? 'bg-amber-500'
                            : 'bg-blue-500'
                        )}
                        style={{ width: `${percent}%` }}
                      />
                    </div>
                  </div>
                );
              })}
            </div>
          </div>

          <div className="mt-4 pt-3 border-t border-slate-100 flex items-center justify-between text-xs">
            <span className="text-slate-500">
              Tỷ lệ hoàn thành đúng hạn:
              <span className="block text-[10px] text-slate-400">
                {delay.onTime.measuredCount > 0
                  ? `${delay.onTime.onTimeCount}/${delay.onTime.measuredCount} PO hoàn thành giao đúng hạn`
                  : 'Chưa có PO hoàn thành có ngày giao thực tế'}
                {delay.onTime.missingDateCount > 0 &&
                  ` • ${delay.onTime.missingDateCount} PO chưa có ngày giao thực tế`}
              </span>
            </span>
            <span
              className={cn(
                'font-extrabold text-sm',
                delay.onTime.rate === null
                  ? 'text-slate-400'
                  : delay.onTime.rate >= 90
                  ? 'text-emerald-600'
                  : delay.onTime.rate >= 70
                  ? 'text-amber-600'
                  : 'text-rose-600'
              )}
            >
              {delay.onTime.rate === null ? '—' : `${delay.onTime.rate}%`}
            </span>
          </div>
        </div>
      </div>

      {/* Bottom Row: Watchlist & Urgent Attention */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        {/* Watchlist 1: Orders Requiring Attention */}
        <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs">
          <div className="flex items-center justify-between pb-3 border-b border-slate-100">
            <div>
              <h3 className="text-sm font-bold text-slate-900 flex items-center gap-2">
                <AlertTriangle className="w-4 h-4 text-amber-500" />
                Đơn hàng Khách Cần Chú Ý Đặc Biệt
              </h3>
              <p className="text-xs text-slate-500">Xếp theo mức trễ: đơn trễ nhiều ngày nhất lên đầu</p>
            </div>
            <button
              onClick={() => setActiveView('orders')}
              className="text-xs text-blue-600 hover:text-blue-800 font-semibold"
            >
              Xem tất cả
            </button>
          </div>

          <div className="divide-y divide-slate-100 mt-2">
            {delay.poRows.slice(0, 4).map(({ item: ord, status: poDelay }) => {
              const statusMeta = ORDER_STATUS_LABELS[ord.status];
              const progress = getPOProgress(ord, manufacturingOrders);

              return (
                <div
                  key={ord.id}
                  onClick={() => {
                    setSelectedOrderId(ord.id);
                    setActiveView('order-detail');
                  }}
                  className="py-3 flex items-center justify-between hover:bg-slate-50 px-2 rounded-lg transition cursor-pointer"
                >
                  <div className="space-y-1">
                    <div className="flex items-center gap-2">
                      <span className="font-bold text-xs text-blue-700">{ord.orderCode}</span>
                      <span className="text-slate-400">•</span>
                      <span className="font-semibold text-xs text-slate-800">{ord.customerName}</span>
                      <DelayBadge status={poDelay} />
                      {ord.priority === 'KHAN_CAP' && (
                        <span className="text-[10px] bg-rose-50 text-rose-700 font-bold px-1.5 py-0.5 rounded border border-rose-200">
                          Khẩn cấp
                        </span>
                      )}
                    </div>
                    <p className="text-xs text-slate-600 line-clamp-1">{ord.projectName}</p>
                    <div className="flex items-center gap-3 text-[11px] text-slate-400">
                      <span>NM chính: <b className="text-slate-700">{ord.primaryFactory}</b></span>
                      <span>Hạn giao: <b className="text-slate-700">{formatDateVN(ord.deliveryDeadline)}</b></span>
                      <span>Giá trị: <b className="text-slate-700">{formatVND(ord.totalValue)}</b></span>
                    </div>
                  </div>

                  <div className="text-right shrink-0 ml-4">
                    <div className="text-xs font-bold text-slate-800">{progress}%</div>
                    <div className="w-16 bg-slate-100 rounded-full h-1.5 mt-1 overflow-hidden">
                      <div
                        className={cn(
                          'h-1.5 rounded-full',
                          progress >= 80 ? 'bg-emerald-500' : progress < 50 ? 'bg-amber-500' : 'bg-blue-500'
                        )}
                        style={{ width: `${progress}%` }}
                      />
                    </div>
                    <span className={cn('text-[10px] font-semibold mt-1 inline-block px-1.5 py-0.5 rounded border', statusMeta.badgeClass)}>
                      {statusMeta.label}
                    </span>
                  </div>
                </div>
              );
            })}
          </div>
        </div>

        {/* Watchlist 2: Open Inter-factory Orders (Chuỗi liên kết nội bộ) */}
        <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs">
          <div className="flex items-center justify-between pb-3 border-b border-slate-100">
            <div>
              <h3 className="text-sm font-bold text-slate-900 flex items-center gap-2">
                <ArrowLeftRight className="w-4 h-4 text-indigo-600" />
                Chuỗi Đơn Nội Bộ Đang Giao Nhận Giữa Các NM
              </h3>
              <p className="text-xs text-slate-500">Phản ánh tiến độ gia công hỗ trợ trực tiếp lên Đơn hàng khách</p>
            </div>
            <button
              onClick={() => setActiveView('internal-orders')}
              className="text-xs text-indigo-600 hover:text-indigo-800 font-semibold"
            >
              Xem tất cả ({internalOrders.length})
            </button>
          </div>

          <div className="divide-y divide-slate-100 mt-2">
            {delay.ioRows.slice(0, 4).map(({ item: io, status: ioDelay }) => {
              const commitLateDays = getIOCommitmentLateDays(io);

              return (
                <div
                  key={io.id}
                  onClick={() => {
                    setSelectedOrderId(io.customerOrderId);
                    setActiveView('order-detail');
                  }}
                  className="py-3 flex items-center justify-between hover:bg-slate-50 px-2 rounded-lg transition cursor-pointer"
                >
                  <div className="space-y-1">
                    <div className="flex items-center gap-2">
                      <span className="font-bold text-xs text-indigo-700">{io.ioCode}</span>
                      <div className="flex items-center gap-1 text-[11px] font-bold">
                        <span className="px-1.5 py-0.5 rounded bg-slate-100 text-slate-700">{io.sourceFactory}</span>
                        <span className="text-slate-400">➔</span>
                        <span className="px-1.5 py-0.5 rounded bg-indigo-100 text-indigo-800">{io.targetFactory}</span>
                      </div>
                      <DelayBadge status={ioDelay} />
                      <CommitmentLateBadge days={commitLateDays} />
                    </div>
                    <p className="text-xs text-slate-700 font-medium line-clamp-1">{io.itemDescription}</p>
                    <div className="text-[11px] text-slate-500">
                      Gắn với đơn cha: <b className="text-blue-600">{io.customerOrderCode}</b> • Hạn giao:{' '}
                      <b className="text-slate-700">{formatDateVN(io.requiredDate)}</b>
                    </div>
                  </div>

                  <div className="text-right shrink-0 ml-4">
                    <div className="text-xs font-bold text-slate-800">{io.progressPercent}%</div>
                    <span
                      className={cn(
                        'text-[10px] font-semibold mt-1 inline-block px-1.5 py-0.5 rounded border',
                        io.status === 'NGHIEM_THU_DAT'
                          ? 'bg-emerald-100 text-emerald-800 border-emerald-200'
                          : 'bg-indigo-100 text-indigo-800 border-indigo-200'
                      )}
                    >
                      {io.status === 'NGHIEM_THU_DAT'
                        ? 'Nghiệm thu đạt'
                        : io.status === 'CHO_TIEP_NHAN'
                        ? 'Chờ tiếp nhận'
                        : io.status === 'DA_GIAO_SANG_NM'
                        ? 'Đã giao NM'
                        : 'Đang gia công'}
                    </span>
                  </div>
                </div>
              );
            })}
          </div>
        </div>
      </div>
    </div>
  );
};
