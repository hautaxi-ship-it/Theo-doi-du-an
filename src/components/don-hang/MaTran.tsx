'use client';

// Ma trận "Nhóm khách hàng × Nhà máy": ô tô đậm nhạt theo mức (một màu), bấm ô mở danh sách PO đã lọc.
import React, { useState } from 'react';
import { ChevronDown, ChevronRight } from 'lucide-react';
import { EmptyState, PlantBadge } from '@/components/chung';
import { Card } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import type { KhNode, PoRow } from '@/types';
import { PLANTS, flatTree, nodeSet } from './common';
import { CHI_SO, ChiSo, giaTri, soGon } from './kh-chung';

export function MaTran({ nodes, pos, sel, metric, chon }: { nodes: KhNode[]; pos: PoRow[]; sel: number | null; metric: ChiSo; chon: React.ReactNode }) {
  const [mo, setMo] = useState<Set<number>>(new Set());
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
  const dong = hien.map((n) => {
    const ids = nodeSet(nodes, n.id);
    const rs = pos.filter((r) => ids.has(r.node_id));
    return { n, cot: PLANTS.map((p) => giaTri(rs.filter((r) => r.plant === p), metric)), tong: giaTri(rs, metric), co: nodes.some((x) => x.parent_id === n.id) };
  });
  // thang màu tính trên các ô đang hiện, không tính cột Tổng
  const max = Math.max(1, ...dong.flatMap((d) => d.cot));
  const o = (v: number, nodeId: number, plant: string, tong?: boolean) => {
    const muc = tong || !v ? 0 : 0.12 + 0.73 * (v / max);
    return (
      <td key={plant || 'tong'} className="p-[1px]">
        <a
          href={v ? `/po?node_id=${nodeId}&plant=${plant}&status=_khong_huy` : undefined}
          title={v ? `${byId.get(nodeId)?.name} · ${plant || 'Tất cả'}: ${v.toLocaleString('vi-VN')} (${CHI_SO[metric]}) — bấm để xem PO` : undefined}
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
            {dong.map(({ n, cot, tong, co }) => (
              <tr key={n.id}>
                <td className="text-xs text-slate-800 pr-2 whitespace-nowrap" style={{ paddingLeft: (n.depth - sau) * 14 }}>
                  <button
                    type="button"
                    className="w-5 align-middle text-slate-400"
                    aria-label="Mở / gập nhóm"
                    disabled={!co}
                    onClick={() => setMo((s) => (s.has(n.id) ? new Set(Array.from(s).filter((x) => x !== n.id)) : new Set(Array.from(s).concat(n.id))))}
                  >
                    {co && n.id !== goc?.id && (mo.has(n.id) ? <ChevronDown className="w-3.5 h-3.5" /> : <ChevronRight className="w-3.5 h-3.5" />)}
                  </button>
                  <span className={n.depth === sau ? 'font-bold' : ''}>{n.name}</span>
                </td>
                {PLANTS.map((p, i) => o(cot[i], n.id, p))}
                {o(tong, n.id, '', true)}
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </Card>
  );
}
