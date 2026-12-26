'use client';

// Danh sách PO khách hàng (mục 10): mỗi dòng đủ khách, phân cấp, hạn, tiến độ, giai đoạn, người phụ trách.
import React, { useEffect, useMemo, useState } from 'react';
import { useRouter } from 'next/navigation';
import { Download, Eye, Plus, Upload } from 'lucide-react';
import { Col, Countdown, DataTable, FilterBar, KpiStrip, PageHeader, PlantBadge, ProgressBar, ScopeSwitcher, StatusChip, WarningChip, soNgay, tachNhaMay, useFilters, usePhamVi } from '@/components/chung';
import type { PhamVi } from '@/components/chung';
import { ErrorBox, btnPrimary, btnSecondary, fmtDate } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { buildTemplate, downloadBytes } from '@/lib/dh-excel';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { DhLists, KhTree, PoNguoi, PoRow } from '@/types';
import { DELAY, NhanPhapNhan, PO_STATUS, StatusBadge, fmtUsd, fmtVnd, mauPct, nodeSet, phanCap, soLuong, tenPhuTrach, treeOptions, useAction, useRpc } from './common';
import { PoForm, today } from './PoForm';
import { PoImport } from './PoImport';

const MAC_DINH = { q: '', node_id: '', kh: '', status: '', delay: '', nvkd: '', cvkh: '', tu: '', den: '' };
const dangMo = (r: PoRow) => r.status !== 'HOAN_THANH' && r.status !== 'HUY';
const khopTrangThai = (r: PoRow, s: string) => !s || (s === '_mo' ? dangMo(r) : s === '_khong_huy' ? r.status !== 'HUY' : r.status === s);
const khoaNguoi = (n: PoNguoi | null) => (n ? n.id || `ten:${n.name}` : '');
const dsNguoi = (rows: PoRow[], lay: (r: PoRow) => PoNguoi | null): [string, string][] =>
  Array.from(new Map(rows.map(lay).filter((n): n is PoNguoi => !!n).map((n) => [khoaNguoi(n), tenPhuTrach(n)])).entries()).sort((a, b) => a[1].localeCompare(b[1], 'vi'));
const lsxText = (r: PoRow) => `${r.lsx_n.n} LSX (${r.lsx_n.l} L, ${r.lsx_n.m} M, ${r.lsx_n.f} F)`;
const giaTri = (r: PoRow) => [fmtUsd(r.value_usd), fmtVnd(r.value_vnd)].filter(Boolean).join(' · ');

