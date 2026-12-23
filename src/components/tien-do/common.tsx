'use client';

import React, { useEffect, useState } from 'react';
import { rpc } from '@/lib/supabase';
import { Badge, inputCls } from '@/components/common/ui';
import { CG_KIND_CLS, CG_KIND_LABEL, type CgKind, type TdqStages } from '@/types';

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
        <div className={v >= 100 ? 'h-full bg-emerald-500' : 'h-full bg-blue-500'} style={{ width: `${v}%` }} />
      </div>
      <span className="text-[10px] font-bold text-slate-600 w-8 text-right">{Math.round(v)}%</span>
    </div>
  );
}
