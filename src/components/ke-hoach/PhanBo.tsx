'use client';

// Bảng phân bổ hạng mục PO vào LSX (Tạo LSX, Sửa kế hoạch) và lý do khi vượt SL đơn hàng (quy tắc 12.11).
// Chỉ lệnh L trừ vào SL đơn hàng; mẫu (M) và làm lại (F) hiện riêng.
import React, { useState } from 'react';
import { Field, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import { LOAI, LY_DO_VUOT, SlDong, trangLsx } from './common';
import { soHopLe } from './DotSua';

export interface DongPb {
  line_id: number;
  name: string;
  unit: string;
  po_qty: number;
  po_due: string;
  sl: SlDong;
}
export type ChonPb = Record<number, { qty: string; due: string }>;
export interface LyDo {
  vuot_ly_do: string;
  vuot_ghi_chu: string;
}

const COT = 'sm:grid sm:grid-cols-[minmax(0,1fr)_3.5rem_4.5rem_5.5rem_4rem_8.5rem] sm:gap-2 sm:items-start';

/** Hạng mục mà tổng lệnh L (kể cả lệnh đang lập) vượt SL đơn hàng */
export const dongVuot = (ds: DongPb[], chon: ChonPb, kind: string) =>
  kind !== 'L'
    ? []
    : ds
        .filter((l) => chon[l.line_id])
        .map((l) => ({ ...l, lap: soHopLe(chon[l.line_id].qty) || 0, tong: Number(l.sl.da) + (soHopLe(chon[l.line_id].qty) || 0) }))
        .filter((l) => l.lap > 0 && l.tong > Number(l.po_qty));

export function BangPhanBo({
  ds,
  chon,
  set,
  kind,
  chonDuoc,
}: {
  ds: DongPb[];
  chon: ChonPb;
  set: (c: ChonPb) => void;
  kind: string;
  /** có ô tick chọn hạng mục (form Tạo LSX) */
  chonDuoc?: boolean;
}) {
  const [mo, setMo] = useState<number | null>(null);
  const nhan = (t: string) => <span className="sm:hidden text-slate-500 mr-1">{t}:</span>;
  return (
    <div className="border border-slate-200 rounded-lg text-xs">
      <div className={cn('hidden px-3 py-1.5 bg-slate-50 border-b border-slate-200 rounded-t-lg text-[11px] font-bold text-slate-600', COT)}>
        <span>Hạng mục</span>
        <span className="text-right">SL ĐH</span>
        <span className="text-right">Đã lập LSX</span>
        <span>Lập LSX này</span>
        <span className="text-right">Còn lại</span>
        <span>Hạn hoàn thành</span>
      </div>
      {ds.map((l) => {
        const c = chon[l.line_id];
        const da = Number(l.sl.da);
        const con = Number(l.po_qty) - da - (c && kind === 'L' ? soHopLe(c.qty) || 0 : 0);
        const doi = (v: Partial<{ qty: string; due: string }>) => set({ ...chon, [l.line_id]: { ...chon[l.line_id], ...v } });
        return (
          <div key={l.line_id} className={cn('px-3 py-2 border-b border-slate-100 last:border-0 space-y-1 sm:space-y-0', c && 'bg-blue-50')}>
            <div className={COT}>
              <label className="flex items-start gap-2 min-w-0">
                {chonDuoc && (
                  <input
                    type="checkbox"
                    className="mt-0.5"
                    checked={!!c}
                    onChange={(e) => {
                      const n = { ...chon };
                      const du = Math.max(0, Number(l.po_qty) - da);
                      if (e.target.checked) n[l.line_id] = { qty: du ? String(du) : '', due: l.po_due };
                      else delete n[l.line_id];
                      set(n);
                    }}
                  />
                )}
                <span className="min-w-0">
                  <b className="text-slate-800 break-words">{l.name}</b>
                  <span className="block text-[11px] text-slate-600">
                    {l.unit} · giao {fmtDate(l.po_due)}
                  </span>
                  {(Number(l.sl.mau) > 0 || Number(l.sl.lai) > 0) && (
                    <span className="block text-[11px] text-slate-600">
                      Mẫu: {fmtNum(l.sl.mau, 2)} · Làm lại: {fmtNum(l.sl.lai, 2)}
                    </span>
                  )}
                  {da >= Number(l.po_qty) && <span className="inline-block text-[11px] font-semibold text-amber-800 bg-amber-100 rounded px-1.5">Đã lập đủ</span>}
                </span>
              </label>
              <div className="sm:text-right whitespace-nowrap">
                {nhan('SL ĐH')}
                {fmtNum(l.po_qty, 2)}
              </div>
              <div className="sm:text-right whitespace-nowrap">
                {nhan('Đã lập LSX')}
                {l.sl.ds.length ? (
                  <button type="button" className="font-semibold text-blue-700 underline" aria-expanded={mo === l.line_id} title="Xem các LSX trước" onClick={() => setMo(mo === l.line_id ? null : l.line_id)}>
                    {fmtNum(da, 2)}
                  </button>
                ) : (
                  fmtNum(da, 2)
                )}
              </div>
              <div>
                {nhan('Lập LSX này')}
                {c ? (
                  <input className={cn(inputCls, '!py-1')} inputMode="decimal" aria-label={`Lập LSX này: ${l.name}`} value={c.qty} onChange={(e) => doi({ qty: e.target.value })} />
                ) : (
                  <span className="text-slate-500">—</span>
                )}
              </div>
              <div className={cn('sm:text-right whitespace-nowrap font-semibold', con < 0 ? 'text-rose-700' : 'text-slate-700')}>
                {nhan('Còn lại')}
                {fmtNum(con, 2)}
              </div>
              <div>
                {c ? <input type="date" className={cn(inputCls, '!py-1')} aria-label={`Hạn ${l.name}`} value={c.due} onChange={(e) => doi({ due: e.target.value })} /> : null}
              </div>
            </div>
            {mo === l.line_id && (
              <ul className="mt-1 border-l-2 border-blue-300 pl-2 space-y-0.5 text-[11px] text-slate-700">
                {l.sl.ds.map((x) => (
                  <li key={x.code} className="flex flex-wrap gap-x-2">
                    <a href={trangLsx(x.code)} target="_blank" rel="noreferrer" className="font-semibold text-blue-700 hover:underline whitespace-nowrap">
                      {x.code}
                    </a>
                    <span>{LOAI[x.kind]}</span>
                    <span className="font-semibold">
                      {fmtNum(x.qty, 2)} {l.unit}
                    </span>
                    <span>{x.status === 'TAM_DUNG' ? 'Đang dừng' : x.duyet === 'NHAP' ? 'Nháp' : x.duyet === 'CHO_DUYET' ? 'Chờ duyệt' : x.status === 'HOAN_THANH' ? 'Hoàn thành' : 'Đã phát hành'}</span>
                  </li>
                ))}
              </ul>
            )}
          </div>
        );
      })}
    </div>
  );
}

/** Cảnh báo vượt và ô lý do (bắt buộc khi LSX này cần duyệt phần vượt) */
export function HopVuot({ ds, lyDo, set, canLyDo }: { ds: ReturnType<typeof dongVuot>; lyDo: LyDo; set: (v: LyDo) => void; canLyDo: boolean }) {
  if (!ds.length) return null;
  return (
    <div role="alert" className="text-[11px] text-slate-800 bg-amber-50 border border-amber-300 rounded-lg px-3 py-2 space-y-2">
      {ds.map((l) => (
        <div key={l.line_id} className="font-semibold text-rose-700">
          “{l.name}”: tổng LSX {fmtNum(l.tong, 2)} &gt; SL ĐH {fmtNum(l.po_qty, 2)} (vượt {fmtNum(l.tong - Number(l.po_qty), 2)}). {canLyDo ? 'Cần TP kế hoạch duyệt.' : 'Phần vượt thuộc lệnh lập sau.'}
        </div>
      ))}
      {canLyDo && (
        <div className="grid sm:grid-cols-2 gap-2">
          <Field label="Lý do vượt" required>
            <select className={inputCls} value={lyDo.vuot_ly_do} onChange={(e) => set({ ...lyDo, vuot_ly_do: e.target.value })}>
              <option value="">Chọn lý do…</option>
              {Object.entries(LY_DO_VUOT).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </Field>
          <Field label="Ghi chú" required>
            <input className={inputCls} value={lyDo.vuot_ghi_chu} onChange={(e) => set({ ...lyDo, vuot_ghi_chu: e.target.value })} />
          </Field>
        </div>
      )}
    </div>
  );
}
