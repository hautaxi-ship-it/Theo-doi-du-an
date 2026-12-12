'use client';

import { useState, useEffect, useCallback } from 'react';
import {
  BOMAnalyzedItem,
  BOMImportRow,
  BOMUserDecisionStatus,
  MaterialSubstituteProposal,
  WarehouseStockItem,
} from '@/types';
import { analyzeBOMAgainstWarehouse, formatPHVTPreviewText } from '@/lib/warehouse-utils';
import {
  BOMParsedWorkbookContext,
  BrowserFileSystemFileHandle,
  WritePHVTResult,
  parseBOMWorkbookForWriteback,
  pickBOMExcelFileWithHandle,
  supportsDirectFileWriteBack,
  writePHVTToOriginalWorkbook,
} from '@/lib/bom-excel-writeback';

interface SessionNotice {
  type: 'success' | 'error';
  text: string;
}

interface UseBOMWritebackSessionParams {
  warehouseStock: WarehouseStockItem[];
  warehouseLoading: boolean;
  refreshWarehouseStock: () => Promise<void> | void;
}

function defaultDecisionForRecommendation(item: BOMAnalyzedItem): BOMUserDecisionStatus {
  if (item.aiRecommendation === 'CO_SAN') return 'CHAP_NHAN_CO_SAN';
  if (item.aiRecommendation === 'DE_XUAT_TUONG_DUONG') return 'CHAP_NHAN_TUONG_DUONG';
  return 'CHUYEN_CHO_MUA';
}

