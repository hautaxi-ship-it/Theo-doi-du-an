'use client';

import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { Download, RefreshCw } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { useAuth } from '@/context/AuthContext';
import { btnPrimary, btnSecondary, Card, Empty, ErrorBox, fmtNum, inputCls, Loading, PageHeader, Tabs } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import { plantTqLabel, type BcRow, type BcTienDo } from '@/types';
import { Pct, PlantFilter, StageSelect, useTdqStages } from './common';

// Báo cáo tiến độ theo LSX / nhà máy / công đoạn (bc_tien_do 0030), xuất Excel. Tính theo lũy kế hiệu lực (như hệ thống cũ):
// bước trước chưa báo được tự bù theo công đoạn sau; cột "Tự bù" cho Kế hoạch biết bước nào có thể đã quên quét.
// Đơn vị đếm là LƯỢT = một chi tiết ở một công đoạn (một chi tiết đi qua 5 công đoạn tính 5 lượt), kể cả "Lượt trễ hạn".
// Nhà máy: chỉ các nhà máy theo dõi; bước của đơn vị bên ngoài tính vào nhà máy gửi đi (lọc riêng bằng mục "Bên ngoài").

type GroupBy = 'lsx' | 'plant' | 'stage';

interface Agg {
  key: string;
  sub?: string;
  req: number;
  done: number;
  n_items: number;
  n_done: number;
  n_doing: number;
  n_todo: number;
  n_late: number;
  auto: number;
  n_auto: number;
}

function gom(rows: BcRow[], by: GroupBy): Agg[] {
  const m = new Map<string, Agg & { seq: number }>();
  for (const r of rows) {
    const key = by === 'lsx' ? r.lsx : by === 'plant' ? r.plant || '?' : r.stage;
    const sub = by === 'stage' ? (r.ext ? `Bên ngoài (${r.plant_real}) · tính vào ${r.plant}` : [r.plant, r.workshop_name].filter(Boolean).join(' · ')) : undefined;
    const a = m.get(key) || { key, sub, seq: r.seq, req: 0, done: 0, n_items: 0, n_done: 0, n_doing: 0, n_todo: 0, n_late: 0, auto: 0, n_auto: 0 };
    a.req += Number(r.req);
    a.done += Number(r.done);
    a.n_items += r.n_items;
    a.n_done += r.n_done;
    a.n_doing += r.n_doing;
    a.n_todo += r.n_todo;
    a.n_late += r.n_late;
    a.auto += Number(r.auto || 0);
    a.n_auto += r.n_auto || 0;
    a.seq = Math.min(a.seq, r.seq);
    m.set(key, a);
  }
  const list = Array.from(m.values());
  if (by === 'stage') list.sort((a, b) => a.seq - b.seq || a.key.localeCompare(b.key));
  else if (by === 'lsx') list.sort((a, b) => b.key.localeCompare(a.key));
  else list.sort((a, b) => a.key.localeCompare(b.key));
  return list;
}
const pct = (a: { req: number; done: number }) => (a.req > 0 ? (100 * a.done) / a.req : 0);

const GROUP_LABEL: Record<GroupBy, string> = { lsx: 'Theo LSX', plant: 'Theo nhà máy', stage: 'Theo công đoạn' };
const COL_LABEL: Record<GroupBy, string> = { lsx: 'LSX', plant: 'Nhà máy', stage: 'Công đoạn' };

