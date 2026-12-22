'use client';

import React, { useMemo, useState } from 'react';
import { useApp } from '@/context/AppContext';
import { useAuth } from '@/context/AuthContext';
import { Factory, PROCESS_STAGE_KIND_META, ProcessStage, ProcessStageKind } from '@/types';
import { createProcessStageMatcher, DEFAULT_PROCESS_STAGES, getStageOwnerLabel } from '@/lib/process-stages';
import { BOM_RULES, isProgressKind } from '@/lib/bom-model';
import { cn } from '@/lib/utils';
import { GitBranch, Search, Plus, Pencil, RotateCcw, Lock, X, CheckCircle2, AlertTriangle } from 'lucide-react';

type OwnerFilter = 'ALL' | Factory | 'NGOAI';

const KIND_OPTIONS = Object.keys(PROCESS_STAGE_KIND_META) as ProcessStageKind[];
const DEFAULT_IDS = new Set(DEFAULT_PROCESS_STAGES.map((s) => s.id));

const EMPTY_STAGE: ProcessStage = {
  id: '',
  code: '',
  name: '',
  factory: 'THCK',
  kind: 'SAN_XUAT',
  aliases: [],
  sortOrder: 9000,
  active: true,
};

function progressRuleLabel(kind: ProcessStageKind): string {
  if (isProgressKind(kind)) return kind === 'BEN_NGOAI' ? 'Có (khi nhận hàng về)' : 'Có';
  if (kind === BOM_RULES.DELIVERY_KIND) return 'Không – mốc giao';
  return 'Không';
}

