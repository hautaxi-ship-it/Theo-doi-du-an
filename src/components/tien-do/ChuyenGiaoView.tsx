'use client';

import React, { useCallback, useEffect, useState } from 'react';
import { Check, Eye, Loader2, RefreshCw, Undo2 } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { useAuth } from '@/context/AuthContext';
import { btnPrimary, btnSecondary, Card, Empty, ErrorBox, Field, fmtNum, inputCls, Loading, Modal, PageHeader, SuccessBox, Tabs } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import { plantTqLabel, type CgBatch, type CgListIn, type CgListRows, type CgRow } from '@/types';
import { fmtTime, KindBadge, PlantFilter, StageSelect, useTdqStages } from './common';

// Chuyển giao giữa công đoạn (như hệ thống cũ): mỗi lần ghi tiến độ tự sinh dòng "chờ nhận" cho công đoạn kế tiếp.
// Công đoạn sau Xác nhận (ghi tiến độ của mình, không cần quét lại) hoặc Trả lại kèm lý do (trừ số của công đoạn trước).
// Dòng tự đóng khi bước nhận đã đủ theo lũy kế hiệu lực. Biên bản giao hàng (BBGH) và ký điện tử để Mốc 4.

type View = 'in' | 'rcv' | 'ret';
const XA = new Set(['NHA_MAY', 'BEN_NGOAI', 'XUONG']);

