'use client';

// Trang chi tiết PO (/po/[id]): phần đầu, vòng đời 6 giai đoạn, các tab.
import React, { useState } from 'react';
import { AlertTriangle, ArrowLeft, Check } from 'lucide-react';
import { Card, Countdown, EmptyState, PlantBadge, Skeleton, StatusChip, Tabs, WarningChip } from '@/components/chung';
import { ErrorBox, Field, Modal, btnDanger, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { PoDetailData, PoStage } from '@/types';
import { BB_STATUS, DELAY, FilePanel, LogList, NhanPhapNhan, PO_STAGES, PO_STATUS, StatusBadge, fmtTime, fmtUsd, fmtVnd, soLuong, useAction, useRpc } from '../common';
import { PoForm, today } from '../PoForm';
import { PoLsx } from './PoLsx';
import { PoRuiRo } from './PoRuiRo';
import { PoTongQuan } from './PoTongQuan';

type Tab = 'tq' | 'bom' | 'lsx' | 'vt' | 'pr' | 'io' | 'kh' | 'bb' | 'rr' | 'comm' | 'file' | 'log';

/** Tab chờ phân hệ khác: khi làm phân hệ đó chỉ cần thay EmptyState bằng bảng dữ liệu */
const SAP_CO: Partial<Record<Tab, { text: string; hint: string }>> = {
  bom: { text: 'Sắp có (phân hệ Kỹ thuật)', hint: 'Bản vẽ, BOM và phiên bản hồ sơ kỹ thuật của các hạng mục trong PO.' },
  vt: { text: 'Sắp có (phân hệ Kho)', hint: 'Nhu cầu vật tư theo BOM và tồn kho.' },
  pr: { text: 'Sắp có (phân hệ Kho)', hint: 'Đề nghị mua phát sinh cho PO.' },
  io: { text: 'Sắp có (phân hệ Đơn hàng nội bộ)', hint: 'IO giữa THCK, NMK, TBCD thuộc các LSX của PO.' },
};

export function PoPage({ id }: { id: number }) {
  const { can } = useAuth();
  const { data: po, error, reload, setError } = useRpc<PoDetailData>('po_get', { p_id: id });
  const act = useAction();
  const [tab, setTab] = useState<Tab>('tq');
  const [edit, setEdit] = useState(false);
  const [status, setStatus] = useState<'TAM_DUNG' | 'HUY' | null>(null);
  const [stage, setStage] = useState<PoStage | null>(null);
  const [reason, setReason] = useState('');
  const [comm, setComm] = useState('');

  const back = (
    <a href="/po" className="inline-flex items-center gap-1.5 text-xs font-semibold text-slate-600 hover:text-blue-700">
      <ArrowLeft className="w-4 h-4" /> Danh sách PO
    </a>
  );
  if (!po)
    return (
      <div className="space-y-3">
        {back}
        <ErrorBox message={error} />
        {!error && <Skeleton />}
      </div>
    );

  const dongModal = () => {
    setStatus(null);
    setStage(null);
    setReason('');
    act.setError(null);
  };
  const xong = (ok: unknown) => {
    if (!ok) return;
    dongModal();
    reload();
  };
  const doStatus = (s: string | null, r: string) => act.run(() => rpc('po_set_status', { p_id: id, p_status: s, p_reason: r })).then(xong);
  const doStage = (s: PoStage | null, r: string) => act.run(() => rpc('po_stage_set', { p_id: id, p_stage: s, p_reason: r })).then(xong);

  const canSua = can('po.s') && po.status !== 'HUY';
  const dung = po.status === 'TAM_DUNG' || po.status === 'HUY';
  const cur = PO_STAGES.indexOf(po.stage);
  const nSap = (t: Tab) => ({ id: t, label: { bom: 'Hồ sơ KT & BOM', vt: 'Vật tư & Tồn kho', pr: 'Đề nghị mua (PR)', io: 'Đơn hàng nội bộ (IO)' }[t as 'bom']! });
  const sapCo = SAP_CO[tab];

  return (
    <div className="space-y-3 sm:space-y-4">
      {back}
      <ErrorBox message={error || act.error} onClose={() => (setError(null), act.setError(null))} />

      <Card className="p-3 sm:p-5 space-y-4">
        <div className="flex flex-col lg:flex-row lg:items-start justify-between gap-3">
          <div className="min-w-0 space-y-1.5">
            <div className="flex flex-wrap items-center gap-2">
              <span className="text-lg sm:text-xl font-black text-slate-900 break-all">{po.po_no}</span>
              <StatusBadge map={PO_STATUS} value={po.status} />
              <span className="inline-flex items-center gap-1 text-xs font-bold text-slate-600">
                NM chủ trì: <PlantBadge plant={po.plant} />
              </span>
              {po.chi_phap_nhan && <NhanPhapNhan />}
              <WarningChip level={po.delay} />
            </div>
            <h1 className="text-base sm:text-lg font-bold text-blue-700">{po.project || po.main_line}</h1>
            <p className="text-xs text-slate-500">
              Khách hàng: <b className="text-slate-800">{po.customer_name}</b> ({po.customer_code})
              <span className="hidden sm:inline"> · {po.attrs.path}</span>
            </p>
            {canSua && (
              <div className="flex flex-wrap gap-2 pt-1">
                <button type="button" className={btnSecondary} onClick={() => setEdit(true)}>
                  Sửa PO
                </button>
                {po.status === 'TAM_DUNG' ? (
                  <button type="button" className={btnSecondary} disabled={act.busy} onClick={() => doStatus(null, '')}>
                    Tiếp tục
                  </button>
                ) : (
                  <>
                    <button type="button" className={btnSecondary} onClick={() => setStatus('TAM_DUNG')}>
                      Tạm dừng
                    </button>
                    <button type="button" className={btnSecondary} onClick={() => setStage(po.stage)}>
                      Chỉnh giai đoạn
                    </button>
                  </>
                )}
                <button type="button" className={btnDanger} onClick={() => setStatus('HUY')}>
                  Hủy PO
                </button>
              </div>
            )}
          </div>
          <div className={cn('grid gap-3 sm:gap-5 rounded-xl border border-slate-200 bg-slate-50 p-3 shrink-0', po.can_gia ? 'grid-cols-3' : 'grid-cols-2')}>
            <div>
              <div className="text-[11px] text-slate-500">Quy mô đơn hàng</div>
              <div className="text-sm sm:text-base font-bold text-slate-900">{soLuong(po.units)}</div>
              <div className="text-[11px] text-slate-500">
                Đã giao {fmtNum(po.delivered, 2)} / {fmtNum(po.qty, 2)}
              </div>
            </div>
            {po.can_gia && (
              <div>
                <div className="text-[11px] text-slate-500">Tổng giá trị</div>
                {po.value_usd == null && po.value_vnd == null ? (
                  <div className="text-sm font-bold text-slate-400">—</div>
                ) : (
                  <>
                    {po.value_usd != null && <div className="text-sm sm:text-base font-bold text-blue-700">{fmtUsd(po.value_usd)}</div>}
                    {po.value_vnd != null && <div className="text-sm sm:text-base font-bold text-blue-700">{fmtVnd(po.value_vnd)}</div>}
                  </>
                )}
              </div>
            )}
            <div>
              <div className="text-[11px] text-slate-500">Hạn giao hàng</div>
              <div className="text-sm sm:text-base font-bold text-slate-900">{po.due ? fmtDate(po.due) : '—'}</div>
              {po.stage === 'HOAN_THANH' ? <StatusChip tone="xong">Đã hoàn thành</StatusChip> : po.status !== 'HUY' && <Countdown due={po.due} today={today()} />}
            </div>
          </div>
        </div>

        <div>
          <div className="flex flex-wrap items-center justify-between gap-2 mb-2">
            <span className="text-xs font-bold text-slate-700 uppercase tracking-wide">Vòng đời đơn hàng</span>
            <span className="text-xs font-bold text-blue-700">Tiến độ thực tế: {po.pct}%</span>
          </div>
          <ol className="flex lg:grid lg:grid-cols-6 gap-2 overflow-x-auto pb-1">
            {PO_STAGES.map((s, i) => {
              const hienTai = i === cur;
              const qua = i < cur || (hienTai && s === 'HOAN_THANH');
              return (
                <li
                  key={s}
                  aria-current={hienTai ? 'step' : undefined}
                  className={cn(
                    'min-w-[130px] lg:min-w-0 shrink-0 rounded-xl border p-2.5',
                    hienTai ? (dung ? 'border-amber-400 bg-amber-50' : 'bg-blue-600 border-blue-600 text-white') : qua ? 'border-blue-300 bg-blue-50 text-blue-800' : 'border-slate-200 text-slate-400'
                  )}
                >
                  <div className="flex items-center justify-between text-[10px] font-bold">
                    <span>Giai đoạn {i + 1}</span>
                    {qua && <Check className="w-3.5 h-3.5" aria-label="Đã qua" />}
                  </div>
                  <div className="text-xs font-bold leading-snug">{PO_STATUS[s][0]}</div>
                  <div className={cn('text-[10px] mt-0.5', hienTai && !dung ? 'text-white/80' : 'text-slate-400')}>{i <= cur && po.stage_dates[s] ? fmtDate(po.stage_dates[s]) : ' '}</div>
                </li>
              );
            })}
          </ol>
          {po.stage_manual && (
            <div className="mt-2 text-[11px] text-slate-500">
              Giai đoạn chỉnh tay bởi {po.stage_by_name} ({po.stage_at ? fmtTime(po.stage_at) : ''}): {po.stage_reason}
              {canSua && !po.stage_suggest && (
                <button type="button" className="ml-2 font-bold text-blue-700 hover:underline" disabled={act.busy} onClick={() => doStage(null, '')}>
                  Dùng giai đoạn tự tính
                </button>
              )}
            </div>
          )}
          {po.stage_suggest && (
            <div className="mt-2 p-3 rounded-xl border border-amber-300 bg-amber-50 flex flex-wrap items-center gap-2 text-xs text-amber-800">
              <AlertTriangle className="w-4 h-4 shrink-0" />
              <span>
                Dữ liệu đã thay đổi: giai đoạn tự tính hiện là <b>{PO_STATUS[po.stage_auto][0]}</b>.
              </span>
              {canSua && (
                <button type="button" className={cn(btnSecondary, 'ml-auto')} disabled={act.busy} onClick={() => doStage(null, '')}>
                  Dùng giai đoạn tự tính
                </button>
              )}
            </div>
          )}
          {(dung || po.delay === 'TRE' || po.delay === 'NGUY_CO') && (
            <div
              className={cn(
                'mt-2 p-3 rounded-xl border flex flex-wrap items-center gap-2 text-xs',
                po.delay === 'TRE' ? 'border-rose-300 bg-rose-50 text-rose-800' : 'border-amber-300 bg-amber-50 text-amber-800'
              )}
            >
              <AlertTriangle className="w-4 h-4 shrink-0" />
              <span className="font-semibold">
                {dung ? `${PO_STATUS[po.status][0]}: ${po.status_reason}` : `${DELAY[po.delay!][0]}: có đợt giao ${po.delay === 'TRE' ? 'đã quá hạn' : 'có nguy cơ trễ'}.`}
              </span>
              <button type="button" className="ml-auto font-bold underline" onClick={() => setTab('rr')}>
                Xem bất cập
              </button>
            </div>
          )}
        </div>
      </Card>

      <Tabs<Tab>
        cuon
        value={tab}
        onChange={setTab}
        tabs={[
          { id: 'tq', label: 'Tổng quan' },
          nSap('bom'),
          { id: 'lsx', label: 'Lệnh sản xuất (LSX)', count: po.lsx.length },
          nSap('vt'),
          nSap('pr'),
          nSap('io'),
          { id: 'kh', label: 'Kế hoạch giao hàng', count: po.batches.length },
          { id: 'bb', label: 'Biên bản giao hàng', count: po.notes.length },
          { id: 'rr', label: 'Bất cập & Rủi ro', count: po.n_risk_open },
          { id: 'comm', label: 'Trao đổi với khách', count: po.comms.length },
          { id: 'file', label: 'Hồ sơ', count: po.files.length },
          { id: 'log', label: 'Nhật ký', count: po.logs.length },
        ]}
      />

      {tab === 'tq' && <PoTongQuan po={po} onRuiRo={() => setTab('rr')} />}
      {tab !== 'tq' && (
        <Card className="p-3 sm:p-4 min-h-[240px]">
          {sapCo && <EmptyState text={sapCo.text} hint={sapCo.hint} />}
          {tab === 'lsx' && <PoLsx po={po} onChanged={reload} />}
          {tab === 'rr' && <PoRuiRo po={po} onChanged={reload} />}
          {tab === 'kh' && (
            <div className="space-y-3">
              {po.batches.map((b) => (
                <div key={b.id} className="rounded-xl border border-slate-200 p-3 space-y-2">
                  <div className="flex flex-wrap items-center gap-2 text-xs">
                    <b>
                      Đợt {b.no} · hạn {fmtDate(b.due)}
                    </b>
                    <StatusBadge map={DELAY} value={b.delay} />
                    {b.done ? (
                      <span className="text-slate-500">
                        Giao đủ ngày {fmtDate(b.done_date)} — {b.on_time ? 'đúng hạn' : 'trễ hạn'}
                      </span>
                    ) : (
                      <Countdown due={b.due} today={today()} />
                    )}
                    {b.note && <span className="text-slate-500">· {b.note}</span>}
                    {!b.done && !dung && can('bbgh.lap') && (
                      <a className={cn(btnSecondary, 'ml-auto')} href={`/bbgh?po=${po.id}&dot=${b.id}`}>
                        Lập BBGH
                      </a>
                    )}
                  </div>
                  <div className="overflow-x-auto">
                    <table className="w-full text-xs">
                      <thead>
                        <tr className="text-[10px] uppercase text-slate-500 text-right">
                          <th className="text-left py-1 pr-3">Hạng mục</th>
                          <th className="px-2">Kế hoạch</th>
                          <th className="px-2">Đã giao</th>
                          <th className="px-2">Sẵn sàng</th>
                          <th className="pl-2">Còn lại</th>
                        </tr>
                      </thead>
                      <tbody>
                        {b.lines.map((l) => (
                          <tr key={l.line_id} className="border-t border-slate-100 text-right">
                            <td className="text-left py-1 pr-3">
                              {l.name} <span className="text-slate-400">({l.unit})</span>
                              {l.noted > l.delivered && <div className="text-amber-600 text-[11px]">{fmtNum(l.noted - l.delivered, 2)} đang chờ duyệt BBGH</div>}
                            </td>
                            <td className="px-2">{fmtNum(l.qty, 2)}</td>
                            <td className="px-2">{fmtNum(l.delivered, 2)}</td>
                            <td className="px-2">{fmtNum(Math.min(l.ready, Math.max(0, l.qty - l.delivered)), 2)}</td>
                            <td className="pl-2 font-bold">{fmtNum(Math.max(0, l.qty - l.delivered), 2)}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              ))}
            </div>
          )}
          {tab === 'bb' && (
            <div className="space-y-1.5">
              {po.notes.length === 0 && <EmptyState text="Chưa có biên bản giao hàng" />}
              {po.notes.map((n) => (
                <a key={n.id} href={`/bbgh?id=${n.id}`} className="flex flex-wrap items-center gap-2 text-xs border border-slate-200 rounded-lg px-3 py-2 hover:border-blue-400">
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
                    onClick={() =>
                      act.run(() => rpc('po_comm_add', { p_id: id, p_content: comm })).then((ok) => {
                        if (!ok) return;
                        setComm('');
                        reload();
                      })
                    }
                  >
                    Ghi
                  </button>
                </div>
              )}
              {po.comms.length === 0 && <EmptyState text="Chưa có ghi chú trao đổi" />}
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
        </Card>
      )}

      {edit && <PoForm kind="po" po={po} canGia={po.can_gia} onClose={() => setEdit(false)} onSaved={() => (setEdit(false), reload())} />}
      <Modal
        open={!!status || !!stage}
        title={stage ? 'Chỉnh giai đoạn' : status === 'HUY' ? 'Hủy PO' : 'Tạm dừng PO'}
        onClose={dongModal}
        footer={
          <>
            <button type="button" className={btnSecondary} onClick={dongModal}>
              Đóng
            </button>
            <button
              type="button"
              className={stage ? btnPrimary : btnDanger}
              disabled={act.busy || !reason.trim()}
              onClick={() => (stage ? doStage(stage, reason) : doStatus(status, reason))}
            >
              Xác nhận
            </button>
          </>
        }
      >
        <ErrorBox message={act.error} />
        {stage && (
          <Field label="Giai đoạn" hint={`Phần mềm tự tính: ${PO_STATUS[po.stage_auto][0]}`}>
            <select className={inputCls} value={stage} onChange={(e) => setStage(e.target.value as PoStage)}>
              {PO_STAGES.map((s) => (
                <option key={s} value={s}>
                  {PO_STATUS[s][0]}
                </option>
              ))}
            </select>
          </Field>
        )}
        <Field label="Lý do" required>
          <textarea className={inputCls} rows={3} maxLength={500} value={reason} onChange={(e) => setReason(e.target.value)} />
        </Field>
      </Modal>
    </div>
  );
}
