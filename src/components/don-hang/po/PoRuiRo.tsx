'use client';

// Tab Bất cập & Rủi ro (mục 10.17).
import React, { useState } from 'react';
import { Plus } from 'lucide-react';
import { EmptyState, StatusChip, type Tone } from '@/components/chung';
import { ErrorBox, Field, Modal, btnPrimary, btnSecondary, fmtDate, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { tenNguoiDung } from '@/lib/msnv';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { PoDetailData, PoPerson, PoRisk, RiskLevel, RiskStatus } from '@/types';
import { tenPhuTrach, td, th, useAction, useRpc } from '../common';
import { today } from '../PoForm';

const MUC: Record<RiskLevel, [string, Tone]> = { THAP: ['Thấp', 'xam'], TB: ['Trung bình', 'cam'], CAO: ['Cao', 'do'] };
const TT: Record<RiskStatus, [string, Tone]> = { MO: ['Mở', 'do'], DANG_XL: ['Đang xử lý', 'cam'], XONG: ['Đã xong', 'xong'] };

export function PoRuiRo({ po, onChanged }: { po: PoDetailData; onChanged: () => void }) {
  const { can } = useAuth();
  const duocGhi = can('po.t') || can('po.s');
  const act = useAction();
  const [form, setForm] = useState<null | { id?: number; content: string; level: string; owner: string; owner_name: string; due: string; status: string; note: string }>(null);
  const people = useRpc<PoPerson[]>(form ? 'po_people' : null);

  const mo = (r?: PoRisk) => {
    act.setError(null);
    setForm({
      id: r?.id,
      content: r?.content || '',
      level: r?.level || 'TB',
      owner: r?.owner ? r.owner.id || 'TEN' : '',
      owner_name: r?.owner && !r.owner.id ? r.owner.name : '',
      due: r?.due || '',
      status: r?.status || 'MO',
      note: r?.note || '',
    });
  };
  const luu = () =>
    act.run(async () => {
      const { owner, ...f } = form!;
      await rpc('po_risk_save', { p: { ...f, po_id: po.id, owner_user: owner === 'TEN' ? '' : owner, owner_name: owner === 'TEN' ? f.owner_name : '' } });
      setForm(null);
      onChanged();
    });
  const set = (k: string, v: string) => setForm((f) => f && { ...f, [k]: v });
  const td0 = today();

  return (
    <div className="space-y-3">
      {duocGhi && (
        <div className="flex justify-end">
          <button type="button" className={btnSecondary} onClick={() => mo()}>
            <Plus className="w-3.5 h-3.5" /> Ghi vấn đề
          </button>
        </div>
      )}
      {po.risks.length === 0 ? (
        <EmptyState text="Chưa ghi nhận bất cập hay rủi ro nào" />
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full min-w-[720px]">
            <thead>
              <tr className="border-b border-slate-200">
                {['Nội dung', 'Mức độ', 'Người xử lý', 'Hạn xử lý', 'Trạng thái', 'Ghi chú', ''].map((h) => (
                  <th key={h} className={th}>
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {po.risks.map((r) => (
                <tr key={r.id} className="border-b border-slate-100">
                  <td className={cn(td, 'max-w-[280px]')}>
                    {r.content}
                    <div className="text-[10px] text-slate-400">
                      {r.by_name} · {fmtDate(r.at.slice(0, 10))}
                    </div>
                  </td>
                  <td className={td}>
                    <StatusChip tone={MUC[r.level][1]}>{MUC[r.level][0]}</StatusChip>
                  </td>
                  <td className={td}>{tenPhuTrach(r.owner)}</td>
                  <td className={cn(td, 'whitespace-nowrap', r.status !== 'XONG' && r.due && r.due < td0 && 'text-rose-600 font-bold')}>{r.due ? fmtDate(r.due) : '—'}</td>
                  <td className={td}>
                    <StatusChip tone={TT[r.status][1]}>{TT[r.status][0]}</StatusChip>
                  </td>
                  <td className={cn(td, 'max-w-[220px]')}>{r.note || '—'}</td>
                  <td className={td}>
                    {duocGhi && (
                      <button type="button" className="text-[11px] font-bold text-blue-700 hover:underline" onClick={() => mo(r)}>
                        Cập nhật
                      </button>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <Modal
        open={!!form}
        title={form?.id ? 'Cập nhật vấn đề' : 'Ghi vấn đề'}
        onClose={() => setForm(null)}
        footer={
          <>
            <button type="button" className={btnSecondary} onClick={() => setForm(null)}>
              Đóng
            </button>
            <button type="button" className={btnPrimary} disabled={act.busy || !form?.content.trim()} onClick={luu}>
              Lưu
            </button>
          </>
        }
      >
        {form && (
          <>
            <ErrorBox message={act.error || people.error} />
            <Field label="Nội dung" required>
              <textarea className={inputCls} rows={3} maxLength={1000} value={form.content} onChange={(e) => set('content', e.target.value)} />
            </Field>
            <div className="grid sm:grid-cols-3 gap-3">
              <Field label="Mức độ">
                <select className={inputCls} value={form.level} onChange={(e) => set('level', e.target.value)}>
                  {Object.entries(MUC).map(([k, v]) => (
                    <option key={k} value={k}>
                      {v[0]}
                    </option>
                  ))}
                </select>
              </Field>
              <Field label="Hạn xử lý">
                <input type="date" className={inputCls} value={form.due} onChange={(e) => set('due', e.target.value)} />
              </Field>
              <Field label="Trạng thái">
                <select className={inputCls} value={form.status} onChange={(e) => set('status', e.target.value)}>
                  {Object.entries(TT).map(([k, v]) => (
                    <option key={k} value={k}>
                      {v[0]}
                    </option>
                  ))}
                </select>
              </Field>
            </div>
            <Field label="Người xử lý">
              <select className={inputCls} value={form.owner} onChange={(e) => set('owner', e.target.value)}>
                <option value="">— Chọn —</option>
                <option value="TEN">Người chưa có tài khoản (gõ tên)</option>
                {people.data?.map((x) => (
                  <option key={x.id} value={x.id}>
                    {tenNguoiDung(x.msnv, x.name)}
                  </option>
                ))}
              </select>
              {form.owner === 'TEN' && <input className={`${inputCls} mt-1.5`} placeholder="Họ tên người xử lý" value={form.owner_name} onChange={(e) => set('owner_name', e.target.value)} />}
            </Field>
            <Field label="Ghi chú">
              <textarea className={inputCls} rows={2} maxLength={1000} value={form.note} onChange={(e) => set('note', e.target.value)} />
            </Field>
          </>
        )}
      </Modal>
    </div>
  );
}
