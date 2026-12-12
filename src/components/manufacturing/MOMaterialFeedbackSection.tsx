'use client';

import React, { useState, useRef, useMemo, useEffect } from 'react';
import { useRouter } from 'next/navigation';
import { useApp } from '@/context/AppContext';
import {
  BOMAnalyzedItem,
  BOMImportRow,
  BOMUserDecisionStatus,
  MOMaterialFeedbackItem,
  MaterialFeedbackStatus,
  MaterialSubstituteProposal,
  ManufacturingOrder,
} from '@/types';
import {
  findWarehouseStockForMaterial,
  getWarehouseThreshold,
  suggestSubstituteMaterials,
  exportMOFeedbackToExcel,
  parseMOFeedbackImportExcel,
  calculateMaterialFeedbackPercent,
  parseBOMImportExcel,
  exportBOMSampleTemplate,
  analyzeBOMAgainstWarehouse,
  exportBOMAnalysisToExcel,
} from '@/lib/warehouse-utils';
import { BOMAIImportPanel } from './BOMAIImportPanel';
import { cn } from '@/lib/utils';
import {
  PackageCheck,
  Plus,
  Sparkles,
  AlertTriangle,
  Download,
  Upload,
  Warehouse,
  CheckCircle2,
  XCircle,
  Trash2,
  RefreshCw,
  FileSpreadsheet,
  FileUp,
} from 'lucide-react';

interface MOMaterialFeedbackSectionProps {
  mo: ManufacturingOrder;
  canEdit: boolean;
}

const FEEDBACK_STATUS_META: Record<
  MaterialFeedbackStatus,
  { label: string; badgeClass: string }
> = {
  DU: { label: 'Đủ', badgeClass: 'bg-emerald-100 text-emerald-800 border-emerald-300' },
  THIEU: { label: 'Thiếu', badgeClass: 'bg-rose-100 text-rose-800 border-rose-300' },
  DE_XUAT_THAY_THE: {
    label: 'Đề xuất thay thế',
    badgeClass: 'bg-amber-100 text-amber-800 border-amber-300',
  },
  CHO_MUA: { label: 'Chờ mua', badgeClass: 'bg-sky-100 text-sky-800 border-sky-300' },
};