export function useBOMWritebackSession({
  warehouseStock,
  warehouseLoading,
  refreshWarehouseStock,
}: UseBOMWritebackSessionParams) {
  const [workbookContext, setWorkbookContext] = useState<BOMParsedWorkbookContext | null>(null);
  const [rawBomRows, setRawBomRows] = useState<BOMImportRow[]>([]);
  const [bomFileName, setBomFileName] = useState<string>('');
  const [bomAnalyzedItems, setBomAnalyzedItems] = useState<BOMAnalyzedItem[]>([]);
  const [pendingReanalyze, setPendingReanalyze] = useState<boolean>(false);
  const [createBackup, setCreateBackup] = useState<boolean>(true);
  const [writingFile, setWritingFile] = useState<boolean>(false);
  const [writeResult, setWriteResult] = useState<WritePHVTResult | null>(null);
  const [notice, setNotice] = useState<SessionNotice | null>(null);
  const [directWriteSupported, setDirectWriteSupported] = useState<boolean>(false);

  useEffect(() => {
    setDirectWriteSupported(supportsDirectFileWriteBack());
  }, []);

  useEffect(() => {
    if (pendingReanalyze && !warehouseLoading && rawBomRows.length > 0) {
      setBomAnalyzedItems(analyzeBOMAgainstWarehouse(rawBomRows, warehouseStock));
      setPendingReanalyze(false);
    }
  }, [pendingReanalyze, warehouseLoading, rawBomRows, warehouseStock]);

  const loadWorkbookFile = useCallback(
    async (file: File, handle: BrowserFileSystemFileHandle | null = null) => {
      setNotice(null);
      setWriteResult(null);
      try {
        const ctx = await parseBOMWorkbookForWriteback(file, handle);
        if (ctx.rows.length === 0) {
          setNotice({
            type: 'error',
            text: `Không tìm thấy dòng vật tư hợp lệ trong sheet "${ctx.sheetName}" của file "${file.name}".`,
          });
          return false;
        }

        const analyzed = analyzeBOMAgainstWarehouse(ctx.rows, warehouseStock);
        setWorkbookContext(ctx);
        setRawBomRows(ctx.rows);
        setBomFileName(file.name);
        setBomAnalyzedItems(analyzed);

        const skipNote =
          ctx.skippedAssemblyCount > 0
            ? ` (đã bỏ qua ${ctx.skippedAssemblyCount} dòng cụm/tiêu đề trung gian)`
            : '';

        setNotice({
          type: 'success',
          text:
            warehouseStock.length > 0
              ? `Đã đọc ${analyzed.length} dòng BOM từ sheet "${ctx.sheetName}"${skipNote} và đối chiếu tồn kho Google Sheet. Vui lòng xem trước và xác nhận trước khi ghi cột PHVT.`
              : `Đã đọc ${analyzed.length} dòng BOM từ sheet "${ctx.sheetName}"${skipNote}. Chưa có dữ liệu tồn kho — hãy bấm "Tải kho & phân tích".`,
        });
        return true;
      } catch (err) {
        setNotice({
          type: 'error',
          text: err instanceof Error ? err.message : 'Lỗi đọc file Excel BOM.',
        });
        return false;
      }
    },
    [warehouseStock]
  );

  const pickDirectBOMFile = useCallback(async () => {
    setNotice(null);
    try {
      const picked = await pickBOMExcelFileWithHandle();
      if (!picked) return;
      await loadWorkbookFile(picked.file, picked.handle);
    } catch (err) {
      if (err instanceof DOMException && err.name === 'AbortError') return;
      setNotice({
        type: 'error',
        text: err instanceof Error ? err.message : 'Không thể mở hộp thoại chọn file gốc.',
      });
    }
  }, [loadWorkbookFile]);

  const selectCandidate = useCallback(
    (itemId: string, candidate: MaterialSubstituteProposal) => {
      setBomAnalyzedItems((prev) =>
        prev.map((row) => {
          if (row.id !== itemId) return row;
          const updated: BOMAnalyzedItem = {
            ...row,
            selectedSubstitute: candidate,
            phvtText: undefined,
          };
          return {
            ...updated,
            phvtText: formatPHVTPreviewText(updated),
          };
        })
      );
    },
    []
  );

  const changeDecision = useCallback(
    (
      itemId: string,
      decision: BOMUserDecisionStatus,
      substitute?: MaterialSubstituteProposal
    ) => {
      setBomAnalyzedItems((prev) =>
        prev.map((row) => {
          if (row.id !== itemId) return row;
          const updated: BOMAnalyzedItem = {
            ...row,
            userDecision: decision,
            selectedSubstitute: substitute ?? row.selectedSubstitute,
            phvtText: undefined,
          };
          return {
            ...updated,
            phvtText: formatPHVTPreviewText(updated),
          };
        })
      );
    },
    []
  );

  const changePhvtText = useCallback((itemId: string, text: string) => {
    setBomAnalyzedItems((prev) =>
      prev.map((row) => (row.id === itemId ? { ...row, phvtText: text } : row))
    );
  }, []);

  const confirmAllAI = useCallback(() => {
    setBomAnalyzedItems((prev) =>
      prev.map((row) => {
        const nextDecision =
          row.userDecision === 'CHUA_DUYET'
            ? defaultDecisionForRecommendation(row)
            : row.userDecision;
        const updated: BOMAnalyzedItem = {
          ...row,
          userDecision: nextDecision,
          phvtText: row.phvtText && row.phvtText.trim() ? row.phvtText : undefined,
        };
        return {
          ...updated,
          phvtText: formatPHVTPreviewText(updated),
        };
      })
    );
  }, []);

  const reanalyze = useCallback(() => {
    if (rawBomRows.length === 0) return;
    setBomAnalyzedItems(analyzeBOMAgainstWarehouse(rawBomRows, warehouseStock));
    setWriteResult(null);
  }, [rawBomRows, warehouseStock]);

  const refreshWarehouseAndReanalyze = useCallback(async () => {
    setPendingReanalyze(true);
    await refreshWarehouseStock();
  }, [refreshWarehouseStock]);

  const writeToOriginalFile = useCallback(async (): Promise<WritePHVTResult | null> => {
    if (!workbookContext || bomAnalyzedItems.length === 0) return null;

    // Xác nhận các dòng còn CHUA_DUYET theo phương án đang hiển thị khi người dùng bấm "Xác nhận và ghi vào file"
    const finalizedItems = bomAnalyzedItems.map((row) => {
      const nextDecision =
        row.userDecision === 'CHUA_DUYET'
          ? defaultDecisionForRecommendation(row)
          : row.userDecision;
      const updated: BOMAnalyzedItem = {
        ...row,
        userDecision: nextDecision,
      };
      return {
        ...updated,
        phvtText: formatPHVTPreviewText(updated),
      };
    });

    setBomAnalyzedItems(finalizedItems);
    setWritingFile(true);
    setWriteResult(null);

    try {
      const result = await writePHVTToOriginalWorkbook(workbookContext, finalizedItems, {
        createBackup,
      });
      setWriteResult(result);
      setNotice({
        type: result.success ? 'success' : 'error',
        text: result.message,
      });
      return result;
    } finally {
      setWritingFile(false);
    }
  }, [workbookContext, bomAnalyzedItems, createBackup]);

  const downloadFallback = useCallback(() => {
    if (!writeResult?.fallbackBlob) return;
    const url = URL.createObjectURL(writeResult.fallbackBlob);
    const a = document.createElement('a');
    a.href = url;
    a.download = writeResult.outputFileName || 'BOM_PHVT.xlsx';
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    setTimeout(() => URL.revokeObjectURL(url), 5000);
  }, [writeResult]);

  const resetSession = useCallback(() => {
    setWorkbookContext(null);
    setRawBomRows([]);
    setBomFileName('');
    setBomAnalyzedItems([]);
    setWriteResult(null);
    setNotice(null);
  }, []);

  return {
    workbookContext,
    rawBomRows,
    bomFileName,
    bomAnalyzedItems,
    setBomAnalyzedItems,
    createBackup,
    setCreateBackup,
    writingFile,
    writeResult,
    notice,
    setNotice,
    directWriteSupported,
    loadWorkbookFile,
    pickDirectBOMFile,
    selectCandidate,
    changeDecision,
    changePhvtText,
    confirmAllAI,
    reanalyze,
    refreshWarehouseAndReanalyze,
    writeToOriginalFile,
    downloadFallback,
    resetSession,
  };
}
