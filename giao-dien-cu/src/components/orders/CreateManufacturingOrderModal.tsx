'use client';

import React, { useState, useEffect, useMemo } from 'react';
import { useApp } from '@/context/AppContext';
import {
  Factory,
  MOType,
  MO_TYPE_LABELS,
  PRODUCT_LINE_OPTIONS,
  ProductLineCode,
} from '@/types';
import { generateNextMOCode, inferProductLineFromOrder } from '@/lib/mo-utils';
import { X, Factory as FactoryIcon, AlertCircle, Sparkles, AlertTriangle } from 'lucide-react';
import { cn } from '@/lib/utils';

interface CreateManufacturingOrderModalProps {
  isOpen: boolean;
  onClose: () => void;
  defaultOrderId?: string;
}

export const CreateManufacturingOrderModal: React.FC<CreateManufacturingOrderModalProps> = ({
  isOpen,
  onClose,
  defaultOrderId,
}) => {
  const { orders, manufacturingOrders, addManufacturingOrder, selectedOrderId } = useApp();

  const activeOrderId = defaultOrderId || selectedOrderId || (orders[0] ? orders[0].id : '');
  const [poId, setPoId] = useState<string>(activeOrderId);
  const [factory, setFactory] = useState<Factory>('TBCD');
  const [productLineCode, setProductLineCode] = useState<ProductLineCode>('CHAS');
  const [moType, setMoType] = useState<MOType>('L');
  const [defectReason, setDefectReason] = useState('');
  const [responsibleFactory, setResponsibleFactory] = useState<Factory>('TBCD');

  const [productPartName, setProductPartName] = useState('');
  const [quantity, setQuantity] = useState<number>(10);
  const [unit, setUnit] = useState('Bộ');
  const [startDate, setStartDate] = useState(new Date().toISOString().split('T')[0]);
  const [targetEndDate, setTargetEndDate] = useState(
    new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString().split('T')[0]
  );
  const [leadEngineer, setLeadEngineer] = useState('');
  const [workstation, setWorkstation] = useState('');
  const [notes, setNotes] = useState('');
  const [error, setError] = useState('');
  const [isSubmitting, setIsSubmitting] = useState(false);

  // Đồng bộ poId, nhà máy và dòng sản phẩm gợi ý khi mở modal
  useEffect(() => {
    if (isOpen) {
      const resolvedPoId = defaultOrderId || selectedOrderId || (orders[0] ? orders[0].id : '');
      if (resolvedPoId) {
        setPoId(resolvedPoId);
        const ord = orders.find((o) => o.id === resolvedPoId);
        if (ord) {
          setFactory(ord.primaryFactory);
          setResponsibleFactory(ord.primaryFactory);
          setProductLineCode(inferProductLineFromOrder(ord));
        }
      }
      setError('');
    }
  }, [isOpen, defaultOrderId, selectedOrderId, orders]);

  // Tự động sinh mã LSX theo quy tắc: [NHÀ_MÁY]-[MÃ_DÒNG_SP]-[YYYYMM]-[STT 4 số]-[LOẠI]
  const generatedPreview = useMemo(() => {
    return generateNextMOCode({
      factory,
      productLineCode,
      moType,
      startDate,
      existingMOs: manufacturingOrders,
    });
  }, [factory, productLineCode, moType, startDate, manufacturingOrders]);

  if (!isOpen) return null;

  const currentSelectedOrder = orders.find((o) => o.id === poId);

  const handlePOChange = (newPoId: string) => {
    setPoId(newPoId);
    const ord = orders.find((o) => o.id === newPoId);
    if (ord) {
      setFactory(ord.primaryFactory);
      setResponsibleFactory(ord.primaryFactory);
      setProductLineCode(inferProductLineFromOrder(ord));
    }
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');

    if (!poId) {
      setError('Bắt buộc phải chọn Đơn hàng khách hàng cha (PO) để gắn cho Lệnh sản xuất.');
      return;
    }
    if (!productPartName.trim()) {
      setError('Vui lòng nhập Tên cụm chi tiết / kết cấu gia công.');
      return;
    }
    if (moType === 'F') {
      if (!defectReason.trim()) {
        setError('LSX loại F (Lỗi) bắt buộc phải nhập Nguyên nhân lỗi.');
        return;
      }
      if (!responsibleFactory) {
        setError('LSX loại F (Lỗi) bắt buộc phải chọn Nhà máy chịu trách nhiệm.');
        return;
      }
    }

    setIsSubmitting(true);
    try {
      await addManufacturingOrder({
        poId,
        orderId: poId,
        orderCode: currentSelectedOrder?.orderCode || '',
        factory,
        productLineCode,
        moType,
        defectReason: moType === 'F' ? defectReason.trim() : undefined,
        responsibleFactory: moType === 'F' ? responsibleFactory : undefined,
        productPartName,
        quantity: Number(quantity),
        unit,
        startDate,
        targetEndDate,
        progressPercent: 0,
        status: 'CHUA_BAT_DAU',
        leadEngineer: leadEngineer || 'Kỹ sư phân xưởng',
        workstation,
        notes,
      });

      setProductPartName('');
      setDefectReason('');
      setNotes('');
      onClose();
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'Có lỗi xảy ra khi phát hành Lệnh sản xuất.';
      setError(msg);
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 backdrop-blur-xs p-4">
      <div className="bg-white rounded-2xl shadow-2xl max-w-2xl w-full border border-slate-200 overflow-hidden animate-in fade-in zoom-in-95 duration-150">
        {/* Header */}
        <div className="bg-slate-900 text-white px-6 py-4 flex items-center justify-between">
          <div className="flex items-center gap-2.5">
            <div className="w-8 h-8 rounded-lg bg-amber-500 flex items-center justify-center">
              <FactoryIcon className="w-4 h-4 text-white" />
            </div>
            <div>
              <h2 className="font-bold text-base">Phát hành Lệnh Sản Xuất (LSX / MO)</h2>
              <p className="text-xs text-slate-400">
                Tự động sinh mã chuẩn [NHÀ_MÁY]-[DÒNG_SP]-[YYYYMM]-[STT]-[LOẠI]
              </p>
            </div>
          </div>
          <button onClick={onClose} className="text-slate-400 hover:text-white p-1 rounded-lg transition">
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Form */}
        <form onSubmit={handleSubmit} className="p-6 space-y-4 max-h-[82vh] overflow-y-auto">
          {error && (
            <div className="p-3 bg-red-50 border border-red-200 rounded-lg text-xs text-red-700 flex items-center gap-2">
              <AlertCircle className="w-4 h-4 shrink-0" />
              <span>{error}</span>
            </div>
          )}

          {/* Mã LSX tự động sinh */}
          <div className="p-3.5 bg-amber-50/70 border border-amber-200 rounded-xl flex flex-col sm:flex-row sm:items-center justify-between gap-2">
            <div>
              <div className="text-[11px] font-bold text-amber-900 uppercase flex items-center gap-1.5">
                <Sparkles className="w-3.5 h-3.5 text-amber-600" />
                <span>Mã Lệnh sản xuất tự động sinh</span>
              </div>
              <p className="text-[11px] text-amber-700 mt-0.5">
                STT tự tăng theo Nhà máy ({factory}) + Dòng SP ({productLineCode}) + Tháng ({generatedPreview.yearMonth})
              </p>
            </div>
            <div className="px-3.5 py-2 bg-white border border-amber-300 rounded-lg font-mono text-sm font-black text-slate-900 tracking-wide shadow-2xs shrink-0">
              {generatedPreview.moCode}
            </div>
          </div>

          {/* Đơn hàng khách hàng cha (poId bắt buộc) */}
          <div>
            <label className="text-xs text-slate-700 font-semibold block mb-1">
              Đơn hàng khách hàng cha (PO - Bắt buộc) <span className="text-red-500">*</span>
            </label>
            <select
              value={poId}
              onChange={(e) => handlePOChange(e.target.value)}
              required
              className="w-full py-2 px-3 bg-white border border-slate-200 rounded-lg text-xs font-semibold text-slate-800 focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
            >
              {orders.length === 0 && (
                <option value="">-- Chưa có Đơn hàng khách nào (Hãy tạo PO trước) --</option>
              )}
              {orders.map((o) => (
                <option key={o.id} value={o.id}>
                  {o.orderCode} - {o.customerName} ({o.projectName})
                </option>
              ))}
            </select>
          </div>

          {/* Nhà máy + Dòng sản phẩm + Phân loại lệnh */}
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div>
              <label className="text-xs text-slate-700 font-semibold block mb-1">
                Nhà máy thực hiện <span className="text-red-500">*</span>
              </label>
              <select
                value={factory}
                onChange={(e) => setFactory(e.target.value as Factory)}
                className="w-full py-2 px-3 bg-amber-50 border border-amber-300 rounded-lg text-xs font-bold text-slate-900 focus:ring-2 focus:ring-amber-500/20 focus:border-amber-500 outline-none"
              >
                <option value="THCK">THCK — Tổ hợp Cơ khí</option>
                <option value="TBCD">TBCD — Thiết bị Chuyên dụng</option>
                <option value="NMK">NMK — Nhà máy Khuôn</option>
              </select>
            </div>

            <div>
              <label className="text-xs text-slate-700 font-semibold block mb-1">
                Dòng sản phẩm <span className="text-red-500">*</span>
              </label>
              <select
                value={productLineCode}
                onChange={(e) => setProductLineCode(e.target.value as ProductLineCode)}
                className="w-full py-2 px-3 bg-white border border-slate-200 rounded-lg text-xs font-bold text-slate-900 focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
              >
                {PRODUCT_LINE_OPTIONS.map((opt) => (
                  <option key={opt.code} value={opt.code}>
                    {opt.code} — {opt.label}
                  </option>
                ))}
              </select>
            </div>
          </div>

          {/* Phân loại lệnh M / L / F */}
          <div>
            <label className="text-xs text-slate-700 font-semibold block mb-1.5">
              Phân loại Lệnh sản xuất <span className="text-red-500">*</span>
            </label>
            <div className="grid grid-cols-3 gap-2">
              {(['L', 'M', 'F'] as MOType[]).map((t) => {
                const meta = MO_TYPE_LABELS[t];
                const isSelected = moType === t;
                return (
                  <button
                    key={t}
                    type="button"
                    onClick={() => setMoType(t)}
                    className={cn(
                      'p-2.5 rounded-xl border text-left transition',
                      isSelected
                        ? t === 'F'
                          ? 'bg-rose-50 border-rose-500 ring-2 ring-rose-500/20'
                          : t === 'L'
                          ? 'bg-emerald-50 border-emerald-500 ring-2 ring-emerald-500/20'
                          : 'bg-sky-50 border-sky-500 ring-2 ring-sky-500/20'
                        : 'bg-white border-slate-200 hover:bg-slate-50'
                    )}
                  >
                    <div className="text-xs font-black text-slate-900">{meta.label}</div>
                    <div className="text-[10px] text-slate-500 mt-0.5 leading-tight">
                      {t === 'L'
                        ? 'Tính vào % tiến độ PO'
                        : t === 'M'
                        ? 'Không tính vào tiến độ PO'
                        : 'Bắt buộc nhập nguyên nhân & NM'}
                    </div>
                  </button>
                );
              })}
            </div>
          </div>

          {/* Khu vực bắt buộc khi chọn Loại F (Lỗi) */}
          {moType === 'F' && (
            <div className="p-4 bg-rose-50/80 border border-rose-300 rounded-xl space-y-3">
              <div className="flex items-center gap-2 text-xs font-bold text-rose-800">
                <AlertTriangle className="w-4 h-4 text-rose-600 shrink-0" />
                <span>Thông tin bắt buộc đối với LSX Loại F (Khắc phục lỗi)</span>
              </div>

              <div>
                <label className="text-xs text-rose-900 font-semibold block mb-1">
                  Nhà máy chịu trách nhiệm <span className="text-red-600">*</span>
                </label>
                <select
                  value={responsibleFactory}
                  onChange={(e) => setResponsibleFactory(e.target.value as Factory)}
                  required
                  className="w-full py-2 px-3 bg-white border border-rose-300 rounded-lg text-xs font-bold text-slate-900 focus:ring-2 focus:ring-rose-500/20 outline-none"
                >
                  <option value="THCK">THCK — Tổ hợp Cơ khí</option>
                  <option value="TBCD">TBCD — Thiết bị Chuyên dụng</option>
                  <option value="NMK">NMK — Nhà máy Khuôn</option>
                </select>
              </div>

              <div>
                <label className="text-xs text-rose-900 font-semibold block mb-1">
                  Nguyên nhân lỗi chi tiết <span className="text-red-600">*</span>
                </label>
                <textarea
                  rows={2}
                  required
                  value={defectReason}
                  onChange={(e) => setDefectReason(e.target.value)}
                  placeholder="VD: Sai lệch kích thước khoan lỗ dầm chính / Rỗ khí mối hàn MIG..."
                  className="w-full py-2 px-3 bg-white border border-rose-300 rounded-lg text-xs font-medium focus:ring-2 focus:ring-rose-500/20 outline-none"
                />
              </div>
            </div>
          )}

          <div>
            <label className="text-xs text-slate-700 font-semibold block mb-1">
              Chi tiết / Cụm kết cấu sản xuất <span className="text-red-500">*</span>
            </label>
            <input
              type="text"
              required
              value={productPartName}
              onChange={(e) => setProductPartName(e.target.value)}
              placeholder="VD: Cắt phôi laser CNC và chấn dập pát treo dầm chính"
              className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
            />
          </div>

          <div className="grid grid-cols-3 gap-3">
            <div>
              <label className="text-xs text-slate-600 font-medium block mb-1">Số lượng</label>
              <div className="flex gap-1.5">
                <input
                  type="number"
                  min="1"
                  value={quantity}
                  onChange={(e) => setQuantity(Number(e.target.value))}
                  className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
                />
                <input
                  type="text"
                  value={unit}
                  onChange={(e) => setUnit(e.target.value)}
                  className="w-16 py-2 px-2 border border-slate-200 rounded-lg text-xs text-center font-medium focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
                />
              </div>
            </div>

            <div>
              <label className="text-xs text-slate-600 font-medium block mb-1">
                Ngày bắt đầu <span className="text-[10px] text-slate-400">(sinh YYYYMM)</span>
              </label>
              <input
                type="date"
                value={startDate}
                onChange={(e) => setStartDate(e.target.value)}
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
              />
            </div>

            <div>
              <label className="text-xs text-slate-600 font-medium block mb-1">Hạn hoàn thành</label>
              <input
                type="date"
                value={targetEndDate}
                onChange={(e) => setTargetEndDate(e.target.value)}
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
              />
            </div>
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="text-xs text-slate-600 font-medium block mb-1">Kỹ sư / Quản đốc xưởng</label>
              <input
                type="text"
                value={leadEngineer}
                onChange={(e) => setLeadEngineer(e.target.value)}
                placeholder="VD: KS. Nguyễn Văn Đạt"
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
              />
            </div>

            <div>
              <label className="text-xs text-slate-600 font-medium block mb-1">Phân xưởng / Trạm máy</label>
              <input
                type="text"
                value={workstation}
                onChange={(e) => setWorkstation(e.target.value)}
                placeholder="VD: Xưởng hàn robot / Máy cắt Laser 12kW"
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
              />
            </div>
          </div>

          <div>
            <label className="text-xs text-slate-600 font-medium block mb-1">Ghi chú kỹ thuật</label>
            <textarea
              rows={2}
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              placeholder="Yêu cầu kiểm tra kích thước, dưỡng gá hoặc tiêu chuẩn phôi..."
              className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
            />
          </div>

          {/* Footer buttons */}
          <div className="pt-4 border-t border-slate-200 flex items-center justify-end gap-2.5">
            <button
              type="button"
              onClick={onClose}
              className="px-4 py-2 text-xs font-semibold text-slate-600 hover:bg-slate-100 rounded-lg transition"
            >
              Hủy
            </button>
            <button
              type="submit"
              disabled={isSubmitting}
              className="px-5 py-2 text-xs font-semibold text-white bg-amber-600 hover:bg-amber-700 disabled:opacity-60 rounded-lg shadow-sm shadow-amber-500/30 transition"
            >
              {isSubmitting ? 'Đang phát hành...' : 'Phát hành Lệnh sản xuất'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};
