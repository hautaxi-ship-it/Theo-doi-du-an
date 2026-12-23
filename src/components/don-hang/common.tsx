'use client';

import React, { useCallback, useEffect, useState } from 'react';
import { ExternalLink, FileText, Link2, Trash2, Upload } from 'lucide-react';
import { Badge, Empty, ErrorBox, btnSecondary, inputCls } from '@/components/common/ui';
import { moTep, taiTep, xoaHoSo } from '@/lib/dh-files';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { BbStatus, DelayLevel, DhFile, DhLog, KhNode, PoStatus, QuoteStatus } from '@/types';

export const th = 'px-3 py-2 text-left text-[10px] font-bold text-slate-500 uppercase tracking-wider whitespace-nowrap';
export const td = 'px-3 py-2 text-xs text-slate-700 align-top';
export const PLANTS = ['THCK', 'NMK', 'TBCD'];

export const PO_STATUS: Record<PoStatus, [string, string]> = {
  TIEP_NHAN: ['Tiếp nhận', 'bg-slate-100 text-slate-600'],
  DANG_SX: ['Đang sản xuất', 'bg-blue-100 text-blue-700'],
  DANG_GIAO: ['Đang giao', 'bg-blue-100 text-blue-700'],
  HOAN_THANH: ['Hoàn thành', 'bg-emerald-100 text-emerald-700'],
  TAM_DUNG: ['Tạm dừng', 'bg-amber-100 text-amber-700'],
  HUY: ['Hủy', 'bg-slate-200 text-slate-500'],
};
export const DELAY: Record<DelayLevel, [string, string]> = {
  TRE: ['Trễ hạn', 'bg-rose-100 text-rose-700'],
  NGUY_CO: ['Nguy cơ trễ', 'bg-amber-100 text-amber-700'],
  DUNG: ['Đúng tiến độ', 'bg-slate-100 text-slate-600'],
  HOAN_THANH: ['Hoàn thành', 'bg-emerald-100 text-emerald-700'],
};
export const BB_STATUS: Record<BbStatus, [string, string]> = {
  CHO_KT: ['Chờ kiểm tra', 'bg-amber-100 text-amber-700'],
  CHO_DUYET: ['Chờ duyệt', 'bg-amber-100 text-amber-700'],
  DA_DUYET: ['Đã duyệt', 'bg-emerald-100 text-emerald-700'],
  TRA_LAI: ['Trả lại', 'bg-rose-100 text-rose-700'],
  HUY: ['Đã hủy', 'bg-slate-200 text-slate-500'],
};
export const QUOTE_STATUS: Record<QuoteStatus, [string, string]> = {
  NHAP: ['Đang soạn', 'bg-slate-100 text-slate-600'],
  DA_GUI: ['Đã gửi khách', 'bg-amber-100 text-amber-700'],
  CHAP_NHAN: ['Khách chấp nhận', 'bg-emerald-100 text-emerald-700'],
  TU_CHOI: ['Khách từ chối', 'bg-rose-100 text-rose-700'],
};

export function StatusBadge<K extends string>({ map, value }: { map: Record<K, [string, string]>; value: K | null | undefined }) {
  if (!value) return null;
  return <Badge className={map[value][1]}>{map[value][0]}</Badge>;
}

export const fmtUsd = (n: number | null | undefined) => (n === null || n === undefined ? '' : `${Number(n).toLocaleString('vi-VN', { maximumFractionDigits: 2 })} USD`);
export const fmtVnd = (n: number | null | undefined) => (n === null || n === undefined ? '' : `${Number(n).toLocaleString('vi-VN', { maximumFractionDigits: 0 })} VNĐ`);
/** Hai loại tiền hiện riêng, không quy đổi */
export function Money({ usd, vnd }: { usd: number | null | undefined; vnd: number | null | undefined }) {
  if ((usd === null || usd === undefined) && (vnd === null || vnd === undefined)) return <span className="text-slate-400">—</span>;
  return (
    <span className="whitespace-nowrap">
      {fmtUsd(usd)}
      {usd !== null && usd !== undefined && vnd !== null && vnd !== undefined && <br />}
      {fmtVnd(vnd)}
    </span>
  );
}

export const fmtTime = (s: string) => new Date(s).toLocaleString('vi-VN', { hour: '2-digit', minute: '2-digit', day: '2-digit', month: '2-digit', year: 'numeric' });

/** Tải dữ liệu bằng RPC, có nạp lại */
export function useRpc<T>(fn: string | null, args?: Record<string, unknown>) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const key = JSON.stringify(args ?? {});
  const reload = useCallback(async () => {
    if (!fn) return;
    setLoading(true);
    try {
      setData(await rpc<T>(fn, JSON.parse(key)));
      setError(null);
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setLoading(false);
    }
  }, [fn, key]);
  useEffect(() => {
    reload();
  }, [reload]);
  return { data, error, loading, reload, setError };
}

