'use client';

import React, { useCallback, useEffect, useState } from 'react';
import { Loader2, RefreshCw, RotateCcw } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { useAuth } from '@/context/AuthContext';
import { tenNguoiDung } from '@/lib/msnv';
import { Badge, btnSecondary, Card, Empty, ErrorBox, fmtNum, inputCls, Loading, PageHeader, SuccessBox } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import { PROG_KIND_LABEL, type ProgLogRow } from '@/types';
import { fmtTime, PlantFilter, StageSelect, UndoModal, useTdqStages, type UndoTarget } from './common';

// Lịch sử ghi tiến độ: ai quét, lúc nào, công đoạn nào, bao nhiêu (prog_log) — số báo thật, KHÔNG gồm phần tự bù theo công đoạn sau.
// Hoàn tác theo quy tắc hệ thống cũ: chỉ dòng của chính mình, trong 10 phút, khi công đoạn kế tiếp chưa xử lý dòng chờ nhận của nó.

interface Filter {
  q: string;
  stage: string;
  plant: string;
  mine: boolean;
  from: string;
  to: string;
}

const KIND_CLS: Record<ProgLogRow['kind'], string> = {
  QUET: 'bg-blue-50 text-blue-700',
  NHAN: 'bg-sky-50 text-sky-700',
  TRA_LAI: 'bg-rose-50 text-rose-700',
};

