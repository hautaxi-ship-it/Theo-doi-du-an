'use client';

import React, { useState } from 'react';
import { useApp } from '@/context/AppContext';
import { useAuth } from '@/context/AuthContext';
import {
  MO_DETAIL_PHASE_META,
  MO_TYPE_LABELS,
  MOType,
  ManufacturingOrder,
  PRODUCT_LINE_LABELS,
  PRODUCT_LINE_OPTIONS,
  ProductLineCode,
} from '@/types';
import { formatDateVN, cn } from '@/lib/utils';
import { getMOProgressSnapshot, isStandardMOCode } from '@/lib/mo-utils';
import { getMODelayStatus, getTodayISO } from '@/lib/delay-utils';
import { DelayBadge } from '@/components/common/DelayBadge';
import { RequestMOAdjustmentModal } from './RequestMOAdjustmentModal';
import { MOAdjustmentsPanel } from './MOAdjustmentsPanel';
import { MigrateMOCodesModal } from './MigrateMOCodesModal';
import {
  Factory as FactoryIcon,
  Plus,
  Search,
  ExternalLink,
  AlertTriangle,
  ArrowLeftRight,
  FileEdit,
  RefreshCw,
  ClipboardCheck,
  Clock,
  SlidersHorizontal,
} from 'lucide-react';

interface ManufacturingOrdersListProps {
  onOpenCreateMO: () => void;
  onOpenCreateIO?: (poId: string, moId: string) => void;
  onOpenMODetail?: (moId: string) => void;
  onOpenPODetail?: (poId: string) => void;
}