export function ChuyenGiaoView() {
  const { can } = useAuth();
  const { data: stages } = useTdqStages();
  const [view, setView] = useState<View>('in');
  const [stage, setStage] = useState('');
  const [plant, setPlant] = useState('');
  const [q, setQ] = useState('');
  const [qApplied, setQApplied] = useState('');
  const [onlyXa, setOnlyXa] = useState(false);
  const [batches, setBatches] = useState<CgBatch[]>([]);
  const [rows, setRows] = useState<CgRow[]>([]);
  const [next, setNext] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [qtys, setQtys] = useState<Record<number, string>>({});
  const [ret, setRet] = useState<{ row: CgRow; qty: string; note: string } | null>(null);
  const canSave = can('scan.t');

  // Mở từ màn hình Quét: /chuyen-giao?stage=…&q=…
  useEffect(() => {
    const p = new URLSearchParams(window.location.search);
    if (p.get('stage')) setStage(p.get('stage') || '');
    if (p.get('q')) {
      setQ(p.get('q') || '');
      setQApplied(p.get('q') || '');
    }
  }, []);

  const load = useCallback(
    async (after: string | null = null) => {
      setLoading(true);
      setErr(null);
      try {
        const args = { p_view: view, p_q: qApplied || null, p_stage: stage || null, p_after: after, p_limit: view === 'in' ? 30 : 100, p_plant: plant || null };
        if (view === 'in') {
          const r = await rpc<CgListIn>('cg_list', args);
          setBatches((x) => (after ? [...x, ...r.batches] : r.batches));
          setNext(r.next);
        } else {
          const r = await rpc<CgListRows>('cg_list', args);
          setRows((x) => (after ? [...x, ...r.rows] : r.rows));
          setNext(r.next);
        }
      } catch (e) {
        setErr((e as Error).message);
      } finally {
        setLoading(false);
      }
    },
    [view, stage, qApplied, plant]
  );

  useEffect(() => {
    setBatches([]);
    setRows([]);
    setQtys({});
    load(null);
  }, [load]);

  const qtyOf = (r: CgRow, dflt: number) => {
    const v = qtys[r.id];
    return v === undefined ? dflt : Number(String(v).replace(',', '.'));
  };

  const act = async (fn: string, payload: unknown, msg: string) => {
    setBusy(true);
    setErr(null);
    setOk(null);
    try {
      await rpc(fn, fn === 'ack_handovers' ? { p_ids: payload } : { p: payload });
      setOk(msg);
      await load(null);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  const confirmRows = (rs: CgRow[]) => {
    const list = rs
      .map((r) => ({ r, q: qtyOf(r, Number(r.cap || 0)) }))
      .filter((x) => x.q > 0)
      .map(({ r, q }) => ({ id: r.id, qty: q, ns: r.next?.stage || null, nv: r.next?.visit || null }));
    if (!list.length) {
      setErr('Không có dòng nào xác nhận được (số lượng phải lớn hơn 0).');
      return;
    }
    const tong = list.reduce((s, x) => s + x.qty, 0);
    act('confirm_handovers', list, `Đã xác nhận ${list.length} dòng, tổng ${fmtNum(tong)} cái.`);
  };

  const shownBatches = batches
    .map((b) => ({ ...b, rows: b.rows.filter((r) => !onlyXa || XA.has(r.kind)) }))
    .filter((b) => b.rows.length > 0);
  const shownRows = rows.filter((r) => !onlyXa || XA.has(r.kind));

  return (
    <div className="max-w-6xl">
      <PageHeader
        title="Chuyển giao giữa công đoạn"
        subtitle="Công đoạn trước giao, công đoạn sau xác nhận (không cần quét lại) hoặc trả lại kèm lý do. Áp dụng cho mọi lần chuyển, kể cả giữa 2 nhà máy (Kho → Kho), ra bên ngoài và giữa THCK với Xưởng Dân dụng."
        actions={
          <button type="button" className={btnSecondary} onClick={() => load(null)} disabled={loading}>
            <RefreshCw className={cn('w-3.5 h-3.5', loading && 'animate-spin')} /> Tải lại
          </button>
        }
      />
      <Tabs<View>
        tabs={[
          { id: 'in', label: 'Chờ nhận' },
          { id: 'rcv', label: 'Đã nhận, chưa báo tiến độ' },
          { id: 'ret', label: 'Bị trả lại' },
        ]}
        value={view}
        onChange={setView}
      />
      <Card className="p-3 mb-3 flex flex-wrap items-end gap-2">
        <div className="w-60">
          <StageSelect stages={stages} only={stages?.mine} value={stage} onChange={setStage} allLabel="Tất cả công đoạn của tôi" />
        </div>
        <div className="w-36">
          <PlantFilter stages={stages} value={plant} onChange={setPlant} />
        </div>
        <form
          className="flex gap-2 flex-1 min-w-[220px]"
          onSubmit={(e) => {
            e.preventDefault();
            setQApplied(q.trim());
          }}
        >
          <input className={inputCls} value={q} onChange={(e) => setQ(e.target.value)} placeholder="Tìm LSX, mã / tên chi tiết, PO…" />
          <button type="submit" className={btnSecondary}>
            Lọc
          </button>
        </form>
        <label className="flex items-center gap-1.5 text-xs text-slate-700 pb-2">
          <input type="checkbox" checked={onlyXa} onChange={(e) => setOnlyXa(e.target.checked)} />
          Chỉ giao nhận giữa nhà máy / xưởng
        </label>
      </Card>
      <div className="space-y-2 mb-3">
        <ErrorBox message={err} onClose={() => setErr(null)} />
        <SuccessBox message={ok} onClose={() => setOk(null)} />
      </div>

      {view === 'in' &&
        (loading && !batches.length ? (
          <Loading />
        ) : shownBatches.length === 0 ? (
          <Card>
            <Empty text="Không có hàng chờ nhận." />
          </Card>
        ) : (
          <div className="space-y-3">
            {shownBatches.map((b) => (
              <Card key={b.batch_id} className="overflow-hidden">
                <div className="px-4 py-2 bg-slate-50 border-b border-slate-100 flex flex-wrap items-center justify-between gap-2 text-xs">
                  <div>
                    <b>{b.from_stage}</b> → <b>{b.to_stage}</b> · giao lúc {fmtTime(b.created_at)} · {b.created_by_name || '—'} · {b.rows.length} dòng
                  </div>
                  {canSave && (
                    <button type="button" className={btnPrimary} disabled={busy} onClick={() => confirmRows(b.rows)}>
                      <Check className="w-3.5 h-3.5" /> Xác nhận cả lô
                    </button>
                  )}
                </div>
                <table className="w-full text-xs">
                  <thead className="text-[10px] text-slate-500 uppercase">
                    <tr className="border-b border-slate-100">
                      <th className="text-left px-4 py-1.5">Chi tiết</th>
                      <th className="text-left px-2">Loại</th>
                      <th className="text-right px-2">Đang chờ</th>
                      <th className="text-right px-2">Xác nhận được</th>
                      <th className="text-right px-2">Số xác nhận</th>
                      <th className="px-4" />
                    </tr>
                  </thead>
                  <tbody>
                    {b.rows.map((r) => (
                      <tr key={r.id} className="border-b border-slate-50">
                        <td className="px-4 py-1.5">
                          <div className="font-semibold text-slate-800">
                            {r.item.part_code} — {r.item.part_name}
                          </div>
                          <div className="text-[10px] text-slate-500">
                            LSX {r.item.lsx} · Mục {r.item.item_no} · SL/ĐH {fmtNum(r.item.qty)}
                            {r.next ? ` · sau đó: ${r.next.stage}` : ''}
                          </div>
                        </td>
                        <td className="px-2">
                          <KindBadge kind={r.kind} />
                          <div className="text-[10px] text-slate-400 mt-0.5">nhận: {plantTqLabel(r.plant)}</div>
                        </td>
                        <td className="px-2 text-right">{fmtNum(r.pend)}</td>
                        <td className="px-2 text-right font-bold">{fmtNum(r.cap)}</td>
                        <td className="px-2 text-right">
                          <input
                            className={cn(inputCls, 'w-20 text-right')}
                            inputMode="decimal"
                            value={qtys[r.id] ?? String(r.cap ?? 0)}
                            onChange={(e) => setQtys((x) => ({ ...x, [r.id]: e.target.value }))}
                            disabled={!canSave}
                          />
                        </td>
                        <td className="px-4 text-right whitespace-nowrap">
                          {canSave && (
                            <>
                              <button type="button" className="text-blue-700 hover:underline mr-3" disabled={busy} onClick={() => confirmRows([r])}>
                                Xác nhận
                              </button>
                              <button
                                type="button"
                                className="text-rose-600 hover:underline"
                                disabled={busy}
                                onClick={() => setRet({ row: r, qty: String(qtyOf(r, Number(r.pend || 0))), note: '' })}
                              >
                                Trả lại
                              </button>
                            </>
                          )}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </Card>
            ))}
          </div>
        ))}

      {view !== 'in' &&
        (loading && !rows.length ? (
          <Loading />
        ) : shownRows.length === 0 ? (
          <Card>
            <Empty text={view === 'rcv' ? 'Không có hàng đã nhận mà chưa báo tiến độ.' : 'Không có hàng bị trả lại cần xem.'} />
          </Card>
        ) : (
          <Card className="overflow-x-auto">
            <table className="w-full text-xs">
              <thead className="text-[10px] text-slate-500 uppercase">
                <tr className="border-b border-slate-100">
                  <th className="text-left px-4 py-2">Chi tiết</th>
                  <th className="text-left px-2">Từ → Đến</th>
                  <th className="text-left px-2">Loại</th>
                  <th className="text-right px-2">{view === 'rcv' ? 'Đã nhận' : 'Trả lại'}</th>
                  {view === 'ret' && <th className="text-left px-2">Lý do</th>}
                  <th className="px-4" />
                </tr>
              </thead>
              <tbody>
                {shownRows.map((r) => (
                  <tr key={r.id} className="border-b border-slate-50">
                    <td className="px-4 py-1.5">
                      <div className="font-semibold text-slate-800">
                        {r.item.part_code} — {r.item.part_name}
                      </div>
                      <div className="text-[10px] text-slate-500">LSX {r.item.lsx} · Mục {r.item.item_no}</div>
                    </td>
                    <td className="px-2">
                      {r.from_stage} → {r.to_stage}
                    </td>
                    <td className="px-2">
                      <KindBadge kind={r.kind} />
                    </td>
                    <td className="px-2 text-right font-bold">{fmtNum(view === 'rcv' ? r.rcv_qty : r.ret_qty)}</td>
                    {view === 'ret' && (
                      <td className="px-2 text-slate-600">
                        {r.last_note} <span className="text-[10px] text-slate-400">· {r.last_by_name} · {fmtTime(r.last_at)}</span>
                      </td>
                    )}
                    <td className="px-4 text-right whitespace-nowrap">
                      {view === 'rcv' && canSave && (
                        <button
                          type="button"
                          className="text-blue-700 hover:underline"
                          disabled={busy || !(Number(r.cap) > 0)}
                          onClick={() =>
                            act('report_received', [{ id: r.id, qty: Number(r.cap), ns: r.next?.stage || null, nv: r.next?.visit || null }], `Đã báo tiến độ ${fmtNum(r.cap)} cái ở ${r.to_stage}.`)
                          }
                        >
                          Báo tiến độ {fmtNum(r.cap)}
                        </button>
                      )}
                      {view === 'ret' && (
                        <button type="button" className="text-slate-700 hover:underline inline-flex items-center gap-1" disabled={busy} onClick={() => act('ack_handovers', [r.id], 'Đã đánh dấu đã xem.')}>
                          <Eye className="w-3 h-3" /> Đã xem
                        </button>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </Card>
        ))}

      {next && (
        <div className="mt-3 text-center">
          <button type="button" className={btnSecondary} onClick={() => load(next)} disabled={loading}>
            {loading ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : null} Xem thêm
          </button>
        </div>
      )}

      <Modal
        open={!!ret}
        title="Trả lại hàng cho công đoạn trước"
        onClose={() => setRet(null)}
        footer={
          <>
            <button type="button" className={btnSecondary} onClick={() => setRet(null)}>
              Thôi
            </button>
            <button
              type="button"
              className={btnPrimary}
              disabled={busy || !ret?.note.trim()}
              onClick={() => {
                if (!ret) return;
                const q = Number(ret.qty.replace(',', '.'));
                act('return_handovers', [{ id: ret.row.id, qty: q, note: ret.note.trim() }], `Đã trả lại ${fmtNum(q)} cái cho ${ret.row.from_stage}.`);
                setRet(null);
              }}
            >
              <Undo2 className="w-3.5 h-3.5" /> Trả lại
            </button>
          </>
        }
      >
        {ret && (
          <>
            <div className="text-xs text-slate-600">
              {ret.row.item.part_code} — {ret.row.item.part_name} · {ret.row.from_stage} → {ret.row.to_stage}. Số trả lại được trừ khỏi tiến độ của {ret.row.from_stage}.
            </div>
            <Field label={`Số lượng (tối đa ${fmtNum(ret.row.pend)})`} required>
              <input className={inputCls} inputMode="decimal" value={ret.qty} onChange={(e) => setRet({ ...ret, qty: e.target.value })} />
            </Field>
            <Field label="Lý do trả lại" required>
              <textarea className={inputCls} rows={3} value={ret.note} onChange={(e) => setRet({ ...ret, note: e.target.value })} />
            </Field>
          </>
        )}
      </Modal>
    </div>
  );
}