/** Chạy một thao tác ghi: chống bấm đúp, gom lỗi */
export function useAction() {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const run = useCallback(async (f: () => Promise<unknown>): Promise<boolean> => {
    setBusy(true);
    setError(null);
    try {
      await f();
      return true;
    } catch (e) {
      setError((e as Error).message);
      return false;
    } finally {
      setBusy(false);
    }
  }, []);
  return { busy, error, setError, run };
}

/** Cây khách hàng thành danh sách thụt lề theo thứ tự */
export function flatTree<N extends Pick<KhNode, 'id' | 'parent_id'>>(nodes: N[]): (N & { depth: number })[] {
  const out: (N & { depth: number })[] = [];
  const walk = (parent: number | null, depth: number) => {
    for (const n of nodes.filter((x) => x.parent_id === parent)) {
      out.push({ ...n, depth });
      walk(n.id, depth + 1);
    }
  };
  walk(null, 0);
  return out;
}
export const thut = (depth: number) => '\u00a0\u00a0\u00a0'.repeat(depth);

export function FilePanel({ ent, entId, files, canEdit, onChange }: { ent: 'po' | 'bg' | 'bb'; entId: number; files: DhFile[]; canEdit: boolean; onChange: () => void }) {
  const { busy, error, setError, run } = useAction();
  const [url, setUrl] = useState('');
  const [name, setName] = useState('');
  return (
    <div className="space-y-2">
      <ErrorBox message={error} onClose={() => setError(null)} />
      {files.length === 0 && <Empty text="Chưa có hồ sơ đính kèm" />}
      {files.map((f) => (
        <div key={f.id} className="flex items-center gap-2 text-xs border border-slate-200 rounded-lg px-3 py-2">
          {f.kind === 'FILE' ? <FileText className="w-4 h-4 text-blue-600 shrink-0" /> : <Link2 className="w-4 h-4 text-blue-600 shrink-0" />}
          {f.kind === 'FILE' ? (
            <button type="button" className="text-blue-700 font-semibold hover:underline text-left break-all" onClick={() => run(() => moTep(f.path!))}>
              {f.name}
            </button>
          ) : (
            <a className="text-blue-700 font-semibold hover:underline break-all inline-flex items-center gap-1" href={f.url!} target="_blank" rel="noopener noreferrer">
              {f.name} <ExternalLink className="w-3 h-3" />
            </a>
          )}
          <span className="ml-auto text-[11px] text-slate-400 whitespace-nowrap">
            {f.size ? `${(f.size / 1048576).toFixed(2)} MB · ` : ''}
            {f.by_name} · {fmtTime(f.at)}
          </span>
          {canEdit && (
            <button
              type="button"
              disabled={busy}
              title="Xóa"
              className="text-rose-500 hover:text-rose-700"
              onClick={() => window.confirm(`Xóa hồ sơ “${f.name}”?`) && run(() => xoaHoSo(f.id)).then((ok) => ok && onChange())}
            >
              <Trash2 className="w-3.5 h-3.5" />
            </button>
          )}
        </div>
      ))}
      {canEdit && (
        <div className="flex flex-col sm:flex-row gap-2 pt-1">
          <label className={cn(btnSecondary, 'cursor-pointer shrink-0', busy && 'opacity-60')}>
            <Upload className="w-3.5 h-3.5" /> Tải file lên
            <input
              type="file"
              className="hidden"
              disabled={busy}
              accept=".pdf,.jpg,.jpeg,.png,.xlsx,.docx"
              onChange={(e) => {
                const file = e.target.files?.[0];
                e.target.value = '';
                if (file) run(() => taiTep(ent, entId, file)).then((ok) => ok && onChange());
              }}
            />
          </label>
          <input className={inputCls} placeholder="Hoặc dán đường link (https://…)" value={url} onChange={(e) => setUrl(e.target.value)} />
          <input className={cn(inputCls, 'sm:max-w-[180px]')} placeholder="Tên hiển thị" value={name} onChange={(e) => setName(e.target.value)} />
          <button
            type="button"
            className={cn(btnSecondary, 'shrink-0')}
            disabled={busy || !url.trim()}
            onClick={() =>
              run(() => rpc('dh_file_add', { p: { ent, ent_id: entId, kind: 'LINK', url, name } })).then((ok) => {
                if (!ok) return;
                setUrl('');
                setName('');
                onChange();
              })
            }
          >
            Thêm link
          </button>
        </div>
      )}
    </div>
  );
}

export function LogList({ logs }: { logs: DhLog[] }) {
  if (!logs.length) return <Empty text="Chưa có nhật ký" />;
  return (
    <ul className="space-y-1.5">
      {logs.map((l) => (
        <li key={l.id} className="text-xs border-b border-slate-100 pb-1.5">
          <span className="text-slate-400">{fmtTime(l.at)}</span> · <b>{l.by_name}</b> · {l.action}
          {l.detail && <span className="text-slate-600">: {l.detail}</span>}
          {l.money && <div className="text-slate-500">{l.money}</div>}
        </li>
      ))}
    </ul>
  );
}
