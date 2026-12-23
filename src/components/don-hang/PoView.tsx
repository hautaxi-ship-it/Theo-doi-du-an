'use client';

import React, { useEffect, useMemo, useState } from 'react';
import { Download, Plus, Upload } from 'lucide-react';
import { Col, DataTable, FilterBar, KpiStrip, PageHeader, PlantBadge, ProgressBar, Countdown, WarningChip, useFilters } from '@/components/chung';
import { ErrorBox, btnPrimary, btnSecondary, fmtDate, fmtNum } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { buildTemplate, downloadBytes } from '@/lib/dh-excel';
import { rpc } from '@/lib/supabase';
import type { DhLists, KhTree, PoRow } from '@/types';
import { DELAY, PLANTS, PO_STATUS, StatusBadge, fmtUsd, fmtVnd, nodeSet, treeOptions, useAction, useRpc } from './common';
import { PoDetail } from './PoDetail';
import { PoForm, today } from './PoForm';
import { PoImport } from './PoImport';

const MAC_DINH = { q: '', node_id: '', kh: '', plant: '', status: '', delay: '' };
const dangMo = (r: PoRow) => r.status !== 'HOAN_THANH' && r.status !== 'HUY';
const khopTrangThai = (r: PoRow, s: string) => !s || (s === '_mo' ? dangMo(r) : s === '_khong_huy' ? r.status !== 'HUY' : r.status === s);

