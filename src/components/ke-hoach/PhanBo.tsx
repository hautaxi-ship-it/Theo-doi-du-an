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
  po_no?: string;
  po_qty: number;
  po_due: string;
  sl: SlDong;
}
export type ChonPb = Record<number, { qty: string; due: string }>;
export interface LyDo {
  vuot_ly_do: string;
  vuot_ghi_chu: string;
}

/** Hạng mục mà tổng lệnh L (kể cả lệnh đang lập) vượt SL đơn hàng */
export const dongVuot = (ds: DongPb[], chon: ChonPb, kind: string) =>
  kind !== 'L'
    ? []
    : ds
        .filter((l) => chon[l.line_id])
        .map((l) => ({ ...l, lap: soHopLe(chon[l.line_id].qty) || 0, tong: Number(l.sl.da) + (soHopLe(chon[l.line_id].qty) || 0) }))
        .filter((l) => l.lap > 0 && l.tong > Number(l.po_qty));

/**
 * Bảng chọn PO / hạng mục dùng chung cho mọi form lập và sửa LSX:
 * Chọn | PO / Hạng mục | SL đơn hàng | Đã lập LSX | Lập LSX này | Còn lại (= SL ĐH − Đã lập − Lập LSX này).
 * Dòng tổng cộng theo từng đơn vị tính.
 */