export function BaoCaoView() {
  const { can } = useAuth();
  const { data: stages } = useTdqStages();
  const [by, setBy] = useState<GroupBy>('lsx');
  const [f, setF] = useState({ lsx: '', plant: '', stage: '', q: '' });
  const [applied, setApplied] = useState(f);
  const [data, setData] = useState<BcTienDo | null>(null);
  const [loading, setLoading] = useState(true);
  const [err, setErr] = useState<string | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    setErr(null);
    try {
      const lsx = applied.lsx
        .split(/[\s,;]+/)
        .map((s) => s.trim())
        .filter(Boolean);
      const r = await rpc<BcTienDo>('bc_tien_do', {
        p_f: { f_lsx: lsx.length ? lsx : null, plant: applied.plant || null, stage: applied.stage || null, q: applied.q.trim() || null },
      });
      setData(r);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setLoading(false);
    }
  }, [applied]);
  useEffect(() => {
    load();
  }, [load]);

  const rows = useMemo(() => data?.rows || [], [data]);
  const agg = useMemo(() => gom(rows, by), [rows, by]);
  const tong = useMemo(() => gom(rows.map((r) => ({ ...r, lsx: 'Tổng' })), 'lsx')[0], [rows]);
  const lsxInfo = useMemo(() => new Map((data?.lsx || []).map((x) => [x.code, x])), [data]);

  const xuatExcel = async () => {
    const XLSX = await import('xlsx');
    const wb = XLSX.utils.book_new();
    const head = (b: GroupBy) => [COL_LABEL[b], ...(b === 'lsx' ? ['Tên đơn hàng', 'PO'] : b === 'stage' ? ['Nhà máy · Xưởng'] : []),
      'SL yêu cầu', 'SL đã làm', 'Trong đó tự bù', '% hoàn thành', 'Lượt', 'Lượt xong', 'Lượt đang làm', 'Lượt chưa làm', 'Lượt trễ hạn', 'Lượt có tự bù'];
    for (const b of ['lsx', 'plant', 'stage'] as GroupBy[]) {
      const data2 = gom(rows, b).map((a) => [
        a.key,
        ...(b === 'lsx' ? [lsxInfo.get(a.key)?.order_name || '', lsxInfo.get(a.key)?.po || ''] : b === 'stage' ? [a.sub || ''] : []),
        a.req, a.done, a.auto, Math.round(pct(a) * 10) / 10, a.n_items, a.n_done, a.n_doing, a.n_todo, a.n_late, a.n_auto,
      ]);
      XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet([head(b), ...data2]), GROUP_LABEL[b]);
    }
    const detail = rows.map((r) => [r.lsx, lsxInfo.get(r.lsx)?.order_name || '', r.plant || '', r.ext ? `Bên ngoài (${r.plant_real})` : r.workshop_name || '',
      r.stage, r.req, r.done, Number(r.auto || 0), Number(r.pct), r.n_items, r.n_done, r.n_doing, r.n_todo, r.n_late, r.n_auto]);
    XLSX.utils.book_append_sheet(
      wb,
      XLSX.utils.aoa_to_sheet([['LSX', 'Tên đơn hàng', 'Nhà máy', 'Xưởng / đơn vị', 'Công đoạn', 'SL yêu cầu', 'SL đã làm', 'Trong đó tự bù', '% hoàn thành', 'Lượt', 'Lượt xong', 'Lượt đang làm', 'Lượt chưa làm', 'Lượt trễ hạn', 'Lượt có tự bù'], ...detail]),
      'LSX x công đoạn'
    );
    XLSX.writeFile(wb, `bao-cao-tien-do-${data?.today || 'hom-nay'}.xlsx`);
  };

  return (
    <div className="max-w-6xl">
      <PageHeader
        title="Báo cáo tiến độ"
        subtitle={`Số lượng đã làm so với yêu cầu. Đếm theo LƯỢT = một chi tiết ở một công đoạn. Lượt trễ hạn = chưa xong mà đã quá hạn công đoạn (hoặc hạn giao). Ngày ${data?.today ? data.today.split('-').reverse().join('/') : '—'}.`}
        actions={
          <>
            <button type="button" className={btnSecondary} onClick={load} disabled={loading}>
              <RefreshCw className={cn('w-3.5 h-3.5', loading && 'animate-spin')} /> Tải lại
            </button>
            {can('rep.xl') && (
              <button type="button" className={btnPrimary} onClick={xuatExcel} disabled={!rows.length}>
                <Download className="w-3.5 h-3.5" /> Xuất Excel
              </button>
            )}
          </>
        }
      />
      <Card className="p-3 mb-3">
        <form
          className="flex flex-wrap items-end gap-2"
          onSubmit={(e) => {
            e.preventDefault();
            setApplied(f);
          }}
        >
          <input className={cn(inputCls, 'w-64')} value={f.lsx} onChange={(e) => setF({ ...f, lsx: e.target.value })} placeholder="Mã LSX (nhiều mã cách nhau dấu phẩy)" />
          <PlantFilter stages={stages} className={cn(inputCls, 'w-36')} value={f.plant} onChange={(v) => setF({ ...f, plant: v })} />
          <div className="w-52">
            <StageSelect stages={stages} value={f.stage} onChange={(v) => setF({ ...f, stage: v })} allLabel="Mọi công đoạn" />
          </div>
          <input className={cn(inputCls, 'flex-1 min-w-[160px]')} value={f.q} onChange={(e) => setF({ ...f, q: e.target.value })} placeholder="Tìm PO, mã / tên chi tiết…" />
          <button type="submit" className={btnSecondary}>
            Lọc
          </button>
        </form>
      </Card>
      <ErrorBox message={err} onClose={() => setErr(null)} />

      {tong && (
        <div className="grid grid-cols-2 sm:grid-cols-6 gap-2 mb-3">
          {[
            ['Hoàn thành', `${Math.round(pct(tong))}%`, 'text-blue-700'],
            ['Lượt công đoạn xong', fmtNum(tong.n_done), 'text-emerald-700'],
            ['Lượt đang làm', fmtNum(tong.n_doing), 'text-blue-700'],
            ['Lượt chưa làm', fmtNum(tong.n_todo), 'text-slate-600'],
            ['Lượt công đoạn trễ hạn', fmtNum(tong.n_late), 'text-rose-700'],
            ['Lượt có tự bù', fmtNum(tong.n_auto), 'text-amber-700'],
          ].map(([t, v, c]) => (
            <Card key={t} className="p-3">
              <div className="text-[10px] text-slate-500 uppercase font-semibold">{t}</div>
              <div className={cn('text-xl font-black', c)}>{v}</div>
            </Card>
          ))}
        </div>
      )}

      <Tabs<GroupBy> tabs={(['lsx', 'plant', 'stage'] as GroupBy[]).map((id) => ({ id, label: GROUP_LABEL[id] }))} value={by} onChange={setBy} />

      {loading && !data ? (
        <Loading />
      ) : agg.length === 0 ? (
        <Card>
          <Empty text="Không có dữ liệu khớp bộ lọc." />
        </Card>
      ) : (
        <Card className="overflow-x-auto">
          <table className="w-full text-xs">
            <thead className="text-[10px] text-slate-500 uppercase">
              <tr className="border-b border-slate-100">
                <th className="text-left px-4 py-2">{COL_LABEL[by]}</th>
                <th className="text-right px-2">SL yêu cầu</th>
                <th className="text-right px-2">SL đã làm</th>
                <th className="text-right px-2" title="Lũy kế hiệu lực − số đã báo thật: bước trước chưa báo, tính theo công đoạn sau / cụm">Tự bù</th>
                <th className="text-left px-2">Hoàn thành</th>
                <th className="text-right px-2" title="Một chi tiết ở một công đoạn">Lượt</th>
                <th className="text-right px-2">Lượt xong</th>
                <th className="text-right px-2">Lượt đang làm</th>
                <th className="text-right px-2">Lượt chưa làm</th>
                <th className="text-right px-4">Lượt trễ hạn</th>
              </tr>
            </thead>
            <tbody>
              {agg.map((a) => (
                <tr key={a.key} className="border-b border-slate-50">
                  <td className="px-4 py-1.5">
                    <div className="font-semibold text-slate-800">{by === 'plant' ? plantTqLabel(a.key) : a.key}</div>
                    {by === 'lsx' && lsxInfo.get(a.key) && <div className="text-[10px] text-slate-500">{lsxInfo.get(a.key)?.order_name}</div>}
                    {a.sub && <div className="text-[10px] text-slate-500">{a.sub}</div>}
                  </td>
                  <td className="px-2 text-right">{fmtNum(a.req, 3)}</td>
                  <td className="px-2 text-right">{fmtNum(a.done, 3)}</td>
                  <td className={cn('px-2 text-right', a.auto > 0 ? 'text-amber-700 font-semibold' : 'text-slate-300')} title={a.n_auto ? `${a.n_auto} lượt có tự bù` : undefined}>
                    {a.auto > 0 ? fmtNum(a.auto, 3) : '—'}
                  </td>
                  <td className="px-2">
                    <Pct value={pct(a)} />
                  </td>
                  <td className="px-2 text-right">{fmtNum(a.n_items)}</td>
                  <td className="px-2 text-right text-emerald-700">{fmtNum(a.n_done)}</td>
                  <td className="px-2 text-right text-blue-700">{fmtNum(a.n_doing)}</td>
                  <td className="px-2 text-right text-slate-500">{fmtNum(a.n_todo)}</td>
                  <td className={cn('px-4 text-right', a.n_late > 0 ? 'text-rose-700 font-bold' : 'text-slate-400')}>{fmtNum(a.n_late)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </Card>
      )}
    </div>
  );
}
