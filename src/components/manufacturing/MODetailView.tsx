'use client';

import React, { useState, useEffect, useRef } from 'react';
import { useApp } from '@/context/AppContext';
import { useAuth } from '@/context/AuthContext';
import {
  MO_DETAIL_PHASE_META,
  MO_TYPE_LABELS,
  MOType,
  ManufacturingOrder,
  MOAttachment,
  MOMilestoneKey,
  PRODUCT_LINE_LABELS,
  ProductLineCode,
} from '@/types';
import { getMOProgressSnapshot, getMOProgressPermissions } from '@/lib/mo-utils';
import { formatDateVN, cn } from '@/lib/utils';
import { RequestMOAdjustmentModal } from './RequestMOAdjustmentModal';
import { MOMaterialFeedbackSection } from './MOMaterialFeedbackSection';
import {
  ArrowLeft,
  Factory as FactoryIcon,
  ExternalLink,
  ArrowLeftRight,
  FileEdit,
  CheckCircle2,
  Lock,
  AlertCircle,
  AlertTriangle,
  FileText,
  PackageCheck,
  Truck,
  PlayCircle,
  Cog,
  Save,
  Paperclip,
  Download,
  Trash2,
  FileSpreadsheet,
  Image as ImageIcon,
  History,
  MessageSquareText,
} from 'lucide-react';

interface MODetailViewProps {
  moId: string;
  onOpenCreateIO: (poId: string, moId: string) => void;
  onBack?: () => void;
  onOpenPO?: (poId: string) => void;
}

