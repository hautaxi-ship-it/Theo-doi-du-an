'use client';

import React, { useState } from 'react';
import { useApp } from '@/context/AppContext';
import { useAuth } from '@/context/AuthContext';
import { MOAdjustmentChanges, MOAdjustmentRequest } from '@/types';
import { cn } from '@/lib/utils';
import {
  CheckCircle2,
  XCircle,
  Clock,
  History,
  ShieldCheck,
  ExternalLink,
  AlertCircle,
} from 'lucide-react';

const FIELD_LABELS: Record<keyof MOAdjustmentChanges, string> = {
  quantity: 'Số lượng',
  startDate: 'Ngày bắt đầu',
  targetEndDate: 'Hạn hoàn thành',
  productPartName: 'Chi tiết / Hạng mục',
  workstation: 'Xưởng / Chuyền',
  leadEngineer: 'Kỹ sư phụ trách',
  notes: 'Ghi chú',
};

function renderChangedFields(req: MOAdjustmentRequest) {
  const keys = Object.keys(req.proposedChanges) as Array<keyof MOAdjustmentChanges>;
  return keys
    .filter((k) => req.proposedChanges[k] !== undefined)
    .map((key) => ({
      key,
      label: FIELD_LABELS[key] || key,
      oldVal: req.beforeSnapshot[key] ?? '—',
      newVal: req.proposedChanges[key] ?? '—',
    }));
}