export const MOMaterialFeedbackSection: React.FC<MOMaterialFeedbackSectionProps> = ({
  mo,
  canEdit,
}) => {
  const router = useRouter();
  const {
    materialFeedbacks,
    warehouseStock,
    warehouseLoading,
    warehouseThresholds,
    refreshWarehouseStock,
    saveMaterialFeedbackItem,
    saveMaterialFeedbackBatch,
    deleteMaterialFeedbackItem,
    importMaterialFeedbackConfirmations,
  } = useApp();

  const importInputRef = useRef<HTMLInputElement | null>(null);
  const bomInputRef = useRef<HTMLInputElement | null>(null);

  const items = useMemo(
    () => materialFeedbacks.filter((f) => f.moId === mo.id),
    [materialFeedbacks, mo.id]
  );

  // State Import BOM & AI phân tích đề xuất (chỉ đề xuất, không tự động chấp thuận)
  const [rawBomRows, setRawBomRows] = useState<BOMImportRow[]>([]);
  const [bomFileName, setBomFileName] = useState<string>('');
  const [bomAnalyzedItems, setBomAnalyzedItems] = useState<BOMAnalyzedItem[]>([]);
  const [pendingReanalyze, setPendingReanalyze] = useState(false);
  const [savingBomBatch, setSavingBomBatch] = useState(false);

  useEffect(() => {
    if (pendingReanalyze && !warehouseLoading && rawBomRows.length > 0) {
      setBomAnalyzedItems(analyzeBOMAgainstWarehouse(rawBomRows, warehouseStock));
      setPendingReanalyze(false);
    }
  }, [pendingReanalyze, warehouseLoading, rawBomRows, warehouseStock]);

  // Form thêm dòng vật tư phản hồi mới
  const [showAddForm, setShowAddForm] = useState(false);
  const [newCode, setNewCode] = useState('');
  const [newName, setNewName] = useState('');
  const [newSpec, setNewSpec] = useState('');
  const [newGrade, setNewGrade] = useState('');
  const [newThickness, setNewThickness] = useState('');
  const [newUnit, setNewUnit] = useState('Tấm');
  const [newQty, setNewQty] = useState<number>(10);
  const [newStatus, setNewStatus] = useState<MaterialFeedbackStatus>('THIEU');
  const [newNote, setNewNote] = useState('');

  // State gợi ý AI cho từng dòng
  const [aiModalItem, setAiModalItem] = useState<MOMaterialFeedbackItem | null>(null);
  const [aiSuggestions, setAiSuggestions] = useState<MaterialSubstituteProposal[]>([]);
  const [msg, setMsg] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  const feedbackPercent = useMemo(() => calculateMaterialFeedbackPercent(items), [items]);

  // Kiểm tra vật tư tồn kho thấp ngay trên giao diện phản hồi vật tư
  const lowStockWarnings = useMemo(() => {
    return items.filter((item) => {
      const info = findWarehouseStockForMaterial(
        item.materialCode,
        item.specification || item.materialName,
        warehouseStock
      );
      const threshold = getWarehouseThreshold(item.materialCode, warehouseThresholds);
      return (
        warehouseStock.length > 0 &&
        (info.totalQty < threshold || info.totalQty < item.requiredQty)
      );
    });
  }, [items, warehouseStock, warehouseThresholds]);

  const handleAddRow = async (e: React.FormEvent) => {
    e.preventDefault();
    setMsg(null);
    if (!newCode.trim() || !newName.trim()) {
      setMsg({ type: 'error', text: 'Vui lòng nhập Mã vật tư và Tên vật tư.' });
      return;
    }

    const res = await saveMaterialFeedbackItem({
      moId: mo.id,
      materialCode: newCode.trim(),
      materialName: newName.trim(),
      specification: newSpec.trim(),
      materialGrade: newGrade.trim(),
      thickness: newThickness ? Number(newThickness) : null,
      unit: newUnit.trim() || 'Tấm',
      requiredQty: Number(newQty) || 1,
      status: newStatus,
      note: newNote.trim(),
    });

    if (!res.success) {
      setMsg({ type: 'error', text: res.error || 'Không thể thêm dòng phản hồi vật tư.' });
      return;
    }

    setNewCode('');
    setNewName('');
    setNewSpec('');
    setNewGrade('');
    setNewThickness('');
    setNewNote('');
    setShowAddForm(false);
    setMsg({ type: 'success', text: 'Đã thêm vật tư và đồng bộ tiến độ Phản hồi VT.' });
  };

  const handleOpenAISuggest = (item: MOMaterialFeedbackItem) => {
    const candidates = suggestSubstituteMaterials(
      {
        materialCode: item.materialCode,
        materialName: item.materialName,
        specification: item.specification,
        materialGrade: item.materialGrade,
        thickness: item.thickness,
        requiredQty: item.requiredQty,
      },
      warehouseStock
    );
    setAiModalItem(item);
    setAiSuggestions(candidates);
  };

  const handleSelectAISuggestion = async (
    item: MOMaterialFeedbackItem,
    proposal: MaterialSubstituteProposal
  ) => {
    setMsg(null);
    const res = await saveMaterialFeedbackItem({
      id: item.id,
      moId: mo.id,
      status: 'DE_XUAT_THAY_THE',
      proposedSubstitute: proposal,
      confirmationStatus: 'CHO_XAC_NHAN',
    });
    setAiModalItem(null);
    if (res.success) {
      setMsg({
        type: 'success',
        text: `Đã gắn đề xuất AI "${proposal.materialCode}" (chờ Khách hàng / Kỹ thuật xác nhận).`,
      });
    } else if (res.error) {
      setMsg({ type: 'error', text: res.error });
    }
  };

  const handleImportBOMExcel = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    setMsg(null);
    try {
      const parsedRows = await parseBOMImportExcel(file);
      if (parsedRows.length === 0) {
        setMsg({
          type: 'error',
          text: 'File BOM không có dòng vật tư hợp lệ (cần có ít nhất Mã vật tư hoặc Tên vật tư).',
        });
        return;
      }
      setRawBomRows(parsedRows);
      setBomFileName(file.name);
      const analyzed = analyzeBOMAgainstWarehouse(parsedRows, warehouseStock);
      setBomAnalyzedItems(analyzed);

      setMsg({
        type: 'success',
        text:
          warehouseStock.length > 0
            ? `AI đã phân tích ${analyzed.length} dòng BOM từ "${file.name}" theo tồn kho Google Sheet. Vui lòng rà soát và chọn phương án trước khi lưu.`
            : `Đã đọc ${analyzed.length} dòng BOM từ "${file.name}". Chưa có dữ liệu tồn kho — hãy bấm "Tải kho & phân tích" trong bảng BOM.`,
      });
    } catch (err) {
      setMsg({
        type: 'error',
        text: err instanceof Error ? err.message : 'Lỗi đọc file Excel BOM.',
      });
    }
  };

  const handleSelectBOMCandidate = (
    itemId: string,
    candidate: MaterialSubstituteProposal
  ) => {
    setBomAnalyzedItems((prev) =>
      prev.map((row) => (row.id === itemId ? { ...row, selectedSubstitute: candidate } : row))
    );
  };

  const handleChangeBOMDecision = (
    itemId: string,
    decision: BOMUserDecisionStatus,
    substitute?: MaterialSubstituteProposal
  ) => {
    setBomAnalyzedItems((prev) =>
      prev.map((row) =>
        row.id === itemId
          ? {
              ...row,
              userDecision: decision,
              selectedSubstitute: substitute ?? row.selectedSubstitute,
            }
          : row
      )
    );
  };

  const handleReanalyzeBOM = () => {
    if (rawBomRows.length === 0) return;
    setBomAnalyzedItems(analyzeBOMAgainstWarehouse(rawBomRows, warehouseStock));
  };

  const handleRefreshWarehouseAndReanalyze = async () => {
    setPendingReanalyze(true);
    await refreshWarehouseStock();
  };

  const handleSaveBomDecidedToMO = async () => {
    const decidedRows = bomAnalyzedItems.filter((r) => r.userDecision !== 'CHUA_DUYET');
    if (decidedRows.length === 0) {
      setMsg({
        type: 'error',
        text: 'Chưa có dòng nào được người dùng chọn phương án. AI chỉ đề xuất, bạn cần chọn phương án trước khi lưu.',
      });
      return;
    }

    setSavingBomBatch(true);
    setMsg(null);
    const payloads: Array<Partial<MOMaterialFeedbackItem>> = decidedRows.map((row) => {
      const status: MaterialFeedbackStatus =
        row.userDecision === 'CHAP_NHAN_CO_SAN'
          ? 'DU'
          : row.userDecision === 'CHAP_NHAN_TUONG_DUONG'
          ? 'DE_XUAT_THAY_THE'
          : 'CHO_MUA';

      return {
        materialCode: row.materialCode,
        materialName: row.materialName,
        specification: row.specification,
        materialGrade: row.materialGrade,
        thickness: row.thickness,
        unit: row.unit,
        requiredQty: row.requiredQty,
        status,
        proposedSubstitute:
          row.userDecision === 'CHAP_NHAN_TUONG_DUONG' ? row.selectedSubstitute : undefined,
        confirmationStatus: row.confirmationStatus || 'CHO_XAC_NHAN',
        confirmedBy: row.confirmedBy,
        confirmationNote: row.confirmationNote,
        note: row.note || row.aiReason,
      };
    });

    const res = await saveMaterialFeedbackBatch(mo.id, payloads);
    setSavingBomBatch(false);

    if (!res.success) {
      setMsg({ type: 'error', text: res.error || 'Không thể lưu danh sách BOM vào LSX.' });
      return;
    }

    const savedIds = new Set(decidedRows.map((d) => d.id));
    const remaining = bomAnalyzedItems.filter((r) => !savedIds.has(r.id));
    setBomAnalyzedItems(remaining);

    setMsg({
      type: 'success',
      text: `Đã lưu ${res.savedCount} dòng vật tư từ BOM vào Phản hồi VT LSX và đồng bộ tiến độ.${
        remaining.length > 0 ? ` Còn ${remaining.length} dòng chưa chọn phương án.` : ''
      }`,
    });
  };

  const handleImportConfirmExcel = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    setMsg(null);
    try {
      const parsedRows = await parseMOFeedbackImportExcel(file);
      if (parsedRows.length === 0) {
        setMsg({
          type: 'error',
          text: 'File Excel không có dòng dữ liệu hợp lệ (cần cột ID_DONG hoặc MA_VT và KET_QUA_XAC_NHAN).',
        });
        return;
      }

      // 1. Cập nhật trên bảng BOM AI (nếu đang mở)
      let bomUpdatedCount = 0;
      if (bomAnalyzedItems.length > 0) {
        setBomAnalyzedItems((prev) =>
          prev.map((row) => {
            const matched = parsedRows.find(
              (r) =>
                (r.rowId && r.rowId === row.id) ||
                (r.materialCode &&
                  r.materialCode.trim().toUpperCase() === row.materialCode.trim().toUpperCase())
            );
            if (!matched) return row;
            bomUpdatedCount += 1;
            return {
              ...row,
              confirmationStatus: matched.confirmationStatus,
              confirmedBy: matched.confirmedBy ?? row.confirmedBy,
              confirmationNote: matched.confirmationNote ?? row.confirmationNote,
            };
          })
        );
      }

      // 2. Cập nhật trên danh sách đã lưu trong LSX
      const { updatedCount } = await importMaterialFeedbackConfirmations(mo.id, parsedRows);
      setMsg({
        type: 'success',
        text: `Đã import kết quả xác nhận (cập nhật ${updatedCount} dòng đã lưu${
          bomUpdatedCount > 0 ? ` và ${bomUpdatedCount} dòng trên bảng BOM` : ''
        }).`,
      });
    } catch (err) {
      setMsg({
        type: 'error',
        text: err instanceof Error ? err.message : 'Lỗi đọc file Excel xác nhận.',
      });
    }
  };

  return (
    <div className="bg-white rounded-2xl border border-slate-200 shadow-xs p-6 space-y-4">
      {/* Header */}
      <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-3 border-b border-slate-100 pb-3">
        <div>
          <h2 className="text-sm font-bold text-slate-900 flex items-center gap-2">
            <PackageCheck className="w-4 h-4 text-indigo-600" />
            <span>Phản Hồi Vật Tư LSX &amp; Tra Cứu Tồn Kho ({items.length} dòng)</span>
          </h2>
          <p className="text-xs text-slate-500 mt-0.5">
            Liên kết trực tiếp với tồn kho Google Sheet và tự động đồng bộ{' '}
            <b>materialFeedbackProgress = {feedbackPercent}%</b>
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            disabled={warehouseLoading}
            onClick={() => void refreshWarehouseStock()}
            className="px-2.5 py-1.5 rounded-lg border border-slate-200 bg-slate-50 hover:bg-slate-100 text-xs font-semibold text-slate-700 inline-flex items-center gap-1 transition"
          >
            <RefreshCw className={cn('w-3.5 h-3.5', warehouseLoading && 'animate-spin')} />
            <span>Làm mới kho ({warehouseStock.length})</span>
          </button>

          <button
            type="button"
            onClick={() => exportBOMSampleTemplate(mo.moCode)}
            className="px-2.5 py-1.5 rounded-lg border border-slate-200 bg-white hover:bg-slate-50 text-xs font-semibold text-slate-700 inline-flex items-center gap-1 transition"
            title="Tải file Excel BOM mẫu"
          >
            <FileSpreadsheet className="w-3.5 h-3.5 text-emerald-600" />
            <span>Tải BOM mẫu</span>
          </button>

          <button
            type="button"
            disabled={items.length === 0}
            onClick={() =>
              exportMOFeedbackToExcel(mo.moCode, items, warehouseStock, warehouseThresholds)
            }
            className="px-2.5 py-1.5 rounded-lg border border-emerald-200 bg-emerald-50 hover:bg-emerald-100 text-emerald-800 text-xs font-bold inline-flex items-center gap-1 disabled:opacity-50 transition"
          >
            <Download className="w-3.5 h-3.5" />
            <span>Xuất Excel đề xuất</span>
          </button>

          {canEdit && (
            <>
              <input
                ref={bomInputRef}
                type="file"
                accept=".xlsx,.xls,.csv"
                className="hidden"
                onChange={(e) => void handleImportBOMExcel(e)}
              />
              <button
                type="button"
                onClick={() => bomInputRef.current?.click()}
                className="px-2.5 py-1.5 rounded-lg border border-purple-200 bg-purple-50 hover:bg-purple-100 text-purple-800 text-xs font-bold inline-flex items-center gap-1 transition"
                title="Import BOM Excel để AI phân tích tồn kho & đề xuất thay thế"
              >
                <FileUp className="w-3.5 h-3.5" />
                <span>Import BOM (AI)</span>
              </button>

              <input
                ref={importInputRef}
                type="file"
                accept=".xlsx,.xls,.csv"
                className="hidden"
                onChange={(e) => void handleImportConfirmExcel(e)}
              />
              <button
                type="button"
                onClick={() => importInputRef.current?.click()}
                className="px-2.5 py-1.5 rounded-lg border border-indigo-200 bg-indigo-50 hover:bg-indigo-100 text-indigo-700 text-xs font-bold inline-flex items-center gap-1 transition"
              >
                <Upload className="w-3.5 h-3.5" />
                <span>Import xác nhận</span>
              </button>

              <button
                type="button"
                onClick={() => setShowAddForm((prev) => !prev)}
                className="px-3 py-1.5 rounded-lg bg-slate-900 hover:bg-slate-800 text-white text-xs font-bold inline-flex items-center gap-1 transition"
              >
                <Plus className="w-3.5 h-3.5" />
                <span>Thêm vật tư</span>
              </button>
            </>
          )}
        </div>
      </div>

      {/* Low Stock Warning on Material Feedback UI */}
      {lowStockWarnings.length > 0 && (
        <div className="p-3 bg-rose-50 border border-rose-200 rounded-xl text-xs text-rose-800 flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2 font-semibold">
            <AlertTriangle className="w-4 h-4 text-rose-600 shrink-0" />
            <span>
              Cảnh báo tồn kho thấp: Có <b>{lowStockWarnings.length} vật tư</b> trong LSX này đang thấp hơn ngưỡng tối thiểu hoặc không đủ số lượng cần trong kho!
            </span>
          </div>
          <button
            type="button"
            onClick={() => router.push('/warehouse?filter=alert')}
            className="px-2.5 py-1 rounded-lg bg-rose-600 hover:bg-rose-700 text-white font-bold text-[11px] inline-flex items-center gap-1"
          >
            <Warehouse className="w-3 h-3" />
            <span>Kiểm tra kho</span>
          </button>
        </div>
      )}

      {msg && (
        <div
          className={cn(
            'p-3 rounded-xl text-xs font-semibold border',
            msg.type === 'error'
              ? 'bg-rose-50 border-rose-200 text-rose-800'
              : 'bg-emerald-50 border-emerald-200 text-emerald-800'
          )}
        >
          {msg.text}
        </div>
      )}

      {/* Bảng AI phân tích BOM khi import Excel */}
      {bomAnalyzedItems.length > 0 && (
        <BOMAIImportPanel
          moCode={mo.moCode}
          fileName={bomFileName}
          items={bomAnalyzedItems}
          canEdit={canEdit}
          warehouseLoading={warehouseLoading}
          warehouseCount={warehouseStock.length}
          savingBatch={savingBomBatch}
          onChangeDecision={handleChangeBOMDecision}
          onSelectCandidate={handleSelectBOMCandidate}
          onReanalyze={handleReanalyzeBOM}
          onRefreshWarehouseAndReanalyze={() => void handleRefreshWarehouseAndReanalyze()}
          onExportProposalExcel={() => exportBOMAnalysisToExcel(mo.moCode, bomAnalyzedItems)}
          onTriggerImportConfirm={() => importInputRef.current?.click()}
          onSaveDecidedToMO={() => void handleSaveBomDecidedToMO()}
          onViewWarehouseCode={(code) =>
            router.push(`/warehouse?search=${encodeURIComponent(code)}`)
          }
          onClose={() => {
            setBomAnalyzedItems([]);
            setRawBomRows([]);
            setBomFileName('');
          }}
        />
      )}

      {/* Add Form */}
      {showAddForm && canEdit && (
        <form
          onSubmit={(e) => void handleAddRow(e)}
          className="p-4 rounded-xl bg-slate-50 border border-slate-200 space-y-3 text-xs"
        >
          <div className="font-bold text-slate-800">Thêm dòng Phản hồi vật tư mới</div>
          <div className="grid grid-cols-1 sm:grid-cols-3 lg:grid-cols-6 gap-2.5">
            <input
              type="text"
              required
              placeholder="Mã vật tư *"
              value={newCode}
              onChange={(e) => setNewCode(e.target.value)}
              className="py-1.5 px-2.5 border border-slate-300 rounded-lg bg-white font-mono"
            />
            <input
              type="text"
              required
              placeholder="Tên vật tư *"
              value={newName}
              onChange={(e) => setNewName(e.target.value)}
              className="py-1.5 px-2.5 border border-slate-300 rounded-lg bg-white sm:col-span-2"
            />
            <input
              type="text"
              placeholder="Quy cách (VD: 10x1500x6000)"
              value={newSpec}
              onChange={(e) => setNewSpec(e.target.value)}
              className="py-1.5 px-2.5 border border-slate-300 rounded-lg bg-white"
            />
            <input
              type="text"
              placeholder="Vật liệu (SS400, 5083...)"
              value={newGrade}
              onChange={(e) => setNewGrade(e.target.value)}
              className="py-1.5 px-2.5 border border-slate-300 rounded-lg bg-white"
            />
            <input
              type="number"
              step="0.1"
              placeholder="Dày (mm)"
              value={newThickness}
              onChange={(e) => setNewThickness(e.target.value)}
              className="py-1.5 px-2.5 border border-slate-300 rounded-lg bg-white"
            />
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-4 gap-2.5 items-center">
            <div className="flex items-center gap-1.5">
              <input
                type="number"
                min={1}
                value={newQty}
                onChange={(e) => setNewQty(Number(e.target.value))}
                className="w-20 py-1.5 px-2 border border-slate-300 rounded-lg bg-white font-bold"
              />
              <input
                type="text"
                value={newUnit}
                onChange={(e) => setNewUnit(e.target.value)}
                className="w-16 py-1.5 px-2 border border-slate-300 rounded-lg bg-white"
              />
            </div>
            <select
              value={newStatus}
              onChange={(e) => setNewStatus(e.target.value as MaterialFeedbackStatus)}
              className="py-1.5 px-2.5 border border-slate-300 rounded-lg bg-white font-semibold"
            >
              <option value="DU">Đủ</option>
              <option value="THIEU">Thiếu</option>
              <option value="DE_XUAT_THAY_THE">Đề xuất thay thế</option>
              <option value="CHO_MUA">Chờ mua</option>
            </select>
            <input
              type="text"
              placeholder="Ghi chú..."
              value={newNote}
              onChange={(e) => setNewNote(e.target.value)}
              className="py-1.5 px-2.5 border border-slate-300 rounded-lg bg-white sm:col-span-2"
            />
          </div>
          <div className="flex justify-end gap-2">
            <button
              type="button"
              onClick={() => setShowAddForm(false)}
              className="px-3 py-1.5 rounded-lg text-slate-600 hover:bg-slate-200 font-semibold"
            >
              Hủy
            </button>
            <button
              type="submit"
              className="px-3.5 py-1.5 rounded-lg bg-indigo-600 hover:bg-indigo-700 text-white font-bold"
            >
              Lưu dòng vật tư
            </button>
          </div>
        </form>
      )}

      {/* Table */}
      <div className="overflow-x-auto border border-slate-200 rounded-xl">
        <table className="w-full text-left text-xs border-collapse">
          <thead>
            <tr className="bg-slate-100/80 text-slate-600 font-bold border-b border-slate-200 text-[11px] uppercase">
              <th className="py-3 px-3">Vật tư &amp; Quy cách</th>
              <th className="py-3 px-2.5 text-center">SL cần</th>
              <th className="py-3 px-3">Tồn kho hiện tại</th>
              <th className="py-3 px-3">Trạng thái</th>
              <th className="py-3 px-3">Đề xuất thay thế (AI) &amp; Xác nhận</th>
              <th className="py-3 px-3 text-right">Thao tác</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100 text-slate-700">
            {items.map((item) => {
              const stockInfo = findWarehouseStockForMaterial(
                item.materialCode,
                item.specification || item.materialName,
                warehouseStock
              );
              const threshold = getWarehouseThreshold(item.materialCode, warehouseThresholds);
              const isLowStock =
                warehouseStock.length > 0 &&
                (stockInfo.totalQty < threshold || stockInfo.totalQty < item.requiredQty);
              const stMeta = FEEDBACK_STATUS_META[item.status];

              return (
                <tr key={item.id} className="hover:bg-slate-50/70">
                  <td className="py-3 px-3 max-w-xs">
                    <div className="font-mono font-bold text-slate-900">{item.materialCode}</div>
                    <div className="font-semibold text-slate-800">{item.materialName}</div>
                    <div className="text-[11px] text-slate-500">
                      {item.specification}
                      {item.materialGrade ? ` • Mác: ${item.materialGrade}` : ''}
                      {item.thickness ? ` • Dày: ${item.thickness}mm` : ''}
                    </div>
                  </td>

                  <td className="py-3 px-2.5 text-center whitespace-nowrap font-bold text-slate-900">
                    {item.requiredQty} {item.unit}
                  </td>

                  <td className="py-3 px-3 whitespace-nowrap">
                    {warehouseStock.length === 0 ? (
                      <span className="text-[11px] text-slate-400">Chưa có dữ liệu kho</span>
                    ) : (
                      <div className="space-y-1">
                        <div className="font-bold text-slate-900">
                          Tồn: <span className={isLowStock ? 'text-rose-600' : 'text-emerald-700'}>{stockInfo.totalQty}</span>
                          {stockInfo.totalWeight > 0 && (
                            <span className="text-slate-400 font-normal"> ({stockInfo.totalWeight} kg)</span>
                          )}
                        </div>
                        {stockInfo.warehouses.length > 0 && (
                          <div className="text-[10px] text-slate-500">
                            Kho: {stockInfo.warehouses.join(', ')}
                          </div>
                        )}
                        {isLowStock && (
                          <span className="inline-flex items-center gap-0.5 text-[10px] font-bold px-1.5 py-0.5 rounded bg-rose-100 text-rose-800 border border-rose-200">
                            <AlertTriangle className="w-2.5 h-2.5" />
                            <span>
                              {stockInfo.totalQty <= 0 ? 'Hết tồn kho' : `Dưới ngưỡng (${threshold})`}
                            </span>
                          </span>
                        )}
                      </div>
                    )}
                  </td>

                  <td className="py-3 px-3 whitespace-nowrap">
                    <select
                      disabled={!canEdit}
                      value={item.status}
                      onChange={(e) =>
                        void saveMaterialFeedbackItem({
                          id: item.id,
                          moId: mo.id,
                          status: e.target.value as MaterialFeedbackStatus,
                        })
                      }
                      className={cn(
                        'py-1 px-2 border rounded-lg text-xs font-bold outline-none',
                        stMeta.badgeClass
                      )}
                    >
                      <option value="DU">Đủ</option>
                      <option value="THIEU">Thiếu</option>
                      <option value="DE_XUAT_THAY_THE">Đề xuất thay thế</option>
                      <option value="CHO_MUA">Chờ mua</option>
                    </select>
                  </td>

                  <td className="py-3 px-3 max-w-sm">
                    {item.proposedSubstitute ? (
                      <div className="p-2 rounded-lg bg-amber-50/70 border border-amber-200 space-y-1">
                        <div className="flex flex-wrap items-center justify-between gap-1">
                          <span className="font-mono font-bold text-[11px] text-amber-900">
                            {item.proposedSubstitute.materialCode}
                          </span>
                          <span className="text-[10px] font-bold px-1.5 py-0.5 rounded bg-white border border-amber-300 text-amber-800">
                            Tồn kho: {item.proposedSubstitute.availableQty ?? 0} (
                            {item.proposedSubstitute.warehouse || 'Kho'})
                          </span>
                        </div>
                        <div className="text-[11px] text-slate-800 font-medium">
                          {item.proposedSubstitute.materialName}
                        </div>
                        <div className="text-[10px] text-slate-600">{item.proposedSubstitute.reason}</div>
                        <div className="flex flex-wrap items-center justify-between gap-1 pt-1 border-t border-amber-200/70">
                          <span
                            className={cn(
                              'text-[10px] font-bold px-1.5 py-0.5 rounded border',
                              item.confirmationStatus === 'DA_XAC_NHAN'
                                ? 'bg-emerald-100 text-emerald-800 border-emerald-300'
                                : item.confirmationStatus === 'TU_CHOI'
                                ? 'bg-rose-100 text-rose-800 border-rose-300'
                                : 'bg-slate-100 text-slate-700 border-slate-300'
                            )}
                          >
                            {item.confirmationStatus === 'DA_XAC_NHAN'
                              ? 'Đã xác nhận'
                              : item.confirmationStatus === 'TU_CHOI'
                              ? 'Từ chối'
                              : 'Chờ KT / KH xác nhận'}
                          </span>
                          {canEdit && item.confirmationStatus !== 'DA_XAC_NHAN' && (
                            <div className="flex items-center gap-1">
                              <button
                                type="button"
                                onClick={() =>
                                  void saveMaterialFeedbackItem({
                                    id: item.id,
                                    moId: mo.id,
                                    confirmationStatus: 'DA_XAC_NHAN',
                                    confirmedAt: new Date().toISOString(),
                                  })
                                }
                                className="p-0.5 text-emerald-700 hover:bg-emerald-100 rounded"
                                title="Xác nhận đồng ý thay thế"
                              >
                                <CheckCircle2 className="w-3.5 h-3.5" />
                              </button>
                              <button
                                type="button"
                                onClick={() =>
                                  void saveMaterialFeedbackItem({
                                    id: item.id,
                                    moId: mo.id,
                                    confirmationStatus: 'TU_CHOI',
                                    confirmedAt: new Date().toISOString(),
                                  })
                                }
                                className="p-0.5 text-rose-700 hover:bg-rose-100 rounded"
                                title="Từ chối đề xuất thay thế"
                              >
                                <XCircle className="w-3.5 h-3.5" />
                              </button>
                            </div>
                          )}
                        </div>
                      </div>
                    ) : (
                      <span className="text-[11px] text-slate-400">
                        {item.note || 'Chưa có đề xuất thay thế'}
                      </span>
                    )}
                  </td>

                  <td className="py-3 px-3 text-right whitespace-nowrap space-y-1">
                    {canEdit && (
                      <button
                        type="button"
                        onClick={() => handleOpenAISuggest(item)}
                        className="px-2 py-1 rounded bg-purple-50 hover:bg-purple-100 text-purple-800 border border-purple-200 text-[10px] font-bold inline-flex items-center gap-1 transition"
                        title="AI gợi ý vật tư thay thế từ tồn kho (chỉ đề xuất)"
                      >
                        <Sparkles className="w-3 h-3" />
                        <span>AI Gợi ý</span>
                      </button>
                    )}
                    <div className="flex items-center justify-end gap-1">
                      <button
                        type="button"
                        onClick={() =>
                          router.push(`/warehouse?search=${encodeURIComponent(item.materialCode)}`)
                        }
                        className="px-2 py-0.5 rounded bg-slate-100 hover:bg-slate-200 text-slate-700 text-[10px] font-semibold inline-flex items-center gap-1"
                      >
                        <Warehouse className="w-3 h-3" />
                        <span>Xem kho</span>
                      </button>
                      {canEdit && (
                        <button
                          type="button"
                          onClick={() => void deleteMaterialFeedbackItem(item.id)}
                          className="p-1 text-slate-400 hover:text-rose-600 rounded"
                          title="Xóa dòng"
                        >
                          <Trash2 className="w-3.5 h-3.5" />
                        </button>
                      )}
                    </div>
                  </td>
                </tr>
              );
            })}

            {items.length === 0 && (
              <tr>
                <td colSpan={6} className="py-6 text-center text-xs text-slate-400">
                  Chưa có dòng Phản hồi vật tư nào cho LSX này. Nhấn &ldquo;Thêm vật tư&rdquo; để bắt đầu.
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>

      {/* Modal AI Đề xuất vật tư thay thế (chỉ đề xuất, không tự quyết định) */}
      {aiModalItem && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/50 backdrop-blur-xs p-4">
          <div className="bg-white rounded-2xl shadow-2xl border border-slate-200 w-full max-w-2xl overflow-hidden">
            <div className="px-5 py-4 bg-slate-900 text-white flex items-center justify-between">
              <div className="flex items-center gap-2">
                <Sparkles className="w-4 h-4 text-amber-400" />
                <div>
                  <h3 className="text-sm font-bold">AI Đề Xuất Vật Tư Thay Thế</h3>
                  <p className="text-[11px] text-slate-300">
                    Cho: {aiModalItem.materialCode} • {aiModalItem.materialName} ({aiModalItem.specification})
                  </p>
                </div>
              </div>
              <button
                type="button"
                onClick={() => setAiModalItem(null)}
                className="text-slate-400 hover:text-white text-xs font-bold px-2 py-1"
              >
                Đóng
              </button>
            </div>

            <div className="p-5 space-y-3 max-h-[75vh] overflow-y-auto text-xs">
              <div className="p-3 rounded-xl bg-amber-50 border border-amber-200 text-amber-900 font-medium">
                Lưu ý: Hệ thống AI <b>chỉ đề xuất phương án</b> dựa trên quy cách, mác vật liệu, độ dày và tồn kho thực tế. Quyết định sử dụng vẫn phải được Kỹ thuật / Khách hàng xác nhận.
              </div>

              {warehouseStock.length === 0 ? (
                <div className="p-6 text-center text-slate-500">
                  Chưa có dữ liệu tồn kho từ Google Sheet. Hãy kiểm tra kết nối tại trang Quản lý kho (`/warehouse`).
                </div>
              ) : aiSuggestions.length === 0 ? (
                <div className="p-6 text-center text-slate-500">
                  Không tìm thấy vật tư thay thế có độ tương đồng quy cách phù hợp đang còn tồn trong kho.
                </div>
              ) : (
                <div className="space-y-2.5">
                  {aiSuggestions.map((cand, idx) => {
                    const candThreshold = getWarehouseThreshold(
                      cand.materialCode,
                      warehouseThresholds
                    );
                    const candLow = (cand.availableQty || 0) < candThreshold;

                    return (
                      <div
                        key={`${cand.materialCode}-${idx}`}
                        className="p-3.5 rounded-xl border border-slate-200 hover:border-purple-300 bg-slate-50/70 flex flex-col sm:flex-row sm:items-center justify-between gap-3"
                      >
                        <div className="space-y-1">
                          <div className="flex flex-wrap items-center gap-2">
                            <span className="font-mono font-black text-purple-900">
                              {cand.materialCode}
                            </span>
                            <span className="px-2 py-0.5 rounded-full bg-purple-100 text-purple-800 font-bold text-[10px]">
                              Phù hợp {cand.aiConfidence}%
                            </span>
                            <span
                              className={cn(
                                'px-2 py-0.5 rounded-full font-bold text-[10px] border',
                                candLow
                                  ? 'bg-rose-100 text-rose-800 border-rose-200'
                                  : 'bg-emerald-100 text-emerald-800 border-emerald-200'
                              )}
                            >
                              Tồn: {cand.availableQty} ({cand.warehouse})
                            </span>
                          </div>
                          <div className="font-bold text-slate-900">{cand.materialName}</div>
                          <div className="text-[11px] text-slate-600">{cand.reason}</div>
                        </div>

                        <button
                          type="button"
                          onClick={() => void handleSelectAISuggestion(aiModalItem, cand)}
                          className="px-3 py-1.5 rounded-lg bg-purple-600 hover:bg-purple-700 text-white font-bold shrink-0 transition"
                        >
                          Chọn làm đề xuất
                        </button>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
