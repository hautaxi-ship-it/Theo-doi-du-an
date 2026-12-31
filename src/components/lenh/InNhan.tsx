'use client';

// In nhãn QR chi tiết (0059): chọn SL trên mỗi nhãn, xem trước, in, in lại; quản trị chỉnh cỡ nhãn dùng chung.
import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Printer, Settings2 } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { DetailDrawer } from '@/components/chung';
import { ErrorBox, Field, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import {
  LABEL_CSS, LABEL_FIELDS, LABEL_FIELD_NAME, LabelBuild, LabelCfgRaw, LabelItem,
  buildLabels, labelCfg, labelCfgRaw, labelRem, printLabels,
} from '@/lib/qr-label';
import { cn } from '@/lib/utils';

type LichSu = Record<string, { n: number; labels: number; last_at: string; last_by: string | null }>;
const XEM_TRUOC = 6;

export function InNhan({ items, cfgLuu, isAdmin, onSaved, onClose }: {
  items: LabelItem[];
  cfgLuu: unknown;
  isAdmin: boolean;
  onSaved: (v: LabelCfgRaw) => void;
  onClose: () => void;
}) {
  const [cfg, setCfg] = useState<LabelCfgRaw>(() => ({ ...labelCfgRaw(cfgLuu), lcode: 'qr' })); // màn hình Quét dùng camera: chỉ in QR
  const [per, setPer] = useState<Record<string, string>>({});
  const [kq, setKq] = useState<LabelBuild | null>(null);
  const [lichSu, setLichSu] = useState<LichSu>({});
  const [err, setErr] = useState<string | null>(null);
  const [msg, setMsg] = useState<string | null>(null);
  const [caiDat, setCaiDat] = useState(false);
  const [busy, setBusy] = useState(false);
  const box = useRef<HTMLDivElement>(null);
  const ids = useMemo(() => items.map((x) => x.id), [items]);

  const taiLichSu = useCallback(async () => {
    try {
      setLichSu(await rpc<LichSu>('qr_log_get', { p_ids: ids }));
    } catch (e) {
      setErr((e as Error).message);
    }
  }, [ids]);
  useEffect(() => void taiLichSu(), [taiLichSu]);

  useEffect(() => {
    const t = setTimeout(() => {
      if (box.current) setKq(buildLabels(box.current, items, labelCfg(cfg), per, (x) => x || ''));
    }, 250);
    return () => clearTimeout(t);
  }, [items, cfg, per]);

  const xemTruoc = useMemo(() => {
    if (!kq?.html) return '';
    const d = document.createElement('div');
    d.innerHTML = kq.html;
    return Array.from(d.children).slice(0, XEM_TRUOC).map((x) => x.outerHTML).join('');
  }, [kq]);

  const daIn = items.filter((x) => lichSu[x.id]).length;

  const in_ = async () => {
    if (!kq?.cfg || !kq.n) return;
    setErr(null);
    setMsg(null);
    // mở cửa sổ ngay trong lượt bấm (chờ máy chủ xong mới mở thì trình duyệt chặn), máy chủ đồng ý mới đổ nhãn vào
    const w = window.open('', '_blank', 'width=900,height=700');
    if (!w) {
      setErr('Trình duyệt chặn cửa sổ in. Hãy cho phép cửa sổ bật lên cho trang này rồi bấm lại.');
      return;
    }
    const rows = items.map((x) => {
      const p = kq.plan.filter((z) => z.i.id === x.id);
      return { id: x.id, n: p.length, per: p[0]?.a };
    });
    try {
      const r = await rpc<{ n: number; reprint: number }>('qr_log_add', { p_rows: rows });
      printLabels(w, kq.html, kq.cfg);
      setMsg(`Đã mở cửa sổ in ${fmtNum(kq.n)} nhãn và ghi nhật ký ${fmtNum(r.n)} chi tiết${r.reprint ? ` (${fmtNum(r.reprint)} chi tiết in lại)` : ''}.`);
      await taiLichSu();
    } catch (e) {
      w.close();
      setErr((e as Error).message);
    }
  };

  const luu = async () => {
    setBusy(true);
    setErr(null);
    setMsg(null);
    try {
      await rpc('label_cfg_put', { p: cfg });
      onSaved(cfg);
      setMsg('Đã lưu cỡ nhãn dùng chung.');
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  const so = (k: 'lw' | 'lh' | 'lq' | 'lp' | 'lfs', nhan: string, goi?: string) => (
    <Field label={nhan}>
      <input type="number" min={0} step="0.5" value={cfg[k]} placeholder={goi} onChange={(e) => setCfg((c) => ({ ...c, [k]: e.target.value }))} className={inputCls} />
    </Field>
  );

  return (
    <DetailDrawer
      title={`In nhãn QR · ${fmtNum(items.length)} chi tiết`}
      subtitle={daIn ? `${fmtNum(daIn)} chi tiết đã in trước đó (in lần này được ghi là in lại)` : 'Chưa chi tiết nào được in'}
      onClose={onClose}
      footer={
        <>
          <button type="button" className={btnSecondary} onClick={onClose}>Đóng</button>
          <button type="button" className={btnPrimary} onClick={() => void in_()} disabled={!kq?.n}>
            <Printer className="w-3.5 h-3.5" /> {daIn === items.length ? 'In lại' : 'In'} {kq?.n ? `${fmtNum(kq.n)} nhãn` : ''}
          </button>
        </>
      }
    >
      <style>{LABEL_CSS}</style>
      <ErrorBox message={err || kq?.err || null} />
      {msg && <div role="status" className="text-xs text-emerald-800 bg-emerald-50 border border-emerald-200 rounded-lg px-3 py-2">{msg}</div>}
      {(kq?.W || []).map((w) => (
        <div key={w.m} className={cn('text-[11px] rounded-lg border px-3 py-1.5', w.e ? 'text-rose-800 bg-rose-50 border-rose-200' : 'text-amber-800 bg-amber-50 border-amber-200')}>
          {w.m}
        </div>
      ))}

      {isAdmin && (
        <div className="border border-slate-200 rounded-lg">
          <button type="button" className="w-full flex items-center gap-2 px-3 py-2 text-xs font-bold text-slate-700" onClick={() => setCaiDat((v) => !v)} aria-expanded={caiDat}>
            <Settings2 className="w-3.5 h-3.5" /> Cài đặt nhãn (dùng chung, {cfg.lw} × {cfg.lh} mm)
          </button>
          {caiDat && (
            <div className="px-3 pb-3 space-y-2">
              <div className="grid grid-cols-2 sm:grid-cols-3 gap-2">
                {so('lw', 'Rộng (mm)')}
                {so('lh', 'Cao (mm)')}
                {so('lq', 'Cỡ QR (mm)')}
                {so('lp', 'Lề (mm)')}
                {so('lfs', 'Cỡ chữ (pt)', 'Tự động')}
                <Field label="Máy in">
                  <select value={cfg.ldpi} onChange={(e) => setCfg((c) => ({ ...c, ldpi: e.target.value }))} className={inputCls}>
                    <option value="203">203 dpi</option>
                    <option value="300">300 dpi</option>
                    <option value="600">600 dpi</option>
                  </select>
                </Field>
                <Field label="Bố cục">
                  <select value={cfg.llay} onChange={(e) => setCfg((c) => ({ ...c, llay: e.target.value }))} className={inputCls}>
                    <option value="auto">Tự động</option>
                    <option value="h">QR trái, chữ phải</option>
                    <option value="v">QR trên, chữ dưới</option>
                  </select>
                </Field>
              </div>
              <div className="flex flex-wrap gap-x-3 gap-y-1 text-[11px] text-slate-700">
                {LABEL_FIELDS.map((f) => (
                  <label key={f} className="inline-flex items-center gap-1 cursor-pointer">
                    <input type="checkbox" checked={cfg.fl.includes(f)} onChange={() => setCfg((c) => ({ ...c, fl: c.fl.includes(f) ? c.fl.filter((x) => x !== f) : [...c.fl, f] }))} />
                    {LABEL_FIELD_NAME[f]}
                  </label>
                ))}
                <label className="inline-flex items-center gap-1 cursor-pointer">
                  <input type="checkbox" checked={cfg.on} onChange={() => setCfg((c) => ({ ...c, on: !c.on }))} />
                  Dòng công đoạn ở đáy
                </label>
              </div>
              <button type="button" className={btnSecondary} disabled={busy} onClick={() => void luu()}>Lưu cỡ nhãn dùng chung</button>
            </div>
          )}
        </div>
      )}

      <div>
        <div className="text-xs font-bold text-slate-800 mb-1">
          Xem trước {kq?.n ? `(${fmtNum(Math.min(kq.n, XEM_TRUOC))} / ${fmtNum(kq.n)} nhãn)` : ''}
        </div>
        <div className="flex flex-wrap gap-2 overflow-x-auto p-2 rounded-lg bg-slate-100 [&_.lbl]:border [&_.lbl]:border-slate-300" dangerouslySetInnerHTML={{ __html: xemTruoc }} />
      </div>

      <div className="border border-slate-200 rounded-lg divide-y divide-slate-100">
        {items.map((x) => {
          const h = lichSu[x.id];
          return (
            <div key={x.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 px-3 py-2">
              <div className="min-w-0 flex-1 basis-48">
                <div className="text-xs font-semibold text-slate-800 break-words">
                  {x.item_no} · {x.part_code} {x.part_name && <span className="font-normal text-slate-500">· {x.part_name}</span>}
                </div>
                <div className="text-[10px] text-slate-500">
                  <span className="font-mono">{x.lsx}</span> · SL/ĐH {fmtNum(x.qty)} · còn {fmtNum(x.rem)}
                  {h && ` · đã in ${fmtNum(h.n)} lần, gần nhất ${fmtDate(h.last_at)}${h.last_by ? ` (${h.last_by})` : ''}`}
                </div>
              </div>
              <label className="flex items-center gap-1.5 text-[11px] text-slate-600">
                SL / nhãn
                <input
                  type="number" min={1} max={x.qty} value={per[x.id] ?? ''} placeholder={String(labelRem(x))}
                  onChange={(e) => setPer((o) => ({ ...o, [x.id]: e.target.value }))}
                  className={cn(inputCls, 'w-20 text-right')}
                />
              </label>
            </div>
          );
        })}
      </div>
      {/* khung đo chữ, nằm ngoài màn hình */}
      <div ref={box} aria-hidden="true" style={{ position: 'fixed', left: -10000, top: 0, visibility: 'hidden' }} />
    </DetailDrawer>
  );
}
