'use client';

import React, { useMemo, useState } from 'react';
import {
  BOMAIRecommendationType,
  BOMAnalyzedItem,
  BOMUserDecisionStatus,
  MaterialSubstituteProposal,
} from '@/types';
import { cn } from '@/lib/utils';
import type { BOMParsedWorkbookContext, WritePHVTResult } from '@/lib/bom-excel-writeback';
import { formatPHVTPreviewText } from '@/lib/warehouse-utils';
import {
  Sparkles,
  CheckCircle2,
  ShoppingCart,
  ArrowRightLeft,
  Download,
  Upload,
  RefreshCw,
  Warehouse,
  Save,
  X,
  AlertCircle,
  PackageCheck,
  FileSpreadsheet,
  ShieldCheck,
  CheckCheck,
  FileWarning,
} from 'lucide-react';

interface BOMAIImportPanelProps {
  moCode?: string;
  fileName: string;
  items: BOMAnalyzedItem[];
  canEdit: boolean;
  warehouseLoading: boolean;
  warehouseCount: number;
  savingBatch?: boolean;
  workbookContext?: BOMParsedWorkbookContext | null;
  createBackup?: boolean;
  onToggleCreateBackup?: (val: boolean) => void;
  onChangePhvtText?: (itemId: string, text: string) => void;
  onConfirmAllAI?: () => void;
  onWriteToOriginalFile?: () => void;
  writingFile?: boolean;
  writeResult?: WritePHVTResult | null;
  onDownloadFallback?: () => void;
  onChangeDecision: (
    itemId: string,
    decision: BOMUserDecisionStatus,
    substitute?: MaterialSubstituteProposal
  ) => void;
  onSelectCandidate: (itemId: string, candidate: MaterialSubstituteProposal) => void;
  onReanalyze: () => void;
  onRefreshWarehouseAndReanalyze: () => void;
  onExportProposalExcel: () => void;
  onTriggerImportConfirm?: () => void;
  onSaveDecidedToMO?: () => void;
  onViewWarehouseCode: (code: string) => void;
  onClose?: () => void;
}

const AI_REC_META: Record<
  BOMAIRecommendationType,
  { label: string; badgeClass: string; icon: React.ReactNode }
> = {
  CO_SAN: {
    label: 'Có sẵn tồn kho',
    badgeClass: 'bg-emerald-100 text-emerald-800 border-emerald-300',
    icon: <PackageCheck className="w-3 h-3" />,
  },
  DE_XUAT_TUONG_DUONG: {
    label: 'Đề xuất tương đương',
    badgeClass: 'bg-amber-100 text-amber-800 border-amber-300',
    icon: <ArrowRightLeft className="w-3 h-3" />,
  },
  CHO_MUA: {
    label: 'Chờ mua',
    badgeClass: 'bg-sky-100 text-sky-800 border-sky-300',
    icon: <ShoppingCart className="w-3 h-3" />,
  },
};

const USER_DECISION_META: Record<
  BOMUserDecisionStatus,
  { label: string; badgeClass: string }
> = {
  CHUA_DUYET: {
    label: 'Chờ người dùng chọn',
    badgeClass: 'bg-slate-100 text-slate-600 border-slate-300',
  },
  CHAP_NHAN_CO_SAN: {
    label: 'Đã chọn: Dùng tồn kho',
    badgeClass: 'bg-emerald-50 text-emerald-800 border-emerald-300',
  },
  CHAP_NHAN_TUONG_DUONG: {
    label: 'Đã chọn: Tương đương',
    badgeClass: 'bg-purple-50 text-purple-800 border-purple-300',
  },
  CHUYEN_CHO_MUA: {
    label: 'Đã chọn: Chờ mua',
    badgeClass: 'bg-sky-50 text-sky-800 border-sky-300',
  },
};

