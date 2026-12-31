'use client';

// Duyệt kế hoạch 3 bước (0066): CV lập → TBP kế hoạch kiểm tra → TP kế hoạch duyệt.
import React, { useState } from 'react';
import { rpc } from '@/lib/supabase';
import { ApprovalStepper, Card, StatusChip, type Step } from '@/components/chung';
import { ErrorBox, btnPrimary, btnSecondary, fmtDate, inputCls } from '@/components/common/ui';
import { cn } from '@/lib/utils';

export interface Duyet {
  tt: 'CHUA_CO' | 'SO_BO' | 'DE_XUAT' | 'CHO_KT' | 'CHO_DUYET' | 'SO_BO_DUYET' | 'DA_DUYET' | 'DIEU_CHINH';
  co_goc: boolean; lan: number | null; tu_choi: string | null; ly_do_dc: string | null; duoc_gui: boolean; duoc_rut: boolean; duoc_xu_ly: boolean | null;
  gui_ten: string | null; gui_luc: string | null; ktra_ten: string | null; ktra_luc: string | null; dy_ten: string | null; dy_luc: string | null;
}

export const KH_TT: Record<Duyet['tt'], { ten: string; tone: 'xam' | 'xanh' | 'cam' | 'do' }> = {
  CHUA_CO: { ten: 'Chưa có KH', tone: 'xam' },
  SO_BO: { ten: 'Sơ bộ', tone: 'xam' },
  DE_XUAT: { ten: 'Đề xuất chờ xác nhận', tone: 'cam' },
  CHO_KT: { ten: 'Chờ kiểm tra', tone: 'cam' },
  CHO_DUYET: { ten: 'Chờ duyệt', tone: 'cam' },
  SO_BO_DUYET: { ten: 'Sơ bộ đã duyệt', tone: 'xanh' },
  DA_DUYET: { ten: 'Đã duyệt', tone: 'xanh' },
  DIEU_CHINH: { ten: 'Điều chỉnh', tone: 'cam' },
};

/** chuaLuu: đang có thay đổi chưa lưu thì không cho gửi / duyệt */
export function KhDuyet<T>({ code, duyet: d, chuaLuu, onDone }: { code: string; duyet: Duyet; chuaLuu: boolean; onDone: (kq: T) => void }) {
  const [lyDo, setLyDo] = useState<string | null>(null); // đang nhập lý do trả về
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  if (d.tt === 'CHUA_CO') return null;

  const daGui = d.tt === 'CHO_KT' || d.tt === 'CHO_DUYET' || d.tt === 'DA_DUYET' || d.tt === 'SO_BO_DUYET';
  const xong = d.tt === 'DA_DUYET' || d.tt === 'SO_BO_DUYET';
  const buoc: Step[] = [
    { label: 'CV lập và gửi', state: daGui ? 'xong' : d.tu_choi ? 'tu_choi' : 'dang', who: daGui ? d.gui_ten : null, at: daGui ? d.gui_luc : null },
    { label: 'TBP kiểm tra', state: d.tt === 'CHO_KT' ? 'dang' : d.tt === 'CHO_DUYET' || xong ? 'xong' : 'cho', who: d.ktra_ten, at: d.ktra_luc },
    { label: 'TP KH duyệt', state: d.tt === 'CHO_DUYET' ? 'dang' : xong ? 'xong' : 'cho', who: d.dy_ten, at: d.dy_luc },
  ];
  const goi = async (fn: string, args: Record<string, unknown>) => {
    setBusy(true);
    setErr(null);
    try {
      onDone(await rpc<T>(fn, { p_code: code, ...args }));
      setLyDo(null);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setBusy(false);
    }
  };
  const xuLy = (ok: boolean) => void goi('kh_duyet_xu_ly', { p_buoc: d.tt, p_ok: ok, p_ly_do: ok ? null : lyDo });
  const choXuLy = (d.tt === 'CHO_KT' || d.tt === 'CHO_DUYET') && d.duoc_xu_ly;

  return (
    <Card className="p-3 space-y-2">
      <div className="flex flex-wrap items-center gap-2">
        <b className="text-xs text-slate-900">Duyệt kế hoạch</b>
        <StatusChip tone={KH_TT[d.tt].tone}>{KH_TT[d.tt].ten}</StatusChip>
        {d.co_goc && <span className="text-[11px] text-slate-600">Đã có kế hoạch gốc{(d.lan || 0) > 1 ? ` · điều chỉnh ${d.lan! - 1} lần` : ''}</span>}
      </div>
      <ApprovalStepper steps={buoc} />
      {d.ly_do_dc && !xong && <div className="text-xs text-slate-700"><b>Lý do điều chỉnh:</b> {d.ly_do_dc}</div>}
      {d.tu_choi && <div role="alert" className="text-xs text-rose-800 bg-rose-50 border border-rose-200 rounded-lg px-3 py-2">Bị trả về — {d.tu_choi}{d.gui_luc ? ` (gửi ngày ${fmtDate(d.gui_luc)})` : ''}</div>}
      <ErrorBox message={err} />
      {d.duoc_gui && (
        <div className="flex flex-wrap items-center justify-end gap-2">
          {chuaLuu && <span className="text-[11px] text-slate-600">Lưu thay đổi trước khi gửi.</span>}
          <button type="button" className={btnPrimary} disabled={busy || chuaLuu} onClick={() => void goi('kh_duyet_gui', {})}>Gửi kiểm tra</button>
        </div>
      )}
      {d.duoc_rut && (
        <div className="flex justify-end">
          <button type="button" className={btnSecondary} disabled={busy} onClick={() => void goi('kh_duyet_rut', {})}>Rút lại</button>
        </div>
      )}
      {choXuLy &&
        (lyDo === null ? (
          <div className="flex flex-wrap justify-end gap-2">
            <button type="button" className={btnSecondary} disabled={busy} onClick={() => setLyDo('')}>Trả về</button>
            <button type="button" className={btnPrimary} disabled={busy || chuaLuu} onClick={() => xuLy(true)}>{d.tt === 'CHO_KT' ? 'Đạt, chuyển duyệt' : 'Duyệt'}</button>
          </div>
        ) : (
          <div className="flex flex-wrap items-center gap-2">
            <input autoFocus aria-label="Lý do trả về" placeholder="Lý do trả về (bắt buộc)" value={lyDo} onChange={(e) => setLyDo(e.target.value)} className={cn(inputCls, 'flex-1 min-w-[200px]')} />
            <button type="button" className={btnSecondary} onClick={() => setLyDo(null)}>Bỏ qua</button>
            <button type="button" className={btnPrimary} disabled={busy || !lyDo.trim()} onClick={() => xuLy(false)}>Trả về CV</button>
          </div>
        ))}
    </Card>
  );
}
