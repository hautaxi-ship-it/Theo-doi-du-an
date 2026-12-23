'use client';

import React, { useState, useMemo } from 'react';
import { useApp } from '@/context/AppContext';
import { MOType, PRODUCT_LINE_OPTIONS, ProductLineCode } from '@/types';
import { buildLegacyMOMigrationPlan } from '@/lib/mo-utils';
import { X, RefreshCw, AlertTriangle, CheckCircle2, Lock } from 'lucide-react';

interface MigrateMOCodesModalProps {
  isOpen: boolean;
  onClose: () => void;
}

export const MigrateMOCodesModal: React.FC<MigrateMOCodesModalProps> = ({ isOpen, onClose }) => {
  const { manufacturingOrders, orders, moCodeMigrationRecord, migrateLegacyMOCodes } = useApp();

  const [overrides, setOverrides] = useState<
    Record<string, { productLineCode?: ProductLineCode; moType?: MOType }>
  >({});
  const [confirmed, setConfirmed] = useState(false);
  const [isRunning, setIsRunning] = useState(false);
  const [error, setError] = useState('');
  const [successMsg, setSuccessMsg] = useState('');

  const plan = useMemo(
    () => buildLegacyMOMigrationPlan(manufacturingOrders, orders, overrides),
    [manufacturingOrders, orders, overrides]
  );

  if (!isOpen) return null;

  const alreadyExecuted = Boolean(moCodeMigrationRecord?.executed);

  const handleRunMigration = async () => {
    setError('');
    setSuccessMsg('');

    if (alreadyExecuted) {
      setError('Chức năng này chỉ được chạy một lần và đã hoàn tất trước đó.');
      return;
    }

    if (!confirmed) {
      setError('Vui lòng tick chọn xác nhận trước khi thực hiện chuyển đổi.');
      return;
    }

    if (plan.length === 0) {
      setError('Toàn bộ LSX hiện có đã đúng định dạng chuẩn mới.');
      return;
    }

    setIsRunning(true);
    try {
      const res = await migrateLegacyMOCodes(plan);
      if (!res.success) {
        setError(res.error || 'Chuyển đổi mã LSX thất bại.');
        return;
      }
      setSuccessMsg(`Đã chuyển đổi thành công ${res.count || plan.length} mã LSX sang định dạng chuẩn mới.`);
      setConfirmed(false);
    } finally {
      setIsRunning(false);
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/50 backdrop-blur-xs p-4 overflow-y-auto">
      <div className="bg-white rounded-2xl shadow-2xl border border-slate-200 w-full max-w-4xl overflow-hidden animate-in fade-in zoom-in-95 duration-150 my-8">
        <div className="flex items-center justify-between px-6 py-4 bg-slate-900 text-white">
          <div className="flex items-center gap-2.5">
            <div className="w-8 h-8 rounded-lg bg-indigo-500 flex items-center justify-center">
              <RefreshCw className="w-4 h-4 text-white" />
            </div>
            <div>
              <h2 className="text-sm font-bold">Chuyển Đổi Mã LSX Hiện Có Sang Quy Tắc Chuẩn Mới</h2>
              <p className="text-[11px] text-slate-300">
                Định dạng đích: [NHÀ_MÁY]-[MÃ_DÒNG_SP]-[YYYYMM]-[STT 4 số]-[LOẠI] • Chỉ chạy 1 lần duy nhất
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

        <div className="p-6 space-y-4 max-h-[82vh] overflow-y-auto text-xs">
          {alreadyExecuted && moCodeMigrationRecord && (
            <div className="p-4 bg-emerald-50 border border-emerald-200 rounded-xl text-emerald-900 space-y-1.5">
              <div className="flex items-center gap-2 font-bold text-sm">
                <Lock className="w-4 h-4 text-emerald-700" />
                <span>Đã hoàn tất chuyển đổi một lần</span>
              </div>
              <div>
                Thực hiện bởi: <b>{moCodeMigrationRecord.executedByName}</b> lúc{' '}
                <b>{new Date(moCodeMigrationRecord.executedAt).toLocaleString('vi-VN')}</b> • Đã cập nhật{' '}
                <b>{moCodeMigrationRecord.migratedCount}</b> mã LSX.
              </div>
            </div>
          )}

          {error && (
            <div className="p-3 bg-rose-50 border border-rose-200 rounded-lg text-rose-700 flex items-center gap-2">
              <AlertTriangle className="w-4 h-4 shrink-0" />
              <span>{error}</span>
            </div>
          )}

          {successMsg && (
            <div className="p-3 bg-emerald-50 border border-emerald-200 rounded-lg text-emerald-800 flex items-center gap-2 font-semibold">
              <CheckCircle2 className="w-4 h-4 shrink-0" />
              <span>{successMsg}</span>
            </div>
          )}

          {!alreadyExecuted && (
            <>
              <div className="p-3.5 bg-amber-50 border border-amber-200 rounded-xl text-amber-900 flex items-start gap-2.5">
                <AlertTriangle className="w-4 h-4 text-amber-600 shrink-0 mt-0.5" />
                <div className="space-y-1">
                  <div className="font-bold">Lưu ý quan trọng trước khi thực hiện:</div>
                  <ul className="list-disc pl-4 space-y-0.5 text-[11px]">
                    <li>
                      Toàn bộ các trường khác của LSX (số lượng, tiến độ, trạng thái, hạn hoàn thành, kỹ sư...) được{' '}
                      <b>giữ nguyên 100%</b>.
                    </li>
                    <li>
                      Mã cũ được lưu dự phòng vào trường <code>legacyMoCode</code>; mã mới được đồng bộ sang các Đơn nội bộ (IO) liên kết.
                    </li>
                    <li>
                      Chức năng này <b>chỉ được chạy một lần</b> sau khi kiểm tra bảng xem trước bên dưới.
                    </li>
                  </ul>
                </div>
              </div>

              {plan.length === 0 ? (
                <div className="p-8 text-center bg-slate-50 border border-slate-200 rounded-xl text-slate-500">
                  Tất cả {manufacturingOrders.length} Lệnh sản xuất hiện tại đều đã đúng định dạng chuẩn mới.
                </div>
              ) : (
                <div className="border border-slate-200 rounded-xl overflow-hidden">
                  <div className="px-4 py-2.5 bg-slate-100 border-b border-slate-200 font-bold text-slate-700 flex items-center justify-between">
                    <span>Danh sách LSX sẽ chuyển đổi ({plan.length} lệnh)</span>
                    <span className="text-[11px] font-normal text-slate-500">
                      Có thể chọn lại Dòng SP / Loại trước khi xác nhận
                    </span>
                  </div>
                  <div className="overflow-x-auto max-h-80 overflow-y-auto">
                    <table className="w-full text-left border-collapse">
                      <thead className="sticky top-0 bg-slate-50 border-b border-slate-200 text-[11px] uppercase text-slate-600">
                        <tr>
                          <th className="py-2 px-3">Mã LSX cũ</th>
                          <th className="py-2 px-3">PO &amp; Chi tiết</th>
                          <th className="py-2 px-3">Dòng SP</th>
                          <th className="py-2 px-3">Loại</th>
                          <th className="py-2 px-3">Mã LSX mới sau chuyển đổi</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100">
                        {plan.map((item) => (
                          <tr key={item.moId} className="hover:bg-slate-50">
                            <td className="py-2 px-3 font-mono text-slate-500 line-through whitespace-nowrap">
                              {item.oldMoCode}
                            </td>
                            <td className="py-2 px-3 max-w-xs">
                              <div className="font-semibold text-slate-800">{item.orderCode || '—'}</div>
                              <div className="text-[11px] text-slate-500 truncate">{item.productPartName}</div>
                            </td>
                            <td className="py-2 px-3 whitespace-nowrap">
                              <select
                                value={item.productLineCode}
                                onChange={(e) =>
                                  setOverrides((prev) => ({
                                    ...prev,
                                    [item.moId]: {
                                      ...prev[item.moId],
                                      productLineCode: e.target.value as ProductLineCode,
                                    },
                                  }))
                                }
                                className="py-1 px-2 border border-slate-200 rounded bg-white text-[11px] font-semibold"
                              >
                                {PRODUCT_LINE_OPTIONS.map((opt) => (
                                  <option key={opt.code} value={opt.code}>
                                    {opt.code} - {opt.label}
                                  </option>
                                ))}
                              </select>
                            </td>
                            <td className="py-2 px-3 whitespace-nowrap">
                              <select
                                value={item.moType}
                                onChange={(e) =>
                                  setOverrides((prev) => ({
                                    ...prev,
                                    [item.moId]: {
                                      ...prev[item.moId],
                                      moType: e.target.value as MOType,
                                    },
                                  }))
                                }
                                className="py-1 px-2 border border-slate-200 rounded bg-white text-[11px] font-bold"
                              >
                                <option value="L">L (Hàng loạt)</option>
                                <option value="M">M (Mẫu)</option>
                                <option value="F">F (Lỗi)</option>
                              </select>
                            </td>
                            <td className="py-2 px-3 font-bold text-indigo-700 whitespace-nowrap">
                              {item.newMoCode}
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              )}

              {plan.length > 0 && (
                <label className="flex items-start gap-2.5 p-3 bg-slate-50 border border-slate-200 rounded-xl cursor-pointer select-none">
                  <input
                    type="checkbox"
                    checked={confirmed}
                    onChange={(e) => setConfirmed(e.target.checked)}
                    className="mt-0.5 rounded border-slate-300 text-indigo-600 focus:ring-indigo-500"
                  />
                  <span className="text-slate-700 font-medium">
                    Tôi xác nhận đã kiểm tra danh sách {plan.length} mã LSX mới và đồng ý cập nhật toàn bộ LSX cũ
                    trên Firestore (thao tác này chỉ thực hiện một lần duy nhất).
                  </span>
                </label>
              )}
            </>
          )}

          <div className="pt-3 border-t border-slate-100 flex justify-end gap-2">
            <button
              type="button"
              onClick={onClose}
              className="px-4 py-2 text-xs font-semibold text-slate-600 hover:bg-slate-100 rounded-lg transition"
            >
              Đóng
            </button>
            {!alreadyExecuted && plan.length > 0 && (
              <button
                type="button"
                disabled={!confirmed || isRunning}
                onClick={() => void handleRunMigration()}
                className="px-4 py-2 text-xs font-bold bg-indigo-600 hover:bg-indigo-700 disabled:opacity-50 text-white rounded-lg shadow-sm flex items-center gap-1.5 transition"
              >
                <RefreshCw className="w-3.5 h-3.5" />
                <span>{isRunning ? 'Đang chuyển đổi...' : `Xác nhận chuyển đổi (${plan.length} LSX)`}</span>
              </button>
            )}
          </div>
        </div>
      </div>
    </div>
  );
};
