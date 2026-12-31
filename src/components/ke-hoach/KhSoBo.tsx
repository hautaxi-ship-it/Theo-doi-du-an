'use client';

// Tab “Kế hoạch” của LSX: kế hoạch sơ bộ theo giai đoạn (0061). Máy chủ lùi lịch; màn hình chỉ nhập số ngày.
import React, { useCallback, useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { rpc } from '@/lib/supabase';
import { Card, EmptyState, Skeleton, StatusChip } from '@/components/chung';
import { ErrorBox, Field, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { KH_TT, KhDuyet, type Duyet } from './KhDuyet';
import { GD_MAU } from './gd-mau';
import { cn } from '@/lib/utils';

interface Gd { gd: number; ten: string; chuan_bi: boolean; ngay: number; bd: string | null; kt: string | null; khong_can: boolean; ly_do: string; tai: number | null; nguon: 'KH' | 'THUC_TE' | 'DA_QUA'; dang_lam: boolean; pct: number | null; theo: 'TOC_DO' | 'MAU' | null; an: boolean; tay: boolean; dai: boolean }
interface KhSoBo {
  code: string; kind: 'L' | 'M' | 'F'; gom: boolean; qty: number | null; uu_tien: boolean; trang_thai: 'CHUA_CO' | 'SO_BO'; da_luu: boolean;
  luu_luc: string | null; luu_boi: string | null; ghi_chu: string;
  han_giao: string | null; han_tu: string; han_tinh: string | null; han_tinh_tu: string | null;
  gap: number; du_phong: number; tu: string; gd: Gd[]; bd: string | null; kt: string | null; thieu: number; today: string; duoc_sua: boolean; tt: string; pct: number; cach: Cach; du: number | null; du_som: number | null; thieu_tet: number[]; che_do: CheDo; co_bom: boolean; bom: { ver: number } | null; bom_ver_kh: number | null; duyet: Duyet; goc: { gd: number; bd: string | null; kt: string | null }[] | null;
  tuong_tu: { code: string; order_name: string }[];
}
type Cach = 'SOM' | 'MUON';
type CheDo = 'SO_BO' | 'DE_XUAT';
interface Nhap { che_do: CheDo; cach: Cach; han_giao: string; gap: string; du_phong: string; tu: string; ghi_chu: string; gd: { gd: number; ngay: string; khong_can: boolean; ly_do: string; bd_tay: string; kt_tay: string; tay: boolean }[] }
const CACH: { id: Cach; ten: string }[] = [{ id: 'SOM', ten: 'Sớm nhất (từ hôm nay)' }, { id: 'MUON', ten: 'Muộn nhất (lùi từ hạn giao)' }];

const tuKetQua = (r: KhSoBo): Nhap => ({
  che_do: r.che_do, cach: r.cach, han_giao: r.han_giao || '', gap: String(r.gap), du_phong: String(r.du_phong), tu: r.tu, ghi_chu: r.ghi_chu,
  gd: r.gd.map((g) => ({ gd: g.gd, ngay: String(g.ngay), khong_can: g.khong_can, ly_do: g.ly_do, tay: g.tay, bd_tay: ((g.nguon === 'DA_QUA' || g.tay) && g.bd) || '', kt_tay: ((g.nguon === 'DA_QUA' || g.tay) && g.kt) || '' })),
});
const thamSo = (n: Nhap) => ({
  che_do: n.che_do, cach: n.cach, han_giao: n.han_giao || null, gap: Number(n.gap) || 0, du_phong: Number(n.du_phong) || 0, tu: n.tu, ghi_chu: n.ghi_chu,
  gd: n.gd.map((g) => ({ gd: g.gd, ngay: Math.max(0, Math.round(Number(g.ngay) || 0)), khong_can: g.khong_can, ly_do: g.ly_do, tay: g.tay, bd_tay: g.bd_tay || null, kt_tay: g.kt_tay || null })),
});
const soNgay = (a: string, b: string) => Math.round((Date.parse(b) - Date.parse(a)) / 86400000);
const th = 'px-2 py-2 text-left text-[10px] font-bold text-slate-600 uppercase tracking-wide bg-slate-50 border-b border-slate-200 whitespace-nowrap';
const td = 'px-2 py-1.5 text-xs text-slate-800 border-b border-slate-100 align-middle';

export function KhSoBoTab({ code }: { code: string }) {
  const [kq, setKq] = useState<KhSoBo | null>(null);
  const [nhap, setNhap] = useState<Nhap | null>(null);
  const [doi, setDoi] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [msg, setMsg] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const lan = useRef(0);
  const [hetGd, setHetGd] = useState(false);
  const [lyDoDc, setLyDoDc] = useState('');

  const goi = useCallback(async (p: Record<string, unknown> | null, napLai: boolean) => {
    const id = ++lan.current;
    setErr(null);
    try {
      const r = await rpc<KhSoBo>('kh_so_bo', { p_code: code, p });
      if (id !== lan.current) return;
      setKq(r);
      if (napLai) setNhap(tuKetQua(r));
    } catch (e) {
      if (id === lan.current) setErr((e as Error).message);
    }
  }, [code]);

  useEffect(() => {
    setDoi(false);
    void goi(null, true);
  }, [goi]);

  // sửa số ngày / hạn giao → máy chủ tính thử (chưa lưu)
  const hen = useRef<ReturnType<typeof setTimeout>>();
  const sua = (f: (n: Nhap) => Nhap) => {
    if (!nhap) return;
    const moi = f(nhap);
    setNhap(moi);
    setDoi(true);
    setMsg(null);
    clearTimeout(hen.current);
    hen.current = setTimeout(() => void goi(thamSo(moi), false), 400);
  };
  useEffect(() => () => clearTimeout(hen.current), []);
  const suaGd = (gd: number, v: Partial<Nhap['gd'][number]>) => sua((n) => ({ ...n, gd: n.gd.map((g) => (g.gd === gd ? { ...g, ...v } : g)) }));

  const doiCach = (cach: Cach) => {
    if (!nhap || cach === nhap.cach) return;
    sua((n) => ({ ...n, cach }));
  };

  const chep = async (che: string) => {
    if (!nhap || !che) return;
    clearTimeout(hen.current);
    setDoi(true);
    setMsg(null);
    await goi({ che_do: nhap.che_do, cach: nhap.cach, han_giao: nhap.han_giao || null, gap: Number(nhap.gap) || 0, du_phong: Number(nhap.du_phong) || 0, chep: che }, true);
  };

  const luu = async () => {
    if (!nhap) return;
    clearTimeout(hen.current);
    lan.current++;
    setBusy(true);
    setErr(null);
    setMsg(null);
    try {
      const r = await rpc<KhSoBo>('kh_so_bo_luu', { p_code: code, p: { ...thamSo(nhap), ly_do_dc: lyDoDc } });
      setLyDoDc('');
      setKq(r);
      setNhap(tuKetQua(r));
      setDoi(false);
      setMsg(r.che_do === 'DE_XUAT' ? 'Đã lưu kế hoạch.' : 'Đã lưu kế hoạch sơ bộ.');
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  if (!kq || !nhap) return err ? <ErrorBox message={err} /> : <Skeleton />;
  const sd = kq.duoc_sua;
  const dx = nhap.che_do === 'DE_XUAT'; // số ngày do BOM tính
  const veSoBo = async () => {
    clearTimeout(hen.current);
    setDoi(true);
    setMsg(null);
    await goi({ che_do: 'SO_BO', cach: nhap.cach, han_giao: nhap.han_giao || null, chep: 'MAU' }, true);
  };
  const dau = [...kq.gd.map((g) => g.bd), kq.today].filter(Boolean).sort()[0] as string;
  const cuoi = [...kq.gd.map((g) => g.kt), kq.kt, kq.han_giao, kq.today].filter(Boolean).sort().pop() as string;
  const tong = Math.max(1, soNgay(dau, cuoi) + 1);
  const vt = (d: string) => (soNgay(dau, d) / tong) * 100;

  const daXong = kq.tt === 'HOAN_THANH' || kq.tt === 'HUY';
  const o = (nhan: string, gia: React.ReactNode, phu: React.ReactNode, mau = 'text-slate-900') => (
    <Card className="p-3">
      <div className="text-[10px] font-bold uppercase text-slate-500">{nhan}</div>
      <div className={cn('text-lg font-black', mau)}>{gia}</div>
      <div className="text-[11px] text-slate-600">{phu}</div>
    </Card>
  );

  return (
    <div className="space-y-3">
      <div role="group" aria-label="Cách xếp lịch" className="inline-flex flex-wrap rounded-lg border border-slate-200 bg-white p-0.5">
        {CACH.map((c) => (
          <button
            key={c.id} type="button" aria-pressed={nhap.cach === c.id} onClick={() => doiCach(c.id)}
            className={cn('px-3 py-1.5 rounded-md text-xs font-bold focus-visible:outline focus-visible:outline-2 focus-visible:outline-blue-600', nhap.cach === c.id ? 'bg-blue-600 text-white' : 'text-slate-700 hover:bg-slate-100')}
          >
            {c.ten}
          </button>
        ))}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <StatusChip tone={KH_TT[kq.duyet.tt].tone}>{KH_TT[kq.duyet.tt].ten}</StatusChip>
        {kq.uu_tien && <StatusChip tone="do">Ưu tiên cao · lệnh làm lại</StatusChip>}
        {doi && <StatusChip tone="xanh">Đang xem thử, chưa lưu</StatusChip>}
        <span className="text-[11px] text-slate-600">
          {nhap.tu}
          {kq.da_luu && kq.luu_luc ? ` · lưu ${fmtDate(kq.luu_luc)}${kq.luu_boi ? ` (${kq.luu_boi})` : ''}` : ''}
          {kq.gom ? ` · khối lượng theo tổng SL lệnh ${fmtNum(kq.qty)}` : ''}
        </span>
      </div>
      <KhDuyet<KhSoBo> code={code} duyet={kq.duyet} chuaLuu={doi} onDone={(r) => { setKq(r); setNhap(tuKetQua(r)); setDoi(false); setMsg(null); }} />
      {kq.co_bom && (
        <div className="flex flex-wrap items-center gap-2 text-xs text-slate-700">
          <Link href={`/ke-hoach/lsx/${encodeURIComponent(code)}/de-xuat`} className={btnSecondary}>Đề xuất kế hoạch từ BOM</Link>
          {dx && <span>Số ngày sản xuất đang tính theo khối lượng BOM.</span>}
          {dx && sd && !kq.duyet.co_goc && <button type="button" className={btnSecondary} onClick={() => void veSoBo()}>Chuyển về kế hoạch sơ bộ</button>}
          {kq.bom && kq.bom_ver_kh != null && kq.bom.ver > kq.bom_ver_kh && <StatusChip tone="do">BOM v{kq.bom.ver} mới, cần đề xuất lại</StatusChip>}
        </div>
      )}
      <div className="grid grid-cols-1 sm:grid-cols-3 gap-2">
        {o('Hạn giao', kq.han_giao ? fmtDate(kq.han_giao) : 'Chưa có', kq.han_giao ? kq.han_tu : 'Nhập hạn giao để tính dự phòng')}
        {o(kq.pct > 0 ? 'Phần còn lại xong dự kiến' : 'Xong dự kiến', kq.kt && !daXong ? fmtDate(kq.kt) : '—',
          daXong ? '' : kq.bd ? `Bắt đầu ${fmtDate(kq.bd)}${kq.pct > 0 ? ` · đã quét ${fmtNum(kq.pct, 1)}%` : ''}` : '')}
        {daXong
          ? o('Dự phòng', kq.tt === 'HUY' ? 'LSX đã hủy' : 'Đã hoàn thành', 'Không lập thêm kế hoạch')
          : kq.du == null
            ? o('Dự phòng', '—', 'Chưa đủ dữ liệu để tính')
            : kq.du < 0
              ? o('Dự phòng', `Thiếu ${fmtNum(-kq.du)} ngày`, 'Ngày làm việc vượt hạn giao. Hạn giao không tự dời.', 'text-rose-700')
              : o('Dự phòng', `Dư ${fmtNum(kq.du)} ngày so với hạn giao`, nhap.cach === 'SOM' ? 'Tính theo ngày làm việc' : kq.du_som != null ? `Xếp sớm nhất thì dư ${fmtNum(kq.du_som)} ngày` : '', kq.du === 0 ? 'text-amber-700' : 'text-emerald-700')}
      </div>
      {nhap.cach === 'MUON' && !daXong && kq.du != null && kq.du >= 0 && (
        <div className="text-[11px] font-bold text-amber-800 bg-amber-50 border border-amber-200 rounded-lg px-3 py-2">
          Không còn dự phòng: bắt đầu muộn như lịch này thì chậm một bước là trễ{kq.du > 0 ? ` (chỉ còn ${fmtNum(kq.du)} ngày trữ trước hạn)` : ''}.
        </div>
      )}
      {kq.da_luu && kq.han_tinh && kq.han_tinh !== kq.han_giao && (
        <div className="text-[11px] text-amber-800 bg-amber-50 border border-amber-200 rounded-lg px-3 py-2">
          Hạn theo dữ liệu hiện tại là {fmtDate(kq.han_tinh)} ({kq.han_tinh_tu}), khác hạn trong kế hoạch.
        </div>
      )}
      {kq.thieu_tet.length > 0 && (
        <div role="alert" className="text-xs font-bold text-amber-800 bg-amber-50 border border-amber-200 rounded-lg px-3 py-2">
          Khoảng lịch đi qua tháng có Tết Nguyên đán {kq.thieu_tet.join(', ')} nhưng chưa nhập ngày nghỉ Tết, nên các ngày này đang được tính là ngày làm việc.{' '}
          <Link href="/thiet-lap/lich-lam-viec" className="underline">Nhập ở Lịch làm việc</Link>
        </div>
      )}
      {kq.gd.some((g) => g.dai) && (
        <div role="alert" className="text-xs font-bold text-rose-800 bg-rose-50 border border-rose-200 rounded-lg px-3 py-2">
          Kiểm tra năng suất / đơn vị: {kq.gd.filter((g) => g.dai).map((g) => g.ten).join(', ')} kéo hơn 60 ngày làm việc.
        </div>
      )}
      <ErrorBox message={err} />
      {msg && <div role="status" className="text-xs text-emerald-800 bg-emerald-50 border border-emerald-200 rounded-lg px-3 py-2">{msg}</div>}

      {sd && (
        <Card className="p-3 space-y-2">
          <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
            <Field label="Hạn giao dùng để xếp lịch">
              <input type="date" className={inputCls} value={nhap.han_giao} onChange={(e) => sua((n) => ({ ...n, han_giao: e.target.value }))} />
            </Field>
            <Field label="Gối đầu (%)">
              <input type="number" min={0} max={90} className={inputCls} value={nhap.gap} onChange={(e) => sua((n) => ({ ...n, gap: e.target.value }))} />
            </Field>
            <Field label="Dự phòng trước hạn (ngày)">
              <input type="number" min={0} max={30} className={inputCls} value={nhap.du_phong} onChange={(e) => sua((n) => ({ ...n, du_phong: e.target.value }))} />
            </Field>
            <Field label="Chép thời gian từ LSX tương tự">
              <select className={inputCls} value="" onChange={(e) => void chep(e.target.value)} disabled={dx || !kq.tuong_tu.length}>
                <option value="">{kq.tuong_tu.length ? 'Chọn LSX đã hoàn thành…' : 'Chưa có LSX hoàn thành cùng dòng'}</option>
                {kq.tuong_tu.map((t) => (
                  <option key={t.code} value={t.code}>{t.code} · {t.order_name}</option>
                ))}
              </select>
            </Field>
          </div>
          <Field label="Ghi chú">
            <input className={inputCls} value={nhap.ghi_chu} onChange={(e) => sua((n) => ({ ...n, ghi_chu: e.target.value }))} />
          </Field>
          <div className="flex flex-wrap gap-2 justify-end">
            {sd && kq.duyet.co_goc && (
              <input aria-label="Lý do điều chỉnh" placeholder="Lý do điều chỉnh kế hoạch gốc (bắt buộc)" value={lyDoDc} onChange={(e) => setLyDoDc(e.target.value)} className={cn(inputCls, 'flex-1 min-w-[220px]')} />
            )}
            {!kq.duyet.co_goc && <button type="button" className={btnSecondary} onClick={() => void (dx ? veSoBo() : chep('MAU'))}>{dx ? 'Lấy số ngày theo mẫu (về sơ bộ)' : 'Lấy lại theo mẫu dòng sản phẩm'}</button>}
            <button type="button" className={btnPrimary} disabled={busy || (!doi && kq.da_luu) || !kq.gd.some((g) => g.ngay > 0)} onClick={() => void luu()}>{dx ? 'Lưu kế hoạch' : 'Lưu kế hoạch sơ bộ'}</button>
          </div>
        </Card>
      )}

      <Card className="overflow-hidden">
        {!kq.gd.length ? (
          <EmptyState text="Chưa xếp lịch được" hint="LSX chưa có hạn giao: nhập hạn giao ở trên, hoặc chọn cách Sớm nhất." />
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full">
              <thead>
                <tr>
                  <th className={cn(th, 'sticky left-0 z-10')}>Giai đoạn</th>
                  {kq.goc && <th className={th} title="Bản được duyệt đầu tiên">KH gốc</th>}
                  <th className={th}>Số ngày</th>
                  <th className={th}>Không cần</th>
                  <th className={th}>Bắt đầu</th>
                  <th className={th}>Kết thúc</th>
                  <th className={th} title="Số LSX khác của cùng nhà máy chạy giai đoạn này trong cùng khoảng ngày">Cùng tải</th>
                  <th className={cn(th, 'w-2/5 min-w-[220px]')}>
                    <div className="flex justify-between font-normal normal-case">
                      <span>{fmtDate(dau)}</span>
                      <span>{fmtDate(cuoi)}</span>
                    </div>
                  </th>
                </tr>
              </thead>
              <tbody>
                {kq.gd.filter((g) => hetGd || !g.an).map((g, vi, hien) => {
                  const n = nhap.gd.find((x) => x.gd === g.gd);
                  if (!n) return null;
                  const thucTe = g.nguon === 'THUC_TE';
                  const daQua = g.nguon === 'DA_QUA';
                  return (
                    <React.Fragment key={g.gd}>
                      {(vi === 0 || g.chuan_bi !== hien[vi - 1].chuan_bi) && (
                        <tr>
                          <td colSpan={kq.goc ? 8 : 7} className="px-2 py-1 text-[10px] font-bold uppercase text-slate-600 bg-slate-100">
                            <span className="sticky left-2">{g.chuan_bi ? 'Chuẩn bị (nối tiếp, xong mới làm bước sau)' : 'Sản xuất'}</span>
                          </td>
                        </tr>
                      )}
                      <tr className={cn(!g.bd && !daQua && 'bg-slate-50/60')}>
                        <td className={cn(td, 'whitespace-nowrap font-semibold sticky left-0 z-10 bg-white')}>
                          <span aria-hidden="true" className="inline-block w-2.5 h-2.5 rounded-sm mr-1.5 align-middle" style={{ background: GD_MAU[g.gd] }} />
                          {g.gd}. {g.ten}
                          {thucTe && <span className="ml-1.5"><StatusChip tone="xanh">{g.dang_lam ? `Thực tế · ${fmtNum(g.pct, 0)}%` : 'Thực tế'}</StatusChip></span>}
                          {daQua && <span className="ml-1.5"><StatusChip tone="xam">Đã qua</StatusChip></span>}
                        </td>
                        {kq.goc && (
                          <td className={cn(td, 'whitespace-nowrap text-slate-600')}>
                            {(() => { const o = kq.goc!.find((x) => x.gd === g.gd); return o?.bd && o.kt ? `${fmtDate(o.bd).slice(0, 5)} – ${fmtDate(o.kt).slice(0, 5)}` : '—'; })()}
                          </td>
                        )}
                        <td className={td}>
                          <input
                            type="number" min={0} max={365} aria-label={`Số ngày ${g.ten}`} disabled={!sd || dx || n.khong_can || daQua || (thucTe && !g.dang_lam)}
                            value={n.khong_can ? '' : n.ngay} onChange={(e) => suaGd(g.gd, { ngay: e.target.value })}
                            className={cn(inputCls, 'w-16 text-right')}
                          />
                        </td>
                        <td className={td}>
                          <div className="flex items-center gap-1.5">
                            <input
                              type="checkbox" aria-label={`Không cần ${g.ten}`} disabled={!sd || thucTe} checked={n.khong_can}
                              onChange={(e) => suaGd(g.gd, { khong_can: e.target.checked, ngay: e.target.checked ? '0' : '1' })}
                            />
                            {n.khong_can && (
                              <input
                                aria-label={`Lý do không cần ${g.ten}`} placeholder="Lý do (bắt buộc)" disabled={!sd} value={n.ly_do}
                                onChange={(e) => suaGd(g.gd, { ly_do: e.target.value })} className={cn(inputCls, 'w-40', !n.ly_do.trim() && 'border-rose-400')}
                              />
                            )}
                          </div>
                        </td>
                        {(['bd', 'kt'] as const).map((k) => (
                          <td key={k} className={cn(td, 'whitespace-nowrap')}>
                            {daQua && sd ? (
                              <input
                                type="date" max={kq.today} aria-label={`${k === 'bd' ? 'Ngày bắt đầu' : 'Ngày kết thúc'} ${g.ten}`} value={n[`${k}_tay`]}
                                onChange={(e) => suaGd(g.gd, { [`${k}_tay`]: e.target.value })} className={cn(inputCls, 'w-36')}
                              />
                            ) : g[k] ? (
                              <>
                                {fmtDate(g[k])}
                                {k === 'kt' && g.dang_lam && (
                                  <span className="text-[10px] text-slate-500" title={g.theo === 'TOC_DO' ? 'Theo tốc độ thực tế từ lần quét đầu' : 'Chưa đủ dữ liệu: theo số ngày mẫu × phần còn lại'}>
                                    {' '}dự kiến ({g.theo === 'TOC_DO' ? 'theo tốc độ' : 'theo mẫu'})
                                  </span>
                                )}
                              </>
                            ) : '—'}
                          </td>
                        ))}
                        <td className={cn(td, 'whitespace-nowrap')}>{g.tai ? `${fmtNum(g.tai)} LSX` : '—'}</td>
                        <td className={td}>
                          <div className="relative h-4">
                            {g.bd && g.kt && (
                              <div
                                title={`${g.ten}: ${fmtDate(g.bd)} – ${fmtDate(g.kt)} (${g.nguon === 'KH' ? 'kế hoạch sơ bộ' : thucTe ? (g.dang_lam ? 'đang làm, ngày xong dự kiến' : 'thực tế') : 'đã qua, nhập tay'})`}
                                className={cn('absolute top-0.5 h-3 rounded-sm border-2', g.nguon === 'KH' && 'border-dashed', daQua && 'opacity-50')}
                                style={{ left: `${vt(g.bd)}%`, width: `${Math.max(1.5, ((soNgay(g.bd, g.kt) + 1) / tong) * 100)}%`, borderColor: GD_MAU[g.gd], background: g.nguon === 'KH' || g.dang_lam ? `${GD_MAU[g.gd]}40` : GD_MAU[g.gd] }}
                              />
                            )}
                            <div className="absolute inset-y-0 border-l border-slate-500" style={{ left: `${vt(kq.today)}%` }} title="Hôm nay" />
                            {kq.han_giao && <div className="absolute inset-y-0 border-l-2 border-rose-600" style={{ left: `${Math.min(99.5, vt(kq.han_giao) + 100 / tong)}%` }} title="Hạn giao" />}
                          </div>
                        </td>
                      </tr>
                    </React.Fragment>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
        {kq.gd.some((g) => g.an) && (
          <div className="px-3 py-2 border-t border-slate-100">
            <button type="button" className={btnSecondary} aria-pressed={hetGd} onClick={() => setHetGd((v) => !v)}>
              {hetGd ? 'Ẩn giai đoạn không áp dụng' : `Hiện tất cả giai đoạn (đang ẩn ${kq.gd.filter((g) => g.an).length})`}
            </button>
          </div>
        )}
        <div className="px-3 py-2 text-[11px] text-slate-600 border-t border-slate-100">
          Thanh nét đứt = kế hoạch sơ bộ · thanh nét liền = thực tế / đã qua · vạch xám = hôm nay · vạch đỏ = hạn giao. Theo lịch làm việc của nhà máy (bỏ Chủ nhật, ngày nghỉ). Định hình và Cắt gọt chạy song song; mua ngoài phải về trước Lắp ráp.
        </div>
      </Card>
    </div>
  );
}
