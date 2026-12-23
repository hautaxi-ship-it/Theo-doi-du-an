'use client';

import React, { useEffect, useState } from 'react';
import { Loader2 } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { CANCEL_WHY_LABEL, type CancelPreview, type DataRowOff, type ItemHist } from '@/types';
import { Badge, ErrorBox, Field, Loading, Modal, btnDanger, btnPrimary, btnSecondary, fmtNum, inputCls } from '@/components/common/ui';
import { cn } from '@/lib/utils';

// Báo hủy / khôi phục (hàm cũ 0018: item_cancel, item_restore, cancel_get), giảm số lượng (item_qty_set 0031), nhật ký (item_hist 0031).
// Người được làm: người nhập LSX hoặc quản trị viên (lsx_mine) — máy chủ kiểm; ở đây chỉ hiện kết quả xem trước.

const fmtAt = (s: string | null | undefined) => (s ? new Date(s).toLocaleString('vi-VN', { hour: '2-digit', minute: '2-digit', day: '2-digit', month: '2-digit', year: 'numeric' }) : '—');
const whyText = (w: string[]) => w.map((x) => CANCEL_WHY_LABEL[x] || x).join(', ');

export function CancelModal({ rows, onClose, onDone }: { rows: DataRowOff[]; onClose: () => void; onDone: (m: string) => void }) {
  const [pv, setPv] = useState<CancelPreview | null>(null);
  const [reason, setReason] = useState('');
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    rpc<CancelPreview>('item_cancel', { p_ids: rows.map((r) => r.id), p_lsx: null, p_reason: null, p_apply: false })
      .then(setPv)
      .catch((e) => setErr((e as Error).message));
  }, [rows]);
  const apply = async () => {
    setBusy(true);
    setErr(null);
    try {
      const r = await rpc<CancelPreview>('item_cancel', { p_ids: rows.map((x) => x.id), p_lsx: null, p_reason: reason, p_apply: true });
      onDone(`Đã báo hủy ${fmtNum(r.n)} chi tiết.${r.busy ? ` ${fmtNum(r.busy)} chi tiết không hủy được vì đã phát sinh.` : ''}${r.locked ? ` ${fmtNum(r.locked)} chi tiết thuộc LSX người khác nhập.` : ''}`);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setBusy(false);
    }
  };
  return (
    <Modal
      open
      title={`Báo hủy chi tiết (${rows.length} đã chọn)`}
      onClose={onClose}
      width="max-w-3xl"
      footer={
        <>
          <button type="button" className={btnSecondary} onClick={onClose}>
            Đóng
          </button>
          <button type="button" className={btnDanger} disabled={!pv || !pv.n || busy || reason.trim().length < 3} onClick={() => void apply()}>
            {busy && <Loader2 className="w-3.5 h-3.5 animate-spin" />} Báo hủy {pv ? fmtNum(pv.n) : ''} chi tiết
          </button>
        </>
      }
    >
      <ErrorBox message={err} />
      {!pv ? (
        !err && <Loading text="Đang xem trước…" />
      ) : (
        <>
          <div className="text-xs text-slate-700 space-y-1">
            <div>
              Hủy được: <b className="text-rose-700">{fmtNum(pv.n)}</b> chi tiết.
              {pv.busy > 0 && (
                <>
                  {' '}
                  Không hủy được: <b>{fmtNum(pv.busy)}</b> ({Object.entries(pv.why).map(([k, n]) => `${CANCEL_WHY_LABEL[k] || k}: ${n}`).join('; ')}).
                </>
              )}
              {pv.locked > 0 && (
                <>
                  {' '}
                  <b>{fmtNum(pv.locked)}</b> chi tiết thuộc LSX người khác nhập (chỉ người nhập LSX hoặc quản trị viên được hủy).
                </>
              )}
            </div>
            <div className="text-[11px] text-slate-500">
              Chi tiết đã hủy không quét được nữa, không tính vào tiến độ. Khôi phục lại được (người nhập LSX hoặc quản trị viên). Mọi lần hủy / khôi phục đều ghi nhật ký.
            </div>
          </div>
          <div className="max-h-64 overflow-y-auto border border-slate-200 rounded-lg">
            <table className="w-full text-xs">
              <thead className="bg-slate-50 sticky top-0">
                <tr className="text-left text-[10px] uppercase text-slate-500">
                  <th className="px-2 py-1.5">LSX</th>
                  <th className="px-2 py-1.5">Mục</th>
                  <th className="px-2 py-1.5">Mã</th>
                  <th className="px-2 py-1.5">Tên</th>
                  <th className="px-2 py-1.5 text-right">SL/ĐH</th>
                  <th className="px-2 py-1.5">Kết quả</th>
                </tr>
              </thead>
              <tbody>
                {(pv.rows || []).map((r) => (
                  <tr key={r.id} className="border-t border-slate-100">
                    <td className="px-2 py-1 font-mono text-[10px]">{r.lsx}</td>
                    <td className="px-2 py-1">{r.item_no}</td>
                    <td className="px-2 py-1 font-semibold">{r.part_code}</td>
                    <td className="px-2 py-1">{r.part_name}</td>
                    <td className="px-2 py-1 text-right">{fmtNum(r.qty)}</td>
                    <td className="px-2 py-1">
                      {r.lock ? (
                        <Badge className="bg-slate-100 text-slate-600">LSX người khác nhập</Badge>
                      ) : r.why.length ? (
                        <Badge className="bg-amber-50 text-amber-700">Không hủy: {whyText(r.why)}</Badge>
                      ) : (
                        <Badge className="bg-rose-50 text-rose-700">Sẽ hủy</Badge>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {pv.n > 0 && (
            <Field label="Lý do hủy" required hint="Ít nhất 3 ký tự, ghi vào nhật ký.">
              <input className={inputCls} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Ví dụ: Khách hàng bỏ hạng mục" maxLength={500} />
            </Field>
          )}
        </>
      )}
    </Modal>
  );
}

export function RestoreModal({ rows, onClose, onDone }: { rows: DataRowOff[]; onClose: () => void; onDone: (m: string) => void }) {
  const [reason, setReason] = useState('');
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const apply = async () => {
    setBusy(true);
    setErr(null);
    try {
      const r = await rpc<{ n: number; locked: number }>('item_restore', { p_ids: rows.map((x) => x.id), p_reason: reason });
      onDone(`Đã khôi phục ${fmtNum(r.n)} chi tiết.${r.locked ? ` ${fmtNum(r.locked)} chi tiết thuộc LSX người khác nhập, không khôi phục.` : ''}`);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setBusy(false);
    }
  };
  return (
    <Modal
      open
      title={`Khôi phục ${rows.length} chi tiết đã hủy`}
      onClose={onClose}
      footer={
        <>
          <button type="button" className={btnSecondary} onClick={onClose}>
            Đóng
          </button>
          <button type="button" className={btnPrimary} disabled={busy || reason.trim().length < 3} onClick={() => void apply()}>
            {busy && <Loader2 className="w-3.5 h-3.5 animate-spin" />} Khôi phục
          </button>
        </>
      }
    >
      <ErrorBox message={err} />
      <div className="text-xs text-slate-600">{rows.map((r) => `${r.part_code} (Mục ${r.item_no})`).join(', ')}</div>
      <Field label="Lý do khôi phục" required>
        <input className={inputCls} value={reason} onChange={(e) => setReason(e.target.value)} maxLength={500} />
      </Field>
    </Modal>
  );
}

export function QtyModal({ row, onClose, onDone }: { row: DataRowOff; onClose: () => void; onDone: (m: string) => void }) {
  const done = Math.max(0, ...(row.steps || []).map((s) => s.cum || 0));
  const [qty, setQty] = useState('');
  const [reason, setReason] = useState('');
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const q = Number(qty.replace(',', '.'));
  const bad = !qty || !(q > 0) || q >= row.qty;
  const apply = async () => {
    setBusy(true);
    setErr(null);
    try {
      const r = await rpc<{ old_qty: number; new_qty: number }>('item_qty_set', { p_id: row.id, p_qty: q, p_reason: reason });
      onDone(`Đã giảm SL/ĐH ${row.part_code} từ ${fmtNum(r.old_qty)} còn ${fmtNum(r.new_qty)}.`);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setBusy(false);
    }
  };
  return (
    <Modal
      open
      title={`Giảm số lượng · ${row.part_code}`}
      onClose={onClose}
      footer={
        <>
          <button type="button" className={btnSecondary} onClick={onClose}>
            Đóng
          </button>
          <button type="button" className={btnPrimary} disabled={bad || busy || reason.trim().length < 3} onClick={() => void apply()}>
            {busy && <Loader2 className="w-3.5 h-3.5 animate-spin" />} Lưu
          </button>
        </>
      }
    >
      <ErrorBox message={err} />
      <div className="text-xs text-slate-700">
        LSX <b className="font-mono">{row.lsx}</b> · Mục {row.item_no} · {row.part_name}
        <div>
          SL/ĐH hiện tại: <b>{fmtNum(row.qty)}</b> · đã làm nhiều nhất ở một công đoạn: <b>{fmtNum(done)}</b>
        </div>
      </div>
      <Field label="SL/ĐH mới" required hint={`Nhỏ hơn ${fmtNum(row.qty)} và không dưới số đã làm. Bỏ cả chi tiết thì dùng Báo hủy.`}>
        <input className={cn(inputCls, 'w-40')} value={qty} onChange={(e) => setQty(e.target.value)} inputMode="decimal" />
      </Field>
      <Field label="Lý do" required>
        <input className={inputCls} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Ví dụ: Khách giảm đơn hàng" maxLength={500} />
      </Field>
    </Modal>
  );
}

const ACT: Record<string, string> = { import: 'Nhập', cancel: 'Báo hủy', restore: 'Khôi phục', gone: 'Đóng nhật ký (chi tiết xóa / LSX chuyển lịch sử)' };

export function HistModal({ row, onClose }: { row: DataRowOff; onClose: () => void }) {
  const [h, setH] = useState<ItemHist | null>(null);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => {
    rpc<ItemHist>('item_hist', { p_item: row.id })
      .then(setH)
      .catch((e) => setErr((e as Error).message));
  }, [row.id]);
  return (
    <Modal open title={`Nhật ký · ${row.part_code} (Mục ${row.item_no})`} onClose={onClose} width="max-w-2xl">
      <ErrorBox message={err} />
      {!h ? (
        !err && <Loading />
      ) : (
        <>
          <div className="text-xs font-bold text-slate-700">Báo hủy / khôi phục</div>
          {!h.log?.length ? (
            <div className="text-xs text-slate-400">Chưa từng báo hủy.</div>
          ) : (
            <ul className="text-xs space-y-1">
              {h.log.map((l, i) => (
                <li key={i}>
                  <span className="text-slate-400">{fmtAt(l.at)}</span> · <b>{ACT[l.a] || l.a}</b>
                  {l.by ? ` · ${l.by}` : ''}
                  {l.note ? ` — ${l.note}` : ''}
                </li>
              ))}
            </ul>
          )}
          <div className="text-xs font-bold text-slate-700 pt-2">Giảm số lượng</div>
          {!h.qty_log.length ? (
            <div className="text-xs text-slate-400">Chưa giảm số lượng lần nào.</div>
          ) : (
            <ul className="text-xs space-y-1">
              {h.qty_log.map((l, i) => (
                <li key={i}>
                  <span className="text-slate-400">{fmtAt(l.at)}</span> · {fmtNum(l.old)} → <b>{fmtNum(l.new)}</b> (đã làm {fmtNum(l.done)}) · {l.by} — {l.reason}
                </li>
              ))}
            </ul>
          )}
        </>
      )}
    </Modal>
  );
}
