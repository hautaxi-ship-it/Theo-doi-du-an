'use client';

import React, { useState } from 'react';
import { Card, Empty, ErrorBox, Field, Loading, Modal, SuccessBox, Tabs, btnDanger, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { DetailDrawer, PlantBadge } from '@/components/chung';
import { useAuth } from '@/context/AuthContext';
import { rpc } from '@/lib/supabase';
import type { PoDetailData } from '@/types';
import { BB_STATUS, DELAY, FilePanel, LogList, Money, PO_STATUS, StatusBadge, fmtTime, td, th, useAction, useRpc } from './common';
import { PoForm } from './PoForm';

type Tab = 'hm' | 'dot' | 'lsx' | 'bb' | 'comm' | 'file' | 'log';

export function PoDetail({ id, onClose, onChanged }: { id: number; onClose: () => void; onChanged: () => void }) {
  const { can } = useAuth();
  const { data: po, error, reload, setError } = useRpc<PoDetailData>('po_get', { p_id: id });
  const act = useAction();
  const [tab, setTab] = useState<Tab>('hm');
  const [edit, setEdit] = useState(false);
  const [status, setStatus] = useState<'TAM_DUNG' | 'HUY' | null>(null);
  const [reason, setReason] = useState('');
  const [comm, setComm] = useState('');
  const [link, setLink] = useState<{ code: string; qty: Record<number, string> } | null>(null);
  const [warn, setWarn] = useState<string | null>(null);
  const [noi, setNoi] = useState(false);
  const lsxList = useRpc<{ code: string; kind: string; order_name: string | null }[]>(noi ? 'lsx_for_po' : null, { p_id: id });

  const refresh = () => {
    reload();
    onChanged();
  };
  const doStatus = (s: string | null, r: string) => act.run(() => rpc('po_set_status', { p_id: id, p_status: s, p_reason: r })).then((ok) => ok && (setStatus(null), setReason(''), refresh()));

  const chonLsx = (code: string) => {
    const cur = po?.lsx.find((x) => x.code === code);
    setLink({ code, qty: Object.fromEntries((cur?.lines || []).map((l) => [l.line_id, String(l.qty)])) });
  };
  const luuNoi = () =>
    act.run(async () => {
      const r = await rpc<{ warnings: string[] }>('lsx_lines_set', {
        p_code: link!.code,
        p_lines: Object.entries(link!.qty)
          .filter(([, v]) => v !== '' && Number(v) !== 0)
          .map(([line_id, qty]) => ({ line_id: Number(line_id), qty })),
      });
      setWarn(r.warnings.length ? r.warnings.join(' · ') : null);
      setLink(null);
      setNoi(false);
      refresh();
    });

  const canSua = can('po.s') && po?.status !== 'HUY';
  return (
    <DetailDrawer width="sm:max-w-5xl" title={po ? `PO ${po.po_no} · ${po.customer_name}` : 'PO'} onClose={onClose}>
      <ErrorBox message={error || act.error} onClose={() => (setError(null), act.setError(null))} />
      {!po && !error && <Loading />}
      {po && (
        <>
          <div className="flex flex-wrap items-center gap-2">
            <StatusBadge map={PO_STATUS} value={po.status} />
            <PlantBadge plant={po.plant} />
            {po.delay && po.delay !== 'HOAN_THANH' && <StatusBadge map={DELAY} value={po.delay} />}
            {po.status_reason && <span className="text-xs text-slate-500">Lý do: {po.status_reason}</span>}
            <span className="ml-auto flex flex-wrap gap-2">
              {canSua && (
                <>
                  <button type="button" className={btnSecondary} onClick={() => setEdit(true)}>
                    Sửa PO
                  </button>
                  {po.status === 'TAM_DUNG' ? (
                    <button type="button" className={btnSecondary} disabled={act.busy} onClick={() => doStatus(null, '')}>
                      Tiếp tục
                    </button>
                  ) : (
                    <button type="button" className={btnSecondary} onClick={() => setStatus('TAM_DUNG')}>
                      Tạm dừng
                    </button>
                  )}
                  <button type="button" className={btnDanger} onClick={() => setStatus('HUY')}>
                    Hủy PO
                  </button>
                </>
              )}
            </span>
          </div>
          <Card className="p-3 grid sm:grid-cols-3 lg:grid-cols-4 gap-2 text-xs">
            <div>
              <span className="text-slate-400">Khách hàng</span>
              <div className="font-semibold">
                {po.customer_code} · {po.customer_name}
              </div>
              <div className="text-[11px] text-slate-500">{po.attrs.path}</div>
            </div>
            <div>
              <span className="text-slate-400">Ngày PO · Đầu mối</span>
              <div className="font-semibold">
                {fmtDate(po.po_date)} · {po.plant}
              </div>
              <div className="text-[11px] text-slate-500">{po.project}</div>
            </div>
            <div>
              <span className="text-slate-400">Đã giao (BBGH đã duyệt)</span>
              <div className="font-semibold">
                {fmtNum(po.delivered, 2)} / {fmtNum(po.qty, 2)} · tiến độ {po.pct}%
              </div>
              <div className="text-[11px] text-slate-500">Người nhập: {po.created_name}</div>
            </div>
            {po.can_gia && (
              <div>
                <span className="text-slate-400">Giá trị</span>
                <div className="font-semibold">
                  <Money usd={po.value_usd} vnd={po.value_vnd} />
                </div>
              </div>
            )}
            {po.note && <div className="sm:col-span-3 lg:col-span-4 text-slate-600">Ghi chú: {po.note}</div>}
          </Card>
          <SuccessBox message={warn && `Đã lưu. Cảnh báo: ${warn}`} onClose={() => setWarn(null)} />
          <Tabs<Tab>
            value={tab}
            onChange={setTab}
            tabs={[
              { id: 'hm', label: 'Hạng mục', count: po.lines.length },
              { id: 'dot', label: 'Đợt giao', count: po.batches.length },
              { id: 'lsx', label: 'LSX', count: po.lsx.length },
              { id: 'bb', label: 'BBGH', count: po.notes.length },
              { id: 'comm', label: 'Trao đổi với khách', count: po.comms.length },
              { id: 'file', label: 'Hồ sơ', count: po.files.length },
              { id: 'log', label: 'Nhật ký' },
            ]}
          />

          {tab === 'hm' && (
            <div className="overflow-x-auto">
              <table className="w-full">
                <thead>
                  <tr className="border-b border-slate-200">
                    {['#', 'Hạng mục', 'Số lượng', 'Hạn giao', 'SL LSX loạt', 'Sản xuất', 'Sẵn sàng giao (gợi ý)', 'Đã giao', ...(po.can_gia ? ['Đơn giá'] : [])].map((h) => (
                      <th key={h} className={th}>
                        {h}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {po.lines.map((l) => (
                    <tr key={l.id} className="border-b border-slate-100">
                      <td className={td}>{l.seq}</td>
                      <td className={td}>
                        <b>{l.name}</b>
                        {l.code && <div className="text-[11px] text-slate-400">{l.code}</div>}
                      </td>
                      <td className={td}>
                        {fmtNum(l.qty, 2)} {l.unit}
                      </td>
                      <td className={td}>{fmtDate(l.due)}</td>
                      <td className={`${td} ${l.qty_l > l.qty ? 'text-amber-600 font-bold' : ''}`} title={l.qty_l > l.qty ? 'Vượt số lượng PO' : ''}>
                        {fmtNum(l.qty_l, 2)}
                      </td>
                      <td className={td}>{l.prod}%</td>
                      <td className={td}>{l.ready > 0 ? fmtNum(l.ready, 2) : '—'}</td>
                      <td className={td}>{fmtNum(l.delivered, 2)}</td>
                      {po.can_gia && (
                        <td className={td}>
                          <Money usd={l.price_usd} vnd={l.price_vnd} />
                        </td>
                      )}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}

          {tab === 'dot' && (
            <div className="space-y-2">
              {po.batches.map((b) => (
                <Card key={b.id} className="p-3">
                  <div className="flex flex-wrap items-center gap-2 text-xs">
                    <b>
                      Đợt {b.no} · hạn {fmtDate(b.due)}
                    </b>
                    <StatusBadge map={DELAY} value={b.delay} />
                    {b.done && <span className="text-slate-500">Giao đủ ngày {fmtDate(b.done_date)} — {b.on_time ? 'đúng hạn' : 'trễ hạn'}</span>}
                    {b.note && <span className="text-slate-500">· {b.note}</span>}
                  </div>
                  <ul className="mt-1 text-xs text-slate-600">
                    {b.lines.map((l) => (
                      <li key={l.line_id}>
                        {l.name}: đã giao {fmtNum(l.delivered, 2)} / {fmtNum(l.qty, 2)} {l.unit}
                        {l.noted > l.delivered && <span className="text-amber-600"> · {fmtNum(l.noted - l.delivered, 2)} đang chờ duyệt BBGH</span>}
                      </li>
                    ))}
                  </ul>
                </Card>
              ))}
            </div>
          )}

          {tab === 'lsx' && (
            <div className="space-y-2">
              {po.lsx.length === 0 && <Empty text="Chưa có LSX nào nối với PO" />}
              {po.lsx.map((x) => (
                <Card key={x.code} className="p-3 text-xs">
                  <div className="flex flex-wrap items-center gap-2">
                    <b className="font-mono">{x.code}</b>
                    <span className="text-slate-500">{x.order_name}</span>
                    <span className="ml-auto text-slate-500">Tiến độ {x.pct}%</span>
                    {can('po.s') && x.status !== 'HUY' && (
                      <button type="button" className={btnSecondary} onClick={() => (setNoi(true), chonLsx(x.code))}>
                        Sửa hạng mục
                      </button>
                    )}
                  </div>
                  <div className="text-slate-600 mt-1">
                    {x.lines.length
                      ? x.lines.map((k) => `${po.lines.find((l) => l.id === k.line_id)?.name}: ${fmtNum(k.qty, 2)}`).join(' · ')
                      : 'Chưa chọn hạng mục (LSX cũ chỉ ghép theo số PO)'}
                  </div>
                </Card>
              ))}
              {(can('po.s') || can('data.t')) && !noi && po.status !== 'HUY' && (
                <button type="button" className={btnSecondary} onClick={() => setNoi(true)}>
                  Nối LSX với hạng mục
                </button>
              )}
              {noi && (
                <Card className="p-3 space-y-2">
                  <Field label="Lệnh sản xuất">
                    <select className={inputCls} value={link?.code || ''} onChange={(e) => chonLsx(e.target.value)}>
                      <option value="">— Chọn LSX —</option>
                      {lsxList.data?.map((x) => (
                        <option key={x.code} value={x.code}>
                          {x.code} {x.order_name}
                        </option>
                      ))}
                    </select>
                  </Field>
                  {link?.code &&
                    po.lines.map((l) => (
                      <div key={l.id} className="flex items-center gap-2 text-xs">
                        <span className="flex-1">
                          {l.name} (PO: {fmtNum(l.qty, 2)} {l.unit})
                        </span>
                        <input type="number" min="0" step="any" className={`${inputCls} w-28`} value={link.qty[l.id] || ''} onChange={(e) => setLink({ ...link, qty: { ...link.qty, [l.id]: e.target.value } })} />
                      </div>
                    ))}
                  <div className="flex gap-2 justify-end">
                    <button type="button" className={btnSecondary} onClick={() => (setNoi(false), setLink(null))}>
                      Đóng
                    </button>
                    <button type="button" className={btnPrimary} disabled={act.busy || !link?.code} onClick={luuNoi}>
                      Lưu
                    </button>
                  </div>
                </Card>
              )}
            </div>
          )}

          {tab === 'bb' && (
            <div className="space-y-1.5">
              {po.notes.length === 0 && <Empty text="Chưa có biên bản giao hàng" />}
              {po.notes.map((n) => (
                <a key={n.id} href={`/bbgh?id=${n.id}`} className="flex flex-wrap items-center gap-2 text-xs border border-slate-200 rounded-lg px-3 py-2 hover:bg-slate-50">
                  <b>{n.doc_no}</b>
                  <StatusBadge map={BB_STATUS} value={n.status} />
                  <span className="text-slate-500">
                    Giao {fmtDate(n.deliver_date)} · SL {fmtNum(n.qty, 2)} · {n.created_name}
                  </span>
                </a>
              ))}
            </div>
          )}

          {tab === 'comm' && (
            <div className="space-y-2">
              {(can('po.t') || can('po.s')) && (
                <div className="flex gap-2 items-start">
                  <textarea className={inputCls} rows={2} placeholder="Nội dung trao đổi với khách…" value={comm} onChange={(e) => setComm(e.target.value)} />
                  <button
                    type="button"
                    className={btnPrimary}
                    disabled={act.busy || !comm.trim()}
                    onClick={() => act.run(() => rpc('po_comm_add', { p_id: id, p_content: comm })).then((ok) => {
                      if (!ok) return;
                      setComm('');
                      reload();
                    })}
                  >
                    Ghi
                  </button>
                </div>
              )}
              {po.comms.length === 0 && <Empty text="Chưa có ghi chú" />}
              {po.comms.map((c) => (
                <div key={c.id} className="text-xs border-b border-slate-100 pb-1.5">
                  <div className="text-slate-400">
                    {c.by_name} · {fmtTime(c.at)}
                  </div>
                  <div className="whitespace-pre-wrap text-slate-700">{c.content}</div>
                </div>
              ))}
            </div>
          )}

          {tab === 'file' && <FilePanel ent="po" entId={id} files={po.files} canEdit={can('po.t') || can('po.s')} onChange={reload} />}
          {tab === 'log' && <LogList logs={po.logs} />}

          {edit && <PoForm kind="po" po={po} canGia={po.can_gia} onClose={() => setEdit(false)} onSaved={() => (setEdit(false), refresh())} />}
          <Modal
            open={!!status}
            title={status === 'HUY' ? 'Hủy PO' : 'Tạm dừng PO'}
            onClose={() => setStatus(null)}
            footer={
              <>
                <button type="button" className={btnSecondary} onClick={() => setStatus(null)}>
                  Đóng
                </button>
                <button type="button" className={btnDanger} disabled={act.busy || !reason.trim()} onClick={() => doStatus(status, reason)}>
                  Xác nhận
                </button>
              </>
            }
          >
            <ErrorBox message={act.error} />
            <Field label="Lý do" required>
              <textarea className={inputCls} rows={3} value={reason} onChange={(e) => setReason(e.target.value)} />
            </Field>
          </Modal>
        </>
      )}
    </DetailDrawer>
  );
}
