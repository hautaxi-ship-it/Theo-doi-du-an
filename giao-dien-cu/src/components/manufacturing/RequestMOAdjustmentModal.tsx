'use client';

import React, { useState, useEffect } from 'react';
import { useApp } from '@/context/AppContext';
import { ManufacturingOrder } from '@/types';
import { X, FileEdit, AlertCircle, CheckCircle2 } from 'lucide-react';

interface RequestMOAdjustmentModalProps {
  isOpen: boolean;
  onClose: () => void;
  mo: ManufacturingOrder | null;
}

export const RequestMOAdjustmentModal: React.FC<RequestMOAdjustmentModalProps> = ({
  isOpen,
  onClose,
  mo,
}) => {
  const { requestMOAdjustment } = useApp();

  const [quantity, setQuantity] = useState<number>(1);
  const [startDate, setStartDate] = useState<string>('');
  const [targetEndDate, setTargetEndDate] = useState<string>('');
  const [productPartName, setProductPartName] = useState<string>('');
  const [workstation, setWorkstation] = useState<string>('');
  const [leadEngineer, setLeadEngineer] = useState<string>('');
  const [notes, setNotes] = useState<string>('');
  const [reason, setReason] = useState<string>('');
  const [error, setError] = useState<string>('');
  const [isSubmitting, setIsSubmitting] = useState<boolean>(false);

  useEffect(() => {
    if (isOpen && mo) {
      setQuantity(mo.quantity);
      setStartDate(mo.startDate || '');
      setTargetEndDate(mo.targetEndDate || '');
      setProductPartName(mo.productPartName || '');
      setWorkstation(mo.workstation || '');
      setLeadEngineer(mo.leadEngineer || '');
      setNotes(mo.notes || '');
      setReason('');
      setError('');
    }
  }, [isOpen, mo]);

  if (!isOpen || !mo) return null;

  const hasChanges =
    Number(quantity) !== mo.quantity ||
    startDate !== (mo.startDate || '') ||
    targetEndDate !== (mo.targetEndDate || '') ||
    productPartName.trim() !== (mo.productPartName || '') ||
    workstation.trim() !== (mo.workstation || '') ||
    leadEngineer.trim() !== (mo.leadEngineer || '') ||
    notes.trim() !== (mo.notes || '');

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');

    if (!hasChanges) {
      setError('Bạn chưa thay đổi thông tin nào so với LSX hiện tại.');
      return;
    }

    if (!reason.trim()) {
      setError('Vui lòng nhập lý do đề xuất điều chỉnh.');
      return;
    }

    if (Number(quantity) <= 0) {
      setError('Số lượng sản xuất phải lớn hơn 0.');
      return;
    }

    setIsSubmitting(true);
    try {
      const result = await requestMOAdjustment(
        mo.id,
        {
          quantity: Number(quantity),
          startDate,
          targetEndDate,
          productPartName: productPartName.trim(),
          workstation: workstation.trim(),
          leadEngineer: leadEngineer.trim(),
          notes: notes.trim(),
        },
        reason
      );

      if (!result.success) {
        setError(result.error || 'Không thể gửi yêu cầu điều chỉnh.');
        return;
      }

      onClose();
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/50 backdrop-blur-xs p-4 overflow-y-auto">
      <div className="bg-white rounded-2xl shadow-2xl border border-slate-200 w-full max-w-2xl overflow-hidden animate-in fade-in zoom-in-95 duration-150 my-8">
        <div className="flex items-center justify-between px-6 py-4 bg-slate-900 text-white">
          <div className="flex items-center gap-2.5">
            <div className="w-8 h-8 rounded-lg bg-amber-500 flex items-center justify-center">
              <FileEdit className="w-4 h-4 text-white" />
            </div>
            <div>
              <h2 className="text-sm font-bold">Yêu Cầu Điều Chỉnh Lệnh Sản Xuất</h2>
              <p className="text-[11px] text-slate-300">
                {mo.moCode} • PO: {mo.orderCode} • Cần ADMIN hoặc Kế hoạch Khối duyệt
              </p>
            </div>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="text-slate-400 hover:text-white p-1 rounded-lg hover:bg-slate-800 transition"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <form onSubmit={handleSubmit} className="p-6 space-y-4 text-sm max-h-[82vh] overflow-y-auto">
          {error && (
            <div className="p-3 bg-rose-50 border border-rose-200 rounded-lg text-xs text-rose-700 flex items-center gap-2">
              <AlertCircle className="w-4 h-4 shrink-0" />
              <span>{error}</span>
            </div>
          )}

          <div className="p-3 bg-amber-50/70 border border-amber-200 rounded-xl text-xs text-amber-900 space-y-1">
            <div className="font-bold">Thông tin LSX hiện tại:</div>
            <div>
              Mã LSX: <b>{mo.moCode}</b> • Nhà máy: <b>{mo.factory}</b> • Hiện tại: <b>{mo.quantity} {mo.unit}</b> • Hạn HT: <b>{mo.targetEndDate}</b>
            </div>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div>
              <label className="text-xs text-slate-600 font-semibold block mb-1">
                Số lượng mới ({mo.unit})
              </label>
              <input
                type="number"
                min={1}
                value={quantity}
                onChange={(e) => setQuantity(Number(e.target.value))}
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-bold text-slate-900 focus:ring-2 focus:ring-amber-500/20 focus:border-amber-500 outline-none"
              />
              {Number(quantity) !== mo.quantity && (
                <span className="text-[10px] text-amber-700 font-semibold">
                  Cũ: {mo.quantity} → Mới: {quantity}
                </span>
              )}
            </div>

            <div>
              <label className="text-xs text-slate-600 font-semibold block mb-1">
                Ngày bắt đầu mới
              </label>
              <input
                type="date"
                value={startDate}
                onChange={(e) => setStartDate(e.target.value)}
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs focus:ring-2 focus:ring-amber-500/20 outline-none"
              />
            </div>

            <div>
              <label className="text-xs text-slate-600 font-semibold block mb-1">
                Hạn hoàn thành mới
              </label>
              <input
                type="date"
                value={targetEndDate}
                onChange={(e) => setTargetEndDate(e.target.value)}
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-semibold focus:ring-2 focus:ring-amber-500/20 outline-none"
              />
              {targetEndDate !== (mo.targetEndDate || '') && (
                <span className="text-[10px] text-amber-700 font-semibold">
                  Cũ: {mo.targetEndDate} → Mới: {targetEndDate}
                </span>
              )}
            </div>
          </div>

          <div>
            <label className="text-xs text-slate-600 font-semibold block mb-1">
              Tên chi tiết / Hạng mục sản xuất
            </label>
            <input
              type="text"
              value={productPartName}
              onChange={(e) => setProductPartName(e.target.value)}
              className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs focus:ring-2 focus:ring-amber-500/20 outline-none"
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div>
              <label className="text-xs text-slate-600 font-semibold block mb-1">
                Xưởng / Chuyền thực hiện
              </label>
              <input
                type="text"
                value={workstation}
                onChange={(e) => setWorkstation(e.target.value)}
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs focus:ring-2 focus:ring-amber-500/20 outline-none"
              />
            </div>

            <div>
              <label className="text-xs text-slate-600 font-semibold block mb-1">
                Kỹ sư phụ trách
              </label>
              <input
                type="text"
                value={leadEngineer}
                onChange={(e) => setLeadEngineer(e.target.value)}
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs focus:ring-2 focus:ring-amber-500/20 outline-none"
              />
            </div>
          </div>

          <div>
            <label className="text-xs text-slate-600 font-semibold block mb-1">
              Ghi chú kỹ thuật / Ghi chú LSX
            </label>
            <textarea
              rows={2}
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs focus:ring-2 focus:ring-amber-500/20 outline-none"
            />
          </div>

          <div>
            <label className="text-xs text-slate-700 font-bold block mb-1">
              Lý do đề xuất điều chỉnh <span className="text-rose-500">*</span>
            </label>
            <textarea
              rows={2}
              required
              placeholder="Nêu rõ lý do thay đổi số lượng, tiến độ hoặc chi tiết gia công..."
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              className="w-full py-2 px-3 border border-slate-300 rounded-lg text-xs focus:ring-2 focus:ring-amber-500/20 focus:border-amber-500 outline-none"
            />
          </div>

          <div className="pt-3 border-t border-slate-100 flex items-center justify-between gap-2">
            <div className="text-[11px] text-slate-500 flex items-center gap-1">
              <CheckCircle2 className="w-3.5 h-3.5 text-amber-600 shrink-0" />
              <span>Thay đổi chỉ được áp dụng vào LSX sau khi được phê duyệt.</span>
            </div>
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={onClose}
                className="px-4 py-2 text-xs font-semibold text-slate-600 hover:bg-slate-100 rounded-lg transition"
              >
                Hủy bỏ
              </button>
              <button
                type="submit"
                disabled={isSubmitting}
                className="px-4 py-2 text-xs font-semibold bg-amber-600 hover:bg-amber-700 disabled:opacity-60 text-white rounded-lg shadow-sm transition"
              >
                {isSubmitting ? 'Đang gửi...' : 'Gửi Yêu Cầu Duyệt'}
              </button>
            </div>
          </div>
        </form>
      </div>
    </div>
  );
};