export function PoView() {
  const { can } = useAuth();
  const router = useRouter();
  const { data, error, loading, reload, setError } = useRpc<{ can_gia: boolean; rows: PoRow[] }>('po_list', { p: {} });
  const tree = useRpc<KhTree>('kh_tree');
  const { filters: f, set, replace, reset } = useFilters('po', MAC_DINH);
  const [add, setAdd] = useState(false);
  const [imp, setImp] = useState(false);
  const act = useAction();
  const pv = usePhamVi();
  const mo = (id: number) => router.push(`/po/${id}`);

  // Liên kết từ trang khác: ?id= mở chi tiết; ?node_id=&kh=&plant=&delay=&status= áp bộ lọc
  useEffect(() => {
    const u = new URLSearchParams(window.location.search);
    const id = Number(u.get('id'));
    if (id) return router.replace(`/po/${id}`);
    const loc = Object.fromEntries(Object.keys(MAC_DINH).filter((k) => u.get(k)).map((k) => [k, u.get(k)!]));
    if (Object.keys(loc).length) replace(loc);
    // ?plant= (bấm ô ma trận): chuyển thanh phạm vi sang nhà máy đó
    const nm = u.get('plant');
    if (nm) pv.chon(nm as PhamVi);
    // chỉ đọc đường dẫn một lần khi mở trang
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const all = data?.rows;
  const rows = useMemo(() => {
    if (!all) return all;
    const q = f.q.trim().toLowerCase();
    const nhom = f.node_id ? nodeSet(tree.data?.nodes || [], Number(f.node_id)) : null;
    return all.filter(
      (r) =>
        (!q || `${r.po_no} ${r.customer_name} ${r.customer_code} ${r.project} ${r.main_line} ${r.sales?.name || ''} ${r.planner?.name || ''}`.toLowerCase().includes(q)) &&
        (!nhom || nhom.has(r.node_id)) &&
        (!f.kh || String(r.customer_id) === f.kh) &&
        pv.trongPv(r.plant) &&
        khopTrangThai(r, f.status) &&
        (!f.delay || r.delay === f.delay) &&
        (!f.nvkd || khoaNguoi(r.sales) === f.nvkd) &&
        (!f.cvkh || khoaNguoi(r.planner) === f.cvkh) &&
        (!f.tu || r.po_date >= f.tu) &&
        (!f.den || r.po_date <= f.den)
    );
  }, [all, f, tree.data, pv.nm]); // eslint-disable-line react-hooks/exhaustive-deps

  const mau = () => act.run(async () => downloadBytes(buildTemplate(await rpc<DhLists>('dh_lists')), 'mau-nhap-PO.xlsx'));
  const dem = (g: (r: PoRow) => boolean, nm?: string) => (all || []).filter((r) => (nm ? r.plant === nm : pv.trongPv(r.plant)) && g(r)).length;
  const kpi = (id: string, label: string, g: (r: PoRow) => boolean, loc: Partial<typeof MAC_DINH>, tone?: 'do' | 'cam' | 'xong') => {
    const active = Object.entries(loc).every(([k, v]) => f[k as keyof typeof MAC_DINH] === v);
    return { id, label, value: dem(g), tach: tachNhaMay(pv, (p) => dem(g, p)), tone, active, onClick: () => replace(active ? {} : loc) };
  };

  const td = today();
  const columns: Col<PoRow>[] = [
    {
      id: 'po',
      label: 'Mã PO',
      value: (r) => r.po_no,
      cell: (r) => (
        <>
          <b className="text-blue-700 text-[13px] whitespace-nowrap">{r.po_no}</b>
          <div className="text-[11px] text-slate-500 whitespace-nowrap">{soLuong(r.units)}</div>
          {data?.can_gia && giaTri(r) && <div className="text-[11px] text-slate-500 whitespace-nowrap">{giaTri(r)}</div>}
        </>
      ),
    },
    {
      id: 'khach',
      label: 'Khách hàng & dự án',
      value: (r) => r.customer_name,
      cell: (r) => (
        <div className="max-w-[165px]">
          <b>{r.customer_name}</b>
          <div className="text-[11px] text-slate-500 line-clamp-2" title={r.project || r.main_line || undefined}>{r.project || r.main_line}</div>
        </div>
      ),
    },
    {
      id: 'cap',
      label: 'Phân cấp',
      value: (r) => phanCap(r.attrs).label,
      export: (r) => [phanCap(r.attrs).label, phanCap(r.attrs).sub].filter(Boolean).join(' · '),
      cell: (r) => {
        const c = phanCap(r.attrs);
        return (
          <>
            <StatusChip tone={c.tone}>{c.label}</StatusChip>
            <div className="text-[11px] text-slate-500 mt-0.5">{c.sub}</div>
          </>
        );
      },
    },
    {
      id: 'nm',
      label: 'NM chính',
      value: (r) => r.plant,
      cell: (r) => (
        <div className="flex flex-col items-start gap-1 max-w-[76px]">
          <PlantBadge plant={r.plant} />
          {r.chi_phap_nhan && <NhanPhapNhan />}
        </div>
      ),
    },
    { id: 'ngay', label: 'Ngày đặt hàng', hidden: true, value: (r) => r.po_date, export: (r) => fmtDate(r.po_date), cell: (r) => <span className="whitespace-nowrap">{fmtDate(r.po_date)}</span> },
    {
      id: 'han',
      label: 'Hạn giao',
      value: (r) => r.due,
      export: (r) => (r.due ? fmtDate(r.due) : ''),
      cell: (r) =>
        r.due ? (
          <>
            <span className="whitespace-nowrap">{fmtDate(r.due)}</span>
            <div className="text-[11px] text-slate-500 whitespace-nowrap">Đặt {fmtDate(r.po_date)}</div>
            <div>{dangMo(r) && soNgay(r.due, td) <= 7 && <Countdown due={r.due} today={td} />}</div>
          </>
        ) : (
          '—'
        ),
    },
    {
      id: 'td',
      label: 'Tiến độ',
      value: (r) => r.pct,
      export: (r) => r.pct,
      cell: (r) => (
        <div className="min-w-[96px]">
          <b className={mauPct(r.pct).chu}>{r.pct}%</b>
          <ProgressBar parts={[{ label: '', value: r.pct, className: mauPct(r.pct).nen }]} title={`${r.pct}%`} className="mt-1" />
          <div className="text-[10px] text-slate-400 mt-0.5 whitespace-nowrap">{lsxText(r)}</div>
          {r.n_du_hang > 0 && <div className="text-[10px] text-slate-600 whitespace-nowrap">{r.n_du_hang} hạng mục đủ hàng</div>}
        </div>
      ),
    },
    {
      id: 'tt',
      label: 'Trạng thái',
      value: (r) => PO_STATUS[r.status][0],
      cell: (r) => (
        <div className="flex flex-col items-start gap-1">
          <StatusBadge map={PO_STATUS} value={r.status} />
          <WarningChip level={r.delay} />
        </div>
      ),
    },
    {
      id: 'pt',
      label: 'Phụ trách',
      value: (r) => r.sales?.name || '',
      export: (r) => `${tenPhuTrach(r.sales)} / ${tenPhuTrach(r.planner)}`,
      cell: (r) => (
        <div className="max-w-[140px] text-[11px]">
          <div className="truncate" title={`NV kinh doanh: ${tenPhuTrach(r.sales)}`}>
            <span className="text-slate-400">KD </span>
            {tenPhuTrach(r.sales)}
          </div>
          <div className="truncate" title={`CV kế hoạch: ${tenPhuTrach(r.planner)}`}>
            <span className="text-slate-400">KH </span>
            {tenPhuTrach(r.planner)}
          </div>
        </div>
      ),
    },
    { id: 'pn', label: 'Chỉ đứng pháp nhân', value: (r) => (r.chi_phap_nhan ? 'x' : ''), hidden: true },
    { id: 'sl', label: 'Số lượng', value: (r) => r.qty, hidden: true, align: 'right' },
    { id: 'giao', label: 'Đã giao', value: (r) => r.delivered, hidden: true, align: 'right' },
    { id: 'lsx', label: 'Số LSX', value: (r) => r.lsx_n.n, hidden: true, align: 'right' },
    { id: 'nhan', label: 'Ngày nhận PO', value: (r) => r.received_date, export: (r) => fmtDate(r.received_date), hidden: true, cell: (r) => fmtDate(r.received_date) },
    { id: 'cb', label: 'Cảnh báo', value: (r) => (r.delay ? DELAY[r.delay][0] : ''), hidden: true },
    { id: 'nhom', label: 'Nhóm khách', value: (r) => r.attrs.path, hidden: true },
    // chỉ có cột tiền khi máy chủ trả số tiền (quyền po.gia)
    ...(data?.can_gia
      ? ([
          { id: 'usd', label: 'Giá trị USD', value: (r) => r.value_usd, align: 'right', hidden: true, cell: (r) => fmtUsd(r.value_usd) || '—' },
          { id: 'vnd', label: 'Giá trị VNĐ', value: (r) => r.value_vnd, align: 'right', hidden: true, cell: (r) => fmtVnd(r.value_vnd) || '—' },
        ] as Col<PoRow>[])
      : []),
  ];

  return (
    <div>
      <ScopeSwitcher />
      <PageHeader
        title="PO khách hàng"
        subtitle="Phân cấp: Xuất khẩu / Trong nước / Nội bộ THACO → khách hàng → nhà máy. Bấm một dòng để mở chi tiết."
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
                <Plus className="w-3.5 h-3.5" /> Tiếp nhận PO mới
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
        search={{ key: 'q', placeholder: 'Tìm số PO, khách, dự án, người phụ trách…' }}
        defs={[
          { key: 'node_id', label: 'Nhóm khách', options: treeOptions(tree.data?.nodes || []) },
          { key: 'kh', label: 'Khách hàng', options: (tree.data?.customers || []).map((c) => [String(c.id), c.name]) },
          {
            key: 'status',
            label: 'Giai đoạn',
            options: [['_mo', 'Đang mở'], ['_khong_huy', 'Trừ PO hủy'], ...Object.entries(PO_STATUS).map(([k, v]) => [k, v[0]] as [string, string])],
          },
          { key: 'delay', label: 'Cảnh báo', options: [['TRE', 'Trễ hạn'], ['NGUY_CO', 'Nguy cơ trễ']] },
          { key: 'nvkd', label: 'NV kinh doanh', phu: true, options: dsNguoi(all || [], (r) => r.sales) },
          { key: 'cvkh', label: 'CV kế hoạch', phu: true, options: dsNguoi(all || [], (r) => r.planner) },
          { key: 'tu', label: 'Đặt hàng từ', type: 'date', phu: true },
          { key: 'den', label: 'Đặt hàng đến', type: 'date', phu: true },
        ]}
      />
      <DataTable
        id="po2"
        rows={rows}
        columns={columns}
        rowKey={(r) => r.id}
        onRowClick={(r) => mo(r.id)}
        actions={(r) => (
          <button
            type="button"
            className={cn(btnSecondary, '!px-2 !py-1')}
            title="Chi tiết"
            aria-label={`Chi tiết ${r.po_no}`}
            onClick={(e) => {
              e.stopPropagation();
              mo(r.id);
            }}
          >
            <Eye className="w-3.5 h-3.5" /> <span className="md:hidden">Chi tiết</span>
          </button>
        )}
        loading={loading}
        exportName={can('po.xl') ? 'PO' : undefined}
        empty="Không có PO phù hợp"
        plantOf={(r) => r.plant}
      />
      {add && <PoForm kind="po" canGia={!!data?.can_gia} onClose={() => setAdd(false)} onSaved={(id) => (setAdd(false), reload(), mo(id))} />}
      {imp && <PoImport onClose={() => setImp(false)} onSaved={reload} />}
    </div>
  );
}