function formatFileSize(bytes?: number): string {
  if (!bytes || bytes <= 0) return '';
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${Math.round(bytes / 1024)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

function renderAttachmentIcon(att: MOAttachment) {
  const lower = att.fileName.toLowerCase();
  if (lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.webp') || lower.endsWith('.gif')) {
    return <ImageIcon className="w-3.5 h-3.5 text-sky-600 shrink-0" />;
  }
  if (lower.endsWith('.xls') || lower.endsWith('.xlsx') || lower.endsWith('.csv')) {
    return <FileSpreadsheet className="w-3.5 h-3.5 text-emerald-600 shrink-0" />;
  }
  return <FileText className="w-3.5 h-3.5 text-rose-600 shrink-0" />;
}

interface MilestoneRowProps {
  milestoneKey: MOMilestoneKey;
  label: string;
  subtitle: string;
  weightLabel?: string;
  value: number;
  draftValue: number;
  onDraftChange: (val: number) => void;
  savedNote: string;
  draftNote: string;
  onNoteChange: (val: string) => void;
  attachments: MOAttachment[];
  onUploadFile: (file: File) => Promise<void>;
  onRemoveAttachment: (attachmentId: string) => Promise<void>;
  onSave: () => Promise<void>;
  canEdit: boolean;
  isSaving: boolean;
  isUploading: boolean;
  barColorClass: string;
  icon: React.ReactNode;
}

const MilestoneProgressRow: React.FC<MilestoneRowProps> = ({
  label,
  subtitle,
  weightLabel,
  value,
  draftValue,
  onDraftChange,
  savedNote,
  draftNote,
  onNoteChange,
  attachments,
  onUploadFile,
  onRemoveAttachment,
  onSave,
  canEdit,
  isSaving,
  isUploading,
  barColorClass,
  icon,
}) => {
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const isDirty = draftValue !== value || draftNote.trim() !== savedNote.trim();

  const handleFileChange = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    await onUploadFile(file);
  };

  return (
    <div className="p-4 rounded-xl border border-slate-200 bg-slate-50/50 space-y-3">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2">
        <div className="flex items-start gap-2.5">
          <div className="w-8 h-8 rounded-lg bg-white border border-slate-200 flex items-center justify-center shrink-0 mt-0.5">
            {icon}
          </div>
          <div>
            <div className="flex flex-wrap items-center gap-2">
              <span className="text-xs font-bold text-slate-900">{label}</span>
              {weightLabel && (
                <span className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-slate-200/80 text-slate-700">
                  {weightLabel}
                </span>
              )}
            </div>
            <p className="text-[11px] text-slate-500 mt-0.5">{subtitle}</p>
          </div>
        </div>

        <div className="text-right shrink-0">
          <span className="text-base font-black text-slate-900">{value}%</span>
        </div>
      </div>

      {/* Thanh progress riêng biệt */}
      <div className="w-full bg-slate-200/80 rounded-full h-2.5 overflow-hidden">
        <div
          className={cn('h-2.5 rounded-full transition-all duration-300', barColorClass)}
          style={{ width: `${value}%` }}
        />
      </div>

      {/* Ô nhập ghi chú ngắn (tối đa 500 ký tự) */}
      <div className="space-y-1">
        <div className="flex items-center justify-between text-[11px]">
          <span className="font-semibold text-slate-600 flex items-center gap-1">
            <MessageSquareText className="w-3 h-3 text-slate-400" />
            <span>Ghi chú mốc tiến độ</span>
          </span>
          <span className={cn('text-[10px]', draftNote.length >= 480 ? 'text-amber-600 font-bold' : 'text-slate-400')}>
            {draftNote.length}/500 ký tự
          </span>
        </div>
        <textarea
          rows={2}
          maxLength={500}
          disabled={!canEdit || isSaving}
          value={draftNote}
          onChange={(e) => onNoteChange(e.target.value.slice(0, 500))}
          placeholder={
            canEdit
              ? 'Nhập ghi chú ngắn về tình trạng hồ sơ, vật tư hoặc tiến độ chuyền (tối đa 500 ký tự)...'
              : 'Chỉ người có quyền cập nhật mới có thể nhập ghi chú'
          }
          className="w-full py-1.5 px-2.5 border border-slate-200 rounded-lg text-xs bg-white disabled:bg-slate-100 disabled:text-slate-500 focus:ring-2 focus:ring-amber-500/20 focus:border-amber-500 outline-none resize-none"
        />
      </div>

      {/* Điều khiển cập nhật phần trăm + Đính kèm file */}
      <div className="flex flex-wrap items-center justify-between gap-2 pt-1">
        <div className="flex flex-wrap items-center gap-1.5">
          {[0, 25, 50, 75, 100].map((preset) => (
            <button
              key={preset}
              type="button"
              disabled={!canEdit || isSaving}
              onClick={() => onDraftChange(preset)}
              className={cn(
                'px-2 py-1 rounded text-[11px] font-semibold border transition',
                draftValue === preset
                  ? 'bg-slate-800 text-white border-slate-800'
                  : 'bg-white text-slate-600 border-slate-200 hover:bg-slate-100',
                (!canEdit || isSaving) && 'opacity-50 cursor-not-allowed'
              )}
            >
              {preset}%
            </button>
          ))}

          <input
            ref={fileInputRef}
            type="file"
            accept=".pdf,.xls,.xlsx,.csv,.png,.jpg,.jpeg,.webp,.gif,image/*,application/pdf,application/vnd.ms-excel,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            className="hidden"
            onChange={(e) => void handleFileChange(e)}
          />
          <button
            type="button"
            disabled={!canEdit || isUploading}
            onClick={() => fileInputRef.current?.click()}
            className={cn(
              'px-2.5 py-1 rounded text-[11px] font-bold border inline-flex items-center gap-1 transition',
              canEdit
                ? 'bg-indigo-50 hover:bg-indigo-100 text-indigo-700 border-indigo-200'
                : 'bg-slate-100 text-slate-400 border-slate-200 cursor-not-allowed'
            )}
            title="Upload file PDF, Excel (.xls, .xlsx) hoặc hình ảnh"
          >
            <Paperclip className="w-3 h-3" />
            <span>{isUploading ? 'Đang tải...' : 'Đính kèm'}</span>
          </button>
        </div>

        <div className="flex items-center gap-2">
          <div className="flex items-center gap-1">
            <input
              type="number"
              min={0}
              max={100}
              disabled={!canEdit || isSaving}
              value={draftValue}
              onChange={(e) => {
                const n = Math.min(100, Math.max(0, Number(e.target.value) || 0));
                onDraftChange(n);
              }}
              className="w-16 py-1 px-2 border border-slate-300 rounded-lg text-xs font-bold text-center bg-white disabled:bg-slate-100 disabled:text-slate-400 focus:ring-2 focus:ring-amber-500/20 outline-none"
            />
            <span className="text-xs font-bold text-slate-500">%</span>
          </div>

          <button
            type="button"
            disabled={!canEdit || isSaving}
            onClick={() => void onSave()}
            className={cn(
              'px-3 py-1.5 rounded-lg text-xs font-bold inline-flex items-center gap-1.5 transition',
              canEdit
                ? isDirty
                  ? 'bg-amber-600 hover:bg-amber-700 text-white shadow-xs'
                  : 'bg-slate-800 hover:bg-slate-900 text-white'
                : 'bg-slate-200 text-slate-400 cursor-not-allowed'
            )}
          >
            <Save className="w-3.5 h-3.5" />
            <span>{isSaving ? 'Đang lưu...' : 'Cập nhật'}</span>
          </button>
        </div>
      </div>

      {/* Danh sách tệp đính kèm */}
      {attachments.length > 0 && (
        <div className="pt-2 border-t border-slate-200/80 space-y-1.5">
          <div className="text-[11px] font-bold text-slate-600">
            Tệp đã đính kèm ({attachments.length})
          </div>
          <div className="space-y-1.5">
            {attachments.map((att) => (
              <div
                key={att.id}
                className="flex flex-wrap items-center justify-between gap-2 bg-white border border-slate-200 rounded-lg px-2.5 py-1.5 text-[11px]"
              >
                <div className="flex items-center gap-2 min-w-0">
                  {renderAttachmentIcon(att)}
                  <div className="min-w-0">
                    <div className="font-semibold text-slate-800 truncate max-w-[240px]">
                      {att.fileName}
                    </div>
                    <div className="text-[10px] text-slate-400">
                      {att.uploadedByName} • {new Date(att.uploadedAt).toLocaleString('vi-VN')}
                      {att.fileSize ? ` • ${formatFileSize(att.fileSize)}` : ''}
                    </div>
                  </div>
                </div>

                <div className="flex items-center gap-1.5 shrink-0">
                  <a
                    href={att.url}
                    target="_blank"
                    rel="noopener noreferrer"
                    download={att.fileName}
                    className="inline-flex items-center gap-1 px-2 py-0.5 rounded bg-slate-100 hover:bg-slate-200 text-slate-700 font-semibold transition"
                    title="Xem hoặc tải file xuống"
                  >
                    <Download className="w-3 h-3" />
                    <span>Xem / Tải</span>
                  </a>
                  {canEdit && (
                    <button
                      type="button"
                      onClick={() => void onRemoveAttachment(att.id)}
                      className="p-1 rounded text-slate-400 hover:text-rose-600 hover:bg-rose-50 transition"
                      title="Xóa file đính kèm"
                    >
                      <Trash2 className="w-3.5 h-3.5" />
                    </button>
                  )}
                </div>
              </div>
            ))}
          </div>
        </div>
      )}
    </div>
  );
};

export const MODetailView: React.FC<MODetailViewProps> = ({
  moId,
  onOpenCreateIO,
  onBack,
  onOpenPO,
}) => {
  const {
    manufacturingOrders,
    internalOrders,
    updateMODetailedProgress,
    uploadMOMilestoneAttachment,
    removeMOMilestoneAttachment,
    setActiveView,
    setSelectedOrderId,
  } = useApp();
  const { userProfile } = useAuth();

  const mo: ManufacturingOrder | undefined =
    manufacturingOrders.find((m) => m.id === moId) || manufacturingOrders[0];

  const snapshot = getMOProgressSnapshot(mo);
  const details = mo?.milestoneDetails || {};

  const [techDocsDraft, setTechDocsDraft] = useState<number>(snapshot.preparationProgress.technicalDocsProgress);
  const [matFeedbackDraft, setMatFeedbackDraft] = useState<number>(
    snapshot.preparationProgress.materialFeedbackProgress
  );
  const [matArrivalDraft, setMatArrivalDraft] = useState<number>(
    snapshot.executionProgress.materialArrivalProgress
  );
  const [prodStartDraft, setProdStartDraft] = useState<number>(
    snapshot.executionProgress.productionStartProgress
  );
  const [prodDraft, setProdDraft] = useState<number>(snapshot.executionProgress.productionProgress);

  const [techDocsNoteDraft, setTechDocsNoteDraft] = useState<string>(details.technicalDocsProgress?.note || '');
  const [matFeedbackNoteDraft, setMatFeedbackNoteDraft] = useState<string>(
    details.materialFeedbackProgress?.note || ''
  );
  const [matArrivalNoteDraft, setMatArrivalNoteDraft] = useState<string>(
    details.materialArrivalProgress?.note || ''
  );
  const [prodStartNoteDraft, setProdStartNoteDraft] = useState<string>(
    details.productionStartProgress?.note || ''
  );
  const [prodNoteDraft, setProdNoteDraft] = useState<string>(details.productionProgress?.note || '');

  const [savingKey, setSavingKey] = useState<string | null>(null);
  const [uploadingKey, setUploadingKey] = useState<MOMilestoneKey | null>(null);
  const [feedbackError, setFeedbackError] = useState<string>('');
  const [feedbackSuccess, setFeedbackSuccess] = useState<string>('');
  const [isAdjustModalOpen, setIsAdjustModalOpen] = useState<boolean>(false);

  useEffect(() => {
    if (!mo) return;
    const snap = getMOProgressSnapshot(mo);
    const md = mo.milestoneDetails || {};
    setTechDocsDraft(snap.preparationProgress.technicalDocsProgress);
    setMatFeedbackDraft(snap.preparationProgress.materialFeedbackProgress);
    setMatArrivalDraft(snap.executionProgress.materialArrivalProgress);
    setProdStartDraft(snap.executionProgress.productionStartProgress);
    setProdDraft(snap.executionProgress.productionProgress);
    setTechDocsNoteDraft(md.technicalDocsProgress?.note || '');
    setMatFeedbackNoteDraft(md.materialFeedbackProgress?.note || '');
    setMatArrivalNoteDraft(md.materialArrivalProgress?.note || '');
    setProdStartNoteDraft(md.productionStartProgress?.note || '');
    setProdNoteDraft(md.productionProgress?.note || '');
  }, [mo]);

  if (!mo) {
    return (
      <div className="p-8 text-center max-w-2xl mx-auto">
        <p className="text-sm text-slate-500 mb-3">Không tìm thấy Lệnh sản xuất nào.</p>
        <button
          type="button"
          onClick={() => setActiveView('manufacturing')}
          className="px-4 py-2 bg-slate-900 text-white rounded-xl text-xs font-bold"
        >
          Quay lại Danh sách LSX
        </button>
      </div>
    );
  }

  const perms = getMOProgressPermissions(mo, internalOrders, userProfile);
  const moType: MOType = mo.moType || mo.type || 'L';
  const typeMeta = MO_TYPE_LABELS[moType];
  const lineCode = (mo.productLineCode || mo.productLine) as ProductLineCode | undefined;
  const lineLabel = lineCode && PRODUCT_LINE_LABELS[lineCode] ? PRODUCT_LINE_LABELS[lineCode] : '';
  const phaseMeta = MO_DETAIL_PHASE_META[snapshot.phaseStatus];

  const handleSaveMilestone = async (
    key: string,
    payload: Parameters<typeof updateMODetailedProgress>[1],
    label: string
  ) => {
    setFeedbackError('');
    setFeedbackSuccess('');
    setSavingKey(key);
    try {
      const res = await updateMODetailedProgress(mo.id, payload);
      if (!res.success) {
        setFeedbackError(res.error || 'Không thể cập nhật mốc tiến độ.');
      } else {
        setFeedbackSuccess(`Đã cập nhật "${label}" thành công.`);
      }
    } finally {
      setSavingKey(null);
    }
  };

  const handleUploadAttachment = async (
    milestoneKey: MOMilestoneKey,
    file: File,
    noteDraft: string
  ) => {
    setFeedbackError('');
    setFeedbackSuccess('');
    setUploadingKey(milestoneKey);
    try {
      const res = await uploadMOMilestoneAttachment(mo.id, milestoneKey, file, noteDraft);
      if (!res.success) {
        setFeedbackError(res.error || 'Không thể tải tệp đính kèm lên.');
      } else {
        setFeedbackSuccess(`Đã đính kèm tệp "${file.name}" thành công.`);
      }
    } finally {
      setUploadingKey(null);
    }
  };

  const handleRemoveAttachment = async (milestoneKey: MOMilestoneKey, attachmentId: string) => {
    setFeedbackError('');
    setFeedbackSuccess('');
    const res = await removeMOMilestoneAttachment(mo.id, milestoneKey, attachmentId);
    if (!res.success) {
      setFeedbackError(res.error || 'Không thể xóa tệp đính kèm.');
    } else {
      setFeedbackSuccess('Đã xóa tệp đính kèm.');
    }
  };

  const progressHistory = mo.progressHistory || [];

  return (
    <div className="p-6 space-y-6 max-w-6xl mx-auto">
      {/* Top Breadcrumb & Actions */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <button
          type="button"
          onClick={() => {
            if (onBack) onBack();
            else setActiveView('manufacturing');
          }}
          className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-white border border-slate-200 hover:bg-slate-50 text-xs font-bold text-slate-700 transition"
        >
          <ArrowLeft className="w-4 h-4" />
          <span>Quay lại Danh sách LSX</span>
        </button>

        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={() => {
              const poId = mo.poId || mo.orderId;
              if (onOpenPO) {
                onOpenPO(poId);
              } else {
                setSelectedOrderId(poId);
                setActiveView('order-detail');
              }
            }}
            className="px-3 py-1.5 rounded-lg bg-blue-50 hover:bg-blue-100 text-blue-700 border border-blue-200 text-xs font-bold inline-flex items-center gap-1.5 transition"
          >
            <span>Xem PO: {mo.orderCode}</span>
            <ExternalLink className="w-3.5 h-3.5" />
          </button>

          <button
            type="button"
            onClick={() => onOpenCreateIO(mo.poId || mo.orderId, mo.id)}
            className="px-3 py-1.5 rounded-lg bg-indigo-50 hover:bg-indigo-100 text-indigo-700 border border-indigo-200 text-xs font-bold inline-flex items-center gap-1.5 transition"
          >
            <ArrowLeftRight className="w-3.5 h-3.5" />
            <span>+ Tạo IO từ LSX</span>
          </button>

          <button
            type="button"
            onClick={() => setIsAdjustModalOpen(true)}
            className="px-3 py-1.5 rounded-lg bg-amber-600 hover:bg-amber-700 text-white text-xs font-bold inline-flex items-center gap-1.5 transition shadow-xs"
          >
            <FileEdit className="w-3.5 h-3.5" />
            <span>Yêu cầu điều chỉnh</span>
          </button>
        </div>
      </div>

      {/* Feedback messages */}
      {feedbackError && (
        <div className="p-3.5 bg-rose-50 border border-rose-200 rounded-xl text-xs text-rose-800 flex items-center gap-2 font-semibold">
          <AlertCircle className="w-4 h-4 text-rose-600 shrink-0" />
          <span>{feedbackError}</span>
        </div>
      )}
      {feedbackSuccess && (
        <div className="p-3.5 bg-emerald-50 border border-emerald-200 rounded-xl text-xs text-emerald-800 flex items-center gap-2 font-semibold">
          <CheckCircle2 className="w-4 h-4 text-emerald-600 shrink-0" />
          <span>{feedbackSuccess}</span>
        </div>
      )}

      {/* Header & Overall Progress Summary Card */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs p-6 space-y-5">
        <div className="flex flex-col lg:flex-row lg:items-start justify-between gap-4">
          <div className="space-y-2">
            <div className="flex flex-wrap items-center gap-2">
              <span className="inline-flex items-center gap-1.5 font-mono text-lg font-black text-amber-900">
                <FactoryIcon className="w-5 h-5 text-amber-600" />
                {mo.moCode}
              </span>
              <span className={cn('text-[11px] font-bold px-2 py-0.5 rounded border', typeMeta.badgeClass)}>
                {typeMeta.label}
              </span>
              <span className="text-[11px] font-bold px-2 py-0.5 rounded bg-slate-100 text-slate-800 border border-slate-300">
                Nhà máy: {mo.factory}
              </span>
              {lineCode && (
                <span className="text-[11px] font-semibold px-2 py-0.5 rounded bg-slate-50 text-slate-700 border border-slate-200">
                  {lineCode} {lineLabel ? `• ${lineLabel}` : ''}
                </span>
              )}
            </div>

            <h1 className="text-base font-bold text-slate-900">{mo.productPartName}</h1>

            <div className="flex flex-wrap items-center gap-4 text-xs text-slate-600">
              <span>
                Số lượng: <b className="text-slate-900">{mo.quantity} {mo.unit}</b>
              </span>
              <span>
                Thời gian: <b className="text-slate-900">{formatDateVN(mo.startDate)} ➔ {formatDateVN(mo.targetEndDate)}</b>
              </span>
              <span>
                Phụ trách: <b className="text-slate-900">{mo.leadEngineer}</b> ({mo.workstation || 'N/A'})
              </span>
            </div>
          </div>

          <div className="flex flex-col sm:items-end gap-1.5 shrink-0">
            <span className="text-[10px] font-bold uppercase tracking-wider text-slate-400">
              Trạng thái tiến độ LSX
            </span>
            <span className={cn('px-3 py-1.5 rounded-xl text-xs font-bold border', phaseMeta.badgeClass)}>
              {phaseMeta.label}
            </span>
            <span className="text-[11px] text-slate-500">{phaseMeta.description}</span>
          </div>
        </div>

        {moType === 'F' && (
          <div className="p-3 bg-rose-50 border border-rose-200 rounded-xl text-xs text-rose-800 flex items-start gap-2">
            <AlertTriangle className="w-4 h-4 text-rose-600 shrink-0 mt-0.5" />
            <div>
              <div><b>LSX Lỗi (không tính vào tiến độ PO)</b> • NM chịu trách nhiệm: <b>{mo.responsibleFactory || mo.factory}</b></div>
              <div>Nguyên nhân: {mo.defectReason || mo.reason || 'Chưa ghi rõ'}</div>
            </div>
          </div>
        )}

        {/* Overall Progress Card */}
        <div className="p-4 rounded-xl bg-slate-900 text-white space-y-3">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div>
              <div className="text-xs font-bold uppercase tracking-wider text-slate-300">
                Tiến độ tổng hợp LSX (overallProgress)
              </div>
              <div className="text-[11px] text-slate-400 mt-0.5 font-mono">
                = ({snapshot.preparationProgress.technicalDocsProgress}% × 0.15) + ({snapshot.preparationProgress.materialFeedbackProgress}% × 0.25) + ({snapshot.executionProgress.productionProgress}% × 0.60)
              </div>
            </div>
            <div className="text-2xl font-black text-amber-400">{snapshot.overallProgress}%</div>
          </div>

          <div className="w-full bg-slate-800 rounded-full h-3 overflow-hidden">
            <div
              className="h-3 rounded-full bg-gradient-to-r from-sky-400 via-amber-400 to-emerald-400 transition-all duration-300"
              style={{ width: `${snapshot.overallProgress}%` }}
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-2 text-[11px] text-slate-300 pt-1">
            <div className="bg-slate-800/80 px-3 py-1.5 rounded-lg flex justify-between">
              <span>Hồ sơ SX (15%):</span>
              <b className="text-white">
                {Math.round(snapshot.preparationProgress.technicalDocsProgress * 0.15 * 10) / 10}%
              </b>
            </div>
            <div className="bg-slate-800/80 px-3 py-1.5 rounded-lg flex justify-between">
              <span>Phản hồi vật tư (25%):</span>
              <b className="text-white">
                {Math.round(snapshot.preparationProgress.materialFeedbackProgress * 0.25 * 10) / 10}%
              </b>
            </div>
            <div className="bg-slate-800/80 px-3 py-1.5 rounded-lg flex justify-between">
              <span>Sản xuất (60%):</span>
              <b className="text-white">
                {Math.round(snapshot.executionProgress.productionProgress * 0.6 * 10) / 10}%
              </b>
            </div>
          </div>
        </div>
      </div>

      {/* Role restriction alert (if user doesn't have permission on this MO) */}
      {perms.roleDeniedReason && (
        <div className="p-4 bg-amber-50 border border-amber-200 rounded-xl text-xs text-amber-900 flex items-start gap-2.5">
          <Lock className="w-4 h-4 text-amber-600 shrink-0 mt-0.5" />
          <div className="space-y-1 flex-1">
            <div className="font-bold">Hạn chế cập nhật trực tiếp trên LSX</div>
            <div>{perms.roleDeniedReason}</div>
          </div>
          {perms.isReceivingIOFactory && (
            <button
              type="button"
              onClick={() => setActiveView('internal-orders')}
              className="px-3 py-1.5 rounded-lg bg-indigo-600 hover:bg-indigo-700 text-white text-xs font-bold shrink-0"
            >
              Mở Đơn nội bộ (IO)
            </button>
          )}
        </div>
      )}

      {/* Linked IOs notice for ANY user */}
      {perms.linkedIOs.length > 0 && (
        <div className="bg-indigo-50/70 border border-indigo-200 rounded-2xl p-4 space-y-3">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex items-center gap-2 text-xs font-bold text-indigo-900">
              <ArrowLeftRight className="w-4 h-4 text-indigo-600" />
              <span>Đơn nội bộ (IO) liên kết với LSX này ({perms.linkedIOs.length})</span>
            </div>
            <button
              type="button"
              onClick={() => setActiveView('internal-orders')}
              className="text-xs font-bold text-indigo-700 hover:underline flex items-center gap-1"
            >
              <span>Quản lý &amp; Cập nhật trên IO</span>
              <ExternalLink className="w-3.5 h-3.5" />
            </button>
          </div>
          <p className="text-[11px] text-indigo-800">
            Quy tắc: Khi LSX có Đơn nội bộ (IO) liên kết, tiến độ gia công của <b>nhà máy nhận</b> được cập nhật trực tiếp trên IO (không cập nhật trực tiếp trên LSX).
          </p>
          <div className="grid grid-cols-1 md:grid-cols-2 gap-2.5">
            {perms.linkedIOs.map((io) => (
              <div
                key={io.id}
                className="bg-white border border-indigo-200 rounded-xl p-3 text-xs flex items-center justify-between gap-3"
              >
                <div className="space-y-0.5">
                  <div className="font-bold text-indigo-800">
                    {io.ioCode}{' '}
                    <span className="text-[11px] text-slate-600 font-semibold">
                      ({io.sourceFactory} ➔ {io.targetFactory})
                    </span>
                  </div>
                  <div className="text-[11px] text-slate-600 line-clamp-1">{io.itemDescription}</div>
                </div>
                <div className="text-right shrink-0">
                  <div className="font-black text-indigo-700">{io.progressPercent}%</div>
                  <div className="text-[10px] text-slate-500">{io.status}</div>
                </div>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* Section 1: Preparation Progress */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs p-6 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-100 pb-3">
          <div>
            <h2 className="text-sm font-bold text-slate-900">
              1. Tiến Độ Chuẩn Bị (preparationProgress)
            </h2>
            <p className="text-xs text-slate-500">
              Hai mốc Hồ sơ sản xuất và Phản hồi vật tư có thể cập nhật độc lập với nhau
            </p>
          </div>
          <div className="flex items-center gap-2">
            <span
              className={cn(
                'px-3 py-1 rounded-full text-xs font-bold border',
                snapshot.isPreparationComplete
                  ? 'bg-emerald-50 text-emerald-700 border-emerald-200'
                  : 'bg-amber-50 text-amber-800 border-amber-200'
              )}
            >
              Chuẩn bị: {snapshot.preparationPercent}%
              {snapshot.isPreparationComplete ? ' (Đạt 100%)' : ' (Chưa đủ 100%)'}
            </span>
          </div>
        </div>

        <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
          <MilestoneProgressRow
            milestoneKey="technicalDocsProgress"
            label="Tiến độ ra hồ sơ sản xuất (technicalDocsProgress)"
            subtitle="Bản vẽ thi công, BOM vật tư, quy trình công nghệ"
            weightLabel="Trọng số 15%"
            value={snapshot.preparationProgress.technicalDocsProgress}
            draftValue={techDocsDraft}
            onDraftChange={setTechDocsDraft}
            savedNote={details.technicalDocsProgress?.note || ''}
            draftNote={techDocsNoteDraft}
            onNoteChange={setTechDocsNoteDraft}
            attachments={details.technicalDocsProgress?.attachments || []}
            onUploadFile={(file) =>
              handleUploadAttachment('technicalDocsProgress', file, techDocsNoteDraft)
            }
            onRemoveAttachment={(attId) =>
              handleRemoveAttachment('technicalDocsProgress', attId)
            }
            onSave={() =>
              handleSaveMilestone(
                'techDocs',
                {
                  milestoneKey: 'technicalDocsProgress',
                  note: techDocsNoteDraft,
                  preparationProgress: { technicalDocsProgress: techDocsDraft },
                },
                'Tiến độ ra hồ sơ sản xuất'
              )
            }
            canEdit={perms.canEditTechDocs}
            isSaving={savingKey === 'techDocs'}
            isUploading={uploadingKey === 'technicalDocsProgress'}
            barColorClass="bg-blue-600"
            icon={<FileText className="w-4 h-4 text-blue-600" />}
          />

          <MilestoneProgressRow
            milestoneKey="materialFeedbackProgress"
            label="Tiến độ phản hồi vật tư (materialFeedbackProgress)"
            subtitle="Kiểm tra tồn kho, xác nhận đặt hàng & tiến độ cấp VT"
            weightLabel="Trọng số 25%"
            value={snapshot.preparationProgress.materialFeedbackProgress}
            draftValue={matFeedbackDraft}
            onDraftChange={setMatFeedbackDraft}
            savedNote={details.materialFeedbackProgress?.note || ''}
            draftNote={matFeedbackNoteDraft}
            onNoteChange={setMatFeedbackNoteDraft}
            attachments={details.materialFeedbackProgress?.attachments || []}
            onUploadFile={(file) =>
              handleUploadAttachment('materialFeedbackProgress', file, matFeedbackNoteDraft)
            }
            onRemoveAttachment={(attId) =>
              handleRemoveAttachment('materialFeedbackProgress', attId)
            }
            onSave={() =>
              handleSaveMilestone(
                'matFeedback',
                {
                  milestoneKey: 'materialFeedbackProgress',
                  note: matFeedbackNoteDraft,
                  preparationProgress: { materialFeedbackProgress: matFeedbackDraft },
                },
                'Tiến độ phản hồi vật tư'
              )
            }
            canEdit={perms.canEditMaterialFeedback}
            isSaving={savingKey === 'matFeedback'}
            isUploading={uploadingKey === 'materialFeedbackProgress'}
            barColorClass="bg-indigo-600"
            icon={<PackageCheck className="w-4 h-4 text-indigo-600" />}
          />
        </div>
      </div>

      {/* Section 2: Execution Progress */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs p-6 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-100 pb-3">
          <div>
            <h2 className="text-sm font-bold text-slate-900">
              2. Tiến Độ Thực Hiện (executionProgress)
            </h2>
            <p className="text-xs text-slate-500">
              Chỉ mở khóa cập nhật khi Tiến độ chuẩn bị đạt 100% (Hồ sơ SX = 100% và Phản hồi VT = 100%)
            </p>
          </div>
          <span className="px-3 py-1 rounded-full text-xs font-bold bg-slate-100 text-slate-700 border border-slate-200">
            Trung bình thực hiện: {snapshot.executionPercent}%
          </span>
        </div>

        {!snapshot.isPreparationComplete && (
          <div className="p-3.5 bg-slate-100 border border-slate-300 rounded-xl text-xs text-slate-700 flex items-center gap-2 font-medium">
            <Lock className="w-4 h-4 text-slate-600 shrink-0" />
            <span>
              Đang khóa cập nhật Tiến độ thực hiện: vui lòng hoàn thành <b>100% Hồ sơ sản xuất</b> và{' '}
              <b>100% Phản hồi vật tư</b> ở mục trên trước.
            </span>
          </div>
        )}

        <div className="grid grid-cols-1 gap-4">
          <MilestoneProgressRow
            milestoneKey="materialArrivalProgress"
            label="Tiến độ vật tư về (materialArrivalProgress)"
            subtitle="Vật tư chính, phôi thép & phụ kiện đã tập kết tại xưởng"
            value={snapshot.executionProgress.materialArrivalProgress}
            draftValue={matArrivalDraft}
            onDraftChange={setMatArrivalDraft}
            savedNote={details.materialArrivalProgress?.note || ''}
            draftNote={matArrivalNoteDraft}
            onNoteChange={setMatArrivalNoteDraft}
            attachments={details.materialArrivalProgress?.attachments || []}
            onUploadFile={(file) =>
              handleUploadAttachment('materialArrivalProgress', file, matArrivalNoteDraft)
            }
            onRemoveAttachment={(attId) =>
              handleRemoveAttachment('materialArrivalProgress', attId)
            }
            onSave={() =>
              handleSaveMilestone(
                'matArrival',
                {
                  milestoneKey: 'materialArrivalProgress',
                  note: matArrivalNoteDraft,
                  executionProgress: { materialArrivalProgress: matArrivalDraft },
                },
                'Tiến độ vật tư về'
              )
            }
            canEdit={perms.canEditExecution}
            isSaving={savingKey === 'matArrival'}
            isUploading={uploadingKey === 'materialArrivalProgress'}
            barColorClass="bg-cyan-600"
            icon={<Truck className="w-4 h-4 text-cyan-600" />}
          />

          <MilestoneProgressRow
            milestoneKey="productionStartProgress"
            label="Tiến độ triển khai sản xuất (productionStartProgress)"
            subtitle="Lên khuôn gá, lập trình CNC, bàn giao chuyền sản xuất"
            value={snapshot.executionProgress.productionStartProgress}
            draftValue={prodStartDraft}
            onDraftChange={setProdStartDraft}
            savedNote={details.productionStartProgress?.note || ''}
            draftNote={prodStartNoteDraft}
            onNoteChange={setProdStartNoteDraft}
            attachments={details.productionStartProgress?.attachments || []}
            onUploadFile={(file) =>
              handleUploadAttachment('productionStartProgress', file, prodStartNoteDraft)
            }
            onRemoveAttachment={(attId) =>
              handleRemoveAttachment('productionStartProgress', attId)
            }
            onSave={() =>
              handleSaveMilestone(
                'prodStart',
                {
                  milestoneKey: 'productionStartProgress',
                  note: prodStartNoteDraft,
                  executionProgress: { productionStartProgress: prodStartDraft },
                },
                'Tiến độ triển khai sản xuất'
              )
            }
            canEdit={perms.canEditExecution}
            isSaving={savingKey === 'prodStart'}
            isUploading={uploadingKey === 'productionStartProgress'}
            barColorClass="bg-amber-500"
            icon={<PlayCircle className="w-4 h-4 text-amber-600" />}
          />

          <MilestoneProgressRow
            milestoneKey="productionProgress"
            label="Tiến độ sản xuất (productionProgress)"
            subtitle="Gia công, hàn tổ hợp, sơn hoàn thiện và KCS xuất xưởng"
            weightLabel="Trọng số 60%"
            value={snapshot.executionProgress.productionProgress}
            draftValue={prodDraft}
            onDraftChange={setProdDraft}
            savedNote={details.productionProgress?.note || ''}
            draftNote={prodNoteDraft}
            onNoteChange={setProdNoteDraft}
            attachments={details.productionProgress?.attachments || []}
            onUploadFile={(file) =>
              handleUploadAttachment('productionProgress', file, prodNoteDraft)
            }
            onRemoveAttachment={(attId) =>
              handleRemoveAttachment('productionProgress', attId)
            }
            onSave={() =>
              handleSaveMilestone(
                'prodProgress',
                {
                  milestoneKey: 'productionProgress',
                  note: prodNoteDraft,
                  executionProgress: { productionProgress: prodDraft },
                },
                'Tiến độ sản xuất'
              )
            }
            canEdit={perms.canEditExecution}
            isSaving={savingKey === 'prodProgress'}
            isUploading={uploadingKey === 'productionProgress'}
            barColorClass="bg-emerald-600"
            icon={<Cog className="w-4 h-4 text-emerald-600" />}
          />
        </div>
      </div>

      {/* Section 3: Lịch sử cập nhật mốc tiến độ */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
        <div className="px-6 py-4 bg-slate-50 border-b border-slate-200 flex items-center justify-between">
          <div className="flex items-center gap-2">
            <History className="w-4 h-4 text-slate-600" />
            <h2 className="text-sm font-bold text-slate-900">
              3. Lịch Sử Cập Nhật Tiến Độ, Ghi Chú &amp; Đính Kèm ({progressHistory.length})
            </h2>
          </div>
        </div>

        {progressHistory.length === 0 ? (
          <div className="p-8 text-center text-xs text-slate-400">
            Chưa có lịch sử cập nhật chi tiết nào cho Lệnh sản xuất này.
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs border-collapse">
              <thead>
                <tr className="bg-slate-100/80 text-slate-600 font-bold border-b border-slate-200 text-[11px] uppercase">
                  <th className="py-3 px-4">Thời gian</th>
                  <th className="py-3 px-4">Người cập nhật</th>
                  <th className="py-3 px-4">Mốc tiến độ</th>
                  <th className="py-3 px-4">Thay đổi</th>
                  <th className="py-3 px-4">Ghi chú</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100 text-slate-700">
                {progressHistory.map((item) => (
                  <tr key={item.id} className="hover:bg-slate-50">
                    <td className="py-3 px-4 whitespace-nowrap text-[11px] font-mono text-slate-500">
                      {new Date(item.updatedAt).toLocaleString('vi-VN')}
                    </td>
                    <td className="py-3 px-4 whitespace-nowrap">
                      <div className="font-semibold text-slate-800">{item.updatedByName}</div>
                      <div className="text-[10px] text-slate-400">{item.updatedByRole}</div>
                    </td>
                    <td className="py-3 px-4 font-semibold text-slate-800">
                      {item.milestoneLabel}
                    </td>
                    <td className="py-3 px-4 whitespace-nowrap">
                      {item.actionType === 'ATTACHMENT_ADDED' ? (
                        <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded bg-indigo-50 text-indigo-700 border border-indigo-200 font-semibold text-[11px]">
                          <Paperclip className="w-3 h-3" />
                          Đính kèm: {item.attachmentName}
                        </span>
                      ) : item.actionType === 'ATTACHMENT_REMOVED' ? (
                        <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded bg-rose-50 text-rose-700 border border-rose-200 font-semibold text-[11px]">
                          <Trash2 className="w-3 h-3" />
                          Xóa file: {item.attachmentName}
                        </span>
                      ) : (
                        <span className="font-bold">
                          <span className="text-slate-400">{item.oldValue}%</span>{' '}
                          <span className="text-slate-400">➔</span>{' '}
                          <span className="text-emerald-700">{item.newValue}%</span>
                        </span>
                      )}
                    </td>
                    <td className="py-3 px-4 text-[11px] text-slate-600 max-w-sm">
                      {item.note ? item.note : <span className="text-slate-400">—</span>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      {/* Section: Phân hệ Phản hồi vật tư (liên kết Kho & AI Đề xuất thay thế) */}
      <MOMaterialFeedbackSection mo={mo} canEdit={perms.canEditMaterialFeedback} />

      <RequestMOAdjustmentModal
        isOpen={isAdjustModalOpen}
        onClose={() => setIsAdjustModalOpen(false)}
        mo={mo}
      />
    </div>
  );
};
