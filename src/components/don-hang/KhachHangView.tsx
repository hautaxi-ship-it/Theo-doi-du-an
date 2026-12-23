'use client';

import React, { useMemo, useState } from 'react';
import { ArrowDown, ArrowUp, ChevronDown, ChevronRight, Pencil, Plus, Trash2 } from 'lucide-react';
import { Col, DataTable, FilterBar, KpiStrip, PageHeader, ProgressBar, Skeleton, StatusChip, plantFill, useFilters } from '@/components/chung';
import { Card, ErrorBox, Field, Modal, btnPrimary, btnSecondary, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { Customer, DeliveryRow, KhNode, KhTree, PoRow } from '@/types';
import { flatTree, nodeSet, thut, useAction, useRpc } from './common';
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
type CusForm = Record<'code' | 'name' | 'tax_code' | 'address' | 'contact' | 'phone' | 'email', string> & { id?: number; node_id: string; is_node: boolean; active: boolean };

const MAC_DINH = { q: '', node_id: '', gd: '' };

export function KhachHangView() {
  const { can, isAdmin } = useAuth();
  const { data, error, loading, reload } = useRpc<KhTree>('kh_tree');
  const po = useRpc<{ rows: PoRow[] }>('po_list', { p: {} });
  const gh = useRpc<DeliveryRow[]>('giao_hang_list');
  const act = useAction();
  const { filters: f, set, replace, reset } = useFilters('khach-hang', MAC_DINH);
  const sel = f.node_id ? Number(f.node_id) : null;
  const setSel = (v: number | null) => set('node_id', v === null ? '' : String(v));
  const [shut, setShut] = useState<Set<number>>(new Set());
  const [node, setNode] = useState<NodeForm | null>(null);
  const [cus, setCus] = useState<CusForm | null>(null);
  const [hoSo, setHoSo] = useState<number | null>(null);
  const [moCay, setMoCay] = useState(false);
  const [chiSo, setChiSo] = useState<ChiSo>('po');
  const canSua = can('po.t') || can('po.s');
  const metric: ChiSo = data?.can_gia ? chiSo : 'po';

  const nodes = flatTree(data?.nodes || []);
  const byId = new Map(nodes.map((n) => [n.id, n]));
  const hidden = (n: KhNode) => {
    for (let p = n.parent_id; p; p = byId.get(p)?.parent_id ?? null) if (shut.has(p)) return true;
    return false;
  };
  const nhom = useMemo(() => (sel === null ? null : nodeSet(data?.nodes || [], sel)), [data, sel]);
  const pos = useMemo(() => (po.data?.rows || []).filter((r) => r.status !== 'HUY'), [po.data]);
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
        const dh = tiLeDungHan((gh.data || []).filter((b) => khachCuaPo.get(b.po_id) === c.id), sauThang);
        return {
          ...c,
          po_moi: cp.map((r) => r.po_date).sort().pop() || '',
          mo: cp.filter((r) => r.status !== 'HOAN_THANH').length,
          usd: cp.reduce((s, r) => s + Number(r.value_usd || 0), 0),
          vnd: cp.reduce((s, r) => s + Number(r.value_vnd || 0), 0),
          theoNm,
          dh,
        };
      })
      .filter(
        (c) =>
          (!nhom || nhom.has(c.node_id)) &&
          (!q || `${c.code} ${c.name} ${c.contact || ''}`.toLowerCase().includes(q)) &&
          (!f.gd || (f.gd === 'mo' ? c.mo > 0 : f.gd === 'moi' ? c.created_at.slice(0, 4) === td.slice(0, 4) : f.gd === 'ngung' ? !c.active : c.active))
      );
  }, [data, pos, gh.data, nhom, f.q, f.gd, metric, sauThang, td]);
  type Row = NonNullable<typeof rows>[number];

  const dhChung = tiLeDungHan(gh.data || [], sauThang);
  const coMo = new Set(pos.filter((r) => r.status !== 'HOAN_THANH').map((r) => r.customer_id)).size;

  const run = (fn: string, args: Record<string, unknown>, after?: () => void) => act.run(() => rpc(fn, args)).then((ok) => {
    if (!ok) return;
    after?.();
    reload();
  });
  const editCus = (c?: Customer) =>
    setCus({
      id: c?.id,
      node_id: String(c?.node_id ?? sel ?? ''),
      code: c?.code || '',
      name: c?.name || '',
      tax_code: c?.tax_code || '',
      address: c?.address || '',
      contact: c?.contact || '',
      phone: c?.phone || '',
      email: c?.email || '',
      is_node: c?.is_node || false,
      active: c?.active ?? true,
    });
  const nodeOptions = nodes.map((n) => (
    <option key={n.id} value={n.id}>
      {thut(n.depth)}
      {n.name}
    </option>
  ));
  const icon = 'p-1 text-slate-400 hover:text-blue-700';
  const duongDan = (p: string) => {
    const a = p.split(' › ');
    return a.length > 2 ? `… › ${a.slice(-2).join(' › ')}` : p;
  };

  const columns: Col<Row>[] = [
    { id: 'ma', label: 'Mã', value: (c) => c.code, cell: (c) => <b className="text-blue-700 whitespace-nowrap">{c.code}</b> },
    {
      id: 'ten',
      label: 'Tên khách hàng',
      value: (c) => c.name,
      cell: (c) => (
        <div className={cn(!c.active && 'opacity-50')}>
          <b>{c.name}</b>
          <div className="text-[11px] text-slate-400">{c.po_moi ? `PO gần nhất ${c.po_moi.split('-').reverse().join('/')}` : 'Chưa có PO'}</div>
        </div>
      ),
    },
    {
      id: 'nhom',
      label: 'Nhóm',
      value: (c) => c.attrs.path,
      cell: (c) => (
        <span title={c.attrs.path}>
          <StatusChip>{duongDan(c.attrs.path)}</StatusChip>
        </span>
      ),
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
          {c.contact || '—'}
          <div className="text-[11px] text-slate-400">{c.phone}</div>
        </>
      ),
    },
    { id: 'mst', label: 'Mã số thuế', value: (c) => c.tax_code, hidden: true },
    { id: 'dc', label: 'Địa chỉ', value: (c) => c.address, hidden: true },
  ];

  return (
    <div>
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
          { id: 'all', label: 'Khách hàng', value: data?.customers.length || 0, onClick: reset },
          { id: 'mo', label: 'Có PO đang mở', value: coMo, active: f.gd === 'mo', onClick: () => replace(f.gd === 'mo' ? {} : { gd: 'mo' }) },
          {
            id: 'dh',
            label: 'Giao đúng hạn 6 tháng',
            value: dhChung.pct === null ? '—' : `${dhChung.pct}%`,
            sub: `${dhChung.dung}/${dhChung.tong} đợt đã giao đủ`,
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
        <div className="grid lg:grid-cols-[230px_minmax(0,1fr)] gap-3 items-start">
          <button type="button" className={cn(btnSecondary, 'lg:hidden w-full')} aria-expanded={moCay} onClick={() => setMoCay(!moCay)}>
            Cây nhóm khách{sel !== null && `: ${byId.get(sel)?.name}`} {moCay ? <ChevronDown className="w-3.5 h-3.5" /> : <ChevronRight className="w-3.5 h-3.5" />}
          </button>
          <Card className={cn('p-2 overflow-x-auto lg:block', !moCay && 'hidden')}>
            <div className="flex items-center justify-between px-2 py-1">
              <button type="button" className={cn('text-xs font-bold', sel === null ? 'text-blue-700' : 'text-slate-600')} onClick={() => setSel(null)}>
                Tất cả nhóm
              </button>
              {isAdmin && (
                <button type="button" className={icon} title="Thêm nhánh gốc" onClick={() => setNode({ parent_id: '', name: '', tag: '' })}>
                  <Plus className="w-4 h-4" />
                </button>
              )}
            </div>
            {nodes
              .filter((n) => !hidden(n))
              .map((n) => {
                const hasKid = nodes.some((x) => x.parent_id === n.id);
                return (
                  <div key={n.id} className={cn('group flex items-center gap-1 rounded-lg pr-1 text-xs', sel === n.id ? 'bg-blue-50' : 'hover:bg-slate-50')} style={{ paddingLeft: n.depth * 16 }}>
                    <button
                      type="button"
                      className="p-1 text-slate-400 w-6"
                      onClick={() => setShut((s) => (s.has(n.id) ? new Set(Array.from(s).filter((x) => x !== n.id)) : new Set(Array.from(s).concat(n.id))))}
                      aria-label="Mở / đóng nhánh"
                    >
                      {hasKid && (shut.has(n.id) ? <ChevronRight className="w-3.5 h-3.5" /> : <ChevronDown className="w-3.5 h-3.5" />)}
                    </button>
                    <button type="button" className="flex-1 text-left py-1.5 font-semibold text-slate-700" onClick={() => setSel(n.id)}>
                      {n.name}
                      {n.n_po > 0 && <span className="ml-1.5 text-[10px] text-slate-400">{n.n_po} PO</span>}
                      {n.n_late > 0 && <span className="ml-1.5 text-[10px] text-rose-600">{n.n_late} trễ</span>}
                    </button>
                    {isAdmin && sel === n.id && (
                      <span className="flex shrink-0">
                        <button type="button" className={icon} title="Thêm nhánh con" onClick={() => setNode({ parent_id: String(n.id), name: '', tag: '' })}>
                          <Plus className="w-3.5 h-3.5" />
                        </button>
                        <button type="button" className={icon} title="Đổi tên / chuyển nhánh" onClick={() => setNode({ id: n.id, parent_id: String(n.parent_id ?? ''), name: n.name, tag: n.tag || '' })}>
                          <Pencil className="w-3.5 h-3.5" />
                        </button>
                        <button type="button" className={icon} title="Lên" onClick={() => run('kh_node_move', { p_id: n.id, p_dir: -1 })}>
                          <ArrowUp className="w-3.5 h-3.5" />
                        </button>
                        <button type="button" className={icon} title="Xuống" onClick={() => run('kh_node_move', { p_id: n.id, p_dir: 1 })}>
                          <ArrowDown className="w-3.5 h-3.5" />
                        </button>
                        <button type="button" className={icon} title="Xóa" onClick={() => window.confirm(`Xóa nhánh “${n.name}”?`) && run('kh_node_delete', { p_id: n.id }, () => setSel(null))}>
                          <Trash2 className="w-3.5 h-3.5" />
                        </button>
                      </span>
                    )}
                  </div>
                );
              })}
          </Card>
          <div className="space-y-3 min-w-0">
            <MaTran nodes={data.nodes} pos={pos} sel={sel} metric={metric} chon={data.can_gia && <ChiSoChon value={metric} onChange={setChiSo} />} />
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
      {hoSo && data && po.data && (
        <KhHoSoDrawer
          khach={data.customers.find((c) => c.id === hoSo)!}
          pos={(po.data.rows || []).filter((r) => r.customer_id === hoSo)}
          dots={(gh.data || []).filter((b) => po.data!.rows.some((r) => r.id === b.po_id && r.customer_id === hoSo))}
          canGia={data.can_gia}
          onClose={() => setHoSo(null)}
          onChanged={reload}
        />
      )}

      <Modal
        open={!!node}
        title={node?.id ? 'Sửa nhánh' : 'Thêm nhánh'}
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
            <Field label="Tên nhánh" required>
              <input className={inputCls} value={node.name} onChange={(e) => setNode({ ...node, name: e.target.value })} />
            </Field>
            <Field label="Thuộc nhánh">
              <select className={inputCls} value={node.parent_id} onChange={(e) => setNode({ ...node, parent_id: e.target.value })}>
                <option value="">— Nhánh gốc —</option>
                {nodeOptions}
              </select>
            </Field>
            <Field label="Ý nghĩa của nhánh" hint="Dùng để suy ra xuất khẩu / thị trường / miền / tập đoàn cho khách bên dưới">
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

      <Modal
        open={!!cus}
        title={cus?.id ? 'Sửa khách hàng' : 'Thêm khách hàng'}
        onClose={() => setCus(null)}
        footer={
          <button type="button" className={btnPrimary} disabled={act.busy} onClick={() => run('kh_save', { p: { ...cus, node_id: Number(cus!.node_id) || null } }, () => setCus(null))}>
            Lưu
          </button>
        }
      >
        <ErrorBox message={act.error} />
        {cus && (
          <>
            <Field label="Thuộc nhánh" required>
              <select className={inputCls} value={cus.node_id} onChange={(e) => setCus({ ...cus, node_id: e.target.value })}>
                <option value="">— Chọn —</option>
                {nodeOptions}
              </select>
            </Field>
            <label className="flex items-center gap-2 text-xs">
              <input type="checkbox" checked={cus.is_node} onChange={(e) => setCus({ ...cus, is_node: e.target.checked })} />
              Khách hàng chính là nhánh này (tên lấy theo nhánh, ví dụ Thaco Tải, THISO)
            </label>
            <div className="grid sm:grid-cols-2 gap-3">
              {(
                [
                  ['code', 'Mã khách hàng', true],
                  ['name', 'Tên khách hàng', true],
                  ['tax_code', 'Mã số thuế', false],
                  ['contact', 'Người liên hệ', false],
                  ['phone', 'Điện thoại', false],
                  ['email', 'Email', false],
                  ['address', 'Địa chỉ', false],
                ] as const
              ).map(([k, label, req]) => (
                <Field key={k} label={label} required={req}>
                  <input className={inputCls} value={cus[k]} disabled={k === 'name' && cus.is_node} onChange={(e) => setCus({ ...cus, [k]: e.target.value })} />
                </Field>
              ))}
            </div>
            <label className="flex items-center gap-2 text-xs">
              <input type="checkbox" checked={cus.active} onChange={(e) => setCus({ ...cus, active: e.target.checked })} /> Đang giao dịch
            </label>
          </>
        )}
      </Modal>
    </div>
  );
}
