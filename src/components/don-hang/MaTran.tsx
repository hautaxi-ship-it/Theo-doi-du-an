'use client';

// Ma trận "Nhóm khách hàng × Nhà máy": ô tô đậm nhạt theo mức (một màu), bấm ô mở danh sách PO đã lọc.
import React, { useState } from 'react';
import { ChevronDown, ChevronRight } from 'lucide-react';
import { EmptyState, PlantBadge, usePhamVi } from '@/components/chung';
import { Card } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import type { Customer, KhNode, PoRow } from '@/types';
import { flatTree, nodeSet } from './common';
import { CHI_SO, ChiSo, giaTri, soGon } from './kh-chung';

export function MaTran({ nodes, customers, pos, sel, metric, chon }: { nodes: KhNode[]; customers: Customer[]; pos: PoRow[]; sel: number | null; metric: ChiSo; chon: React.ReactNode }) {
  const [mo, setMo] = useState<Set<number>>(new Set());
  // cột theo phạm vi: một nhà máy, hoặc mọi nhà máy được xem
  const PLANTS = usePhamVi().hien;
  const all = flatTree(nodes);
  const byId = new Map(all.map((n) => [n.id, n]));
  const goc = sel === null ? null : byId.get(sel) || null;
  const phamVi = goc ? nodeSet(nodes, goc.id) : null;
  const sau = goc?.depth || 0;
  const hien = all.filter((n) => {
    if (phamVi && !phamVi.has(n.id)) return false;
    if (goc && n.id === goc.id) return true;
    for (let p = n.parent_id; p && p !== goc?.parent_id; p = byId.get(p)?.parent_id ?? null) if (!mo.has(p) && p !== goc?.id) return false;
    return true;
  });
  const tinh = (key: string, ten: string, depth: number, link: string, rs: PoRow[], nodeId: number | null, co: boolean) => ({
    key, ten, depth, link, nodeId, co,
    cot: PLANTS.map((p) => giaTri(rs.filter((r) => r.plant === p), metric)),
    tong: giaTri(rs, metric),
  });
  // hàng nhóm; nhóm đang mở thì hiện thêm khách trực thuộc (cấp cuối)
  const dong = hien.flatMap((n) => {
    const ids = nodeSet(nodes, n.id);
    const khach = customers.filter((c) => c.node_id === n.id);
    const co = khach.length > 0 || nodes.some((x) => x.parent_id === n.id);
    const hang = tinh(`n${n.id}`, n.name, n.depth, `node_id=${n.id}`, pos.filter((r) => ids.has(r.node_id)), n.id, co);
    const con = mo.has(n.id) || n.id === goc?.id ? khach.map((c) => tinh(`k${c.id}`, c.name, n.depth + 1, `kh=${c.id}&node_id=`, pos.filter((r) => r.customer_id === c.id), null, false)) : [];
    return [hang, ...con];
  });
  // thang màu tính trên các ô đang hiện, không tính cột Tổng
  const max = Math.max(1, ...dong.flatMap((d) => d.cot));
  const o = (v: number, link: string, ten: string, plant: string, tong?: boolean) => {
    const muc = tong || !v ? 0 : 0.12 + 0.73 * (v / max);
    return (
      <td key={plant || 'tong'} className="p-[1px]">
        <a
          href={v ? `/po?${link}&plant=${plant}&status=_khong_huy` : undefined}
          title={v ? `${ten} · ${plant || 'Tất cả'}: ${v.toLocaleString('vi-VN')} (${CHI_SO[metric]}) — bấm để xem PO` : undefined}
          className={cn('block rounded px-2 py-1.5 text-right text-xs tabular-nums', tong && 'font-bold', v ? 'hover:ring-2 hover:ring-blue-500' : 'text-slate-300')}
          style={muc ? { background: `rgb(var(--acc-600) / ${muc.toFixed(2)})`, color: muc > 0.5 ? '#fff' : undefined } : undefined}
        >
          {v ? soGon(v) : '·'}
        </a>
      </td>
    );
  };
  return (
    <Card className="p-2 overflow-x-auto">
      <div className="flex flex-wrap items-center justify-between gap-2 px-1 pb-2">
        <span className="text-xs font-bold text-slate-800">
          Nhóm khách hàng × Nhà máy <span className="font-normal text-slate-400">({CHI_SO[metric]}, không tính PO hủy)</span>
        </span>
        {chon}
      </div>
      {pos.length === 0 ? (
        <EmptyState text="Chưa có PO" />
      ) : (
        <table className="w-full min-w-[420px]">
          <thead>
            <tr>
              <th className="text-left text-[10px] font-bold uppercase text-slate-500 px-1">Nhóm</th>
              {PLANTS.map((p) => (
                <th key={p} className="w-[17%] text-right px-2">
                  <PlantBadge plant={p} />
                </th>
              ))}
              <th className="w-[17%] text-right px-2 text-[10px] font-bold uppercase text-slate-500">Tổng</th>
            </tr>
          </thead>
          <tbody>
            {dong.map((d) => (
              <tr key={d.key}>
                <td className="text-xs text-slate-800 pr-2 whitespace-nowrap" style={{ paddingLeft: (d.depth - sau) * 14 }}>
                  <button
                    type="button"
                    className="w-5 align-middle text-slate-400"
                    aria-label="Mở / gập nhóm"
                    disabled={!d.co}
                    onClick={() => setMo((s) => (s.has(d.nodeId!) ? new Set(Array.from(s).filter((x) => x !== d.nodeId)) : new Set(Array.from(s).concat(d.nodeId!))))}
                  >
                    {d.co && d.nodeId !== goc?.id && (mo.has(d.nodeId!) ? <ChevronDown className="w-3.5 h-3.5" /> : <ChevronRight className="w-3.5 h-3.5" />)}
                  </button>
                  <span className={d.nodeId === null ? 'text-slate-500' : d.depth === sau ? 'font-bold' : ''}>{d.ten}</span>
                </td>
                {PLANTS.map((p, i) => o(d.cot[i], d.link, d.ten, p))}
                {o(d.tong, d.link, d.ten, '', true)}
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </Card>
  );
}
