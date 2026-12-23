'use client';

import React, { useEffect, useState } from 'react';
import { Plus } from 'lucide-react';
import { Card, Empty, ErrorBox, Field, Loading, Modal, PageHeader, btnDanger, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { rpc } from '@/lib/supabase';
import type { BbDetailData, BbRow, PoBatch, PoDetailData } from '@/types';
import { BB_STATUS, FilePanel, LogList, StatusBadge, fmtTime, td, th, useAction, useRpc } from './common';
import { today } from './PoForm';

interface OpenPo {
  id: number;
  po_no: string;
  customer_name: string;
  batches: PoBatch[];
}

function BbForm({ note, onClose, onSaved }: { note?: BbDetailData; onClose: () => void; onSaved: (id: number) => void }) {
  const list = useRpc<OpenPo[]>(note ? null : 'bbgh_po_open');
  const cur = useRpc<PoDetailData>(note ? 'po_get' : null, { p_id: note?.po_id });
  const [poId, setPoId] = useState(note ? String(note.po_id) : '');
  const [batchId, setBatchId] = useState(note ? String(note.delivery_id) : '');
  const [doc, setDoc] = useState(note?.doc_no || '');
  const [date, setDate] = useState(note?.deliver_date || today());
  const [memo, setMemo] = useState(note?.note || '');
  const [qty, setQty] = useState<Record<number, string>>(() => Object.fromEntries((note?.lines || []).map((l) => [l.line_id, String(l.qty)])));
  const act = useAction();

  const batches = note ? cur.data?.batches || [] : list.data?.find((p) => String(p.id) === poId)?.batches || [];
  const batch = batches.find((b) => String(b.id) === batchId);
  // khi sửa: số đang ghi trong chính biên bản này không tính là đã chiếm chỗ (biên bản trả lại vốn không chiếm)
  const own = (lineId: number) => (note && note.status === 'CHO_KT' && String(note.delivery_id) === batchId ? note.lines.find((l) => l.line_id === lineId)?.qty || 0 : 0);

  const save = () =>
    act.run(async () => {
      const r = await rpc<{ id: number }>('bbgh_save', {
        p: {
          id: note?.id,
          delivery_id: Number(batchId),
          doc_no: doc,
          deliver_date: date,
          note: memo,
          lines: (batch?.lines || []).map((l) => ({ line_id: l.line_id, qty: qty[l.line_id] || '' })).filter((x) => x.qty !== ''),
        },
      });
      onSaved(r.id);
    });
  return (
    <Modal
      open
      width="max-w-3xl"
      title={note ? `Sửa BBGH ${note.doc_no}` : 'Lập biên bản giao hàng'}
      onClose={onClose}
      footer={
        <button type="button" className={btnPrimary} disabled={act.busy || !batch} onClick={save}>
          Lưu và gửi kiểm tra
        </button>
      }
    >
      <ErrorBox message={act.error || list.error || cur.error} />
      <div className="grid sm:grid-cols-2 gap-3">
        <Field label="PO" required>
          {note ? (
            <input className={inputCls} value={`${note.po_no} · ${note.customer_name}`} disabled />
          ) : (
            <select className={inputCls} value={poId} onChange={(e) => (setPoId(e.target.value), setBatchId(''), setQty({}))}>
              <option value="">— Chọn PO —</option>
              {list.data?.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.po_no} · {p.customer_name}
                </option>
              ))}
            </select>
          )}
        </Field>
        <Field label="Đợt giao" required>
          <select className={inputCls} value={batchId} onChange={(e) => (setBatchId(e.target.value), setQty({}))}>
            <option value="">— Chọn đợt —</option>
            {batches.map((b) => (
              <option key={b.id} value={b.id}>
                Đợt {b.no} · hạn {fmtDate(b.due)}
              </option>
            ))}
          </select>
        </Field>
        <Field label="Số chứng từ" required>
          <input className={inputCls} value={doc} onChange={(e) => setDoc(e.target.value)} />
        </Field>
        <Field label="Ngày giao" required>
          <input type="date" max={today()} className={inputCls} value={date} onChange={(e) => setDate(e.target.value)} />
        </Field>
        <Field label="Ghi chú">
          <input className={inputCls} value={memo} onChange={(e) => setMemo(e.target.value)} />
        </Field>
      </div>
      {batch && (
        <table className="w-full">
          <thead>
            <tr className="border-b border-slate-200">
              {['Hạng mục', 'Còn lại của đợt', 'Sẵn sàng (gợi ý)', 'Số lượng giao'].map((h) => (
                <th key={h} className={th}>
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {batch.lines.map((l) => (
              <tr key={l.line_id} className="border-b border-slate-100">
                <td className={td}>{l.name}</td>
                <td className={td}>
                  {fmtNum(l.qty - l.noted + own(l.line_id), 2)} {l.unit}
                </td>
                <td className={td}>{l.ready > 0 ? fmtNum(l.ready, 2) : '—'}</td>
                <td className={td}>
                  <input type="number" min="0" step="any" className={`${inputCls} w-28`} value={qty[l.line_id] || ''} onChange={(e) => setQty({ ...qty, [l.line_id]: e.target.value })} />
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <div className="text-[11px] text-slate-400">Đính kèm hồ sơ sau khi lưu, ở màn hình chi tiết biên bản.</div>
    </Modal>
  );
}

function BbDetail({ id, onClose, onChanged }: { id: number; onClose: () => void; onChanged: () => void }) {
  const { can } = useAuth();
  const { data: n, error, reload } = useRpc<BbDetailData>('bbgh_get', { p_id: id });
  const act = useAction();
  const [edit, setEdit] = useState(false);
  const [reject, setReject] = useState<'KT' | 'DUYET' | null>(null);
  const [reason, setReason] = useState('');
  const done = () => (reload(), onChanged());
  const step = (s: string, ok: boolean, why = '') =>
    act.run(() => rpc('bbgh_step', { p_id: id, p_step: s, p_ok: ok, p_reason: why })).then((r) => r && (setReject(null), setReason(''), done()));
  const buoc = n?.can_check ? 'KT' : n?.can_approve ? 'DUYET' : null;
  return (
    <Modal open width="max-w-3xl" title={n ? `BBGH ${n.doc_no}` : 'BBGH'} onClose={onClose}>
      <ErrorBox message={error || act.error} />
      {!n && !error && <Loading />}
      {n && (
        <>
          <div className="flex flex-wrap items-center gap-2">
            <StatusBadge map={BB_STATUS} value={n.status} />
            <span className="ml-auto flex flex-wrap gap-2">
              {buoc && (
                <>
                  <button type="button" className={btnPrimary} disabled={act.busy} onClick={() => window.confirm(buoc === 'KT' ? 'Xác nhận đã kiểm tra?' : 'Duyệt biên bản? Duyệt xong không sửa được.') && step(buoc, true)}>
                    {buoc === 'KT' ? 'Kiểm tra đạt' : 'Duyệt'}
                  </button>
                  <button type="button" className={btnDanger} onClick={() => setReject(buoc)}>
                    Trả lại
                  </button>
                </>
              )}
              {n.can_edit && (
                <>
                  <button type="button" className={btnSecondary} onClick={() => setEdit(true)}>
                    {n.status === 'TRA_LAI' ? 'Sửa và gửi lại' : 'Sửa'}
                  </button>
                  <button type="button" className={btnSecondary} disabled={act.busy} onClick={() => window.confirm('Hủy biên bản này?') && act.run(() => rpc('bbgh_cancel', { p_id: id })).then((r) => r && done())}>
                    Hủy biên bản
                  </button>
                </>
              )}
            </span>
          </div>
          {n.reject_reason && n.status === 'TRA_LAI' && <ErrorBox message={`Bị trả lại: ${n.reject_reason}`} />}
          <Card className="p-3 grid sm:grid-cols-2 gap-1.5 text-xs">
            <div>
              PO:{' '}
              <a className="text-blue-700 font-semibold" href={`/po?id=${n.po_id}`}>
                {n.po_no}
              </a>{' '}
              · {n.customer_name}
            </div>
            <div>
              Đợt {n.batch_no} (hạn {fmtDate(n.batch_due)}) · giao ngày {fmtDate(n.deliver_date)}
            </div>
            <div>
              Lập: <b>{n.created_name}</b> · {fmtTime(n.created_at)}
            </div>
            <div>Kiểm tra: {n.checked_name ? <b>{n.checked_name}</b> : '—'}</div>
            <div>Duyệt: {n.approved_name ? <b>{n.approved_name}</b> : `— (TP kế hoạch ${n.plant})`}</div>
            {n.note && <div>Ghi chú: {n.note}</div>}
          </Card>
          <table className="w-full">
            <thead>
              <tr className="border-b border-slate-200">
                <th className={th}>Hạng mục</th>
                <th className={th}>Số lượng giao</th>
              </tr>
            </thead>
            <tbody>
              {n.lines.map((l) => (
                <tr key={l.line_id} className="border-b border-slate-100">
                  <td className={td}>{l.name}</td>
                  <td className={td}>
                    {fmtNum(l.qty, 2)} {l.unit}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          <div className="text-xs font-bold text-slate-700">Hồ sơ đính kèm</div>
          <FilePanel ent="bb" entId={id} files={n.files} canEdit={(can('bbgh.lap') || can('po.s')) && n.status !== 'DA_DUYET' && n.status !== 'HUY'} onChange={reload} />
          <div className="text-xs font-bold text-slate-700">Nhật ký</div>
          <LogList logs={n.logs} />
          {edit && <BbForm note={n} onClose={() => setEdit(false)} onSaved={() => (setEdit(false), done())} />}
          <Modal
            open={!!reject}
            title="Trả lại người lập"
            onClose={() => setReject(null)}
            footer={
              <button type="button" className={btnDanger} disabled={act.busy || !reason.trim()} onClick={() => step(reject!, false, reason)}>
                Trả lại
              </button>
            }
          >
            <ErrorBox message={act.error} />
            <Field label="Lý do" required>
              <textarea className={inputCls} rows={3} value={reason} onChange={(e) => setReason(e.target.value)} />
            </Field>
          </Modal>
        </>
      )}
    </Modal>
  );
}

export function BbghView() {
  const { can } = useAuth();
  const [status, setStatus] = useState('');
  const { data, error, loading, reload } = useRpc<BbRow[]>('bbgh_list', { p_status: status });
  const [open, setOpen] = useState<number | null>(null);
  const [add, setAdd] = useState(false);
  useEffect(() => {
    const id = Number(new URLSearchParams(window.location.search).get('id'));
    if (id) setOpen(id);
  }, []);
  return (
    <div>
      <PageHeader
        title="Biên bản giao hàng khách"
        subtitle="Lập → Kiểm tra → Duyệt. Chỉ biên bản đã duyệt mới tính là đã giao."
        actions={
          can('bbgh.lap') && (
            <button type="button" className={btnPrimary} onClick={() => setAdd(true)}>
              <Plus className="w-3.5 h-3.5" /> Lập biên bản
            </button>
          )
        }
      />
      <ErrorBox message={error} />
      <select className={`${inputCls} sm:w-56 mb-3`} value={status} onChange={(e) => setStatus(e.target.value)}>
        <option value="">Mọi trạng thái</option>
        {Object.entries(BB_STATUS).map(([k, v]) => (
          <option key={k} value={k}>
            {v[0]}
          </option>
        ))}
      </select>
      <Card className="overflow-x-auto">
        {loading && !data && <Loading />}
        {data && data.length === 0 && <Empty text="Chưa có biên bản" />}
        {!!data?.length && (
          <table className="w-full">
            <thead>
              <tr className="border-b border-slate-200">
                {['Số chứng từ', 'PO · Khách', 'Đợt', 'Ngày giao', 'SL', 'Người lập', 'Trạng thái'].map((h) => (
                  <th key={h} className={th}>
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {data.map((r) => (
                <tr key={r.id} className="border-b border-slate-100 hover:bg-slate-50 cursor-pointer" onClick={() => setOpen(r.id)}>
                  <td className={td}>
                    <b className="text-blue-700">{r.doc_no}</b>
                  </td>
                  <td className={td}>
                    {r.po_no}
                    <div className="text-[11px] text-slate-400">{r.customer_name}</div>
                  </td>
                  <td className={td}>{r.batch_no}</td>
                  <td className={td}>{fmtDate(r.deliver_date)}</td>
                  <td className={td}>{fmtNum(r.qty, 2)}</td>
                  <td className={td}>{r.created_name}</td>
                  <td className={td}>
                    <StatusBadge map={BB_STATUS} value={r.status} />
                    {(r.can_check || r.can_approve) && <div className="text-[11px] text-amber-600 font-semibold mt-0.5">Chờ bạn</div>}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </Card>
      {open && <BbDetail id={open} onClose={() => setOpen(null)} onChanged={reload} />}
      {add && <BbForm onClose={() => setAdd(false)} onSaved={(id) => (setAdd(false), reload(), setOpen(id))} />}
    </div>
  );
}
