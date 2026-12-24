'use client';

import React, { useMemo, useState } from 'react';
import { Pencil, Plus } from 'lucide-react';
import { Col, DataTable, FilterBar, KpiStrip, PageHeader, ProgressBar, ScopeSwitcher, Skeleton, StatusChip, plantFill, tachNhaMay, useFilters, usePhamVi } from '@/components/chung';
import { ErrorBox, Field, Modal, btnPrimary, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { Customer, DeliveryRow, KhTree, PoRow } from '@/types';
import { flatTree, nodeSet, thut, useAction, useRpc } from './common';
import { CayKhach } from './CayKhach';
import { KhForm } from './KhForm';
import { KhHoSoDrawer } from './KhHoSoDrawer';
import { MaTran } from './MaTran';
import { today } from './PoForm';
import { ChiSo, ChiSoChon, NM_NHOM, giaTri, soGon, tiLeDungHan } from './kh-chung';

const TAGS: [string, string][] = [
  ['', '— Theo nhánh cha —'],
  ['NGOAI', 'Khách ngoài'],
  ['THACO', 'Trong hệ thống THACO'],
  ['XK', 'Xuất khẩu'],
  ['TN', 'Trong nước'],
  ['THI_TRUONG', 'Thị trường'],
  ['MIEN', 'Miền'],
  ['TAP_DOAN', 'Tập đoàn'],
];
type NodeForm = { id?: number; parent_id: string; name: string; tag: string };
const MAC_DINH = { q: '', node_id: '', gd: '' };

export function KhachHangView() {
  const { can, isAdmin } = useAuth();
  const { data, error, loading, reload } = useRpc<KhTree>('kh_tree');
  const po = useRpc<{ rows: PoRow[] }>('po_list', { p: {} });
  const gh = useRpc<DeliveryRow[]>('giao_hang_list');
  const act = useAction();
  const pv = usePhamVi();
  const { filters: f, set, replace, reset } = useFilters('khach-hang', MAC_DINH);
  const sel = f.node_id ? Number(f.node_id) : null;
  const setSel = (v: number | null) => set('node_id', v === null ? '' : String(v));
  const [node, setNode] = useState<NodeForm | null>(null);
  const [cus, setCus] = useState<{ khach?: Customer; nodeId?: number | null } | null>(null);
  const [hoSo, setHoSo] = useState<number | null>(null);
  const [chiSo, setChiSo] = useState<ChiSo>('po');
  const canSua = can('po.t') || can('po.s');
  const metric: ChiSo = data?.can_gia ? chiSo : 'po';

  const nodes = flatTree(data?.nodes || []);
  const nhom = useMemo(() => (sel === null ? null : nodeSet(data?.nodes || [], sel)), [data, sel]);
  const tatCa = useMemo(() => (po.data?.rows || []).filter((r) => r.status !== 'HUY'), [po.data]);
  const pos = useMemo(() => tatCa.filter((r) => pv.trongPv(r.plant)), [tatCa, pv.nm]); // eslint-disable-line react-hooks/exhaustive-deps
  const dots = (gh.data || []).filter((b) => pv.trongPv(b.plant));
  const td = today();
  const sauThang = useMemo(() => {
    const d = new Date(td);
    d.setMonth(d.getMonth() - 6);
    return d.toISOString().slice(0, 10);
  }, [td]);

  const rows = useMemo(() => {
    if (!data) return null;
    const khachCuaPo = new Map(pos.map((r) => [r.id, r.customer_id]));
    const q = f.q.trim().toLowerCase();
    return data.customers
      .map((c) => {
        const cp = pos.filter((r) => r.customer_id === c.id);
        const theoNm = NM_NHOM.map((nm) => ({ nm, v: giaTri(cp.filter((r) => (NM_NHOM.includes(r.plant) ? r.plant : 'Ngoài') === nm), metric) }));
        const dh = tiLeDungHan(dots.filter((b) => khachCuaPo.get(b.po_id) === c.id), sauThang);
        return {
          ...c,
          po_moi: cp.map((r) => r.po_date).sort().pop() || '',
          mo: cp.filter((r) => r.status !== 'HOAN_THANH').length,
          usd: cp.reduce((s, r) => s + Number(r.value_usd || 0), 0),
          vnd: cp.reduce((s, r) => s + Number(r.value_vnd || 0), 0),
          theoNm,
          dh,
          nms: Array.from(new Set(cp.map((r) => r.plant))),
        };
      })
      .filter(
        (c) =>
          (!nhom || nhom.has(c.node_id)) &&
          (!q || `${c.code} ${c.name} ${c.contact || ''}`.toLowerCase().includes(q)) &&
          (!f.gd || (f.gd === 'mo' ? c.mo > 0 : f.gd === 'moi' ? c.created_at.slice(0, 4) === td.slice(0, 4) : f.gd === 'ngung' ? !c.active : c.active))
      );
  }, [data, pos, gh.data, nhom, f.q, f.gd, metric, sauThang, td, pv.nm]); // eslint-disable-line react-hooks/exhaustive-deps
  type Row = NonNullable<typeof rows>[number];

  const dhChung = tiLeDungHan(dots, sauThang);
  const demKhach = (ds: PoRow[]) => new Set(ds.map((r) => r.customer_id)).size;
  const dangMo = (r: PoRow) => r.status !== 'HOAN_THANH';
  const coMo = demKhach(pos.filter(dangMo));
  const cuaNm = (p: string) => tatCa.filter((r) => r.plant === p);

  const run = (fn: string, args: Record<string, unknown>, after?: () => void) => act.run(() => rpc(fn, args)).then((ok) => {
    if (!ok) return;
    after?.();
    reload();
  });
  const editCus = (c?: Customer) => setCus({ khach: c, nodeId: sel });
  const nodeOptions = nodes.map((n) => (
    <option key={n.id} value={n.id}>
      {thut(n.depth)}
      {n.name}
    </option>
  ));
  const icon = 'p-1 text-slate-400 hover:text-blue-700';
  const columns: Col<Row>[] = [
    { id: 'ma', label: 'Mã', value: (c) => c.code, cell: (c) => <b className="text-blue-700 whitespace-nowrap">{c.code}</b> },
    {
      id: 'ten',
      label: 'Tên khách hàng',
      value: (c) => c.name,
      cell: (c) => (
        <div className={cn(!c.active && 'italic')}>
          <b>{c.name}</b>
          {!c.active && <span className="ml-1 text-[9px] px-1 rounded border border-slate-300 text-slate-500">ngừng</span>}
          {c.is_demo && <span className="ml-1 text-[9px] px-1 rounded border border-slate-300 text-slate-400">demo</span>}
          <div className="text-[11px] text-slate-400">{c.po_moi ? `PO gần nhất ${c.po_moi.split('-').reverse().join('/')}` : 'Chưa có PO'}</div>
        </div>
      ),
    },
    {
      id: 'nhom',
      label: 'Nhóm',
      value: (c) => c.attrs.path,
      // đủ mọi cấp: cấp đầu ở dòng trên, các cấp dưới ở dòng dưới, chỉ xuống dòng giữa hai cấp
      cell: (c) => {
        const [dau, ...sau] = c.attrs.path.split(' › ');
        return (
          <div className="text-[11px] leading-4">
            <div className="font-semibold text-slate-700">{dau}</div>
            <div className="text-slate-500">
              {sau.map((s, i) => (
                <span key={i} className="inline-block whitespace-nowrap">
                  {i > 0 && <span className="px-1">›</span>}
                  {s}
                </span>
              ))}
            </div>
          </div>
        );
      },
    },
    { id: 'mo', label: 'PO đang mở', value: (c) => c.mo, align: 'right' },
    ...(data?.can_gia
      ? ([
          {
            id: 'gt',
            label: 'Giá trị',
            value: (c) => (metric === 'vnd' ? c.vnd : c.usd) || null,
            export: (c) => [c.usd ? `${c.usd} USD` : '', c.vnd ? `${c.vnd} VNĐ` : ''].filter(Boolean).join(' + '),
            align: 'right',
            className: 'whitespace-nowrap',
            cell: (c) => (
              <>
                {c.usd ? <div>{soGon(c.usd)} USD</div> : null}
                {c.vnd ? <div>{soGon(c.vnd)} đ</div> : null}
                {!c.usd && !c.vnd && '—'}
              </>
            ),
          },
        ] as Col<Row>[])
      : []),
    {
      id: 'tt',
      label: 'Theo nhà máy',
      cell: (c) => {
        const tong = c.theoNm.reduce((s, x) => s + x.v, 0);
        return tong ? (
          <ProgressBar className="min-w-[64px]" total={tong} parts={c.theoNm.map((x) => ({ label: x.nm, value: x.v, color: plantFill(x.nm) }))} />
        ) : (
          '—'
        );
      },
    },
    {
      id: 'dh',
      label: 'Đúng hạn 6T',
      className: 'whitespace-nowrap',
      value: (c) => c.dh.pct,
      align: 'right',
      cell: (c) => (c.dh.pct === null ? '—' : <b className={c.dh.pct < 80 ? 'text-rose-600' : ''}>{c.dh.pct}%</b>),
    },
    {
      id: 'lh',
      label: 'Liên hệ',
      value: (c) => c.contact,
      cell: (c) => (
        <>
          <div className="truncate max-w-[150px]" title={c.contact || undefined}>
            {c.contact || '—'}
          </div>
          <div className="text-[11px] text-slate-400 whitespace-nowrap">{c.phone}</div>
        </>
      ),
    },
    { id: 'mst', label: 'Mã số thuế', value: (c) => c.tax_code, hidden: true },
    { id: 'dc', label: 'Địa chỉ', value: (c) => c.address, hidden: true },
  ];

  return (
    <div>
      <ScopeSwitcher />
      <PageHeader
        title="Khách hàng"
        subtitle="Xuất khẩu / trong nước, thị trường, miền, tập đoàn suy ra từ vị trí trên cây."
        actions={
          canSua && (
            <button type="button" className={btnPrimary} onClick={() => editCus()}>
              <Plus className="w-3.5 h-3.5" /> Thêm khách hàng
            </button>
          )
        }
      />
      <ErrorBox message={error || po.error || gh.error || act.error} onClose={() => act.setError(null)} />
      <KpiStrip
        loading={!data || !po.data || !gh.data}
        items={[
          {
            id: 'all',
            label: pv.nm ? `Khách có PO tại ${pv.nm}` : 'Khách hàng',
            value: pv.nm ? demKhach(pos) : data?.customers.length || 0,
            sub: pv.nm ? `Tổng ${data?.customers.length || 0} khách` : pv.duoc.length > 1 ? 'Dưới: số khách có PO ở từng nhà máy' : undefined,
            tach: tachNhaMay(pv, (p) => demKhach(cuaNm(p))),
            onClick: reset,
          },
          { id: 'mo', label: 'Có PO đang mở', value: coMo, tach: tachNhaMay(pv, (p) => demKhach(cuaNm(p).filter(dangMo))), active: f.gd === 'mo', onClick: () => replace(f.gd === 'mo' ? {} : { gd: 'mo' }) },
          {
            id: 'dh',
            label: 'Giao đúng hạn 6 tháng',
            value: dhChung.pct === null ? '—' : `${dhChung.pct}%`,
            sub: `${dhChung.dung}/${dhChung.tong} đợt đã giao đủ`,
            tach: tachNhaMay(pv, (p) => {
              const x = tiLeDungHan((gh.data || []).filter((b) => b.plant === p), sauThang);
              return x.pct === null ? '—' : `${x.pct}%`;
            }),
            tone: dhChung.pct !== null && dhChung.pct < 80 ? 'do' : undefined,
          },
          {
            id: 'moi',
            label: 'Khách mới trong năm',
            value: (data?.customers || []).filter((c) => c.created_at.slice(0, 4) === td.slice(0, 4)).length,
            active: f.gd === 'moi',
            onClick: () => replace(f.gd === 'moi' ? {} : { gd: 'moi' }),
          },
        ]}
      />
      {loading && !data && <Skeleton />}
      {data && (
        <div className="grid lg:grid-cols-[300px_minmax(0,1fr)] gap-3 items-stretch">
          <CayKhach
            nodes={data.nodes}
            customers={data.customers}
            sel={sel}
            onSel={setSel}
            onOpen={setHoSo}
            onThemNhom={(parent) => setNode({ parent_id: parent === null ? '' : String(parent), name: '', tag: '' })}
            onThemKhach={(nodeId) => setCus({ nodeId })}
            onSuaNhom={(n) => setNode({ id: n.id, parent_id: String(n.parent_id ?? ''), name: n.name, tag: n.tag || '' })}
            onSuaKhach={(c) => editCus(c)}
            onLenXuong={(id, dir) => run('kh_node_move', { p_id: id, p_dir: dir })}
            onXoaNhom={(n) => window.confirm(`Xóa nhóm “${n.name}”?`) && run('kh_node_delete', { p_id: n.id }, () => setSel(null))}
            onXoaKhach={(c) => window.confirm(`Xóa khách hàng “${c.name}”?`) && run('kh_delete', { p_id: c.id })}
          />
          <div className="min-w-0 flex flex-col [&>*]:flex-1">
            <MaTran nodes={data.nodes} customers={data.customers} pos={pos} sel={sel} metric={metric} chon={data.can_gia && <ChiSoChon value={metric} onChange={setChiSo} />} />
          </div>
          <div className="lg:col-span-2 min-w-0">
            <FilterBar
              page="khach-hang"
              filters={f}
              set={set}
              replace={replace}
              reset={reset}
              search={{ key: 'q', placeholder: 'Tìm mã, tên, người liên hệ…' }}
              defs={[{ key: 'gd', label: 'Giao dịch', options: [['mo', 'Có PO đang mở'], ['moi', 'Mới trong năm'], ['con', 'Đang giao dịch'], ['ngung', 'Ngừng giao dịch']] }]}
            />
            <DataTable
              id="khach-hang"
              rows={rows}
              columns={columns}
              rowKey={(c) => c.id}
              onRowClick={(c) => setHoSo(c.id)}
              loading={!po.data}
              exportName={can('po.xl') ? 'Khach-hang' : undefined}
              plantOf={(c) => c.nms}
              empty="Chưa có khách hàng phù hợp"
              actions={
                canSua
                  ? (c) => (
                      <button type="button" className={icon} title="Sửa" aria-label="Sửa" onClick={() => editCus(c)}>
                        <Pencil className="w-3.5 h-3.5" />
                      </button>
                    )
                  : undefined
              }
            />
          </div>
        </div>
      )}
      {hoSo && data && po.data && data.customers.some((c) => c.id === hoSo) && (
        <KhHoSoDrawer
          khach={data.customers.find((c) => c.id === hoSo)!}
          pos={(po.data.rows || []).filter((r) => r.customer_id === hoSo)}
          dots={(gh.data || []).filter((b) => po.data!.rows.some((r) => r.id === b.po_id && r.customer_id === hoSo))}
          canGia={data.can_gia}
          onClose={() => setHoSo(null)}
          onChanged={reload}
          onEdit={() => editCus(data.customers.find((c) => c.id === hoSo))}
        />
      )}

      <Modal
        open={!!node}
        title={node?.id ? 'Sửa nhóm' : 'Thêm nhóm'}
        onClose={() => setNode(null)}
        footer={
          <button
            type="button"
            className={btnPrimary}
            disabled={act.busy}
            onClick={() => run('kh_node_save', { p: { ...node, parent_id: node!.parent_id ? Number(node!.parent_id) : null } }, () => setNode(null))}
          >
            Lưu
          </button>
        }
      >
        <ErrorBox message={act.error} />
        {node && (
          <>
            <Field label="Tên nhóm" required>
              <input className={inputCls} value={node.name} onChange={(e) => setNode({ ...node, name: e.target.value })} />
            </Field>
            <Field label="Thuộc nhóm">
              <select className={inputCls} value={node.parent_id} onChange={(e) => setNode({ ...node, parent_id: e.target.value })}>
                <option value="">— Nhóm gốc —</option>
                {nodeOptions}
              </select>
            </Field>
            <Field label="Ý nghĩa của nhóm" hint="Dùng để suy ra xuất khẩu / thị trường / miền / tập đoàn cho khách bên dưới">
              <select className={inputCls} value={node.tag} onChange={(e) => setNode({ ...node, tag: e.target.value })}>
                {TAGS.map(([v, l]) => (
                  <option key={v} value={v}>
                    {l}
                  </option>
                ))}
              </select>
            </Field>
          </>
        )}
      </Modal>

      {cus && data && (
        <KhForm
          {...cus}
          nodes={data.nodes}
          onClose={() => setCus(null)}
          onSaved={() => {
            setCus(null);
            reload();
          }}
        />
      )}
    </div>
  );
}
