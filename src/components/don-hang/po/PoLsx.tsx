'use client';

// Tab Lệnh sản xuất: các LSX của PO và việc nối LSX với hạng mục.
import React, { useState } from 'react';
import { EmptyState, PlantBadge, StatusChip } from '@/components/chung';
import { ErrorBox, Field, Modal, SuccessBox, btnPrimary, btnSecondary, fmtNum, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { LSX_KIND_LABEL, LSX_SRC_LABEL } from '@/types';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { PoDetailData } from '@/types';
import { NhanChoIo, mauPct, td, th, useAction, useRpc } from '../common';

export function PoLsx({ po, onChanged }: { po: PoDetailData; onChanged: () => void }) {
  const { can } = useAuth();
  const act = useAction();
  const [noi, setNoi] = useState(false);
  const [link, setLink] = useState<{ code: string; qty: Record<number, string> }>({ code: '', qty: {} });
  const [warn, setWarn] = useState<string | null>(null);
  const lsxList = useRpc<{ code: string; kind: string; order_name: string | null }[]>(noi ? 'lsx_for_po' : null, { p_id: po.id });
  const duocNoi = (can('po.s') || can('data.t')) && po.status !== 'HUY';

  const chon = (code: string) => {
    const cur = po.lsx.find((x) => x.code === code);
    setLink({ code, qty: Object.fromEntries((cur?.lines || []).map((l) => [l.line_id, String(l.qty)])) });
  };
  const mo = (code: string) => {
    chon(code);
    act.setError(null);
    setNoi(true);
  };
  const luu = () =>
    act.run(async () => {
      const r = await rpc<{ warnings: string[] }>('lsx_lines_set', {
        p_code: link.code,
        p_lines: Object.entries(link.qty)
          .filter(([, v]) => v !== '' && Number(v) !== 0)
          .map(([line_id, qty]) => ({ line_id: Number(line_id), qty })),
      });
      setWarn(r.warnings.length ? r.warnings.join(' · ') : null);
      setNoi(false);
      onChanged();
    });
  const tenDong = (id: number) => po.lines.find((l) => l.id === id)?.name;

  return (
    <div className="space-y-3">
      <SuccessBox message={warn && `Đã lưu. Cảnh báo: ${warn}`} onClose={() => setWarn(null)} />
      {duocNoi && (
        <div className="flex justify-end">
          <button type="button" className={btnSecondary} onClick={() => mo('')}>
            Nối LSX với hạng mục
          </button>
        </div>
      )}
      {po.lsx.length === 0 ? (
        <EmptyState text="Chưa có LSX nào nối với PO" hint="LSX phát hành ở phân hệ Kế hoạch, chọn PO này làm nguồn." />
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full">
            <thead>
              <tr className="border-b border-slate-200">
                {['Mã LSX', 'Loại', 'Nguồn', 'Hạng mục PO', 'Số lượng', 'NM đầu mối', 'Chi tiết', 'Tiến độ', 'Trạng thái', 'Trễ', ''].map((h) => (
                  <th key={h} className={th}>
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {po.lsx.map((x) => (
                <tr key={x.code} className="border-b border-slate-100">
                  <td className={cn(td, 'whitespace-nowrap')}>
                    <a className="font-mono font-bold text-blue-700 hover:underline" href={`/lenh?lsx=${encodeURIComponent(x.code)}`}>
                      {x.code}
                    </a>
                    <div className="text-[11px] text-slate-400">{x.order_name}</div>
                    {po.chi_phap_nhan && x.kind !== 'F' && x.status !== 'HUY' && <NhanChoIo tu={po.plant} />}
                  </td>
                  <td className={td}>{LSX_KIND_LABEL[x.kind] || x.kind}</td>
                  <td className={td}>{LSX_SRC_LABEL[x.src as keyof typeof LSX_SRC_LABEL] || x.src}</td>
                  <td className={td}>{x.lines.length ? x.lines.map((k) => <div key={k.line_id}>{tenDong(k.line_id)}</div>) : <span className="text-slate-400">Chưa chọn</span>}</td>
                  <td className={td}>{x.lines.length ? x.lines.map((k) => <div key={k.line_id}>{fmtNum(k.qty, 2)}</div>) : '—'}</td>
                  <td className={td}>
                    <PlantBadge plant={x.plant} />
                  </td>
                  <td className={td}>{x.n_items}</td>
                  <td className={cn(td, 'font-bold', mauPct(x.pct).chu)}>{x.pct}%</td>
                  <td className={td}>{x.status === 'HUY' ? <StatusChip tone="mo">Hủy</StatusChip> : x.pct >= 100 ? <StatusChip tone="xong">Hoàn thành</StatusChip> : <StatusChip tone="xanh">Đang chạy</StatusChip>}</td>
                  <td className={td}>{x.late ? <StatusChip tone="do">Trễ hạn</StatusChip> : '—'}</td>
                  <td className={td}>
                    {can('po.s') && x.status !== 'HUY' && po.status !== 'HUY' && (
                      <button type="button" className="text-[11px] font-bold text-blue-700 hover:underline whitespace-nowrap" onClick={() => mo(x.code)}>
                        Sửa hạng mục
                      </button>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <Modal
        open={noi}
        title="Nối LSX với hạng mục PO"
        onClose={() => setNoi(false)}
        footer={
          <>
            <button type="button" className={btnSecondary} onClick={() => setNoi(false)}>
              Đóng
            </button>
            <button type="button" className={btnPrimary} disabled={act.busy || !link.code} onClick={luu}>
              Lưu
            </button>
          </>
        }
      >
        <ErrorBox message={act.error || lsxList.error} />
        <Field label="Lệnh sản xuất">
          <select className={inputCls} value={link.code} onChange={(e) => chon(e.target.value)}>
            <option value="">— Chọn LSX —</option>
            {lsxList.data?.map((x) => (
              <option key={x.code} value={x.code}>
                {x.code} {x.order_name}
              </option>
            ))}
          </select>
        </Field>
        {link.code &&
          po.lines.map((l) => (
            <div key={l.id} className="flex items-center gap-2 text-xs">
              <span className="flex-1">
                {l.name} (PO: {fmtNum(l.qty, 2)} {l.unit})
              </span>
              <input type="number" min="0" step="any" className={`${inputCls} !w-28`} value={link.qty[l.id] || ''} onChange={(e) => setLink({ ...link, qty: { ...link.qty, [l.id]: e.target.value } })} />
            </div>
          ))}
      </Modal>
    </div>
  );
}