export const BOMAIImportPanel: React.FC<BOMAIImportPanelProps> = ({
  moCode,
  fileName,
  items,
  canEdit,
  warehouseLoading,
  warehouseCount,
  savingBatch = false,
  workbookContext,
  createBackup = true,
  onToggleCreateBackup,
  onChangePhvtText,
  onConfirmAllAI,
  onWriteToOriginalFile,
  writingFile = false,
  writeResult,
  onDownloadFallback,
  onChangeDecision,
  onSelectCandidate,
  onReanalyze,
  onRefreshWarehouseAndReanalyze,
  onExportProposalExcel,
  onTriggerImportConfirm,
  onSaveDecidedToMO,
  onViewWarehouseCode,
  onClose,
}) => {
  const [filterTab, setFilterTab] = useState<'ALL' | BOMAIRecommendationType | 'PENDING'>('ALL');

  const counts = useMemo(() => {
    let coSan = 0;
    let tuongDuong = 0;
    let choMua = 0;
    let pending = 0;
    let decided = 0;

    for (const item of items) {
      if (item.aiRecommendation === 'CO_SAN') coSan += 1;
      else if (item.aiRecommendation === 'DE_XUAT_TUONG_DUONG') tuongDuong += 1;
      else choMua += 1;

      if (item.userDecision === 'CHUA_DUYET') pending += 1;
      else decided += 1;
    }

    return { coSan, tuongDuong, choMua, pending, decided };
  }, [items]);

  const visibleItems = useMemo(() => {
    if (filterTab === 'ALL') return items;
    if (filterTab === 'PENDING') return items.filter((i) => i.userDecision === 'CHUA_DUYET');
    return items.filter((i) => i.aiRecommendation === filterTab);
  }, [items, filterTab]);

  return (
    <div className="rounded-2xl border-2 border-indigo-200 bg-indigo-50/30 p-4 space-y-3.5">
      {/* Top Header */}
      <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-3">
        <div>
          <div className="flex flex-wrap items-center gap-2">
            <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full bg-indigo-600 text-white text-[11px] font-bold">
              <Sparkles className="w-3.5 h-3.5" />
              <span>AI Phân Tích BOM{moCode ? ` (${moCode})` : ''}</span>
            </span>
            <span className="text-xs font-bold text-slate-800">
              File: <code className="bg-white px-1.5 py-0.5 rounded border border-slate-200">{fileName}</code>
            </span>
            {workbookContext && (
              <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-white border border-slate-200 text-[11px] font-semibold text-slate-700">
                <FileSpreadsheet className="w-3 h-3 text-emerald-600" />
                <span>
                  Sheet: <b>{workbookContext.sheetName}</b> • Cột ghi: <b>{workbookContext.existingPhvtColLabel}</b>
                </span>
              </span>
            )}
            <span className="text-[11px] text-slate-500">
              ({items.length} dòng BOM • {warehouseCount} dòng tồn kho Google Sheet)
            </span>
          </div>
          <p className="text-[11px] text-amber-800 font-medium mt-1.5 flex items-center gap-1">
            <AlertCircle className="w-3.5 h-3.5 shrink-0 text-amber-600" />
            <span>
              AI chỉ đề xuất (tương đương chênh lệch ≤ 0.5mm, tối đa 3 gợi ý), <b>không tự động chấp thuận</b>. Hãy kiểm tra kết quả xem trước trước khi ghi cột PHVT hoặc lưu vào LSX.
            </span>
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2 shrink-0">
          <button
            type="button"
            disabled={warehouseLoading}
            onClick={warehouseCount === 0 ? onRefreshWarehouseAndReanalyze : onReanalyze}
            className="px-2.5 py-1.5 rounded-lg border border-slate-200 bg-white hover:bg-slate-50 text-xs font-semibold text-slate-700 inline-flex items-center gap-1 transition"
          >
            <RefreshCw className={cn('w-3.5 h-3.5', warehouseLoading && 'animate-spin')} />
            <span>{warehouseCount === 0 ? 'Tải kho & phân tích' : 'Phân tích lại'}</span>
          </button>

          <button
            type="button"
            disabled={items.length === 0}
            onClick={onExportProposalExcel}
            className="px-2.5 py-1.5 rounded-lg border border-emerald-200 bg-emerald-50 hover:bg-emerald-100 text-emerald-800 text-xs font-bold inline-flex items-center gap-1 transition"
          >
            <Download className="w-3.5 h-3.5" />
            <span>Xuất Excel đề xuất</span>
          </button>

          {canEdit && (
            <>
              {onTriggerImportConfirm && (
                <button
                  type="button"
                  onClick={onTriggerImportConfirm}
                  className="px-2.5 py-1.5 rounded-lg border border-indigo-200 bg-white hover:bg-indigo-50 text-indigo-700 text-xs font-bold inline-flex items-center gap-1 transition"
                >
                  <Upload className="w-3.5 h-3.5" />
                  <span>Import xác nhận</span>
                </button>
              )}

              {onConfirmAllAI && items.length > 0 && (
                <button
                  type="button"
                  onClick={onConfirmAllAI}
                  className="px-2.5 py-1.5 rounded-lg border border-emerald-300 bg-white hover:bg-emerald-50 text-emerald-700 text-xs font-bold inline-flex items-center gap-1 transition"
                  title="Chấp nhận toàn bộ gợi ý mặc định hiện có để xem trước và ghi cột PHVT"
                >
                  <CheckCheck className="w-3.5 h-3.5" />
                  <span>Chọn theo AI ({items.length})</span>
                </button>
              )}

              {onSaveDecidedToMO && (
                <button
                  type="button"
                  disabled={counts.decided === 0 || savingBatch}
                  onClick={onSaveDecidedToMO}
                  className="px-3 py-1.5 rounded-lg bg-indigo-600 hover:bg-indigo-700 disabled:opacity-50 text-white text-xs font-bold inline-flex items-center gap-1.5 transition shadow-xs"
                  title="Lưu các dòng đã chọn phương án vào danh sách Phản hồi vật tư của LSX"
                >
                  <Save className="w-3.5 h-3.5" />
                  <span>
                    {savingBatch
                      ? 'Đang lưu...'
                      : `Lưu vào LSX (${counts.decided}/${items.length})`}
                  </span>
                </button>
              )}
            </>
          )}

          {onClose && (
            <button
              type="button"
              onClick={onClose}
              className="p-1.5 rounded-lg border border-slate-200 bg-white hover:bg-slate-100 text-slate-500"
              title="Đóng bảng phân tích BOM"
            >
              <X className="w-3.5 h-3.5" />
            </button>
          )}
        </div>
      </div>

      {/* Write-back to original Excel bar */}
      {canEdit && onWriteToOriginalFile && workbookContext && (
        <div className="rounded-xl border border-indigo-200 bg-white p-3 flex flex-col md:flex-row md:items-center justify-between gap-3">
          <div className="space-y-1">
            <div className="flex flex-wrap items-center gap-2 text-xs font-bold text-slate-800">
              <ShieldCheck className="w-4 h-4 text-emerald-600" />
              <span>Ghi kết quả vào cột PHVT của file Excel gốc</span>
              <span
                className={cn(
                  'px-2 py-0.5 rounded-full text-[10px] font-bold border',
                  workbookContext.fileHandle
                    ? 'bg-emerald-50 text-emerald-700 border-emerald-200'
                    : 'bg-amber-50 text-amber-800 border-amber-200'
                )}
              >
                {workbookContext.fileHandle
                  ? 'Có quyền ghi đè trực tiếp file gốc'
                  : 'Trình duyệt sẽ tải file Excel đã điền PHVT (bảo toàn sheet gốc)'}
              </span>
            </div>
            {onToggleCreateBackup && (
              <label className="inline-flex items-center gap-2 text-[11px] font-semibold text-slate-600 cursor-pointer select-none">
                <input
                  type="checkbox"
                  checked={createBackup}
                  onChange={(e) => onToggleCreateBackup(e.target.checked)}
                  className="rounded border-slate-300 text-indigo-600 focus:ring-indigo-500"
                />
                <span>Tạo bản sao lưu file gốc (*_backup_*.xlsx) trước khi ghi đè</span>
              </label>
            )}
          </div>

          <button
            type="button"
            disabled={writingFile || items.length === 0}
            onClick={onWriteToOriginalFile}
            className="px-4 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 disabled:opacity-50 text-white text-xs font-bold inline-flex items-center justify-center gap-2 shadow-sm transition shrink-0"
          >
            <FileSpreadsheet className="w-4 h-4" />
            <span>
              {writingFile
                ? 'Đang ghi vào file...'
                : `Xác nhận và ghi vào file (${items.length} dòng)`}
            </span>
          </button>
        </div>
      )}

      {/* Writeback Result Banner */}
      {writeResult && (
        <div
          className={cn(
            'rounded-xl border p-3 text-xs flex flex-col sm:flex-row sm:items-center justify-between gap-2',
            writeResult.success
              ? 'bg-emerald-50 border-emerald-300 text-emerald-900'
              : 'bg-rose-50 border-rose-300 text-rose-900'
          )}
        >
          <div className="flex items-start gap-2">
            {writeResult.success ? (
              <CheckCircle2 className="w-4 h-4 text-emerald-600 shrink-0 mt-0.5" />
            ) : (
              <FileWarning className="w-4 h-4 text-rose-600 shrink-0 mt-0.5" />
            )}
            <div className="space-y-0.5">
              <div className="font-bold">{writeResult.message}</div>
              {writeResult.backupCreated && writeResult.backupFileName && (
                <div className="text-[11px] opacity-85">
                  Đã tải bản sao lưu gốc: <code>{writeResult.backupFileName}</code>
                </div>
              )}
            </div>
          </div>

          {!writeResult.success && writeResult.fallbackBlob && onDownloadFallback && (
            <button
              type="button"
              onClick={onDownloadFallback}
              className="px-3 py-1.5 rounded-lg bg-rose-600 hover:bg-rose-700 text-white font-bold text-[11px] inline-flex items-center gap-1.5 shrink-0"
            >
              <Download className="w-3.5 h-3.5" />
              <span>Tải file đã cập nhật PHVT</span>
            </button>
          )}
        </div>
      )}

      {/* Filter Tabs */}
      <div className="flex flex-wrap items-center gap-1.5 text-[11px]">
        <button
          type="button"
          onClick={() => setFilterTab('ALL')}
          className={cn(
            'px-2.5 py-1 rounded-full font-bold border transition',
            filterTab === 'ALL'
              ? 'bg-slate-900 text-white border-slate-900'
              : 'bg-white text-slate-700 border-slate-200 hover:bg-slate-50'
          )}
        >
          Tất cả ({items.length})
        </button>
        <button
          type="button"
          onClick={() => setFilterTab('CO_SAN')}
          className={cn(
            'px-2.5 py-1 rounded-full font-bold border transition',
            filterTab === 'CO_SAN'
              ? 'bg-emerald-600 text-white border-emerald-600'
              : 'bg-emerald-50 text-emerald-800 border-emerald-200 hover:bg-emerald-100'
          )}
        >
          Có sẵn tồn kho ({counts.coSan})
        </button>
        <button
          type="button"
          onClick={() => setFilterTab('DE_XUAT_TUONG_DUONG')}
          className={cn(
            'px-2.5 py-1 rounded-full font-bold border transition',
            filterTab === 'DE_XUAT_TUONG_DUONG'
              ? 'bg-amber-600 text-white border-amber-600'
              : 'bg-amber-50 text-amber-800 border-amber-200 hover:bg-amber-100'
          )}
        >
          Đề xuất tương đương ({counts.tuongDuong})
        </button>
        <button
          type="button"
          onClick={() => setFilterTab('CHO_MUA')}
          className={cn(
            'px-2.5 py-1 rounded-full font-bold border transition',
            filterTab === 'CHO_MUA'
              ? 'bg-sky-600 text-white border-sky-600'
              : 'bg-sky-50 text-sky-800 border-sky-200 hover:bg-sky-100'
          )}
        >
          Chờ mua ({counts.choMua})
        </button>
        <button
          type="button"
          onClick={() => setFilterTab('PENDING')}
          className={cn(
            'px-2.5 py-1 rounded-full font-bold border transition',
            filterTab === 'PENDING'
              ? 'bg-rose-600 text-white border-rose-600'
              : 'bg-white text-slate-600 border-slate-200 hover:bg-slate-50'
          )}
        >
          Chưa chọn ({counts.pending})
        </button>
      </div>

      {/* Analyzed BOM Table */}
      <div className="bg-white rounded-xl border border-slate-200 overflow-x-auto">
        <table className="w-full text-left text-xs border-collapse">
          <thead>
            <tr className="bg-slate-100/90 text-slate-600 font-bold border-b border-slate-200 text-[11px] uppercase">
              <th className="py-2.5 px-3">Mã / Tên vật tư BOM</th>
              <th className="py-2.5 px-2.5 text-center whitespace-nowrap">Số lượng cần</th>
              <th className="py-2.5 px-3 whitespace-nowrap">Đề xuất (AI)</th>
              <th className="py-2.5 px-3 min-w-[290px]">Chi tiết đề xuất &amp; Lựa chọn</th>
              <th className="py-2.5 px-3 whitespace-nowrap">Tồn kho liên quan</th>
              {workbookContext && (
                <th className="py-2.5 px-3 min-w-[220px]">Nội dung ghi cột PHVT</th>
              )}
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100 text-slate-700">
            {visibleItems.map((item) => {
              const recMeta = AI_REC_META[item.aiRecommendation];
              const decMeta = USER_DECISION_META[item.userDecision];
              const phvtPreview = formatPHVTPreviewText(item);

              return (
                <tr key={item.id} className="align-top hover:bg-slate-50/70">
                  {/* Col 1: Mã / Tên vật tư BOM */}
                  <td className="py-3 px-3 max-w-[230px]">
                    <div className="flex items-center gap-1.5">
                      <span className="font-mono font-bold text-slate-900">{item.materialCode}</span>
                      {typeof item.excelRowIndex === 'number' && (
                        <span className="text-[10px] px-1.5 py-0.2 rounded bg-slate-100 text-slate-500">
                          D{item.excelRowIndex + 1}
                        </span>
                      )}
                    </div>
                    <div className="font-semibold text-slate-800">{item.materialName}</div>
                    <div className="text-[11px] text-slate-500 mt-0.5 space-y-0.5">
                      <div>
                        {item.specification || 'Chưa rõ quy cách'}
                        {item.materialGrade ? ` • Mác: ${item.materialGrade}` : ''}
                      </div>
                      {(item.length || item.width || item.thickness !== null) && (
                        <div className="text-[10px] text-slate-600 font-medium">
                          {item.length ? `Dài: ${item.length}` : ''}
                          {item.width ? `${item.length ? ' • ' : ''}Rộng: ${item.width}` : ''}
                          {item.thickness !== null
                            ? `${item.length || item.width ? ' • ' : ''}Dày: ${item.thickness}mm`
                            : ''}
                        </div>
                      )}
                    </div>
                  </td>

                  {/* Col 2: Số lượng cần */}
                  <td className="py-3 px-2.5 text-center whitespace-nowrap font-black text-slate-900">
                    {item.requiredQty.toLocaleString('vi-VN')} {item.unit}
                  </td>

                  {/* Col 3: Đề xuất (Có sẵn / Tương đương / Chờ mua) */}
                  <td className="py-3 px-3 whitespace-nowrap space-y-1.5">
                    <div>
                      <span
                        className={cn(
                          'inline-flex items-center gap-1 px-2 py-0.5 rounded-full border text-[10px] font-bold',
                          recMeta.badgeClass
                        )}
                      >
                        {recMeta.icon}
                        <span>{recMeta.label}</span>
                      </span>
                    </div>

                    <div>
                      <span
                        className={cn(
                          'inline-block px-2 py-0.5 rounded border text-[10px] font-bold',
                          decMeta.badgeClass
                        )}
                      >
                        {decMeta.label}
                      </span>
                    </div>

                    {item.confirmationStatus !== 'CHO_XAC_NHAN' && (
                      <div>
                        <span
                          className={cn(
                            'inline-block px-2 py-0.5 rounded border text-[10px] font-bold',
                            item.confirmationStatus === 'DA_XAC_NHAN'
                              ? 'bg-emerald-100 text-emerald-800 border-emerald-300'
                              : 'bg-rose-100 text-rose-800 border-rose-300'
                          )}
                        >
                          {item.confirmationStatus === 'DA_XAC_NHAN'
                            ? `KH/KT: Đã xác nhận`
                            : `KH/KT: Từ chối`}
                        </span>
                      </div>
                    )}
                  </td>

                  {/* Col 4: Chi tiết đề xuất + Nút chọn */}
                  <td className="py-3 px-3 space-y-2">
                    <div className="text-[11px] text-slate-700 leading-relaxed">{item.aiReason}</div>

                    {/* Danh sách gợi ý tương đương kèm tồn kho */}
                    {item.substituteCandidates.length > 0 && (
                      <div className="space-y-1.5">
                        <div className="text-[10px] font-bold uppercase text-amber-800">
                          Gợi ý vật tư tương đương từ kho ({item.substituteCandidates.length}):
                        </div>
                        <div className="space-y-1 max-h-40 overflow-y-auto pr-1">
                          {item.substituteCandidates.map((cand, cIdx) => {
                            const isSelected =
                              item.selectedSubstitute?.materialCode === cand.materialCode;
                            return (
                              <button
                                key={`${item.id}-${cand.materialCode}-${cIdx}`}
                                type="button"
                                disabled={!canEdit}
                                onClick={() => onSelectCandidate(item.id, cand)}
                                className={cn(
                                  'w-full text-left p-2 rounded-lg border text-[11px] transition',
                                  isSelected
                                    ? 'bg-amber-50 border-amber-400 ring-1 ring-amber-300'
                                    : 'bg-slate-50/70 border-slate-200 hover:border-amber-300'
                                )}
                              >
                                <div className="flex flex-wrap items-center justify-between gap-1">
                                  <span className="font-mono font-bold text-slate-900">
                                    {isSelected ? '● ' : '○ '}
                                    {cand.materialCode}
                                  </span>
                                  <div className="flex items-center gap-1">
                                    <span className="px-1.5 py-0.2 rounded bg-purple-100 text-purple-800 font-bold text-[10px]">
                                      {cand.aiConfidence ?? 0}%
                                    </span>
                                    <span className="px-1.5 py-0.2 rounded bg-emerald-100 text-emerald-800 font-bold text-[10px]">
                                      Tồn: {cand.availableQty ?? 0} ({cand.warehouse || 'Kho'})
                                    </span>
                                  </div>
                                </div>
                                <div className="font-semibold text-slate-800 mt-0.5">
                                  {cand.materialName}
                                </div>
                                <div className="text-[10px] text-slate-500">{cand.reason}</div>
                              </button>
                            );
                          })}
                        </div>
                      </div>
                    )}

                    {/* Action buttons: chấp nhận đề xuất / chuyển Chờ mua */}
                    {canEdit && (
                      <div className="flex flex-wrap items-center gap-1.5 pt-1">
                        {item.aiRecommendation === 'CO_SAN' && (
                          <button
                            type="button"
                            onClick={() => onChangeDecision(item.id, 'CHAP_NHAN_CO_SAN')}
                            className={cn(
                              'px-2.5 py-1 rounded-lg border text-[11px] font-bold inline-flex items-center gap-1 transition',
                              item.userDecision === 'CHAP_NHAN_CO_SAN'
                                ? 'bg-emerald-600 text-white border-emerald-600'
                                : 'bg-emerald-50 hover:bg-emerald-100 text-emerald-800 border-emerald-200'
                            )}
                          >
                            <CheckCircle2 className="w-3 h-3" />
                            <span>Xác nhận Dùng tồn kho</span>
                          </button>
                        )}

                        {item.substituteCandidates.length > 0 && item.selectedSubstitute && (
                          <button
                            type="button"
                            onClick={() =>
                              onChangeDecision(
                                item.id,
                                'CHAP_NHAN_TUONG_DUONG',
                                item.selectedSubstitute
                              )
                            }
                            className={cn(
                              'px-2.5 py-1 rounded-lg border text-[11px] font-bold inline-flex items-center gap-1 transition',
                              item.userDecision === 'CHAP_NHAN_TUONG_DUONG'
                                ? 'bg-purple-600 text-white border-purple-600'
                                : 'bg-purple-50 hover:bg-purple-100 text-purple-800 border-purple-200'
                            )}
                          >
                            <CheckCircle2 className="w-3 h-3" />
                            <span>Chấp nhận đề xuất tương đương</span>
                          </button>
                        )}

                        <button
                          type="button"
                          onClick={() => onChangeDecision(item.id, 'CHUYEN_CHO_MUA')}
                          className={cn(
                            'px-2.5 py-1 rounded-lg border text-[11px] font-bold inline-flex items-center gap-1 transition',
                            item.userDecision === 'CHUYEN_CHO_MUA'
                              ? 'bg-sky-600 text-white border-sky-600'
                              : 'bg-sky-50 hover:bg-sky-100 text-sky-800 border-sky-200'
                          )}
                        >
                          <ShoppingCart className="w-3 h-3" />
                          <span>Chuyển Chờ mua</span>
                        </button>
                      </div>
                    )}
                  </td>

                  {/* Col 5: Tồn kho liên quan */}
                  <td className="py-3 px-3 whitespace-nowrap space-y-1.5">
                    {item.directStockMatches.length > 0 ? (
                      <div className="p-2 rounded-lg bg-slate-50 border border-slate-200 space-y-0.5">
                        <div className="text-[10px] font-bold text-slate-500 uppercase">
                          Mã gốc trong kho
                        </div>
                        <div className="font-black text-xs text-slate-900">
                          {item.directStockQty.toLocaleString('vi-VN')}
                          {item.directStockWeight > 0 && (
                            <span className="font-normal text-slate-500">
                              {' '}
                              ({item.directStockWeight.toLocaleString('vi-VN')} kg)
                            </span>
                          )}
                        </div>
                        <div className="text-[10px] text-slate-500">
                          Kho: {item.directWarehouses.join(', ') || '—'}
                        </div>
                      </div>
                    ) : (
                      <div className="text-[11px] text-slate-400">Mã gốc: 0 tồn kho</div>
                    )}

                    {item.selectedSubstitute && (
                      <div className="p-2 rounded-lg bg-amber-50/70 border border-amber-200 space-y-0.5">
                        <div className="text-[10px] font-bold text-amber-800 uppercase">
                          Tồn mã tương đương
                        </div>
                        <div className="font-mono font-bold text-[11px] text-slate-900">
                          {item.selectedSubstitute.materialCode}
                        </div>
                        <div className="font-bold text-emerald-700 text-[11px]">
                          Tồn: {(item.selectedSubstitute.availableQty ?? 0).toLocaleString('vi-VN')}
                        </div>
                        <div className="text-[10px] text-slate-600">
                          Kho: {item.selectedSubstitute.warehouse || '—'}
                        </div>
                      </div>
                    )}

                    <button
                      type="button"
                      onClick={() =>
                        onViewWarehouseCode(
                          item.selectedSubstitute?.materialCode || item.materialCode
                        )
                      }
                      className="px-2 py-1 rounded bg-slate-100 hover:bg-slate-200 text-slate-700 text-[10px] font-semibold inline-flex items-center gap-1"
                    >
                      <Warehouse className="w-3 h-3" />
                      <span>Tra cứu kho</span>
                    </button>
                  </td>

                  {/* Col 6: Xem trước & chỉnh sửa nội dung ghi cột PHVT */}
                  {workbookContext && (
                    <td className="py-3 px-3 min-w-[220px] space-y-1">
                      <textarea
                        rows={2}
                        disabled={!canEdit || !onChangePhvtText}
                        value={phvtPreview}
                        onChange={(e) => onChangePhvtText?.(item.id, e.target.value)}
                        className="w-full rounded-lg border border-slate-200 bg-slate-50/70 focus:bg-white focus:border-indigo-400 px-2 py-1.5 text-[11px] font-medium text-slate-800 outline-none resize-y"
                      />
                      {item.phvtExisting && (
                        <div className="text-[10px] text-slate-400">
                          PHVT cũ: <span className="italic">{item.phvtExisting}</span>
                        </div>
                      )}
                    </td>
                  )}
                </tr>
              );
            })}

            {visibleItems.length === 0 && (
              <tr>
                <td colSpan={workbookContext ? 6 : 5} className="py-8 text-center text-xs text-slate-400">
                  Không có dòng BOM nào trong nhóm bộ lọc này.
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
};