export function PoView() {
  const { can } = useAuth();
  const { data, error, loading, reload, setError } = useRpc<{ can_gia: boolean; rows: PoRow[] }>('po_list', { p: {} });
  const tree = useRpc<KhTree>('kh_tree');
  const { filters: f, set, replace, reset } = useFilters('po', MAC_DINH);
  const [open, setOpen] = useState<number | null>(null);
  const [add, setAdd] = useState(false);
  const [imp, setImp] = useState(false);
  const act = useAction();

  // Liên kết từ trang khác: ?id= mở chi tiết; ?node_id=&kh=&plant=&delay=&status= áp bộ lọc
  useEffect(() => {
    const u = new URLSearchParams(window.location.search);
    const id = Number(u.get('id'));
    if (id) setOpen(id);
    const loc = Object.fromEntries(Object.keys(MAC_DINH).filter((k) => u.get(k)).map((k) => [k, u.get(k)!]));
    if (Object.keys(loc).length) replace(loc);
    // chỉ đọc đường dẫn một lần khi mở trang
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const all = data?.rows;
  const rows = useMemo(() => {
    if (!all) return all;
    const q = f.q.trim().toLowerCase();
    const nhom = f.node_id ? nodeSet(tree.data?.nodes || [], Number(f.node_id)) : null;
    return all.filter(
      (r) =>
        (!q || `${r.po_no} ${r.customer_name} ${r.customer_code} ${r.project}`.toLowerCase().includes(q)) &&
        (!nhom || nhom.has(r.node_id)) &&
        (!f.kh || String(r.customer_id) === f.kh) &&
        (!f.plant || r.plant === f.plant) &&
        khopTrangThai(r, f.status) &&
        (!f.delay || r.delay === f.delay)
    );
  }, [all, f.q, f.node_id, f.kh, f.plant, f.status, f.delay, tree.data]);

  const mau = () => act.run(async () => downloadBytes(buildTemplate(await rpc<DhLists>('dh_lists')), 'mau-nhap-PO.xlsx'));
  const dem = (g: (r: PoRow) => boolean) => (all || []).filter(g).length;
  const kpi = (id: string, label: string, g: (r: PoRow) => boolean, loc: Partial<typeof MAC_DINH>, tone?: 'do' | 'cam' | 'xong') => {
    const active = Object.entries(loc).every(([k, v]) => f[k as keyof typeof MAC_DINH] === v);
    return { id, label, value: dem(g), tone, active, onClick: () => replace(active ? {} : loc) };
  };

  const td = today();
  const columns: Col<PoRow>[] = [
    {
      id: 'po',
      label: 'Số PO',
      value: (r) => r.po_no,
      cell: (r) => (
        <>
          <b className="text-blue-700">{r.po_no}</b>
          <div className="text-[11px] text-slate-400">{fmtDate(r.po_date)}</div>
        </>
      ),
    },
    {
      id: 'khach',
      label: 'Khách hàng',
      value: (r) => r.customer_name,
      cell: (r) => (
        <>
          {r.customer_name}
          <div className="text-[11px] text-slate-400">{r.project}</div>
        </>
      ),
    },
    { id: 'nm', label: 'Đầu mối', value: (r) => r.plant, cell: (r) => <PlantBadge plant={r.plant} /> },
    {
      id: 'han',
      label: 'Hạn gần nhất',
      value: (r) => r.next_due,
      export: (r) => (r.next_due ? fmtDate(r.next_due) : ''),
      cell: (r) =>
        r.next_due ? (
          <>
            {fmtDate(r.next_due)}
            <div>{dangMo(r) && <Countdown due={r.next_due} today={td} />}</div>
          </>
        ) : (
          '—'
        ),
    },
    {
      id: 'giao',
      label: 'Đã giao',
      value: (r) => r.delivered,
      cell: (r) => (
        <div className="min-w-[90px]">
          {fmtNum(r.delivered, 2)} / {fmtNum(r.qty, 2)}
          <ProgressBar value={r.delivered} total={r.qty} className="mt-1" />
        </div>
      ),
    },
    { id: 'sl', label: 'Số lượng', value: (r) => r.qty, hidden: true, align: 'right' },
    { id: 'td', label: 'Tiến độ %', value: (r) => r.pct, align: 'right', cell: (r) => `${r.pct}%` },
    {
      id: 'tt',
      label: 'Trạng thái',
      value: (r) => PO_STATUS[r.status][0],
      cell: (r) => (
        <div className="flex flex-wrap gap-1">
          <StatusBadge map={PO_STATUS} value={r.status} />
          <WarningChip level={r.delay} />
        </div>
      ),
    },
    { id: 'cb', label: 'Cảnh báo', value: (r) => (r.delay ? DELAY[r.delay][0] : ''), hidden: true },
    { id: 'ngay', label: 'Ngày PO', value: (r) => r.po_date, export: (r) => fmtDate(r.po_date), hidden: true, cell: (r) => fmtDate(r.po_date) },
    { id: 'nhom', label: 'Nhóm khách', value: (r) => r.attrs.path, hidden: true },
    // chỉ có cột tiền khi máy chủ trả số tiền (quyền po.gia)
    ...(data?.can_gia
      ? ([
          { id: 'usd', label: 'Giá trị USD', value: (r) => r.value_usd, align: 'right', cell: (r) => fmtUsd(r.value_usd) || '—' },
          { id: 'vnd', label: 'Giá trị VNĐ', value: (r) => r.value_vnd, align: 'right', cell: (r) => fmtVnd(r.value_vnd) || '—' },
        ] as Col<PoRow>[])
      : []),
  ];

  return (
    <div>
      <PageHeader
        title="PO khách hàng"
        subtitle="Đơn đặt hàng của khách: hạng mục, đợt giao, tiến độ và giao hàng."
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
      <KpiStrip
        loading={!data}
        items={[
          kpi('mo', 'PO đang mở', dangMo, { status: '_mo' }),
          kpi('tre', 'Trễ hạn', (r) => r.delay === 'TRE', { delay: 'TRE' }, 'do'),
          kpi('nguy', 'Nguy cơ trễ', (r) => r.delay === 'NGUY_CO', { delay: 'NGUY_CO' }, 'cam'),
          kpi('xong', 'Hoàn thành', (r) => r.status === 'HOAN_THANH', { status: 'HOAN_THANH' }, 'xong'),
        ]}
      />
      <FilterBar
        page="po"
        filters={f}
        set={set}
        replace={replace}
        reset={reset}
        search={{ key: 'q', placeholder: 'Tìm số PO, khách, dự án…' }}
        defs={[
          { key: 'node_id', label: 'Nhóm khách', options: treeOptions(tree.data?.nodes || []) },
          { key: 'kh', label: 'Khách hàng', options: (tree.data?.customers || []).map((c) => [String(c.id), c.name]) },
          { key: 'plant', label: 'Nhà máy', options: PLANTS.map((p) => [p, p]) },
          {
            key: 'status',
            label: 'Trạng thái',
            options: [['_mo', 'Đang mở'], ['_khong_huy', 'Trừ PO hủy'], ...Object.entries(PO_STATUS).map(([k, v]) => [k, v[0]] as [string, string])],
          },
          { key: 'delay', label: 'Cảnh báo', options: [['TRE', 'Trễ hạn'], ['NGUY_CO', 'Nguy cơ trễ']] },
        ]}
      />
      <DataTable
        id="po"
        rows={rows}
        columns={columns}
        rowKey={(r) => r.id}
        onRowClick={(r) => setOpen(r.id)}
        loading={loading}
        exportName={can('po.xl') ? 'PO' : undefined}
        empty="Không có PO phù hợp"
      />
      {open && <PoDetail id={open} onClose={() => setOpen(null)} onChanged={reload} />}
      {add && <PoForm kind="po" canGia={!!data?.can_gia} onClose={() => setAdd(false)} onSaved={(id) => (setAdd(false), reload(), setOpen(id))} />}
      {imp && <PoImport onClose={() => setImp(false)} onSaved={reload} />}
    </div>
  );
}
