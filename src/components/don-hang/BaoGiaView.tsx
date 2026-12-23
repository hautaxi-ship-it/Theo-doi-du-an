'use client';

import React, { useState } from 'react';
import { Plus } from 'lucide-react';
import { Card, Empty, ErrorBox, Field, Loading, Modal, PageHeader, btnDanger, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { EmptyState, Skeleton } from '@/components/chung';
import { ScopeSwitcher, usePhamVi } from '@/components/chung';
import { useAuth } from '@/context/AuthContext';
import { rpc } from '@/lib/supabase';
import type { QuoteDetailData, QuoteRow } from '@/types';
import { FilePanel, LogList, Money, QUOTE_STATUS, StatusBadge, td, th, useAction, useRpc, useSubModules } from './common';
import { PoForm, today } from './PoForm';

function BaoGiaDetail({ id, onClose, onChanged }: { id: number; onClose: () => void; onChanged: () => void }) {
  const { can } = useAuth();
  const { data: q, error, reload } = useRpc<QuoteDetailData>('bg_get', { p_id: id });
  const act = useAction();
  const [edit, setEdit] = useState(false);
  const [conv, setConv] = useState<{ po_no: string; po_date: string; due: string } | null>(null);
  const canSua = can('po.s') || can('po.t');
  const status = (s: string) => {
    const reason = s === 'TU_CHOI' ? window.prompt('Lý do khách từ chối (có thể bỏ trống):') : '';
    if (reason === null) return;
    act.run(() => rpc('bg_status', { p_id: id, p_status: s, p_reason: reason })).then((ok) => ok && (reload(), onChanged()));
  };
  return (
    <Modal open width="max-w-4xl" title={q ? `Báo giá ${q.quote_no} · ${q.customer_name}` : 'Báo giá'} onClose={onClose}>
      <ErrorBox message={error || act.error} />
      {!q && !error && <Loading />}
      {q && (
        <>
          <div className="flex flex-wrap items-center gap-2 text-xs">
            <StatusBadge map={QUOTE_STATUS} value={q.status} />
            <span className="text-slate-500">
              {fmtDate(q.quote_date)} · hiệu lực đến {fmtDate(q.valid_to)} · {q.plant} · {q.project}
            </span>
            {q.reject_reason && <span className="text-rose-600">Lý do: {q.reject_reason}</span>}
            <span className="ml-auto flex flex-wrap gap-2">
              {canSua && q.status === 'NHAP' && (
                <>
                  <button type="button" className={btnSecondary} onClick={() => setEdit(true)}>
                    Sửa
                  </button>
                  <button type="button" className={btnPrimary} disabled={act.busy} onClick={() => status('DA_GUI')}>
                    Đã gửi khách
                  </button>
                </>
              )}
              {canSua && q.status === 'DA_GUI' && (
                <>
                  <button type="button" className={btnPrimary} disabled={act.busy} onClick={() => status('CHAP_NHAN')}>
                    Khách chấp nhận
                  </button>
                  <button type="button" className={btnDanger} disabled={act.busy} onClick={() => status('TU_CHOI')}>
                    Khách từ chối
                  </button>
                </>
              )}
              {can('po.t') && q.status === 'CHAP_NHAN' && !q.po_id && (
                <button type="button" className={btnPrimary} onClick={() => setConv({ po_no: '', po_date: today(), due: '' })}>
                  Chuyển thành PO
                </button>
              )}
              {q.po_id && (
                <a className={btnSecondary} href={`/po/${q.po_id}`}>
                  Mở PO
                </a>
              )}
            </span>
          </div>
          {q.can_gia && (
            <div className="text-xs">
              Giá trị: <b>{<Money usd={q.value_usd} vnd={q.value_vnd} />}</b>
            </div>
          )}
          <table className="w-full">
            <thead>
              <tr className="border-b border-slate-200">
                {['Hạng mục', 'Số lượng', 'Hạn giao', ...(q.can_gia ? ['Đơn giá'] : [])].map((h) => (
                  <th key={h} className={th}>
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {q.lines.map((l) => (
                <tr key={l.id} className="border-b border-slate-100">
                  <td className={td}>{l.name}</td>
                  <td className={td}>
                    {fmtNum(l.qty, 2)} {l.unit}
                  </td>
                  <td className={td}>{fmtDate(l.due)}</td>
                  {q.can_gia && (
                    <td className={td}>
                      <Money usd={l.price_usd} vnd={l.price_vnd} />
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
          <div className="text-xs font-bold text-slate-700">Hồ sơ đính kèm</div>
          <FilePanel ent="bg" entId={id} files={q.files} canEdit={canSua} onChange={reload} />
          <div className="text-xs font-bold text-slate-700">Nhật ký</div>
          <LogList logs={q.logs} />
          {edit && <PoForm kind="bg" quote={q} canGia={q.can_gia} onClose={() => setEdit(false)} onSaved={() => (setEdit(false), reload(), onChanged())} />}
          <Modal
            open={!!conv}
            title="Chuyển thành PO"
            onClose={() => setConv(null)}
            footer={
              <button
                type="button"
                className={btnPrimary}
                disabled={act.busy}
                onClick={() => act.run(() => rpc('bg_convert', { p_id: id, p: conv })).then((ok) => ok && (setConv(null), reload(), onChanged()))}
              >
                Tạo PO
              </button>
            }
          >
            <ErrorBox message={act.error} />
            {conv && (
              <>
                <Field label="Số PO của khách" required>
                  <input className={inputCls} value={conv.po_no} onChange={(e) => setConv({ ...conv, po_no: e.target.value })} />
                </Field>
                <Field label="Ngày PO" required>
                  <input type="date" className={inputCls} value={conv.po_date} onChange={(e) => setConv({ ...conv, po_date: e.target.value })} />
                </Field>
                <Field label="Hạn giao" hint="Dùng cho hạng mục trong báo giá chưa có hạn">
                  <input type="date" className={inputCls} value={conv.due} onChange={(e) => setConv({ ...conv, due: e.target.value })} />
                </Field>
              </>
            )}
          </Modal>
        </>
      )}
    </Modal>
  );
}

export function BaoGiaView() {
  const sub = useSubModules();
  if (sub === null) return <Skeleton />;
  if (!sub.bao_gia)
    return (
      <div>
        <PageHeader title="Báo giá" />
        <Card>
          <EmptyState text="Phân hệ Báo giá tạm chưa dùng" hint="Dữ liệu đã có được giữ nguyên. Quản trị viên bật lại ở Tổng quan đơn hàng › Thiết lập." />
        </Card>
      </div>
    );
  return <BaoGiaList />;
}

function BaoGiaList() {
  const { can } = useAuth();
  const { data, error, loading, reload } = useRpc<{ can_gia: boolean; rows: QuoteRow[] }>('bg_list');
  const [open, setOpen] = useState<number | null>(null);
  const [add, setAdd] = useState(false);
  const pv = usePhamVi();
  const rows = data?.rows.filter((r) => pv.trongPv(r.plant));
  return (
    <div>
      <ScopeSwitcher />
      <PageHeader
        title="Báo giá"
        actions={
          can('po.t') && (
            <button type="button" className={btnPrimary} onClick={() => setAdd(true)}>
              <Plus className="w-3.5 h-3.5" /> Lập báo giá
            </button>
          )
        }
      />
      <ErrorBox message={error} />
      <Card className="overflow-x-auto">
        {loading && !data && <Loading />}
        {rows && rows.length === 0 && <Empty text="Chưa có báo giá" />}
        {data && !!rows?.length && (
          <table className="w-full">
            <thead>
              <tr className="border-b border-slate-200">
                {['Số báo giá', 'Khách hàng', 'Ngày', 'Nhà máy', 'Trạng thái', ...(data.can_gia ? ['Giá trị'] : [])].map((h) => (
                  <th key={h} className={th}>
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={r.id} className="border-b border-slate-100 hover:bg-slate-50 cursor-pointer" onClick={() => setOpen(r.id)}>
                  <td className={td}>
                    <b className="text-blue-700">{r.quote_no}</b>
                  </td>
                  <td className={td}>
                    {r.customer_name}
                    <div className="text-[11px] text-slate-400">{r.project}</div>
                  </td>
                  <td className={td}>{fmtDate(r.quote_date)}</td>
                  <td className={td}>{r.plant}</td>
                  <td className={td}>
                    <StatusBadge map={QUOTE_STATUS} value={r.status} />
                  </td>
                  {data.can_gia && (
                    <td className={td}>
                      <Money usd={r.value_usd} vnd={r.value_vnd} />
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </Card>
      {open && <BaoGiaDetail id={open} onClose={() => setOpen(null)} onChanged={reload} />}
      {add && <PoForm kind="bg" canGia={!!data?.can_gia} onClose={() => setAdd(false)} onSaved={(id) => (setAdd(false), reload(), setOpen(id))} />}
    </div>
  );
}
