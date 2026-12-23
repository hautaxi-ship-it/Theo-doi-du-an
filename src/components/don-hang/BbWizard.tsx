'use client';

// Lập / sửa biên bản giao hàng theo từng bước: PO → đợt → số lượng → vận chuyển → đính kèm & gửi. Lưu nháp được.
import React, { useEffect, useState } from 'react';
import { ChevronLeft, ChevronRight, Save, Send } from 'lucide-react';
import { DetailDrawer, ProgressBar, Skeleton } from '@/components/chung';
import { ErrorBox, Field, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { BbDetailData, PoBatch, PoDetailData } from '@/types';
import { FilePanel, td, th, useAction, useRpc } from './common';
import { today } from './PoForm';

const BUOC = ['Chọn PO', 'Đợt giao', 'Số lượng', 'Vận chuyển', 'Đính kèm & gửi'];

export function BbWizard({
  note,
  initial,
  onClose,
  onSaved,
}: {
  note?: BbDetailData;
  initial?: { po_id: number; delivery_id: number };
  onClose: () => void;
  /** gọi sau mỗi lần lưu; sent = đã gửi kiểm tra */
  onSaved: (id: number, sent: boolean) => void;
}) {
  const [poId, setPoId] = useState(String(note?.po_id ?? initial?.po_id ?? ''));
  const [batchId, setBatchId] = useState(String(note?.delivery_id ?? initial?.delivery_id ?? ''));
  const [step, setStep] = useState(note ? 2 : initial ? 1 : 0);
  const [id, setId] = useState<number | undefined>(note?.id);
  const [status, setStatus] = useState(note?.status || 'NHAP');
  const [f, setF] = useState({
    doc_no: note?.doc_no || '',
    deliver_date: note?.deliver_date || today(),
    note: note?.note || '',
    truck_no: note?.truck_no || '',
    driver: note?.driver || '',
    receiver: note?.receiver || '',
    place: note?.place || '',
  });
  const [qty, setQty] = useState<Record<number, string>>(() => Object.fromEntries((note?.lines || []).map((l) => [l.line_id, String(l.qty)])));
  const list = useRpc<{ id: number; po_no: string; customer_name: string; batches: PoBatch[] }[]>(note ? null : 'bbgh_po_open');
  const po = useRpc<PoDetailData>(poId ? 'po_get' : null, { p_id: Number(poId) });
  const detail = useRpc<BbDetailData>(id && step === 4 ? 'bbgh_get' : null, { p_id: id });
  const act = useAction();
  const data = po.data && String(po.data.id) === poId ? po.data : null;
  const batch = data?.batches.find((b) => String(b.id) === batchId);
  const set = (k: keyof typeof f, v: string) => setF((x) => ({ ...x, [k]: v }));

  // số của chính biên bản đang chờ kiểm tra đã tính vào "đã lập" → cộng trả lại
  const own = (lineId: number) => (status === 'CHO_KT' && note && String(note.delivery_id) === batchId ? note.lines.find((l) => l.line_id === lineId)?.qty || 0 : 0);
  const rows = (batch?.lines || []).map((bl) => {
    const l = data!.lines.find((x) => x.id === bl.line_id)!;
    const remain = Math.max(0, Math.min(bl.qty - bl.noted, l.qty - l.noted) + own(bl.line_id));
    const v = Number(qty[bl.line_id] || 0);
    return { ...bl, po_qty: l.qty, truoc: l.delivered, cho: l.noted - l.delivered - own(bl.line_id), remain, v, over: v > remain || v < 0 };
  });
  const over = rows.some((r) => r.over);
  const coSl = rows.some((r) => r.v > 0);

  // mở từ "Lập BBGH" hoặc chọn đợt mới: điền sẵn gợi ý
  const goiY = () => setQty(Object.fromEntries(rows.map((r) => [r.line_id, String(Math.min(r.remain, r.ready) || '')])));
  useEffect(() => {
    if (initial && batch && !Object.keys(qty).length) goiY();
  }, [batch?.id]); // eslint-disable-line react-hooks/exhaustive-deps

  const luu = (draft: boolean) =>
    act.run(async () => {
      const r = await rpc<{ id: number }>('bbgh_save', {
        p: {
          id,
          draft,
          delivery_id: Number(batchId),
          ...f,
          lines: rows.map((l) => ({ line_id: l.line_id, qty: qty[l.line_id] || '' })).filter((x) => x.qty !== ''),
        },
      });
      setId(r.id);
      setStatus(draft && status !== 'CHO_KT' ? 'NHAP' : 'CHO_KT');
      onSaved(r.id, !draft);
    });

  const duocDi = [!!poId, !!batch && !!f.doc_no.trim() && !!f.deliver_date, coSl && !over, true, false][step];
  const tiep = async () => {
    if (step === 3 && !(await luu(true))) return; // lưu trước để có chỗ đính kèm
    setStep(step + 1);
  };

  return (
    <DetailDrawer
      title={note ? `Sửa BBGH ${note.doc_no}` : 'Lập biên bản giao hàng'}
      subtitle={data ? `PO ${data.po_no} · ${data.customer_name}` : undefined}
      onClose={onClose}
      footer={
        <>
          {step > 0 && !(note && step === 1) && (
            <button type="button" className={btnSecondary} onClick={() => setStep(step - 1)}>
              <ChevronLeft className="w-3.5 h-3.5" /> Quay lại
            </button>
          )}
          <span className="flex-1" />
          {step >= 2 && status !== 'CHO_KT' && (
            <button type="button" className={btnSecondary} disabled={act.busy || over || !batch || !f.doc_no.trim()} onClick={async () => (await luu(true)) && onClose()}>
              <Save className="w-3.5 h-3.5" /> Lưu nháp
            </button>
          )}
          {step < 4 ? (
            <button type="button" className={btnPrimary} disabled={act.busy || !duocDi} onClick={tiep}>
              Tiếp <ChevronRight className="w-3.5 h-3.5" />
            </button>
          ) : (
            <button type="button" className={btnPrimary} disabled={act.busy || over || !coSl} onClick={async () => (await luu(false)) && onClose()}>
              <Send className="w-3.5 h-3.5" /> {status === 'CHO_KT' ? 'Lưu thay đổi' : 'Gửi kiểm tra'}
            </button>
          )}
        </>
      }
    >
      <ol className="flex gap-1">
        {BUOC.map((b, i) => (
          <li key={b} className="flex-1 min-w-0">
            <div className={cn('h-1 rounded-full', i <= step ? 'bg-blue-600' : 'bg-slate-200')} />
            <div className={cn('text-[10px] mt-1 truncate', i === step ? 'font-bold text-slate-900' : 'text-slate-400')}>
              {i + 1}. {b}
            </div>
          </li>
        ))}
      </ol>
      <ErrorBox message={act.error || list.error || po.error} />

      {step === 0 &&
        (!list.data ? (
          <Skeleton />
        ) : (
          <Field label="PO còn hàng chưa giao" required>
            <select className={inputCls} value={poId} onChange={(e) => (setPoId(e.target.value), setBatchId(''), setQty({}))}>
              <option value="">— Chọn PO —</option>
              {list.data.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.po_no} · {p.customer_name}
                </option>
              ))}
            </select>
          </Field>
        ))}

      {step >= 1 && step <= 2 && !data && !po.error && <Skeleton />}

      {step === 1 && data && (
        <>
          <div className="space-y-1.5">
            {data.batches.map((b) => (
              <label key={b.id} className={cn('flex items-center gap-3 border rounded-lg px-3 py-2 text-xs cursor-pointer', String(b.id) === batchId ? 'border-blue-600 bg-blue-50' : 'border-slate-200')}>
                <input type="radio" name="dot" checked={String(b.id) === batchId} onChange={() => (setBatchId(String(b.id)), setQty({}))} />
                <span className="font-bold">
                  Đợt {b.no} · hạn {fmtDate(b.due)}
                </span>
                <span className="ml-auto text-slate-500">
                  đã giao {fmtNum(b.delivered, 2)} / {fmtNum(b.qty, 2)}
                </span>
              </label>
            ))}
          </div>
          <div className="grid sm:grid-cols-2 gap-3">
            <Field label="Số chứng từ" required>
              <input className={inputCls} value={f.doc_no} onChange={(e) => set('doc_no', e.target.value)} />
            </Field>
            <Field label="Ngày giao" required>
              <input type="date" max={today()} className={inputCls} value={f.deliver_date} onChange={(e) => set('deliver_date', e.target.value)} />
            </Field>
          </div>
        </>
      )}

      {step === 2 && batch && (
        <>
          <button type="button" className={btnSecondary} onClick={goiY}>
            Điền theo số sẵn sàng giao
          </button>
          <div className="overflow-x-auto">
            <table className="w-full block sm:table">
              <thead className="hidden sm:table-header-group">
                <tr className="border-b border-slate-200">
                  {['Hạng mục', 'SL PO', 'Đã giao trước', 'Chờ duyệt', 'Còn lại đợt này', 'Sẵn sàng (gợi ý)', 'Giao lần này'].map((h) => (
                    <th key={h} className={th}>
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody className="block sm:table-row-group">
                {rows.map((r) => (
                  <tr key={r.line_id} className="grid grid-cols-2 sm:table-row border border-slate-200 sm:border-0 sm:border-b rounded-lg mb-2 sm:mb-0">
                    <td className={cn(td, 'col-span-2')}>
                      <b>{r.name}</b>
                      <ProgressBar
                        className="mt-1 min-w-[100px]"
                        total={r.po_qty}
                        parts={[
                          { label: 'Đã giao', value: r.truoc, className: 'bg-emerald-500' },
                          { label: 'Lần này', value: r.over ? 0 : r.v, className: 'bg-blue-600' },
                        ]}
                      />
                    </td>
                    <td className={td}>
                      <span className="sm:hidden block text-[10px] text-slate-400">SL PO</span>
                      {fmtNum(r.po_qty, 2)} {r.unit}
                    </td>
                    <td className={td}>
                      <span className="sm:hidden block text-[10px] text-slate-400">Đã giao trước</span>
                      {fmtNum(r.truoc, 2)}</td>
                    <td className={td}>
                      <span className="sm:hidden block text-[10px] text-slate-400">Chờ duyệt</span>
                      {r.cho > 0 ? fmtNum(r.cho, 2) : '—'}</td>
                    <td className={td}>
                      <span className="sm:hidden block text-[10px] text-slate-400">Còn lại đợt này</span>
                      {fmtNum(r.remain, 2)}</td>
                    <td className={td}>
                      <span className="sm:hidden block text-[10px] text-slate-400">Sẵn sàng (gợi ý)</span>
                      {r.ready > 0 ? fmtNum(r.ready, 2) : '—'}</td>
                    <td className={cn(td, 'col-span-2')}>
                      <span className="sm:hidden block text-[10px] text-slate-400">Giao lần này</span>
                      <input
                        type="number"
                        min="0"
                        max={r.remain}
                        step="any"
                        aria-label={`Số lượng giao ${r.name}`}
                        className={cn(inputCls, 'w-full sm:w-24', r.over && 'border-rose-500 text-rose-600')}
                        value={qty[r.line_id] || ''}
                        onChange={(e) => setQty({ ...qty, [r.line_id]: e.target.value })}
                      />
                      {r.over && <div className="text-[10px] text-rose-600 mt-0.5">Vượt số còn lại</div>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}

      {step === 3 && (
        <div className="grid sm:grid-cols-2 gap-3">
          {(
            [
              ['truck_no', 'Biển số xe'],
              ['driver', 'Tài xế'],
              ['receiver', 'Người nhận bên khách'],
              ['place', 'Địa điểm giao'],
              ['note', 'Ghi chú'],
            ] as const
          ).map(([k, l]) => (
            <Field key={k} label={l}>
              <input className={inputCls} value={f[k]} onChange={(e) => set(k, e.target.value)} />
            </Field>
          ))}
        </div>
      )}

      {step === 4 && id && (
        <>
          <div className="text-xs text-slate-600">
            {rows.filter((r) => r.v > 0).map((r) => `${r.name}: ${fmtNum(r.v, 2)} ${r.unit}`).join(' · ')}
          </div>
          <div className="text-xs font-bold text-slate-700">Hồ sơ đính kèm (không bắt buộc)</div>
          {detail.data ? <FilePanel ent="bb" entId={id} files={detail.data.files} canEdit onChange={detail.reload} /> : <Skeleton rows={2} />}
        </>
      )}
    </DetailDrawer>
  );
}
