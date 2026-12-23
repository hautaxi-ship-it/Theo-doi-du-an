'use client';

import React, { useEffect, useState } from 'react';
import { Loader2, RotateCcw } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { Badge, btnDanger, btnSecondary, fmtNum, inputCls, Modal } from '@/components/common/ui';
import { CG_KIND_CLS, CG_KIND_LABEL, PLANT_NGOAI, type CgKind, type TdqStages } from '@/types';

// Phần dùng chung cho các màn hình tiến độ (Mốc 2).

/** Danh sách công đoạn kèm nhà máy / xưởng; `mine` = công đoạn được giao (quản trị viên: tất cả) */
export function useTdqStages() {
  const [data, setData] = useState<TdqStages | null>(null);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => {
    let alive = true;
    rpc<TdqStages>('tdq_stages')
      .then((d) => alive && setData(d))
      .catch((e: Error) => alive && setErr(e.message));
    return () => {
      alive = false;
    };
  }, []);
  return { data, err };
}

export function KindBadge({ kind, hideCung }: { kind: CgKind | null | undefined; hideCung?: boolean }) {
  if (!kind || (hideCung && kind === 'CUNG')) return null;
  return <Badge className={CG_KIND_CLS[kind]}>{CG_KIND_LABEL[kind]}</Badge>;
}

/** Ô chọn công đoạn, nhóm theo nhà máy (và xưởng) */
export function StageSelect({
  stages,
  value,
  onChange,
  only,
  allLabel,
  className,
}: {
  stages: TdqStages | null;
  value: string;
  onChange: (v: string) => void;
  only?: string[];
  allLabel?: string;
  className?: string;
}) {
  const list = (stages?.stages || []).filter((s) => !only || only.includes(s.name));
  const groups = new Map<string, typeof list>();
  for (const s of list) {
    const g = s.workshop_name ? `${s.plant || '?'} · ${s.workshop_name}` : s.plant || 'Khác';
    groups.set(g, [...(groups.get(g) || []), s]);
  }
  return (
    <select className={className || inputCls} value={value} onChange={(e) => onChange(e.target.value)}>
      <option value="">{allLabel || '— Chọn công đoạn —'}</option>
      {Array.from(groups.entries()).map(([g, ss]) => (
        <optgroup key={g} label={g}>
          {ss.map((s) => (
            <option key={s.name} value={s.name}>
              {s.name}
            </option>
          ))}
        </optgroup>
      ))}
    </select>
  );
}

export function fmtTime(t: string | null | undefined): string {
  if (!t) return '—';
  const d = new Date(t);
  if (Number.isNaN(d.getTime())) return t;
  return d.toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh', hour: '2-digit', minute: '2-digit', day: '2-digit', month: '2-digit', year: 'numeric' });
}

export function Pct({ value }: { value: number }) {
  const v = Math.max(0, Math.min(100, Number(value) || 0));
  return (
    <div className="flex items-center gap-2 min-w-[90px]">
      <div className="flex-1 h-1.5 bg-slate-100 rounded-full overflow-hidden">
        <div className={v >= 100 ? 'h-full bg-emerald-500' : 'h-full bg-blue-600'} style={{ width: `${v}%` }} />
      </div>
      <span className="text-[10px] font-bold text-slate-600 w-8 text-right">{Math.round(v)}%</span>
    </div>
  );
}

/** Ô lọc nhà máy: chỉ các nhà máy theo dõi (cấu hình) và một mục chung "Bên ngoài" */
export function PlantFilter({ stages, value, onChange, className }: { stages: TdqStages | null; value: string; onChange: (v: string) => void; className?: string }) {
  return (
    <select className={className || inputCls} value={value} onChange={(e) => onChange(e.target.value)}>
      <option value="">Mọi nhà máy</option>
      {(stages?.tracked || []).map((c) => (
        <option key={c} value={c}>
          {c}
        </option>
      ))}
      <option value={PLANT_NGOAI}>Bên ngoài</option>
    </select>
  );
}

export interface UndoTarget {
  id: number;
  qty: number;
  part: string;
  stage: string;
  lsx: string;
}

/** Hộp xác nhận hoàn tác một lần ghi (giống hộp xác nhận ở trang Nhân sự) */
export function UndoModal({ target, busy, onClose, onConfirm }: { target: UndoTarget | null; busy: boolean; onClose: () => void; onConfirm: () => void }) {
  return (
    <Modal
      open={target !== null}
      title="Hoàn tác lần ghi tiến độ"
      onClose={() => !busy && onClose()}
      width="max-w-md"
      footer={
        <>
          <button type="button" onClick={onClose} className={btnSecondary} disabled={busy}>
            Hủy
          </button>
          <button type="button" onClick={onConfirm} className={btnDanger} disabled={busy}>
            {busy ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <RotateCcw className="w-3.5 h-3.5" />}
            Hoàn tác
          </button>
        </>
      }
    >
      {target && (
        <p className="text-xs text-slate-700 leading-relaxed">
          Hoàn tác lần ghi <b>{fmtNum(target.qty, 3)}</b> cái <b>{target.part}</b> (LSX {target.lsx}) ở công đoạn <b>{target.stage}</b>? Số này bị trừ khỏi
          tiến độ, dòng chờ nhận của công đoạn kế tiếp bị xóa; các công đoạn trước đang được tự bù theo công đoạn này sẽ trở về số đã báo của chúng.
        </p>
      )}
    </Modal>
  );
}
