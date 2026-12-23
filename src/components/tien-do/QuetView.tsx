'use client';

import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Check, Loader2, RotateCcw, ScanLine, X } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { useAuth } from '@/context/AuthContext';
import { Badge, btnPrimary, btnSecondary, Card, ErrorBox, Field, fmtNum, inputCls, PageHeader, SuccessBox } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import { STEP_STATUS_LABEL, type ScanLookup } from '@/types';
import { QrScanner } from './QrScanner';
import { fmtTime, KindBadge, StageSelect, UndoModal, useTdqStages, type UndoTarget } from './common';

// Quét QR nhập tiến độ: chọn công đoạn → quét (camera) hoặc gõ mã → kiểm tra → nhập số lượng → ghi nhận.
// Quy tắc như hệ thống cũ (0030): máy chủ chặn vượt SL/ĐH theo số đã báo thật; KHÔNG chặn nhảy cóc. Bước trước chưa báo
// thì được tự bù theo công đoạn sau (ghi chú "theo công đoạn sau"); bước đã tự xong thì máy chủ báo "đã đủ".

interface Recent {
  id: number;
  at: string;
  stage: string;
  qty: number;
  lsx: string;
  part: string;
  undone?: boolean;
}

const STEP_CLS: Record<string, string> = {
  done: 'bg-emerald-50 border-emerald-200 text-emerald-800',
  doing: 'bg-amber-50 border-amber-200 text-amber-800',
  late: 'bg-rose-50 border-rose-200 text-rose-800',
  todo: 'bg-slate-50 border-slate-200 text-slate-500',
};