export function LichSuView() {
  const { can } = useAuth();
  const { data: stages } = useTdqStages();
  const [f, setF] = useState<Filter>({ q: '', stage: '', plant: '', mine: false, from: '', to: '' });
  const [applied, setApplied] = useState<Filter>(f);
  const [rows, setRows] = useState<ProgLogRow[]>([]);
  const [next, setNext] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const canUndo = can('scan.d');
  const [undoT, setUndoT] = useState<UndoTarget | null>(null);
  const [undoBusy, setUndoBusy] = useState(false);

  const load = useCallback(
    async (after: string | null) => {
      setLoading(true);
      setErr(null);
      try {
        const r = await rpc<{ rows: ProgLogRow[]; next: string | null }>('prog_log', { p_f: applied, p_after: after, p_limit: 100 });
        setRows((x) => (after ? [...x, ...r.rows] : r.rows));
        setNext(r.next);
      } catch (e) {
        setErr((e as Error).message);
      } finally {
        setLoading(false);
      }
    },
    [applied]
  );
  useEffect(() => {
    load(null);
  }, [load]);

  const undo = async () => {
    if (!undoT) return;
    setUndoBusy(true);
    setErr(null);
    setOk(null);
    try {
      await rpc('undo_scan', { p_id: undoT.id });
      setOk(`Đã hoàn tác lần ghi ${fmtNum(undoT.qty, 3)} cái ${undoT.part} ở ${undoT.stage}.`);
      load(null);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setUndoBusy(false);
      setUndoT(null);
    }
  };

  return (
    <div className="max-w-6xl">
      <PageHeader
        title="Lịch sử ghi tiến độ"
        subtitle="Mỗi lần quét, nhận chuyển giao hoặc trả lại: ai, lúc nào, công đoạn nào, bao nhiêu."
        actions={
          <button type="button" className={btnSecondary} onClick={() => load(null)} disabled={loading}>
            <RefreshCw className={cn('w-3.5 h-3.5', loading && 'animate-spin')} /> Tải lại
          </button>
        }
      />
      <Card className="p-3 mb-3">
        <form
          className="flex flex-wrap items-end gap-2"
          onSubmit={(e) => {
            e.preventDefault();
            setApplied({ ...f, q: f.q.trim() });
          }}
        >
          <input className={cn(inputCls, 'flex-1 min-w-[200px]')} value={f.q} onChange={(e) => setF({ ...f, q: e.target.value })} placeholder="Tìm LSX (mới hoặc cũ), PO, mã / tên chi tiết…" />
          <div className="w-52">
            <StageSelect stages={stages} only={stages?.mine} value={f.stage} onChange={(v) => setF({ ...f, stage: v })} allLabel="Tất cả công đoạn" />
          </div>
          <PlantFilter stages={stages} className={cn(inputCls, 'w-36')} value={f.plant} onChange={(v) => setF({ ...f, plant: v })} />
          <input type="date" className={cn(inputCls, 'w-36')} value={f.from} onChange={(e) => setF({ ...f, from: e.target.value })} title="Từ ngày" />
          <input type="date" className={cn(inputCls, 'w-36')} value={f.to} onChange={(e) => setF({ ...f, to: e.target.value })} title="Đến ngày" />
          <label className="flex items-center gap-1.5 text-xs text-slate-700 pb-2">
            <input type="checkbox" checked={f.mine} onChange={(e) => setF({ ...f, mine: e.target.checked })} /> Chỉ của tôi
          </label>
          <button type="submit" className={btnSecondary}>
            Lọc
          </button>
        </form>
      </Card>
      <div className="space-y-2 mb-3">
        <ErrorBox message={err} onClose={() => setErr(null)} />
        <SuccessBox message={ok} onClose={() => setOk(null)} />
      </div>

      {loading && !rows.length ? (
        <Loading />
      ) : rows.length === 0 ? (
        <Card>
          <Empty text="Chưa có lần ghi nào khớp bộ lọc." />
        </Card>
      ) : (
        <Card className="overflow-x-auto">
          <table className="w-full text-xs">
            <thead className="text-[10px] text-slate-500 uppercase">
              <tr className="border-b border-slate-100">
                <th className="text-left px-4 py-2">Thời gian</th>
                <th className="text-left px-2">Người ghi</th>
                <th className="text-left px-2">Công đoạn</th>
                <th className="text-left px-2">Chi tiết</th>
                <th className="text-left px-2">Loại</th>
                <th className="text-right px-2">Số lượng</th>
                <th className="px-4" />
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={r.id} className={cn('border-b border-slate-50', r.item.cancelled && 'opacity-60')}>
                  <td className="px-4 py-1.5 whitespace-nowrap">{fmtTime(r.at)}</td>
                  <td className="px-2 whitespace-nowrap">{r.user_msnv || r.user_name ? tenNguoiDung(r.user_msnv, r.user_name) : '—'}</td>
                  <td className="px-2 whitespace-nowrap">
                    {r.stage}
                    {r.visit > 1 ? ` (lần ${r.visit})` : ''} <span className="text-[10px] text-slate-400">{r.ext ? `bên ngoài · ${r.plant}` : r.plant}</span>
                  </td>
                  <td className="px-2">
                    <div className="font-semibold text-slate-800">
                      {r.item.part_code} — {r.item.part_name}
                    </div>
                    <div className="text-[10px] text-slate-500">
                      LSX {r.item.lsx}
                      {r.item.lsx_old ? ` (cũ ${r.item.lsx_old})` : ''} · Mục {r.item.item_no}
                    </div>
                  </td>
                  <td className="px-2">
                    <Badge className={KIND_CLS[r.kind]}>{PROG_KIND_LABEL[r.kind]}</Badge>
                  </td>
                  <td className={cn('px-2 text-right font-bold', r.qty < 0 ? 'text-rose-600' : 'text-slate-900')}>{fmtNum(r.qty, 3)}</td>
                  <td className="px-4 text-right">
                    {canUndo && r.can_undo && (
                      <button type="button" className="text-rose-600 hover:text-rose-800 inline-flex items-center gap-1" onClick={() => setUndoT({ id: r.id, qty: r.qty, part: r.item.part_code || r.item.part_name, stage: r.stage, lsx: r.item.lsx })}>
                        <RotateCcw className="w-3 h-3" /> Hoàn tác
                      </button>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </Card>
      )}
      {next && (
        <div className="mt-3 text-center">
          <button type="button" className={btnSecondary} onClick={() => load(next)} disabled={loading}>
            {loading ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : null} Xem thêm
          </button>
        </div>
      )}
      <UndoModal target={undoT} busy={undoBusy} onClose={() => setUndoT(null)} onConfirm={() => void undo()} />
    </div>
  );
}