export const ProcessStagesManager: React.FC = () => {
  const { processStages, processStageOverrides, saveProcessStage, resetProcessStage } = useApp();
  const { isAdmin } = useAuth();

  const [ownerFilter, setOwnerFilter] = useState<OwnerFilter>('ALL');
  const [search, setSearch] = useState('');
  const [testHeader, setTestHeader] = useState('Thiết Bị Chuyên Dụng > Weld/ Hàn > KCT & TBNC > KCT');
  const [editing, setEditing] = useState<{ stage: ProcessStage; aliasesText: string; isNew: boolean } | null>(null);
  const [message, setMessage] = useState<{ type: 'ok' | 'error'; text: string } | null>(null);
  const [busy, setBusy] = useState(false);

  const overrideIds = useMemo(() => new Set(processStageOverrides.map((s) => s.id)), [processStageOverrides]);
  const matcher = useMemo(() => createProcessStageMatcher(processStages), [processStages]);
  const testResult = testHeader.trim() ? matcher.match(testHeader) : null;

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase();
    return processStages.filter((s) => {
      if (ownerFilter === 'NGOAI' && s.factory) return false;
      if (ownerFilter !== 'ALL' && ownerFilter !== 'NGOAI' && s.factory !== ownerFilter) return false;
      if (!q) return true;
      return (
        s.code.toLowerCase().includes(q) ||
        s.name.toLowerCase().includes(q) ||
        s.aliases.some((a) => a.toLowerCase().includes(q))
      );
    });
  }, [processStages, ownerFilter, search]);

  const counts = useMemo(() => {
    const c: Record<string, number> = { ALL: processStages.length, THCK: 0, NMK: 0, TBCD: 0, NGOAI: 0 };
    processStages.forEach((s) => {
      c[s.factory ?? 'NGOAI'] += 1;
    });
    return c;
  }, [processStages]);

  const openEdit = (stage: ProcessStage, isNew = false) => {
    setMessage(null);
    setEditing({ stage: { ...stage }, aliasesText: stage.aliases.join('\n'), isNew });
  };

  const handleSave = async () => {
    if (!editing) return;
    const { stage, aliasesText, isNew } = editing;
    const code = stage.code.trim().toUpperCase();
    if (isNew && processStages.some((s) => s.code === code)) {
      setMessage({ type: 'error', text: `Mã ${code} đã có trong bảng.` });
      return;
    }
    setBusy(true);
    const res = await saveProcessStage({
      ...stage,
      code,
      factory: stage.factory || null,
      externalUnit: stage.factory ? undefined : stage.externalUnit?.trim() || 'Bên ngoài',
      aliases: aliasesText.split('\n'),
    });
    setBusy(false);
    if (res.success) {
      setMessage({ type: 'ok', text: `Đã lưu mã ${code}.` });
      setEditing(null);
    } else {
      setMessage({ type: 'error', text: res.error || 'Không lưu được.' });
    }
  };

  const handleReset = async (stage: ProcessStage) => {
    const isDefault = DEFAULT_IDS.has(stage.id);
    const msg = isDefault
      ? `Khôi phục mã ${stage.code} về như bảng mặc định?`
      : `Xóa mã ${stage.code} do ADMIN thêm? Các BOM đã nhập vẫn giữ mã này trong dữ liệu.`;
    if (!confirm(msg)) return;
    setBusy(true);
    const res = await resetProcessStage(stage.id);
    setBusy(false);
    setMessage(res.success ? { type: 'ok', text: isDefault ? `Đã khôi phục ${stage.code}.` : `Đã xóa ${stage.code}.` } : { type: 'error', text: res.error || 'Lỗi' });
  };

  return (
    <div className="p-6 space-y-5">
      <div className="flex flex-col md:flex-row md:items-end justify-between gap-3">
        <div>
          <h1 className="text-xl font-bold text-slate-900 flex items-center gap-2">
            <GitBranch className="w-5 h-5 text-indigo-600" />
            Bảng ánh xạ công đoạn BOM
          </h1>
          <p className="text-xs text-slate-500 mt-1 max-w-3xl">
            Chuyển tiêu đề cột công đoạn trong file BOM chuẩn (sheet ĐMVT(CHÍNH), hàng 4–7) thành mã công đoạn chuẩn.
            Tiêu đề được so khớp theo đường dẫn đầy đủ <b>Khối &gt; Xưởng &gt; Công đoạn</b>, không phân biệt hoa/thường,
            dấu và khoảng trắng thừa. Bảng mặc định nằm trong phần mềm; chỉ các mã ADMIN sửa/thêm mới được lưu.
          </p>
        </div>
        {isAdmin ? (
          <button
            type="button"
            onClick={() => openEdit({ ...EMPTY_STAGE }, true)}
            className="px-3 py-2 bg-indigo-600 hover:bg-indigo-700 text-white rounded-lg text-xs font-bold flex items-center gap-1.5 shrink-0"
          >
            <Plus className="w-4 h-4" /> Thêm mã công đoạn
          </button>
        ) : (
          <div className="text-xs text-slate-500 flex items-center gap-1.5 shrink-0">
            <Lock className="w-3.5 h-3.5" /> Chỉ ADMIN được sửa
          </div>
        )}
      </div>

      {message && (
        <div
          className={cn(
            'p-3 rounded-lg text-xs flex items-center gap-2 border',
            message.type === 'ok' ? 'bg-emerald-50 border-emerald-200 text-emerald-800' : 'bg-rose-50 border-rose-200 text-rose-800'
          )}
        >
          {message.type === 'ok' ? <CheckCircle2 className="w-4 h-4" /> : <AlertTriangle className="w-4 h-4" />}
          {message.text}
        </div>
      )}

      {/* Thử so khớp tiêu đề */}
      <div className="bg-white border border-slate-200 rounded-xl p-4">
        <div className="text-xs font-bold text-slate-700 mb-2">Thử so khớp tiêu đề</div>
        <div className="flex flex-col md:flex-row gap-2 md:items-center">
          <input
            value={testHeader}
            onChange={(e) => setTestHeader(e.target.value)}
            placeholder="VD: THCK > X.GC TẠO PHÔI THÉP TẤM > VM"
            className="flex-1 py-2 px-3 border border-slate-200 rounded-lg text-xs outline-none focus:ring-1 focus:ring-indigo-500"
          />
          <div className="text-xs min-w-[260px]">
            {!testHeader.trim() ? null : testResult ? (
              <span className="text-emerald-700 font-semibold">
                → {testResult.code} · {testResult.name} ({getStageOwnerLabel(testResult)},{' '}
                {PROCESS_STAGE_KIND_META[testResult.kind].label})
              </span>
            ) : (
              <span className="text-rose-700 font-semibold">Không ánh xạ được – cần thêm tên gọi</span>
            )}
          </div>
        </div>
      </div>

      {/* Bộ lọc */}
      <div className="flex flex-col md:flex-row gap-2 md:items-center justify-between">
        <div className="flex flex-wrap gap-1.5">
          {(['ALL', 'THCK', 'NMK', 'TBCD', 'NGOAI'] as OwnerFilter[]).map((f) => (
            <button
              key={f}
              type="button"
              onClick={() => setOwnerFilter(f)}
              className={cn(
                'px-2.5 py-1 rounded-full text-xs font-semibold border',
                ownerFilter === f ? 'bg-slate-900 text-white border-slate-900' : 'bg-white text-slate-600 border-slate-200 hover:bg-slate-50'
              )}
            >
              {f === 'ALL' ? 'Tất cả' : f === 'NGOAI' ? 'Bên ngoài' : f} ({counts[f]})
            </button>
          ))}
        </div>
        <div className="relative">
          <Search className="w-3.5 h-3.5 absolute left-2.5 top-2.5 text-slate-400" />
          <input
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Tìm mã, tên, tiêu đề..."
            className="pl-8 pr-3 py-2 border border-slate-200 rounded-lg text-xs w-64 outline-none focus:ring-1 focus:ring-indigo-500"
          />
        </div>
      </div>

      <div className="bg-white border border-slate-200 rounded-xl overflow-x-auto">
        <table className="w-full text-xs">
          <thead className="bg-slate-50 text-slate-500 uppercase text-[10px] tracking-wide">
            <tr>
              <th className="py-2.5 px-3 text-left">Mã chuẩn</th>
              <th className="py-2.5 px-3 text-left">Tên</th>
              <th className="py-2.5 px-3 text-left">Thực hiện</th>
              <th className="py-2.5 px-3 text-left">Loại</th>
              <th className="py-2.5 px-3 text-left">Tính %</th>
              <th className="py-2.5 px-3 text-left">Tên gọi trong BOM</th>
              <th className="py-2.5 px-3 text-left">Nguồn</th>
              {isAdmin && <th className="py-2.5 px-3" />}
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {filtered.map((s) => {
              const edited = overrideIds.has(s.id);
              const custom = !DEFAULT_IDS.has(s.id);
              return (
                <tr key={s.id} className={cn('align-top', !s.active && 'opacity-50')}>
                  <td className="py-2 px-3 font-mono font-semibold text-slate-800 whitespace-nowrap">{s.code}</td>
                  <td className="py-2 px-3 text-slate-700">
                    {s.name}
                    {s.note && <div className="text-[10px] text-slate-400 mt-0.5">{s.note}</div>}
                  </td>
                  <td className="py-2 px-3 whitespace-nowrap">
                    <span className={cn('font-semibold', s.factory ? 'text-slate-800' : 'text-orange-700')}>
                      {getStageOwnerLabel(s)}
                    </span>
                  </td>
                  <td className="py-2 px-3 whitespace-nowrap">
                    <span className={cn('px-1.5 py-0.5 rounded border text-[10px] font-semibold', PROCESS_STAGE_KIND_META[s.kind].badgeClass)}>
                      {PROCESS_STAGE_KIND_META[s.kind].label}
                    </span>
                  </td>
                  <td className="py-2 px-3 whitespace-nowrap text-slate-600">{progressRuleLabel(s.kind)}</td>
                  <td className="py-2 px-3 text-slate-500 text-[11px] max-w-md">
                    {s.aliases.map((a) => (
                      <div key={a} className="truncate" title={a}>
                        {a}
                      </div>
                    ))}
                  </td>
                  <td className="py-2 px-3 whitespace-nowrap text-[10px]">
                    {custom ? (
                      <span className="text-indigo-700 font-semibold">ADMIN thêm</span>
                    ) : edited ? (
                      <span className="text-amber-700 font-semibold">Đã sửa</span>
                    ) : (
                      <span className="text-slate-400">Mặc định</span>
                    )}
                    {!s.active && <div className="text-rose-600 font-semibold">Đã tắt</div>}
                  </td>
                  {isAdmin && (
                    <td className="py-2 px-3 whitespace-nowrap text-right">
                      <button
                        type="button"
                        onClick={() => openEdit(s)}
                        className="p-1.5 rounded hover:bg-slate-100 text-slate-500"
                        title="Sửa"
                      >
                        <Pencil className="w-3.5 h-3.5" />
                      </button>
                      {(edited || custom) && (
                        <button
                          type="button"
                          disabled={busy}
                          onClick={() => void handleReset(s)}
                          className="p-1.5 rounded hover:bg-slate-100 text-slate-500"
                          title={custom ? 'Xóa mã' : 'Khôi phục mặc định'}
                        >
                          <RotateCcw className="w-3.5 h-3.5" />
                        </button>
                      )}
                    </td>
                  )}
                </tr>
              );
            })}
            {filtered.length === 0 && (
              <tr>
                <td colSpan={8} className="py-8 text-center text-slate-400">
                  Không có mã công đoạn phù hợp
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>

      {editing && (
        <div className="fixed inset-0 z-50 bg-slate-900/50 flex items-center justify-center p-4">
          <div className="bg-white rounded-xl shadow-xl w-full max-w-lg p-5 space-y-3 text-xs">
            <div className="flex items-center justify-between">
              <div className="font-bold text-sm text-slate-900">
                {editing.isNew ? 'Thêm mã công đoạn' : `Sửa ${editing.stage.code}`}
              </div>
              <button type="button" onClick={() => setEditing(null)} className="p-1 rounded hover:bg-slate-100">
                <X className="w-4 h-4" />
              </button>
            </div>

            <label className="block">
              <span className="font-semibold text-slate-600">Mã chuẩn</span>
              <input
                value={editing.stage.code}
                disabled={!editing.isNew}
                onChange={(e) => setEditing({ ...editing, stage: { ...editing.stage, code: e.target.value } })}
                placeholder="VD: TBCD.HAN_KCT"
                className="mt-1 w-full py-2 px-3 border border-slate-200 rounded-lg font-mono disabled:bg-slate-50"
              />
            </label>
            <label className="block">
              <span className="font-semibold text-slate-600">Tên</span>
              <input
                value={editing.stage.name}
                onChange={(e) => setEditing({ ...editing, stage: { ...editing.stage, name: e.target.value } })}
                className="mt-1 w-full py-2 px-3 border border-slate-200 rounded-lg"
              />
            </label>
            <div className="grid grid-cols-2 gap-3">
              <label className="block">
                <span className="font-semibold text-slate-600">Thực hiện</span>
                <select
                  value={editing.stage.factory ?? ''}
                  onChange={(e) =>
                    setEditing({
                      ...editing,
                      stage: { ...editing.stage, factory: (e.target.value || null) as Factory | null },
                    })
                  }
                  className="mt-1 w-full py-2 px-2 border border-slate-200 rounded-lg"
                >
                  <option value="THCK">THCK</option>
                  <option value="NMK">NMK</option>
                  <option value="TBCD">TBCD</option>
                  <option value="">Bên ngoài</option>
                </select>
              </label>
              <label className="block">
                <span className="font-semibold text-slate-600">Loại</span>
                <select
                  value={editing.stage.kind}
                  onChange={(e) =>
                    setEditing({ ...editing, stage: { ...editing.stage, kind: e.target.value as ProcessStageKind } })
                  }
                  className="mt-1 w-full py-2 px-2 border border-slate-200 rounded-lg"
                >
                  {KIND_OPTIONS.map((k) => (
                    <option key={k} value={k}>
                      {PROCESS_STAGE_KIND_META[k].label}
                    </option>
                  ))}
                </select>
              </label>
            </div>
            {!editing.stage.factory && (
              <label className="block">
                <span className="font-semibold text-slate-600">Tên đơn vị bên ngoài</span>
                <input
                  value={editing.stage.externalUnit ?? ''}
                  onChange={(e) => setEditing({ ...editing, stage: { ...editing.stage, externalUnit: e.target.value } })}
                  placeholder="VD: NCC ngoài, SMRM, KTV"
                  className="mt-1 w-full py-2 px-3 border border-slate-200 rounded-lg"
                />
              </label>
            )}
            <label className="block">
              <span className="font-semibold text-slate-600">Tên gọi trong BOM (mỗi dòng một đường dẫn tiêu đề)</span>
              <textarea
                value={editing.aliasesText}
                onChange={(e) => setEditing({ ...editing, aliasesText: e.target.value })}
                rows={4}
                placeholder="Thiết Bị Chuyên Dụng > Weld/ Hàn > KCT & TBNC > KCT"
                className="mt-1 w-full py-2 px-3 border border-slate-200 rounded-lg font-mono text-[11px]"
              />
              <span className="text-[10px] text-slate-400">
                Ghi theo dạng Khối &gt; Xưởng &gt; Công đoạn. Có thể ghi gọn Khối &gt; Công đoạn nếu tên công đoạn là duy nhất trong khối.
              </span>
            </label>
            <label className="flex items-center gap-2">
              <input
                type="checkbox"
                checked={editing.stage.active}
                onChange={(e) => setEditing({ ...editing, stage: { ...editing.stage, active: e.target.checked } })}
              />
              <span className="text-slate-700">Đang dùng để so khớp</span>
            </label>

            <div className="flex justify-end gap-2 pt-2">
              <button type="button" onClick={() => setEditing(null)} className="px-3 py-2 rounded-lg border border-slate-200">
                Hủy
              </button>
              <button
                type="button"
                disabled={busy}
                onClick={() => void handleSave()}
                className="px-3 py-2 rounded-lg bg-indigo-600 hover:bg-indigo-700 text-white font-bold disabled:opacity-60"
              >
                Lưu
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