export const ManufacturingOrdersList: React.FC<ManufacturingOrdersListProps> = ({
  onOpenCreateMO,
  onOpenCreateIO,
  onOpenMODetail,
  onOpenPODetail,
}) => {
  const {
    manufacturingOrders,
    orders,
    moAdjustments,
    moCodeMigrationRecord,
    manufacturingSubTab,
    setManufacturingSubTab,
    updateManufacturingOrder,
    setSelectedOrderId,
    setSelectedMOId,
    setActiveView,
  } = useApp();
  const { canManageUsers, userProfile } = useAuth();

  const [filterFactory, setFilterFactory] = useState<string>('ALL');
  const [filterType, setFilterType] = useState<string>('ALL');
  const [filterLine, setFilterLine] = useState<string>('ALL');
  const [filterMonth, setFilterMonth] = useState<string>('ALL');
  const [filterPO, setFilterPO] = useState<string>('ALL');
  const [filterStatus, setFilterStatus] = useState<string>('ALL');
  const [search, setSearch] = useState<string>('');
  const [adjustmentMO, setAdjustmentMO] = useState<ManufacturingOrder | null>(null);
  const [isMigrateOpen, setIsMigrateOpen] = useState<boolean>(false);

  const pendingAdjustmentsCount = moAdjustments.filter((r) => r.status === 'CHO_DUYET').length;
  const legacyMOsCount = manufacturingOrders.filter((mo) => !isStandardMOCode(mo.moCode)).length;
  const isManager = canManageUsers || !userProfile;

  const monthOptions = Array.from(
    new Set(
      manufacturingOrders
        .map((mo) => mo.yearMonth || (mo.startDate ? mo.startDate.slice(0, 7).replace('-', '') : ''))
        .filter(Boolean)
    )
  ).sort((a, b) => b.localeCompare(a));

  const today = getTodayISO();

  const filtered = manufacturingOrders.filter((mo) => {
    const moMonth = mo.yearMonth || (mo.startDate ? mo.startDate.slice(0, 7).replace('-', '') : '');
    const moPoId = mo.poId || mo.orderId;
    if (filterFactory !== 'ALL' && mo.factory !== filterFactory) return false;
    if (filterType !== 'ALL' && (mo.moType || mo.type || 'L') !== filterType) return false;
    if (filterLine !== 'ALL' && (mo.productLineCode || mo.productLine) !== filterLine) return false;
    if (filterMonth !== 'ALL' && moMonth !== filterMonth) return false;
    if (filterPO !== 'ALL' && moPoId !== filterPO) return false;
    if (filterStatus === 'DELAY_TRE' || filterStatus === 'DELAY_NGUY_CO') {
      const level = getMODelayStatus(mo, today).level;
      if (filterStatus === 'DELAY_TRE' && level !== 'TRE') return false;
      if (filterStatus === 'DELAY_NGUY_CO' && level !== 'NGUY_CO') return false;
    } else if (filterStatus !== 'ALL' && mo.status !== filterStatus) return false;
    if (search.trim()) {
      const q = search.toLowerCase();
      const match =
        mo.moCode.toLowerCase().includes(q) ||
        mo.productPartName.toLowerCase().includes(q) ||
        mo.orderCode.toLowerCase().includes(q) ||
        (mo.defectReason && mo.defectReason.toLowerCase().includes(q)) ||
        (mo.leadEngineer && mo.leadEngineer.toLowerCase().includes(q));
      if (!match) return false;
    }
    return true;
  });

  return (
    <div className="p-6 space-y-5 max-w-7xl mx-auto">
      {/* Header */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <h1 className="text-xl font-black text-slate-900 tracking-tight flex items-center gap-2">
            <FactoryIcon className="w-5 h-5 text-amber-600" />
            Quản Lý Lệnh Sản Xuất (LSX / Manufacturing Orders)
          </h1>
          <p className="text-xs text-slate-500 mt-0.5">
            Định dạng mã: <code className="font-mono bg-slate-200/70 px-1 rounded">[NHÀ_MÁY]-[DÒNG_SP]-[YYYYMM]-[STT]-[LOẠI]</code> • Tiến độ PO chỉ tính từ LSX loại <b>L (Hàng loạt)</b>
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2 shrink-0">
          {isManager && (legacyMOsCount > 0 || moCodeMigrationRecord?.executed) && (
            <button
              type="button"
              onClick={() => setIsMigrateOpen(true)}
              className={cn(
                'px-3.5 py-2 rounded-xl text-xs font-bold border transition flex items-center gap-1.5',
                moCodeMigrationRecord?.executed
                  ? 'bg-emerald-50 text-emerald-700 border-emerald-200 hover:bg-emerald-100'
                  : 'bg-indigo-50 text-indigo-700 border-indigo-200 hover:bg-indigo-100'
              )}
              title="Chuyển đổi toàn bộ mã LSX cũ sang định dạng chuẩn mới (chỉ chạy 1 lần)"
            >
              <RefreshCw className="w-3.5 h-3.5" />
              <span>
                {moCodeMigrationRecord?.executed
                  ? 'Đã chuẩn hóa mã LSX'
                  : `Chuyển đổi mã LSX cũ (${legacyMOsCount})`}
              </span>
            </button>
          )}

          <button
            onClick={onOpenCreateMO}
            className="px-4 py-2 bg-amber-600 hover:bg-amber-700 text-white rounded-xl text-xs font-bold shadow-sm shadow-amber-500/30 transition flex items-center gap-2 shrink-0"
          >
            <Plus className="w-4 h-4" />
            <span>Phát hành Lệnh sản xuất mới</span>
          </button>
        </div>
      </div>

      {/* Sub-tabs: Danh sách LSX vs Duyệt điều chỉnh LSX */}
      <div className="flex flex-wrap items-center gap-2 border-b border-slate-200 pb-2">
        <button
          type="button"
          onClick={() => setManufacturingSubTab('list')}
          className={cn(
            'px-4 py-2 rounded-xl text-xs font-bold transition flex items-center gap-2',
            manufacturingSubTab === 'list'
              ? 'bg-slate-900 text-white shadow-xs'
              : 'bg-white text-slate-600 border border-slate-200 hover:bg-slate-50'
          )}
        >
          <FactoryIcon className="w-3.5 h-3.5" />
          <span>Danh sách Lệnh sản xuất ({manufacturingOrders.length})</span>
        </button>

        <button
          type="button"
          onClick={() => setManufacturingSubTab('adjustments')}
          className={cn(
            'px-4 py-2 rounded-xl text-xs font-bold transition flex items-center gap-2',
            manufacturingSubTab === 'adjustments'
              ? 'bg-slate-900 text-white shadow-xs'
              : 'bg-white text-slate-600 border border-slate-200 hover:bg-slate-50'
          )}
        >
          <ClipboardCheck className="w-3.5 h-3.5" />
          <span>Điều chỉnh &amp; Phê duyệt LSX</span>
          {pendingAdjustmentsCount > 0 && (
            <span className="px-1.5 py-0.5 rounded-full text-[10px] font-bold bg-rose-500 text-white">
              {pendingAdjustmentsCount} chờ duyệt
            </span>
          )}
        </button>
      </div>

      {manufacturingSubTab === 'adjustments' ? (
        <MOAdjustmentsPanel />
      ) : (
        <>

      {/* Filter bar */}
      <div className="bg-white rounded-2xl border border-slate-200 p-4 shadow-xs space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex flex-wrap items-center gap-2">
            <span className="text-xs font-semibold text-slate-500">Nhà máy:</span>
            {['ALL', 'THCK', 'TBCD', 'NMK'].map((f) => (
              <button
                key={f}
                onClick={() => setFilterFactory(f)}
                className={`px-3 py-1.5 rounded-lg text-xs font-semibold transition ${
                  filterFactory === f
                    ? 'bg-amber-600 text-white shadow-xs'
                    : 'bg-slate-100 text-slate-600 hover:bg-slate-200'
                }`}
              >
                {f === 'ALL' ? 'Tất cả 3 NM' : f}
              </button>
            ))}
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <span className="text-xs font-semibold text-slate-500">Loại lệnh:</span>
            {(['ALL', 'L', 'M', 'F'] as const).map((t) => (
              <button
                key={t}
                onClick={() => setFilterType(t)}
                className={cn(
                  'px-2.5 py-1 rounded-lg text-xs font-bold border transition',
                  filterType === t
                    ? 'bg-slate-900 text-white border-slate-900'
                    : 'bg-slate-50 text-slate-600 border-slate-200 hover:bg-slate-100'
                )}
              >
                {t === 'ALL' ? 'Tất cả' : MO_TYPE_LABELS[t].label}
              </button>
            ))}
          </div>
        </div>

        <div className="flex flex-wrap items-center justify-between gap-2.5 pt-2 border-t border-slate-100">
          <div className="flex flex-wrap items-center gap-2.5">
            <select
              value={filterLine}
              onChange={(e) => setFilterLine(e.target.value)}
              className="py-1.5 px-3 bg-slate-50 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-amber-500/20 outline-none"
            >
              <option value="ALL">Tất cả dòng sản phẩm</option>
              {PRODUCT_LINE_OPTIONS.map((opt) => (
                <option key={opt.code} value={opt.code}>
                  {opt.code} — {opt.label}
                </option>
              ))}
            </select>

            <select
              value={filterMonth}
              onChange={(e) => setFilterMonth(e.target.value)}
              className="py-1.5 px-3 bg-slate-50 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-amber-500/20 outline-none"
            >
              <option value="ALL">Tất cả tháng (YYYYMM)</option>
              {monthOptions.map((m) => (
                <option key={m} value={m}>
                  Tháng {m.slice(4, 6)}/{m.slice(0, 4)} ({m})
                </option>
              ))}
            </select>

            <select
              value={filterPO}
              onChange={(e) => setFilterPO(e.target.value)}
              className="py-1.5 px-3 bg-slate-50 border border-slate-200 rounded-lg text-xs font-medium max-w-[220px] focus:ring-2 focus:ring-amber-500/20 outline-none"
            >
              <option value="ALL">Tất cả đơn PO khách</option>
              {orders.map((o) => (
                <option key={o.id} value={o.id}>
                  {o.orderCode} — {o.customerName}
                </option>
              ))}
            </select>

            <select
              value={filterStatus}
              onChange={(e) => setFilterStatus(e.target.value)}
              className="py-1.5 px-3 bg-slate-50 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-amber-500/20 outline-none"
            >
              <option value="ALL">Tất cả trạng thái</option>
              <option value="CHUA_BAT_DAU">Chưa bắt đầu</option>
              <option value="DANG_GIAO_CONG">Đang gia công</option>
              <option value="KIEM_TRA_KCS">Kiểm tra KCS</option>
              <option value="HOAN_THANH">Hoàn thành</option>
              <optgroup label="Tình trạng hạn (tự động)">
                <option value="DELAY_TRE">Đang trễ hạn</option>
                <option value="DELAY_NGUY_CO">Nguy cơ trễ</option>
              </optgroup>
            </select>
          </div>

          <div className="relative">
            <Search className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 top-1/2 -translate-y-1/2" />
            <input
              type="text"
              placeholder="Tìm mã LSX, PO, nguyên nhân..."
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              className="pl-8 pr-3 py-1.5 bg-slate-50 border border-slate-200 rounded-lg text-xs w-60 focus:ring-2 focus:ring-amber-500/20 outline-none"
            />
          </div>
        </div>
      </div>

      {/* Table */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
        <div className="overflow-x-auto">
          <table className="w-full text-left text-xs border-collapse">
            <thead>
              <tr className="bg-slate-100/80 text-slate-600 font-bold border-b border-slate-200 text-[11px] uppercase tracking-wider">
                <th className="py-3 px-4">Mã LSX &amp; Phân Loại</th>
                <th className="py-3 px-3">NM / Dòng SP</th>
                <th className="py-3 px-4">Chi Tiết / Kết Cấu Gia Công</th>
                <th className="py-3 px-4">Đơn Hàng Cha (PO)</th>
                <th className="py-3 px-3 text-center">SL</th>
                <th className="py-3 px-3">Hạn HT</th>
                <th className="py-3 px-3 text-center">Tiến Độ Tổng Hợp</th>
                <th className="py-3 px-3">Giai Đoạn &amp; Trạng Thái</th>
                <th className="py-3 px-4">Kỹ Sư &amp; Thao Tác</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100 text-slate-700">
              {filtered.map((mo) => {
                const moType: MOType = mo.moType || 'L';
                const typeMeta = MO_TYPE_LABELS[moType];
                const lineCode = mo.productLineCode as ProductLineCode | undefined;
                const lineLabel = lineCode && PRODUCT_LINE_LABELS[lineCode] ? PRODUCT_LINE_LABELS[lineCode] : '';
                const hasPendingAdj = moAdjustments.some((r) => r.moId === mo.id && r.status === 'CHO_DUYET');
                const snapshot = getMOProgressSnapshot(mo);
                const phaseMeta = MO_DETAIL_PHASE_META[snapshot.phaseStatus];
                const delay = getMODelayStatus(mo, today);

                return (
                  <tr key={mo.id} className="hover:bg-amber-50/40 transition">
                    <td className="py-3 px-4 whitespace-nowrap">
                      <button
                        type="button"
                        onClick={() => {
                          if (onOpenMODetail) {
                            onOpenMODetail(mo.id);
                          } else {
                            setSelectedMOId(mo.id);
                            setActiveView('mo-detail');
                          }
                        }}
                        className="font-mono font-black text-amber-900 hover:text-amber-700 hover:underline text-left flex items-center gap-1"
                        title="Mở trang chi tiết & cập nhật mốc tiến độ LSX"
                      >
                        <span>{mo.moCode}</span>
                        <ExternalLink className="w-3 h-3 text-amber-500" />
                      </button>
                      {mo.legacyMoCode && (
                        <div className="text-[10px] text-slate-400 font-mono">Cũ: {mo.legacyMoCode}</div>
                      )}
                      <div className="mt-1 flex flex-wrap items-center gap-1.5">
                        <span className={cn('text-[10px] font-bold px-1.5 py-0.5 rounded border', typeMeta.badgeClass)}>
                          {typeMeta.label}
                        </span>
                        {hasPendingAdj && (
                          <span className="inline-flex items-center gap-0.5 text-[10px] font-bold px-1.5 py-0.5 rounded bg-amber-100 text-amber-800 border border-amber-300">
                            <Clock className="w-2.5 h-2.5" />
                            <span>Chờ duyệt ĐC</span>
                          </span>
                        )}
                      </div>
                    </td>

                    <td className="py-3 px-3 whitespace-nowrap">
                      <span
                        className={cn(
                          'font-bold text-xs px-2 py-0.5 rounded border',
                          mo.factory === 'THCK'
                            ? 'bg-amber-50 text-amber-900 border-amber-300'
                            : mo.factory === 'TBCD'
                            ? 'bg-cyan-50 text-cyan-900 border-cyan-300'
                            : 'bg-purple-50 text-purple-900 border-purple-300'
                        )}
                      >
                        {mo.factory}
                      </span>
                      {lineCode && (
                        <div className="text-[10px] text-slate-500 mt-1 font-medium">
                          <b>{lineCode}</b> {lineLabel ? `• ${lineLabel}` : ''}
                        </div>
                      )}
                    </td>

                    <td className="py-3 px-4 font-semibold text-slate-900 max-w-xs">
                      <div>{mo.productPartName}</div>
                      {moType === 'F' && (
                        <div className="mt-1.5 p-2 bg-rose-50 border border-rose-200 rounded-lg text-[11px] text-rose-800 space-y-0.5 font-normal">
                          <div className="font-bold flex items-center gap-1">
                            <AlertTriangle className="w-3 h-3 text-rose-600 shrink-0" />
                            <span>NM chịu trách nhiệm: {mo.responsibleFactory || mo.factory}</span>
                          </div>
                          <div>Nguyên nhân: {mo.defectReason || 'Chưa ghi rõ'}</div>
                        </div>
                      )}
                      {mo.notes && <div className="text-[11px] text-slate-400 line-clamp-1 mt-0.5 font-normal">{mo.notes}</div>}
                    </td>

                    <td className="py-3 px-4 whitespace-nowrap">
                      <button
                        onClick={() => {
                          const poId = mo.poId || mo.orderId;
                          if (onOpenPODetail) {
                            onOpenPODetail(poId);
                          } else {
                            setSelectedOrderId(poId);
                            setActiveView('order-detail');
                          }
                        }}
                        className="font-bold text-blue-600 hover:text-blue-800 flex items-center gap-1 group"
                      >
                        <span>{mo.orderCode}</span>
                        <ExternalLink className="w-3 h-3 text-blue-400 group-hover:text-blue-600" />
                      </button>
                    </td>

                    <td className="py-3 px-3 text-center whitespace-nowrap font-bold text-slate-800">
                      {mo.quantity} {mo.unit}
                    </td>

                    <td className="py-3 px-3 whitespace-nowrap font-medium text-slate-700">
                      <span
                        className={cn(
                          delay.level === 'TRE' && 'text-rose-600 font-semibold',
                          delay.level === 'NGUY_CO' && 'text-orange-600 font-semibold'
                        )}
                      >
                        {formatDateVN(mo.targetEndDate)}
                      </span>
                      <div className="mt-1">
                        <DelayBadge status={delay} />
                      </div>
                    </td>

                    <td className="py-3 px-3 text-center whitespace-nowrap">
                      <div className="font-black text-sm text-slate-900">{snapshot.overallProgress}%</div>
                      <div className="w-20 mx-auto bg-slate-100 rounded-full h-1.5 mt-1 overflow-hidden">
                        <div
                          className={cn(
                            'h-1.5 rounded-full transition-all',
                            moType === 'L' ? 'bg-emerald-500' : moType === 'F' ? 'bg-rose-500' : 'bg-sky-500'
                          )}
                          style={{ width: `${snapshot.overallProgress}%` }}
                        />
                      </div>
                      <div className="text-[10px] text-slate-500 mt-1">
                        CB: <b>{snapshot.preparationPercent}%</b> • SX: <b>{snapshot.executionProgress.productionProgress}%</b>
                      </div>
                    </td>

                    <td className="py-3 px-3 whitespace-nowrap space-y-1.5">
                      <div>
                        <span className={cn('inline-block text-[10px] font-bold px-2 py-0.5 rounded-full border', phaseMeta.badgeClass)}>
                          {phaseMeta.label}
                        </span>
                      </div>
                      <select
                        value={mo.status}
                        onChange={(e) => void updateManufacturingOrder(mo.id, { status: e.target.value as any })}
                        className="py-1 px-2 border border-slate-200 rounded text-[11px] font-semibold focus:ring-1 focus:ring-amber-500 outline-none"
                      >
                        <option value="CHUA_BAT_DAU">Chưa bắt đầu</option>
                        <option value="DANG_GIAO_CONG">Đang gia công</option>
                        <option value="KIEM_TRA_KCS">Kiểm tra KCS</option>
                        <option value="HOAN_THANH">Hoàn thành</option>
                        {mo.status === 'TRE_HAN' && (
                          <option value="TRE_HAN" disabled>
                            Trễ hạn (trạng thái cũ)
                          </option>
                        )}
                      </select>
                    </td>

                    <td className="py-3 px-4 text-[11px] text-slate-600">
                      <div className="font-semibold text-slate-800">{mo.leadEngineer}</div>
                      <div className="text-slate-400">{mo.workstation}</div>
                      <div className="mt-1.5 flex flex-wrap items-center gap-1.5">
                        <button
                          type="button"
                          onClick={() => {
                            if (onOpenMODetail) {
                              onOpenMODetail(mo.id);
                            } else {
                              setSelectedMOId(mo.id);
                              setActiveView('mo-detail');
                            }
                          }}
                          className="inline-flex items-center gap-1 px-2 py-0.5 rounded bg-slate-900 hover:bg-slate-800 text-white font-bold text-[10px] transition"
                          title="Mở chi tiết tiến độ chuẩn bị & thực hiện LSX"
                        >
                          <SlidersHorizontal className="w-3 h-3" />
                          <span>Chi tiết tiến độ</span>
                        </button>
                        {onOpenCreateIO && (
                          <button
                            type="button"
                            onClick={() => onOpenCreateIO(mo.poId || mo.orderId, mo.id)}
                            className="inline-flex items-center gap-1 px-2 py-0.5 rounded bg-indigo-50 hover:bg-indigo-100 text-indigo-700 border border-indigo-200 font-bold text-[10px] transition"
                            title="Tạo Đơn nội bộ (IO) chuyển nhà máy khác gia công từ LSX này"
                          >
                            <ArrowLeftRight className="w-3 h-3" />
                            <span>+ Tạo IO</span>
                          </button>
                        )}
                        <button
                          type="button"
                          onClick={() => setAdjustmentMO(mo)}
                          className="inline-flex items-center gap-1 px-2 py-0.5 rounded bg-amber-50 hover:bg-amber-100 text-amber-800 border border-amber-200 font-bold text-[10px] transition"
                          title="Gửi yêu cầu điều chỉnh số lượng, hạn hoàn thành hoặc chi tiết LSX"
                        >
                          <FileEdit className="w-3 h-3" />
                          <span>Yêu cầu điều chỉnh</span>
                        </button>
                      </div>
                    </td>
                  </tr>
                );
              })}

              {filtered.length === 0 && (
                <tr>
                  <td colSpan={9} className="py-8 text-center text-slate-400 text-xs">
                    Không tìm thấy Lệnh sản xuất nào phù hợp.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        </div>
      </div>
        </>
      )}

      <RequestMOAdjustmentModal
        isOpen={Boolean(adjustmentMO)}
        onClose={() => setAdjustmentMO(null)}
        mo={adjustmentMO}
      />

      <MigrateMOCodesModal
        isOpen={isMigrateOpen}
        onClose={() => setIsMigrateOpen(false)}
      />
    </div>
  );
};
