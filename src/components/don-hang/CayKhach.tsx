'use client';

// Cây khách hàng: nhóm (thư mục) và khách hàng (cấp cuối). Nút thao tác chỉ hiện khi rê chuột (màn cảm ứng: ở mục đang chọn),
// nằm nổi bên phải nên không làm tên xuống dòng.
import React, { useState } from 'react';
import { ArrowDown, ArrowUp, Building2, ChevronDown, ChevronRight, Folder, FolderOpen, Pencil, Plus, Trash2 } from 'lucide-react';
import { Card, btnSecondary } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { cn } from '@/lib/utils';
import type { Customer, KhNode } from '@/types';
import { flatTree } from './common';

export interface CayProps {
  nodes: KhNode[];
  customers: Customer[];
  sel: number | null;
  onSel: (id: number | null) => void;
  onOpen: (id: number) => void;
  onThemNhom: (parentId: number | null) => void;
  onThemKhach: (nodeId: number) => void;
  onSuaNhom: (n: KhNode) => void;
  onSuaKhach: (c: Customer) => void;
  onLenXuong: (id: number, dir: number) => void;
  onXoaNhom: (n: KhNode) => void;
  onXoaKhach: (c: Customer) => void;
}

const nut = 'p-1 text-slate-500 hover:text-blue-700';

function Noi({ chon, children }: { chon: boolean; children: React.ReactNode }) {
  return (
    <span
      className={cn(
        'absolute right-1 top-1/2 -translate-y-1/2 items-center bg-white border border-slate-200 rounded-md shadow-sm',
        'hidden group-hover:flex group-focus-within:flex',
        chon && '[@media(hover:none)]:flex'
      )}
    >
      {children}
    </span>
  );
}