export function BangPhanBo({
  ds,
  chon,
  set,
  kind,
  khoaChon,
  coHan,
  noiBat,
  duoi,
}: {
  ds: DongPb[];
  chon: ChonPb;
  set: (c: ChonPb) => void;
  kind: string;
  /** không cho tick / bỏ hạng mục (sửa kế hoạch lệnh thường) hoặc khóa cả bảng */
  khoaChon?: boolean | 'tat_ca';
  /** có cột Hạn hoàn thành của từng hạng mục */
  coHan?: boolean;
  noiBat?: (lineId: number) => boolean;
  /** dòng ghi thêm dưới tổng (lệnh theo dự báo: phân bổ / chưa phân bổ) */
  duoi?: React.ReactNode;
}) {
  const [mo, setMo] = useState<number | null>(null);
  const nhan = (t: string) => <span className="sm:hidden text-slate-500 mr-1">{t}:</span>;
  const cot = cn(
    'grid grid-cols-[1.5rem_minmax(0,1fr)] gap-x-2 gap-y-1 items-start',
    coHan ? 'sm:grid-cols-[2rem_minmax(0,1fr)_4.5rem_4rem_5.5rem_4.5rem_8.5rem]' : 'sm:grid-cols-[2rem_minmax(0,1fr)_5.5rem_5rem_7rem_6rem]'
  );
  const o = 'col-start-2 sm:col-start-auto';
  const lapCua = (l: DongPb) => (chon[l.line_id] ? soHopLe(chon[l.line_id].qty) || 0 : 0);
  const conCua = (l: DongPb) => Number(l.po_qty) - Number(l.sl.da) - (kind === 'L' ? lapCua(l) : 0);
  const conLai = (v: number) => (v < -1e-9 ? `vượt ${fmtNum(-v, 2)}` : fmtNum(v, 2));
  // tổng theo đơn vị tính (không cộng các đơn vị khác nhau với nhau)
  const tong = Array.from(new Set(ds.map((l) => l.unit))).map((u) => {
    const r = ds.filter((l) => l.unit === u);
    const cong = (f: (l: DongPb) => number) => r.reduce((t, l) => t + f(l), 0);
    return { u, dh: cong((l) => Number(l.po_qty)), da: cong((l) => Number(l.sl.da)), lap: cong(lapCua), con: cong(conCua) };
  });
  return (
    <div className="border border-slate-200 rounded-lg text-xs">
      <div className={cn(cot, 'hidden sm:grid px-3 py-1.5 bg-slate-50 border-b border-slate-200 rounded-t-lg text-[11px] font-bold text-slate-600')}>
        <span>Chọn</span>
        <span>PO / Hạng mục</span>
        <span className="text-right">SL đơn hàng</span>
        <span className="text-right">Đã lập LSX</span>
        <span>Lập LSX này</span>
        <span className="text-right">Còn lại</span>
        {coHan && <span>Hạn hoàn thành</span>}
      </div>
      {ds.map((l) => {
        const k = chon[l.line_id];
        const da = Number(l.sl.da);
        const con = conCua(l);
        const doi = (v: Partial<{ qty: string; due: string }>) => set({ ...chon, [l.line_id]: { ...chon[l.line_id], ...v } });
        const ten = l.po_no && l.po_no !== l.name ? `${l.po_no} · ${l.name}` : l.name;
        return (
          <div key={l.line_id} className={cn('px-3 py-2 border-b border-slate-100', k ? 'bg-blue-50' : noiBat?.(l.line_id) && 'bg-blue-50/50')}>
            <div className={cot}>
              <input
                type="checkbox"
                className="mt-0.5 justify-self-start"
                aria-label={`Chọn ${ten}`}
                checked={!!k}
                disabled={!!khoaChon}
                title={khoaChon ? 'Không bỏ / thêm hạng mục ở đây' : undefined}
                onChange={(e) => {
                  const n = { ...chon };
                  const du = Math.max(0, Number(l.po_qty) - da);
                  if (e.target.checked) n[l.line_id] = { qty: du ? String(du) : '', due: l.po_due };
                  else delete n[l.line_id];
                  set(n);
                }}
              />
              <span className="min-w-0">
                <b className="text-slate-800 break-words">{ten}</b>
                <span className="block text-[11px] text-slate-600">
                  {l.unit} · giao {fmtDate(l.po_due)}
                </span>
                {(Number(l.sl.mau) > 0 || Number(l.sl.lai) > 0) && (
                  <span className="block text-[11px] text-slate-600">
                    Mẫu: {fmtNum(l.sl.mau, 2)} · Làm lại: {fmtNum(l.sl.lai, 2)}{Number(l.sl.lai) > 0 && ' chi tiết'}
                  </span>
                )}
                {da >= Number(l.po_qty) && <span className="inline-block text-[11px] font-semibold text-amber-800 bg-amber-100 rounded px-1.5">Đã lập đủ</span>}
              </span>
              <div className={cn(o, 'sm:text-right whitespace-nowrap')}>
                {nhan('SL đơn hàng')}
                {fmtNum(l.po_qty, 2)}
              </div>
              <div className={cn(o, 'sm:text-right whitespace-nowrap')}>
                {nhan('Đã lập LSX')}
                {l.sl.ds.length ? (
                  <button type="button" className="font-semibold text-blue-700 underline" aria-expanded={mo === l.line_id} title="Xem các LSX trước" onClick={() => setMo(mo === l.line_id ? null : l.line_id)}>
                    {fmtNum(da, 2)}
                  </button>
                ) : (
                  fmtNum(da, 2)
                )}
              </div>
              <div className={o}>
                {nhan('Lập LSX này')}
                {k ? (
                  <input className={cn(inputCls, '!py-1')} inputMode="decimal" disabled={khoaChon === 'tat_ca'} aria-label={`Lập LSX này: ${ten}`} value={k.qty} onChange={(e) => doi({ qty: e.target.value })} />
                ) : (
                  <span className="text-slate-500">—</span>
                )}
              </div>
              <div className={cn(o, 'sm:text-right whitespace-nowrap font-semibold', con < -1e-9 ? 'text-rose-700' : 'text-slate-700')}>
                {nhan('Còn lại')}
                {conLai(con)}
              </div>
              {coHan && (
                <div className={o}>
                  {k ? <input type="date" className={cn(inputCls, '!py-1')} aria-label={`Hạn ${ten}`} value={k.due} onChange={(e) => doi({ due: e.target.value })} /> : null}
                </div>
              )}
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
      {tong.map((t) => (
        <div key={t.u} className={cn(cot, 'px-3 py-2 border-t border-slate-200 bg-slate-50 font-bold text-slate-800')}>
          <span />
          <span>
            Tổng{tong.length > 1 ? ` (${t.u})` : ''} · {ds.filter((l) => l.unit === t.u).length} dòng
          </span>
          <div className={cn(o, 'sm:text-right whitespace-nowrap')}>
            {nhan('SL đơn hàng')}
            {fmtNum(t.dh, 2)}
          </div>
          <div className={cn(o, 'sm:text-right whitespace-nowrap')}>
            {nhan('Đã lập LSX')}
            {fmtNum(t.da, 2)}
          </div>
          <div className={cn(o, 'whitespace-nowrap')}>
            {nhan('Lập LSX này')}
            {fmtNum(t.lap, 2)}
          </div>
          <div className={cn(o, 'sm:text-right whitespace-nowrap', t.con < -1e-9 && 'text-rose-700')}>
            {nhan('Còn lại')}
            {conLai(t.con)}
          </div>
          {coHan && <span className="hidden sm:block" />}
        </div>
      ))}
      {duoi && <div className="px-3 py-2 border-t border-slate-200 text-slate-700">{duoi}</div>}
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
