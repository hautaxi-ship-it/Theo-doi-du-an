'use client';

// Danh mục: mẫu kế hoạch giai đoạn theo dòng sản phẩm (0061).
import React, { useCallback, useEffect, useState } from 'react';
import Link from 'next/link';
import { Trash2 } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { Card, PageHeader, Skeleton } from '@/components/chung';
import { ErrorBox, btnPrimary, btnSecondary, inputCls } from '@/components/common/ui';
import { DONG_SP } from './common';
import { GD_MAU } from './gd-mau';
import { StatusChip } from '@/components/chung';
import { cn } from '@/lib/utils';

interface Mau { line: string; ngay: Record<string, number>; gap: number; du_phong: number; updated_name: string | null }
interface Ds { gd: { id: number; ten: string }[]; mau: Mau[]; duoc_sua: boolean }
const th = 'px-2 py-2 text-left text-[10px] font-bold text-slate-600 bg-slate-50 border-b border-slate-200 align-bottom';
const td = 'px-1.5 py-1.5 text-xs text-slate-800 border-b border-slate-100 align-middle';

interface Ns { plant: string; gd: number; ten: string; dv: string; nang_suat: number; toi_thieu: number; tam: boolean }
const DV: Record<string, string> = { LUOT: 'lượt/ngày', CUM: 'cụm/ngày', MET: 'm hàn/ngày', M2: 'm²/ngày', SP: 'sản phẩm/ngày', KIEN: 'kiện/ngày' };