export const MOAdjustmentsPanel: React.FC = () => {
  const {
    moAdjustments,
    approveMOAdjustment,
    rejectMOAdjustment,
    setSelectedOrderId,
    setActiveView,
  } = useApp();
  const { canManageUsers, userProfile } = useAuth();

  const [reviewNotes, setReviewNotes] = useState<Record<string, string>>({});
  const [processingId, setProcessingId] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string>('');

  const canApprove =
    canManageUsers || (!userProfile && true); // Ở chế độ demo offline không có userProfile cho phép kiểm thử theo role Khối

  const pendingList = moAdjustments.filter((r) => r.status === 'CHO_DUYET');
  const historyList = moAdjustments.filter((r) => r.status !== 'CHO_DUYET');

  const handleApprove = async (id: string) => {
    setActionError('');
    setProcessingId(id);
    try {
      const res = await approveMOAdjustment(id, reviewNotes[id]);
      if (!res.success) {
        setActionError(res.error || 'Không thể phê duyệt yêu cầu.');
      }
    } finally {
      setProcessingId(null);
    }
  };

  const handleReject = async (id: string) => {
    setActionError('');
    setProcessingId(id);
    try {
      const note = reviewNotes[id]?.trim() || 'Không đạt yêu cầu điều chỉnh';
      const res = await rejectMOAdjustment(id, note);
      if (!res.success) {
        setActionError(res.error || 'Không thể từ chối yêu cầu.');
      }
    } finally {
      setProcessingId(null);
    }
  };

  return (
    <div className="space-y-6">
      {actionError && (
        <div className="p-3 bg-rose-50 border border-rose-200 rounded-xl text-xs text-rose-700 flex items-center gap-2">
          <AlertCircle className="w-4 h-4 shrink-0" />
          <span>{actionError}</span>
        </div>
      )}

      {/* Hàng đợi chờ phê duyệt */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
        <div className="px-5 py-4 bg-amber-50/70 border-b border-amber-200/80 flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            <Clock className="w-4 h-4 text-amber-600" />
            <h3 className="text-sm font-bold text-slate-900">
              Yêu Cầu Điều Chỉnh LSX Chờ Phê Duyệt ({pendingList.length})
            </h3>
          </div>
          <span className="text-[11px] font-semibold text-amber-800 bg-amber-100 border border-amber-300 px-2.5 py-0.5 rounded-full">
            Quyền duyệt: ADMIN hoặc Kế hoạch Khối (KE_HOACH_KHOI)
          </span>
        </div>

        {pendingList.length === 0 ? (
          <div className="p-8 text-center text-xs text-slate-400">
            Hiện không có yêu cầu điều chỉnh LSX nào đang chờ duyệt.
          </div>
        ) : (
          <div className="divide-y divide-slate-100">
            {pendingList.map((req) => {
              const changes = renderChangedFields(req);
              const isBusy = processingId === req.id;

              return (
                <div key={req.id} className="p-5 space-y-3 hover:bg-slate-50/60 transition">
                  <div className="flex flex-wrap items-start justify-between gap-3">
                    <div className="space-y-1">
                      <div className="flex flex-wrap items-center gap-2">
                        <span className="font-bold text-xs text-amber-800">{req.moCode}</span>
                        <span className="text-[10px] font-bold px-2 py-0.5 rounded bg-slate-100 text-slate-700 border border-slate-200">
                          {req.factory}
                        </span>
                        <button
                          type="button"
                          onClick={() => {
                            if (req.poId) {
                              setSelectedOrderId(req.poId);
                              setActiveView('order-detail');
                            }
                          }}
                          className="text-xs font-semibold text-blue-600 hover:underline inline-flex items-center gap-1"
                        >
                          <span>PO: {req.orderCode}</span>
                          <ExternalLink className="w-3 h-3" />
                        </button>
                      </div>
                      <div className="text-xs text-slate-600">
                        Người đề xuất: <b className="text-slate-900">{req.requestedByName}</b> ({req.requestedByRole}) •{' '}
                        <span className="text-slate-400">
                          {new Date(req.requestedAt).toLocaleString('vi-VN')}
                        </span>
                      </div>
                      <div className="text-xs text-slate-700 bg-slate-100/80 px-3 py-1.5 rounded-lg border border-slate-200">
                        <b>Lý do:</b> {req.reason}
                      </div>
                    </div>

                    <span className="px-2.5 py-1 rounded-full text-[11px] font-bold bg-amber-100 text-amber-800 border border-amber-300">
                      Chờ phê duyệt
                    </span>
                  </div>

                  {/* Bảng so sánh thay đổi */}
                  <div className="overflow-x-auto border border-slate-200 rounded-xl">
                    <table className="w-full text-left text-xs">
                      <thead>
                        <tr className="bg-slate-100 text-slate-600 font-bold text-[11px] uppercase">
                          <th className="py-2 px-3">Trường thay đổi</th>
                          <th className="py-2 px-3">Giá trị hiện tại</th>
                          <th className="py-2 px-3">Giá trị đề xuất mới</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100">
                        {changes.map((ch) => (
                          <tr key={ch.key}>
                            <td className="py-2 px-3 font-semibold text-slate-700">{ch.label}</td>
                            <td className="py-2 px-3 text-slate-500 line-through">{String(ch.oldVal)}</td>
                            <td className="py-2 px-3 font-bold text-emerald-700">{String(ch.newVal)}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>

                  {/* Khu vực hành động cho Quản lý */}
                  {canApprove ? (
                    <div className="flex flex-col sm:flex-row sm:items-center gap-2.5 pt-1">
                      <input
                        type="text"
                        placeholder="Ghi chú phê duyệt / lý do từ chối (tùy chọn)..."
                        value={reviewNotes[req.id] || ''}
                        onChange={(e) =>
                          setReviewNotes((prev) => ({ ...prev, [req.id]: e.target.value }))
                        }
                        className="flex-1 py-1.5 px-3 border border-slate-200 rounded-lg text-xs focus:ring-2 focus:ring-blue-500/20 outline-none"
                      />
                      <div className="flex items-center gap-2">
                        <button
                          type="button"
                          disabled={isBusy}
                          onClick={() => void handleReject(req.id)}
                          className="px-3 py-1.5 rounded-lg border border-rose-300 bg-rose-50 hover:bg-rose-100 text-rose-700 text-xs font-bold inline-flex items-center gap-1 disabled:opacity-50 transition"
                        >
                          <XCircle className="w-3.5 h-3.5" />
                          <span>Từ chối</span>
                        </button>
                        <button
                          type="button"
                          disabled={isBusy}
                          onClick={() => void handleApprove(req.id)}
                          className="px-3.5 py-1.5 rounded-lg bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-bold inline-flex items-center gap-1 disabled:opacity-50 shadow-xs transition"
                        >
                          <CheckCircle2 className="w-3.5 h-3.5" />
                          <span>{isBusy ? 'Đang xử lý...' : 'Phê duyệt & Áp dụng'}</span>
                        </button>
                      </div>
                    </div>
                  ) : (
                    <div className="text-[11px] text-slate-500 flex items-center gap-1.5">
                      <ShieldCheck className="w-3.5 h-3.5 text-slate-400" />
                      <span>Đang chờ tài khoản ADMIN hoặc KE_HOACH_KHOI xem xét phê duyệt.</span>
                    </div>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </div>

      {/* Lịch sử điều chỉnh đã duyệt / từ chối */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
        <div className="px-5 py-4 bg-slate-50 border-b border-slate-200 flex items-center gap-2">
          <History className="w-4 h-4 text-slate-600" />
          <h3 className="text-sm font-bold text-slate-900">
            Lịch Sử Điều Chỉnh Lệnh Sản Xuất ({historyList.length})
          </h3>
        </div>

        {historyList.length === 0 ? (
          <div className="p-8 text-center text-xs text-slate-400">
            Chưa có lịch sử phê duyệt / từ chối điều chỉnh LSX nào.
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs border-collapse">
              <thead>
                <tr className="bg-slate-100/80 text-slate-600 font-bold border-b border-slate-200 text-[11px] uppercase">
                  <th className="py-3 px-4">LSX &amp; PO</th>
                  <th className="py-3 px-4">Người yêu cầu</th>
                  <th className="py-3 px-4">Nội dung thay đổi &amp; Lý do</th>
                  <th className="py-3 px-4">Người duyệt &amp; Thời gian</th>
                  <th className="py-3 px-4">Kết quả</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100 text-slate-700">
                {historyList.map((req) => {
                  const changes = renderChangedFields(req);
                  const isApproved = req.status === 'DA_DUYET';

                  return (
                    <tr key={req.id} className="hover:bg-slate-50/70">
                      <td className="py-3 px-4 whitespace-nowrap">
                        <div className="font-bold text-amber-800">{req.moCode}</div>
                        <div className="text-[11px] text-slate-500">
                          {req.orderCode} ({req.factory})
                        </div>
                      </td>

                      <td className="py-3 px-4">
                        <div className="font-semibold text-slate-800">{req.requestedByName}</div>
                        <div className="text-[10px] text-slate-400">
                          {new Date(req.requestedAt).toLocaleString('vi-VN')}
                        </div>
                      </td>

                      <td className="py-3 px-4 max-w-sm">
                        <div className="space-y-0.5">
                          {changes.map((ch) => (
                            <div key={ch.key} className="text-[11px]">
                              <b>{ch.label}:</b>{' '}
                              <span className="text-slate-400 line-through">{String(ch.oldVal)}</span>{' '}
                              ➔ <span className="font-semibold text-slate-900">{String(ch.newVal)}</span>
                            </div>
                          ))}
                        </div>
                        <div className="text-[11px] text-slate-500 mt-1">Lý do: {req.reason}</div>
                      </td>

                      <td className="py-3 px-4">
                        <div className="font-semibold text-slate-800">{req.reviewedByName || '—'}</div>
                        <div className="text-[10px] text-slate-400">
                          {req.reviewedAt ? new Date(req.reviewedAt).toLocaleString('vi-VN') : '—'}
                        </div>
                        {req.reviewNote && (
                          <div className="text-[11px] text-slate-600 italic mt-0.5">
                            &ldquo;{req.reviewNote}&rdquo;
                          </div>
                        )}
                      </td>

                      <td className="py-3 px-4 whitespace-nowrap">
                        <span
                          className={cn(
                            'px-2.5 py-0.5 rounded-full text-[11px] font-bold border',
                            isApproved
                              ? 'bg-emerald-50 text-emerald-700 border-emerald-200'
                              : 'bg-rose-50 text-rose-700 border-rose-200'
                          )}
                        >
                          {isApproved ? 'Đã duyệt' : 'Từ chối'}
                        </span>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
};
