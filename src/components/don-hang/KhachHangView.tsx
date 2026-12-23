'use client';

import React, { useState } from 'react';
import { ArrowDown, ArrowUp, ChevronDown, ChevronRight, Pencil, Plus, Trash2 } from 'lucide-react';
import { Card, Empty, ErrorBox, Field, Loading, Modal, PageHeader, btnPrimary, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { Customer, KhNode, KhTree } from '@/types';
import { Money, flatTree, td, th, thut, useAction, useRpc } from './common';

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

export function KhachHangView() {
  const { can, isAdmin } = useAuth();
  const { data, error, loading, reload } = useRpc<KhTree>('kh_tree');
  const act = useAction();
  const [sel, setSel] = useState<number | null>(null);
  const [shut, setShut] = useState<Set<number>>(new Set());
  const [node, setNode] = useState<NodeForm | null>(null);
  const [cus, setCus] = useState<CusForm | null>(null);
  const canSua = can('po.t') || can('po.s');

  const nodes = flatTree(data?.nodes || []);
  const byId = new Map(nodes.map((n) => [n.id, n]));
  const hidden = (n: KhNode) => {
    for (let p = n.parent_id; p; p = byId.get(p)?.parent_id ?? null) if (shut.has(p)) return true;
    return false;
  };
  const inSub = (nodeId: number) => {
    if (sel === null) return true;
    for (let p: number | null = nodeId; p; p = byId.get(p)?.parent_id ?? null) if (p === sel) return true;
    return false;
  };
  const customers = (data?.customers || []).filter((c) => inSub(c.node_id));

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
      <ErrorBox message={error || act.error} onClose={() => act.setError(null)} />
      {loading && !data && <Loading />}
      {data && (
        <div className="grid lg:grid-cols-[minmax(0,1fr)_minmax(0,1.3fr)] gap-3">
          <Card className="p-2 overflow-x-auto">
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
          <Card className="overflow-x-auto">
            {sel !== null && data.can_gia && (
              <div className="px-3 py-2 text-xs border-b border-slate-100">
                Giá trị PO của nhánh <b>{byId.get(sel)?.name}</b>: <Money usd={byId.get(sel)?.usd} vnd={byId.get(sel)?.vnd} />
              </div>
            )}
            {customers.length === 0 ? (
              <Empty text="Chưa có khách hàng trong nhánh này" />
            ) : (
              <table className="w-full">
                <thead>
                  <tr className="border-b border-slate-200">
                    {['Mã', 'Tên khách hàng', 'Liên hệ', 'PO', ''].map((h) => (
                      <th key={h} className={th}>
                        {h}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {customers.map((c) => (
                    <tr key={c.id} className={cn('border-b border-slate-100', !c.active && 'opacity-50')}>
                      <td className={td}>
                        <b>{c.code}</b>
                      </td>
                      <td className={td}>
                        {c.name}
                        <div className="text-[11px] text-slate-400">{c.attrs.path}</div>
                        {c.tax_code && <div className="text-[11px] text-slate-400">MST {c.tax_code}</div>}
                      </td>
                      <td className={td}>
                        {c.contact} {c.phone}
                        <div className="text-[11px] text-slate-400">{c.address}</div>
                      </td>
                      <td className={td}>{c.n_po}</td>
                      <td className={td}>
                        {canSua && (
                          <button type="button" className={icon} title="Sửa" onClick={() => editCus(c)}>
                            <Pencil className="w-3.5 h-3.5" />
                          </button>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Card>
        </div>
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
