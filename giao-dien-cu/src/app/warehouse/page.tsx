'use client';

import React, { Suspense, useState, useEffect, useMemo, useDeferredValue } from 'react';
import { useSearchParams } from 'next/navigation';
import { AppShell } from '@/components/layout/AppShell';
import { useApp } from '@/context/AppContext';
import {
  WAREHOUSE_SHEET_ID,
  WAREHOUSE_SHEET_NAME,
  exportWarehouseAlertsToExcel,
  filterWarehouseStockItems,
  getWarehouseThreshold,
} from '@/lib/warehouse-utils';
import { cn } from '@/lib/utils';
import {
  Warehouse,
  RefreshCw,
  Search,
  AlertTriangle,
  Download,
  Lock,
  SlidersHorizontal,
  Loader2,
  CheckCircle2,
  ExternalLink,
  Filter,
  RotateCcw,
  ChevronUp,
  ChevronDown,
  X,
} from 'lucide-react';

const PAGE_SIZE = 50;

function WarehousePageContent() {
  const searchParams = useSearchParams();
  const initialSearch = searchParams.get('search') || '';
  const initialAlertOnly = searchParams.get('filter') === 'alert';

  const {
    warehouseStock,
    warehouseLoading,
    warehouseError,
    warehouseLastSync,
    warehouseThresholds,
    warehouseAlertCount,
    refreshWarehouseStock,
    updateWarehouseThresholds,
  } = useApp();

  // Bộ lọc 6 cột hoạt động đồng thời (AND) trên dữ liệu đã tải về
  const [filterCode, setFilterCode] = useState(initialSearch);
  const [filterName, setFilterName] = useState('');
  const [filterGrade, setFilterGrade] = useState('ALL');
  const [thicknessMin, setThicknessMin] = useState('');
  const [thicknessMax, setThicknessMax] = useState('');
  const [filterWarehouse, setFilterWarehouse] = useState('ALL');
  const [onlyAlerts, setOnlyAlerts] = useState(initialAlertOnly);
  const [filtersExpanded, setFiltersExpanded] = useState(true);
  const [page, setPage] = useState(1);

  const deferredCode = useDeferredValue(filterCode);
  const deferredName = useDeferredValue(filterName);
  const deferredThicknessMin = useDeferredValue(thicknessMin);
  const deferredThicknessMax = useDeferredValue(thicknessMax);

  // Cấu hình ngưỡng tối thiểu mặc định & theo từng mã vật tư
  const [defaultMinInput, setDefaultMinInput] = useState<number>(
    warehouseThresholds.defaultMinQty
  );
  const [showThresholdConfig, setShowThresholdConfig] = useState(false);

  useEffect(() => {
    setDefaultMinInput(warehouseThresholds.defaultMinQty);
  }, [warehouseThresholds.defaultMinQty]);

  useEffect(() => {
    if (initialSearch) setFilterCode(initialSearch);
    if (initialAlertOnly) setOnlyAlerts(true);
  }, [initialSearch, initialAlertOnly]);

  const warehouseOptions = useMemo(
    () =>
      Array.from(new Set(warehouseStock.map((i) => i.warehouse).filter(Boolean))).sort((a, b) =>
        a.localeCompare(b)
      ),
    [warehouseStock]
  );

  const gradeOptions = useMemo(
    () =>
      Array.from(new Set(warehouseStock.map((i) => i.materialGrade).filter(Boolean))).sort(
        (a, b) => a.localeCompare(b)
      ),
    [warehouseStock]
  );

  const filteredItems = useMemo(
    () =>
      filterWarehouseStockItems(
        warehouseStock,
        {
          materialCode: deferredCode,
          materialName: deferredName,
          materialGrade: filterGrade,
          thicknessMin: deferredThicknessMin,
          thicknessMax: deferredThicknessMax,
          warehouse: filterWarehouse,
          onlyAlerts,
        },
        warehouseThresholds
      ),
    [
      warehouseStock,
      deferredCode,
      deferredName,
      filterGrade,
      deferredThicknessMin,
      deferredThicknessMax,
      filterWarehouse,
      onlyAlerts,
      warehouseThresholds,
    ]
  );

  const activeFilterCount = useMemo(
    () =>
      [
        filterCode.trim() !== '',
        filterName.trim() !== '',
        filterGrade !== 'ALL',
        thicknessMin.trim() !== '' || thicknessMax.trim() !== '',
        filterWarehouse !== 'ALL',
        onlyAlerts,
      ].filter(Boolean).length,
    [filterCode, filterName, filterGrade, thicknessMin, thicknessMax, filterWarehouse, onlyAlerts]
  );

  const handleResetFilters = () => {
    setFilterCode('');
    setFilterName('');
    setFilterGrade('ALL');
    setThicknessMin('');
    setThicknessMax('');
    setFilterWarehouse('ALL');
    setOnlyAlerts(false);
    setPage(1);
  };

  useEffect(() => {
    setPage(1);
  }, [
    deferredCode,
    deferredName,
    filterGrade,
    deferredThicknessMin,
    deferredThicknessMax,
    filterWarehouse,
    onlyAlerts,
  ]);

  const totalPages = Math.max(1, Math.ceil(filteredItems.length / PAGE_SIZE));
  const pagedItems = filteredItems.slice((page - 1) * PAGE_SIZE, page * PAGE_SIZE);

  const totalClosingQty = useMemo(
    () =>
      Math.round(filteredItems.reduce((sum, i) => sum + (i.closingQty || 0), 0) * 100) / 100,
    [filteredItems]
  );
  const totalClosingWeight = useMemo(
    () =>
      Math.round(filteredItems.reduce((sum, i) => sum + (i.closingWeight || 0), 0) * 100) / 100,
    [filteredItems]
  );

  const handleSaveDefaultThreshold = async () => {
    await updateWarehouseThresholds({
      defaultMinQty: Math.max(0, Number(defaultMinInput) || 0),
    });
    setShowThresholdConfig(false);
  };

  const handleSetRowThreshold = async (materialCode: string, nextVal: number) => {
    const key = materialCode.trim().toUpperCase();
    const nextMap = { ...warehouseThresholds.perMaterialMinQty };
    if (Number.isNaN(nextVal) || nextVal < 0) {
      delete nextMap[key];
    } else {
      nextMap[key] = nextVal;
    }
    await updateWarehouseThresholds({ perMaterialMinQty: nextMap });
  };

  return (
    <div className="p-6 space-y-5 max-w-[1440px] mx-auto">
      {/* Header */}
      <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-4">
        <div>
          <div className="flex flex-wrap items-center gap-2">
            <h1 className="text-xl font-black text-slate-900 tracking-tight flex items-center gap-2">
              <Warehouse className="w-5 h-5 text-blue-600" />
              <span>Quản Lý Kho &amp; Cảnh Báo Tồn Kho</span>
            </h1>
            <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-slate-200/80 text-slate-700 text-[10px] font-bold">
              <Lock className="w-3 h-3" />
              <span>Chỉ đọc Google Sheet ({WAREHOUSE_SHEET_NAME})</span>
            </span>
          </div>
          <p className="text-xs text-slate-500 mt-0.5">
            Sheet ID: <code className="font-mono bg-slate-200/70 px-1 rounded">{WAREHOUSE_SHEET_ID}</code> • Dòng 7+ (Cột B, C, D, G, P, Q, R)
            {warehouseLastSync && (
              <>
                {' '}
                • Cập nhật lúc: <b>{new Date(warehouseLastSync).toLocaleString('vi-VN')}</b>
              </>
            )}
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2 shrink-0">
          <a
            href={`https://docs.google.com/spreadsheets/d/${WAREHOUSE_SHEET_ID}/edit`}
            target="_blank"
            rel="noopener noreferrer"
            className="px-3 py-2 rounded-xl border border-slate-200 bg-white hover:bg-slate-50 text-xs font-semibold text-slate-700 inline-flex items-center gap-1.5 transition"
          >
            <span>Mở Sheet gốc</span>
            <ExternalLink className="w-3.5 h-3.5" />
          </a>

          <button
            type="button"
            onClick={() => setShowThresholdConfig((prev) => !prev)}
            className="px-3 py-2 rounded-xl border border-slate-200 bg-white hover:bg-slate-50 text-xs font-bold text-slate-700 inline-flex items-center gap-1.5 transition"
          >
            <SlidersHorizontal className="w-3.5 h-3.5 text-amber-600" />
            <span>Ngưỡng mặc định: {warehouseThresholds.defaultMinQty}</span>
          </button>

          <button
            type="button"
            disabled={warehouseAlertCount === 0}
            onClick={() => exportWarehouseAlertsToExcel(warehouseStock, warehouseThresholds)}
            className="px-3 py-2 rounded-xl border border-emerald-200 bg-emerald-50 hover:bg-emerald-100 text-emerald-800 text-xs font-bold inline-flex items-center gap-1.5 disabled:opacity-50 transition"
          >
            <Download className="w-3.5 h-3.5" />
            <span>Xuất Excel cảnh báo ({warehouseAlertCount})</span>
          </button>

          <button
            type="button"
            disabled={warehouseLoading}
            onClick={() => void refreshWarehouseStock()}
            className="thaco-btn-primary px-3.5 py-2 rounded-xl bg-blue-600 hover:bg-blue-700 text-white text-xs font-bold inline-flex items-center gap-1.5 disabled:opacity-60 transition shadow-xs"
          >
            <RefreshCw className={cn('w-3.5 h-3.5', warehouseLoading && 'animate-spin')} />
            <span>{warehouseLoading ? 'Đang tải...' : 'Làm mới dữ liệu'}</span>
          </button>
        </div>
      </div>

      {/* Default Threshold Editor */}
      {showThresholdConfig && (
        <div className="bg-white rounded-2xl border border-amber-200 p-4 shadow-xs flex flex-wrap items-center justify-between gap-3 text-xs">
          <div>
            <div className="font-bold text-slate-900">
              Cấu hình ngưỡng tồn kho tối thiểu mặc định
            </div>
            <div className="text-[11px] text-slate-500">
              Áp dụng cho mọi vật tư chưa thiết lập ngưỡng riêng trên bảng bên dưới.
            </div>
          </div>
          <div className="flex items-center gap-2">
            <input
              type="number"
              min={0}
              value={defaultMinInput}
              onChange={(e) => setDefaultMinInput(Number(e.target.value))}
              className="w-24 py-1.5 px-3 border border-slate-300 rounded-lg font-bold text-center"
            />
            <button
              type="button"
              onClick={() => void handleSaveDefaultThreshold()}
              className="px-3.5 py-1.5 rounded-lg bg-amber-600 hover:bg-amber-700 text-white font-bold"
            >
              Lưu cấu hình
            </button>
          </div>
        </div>
      )}

      {/* Error state if Google Sheet cannot be reached */}
      {warehouseError && (
        <div className="p-4 bg-rose-50 border border-rose-300 rounded-2xl text-xs text-rose-900 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
          <div className="flex items-start gap-2.5">
            <AlertTriangle className="w-5 h-5 text-rose-600 shrink-0 mt-0.5" />
            <div className="space-y-1">
              <div className="font-bold text-sm">Không thể đồng bộ dữ liệu từ Google Sheet</div>
              <div>{warehouseError}</div>
            </div>
          </div>
          <button
            type="button"
            onClick={() => void refreshWarehouseStock()}
            className="px-3.5 py-2 rounded-xl bg-rose-600 hover:bg-rose-700 text-white font-bold shrink-0"
          >
            Thử kết nối lại
          </button>
        </div>
      )}

      {/* Loading State */}
      {warehouseLoading && warehouseStock.length === 0 && (
        <div className="bg-white rounded-2xl border border-slate-200 p-10 flex flex-col items-center justify-center gap-3 text-xs text-slate-500">
          <Loader2 className="w-7 h-7 text-blue-600 animate-spin" />
          <span>Đang đọc dữ liệu tồn kho từ Google Sheet &ldquo;{WAREHOUSE_SHEET_NAME}&rdquo;...</span>
        </div>
      )}

      {/* KPI Cards */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        <div className="bg-white rounded-2xl p-4 border border-slate-200 shadow-xs">
          <div className="text-xs font-semibold text-slate-500">Tổng dòng vật tư (lọc)</div>
          <div className="text-2xl font-black text-slate-900 mt-1">{filteredItems.length}</div>
          <div className="text-[11px] text-slate-400 mt-0.5">
            Tổng từ Sheet: {warehouseStock.length} dòng
          </div>
        </div>

        <div className="bg-white rounded-2xl p-4 border border-slate-200 shadow-xs">
          <div className="text-xs font-semibold text-slate-500">Tổng SL tồn cuối (P)</div>
          <div className="text-2xl font-black text-blue-700 mt-1">
            {totalClosingQty.toLocaleString('vi-VN')}
          </div>
          <div className="text-[11px] text-slate-400 mt-0.5">Theo bộ lọc hiện tại</div>
        </div>

        <div className="bg-white rounded-2xl p-4 border border-slate-200 shadow-xs">
          <div className="text-xs font-semibold text-slate-500">Tổng KL tồn cuối (Q)</div>
          <div className="text-2xl font-black text-emerald-700 mt-1">
            {totalClosingWeight.toLocaleString('vi-VN')} kg
          </div>
          <div className="text-[11px] text-slate-400 mt-0.5">Theo bộ lọc hiện tại</div>
        </div>

        <button
          type="button"
          onClick={() => setOnlyAlerts((prev) => !prev)}
          className={cn(
            'text-left rounded-2xl p-4 border shadow-xs transition',
            onlyAlerts
              ? 'bg-rose-50 border-rose-400'
              : 'bg-white border-slate-200 hover:border-rose-300'
          )}
        >
          <div className="flex items-center justify-between">
            <span className="text-xs font-semibold text-slate-500">Vật tư cảnh báo dưới ngưỡng</span>
            <AlertTriangle className="w-4 h-4 text-rose-600" />
          </div>
          <div className="text-2xl font-black text-rose-600 mt-1">{warehouseAlertCount}</div>
          <div className="text-[11px] text-rose-700 font-semibold mt-0.5">
            {onlyAlerts ? 'Đang lọc danh sách cảnh báo' : 'Bấm để lọc vật tư dưới ngưỡng'}
          </div>
        </button>
      </div>

      {/* Collapsible Multi-Column Filters (AND) */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
        <div className="px-4 py-2.5 border-b border-slate-100 bg-slate-50/70 flex flex-wrap items-center justify-between gap-2">
          <div className="flex flex-wrap items-center gap-2 text-xs">
            <span className="inline-flex items-center gap-1.5 font-bold text-slate-800">
              <Filter className="w-3.5 h-3.5 text-blue-600" />
              <span>Bộ lọc nhiều cột</span>
            </span>
            {activeFilterCount > 0 ? (
              <span className="px-2 py-0.5 rounded-full bg-blue-100 text-blue-800 text-[10px] font-bold">
                Đang áp dụng {activeFilterCount} điều kiện (AND)
              </span>
            ) : (
              <span className="text-[11px] text-slate-400">Hiển thị toàn bộ dữ liệu đã tải</span>
            )}
            <span className="text-[11px] text-slate-500">
              • Kết quả: <b>{filteredItems.length}</b> / {warehouseStock.length} dòng
            </span>
          </div>

          <div className="flex items-center gap-2">
            <button
              type="button"
              disabled={activeFilterCount === 0}
              onClick={handleResetFilters}
              className="px-2.5 py-1 rounded-lg border border-slate-200 bg-white hover:bg-slate-100 text-slate-700 text-[11px] font-bold inline-flex items-center gap-1 disabled:opacity-40 disabled:cursor-not-allowed transition"
              title="Đặt lại tất cả bộ lọc về mặc định"
            >
              <RotateCcw className="w-3 h-3" />
              <span>Xóa bộ lọc</span>
            </button>

            <button
              type="button"
              onClick={() => setFiltersExpanded((prev) => !prev)}
              aria-expanded={filtersExpanded}
              className="px-2.5 py-1 rounded-lg border border-slate-200 bg-white hover:bg-slate-100 text-slate-700 text-[11px] font-bold inline-flex items-center gap-1 transition"
            >
              {filtersExpanded ? (
                <>
                  <ChevronUp className="w-3.5 h-3.5" />
                  <span>Thu gọn</span>
                </>
              ) : (
                <>
                  <ChevronDown className="w-3.5 h-3.5" />
                  <span>Mở bộ lọc</span>
                </>
              )}
            </button>
          </div>
        </div>

        {filtersExpanded && (
          <div className="p-3.5 grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 xl:flex xl:flex-nowrap xl:items-end gap-2.5">
            {/* 1. Mã vật tư (tìm kiếm gần đúng) */}
            <div className="xl:w-[155px] xl:shrink-0 space-y-1">
              <label className="block text-[11px] font-bold text-slate-600">
                Mã vật tư (B)
              </label>
              <div className="relative">
                <Search className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                <input
                  type="text"
                  placeholder="Tìm gần đúng mã..."
                  value={filterCode}
                  onChange={(e) => setFilterCode(e.target.value)}
                  className="w-full h-[34px] pl-8 pr-7 bg-slate-50 border border-slate-200 rounded-lg text-xs focus:ring-2 focus:ring-blue-500/20 outline-none"
                />
                {filterCode && (
                  <button
                    type="button"
                    onClick={() => setFilterCode('')}
                    aria-label="Xóa lọc mã vật tư"
                    className="absolute right-2 top-1/2 -translate-y-1/2 text-slate-400 hover:text-slate-700"
                  >
                    <X className="w-3.5 h-3.5" />
                  </button>
                )}
              </div>
            </div>

            {/* 2. Tên vật tư (tìm kiếm gần đúng) */}
            <div className="xl:flex-1 xl:min-w-[155px] space-y-1">
              <label className="block text-[11px] font-bold text-slate-600">
                Tên vật tư (C)
              </label>
              <div className="relative">
                <Search className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                <input
                  type="text"
                  placeholder="Tìm gần đúng tên VT..."
                  value={filterName}
                  onChange={(e) => setFilterName(e.target.value)}
                  className="w-full h-[34px] pl-8 pr-7 bg-slate-50 border border-slate-200 rounded-lg text-xs focus:ring-2 focus:ring-blue-500/20 outline-none"
                />
                {filterName && (
                  <button
                    type="button"
                    onClick={() => setFilterName('')}
                    aria-label="Xóa lọc tên vật tư"
                    className="absolute right-2 top-1/2 -translate-y-1/2 text-slate-400 hover:text-slate-700"
                  >
                    <X className="w-3.5 h-3.5" />
                  </button>
                )}
              </div>
            </div>

            {/* 3. Vật liệu (dropdown) */}
            <div className="xl:w-[155px] xl:shrink-0 space-y-1">
              <label className="block text-[11px] font-bold text-slate-600">
                Vật liệu (D)
              </label>
              <select
                value={filterGrade}
                onChange={(e) => setFilterGrade(e.target.value)}
                className="w-full h-[34px] px-2.5 bg-slate-50 border border-slate-200 rounded-lg text-xs font-medium outline-none"
              >
                <option value="ALL">Tất cả ({gradeOptions.length})</option>
                {gradeOptions.map((g) => (
                  <option key={g} value={g}>
                    {g}
                  </option>
                ))}
              </select>
            </div>

            {/* 4. Dày (khoảng từ - đến) */}
            <div className="xl:w-[156px] xl:shrink-0 space-y-1">
              <label className="block text-[11px] font-bold text-slate-600">
                Dày (G) từ - đến
              </label>
              <div className="flex items-center gap-1">
                <input
                  type="number"
                  step="any"
                  min={0}
                  placeholder="Từ"
                  value={thicknessMin}
                  onChange={(e) => setThicknessMin(e.target.value)}
                  className="w-full h-[34px] px-2 bg-slate-50 border border-slate-200 rounded-lg text-xs text-center focus:ring-2 focus:ring-blue-500/20 outline-none"
                  aria-label="Độ dày tối thiểu"
                />
                <span className="text-slate-400 text-xs font-bold shrink-0">-</span>
                <input
                  type="number"
                  step="any"
                  min={0}
                  placeholder="Đến"
                  value={thicknessMax}
                  onChange={(e) => setThicknessMax(e.target.value)}
                  className="w-full h-[34px] px-2 bg-slate-50 border border-slate-200 rounded-lg text-xs text-center focus:ring-2 focus:ring-blue-500/20 outline-none"
                  aria-label="Độ dày tối đa"
                />
              </div>
            </div>

            {/* 5. Kho (dropdown) */}
            <div className="xl:w-[155px] xl:shrink-0 space-y-1">
              <label className="block text-[11px] font-bold text-slate-600">Kho (R)</label>
              <select
                value={filterWarehouse}
                onChange={(e) => setFilterWarehouse(e.target.value)}
                className="w-full h-[34px] px-2.5 bg-slate-50 border border-slate-200 rounded-lg text-xs font-medium outline-none"
              >
                <option value="ALL">Tất cả ({warehouseOptions.length})</option>
                {warehouseOptions.map((w) => (
                  <option key={w} value={w}>
                    {w}
                  </option>
                ))}
              </select>
            </div>

            {/* 6. Cảnh báo (checkbox) */}
            <div className="xl:shrink-0 space-y-1">
              <span className="hidden xl:block text-[11px] font-bold text-slate-600 select-none">
                Cảnh báo
              </span>
              <label
                className={cn(
                  'h-[34px] inline-flex items-center gap-2 px-2.5 rounded-lg border text-xs font-bold cursor-pointer select-none whitespace-nowrap w-full xl:w-auto transition',
                  onlyAlerts
                    ? 'border-rose-400 bg-rose-100/80 text-rose-900'
                    : 'border-rose-200 bg-rose-50/70 text-rose-800 hover:bg-rose-100/60'
                )}
              >
                <input
                  type="checkbox"
                  checked={onlyAlerts}
                  onChange={(e) => setOnlyAlerts(e.target.checked)}
                  className="rounded border-rose-300 text-rose-600"
                />
                <span>Chỉ hiện vật tư dưới ngưỡng ({warehouseAlertCount})</span>
              </label>
            </div>
          </div>
        )}
      </div>

      {/* Table */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
        <div className="overflow-x-auto">
          <table className="w-full text-left text-xs border-collapse">
            <thead>
              <tr className="bg-slate-100/90 text-slate-600 font-bold border-b border-slate-200 text-[11px] uppercase tracking-wider">
                <th className="py-3 px-3">Mã Vật Tư (B)</th>
                <th className="py-3 px-4">Tên Vật Tư (C)</th>
                <th className="py-3 px-3">Vật Liệu (D)</th>
                <th className="py-3 px-2.5 text-center">Dày (G)</th>
                <th className="py-3 px-3 text-right">SL Tồn Cuối (P)</th>
                <th className="py-3 px-3 text-right">KL Tồn Cuối (Q)</th>
                <th className="py-3 px-3">Kho (R)</th>
                <th className="py-3 px-3 text-center">Ngưỡng Tối Thiểu</th>
                <th className="py-3 px-3">Cảnh Báo</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100 text-slate-700">
              {pagedItems.map((item) => {
                const threshold = getWarehouseThreshold(item.materialCode, warehouseThresholds);
                const isLow = item.closingQty < threshold;
                const isCustom =
                  warehouseThresholds.perMaterialMinQty?.[item.materialCode.trim().toUpperCase()] !==
                  undefined;

                return (
                  <tr
                    key={item.id}
                    className={cn(
                      'transition',
                      isLow ? 'bg-rose-50/75 hover:bg-rose-100/60' : 'hover:bg-slate-50'
                    )}
                  >
                    <td className="py-2.5 px-3 font-mono font-bold text-slate-900 whitespace-nowrap">
                      {item.materialCode}
                      <div className="text-[10px] text-slate-400 font-normal">Dòng {item.rowNumber}</div>
                    </td>
                    <td className="py-2.5 px-4 font-semibold text-slate-900 max-w-xs">
                      {item.materialName}
                    </td>
                    <td className="py-2.5 px-3 whitespace-nowrap font-medium">
                      {item.materialGrade || '—'}
                    </td>
                    <td className="py-2.5 px-2.5 text-center whitespace-nowrap font-mono">
                      {item.thicknessRaw || '—'}
                    </td>
                    <td
                      className={cn(
                        'py-2.5 px-3 text-right font-black whitespace-nowrap',
                        isLow ? 'text-rose-700' : 'text-slate-900'
                      )}
                    >
                      {item.closingQty.toLocaleString('vi-VN')}
                    </td>
                    <td className="py-2.5 px-3 text-right font-semibold text-slate-700 whitespace-nowrap">
                      {item.closingWeight.toLocaleString('vi-VN')}
                    </td>
                    <td className="py-2.5 px-3 whitespace-nowrap">
                      <span className="px-2 py-0.5 rounded bg-slate-100 border border-slate-200 text-[11px] font-bold text-slate-800">
                        {item.warehouse}
                      </span>
                    </td>
                    <td className="py-2.5 px-3 text-center whitespace-nowrap">
                      <input
                        type="number"
                        min={0}
                        value={threshold}
                        onChange={(e) =>
                          void handleSetRowThreshold(item.materialCode, Number(e.target.value))
                        }
                        className={cn(
                          'w-16 py-0.5 px-1.5 border rounded text-center font-bold text-xs outline-none',
                          isCustom
                            ? 'border-amber-400 bg-amber-50 text-amber-900'
                            : 'border-slate-200 bg-white text-slate-700'
                        )}
                        title={
                          isCustom
                            ? 'Ngưỡng cấu hình riêng cho mã VT này'
                            : 'Đang dùng ngưỡng mặc định'
                        }
                      />
                    </td>
                    <td className="py-2.5 px-3 whitespace-nowrap">
                      {isLow ? (
                        <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-rose-100 text-rose-800 border border-rose-300 text-[10px] font-bold">
                          <AlertTriangle className="w-3 h-3" />
                          <span>{item.closingQty <= 0 ? 'Hết hàng' : 'Dưới ngưỡng'}</span>
                        </span>
                      ) : (
                        <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-emerald-100 text-emerald-800 border border-emerald-200 text-[10px] font-bold">
                          <CheckCircle2 className="w-3 h-3" />
                          <span>An toàn</span>
                        </span>
                      )}
                    </td>
                  </tr>
                );
              })}

              {pagedItems.length === 0 && !warehouseLoading && (
                <tr>
                  <td colSpan={9} className="py-10 text-center text-xs text-slate-400">
                    <div>
                      {warehouseStock.length === 0
                        ? 'Chưa có dữ liệu tồn kho.'
                        : 'Không tìm thấy vật tư nào khớp bộ lọc.'}
                    </div>
                    {warehouseStock.length > 0 && activeFilterCount > 0 && (
                      <button
                        type="button"
                        onClick={handleResetFilters}
                        className="mt-2.5 px-3 py-1.5 rounded-lg border border-slate-200 bg-white hover:bg-slate-50 text-slate-700 text-xs font-bold inline-flex items-center gap-1.5"
                      >
                        <RotateCcw className="w-3.5 h-3.5" />
                        <span>Xóa bộ lọc</span>
                      </button>
                    )}
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        </div>

        {/* Pagination */}
        {totalPages > 1 && (
          <div className="px-4 py-3 border-t border-slate-200 bg-slate-50/70 flex items-center justify-between text-xs text-slate-600">
            <span>
              Trang <b>{page}</b> / {totalPages} ({filteredItems.length} dòng)
            </span>
            <div className="flex items-center gap-2">
              <button
                type="button"
                disabled={page <= 1}
                onClick={() => setPage((p) => Math.max(1, p - 1))}
                className="px-3 py-1 rounded border border-slate-200 bg-white hover:bg-slate-100 disabled:opacity-40 font-semibold"
              >
                Trước
              </button>
              <button
                type="button"
                disabled={page >= totalPages}
                onClick={() => setPage((p) => Math.min(totalPages, p + 1))}
                className="px-3 py-1 rounded border border-slate-200 bg-white hover:bg-slate-100 disabled:opacity-40 font-semibold"
              >
                Sau
              </button>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}

export default function WarehousePage() {
  return (
    <AppShell>
      <Suspense
        fallback={
          <div className="p-10 flex items-center justify-center text-xs text-slate-500 gap-2">
            <Loader2 className="w-4 h-4 animate-spin" />
            <span>Đang tải Quản lý kho...</span>
          </div>
        }
      >
        <WarehousePageContent />
      </Suspense>
    </AppShell>
  );
}