export function QuetView() {
  const { can } = useAuth();
  const { data: stages, err: stErr } = useTdqStages();
  const [stage, setStage] = useState('');
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [found, setFound] = useState<ScanLookup | null>(null);
  const [qty, setQty] = useState('');
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [recent, setRecent] = useState<Recent[]>([]);
  const [undoT, setUndoT] = useState<(UndoTarget & { r: Recent }) | null>(null);
  const [undoBusy, setUndoBusy] = useState(false);
  const qtyRef = useRef<HTMLInputElement>(null);
  const canSave = can('scan.t');
  const canUndo = can('scan.d');

  const mine = stages?.mine || [];
  useEffect(() => {
    if (!stage && mine.length === 1) setStage(mine[0]);
  }, [mine, stage]);

  const lookup = useCallback(
    async (raw: string) => {
      const c = raw.trim();
      if (!c) return;
      setErr(null);
      setOk(null);
      if (!stage) {
        setErr('Chọn công đoạn đang quét trước.');
        return;
      }
      setBusy(true);
      try {
        const r = await rpc<ScanLookup>('scan_lookup', { p_code: c, p_stage: stage });
        if (!r.ok) {
          setFound(null);
          setErr(r.err || 'Không đọc được mã.');
          return;
        }
        setFound(r);
        setCode('');
        // Gợi ý như hệ thống cũ: SL/ĐH − lũy kế hiệu lực; không vượt mức máy chủ cho ghi (SL/ĐH − đã báo thật)
        const mx = Number(r.max || 0);
        const sg = Number(r.suggest || 0);
        const m = sg > 0 ? Math.min(sg, mx) : mx;
        setQty(m > 0 ? String(m) : '');
        setTimeout(() => qtyRef.current?.select(), 50);
      } catch (e) {
        setFound(null);
        setErr((e as Error).message);
      } finally {
        setBusy(false);
      }
    },
    [stage]
  );

  const save = async () => {
    if (!found?.item || !found.step) return;
    const q = Number(qty.replace(',', '.'));
    if (!(q > 0)) {
      setErr('Số lượng phải lớn hơn 0.');
      return;
    }
    if (q > Number(found.max || 0)) {
      setErr(`Số lượng vượt mức còn được ghi (${fmtNum(found.max)}).`);
      return;
    }
    setBusy(true);
    setErr(null);
    try {
      const clientId = typeof crypto !== 'undefined' && 'randomUUID' in crypto ? crypto.randomUUID() : `${Date.now()}-${Math.random()}`;
      const r = await rpc<{ ok: boolean; n: number; ids: number[] }>('save_scans', {
        p_rows: [{ item_id: found.item.id, stage, visit: found.step.visit, qty: q }],
        p_client_id: clientId,
      });
      const it = found.item;
      setRecent((x) =>
        [
          ...(r.ids || []).map((id) => ({ id, at: new Date().toISOString(), stage, qty: q, lsx: it.lsx, part: it.part_code || it.part_name })),
          ...x,
        ].slice(0, 30)
      );
      setOk(`Đã ghi ${fmtNum(q)} cái ${it.part_code || it.part_name} (LSX ${it.lsx}) ở ${stage}.`);
      setFound(null);
      setQty('');
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  const undo = async () => {
    if (!undoT) return;
    const r = undoT.r;
    setUndoBusy(true);
    setErr(null);
    setOk(null);
    try {
      await rpc('undo_scan', { p_id: r.id });
      setRecent((x) => x.map((y) => (y.id === r.id ? { ...y, undone: true } : y)));
      setOk(`Đã hoàn tác lần ghi ${fmtNum(r.qty)} cái ${r.part} ở ${r.stage}.`);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setUndoBusy(false);
      setUndoT(null);
    }
  };

  const it = found?.item;
  const max = Number(found?.max || 0);

  return (
    <div className="max-w-5xl">
      <PageHeader
        title="Quét QR nhập tiến độ"
        subtitle="Quét nhãn QR (cũ hoặc mới) bằng camera điện thoại / máy tính, hoặc gõ mã. Ghi số lượng làm xong ở công đoạn đang chọn."
      />
      <ErrorBox message={stErr} />
      {!canSave && (
        <div className="mb-3 p-3 text-xs bg-amber-50 border border-amber-200 rounded-xl text-amber-800">
          Chức vụ của bạn chỉ được xem, chưa có quyền ghi tiến độ (quyền &quot;Lưu kết quả quét&quot;).
        </div>
      )}

      <div className="grid lg:grid-cols-[minmax(0,1fr)_minmax(0,1.1fr)] gap-4">
        <Card className="p-4 space-y-3">
          <Field label="Công đoạn đang quét" required hint={mine.length === 0 && stages ? 'Bạn chưa được giao công đoạn nào — nhờ quản trị viên giao ở Nhân sự.' : undefined}>
            <StageSelect
              stages={stages}
              only={mine}
              value={stage}
              onChange={(v) => {
                setStage(v);
                setFound(null);
              }}
            />
          </Field>
          <QrScanner onCode={lookup} paused={!!found || busy || !stage} />
          <form
            onSubmit={(e) => {
              e.preventDefault();
              lookup(code);
            }}
            className="flex gap-2"
          >
            <input
              className={inputCls}
              value={code}
              onChange={(e) => setCode(e.target.value)}
              placeholder="Gõ / dán mã: LSX | Mục | Mã CT | Tên | SL, hoặc mã LSX cũ…"
              autoComplete="off"
            />
            <button type="submit" className={btnSecondary} disabled={busy || !code.trim()}>
              {busy ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <ScanLine className="w-3.5 h-3.5" />} Kiểm tra
            </button>
          </form>
        </Card>

        <div className="space-y-3">
          <ErrorBox message={err} onClose={() => setErr(null)} />
          <SuccessBox message={ok} onClose={() => setOk(null)} />

          {found && it && found.step && (
            <Card className="p-4 space-y-3">
              <div className="flex items-start justify-between gap-2">
                <div className="min-w-0">
                  <div className="text-[11px] text-slate-500">
                    LSX <b className="text-slate-800">{it.lsx}</b> · Mục {it.item_no} {it.order_name ? `· ${it.order_name}` : ''}
                  </div>
                  <div className="text-sm font-black text-slate-900 truncate">
                    {it.part_code} — {it.part_name}
                  </div>
                  <div className="flex flex-wrap gap-1.5 mt-1">
                    <Badge>SL/ĐH {fmtNum(it.qty)}</Badge>
                    {found.old_label && <Badge className="bg-amber-50 text-amber-700">Nhãn cũ → {found.code_new || it.lsx}</Badge>}
                    <KindBadge kind={found.kind} hideCung />
                  </div>
                </div>
                <button type="button" onClick={() => setFound(null)} className="p-1 text-slate-400 hover:text-slate-700" aria-label="Bỏ qua">
                  <X className="w-4 h-4" />
                </button>
              </div>

              <div className="flex flex-wrap gap-1">
                {(found.steps || []).map((s) => (
                  <span
                    key={`${s.stage}-${s.visit}`}
                    title={`${STEP_STATUS_LABEL[s.status]} · ${fmtNum(s.cum)}/${fmtNum(it.qty)}`}
                    className={cn('text-[10px] px-1.5 py-0.5 rounded border', STEP_CLS[s.status], s.stage === stage && 'ring-2 ring-blue-400')}
                  >
                    {s.stage}
                    {s.visit > 1 ? ` (lần ${s.visit})` : ''} · {fmtNum(s.cum)}
                    {s.auto ? <i className="text-amber-700"> (tự bù {fmtNum(s.auto)})</i> : null}
                  </span>
                ))}
              </div>

              <div className="grid grid-cols-3 gap-2 text-center">
                <div className="bg-slate-50 rounded-lg p-2">
                  <div className="text-[10px] text-slate-500">Công đoạn trước</div>
                  <div className="text-xs font-bold text-slate-800 truncate">{found.prev?.stage || '— (bước đầu)'}</div>
                  {found.prev && <div className="text-[11px] text-slate-600">lũy kế {fmtNum(found.prev.cum)}</div>}
                </div>
                <div className="bg-slate-50 rounded-lg p-2">
                  <div className="text-[10px] text-slate-500">Đã báo ở {stage}</div>
                  <div className="text-base font-black text-slate-900">
                    {fmtNum(found.raw)}/{fmtNum(it.qty)}
                  </div>
                  {found.step.auto ? (
                    <div className="text-[10px] text-amber-700">+ {fmtNum(found.step.auto)} theo công đoạn sau</div>
                  ) : null}
                </div>
                <div className={cn('rounded-lg p-2', max > 0 ? 'bg-emerald-50' : 'bg-rose-50')}>
                  <div className="text-[10px] text-slate-500">Còn được ghi</div>
                  <div className={cn('text-base font-black', max > 0 ? 'text-emerald-700' : 'text-rose-700')}>{fmtNum(max)}</div>
                  <div className="text-[10px] text-slate-500">gợi ý {fmtNum(found.suggest)}</div>
                </div>
              </div>

              {found.step.auto ? (
                <div className="p-2.5 text-[11px] bg-amber-50 border border-amber-200 rounded-lg text-amber-900 leading-relaxed">
                  Công đoạn sau đã báo nhiều hơn nên {stage} đang được tính tự bù {fmtNum(found.step.auto)} cái (&quot;theo công đoạn sau&quot;) — có thể đã quên quét.
                  Ghi số thật đã làm ở đây; tự bù không tạo dòng tiến độ.
                </div>
              ) : null}

              <div className="flex items-end gap-2">
                <Field label={`Số lượng làm xong (tối đa ${fmtNum(max)})`}>
                  <input
                    ref={qtyRef}
                    className={cn(inputCls, 'text-base font-bold w-32')}
                    inputMode="decimal"
                    value={qty}
                    onChange={(e) => setQty(e.target.value)}
                    onKeyDown={(e) => e.key === 'Enter' && save()}
                  />
                </Field>
                <button type="button" className={btnPrimary} onClick={save} disabled={busy || !canSave || max <= 0}>
                  {busy ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Check className="w-3.5 h-3.5" />} Ghi nhận
                </button>
              </div>
            </Card>
          )}

          <Card className="p-4">
            <div className="text-xs font-bold text-slate-800 mb-2">Lần ghi trong phiên này</div>
            {recent.length === 0 ? (
              <div className="text-[11px] text-slate-400">Chưa có. Hoàn tác được lần ghi của chính bạn trong 10 phút, khi công đoạn kế tiếp chưa xác nhận / trả lại dòng chờ nhận của lần ghi đó.</div>
            ) : (
              <ul className="divide-y divide-slate-100">
                {recent.map((r) => (
                  <li key={r.id} className={cn('py-1.5 flex items-center justify-between gap-2 text-[11px]', r.undone && 'opacity-50 line-through')}>
                    <span className="min-w-0 truncate">
                      {fmtTime(r.at)} · <b>{r.stage}</b> · {r.part} ({r.lsx}) · <b>{fmtNum(r.qty)}</b>
                    </span>
                    {canUndo && !r.undone && (
                      <button
                        type="button"
                        className="text-rose-600 hover:text-rose-800 inline-flex items-center gap-1 shrink-0"
                        onClick={() => setUndoT({ id: r.id, qty: r.qty, part: r.part, stage: r.stage, lsx: r.lsx, r })}
                      >
                        <RotateCcw className="w-3 h-3" /> Hoàn tác
                      </button>
                    )}
                  </li>
                ))}
              </ul>
            )}
          </Card>
        </div>
      </div>
      <UndoModal target={undoT} busy={undoBusy} onClose={() => setUndoT(null)} onConfirm={() => void undo()} />
    </div>
  );
}
