'use client';

import React, { useMemo, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import { useApp } from '@/context/AppContext';
import { useAuth } from '@/context/AuthContext';
import { useBOMWritebackSession } from '@/hooks/useBOMWritebackSession';
import { BOMAIImportPanel } from '@/components/manufacturing/BOMAIImportPanel';
import { exportTBNN81910SampleTemplate } from '@/lib/bom-excel-writeback';
import { exportBOMAnalysisToExcel, parseMOFeedbackImportExcel } from '@/lib/warehouse-utils';
import { MOMaterialFeedbackItem, MaterialFeedbackStatus } from '@/types';
import { cn } from '@/lib/utils';
import {
  FileSpreadsheet,
  Upload,
  Download,
  RefreshCw,
  Warehouse,
  Sparkles,
  CheckCircle2,
  AlertTriangle,
  HardDriveUpload,
} from 'lucide-react';

export const BOMWritebackWorkspace: React.FC = () => {
  const router = useRouter();
  const {
    warehouseStock,
    warehouseLoading,
    warehouseError,
    refreshWarehouseStock,
    manufacturingOrders,
    saveMaterialFeedbackBatch,
  } = useApp();
  const { userProfile } = useAuth();

  const canEdit = userProfile?.role !== 'VIEWER';
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const confirmImportRef = useRef<HTMLInputElement | null>(null);

  const [selectedMoId, setSelectedMoId] = useState<string>('');
  const [savingToMo, setSavingToMo] = useState<boolean>(false);

  const session = useBOMWritebackSession({
    warehouseStock,
    warehouseLoading,
    refreshWarehouseStock,
  });

  const activeMOs = useMemo(
    () => manufacturingOrders.filter((m) => m.status !== 'HOAN_THANH'),
    [manufacturingOrders]
  );

  const selectedMo = useMemo(
    () => manufacturingOrders.find((m) => m.id === selectedMoId) || null,
    [manufacturingOrders, selectedMoId]
  );

  const handleStandardFileChange = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    await session.loadWorkbookFile(file, null);
  };

  const handleImportConfirmExcel = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    try {
      const parsedRows = await parseMOFeedbackImportExcel(file);
      if (parsedRows.length === 0) {
        session.setNotice({
          type: 'error',
          text: 'File xác nhận không có dòng hợp lệ (cần cột ID_DONG hoặc MA_VT và KET_QUA_XAC_NHAN).',
        });
        return;
      }

      let updated = 0;
      session.setBomAnalyzedItems((prev) =>
        prev.map((row) => {
          const matched = parsedRows.find(
            (r) =>
              (r.rowId && r.rowId === row.id) ||
              (r.materialCode &&
                r.materialCode.trim().toUpperCase() === row.materialCode.trim().toUpperCase())
          );
          if (!matched) return row;
          updated += 1;
          return {
            ...row,
            confirmationStatus: matched.confirmationStatus,
            confirmedBy: matched.confirmedBy,
            confirmationNote: matched.confirmationNote,
          };
        })
      );

      session.setNotice({
        type: 'success',
        text: `Đã cập nhật kết quả xác nhận từ "${file.name}" cho ${updated} dòng BOM.`,
      });
    } catch (err) {
      session.setNotice({
        type: 'error',
        text: err instanceof Error ? err.message : 'Lỗi đọc file xác nhận.',
      });
    }
  };

  const handleSaveToSelectedMO = async () => {
    if (!selectedMo) {
      session.setNotice({
        type: 'error',
        text: 'Vui lòng chọn Lệnh sản xuất (LSX) nếu muốn lưu dòng đã duyệt vào hệ thống.',
      });
      return;
    }

    const decidedRows = session.bomAnalyzedItems.filter((r) => r.userDecision !== 'CHUA_DUYET');
    if (decidedRows.length === 0) {
      session.setNotice({
        type: 'error',
        text: 'Chưa có dòng nào được xác nhận phương án để lưu vào LSX.',
      });
      return;
    }

    setSavingToMo(true);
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
        note: row.phvtText || row.note || row.aiReason,
      };
    });

    const res = await saveMaterialFeedbackBatch(selectedMo.id, payloads);
    setSavingToMo(false);

    if (!res.success) {
      session.setNotice({ type: 'error', text: res.error || 'Không thể lưu vào LSX.' });
      return;
    }

    session.setNotice({
      type: 'success',
      text: `Đã lưu ${res.savedCount} dòng phản hồi vật tư vào LSX ${selectedMo.moCode}.`,
    });
  };

  return (
    <div className="space-y-4">
      <input
        ref={fileInputRef}
        type="file"
        accept=".xlsx,.xlsm,.xls"
        className="hidden"
        onChange={(e) => void handleStandardFileChange(e)}
      />
      <input
        ref={confirmImportRef}
        type="file"
        accept=".xlsx,.xls"
        className="hidden"
        onChange={(e) => void handleImportConfirmExcel(e)}
      />

      {/* Upload & Control Card */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-sm p-5 space-y-4">
        <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-4">
          <div className="space-y-1">
            <div className="flex flex-wrap items-center gap-2">
              <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full bg-indigo-600 text-white text-xs font-bold">
                <Sparkles className="w-3.5 h-3.5" />
                <span>Import BOM (TBNN.819-10) &amp; Phản Hồi Vật Tư Tự Động</span>
              </span>
              <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full bg-slate-100 text-slate-700 text-xs font-semibold">
                <Warehouse className="w-3.5 h-3.5 text-indigo-600" />
                <span>Tồn kho Google Sheet: {warehouseStock.length.toLocaleString('vi-VN')} dòng</span>
              </span>
            </div>
            <p className="text-xs text-slate-500">
              Đọc tự động sheet chính (mẫu TBNN.819-10 / QT.KTCN.KTSP/05-BM04), đối chiếu tồn kho Google Sheet
              (Có sẵn / Đề xuất tương đương chênh lệch ≤ 0.5mm tối đa 3 gợi ý / Chờ mua) và ghi trực tiếp vào cột <b>PHVT</b> của file Excel gốc.
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-2 shrink-0">
            <button
              type="button"
              disabled={warehouseLoading}
              onClick={() => void refreshWarehouseStock()}
              className="px-3 py-2 rounded-xl border border-slate-200 bg-slate-50 hover:bg-slate-100 text-slate-700 text-xs font-semibold inline-flex items-center gap-1.5 transition"
            >
              <RefreshCw className={cn('w-3.5 h-3.5', warehouseLoading && 'animate-spin')} />
              <span>Làm mới kho</span>
            </button>

            <button
              type="button"
              onClick={() => exportTBNN81910SampleTemplate()}
              className="px-3 py-2 rounded-xl border border-slate-200 bg-white hover:bg-slate-50 text-slate-700 text-xs font-semibold inline-flex items-center gap-1.5 transition"
            >
              <Download className="w-3.5 h-3.5" />
              <span>Tải mẫu TBNN.819-10</span>
            </button>

            {session.directWriteSupported && (
              <button
                type="button"
                onClick={() => void session.pickDirectBOMFile()}
                className="px-4 py-2 rounded-xl bg-indigo-600 hover:bg-indigo-700 text-white text-xs font-bold inline-flex items-center gap-1.5 shadow-sm transition"
                title="Chọn trực tiếp file Excel trên máy để hỗ trợ ghi đè vào cột PHVT file gốc"
              >
                <HardDriveUpload className="w-4 h-4" />
                <span>Chọn file Excel BOM (Ghi trực tiếp gốc)</span>
              </button>
            )}

            <button
              type="button"
              onClick={() => fileInputRef.current?.click()}
              className={cn(
                'px-3.5 py-2 rounded-xl text-xs font-bold inline-flex items-center gap-1.5 transition',
                session.directWriteSupported
                  ? 'border border-indigo-200 bg-indigo-50 hover:bg-indigo-100 text-indigo-700'
                  : 'bg-indigo-600 hover:bg-indigo-700 text-white shadow-sm'
              )}
            >
              <Upload className="w-4 h-4" />
              <span>{session.directWriteSupported ? 'Hoặc chọn file (Tải về)' : 'Upload file Excel BOM'}</span>
            </button>
          </div>
        </div>

        {/* Optional LSX Link Selector */}
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 pt-3 border-t border-slate-100 text-xs">
          <div className="flex flex-wrap items-center gap-2">
            <label className="font-bold text-slate-700">Liên kết LSX (tùy chọn để lưu Firestore):</label>
            <select
              value={selectedMoId}
              onChange={(e) => setSelectedMoId(e.target.value)}
              className="py-1.5 px-2.5 border border-slate-200 rounded-lg bg-slate-50 text-xs font-semibold text-slate-800 outline-none focus:ring-2 focus:ring-indigo-500 min-w-[240px]"
            >
              <option value="">-- Chỉ đối chiếu &amp; ghi file BOM Excel --</option>
              {activeMOs.map((mo) => (
                <option key={mo.id} value={mo.id}>
                  {mo.moCode} — {mo.factory} ({mo.productLine || 'LSX'})
                </option>
              ))}
            </select>
          </div>

          {warehouseError && (
            <div className="text-rose-600 font-semibold flex items-center gap-1.5">
              <AlertTriangle className="w-3.5 h-3.5 shrink-0" />
              <span>Cảnh báo kho Sheet: {warehouseError}</span>
            </div>
          )}
        </div>
      </div>

      {session.notice && (
        <div
          className={cn(
            'p-3.5 rounded-xl border text-xs font-semibold flex items-start gap-2',
            session.notice.type === 'error'
              ? 'bg-rose-50 border-rose-200 text-rose-800'
              : 'bg-emerald-50 border-emerald-200 text-emerald-800'
          )}
        >
          {session.notice.type === 'error' ? (
            <AlertTriangle className="w-4 h-4 text-rose-600 shrink-0 mt-0.5" />
          ) : (
            <CheckCircle2 className="w-4 h-4 text-emerald-600 shrink-0 mt-0.5" />
          )}
          <span>{session.notice.text}</span>
        </div>
      )}

      {/* Analyzed Preview & Writeback Panel */}
      {session.bomAnalyzedItems.length > 0 ? (
        <BOMAIImportPanel
          moCode={selectedMo?.moCode}
          fileName={session.bomFileName}
          items={session.bomAnalyzedItems}
          canEdit={canEdit}
          warehouseLoading={warehouseLoading}
          warehouseCount={warehouseStock.length}
          savingBatch={savingToMo}
          workbookContext={session.workbookContext}
          createBackup={session.createBackup}
          onToggleCreateBackup={session.setCreateBackup}
          onChangePhvtText={session.changePhvtText}
          onConfirmAllAI={session.confirmAllAI}
          onWriteToOriginalFile={() => void session.writeToOriginalFile()}
          writingFile={session.writingFile}
          writeResult={session.writeResult}
          onDownloadFallback={session.downloadFallback}
          onChangeDecision={session.changeDecision}
          onSelectCandidate={session.selectCandidate}
          onReanalyze={session.reanalyze}
          onRefreshWarehouseAndReanalyze={() => void session.refreshWarehouseAndReanalyze()}
          onExportProposalExcel={() =>
            exportBOMAnalysisToExcel(selectedMo?.moCode || 'BOM', session.bomAnalyzedItems)
          }
          onTriggerImportConfirm={() => confirmImportRef.current?.click()}
          onSaveDecidedToMO={selectedMo ? () => void handleSaveToSelectedMO() : undefined}
          onViewWarehouseCode={(code) =>
            router.push(`/warehouse?search=${encodeURIComponent(code)}`)
          }
          onClose={session.resetSession}
        />
      ) : (
        <div className="bg-white rounded-2xl border border-dashed border-slate-300 p-10 text-center space-y-3">
          <FileSpreadsheet className="w-10 h-10 text-indigo-500 mx-auto" />
          <div className="space-y-1">
            <h3 className="text-sm font-bold text-slate-800">
              Chưa có file BOM nào được nạp
            </h3>
            <p className="text-xs text-slate-500 max-w-xl mx-auto">
              Nhấn <b>&quot;Chọn file Excel BOM (Ghi trực tiếp gốc)&quot;</b> để mở file định mức vật tư chuẩn <b>TBNN.819-10</b>.
              Hệ thống sẽ đối chiếu tồn kho Google Sheet, hiển thị bảng xem trước phản hồi và ghi thẳng vào cột <b>PHVT</b> trên file gốc (kèm tạo bản sao lưu trước khi ghi đè).
            </p>
          </div>
        </div>
      )}
    </div>
  );
};