/** Năng suất và số ngày tối thiểu dùng khi đề xuất kế hoạch từ BOM (0064) */
function NangSuat() {
  const [ds, setDs] = useState<{ duoc_sua: boolean; rows: Ns[] } | null>(null);
  const [sua, setSua] = useState<Record<string, Partial<Ns>>>({});
  const [rieng, setRieng] = useState({ dong: '', plant: 'THCK' });
  const [err, setErr] = useState<string | null>(null);
  const chay = useCallback(async (fn: string, args: Record<string, unknown>) => {
    setErr(null);
    try {
      setDs(await rpc(fn, args));
      return true;
    } catch (e) {
      setErr((e as Error).message);
      return false;
    }
  }, []);
  useEffect(() => void chay('kh_ns_ds', {}), [chay]);
  if (!ds) return <ErrorBox message={err} />;
  const khoa = (x: Ns) => `${x.plant}|${x.gd}|${x.dv}`;
  const luu = async (x: Ns) => {
    if (await chay('kh_ns_luu', { p: x })) setSua((o) => Object.fromEntries(Object.entries(o).filter(([k]) => k !== khoa(x))));
  };
  const chung = ds.rows.filter((x) => x.plant === '*');
  return (
    <Card className="overflow-hidden">
      <div className="px-3 pt-3 text-xs font-bold text-slate-800">Năng suất đề xuất từ BOM</div>
      <div className="px-3 pb-2 text-[11px] text-slate-600">Số ngày = lớn hơn giữa tối thiểu và khối lượng ÷ năng suất. Mua ngoài và Giao hàng chỉ tính số ngày tối thiểu.</div>
      <ErrorBox message={err} />
      <div className="overflow-x-auto">
        <table className="w-full">
          <thead>
            <tr>
              <th className={th}>Giai đoạn</th>
              <th className={th}>Nhà máy</th>
              <th className={th}>Năng suất</th>
              <th className={th}>Đơn vị</th>
              <th className={th}>Tối thiểu (ngày)</th>
              {ds.duoc_sua && <th className={th} />}
            </tr>
          </thead>
          <tbody>
            {ds.rows.map((goc) => {
              const x = { ...goc, ...sua[khoa(goc)] };
              const coNs = goc.gd !== 10 && goc.gd !== 13;
              const o = (k: 'nang_suat' | 'toi_thieu') => (
                <input
                  type="number" min={1} disabled={!ds.duoc_sua} value={x[k]} aria-label={`${goc.ten} ${goc.plant} ${k === 'nang_suat' ? 'năng suất' : 'tối thiểu'}`}
                  onChange={(e) => setSua((s) => ({ ...s, [khoa(goc)]: { ...s[khoa(goc)], [k]: Number(e.target.value) } }))} className={cn(inputCls, 'w-24 text-right')}
                />
              );
              return (
                <tr key={khoa(goc)}>
                  <td className={cn(td, 'whitespace-nowrap font-semibold')}>{goc.ten}{goc.tam && <span className="ml-1.5"><StatusChip tone="cam">Số tạm – chưa xác nhận</StatusChip></span>}</td>
                  <td className={cn(td, 'whitespace-nowrap')}>{goc.plant === '*' ? 'Dùng chung' : goc.plant}</td>
                  <td className={td}>{coNs ? o('nang_suat') : '—'}</td>
                  <td className={cn(td, 'whitespace-nowrap')}>{coNs ? DV[goc.dv] : '—'}</td>
                  <td className={td}>{o('toi_thieu')}</td>
                  {ds.duoc_sua && (
                    <td className={td}><button type="button" className={btnPrimary} disabled={!sua[khoa(goc)] && !goc.tam} onClick={() => void luu(x)}>{goc.tam && !sua[khoa(goc)] ? 'Xác nhận' : 'Lưu'}</button></td>
                  )}
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
      {ds.duoc_sua && (
        <div className="flex flex-wrap items-center gap-2 px-3 py-2 border-t border-slate-100">
          <select aria-label="Giai đoạn cần năng suất riêng" className={cn(inputCls, 'w-56')} value={rieng.dong} onChange={(e) => setRieng((o) => ({ ...o, dong: e.target.value }))}>
            <option value="">Thêm năng suất riêng cho…</option>
            {chung.filter((x) => x.gd !== 10 && x.gd !== 13).map((x) => <option key={khoa(x)} value={khoa(x)}>{x.ten} ({DV[x.dv]})</option>)}
          </select>
          <select aria-label="Nhà máy" className={cn(inputCls, 'w-28')} value={rieng.plant} onChange={(e) => setRieng((o) => ({ ...o, plant: e.target.value }))}>
            {['THCK', 'TBCD', 'NMK'].map((p) => <option key={p}>{p}</option>)}
          </select>
          <button
            type="button" className={btnSecondary} disabled={!rieng.dong}
            onClick={() => { const g = chung.find((x) => khoa(x) === rieng.dong); if (g) void chay('kh_ns_luu', { p: { ...g, plant: rieng.plant } }).then((ok) => ok && setRieng((o) => ({ ...o, dong: '' }))); }}
          >
            Thêm (chép từ dùng chung)
          </button>
        </div>
      )}
    </Card>
  );
}

export function MauKeHoachView() {
  const [ds, setDs] = useState<Ds | null>(null);
  const [sua, setSua] = useState<Record<string, Mau>>({});
  const [moi, setMoi] = useState('');
  const [err, setErr] = useState<string | null>(null);
  const [msg, setMsg] = useState<string | null>(null);

  const chay = useCallback(async (fn: string, args: Record<string, unknown>, xong?: string) => {
    setErr(null);
    setMsg(null);
    try {
      setDs(await rpc<Ds>(fn, args));
      if (xong) setMsg(xong);
      return true;
    } catch (e) {
      setErr((e as Error).message);
      return false;
    }
  }, []);
  useEffect(() => void chay('kh_mau_ds', {}), [chay]);

  const sd = !!ds?.duoc_sua;
  const dong = [...(ds?.mau || []), ...Object.values(sua).filter((s) => !ds?.mau.some((m) => m.line === s.line))];
  const hang = (m: Mau) => sua[m.line] || m;
  const doi = (m: Mau, f: (x: Mau) => Mau) => setSua((o) => ({ ...o, [m.line]: f(o[m.line] || m) }));
  const bo = (line: string) => setSua((o) => Object.fromEntries(Object.entries(o).filter(([k]) => k !== line)));
  const luu = async (m: Mau) => {
    const x = hang(m);
    if (await chay('kh_mau_luu', { p: { line: x.line, ngay: x.ngay, gap: x.gap, du_phong: x.du_phong } }, `Đã lưu mẫu ${x.line === '*' ? 'mặc định' : x.line}.`)) bo(m.line);
  };

  return (
    <div className="space-y-4">
      <PageHeader title="Mẫu kế hoạch giai đoạn" subtitle="Số ngày làm việc của từng giai đoạn theo dòng sản phẩm, dùng khi lập kế hoạch sơ bộ. Dòng chưa có mẫu riêng thì theo mẫu mặc định." />
      <ErrorBox message={err} />
      {msg && <div role="status" className="text-xs text-emerald-800 bg-emerald-50 border border-emerald-200 rounded-lg px-3 py-2">{msg}</div>}
      {!ds ? (
        !err && <Skeleton />
      ) : (
        <>
          <Card className="overflow-hidden">
            <div className="overflow-x-auto">
              <table className="w-full">
                <thead>
                  <tr>
                    <th className={th}>Dòng sản phẩm</th>
                    {ds.gd.map((g) => (
                      <th key={g.id} className={th}>
                        <div className="w-14 leading-tight">
                          <span aria-hidden="true" className="block h-1 w-6 rounded mb-1" style={{ background: GD_MAU[g.id] }} />
                          {g.ten}
                        </div>
                      </th>
                    ))}
                    <th className={th}>Gối đầu %</th>
                    <th className={th}>Dự phòng</th>
                    {sd && <th className={th} />}
                  </tr>
                </thead>
                <tbody>
                  {dong.map((goc) => {
                    const m = hang(goc);
                    return (
                      <tr key={goc.line}>
                        <td className={cn(td, 'font-bold whitespace-nowrap')}>{goc.line === '*' ? 'Mặc định' : goc.line}</td>
                        {ds.gd.map((g) => (
                          <td key={g.id} className={td}>
                            <input
                              type="number" min={0} max={365} aria-label={`${goc.line} ${g.ten}`} disabled={!sd} value={m.ngay[g.id] ?? 0}
                              onChange={(e) => doi(goc, (x) => ({ ...x, ngay: { ...x.ngay, [g.id]: Number(e.target.value) } }))}
                              className={cn(inputCls, 'w-14 text-right px-1.5')}
                            />
                          </td>
                        ))}
                        {(['gap', 'du_phong'] as const).map((k) => (
                          <td key={k} className={td}>
                            <input
                              type="number" min={0} aria-label={`${goc.line} ${k === 'gap' ? 'gối đầu' : 'dự phòng'}`} disabled={!sd} value={m[k]}
                              onChange={(e) => doi(goc, (x) => ({ ...x, [k]: Number(e.target.value) }))}
                              className={cn(inputCls, 'w-14 text-right px-1.5')}
                            />
                          </td>
                        ))}
                        {sd && (
                          <td className={cn(td, 'whitespace-nowrap')}>
                            <button type="button" className={btnPrimary} disabled={!sua[goc.line]} onClick={() => void luu(goc)}>Lưu</button>
                            {goc.line !== '*' && (
                              <button
                                type="button" className="ml-1 p-1.5 text-slate-500 hover:text-rose-700 align-middle" aria-label={`Xóa mẫu ${goc.line}`} title="Xóa mẫu riêng"
                                onClick={() => {
                                  if (!ds.mau.some((x) => x.line === goc.line)) return bo(goc.line);
                                  if (window.confirm(`Xóa mẫu riêng của dòng ${goc.line}?`)) void chay('kh_mau_luu', { p: { line: goc.line, xoa: true } }, 'Đã xóa mẫu.').then(() => bo(goc.line));
                                }}
                              >
                                <Trash2 className="w-4 h-4" />
                              </button>
                            )}
                          </td>
                        )}
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
            {sd && (
              <div className="flex flex-wrap items-center gap-2 px-3 py-2 border-t border-slate-100">
                <select aria-label="Dòng sản phẩm cần mẫu riêng" className={cn(inputCls, 'w-48')} value={moi} onChange={(e) => setMoi(e.target.value)}>
                  <option value="">Thêm mẫu riêng cho dòng…</option>
                  {DONG_SP.filter((l) => !dong.some((m) => m.line === l)).map((l) => (
                    <option key={l}>{l}</option>
                  ))}
                </select>
                <button
                  type="button" className={btnSecondary} disabled={!moi}
                  onClick={() => {
                    const goc = ds.mau.find((m) => m.line === '*')!;
                    setSua((o) => ({ ...o, [moi]: { ...goc, ngay: { ...goc.ngay }, line: moi } }));
                    setMoi('');
                  }}
                >
                  Thêm (chép từ mặc định)
                </button>
              </div>
            )}
          </Card>

          <NangSuat />
          <p className="text-xs text-slate-600">
            Ngày nghỉ và ngày làm bù khai ở <Link href="/thiet-lap/lich-lam-viec" className="font-bold text-blue-700 underline">Lịch làm việc</Link>.
          </p>
        </>
      )}
    </div>
  );
}
