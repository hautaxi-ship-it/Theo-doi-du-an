'use client';

import React, { useEffect, useState } from 'react';
import { Download, FileSpreadsheet, Plus, Upload } from 'lucide-react';
import { Card, Empty, ErrorBox, Loading, PageHeader, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { buildTemplate, downloadBytes, exportSheet } from '@/lib/dh-excel';
import { rpc } from '@/lib/supabase';
import type { DhLists, KhTree, PoRow } from '@/types';
import { DELAY, Money, PLANTS, PO_STATUS, StatusBadge, flatTree, td, th, thut, useAction, useRpc } from './common';
import { PoDetail } from './PoDetail';
import { PoForm, today } from './PoForm';
import { PoImport } from './PoImport';

export function PoView() {
  const { can } = useAuth();
  const [f, setF] = useState({ q: '', node_id: '', plant: '', status: '', delay: '' });
  const [q, setQ] = useState('');
  const { data, error, loading, reload, setError } = useRpc<{ can_gia: boolean; rows: PoRow[] }>('po_list', { p: f });
  const tree = useRpc<KhTree>('kh_tree');
  const [open, setOpen] = useState<number | null>(null);
  const [add, setAdd] = useState(false);
  const [imp, setImp] = useState(false);
  const act = useAction();

  useEffect(() => {
    const id = Number(new URLSearchParams(window.location.search).get('id'));
    if (id) setOpen(id);
  }, []);
  useEffect(() => {
    const t = setTimeout(() => setF((x) => (x.q === q ? x : { ...x, q })), 350);
    return () => clearTimeout(t);
  }, [q]);

  const set = (k: keyof typeof f, v: string) => setF((x) => ({ ...x, [k]: v }));
  const mau = () =>
    act.run(async () => {
      const l = await rpc<DhLists>('dh_lists');
      downloadBytes(buildTemplate(l), 'mau-nhap-PO.xlsx');
    });
  const xuat = () =>
    exportSheet(
      (data?.rows || []).map((r) => ({
        'Số PO': r.po_no,
        'Mã khách': r.customer_code,
        'Khách hàng': r.customer_name,
        'Nhóm khách': r.attrs.path,
        'Ngày PO': fmtDate(r.po_date),
        'Đầu mối': r.plant,
        'Dự án': r.project,
        'Trạng thái': PO_STATUS[r.status][0],
        'Cảnh báo': r.delay ? DELAY[r.delay][0] : '',
        'Số lượng': r.qty,
        'Đã giao': r.delivered,
        'Tiến độ %': r.pct,
        'Hạn gần nhất': r.next_due ? fmtDate(r.next_due) : '',
        // chỉ có cột tiền khi máy chủ trả số tiền (quyền po.gia)
        ...(data?.can_gia ? { 'Giá trị USD': r.value_usd, 'Giá trị VNĐ': r.value_vnd } : {}),
      })),
      'PO',
      `PO-${today()}.xlsx`
    );

  const sel = `${inputCls} sm:w-auto`;
  return (
    <div>
      <PageHeader
        title="PO khách hàng"
        subtitle={data ? `${data.rows.length} PO` : undefined}
        actions={
          <>
            {can('po.xl') && (
              <>
                <button type="button" className={btnSecondary} disabled={act.busy} onClick={mau}>
                  <Download className="w-3.5 h-3.5" /> Tải file mẫu
                </button>
                {can('po.t') && (
                  <button type="button" className={btnSecondary} onClick={() => setImp(true)}>
                    <Upload className="w-3.5 h-3.5" /> Nhập từ Excel
                  </button>
                )}
                <button type="button" className={btnSecondary} onClick={xuat} disabled={!data?.rows.length}>
                  <FileSpreadsheet className="w-3.5 h-3.5" /> Xuất Excel
                </button>
              </>
            )}
            {can('po.t') && (
              <button type="button" className={btnPrimary} onClick={() => setAdd(true)}>
                <Plus className="w-3.5 h-3.5" /> Thêm PO
              </button>
            )}
          </>
        }
      />
      <ErrorBox message={error || act.error} onClose={() => (setError(null), act.setError(null))} />
      <div className="flex flex-col sm:flex-row flex-wrap gap-2 mb-3">
        <input className={`${inputCls} sm:w-60`} placeholder="Tìm số PO, khách, dự án…" value={q} onChange={(e) => setQ(e.target.value)} />
        <select className={sel} value={f.node_id} onChange={(e) => set('node_id', e.target.value)}>
          <option value="">Mọi nhóm khách</option>
          {flatTree(tree.data?.nodes || []).map((n) => (
            <option key={n.id} value={n.id}>
              {thut(n.depth)}
              {n.name}
            </option>
          ))}
        </select>
        <select className={sel} value={f.plant} onChange={(e) => set('plant', e.target.value)}>
          <option value="">Mọi nhà máy</option>
          {PLANTS.map((p) => (
            <option key={p}>{p}</option>
          ))}
        </select>
        <select className={sel} value={f.status} onChange={(e) => set('status', e.target.value)}>
          <option value="">Mọi trạng thái</option>
          {Object.entries(PO_STATUS).map(([k, v]) => (
            <option key={k} value={k}>
              {v[0]}
            </option>
          ))}
        </select>
        <select className={sel} value={f.delay} onChange={(e) => set('delay', e.target.value)}>
          <option value="">Mọi cảnh báo</option>
          <option value="TRE">Trễ hạn</option>
          <option value="NGUY_CO">Nguy cơ trễ</option>
        </select>
      </div>
      <Card className="overflow-x-auto">
        {loading && !data && <Loading />}
        {data && data.rows.length === 0 && <Empty text="Không có PO phù hợp" />}
        {!!data?.rows.length && (
          <table className="w-full">
            <thead>
              <tr className="border-b border-slate-200">
                {['Số PO', 'Khách hàng', 'Đầu mối', 'Hạn gần nhất', 'Đã giao', 'Tiến độ', 'Trạng thái', ...(data.can_gia ? ['Giá trị'] : [])].map((h) => (
                  <th key={h} className={th}>
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {data.rows.map((r) => (
                <tr key={r.id} className="border-b border-slate-100 hover:bg-slate-50 cursor-pointer" onClick={() => setOpen(r.id)}>
                  <td className={td}>
                    <b className="text-blue-700">{r.po_no}</b>
                    <div className="text-[11px] text-slate-400">{fmtDate(r.po_date)}</div>
                  </td>
                  <td className={td}>
                    {r.customer_name}
                    <div className="text-[11px] text-slate-400">{r.project}</div>
                  </td>
                  <td className={td}>{r.plant}</td>
                  <td className={td}>{fmtDate(r.next_due)}</td>
                  <td className={td}>
                    {fmtNum(r.delivered, 2)} / {fmtNum(r.qty, 2)}
                  </td>
                  <td className={td}>{r.pct}%</td>
                  <td className={td}>
                    <div className="flex flex-wrap gap-1">
                      <StatusBadge map={PO_STATUS} value={r.status} />
                      {(r.delay === 'TRE' || r.delay === 'NGUY_CO') && <StatusBadge map={DELAY} value={r.delay} />}
                    </div>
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
      {open && <PoDetail id={open} onClose={() => setOpen(null)} onChanged={reload} />}
      {add && <PoForm kind="po" canGia={!!data?.can_gia} onClose={() => setAdd(false)} onSaved={(id) => (setAdd(false), reload(), setOpen(id))} />}
      {imp && <PoImport onClose={() => setImp(false)} onSaved={reload} />}
    </div>
  );
}
