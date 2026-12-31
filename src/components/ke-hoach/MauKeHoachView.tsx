'use client';

// Danh mục: mẫu kế hoạch giai đoạn theo dòng sản phẩm và danh sách ngày nghỉ (0061).
import React, { useCallback, useEffect, useState } from 'react';
import { Trash2 } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { Card, EmptyState, PageHeader, Skeleton } from '@/components/chung';
import { ErrorBox, btnPrimary, btnSecondary, fmtDate, inputCls } from '@/components/common/ui';
import { DONG_SP } from './common';
import { GD_MAU } from './gd-mau';
import { cn } from '@/lib/utils';

interface Mau { line: string; ngay: Record<string, number>; gap: number; du_phong: number; updated_name: string | null }
interface Ds { gd: { id: number; ten: string }[]; mau: Mau[]; nghi: { d: string; ten: string }[]; duoc_sua: boolean }
const th = 'px-2 py-2 text-left text-[10px] font-bold text-slate-600 bg-slate-50 border-b border-slate-200 align-bottom';
const td = 'px-1.5 py-1.5 text-xs text-slate-800 border-b border-slate-100 align-middle';

export function MauKeHoachView() {
  const [ds, setDs] = useState<Ds | null>(null);
  const [sua, setSua] = useState<Record<string, Mau>>({});
  const [moi, setMoi] = useState('');
  const [nghi, setNghi] = useState({ d: '', ten: '' });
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

          <Card className="p-3 space-y-2">
            <div className="text-xs font-bold text-slate-800">Ngày nghỉ (ngoài Chủ nhật)</div>
            {sd && (
              <div className="flex flex-wrap gap-2">
                <input type="date" aria-label="Ngày nghỉ" className={cn(inputCls, 'w-44')} value={nghi.d} onChange={(e) => setNghi((o) => ({ ...o, d: e.target.value }))} />
                <input aria-label="Tên ngày nghỉ" placeholder="Tên (ví dụ Tết Dương lịch)" className={cn(inputCls, 'w-64')} value={nghi.ten} onChange={(e) => setNghi((o) => ({ ...o, ten: e.target.value }))} />
                <button
                  type="button" className={btnSecondary} disabled={!nghi.d}
                  onClick={() => void chay('ngay_nghi_luu', { p_d: nghi.d, p_ten: nghi.ten }, 'Đã thêm ngày nghỉ.').then((ok) => ok && setNghi({ d: '', ten: '' }))}
                >
                  Thêm ngày nghỉ
                </button>
              </div>
            )}
            {!ds.nghi.length ? (
              <EmptyState text="Chưa khai ngày nghỉ" hint="Hiện chỉ bỏ Chủ nhật khi lùi lịch." />
            ) : (
              <ul className="divide-y divide-slate-100">
                {ds.nghi.map((n) => (
                  <li key={n.d} className="flex items-center justify-between gap-2 py-1.5 text-xs text-slate-800">
                    <span>
                      <b className="whitespace-nowrap">{fmtDate(n.d)}</b> {n.ten}
                    </span>
                    {sd && (
                      <button type="button" className="p-1 text-slate-500 hover:text-rose-700" aria-label={`Bỏ ngày nghỉ ${fmtDate(n.d)}`} onClick={() => void chay('ngay_nghi_luu', { p_d: n.d, p_xoa: true })}>
                        <Trash2 className="w-4 h-4" />
                      </button>
                    )}
                  </li>
                ))}
              </ul>
            )}
          </Card>
        </>
      )}
    </div>
  );
}