export function CayKhach(p: CayProps) {
  const { can, isAdmin } = useAuth();
  const canSua = can('po.t') || can('po.s');
  const [shut, setShut] = useState<Set<number>>(new Set());
  const [them, setThem] = useState<number | null>(null);
  const [moCay, setMoCay] = useState(false);
  const all = flatTree(p.nodes);
  const byId = new Map(all.map((n) => [n.id, n]));
  const an = (n: KhNode) => {
    for (let i = n.parent_id; i; i = byId.get(i)?.parent_id ?? null) if (shut.has(i)) return true;
    return false;
  };
  const dong = (id: number) => setShut((s) => (s.has(id) ? new Set(Array.from(s).filter((x) => x !== id)) : new Set(Array.from(s).concat(id))));

  return (
    <div className="space-y-2">
      <button type="button" className={cn(btnSecondary, 'lg:hidden w-full')} aria-expanded={moCay} onClick={() => setMoCay(!moCay)}>
        Cây khách hàng{p.sel !== null && `: ${byId.get(p.sel)?.name}`} {moCay ? <ChevronDown className="w-3.5 h-3.5" /> : <ChevronRight className="w-3.5 h-3.5" />}
      </button>
      <Card className={cn('p-2 lg:block lg:max-h-[380px] lg:overflow-y-auto', !moCay && 'hidden')}>
        <div className="flex items-center justify-between px-2 py-1">
          <button type="button" className={cn('text-xs font-bold', p.sel === null ? 'text-blue-700' : 'text-slate-600')} onClick={() => p.onSel(null)}>
            Tất cả nhóm
          </button>
          {isAdmin && (
            <button type="button" className={nut} title="Thêm nhóm gốc" aria-label="Thêm nhóm gốc" onClick={() => p.onThemNhom(null)}>
              <Plus className="w-4 h-4" />
            </button>
          )}
        </div>
        {all
          .filter((n) => !an(n))
          .map((n) => {
            const khach = p.customers.filter((c) => c.node_id === n.id);
            const coCon = khach.length > 0 || all.some((x) => x.parent_id === n.id);
            const mo = !shut.has(n.id);
            const Icon = mo && coCon ? FolderOpen : Folder;
            return (
              <React.Fragment key={n.id}>
                <div
                  className={cn('group relative flex items-center rounded-lg text-xs', p.sel === n.id ? 'bg-blue-50' : 'hover:bg-slate-50')}
                  style={{ paddingLeft: n.depth * 14 }}
                  onMouseLeave={() => setThem(null)}
                >
                  <button type="button" className="p-1 w-6 shrink-0 text-slate-400" onClick={() => dong(n.id)} aria-label="Mở / đóng nhóm">
                    {coCon && (mo ? <ChevronDown className="w-3.5 h-3.5" /> : <ChevronRight className="w-3.5 h-3.5" />)}
                  </button>
                  <button type="button" className="flex-1 min-w-0 flex items-center gap-1.5 text-left py-1.5 font-semibold text-slate-700" onClick={() => p.onSel(n.id)} title={n.name}>
                    <Icon className="w-3.5 h-3.5 shrink-0 text-amber-500" aria-label="Nhóm" />
                    <span className="truncate">{n.name}</span>
                    {n.n_po > 0 && <span className="text-[10px] text-slate-400 whitespace-nowrap">{n.n_po} PO</span>}
                    {n.n_late > 0 && <span className="text-[10px] text-rose-600 whitespace-nowrap">{n.n_late} trễ</span>}
                  </button>
                  {canSua && (
                    <Noi chon={p.sel === n.id}>
                      <button type="button" className={nut} title="Thêm" aria-label={`Thêm vào ${n.name}`} aria-expanded={them === n.id} onClick={() => setThem(them === n.id ? null : n.id)}>
                        <Plus className="w-3.5 h-3.5" />
                      </button>
                      {isAdmin && (
                        <>
                          <button type="button" className={nut} title="Đổi tên / chuyển nhóm" aria-label="Sửa nhóm" onClick={() => p.onSuaNhom(n)}>
                            <Pencil className="w-3.5 h-3.5" />
                          </button>
                          <button type="button" className={nut} title="Lên" aria-label="Lên" onClick={() => p.onLenXuong(n.id, -1)}>
                            <ArrowUp className="w-3.5 h-3.5" />
                          </button>
                          <button type="button" className={nut} title="Xuống" aria-label="Xuống" onClick={() => p.onLenXuong(n.id, 1)}>
                            <ArrowDown className="w-3.5 h-3.5" />
                          </button>
                          <button type="button" className={nut} title="Xóa nhóm" aria-label="Xóa nhóm" onClick={() => p.onXoaNhom(n)}>
                            <Trash2 className="w-3.5 h-3.5" />
                          </button>
                        </>
                      )}
                    </Noi>
                  )}
                  {them === n.id && (
                    <span className="absolute right-1 top-full z-20 bg-white border border-slate-200 rounded-lg shadow-xl p-1 flex flex-col text-left">
                      {isAdmin && (
                        <button type="button" className="flex items-center gap-2 px-3 py-1.5 text-xs hover:bg-slate-50 whitespace-nowrap" onClick={() => (setThem(null), p.onThemNhom(n.id))}>
                          <Folder className="w-3.5 h-3.5 text-amber-500" /> Thêm nhóm con
                        </button>
                      )}
                      <button type="button" className="flex items-center gap-2 px-3 py-1.5 text-xs hover:bg-slate-50 whitespace-nowrap" onClick={() => (setThem(null), p.onThemKhach(n.id))}>
                        <Building2 className="w-3.5 h-3.5 text-blue-600" /> Thêm khách hàng
                      </button>
                    </span>
                  )}
                </div>
                {mo &&
                  khach.map((c) => (
                    <div key={`k${c.id}`} className={cn('group relative flex items-center rounded-lg text-xs hover:bg-slate-50', !c.active && 'italic')} style={{ paddingLeft: (n.depth + 1) * 14 + 24 }}>
                      <button type="button" className="flex-1 min-w-0 flex items-center gap-1.5 text-left py-1 text-slate-600" onClick={() => p.onOpen(c.id)} title={c.name}>
                        <Building2 className="w-3.5 h-3.5 shrink-0 text-blue-600" aria-label="Khách hàng" />
                        <span className="truncate">{c.name}</span>
                        {c.is_demo && <span className="text-[9px] px-1 rounded border border-slate-300 text-slate-400">demo</span>}
                        {!c.active && <span className="text-[9px] px-1 rounded border border-slate-300 text-slate-500">ngừng</span>}
                      </button>
                      {canSua && (
                        <Noi chon={false}>
                          <button type="button" className={nut} title="Sửa khách hàng" aria-label={`Sửa ${c.name}`} onClick={() => p.onSuaKhach(c)}>
                            <Pencil className="w-3.5 h-3.5" />
                          </button>
                          {isAdmin && (
                            <button type="button" className={nut} title="Xóa khách hàng" aria-label={`Xóa ${c.name}`} onClick={() => p.onXoaKhach(c)}>
                              <Trash2 className="w-3.5 h-3.5" />
                            </button>
                          )}
                        </Noi>
                      )}
                    </div>
                  ))}
              </React.Fragment>
            );
          })}
      </Card>
    </div>
  );
}
