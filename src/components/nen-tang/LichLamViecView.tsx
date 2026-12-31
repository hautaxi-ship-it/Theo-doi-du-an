'use client';

// Nền tảng › Thiết lập › Lịch làm việc: ngày nghỉ, ngày làm bù / làm Chủ nhật, lịch riêng theo nhà máy (0063).
import React, { useState } from 'react';
import { Trash2 } from 'lucide-react';
import { Card, EmptyState, PageHeader, Skeleton, StatusChip } from '@/components/chung';
import { ErrorBox, Field, btnPrimary, fmtDate, inputCls } from '@/components/common/ui';
import { useAction, useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';

interface Dong { d: string; nm: string; loai: 'NGHI' | 'LAM'; nhom: 'LE' | 'TET' | 'KHAC'; ten: string }
interface Ds { nam: number; nm: string; duoc_sua: boolean; tet: string | null; co_tet: boolean; rows: Dong[] }
const NHA_MAY = [{ id: '*', ten: 'Dùng chung' }, { id: 'THCK', ten: 'THCK' }, { id: 'TBCD', ten: 'TBCD' }, { id: 'NMK', ten: 'NMK' }];
const THU = ['Chủ nhật', 'Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy'];
const thu = (d: string) => THU[new Date(d + 'T00:00:00Z').getUTCDay()];
const LOAI = { LE: 'Nghỉ lễ', TET: 'Nghỉ Tết', KHAC: 'Nghỉ khác', LAM: 'Làm bù / làm Chủ nhật' } as const;
type Kieu = keyof typeof LOAI;

export function LichLamViecView() {
  const nay = new Date().getFullYear();
  const [nam, setNam] = useState(nay + (new Date().getMonth() >= 10 ? 1 : 0));
  const [nm, setNm] = useState('*');
  const { data, error, reload } = useRpc<Ds>('lich_ds', { p_nam: nam, p_nm: nm });
  const [f, setF] = useState<{ d: string; den: string; kieu: Kieu; ten: string }>({ d: '', den: '', kieu: 'TET', ten: '' });
  const act = useAction();
  const ghi = (p: Record<string, unknown>) => act.run(() => rpc('lich_luu', { p }));
  const them = () =>
    ghi({ d: f.d, den: f.den || null, nm, loai: f.kieu === 'LAM' ? 'LAM' : 'NGHI', nhom: f.kieu === 'LAM' ? 'KHAC' : f.kieu, ten: f.ten }).then((ok) => {
      if (ok === false) return;
      setNam(Number(f.d.slice(0, 4)));
      setF((o) => ({ ...o, d: '', den: '', ten: '' }));
      void reload();
    });

  return (
    <div className="max-w-3xl space-y-3">
      <PageHeader title="Lịch làm việc" subtitle="Mặc định làm từ Thứ Hai đến Thứ Bảy. Lịch này dùng cho kế hoạch sơ bộ, lịch công đoạn, cân tải và cảnh báo trễ." />
      <div className="flex flex-wrap gap-2">
        <select aria-label="Năm" className={cn(inputCls, 'w-28')} value={nam} onChange={(e) => setNam(Number(e.target.value))}>
          {[nay - 1, nay, nay + 1, nay + 2].map((y) => <option key={y} value={y}>Năm {y}</option>)}
        </select>
        <div role="group" aria-label="Lịch của nhà máy" className="inline-flex flex-wrap rounded-lg border border-slate-200 bg-white p-0.5">
          {NHA_MAY.map((x) => (
            <button
              key={x.id} type="button" aria-pressed={nm === x.id} onClick={() => setNm(x.id)}
              className={cn('px-3 py-1.5 rounded-md text-xs font-bold focus-visible:outline focus-visible:outline-2 focus-visible:outline-blue-600', nm === x.id ? 'bg-blue-600 text-white' : 'text-slate-700 hover:bg-slate-100')}
            >
              {x.ten}
            </button>
          ))}
        </div>
      </div>
      {nm !== '*' && <p className="text-[11px] text-slate-600">Đang xem ngày riêng của {nm}. Nhà máy vẫn theo lịch dùng chung, trừ những ngày khai ở đây (ngày riêng được ưu tiên).</p>}
      <ErrorBox message={error || act.error} onClose={() => act.setError(null)} />
      {data && data.tet && !data.co_tet && (
        <div role="alert" className="text-xs font-bold text-amber-800 bg-amber-50 border border-amber-200 rounded-lg px-3 py-2">
          Chưa nhập ngày nghỉ Tết Nguyên đán {data.nam} (mùng 1 là {fmtDate(data.tet)}). Công ty nhập “Từ ngày – Đến ngày”, loại “Nghỉ Tết”; chưa nhập thì lịch vẫn tính các ngày này là ngày làm việc.
        </div>
      )}
      {data?.duoc_sua && (
        <Card className="p-3">
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-2">
            <Field label="Từ ngày"><input type="date" className={inputCls} value={f.d} onChange={(e) => setF((o) => ({ ...o, d: e.target.value }))} /></Field>
            <Field label="Đến ngày (nếu nhiều ngày)"><input type="date" className={inputCls} value={f.den} min={f.d} onChange={(e) => setF((o) => ({ ...o, den: e.target.value }))} /></Field>
            <Field label="Loại">
              <select className={inputCls} value={f.kieu} onChange={(e) => setF((o) => ({ ...o, kieu: e.target.value as Kieu }))}>
                {(Object.keys(LOAI) as Kieu[]).map((k) => <option key={k} value={k}>{LOAI[k]}</option>)}
              </select>
            </Field>
            <Field label="Tên"><input className={inputCls} value={f.ten} onChange={(e) => setF((o) => ({ ...o, ten: e.target.value }))} /></Field>
          </div>
          <div className="flex justify-end mt-2">
            <button type="button" className={btnPrimary} disabled={!f.d || act.busy} onClick={() => void them()}>Thêm vào lịch {nm === '*' ? 'dùng chung' : nm}</button>
          </div>
        </Card>
      )}
      {!data ? (
        !error && <Skeleton />
      ) : (
        <Card className="overflow-hidden">
          {!data.rows.length ? (
            <EmptyState text="Chưa khai ngày nào" hint={nm === '*' ? 'Lịch chỉ bỏ Chủ nhật.' : 'Nhà máy đang theo lịch dùng chung.'} />
          ) : (
            <ul className="divide-y divide-slate-100">
              {data.rows.map((x) => (
                <li key={x.d + x.nm} className="flex items-center gap-2 px-3 py-2 text-xs text-slate-800">
                  <span className="w-20 whitespace-nowrap font-bold">{fmtDate(x.d)}</span>
                  <span className="w-16 whitespace-nowrap text-slate-600">{thu(x.d)}</span>
                  <span className="flex-1 min-w-0">{x.ten}</span>
                  <StatusChip tone={x.loai === 'LAM' ? 'xanh' : x.nhom === 'KHAC' ? 'xam' : 'cam'}>{x.loai === 'LAM' ? 'Làm việc' : LOAI[x.nhom]}</StatusChip>
                  {nm !== '*' && x.nm === '*' && <StatusChip tone="xam">Dùng chung</StatusChip>}
                  {data.duoc_sua && x.nm === nm ? (
                    <button
                      type="button" className="p-1 text-slate-500 hover:text-rose-700" aria-label={`Xóa ngày ${fmtDate(x.d)}`} title="Xóa"
                      onClick={() => { if (window.confirm(`Xóa ngày ${fmtDate(x.d)} (${x.ten || LOAI[x.nhom]}) khỏi lịch?`)) void ghi({ d: x.d, nm: x.nm, xoa: true }).then(() => reload()); }}
                    >
                      <Trash2 className="w-4 h-4" />
                    </button>
                  ) : (
                    <span className="w-6" />
                  )}
                </li>
              ))}
            </ul>
          )}
        </Card>
      )}
    </div>
  );
}
