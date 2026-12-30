'use client';

import React, { useCallback, useEffect, useRef, useState } from 'react';
import { ExternalLink, FileText, Link2, Trash2, Upload } from 'lucide-react';
import { StatusChip, type Step, type Tone } from '@/components/chung/badges';
import { Empty, ErrorBox, btnSecondary, fmtNum, inputCls } from '@/components/common/ui';
import { moTep, taiTep, xoaHoSo } from '@/lib/dh-files';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import { tenNguoiDung } from '@/lib/msnv';
import type { BbRow, BbStatus, DelayLevel, DhFile, DhLog, KhAttrs, KhNode, PoNguoi, PoStage, PoStatus, QuoteStatus } from '@/types';

export const th = 'px-3 py-2 text-left text-[10px] font-bold text-slate-500 uppercase tracking-wider whitespace-nowrap';
export const td = 'px-3 py-2 text-xs text-slate-700 align-top';
export const PLANTS = ['THCK', 'NMK', 'TBCD'];

export const PO_STAGES: PoStage[] = ['TIEP_NHAN', 'CHUAN_BI', 'SAN_XUAT', 'NGHIEM_THU', 'GIAO_HANG', 'HOAN_THANH'];
export const PO_STATUS: Record<PoStatus, [string, Tone]> = {
  TIEP_NHAN: ['Tiếp nhận PO', 'xam'],
  CHUAN_BI: ['Chuẩn bị KT & Vật tư', 'xanh'],
  SAN_XUAT: ['Đang sản xuất', 'xanh'],
  NGHIEM_THU: ['Nghiệm thu / Đóng gói', 'xanh'],
  GIAO_HANG: ['Đang giao hàng', 'xanh'],
  HOAN_THANH: ['Hoàn thành', 'xong'],
  TAM_DUNG: ['Tạm dừng', 'cam'],
  HUY: ['Hủy', 'mo'],
};
export const DELAY: Record<DelayLevel, [string, Tone]> = {
  TRE: ['Trễ hạn', 'do'],
  NGUY_CO: ['Nguy cơ trễ', 'cam'],
  DUNG: ['Đúng tiến độ', 'xam'],
  HOAN_THANH: ['Hoàn thành', 'xong'],
};
export const BB_STATUS: Record<BbStatus, [string, Tone]> = {
  NHAP: ['Nháp', 'xam'],
  CHO_KT: ['Chờ kiểm tra', 'cam'],
  CHO_DUYET: ['Chờ duyệt', 'cam'],
  DA_DUYET: ['Đã duyệt', 'xong'],
  TRA_LAI: ['Trả lại', 'do'],
  HUY: ['Đã hủy', 'mo'],
};
export const QUOTE_STATUS: Record<QuoteStatus, [string, Tone]> = {
  NHAP: ['Đang soạn', 'xam'],
  DA_GUI: ['Đã gửi khách', 'cam'],
  CHAP_NHAN: ['Khách chấp nhận', 'xong'],
  TU_CHOI: ['Khách từ chối', 'do'],
};

export function StatusBadge<K extends string>({ map, value }: { map: Record<K, [string, Tone]>; value: K | null | undefined }) {
  if (!value) return null;
  return <StatusChip tone={map[value][1]}>{map[value][0]}</StatusChip>;
}

/** Phân cấp khách: Xuất khẩu / Trong nước / Nội bộ THACO, kèm thị trường / miền / tập đoàn (suy từ cây khách hàng) */
export function phanCap(a: KhAttrs): { label: string; tone: Tone; sub: string } {
  if (a.thaco) return { label: 'Nội bộ THACO', tone: 'cam', sub: a.tap_doan || '' };
  if (a.xk) return { label: 'Xuất khẩu', tone: 'xanh', sub: a.thi_truong || '' };
  if (a.xk === false) return { label: 'Trong nước', tone: 'xong', sub: a.mien || '' };
  return { label: 'Chưa phân loại', tone: 'xam', sub: '' };
}
export const tenPhuTrach = (n: PoNguoi | null | undefined) => (n ? tenNguoiDung(n.msnv, n.name) : '—');
export const soLuong = (units: { unit: string; qty: number }[]) => units.map((u) => `${fmtNum(u.qty, 2)} ${u.unit}`).join(' + ');
/** Màu tiến độ: dưới 30% đỏ, 30–79% cam, từ 80% xanh */
export const mauPct = (p: number) => (p < 30 ? { chu: 'text-rose-600', nen: 'bg-rose-500' } : p < 80 ? { chu: 'text-amber-600', nen: 'bg-amber-500' } : { chu: 'text-emerald-600', nen: 'bg-emerald-500' });

/** Các bước Lập → Kiểm tra → Duyệt của một BBGH */
export function bbSteps(n: BbRow): Step[] {
  const tra = n.status === 'TRA_LAI';
  return [
    { label: 'Lập', state: n.status === 'NHAP' ? 'dang' : 'xong', who: n.created_name, at: n.created_at },
    {
      label: 'Kiểm tra',
      state: n.checked_name ? 'xong' : tra ? 'tu_choi' : n.status === 'CHO_KT' ? 'dang' : 'cho',
      who: n.checked_name ? `Kiểm tra: ${n.checked_name}` : tra ? 'Trả lại' : null,
      at: n.checked_at,
    },
    {
      label: 'Duyệt',
      state: n.approved_name ? 'xong' : tra && n.checked_name ? 'tu_choi' : n.status === 'CHO_DUYET' ? 'dang' : 'cho',
      who: n.approved_name ? `Duyệt bởi ${n.approved_name}` : tra && n.checked_name ? 'Trả lại' : null,
      at: n.approved_at,
    },
  ];
}

/** Nhánh và mọi nhánh con của cây khách hàng */
export function nodeSet(nodes: { id: number; parent_id: number | null }[], id: number): Set<number> {
  const out = new Set([id]);
  let them = true;
  while (them) {
    them = false;
    for (const n of nodes) {
      if (n.parent_id !== null && out.has(n.parent_id) && !out.has(n.id)) {
        out.add(n.id);
        them = true;
      }
    }
  }
  return out;
}
export const treeOptions = (nodes: KhNode[]): [string, string][] => flatTree(nodes).map((n) => [String(n.id), thut(n.depth) + n.name]);

export type LoaiKhach = 'XK' | 'TN' | 'NB';
export const LOAI_KHACH: [LoaiKhach, string][] = [
  ['XK', 'Xuất khẩu'],
  ['TN', 'Trong nước'],
  ['NB', 'Nội bộ THACO'],
];
export const loaiKhach = (a: KhAttrs): LoaiKhach | '' => (a.thaco ? 'NB' : a.xk === true ? 'XK' : a.xk === false ? 'TN' : '');

/** Phân hệ con bật / tắt (app_settings 'sub_modules'). null = đang tải */
let subCache: Promise<{ bao_gia?: boolean }> | null = null;
export const resetSubModules = () => {
  subCache = null;
};
export function useSubModules() {
  const [v, setV] = useState<{ bao_gia?: boolean } | null>(null);
  useEffect(() => {
    subCache = subCache || rpc<{ bao_gia?: boolean }>('sub_modules').catch(() => ({}));
    subCache.then(setV);
  }, []);
  return v;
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
  const lan = useRef(0);
  const [cua, setCua] = useState(''); // dữ liệu đang giữ thuộc lời gọi nào
  const reload = useCallback(async () => {
    if (!fn) return;
    const so = ++lan.current; // đổi bộ lọc liên tiếp: bỏ kết quả của lần gọi cũ về sau
    setLoading(true);
    try {
      const r = await rpc<T>(fn, JSON.parse(key));
      if (so !== lan.current) return;
      setData(r);
      setCua(`${fn}|${key}`);
      setError(null);
    } catch (e) {
      if (so === lan.current) setError((e as Error).message);
    } finally {
      if (so === lan.current) setLoading(false);
    }
  }, [fn, key]);
  useEffect(() => {
    reload();
  }, [reload]);
  // moi = dữ liệu đúng với tham số hiện tại (không phải của lần chọn trước)
  return { data, error, loading, reload, setError, moi: cua === `${fn}|${key}` };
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

export const CAU_PHAP_NHAN = 'NM chỉ đứng pháp nhân, không sản xuất';
/** Nhãn nhỏ cạnh PO mà nhà máy đầu mối không sản xuất */
export const NhanPhapNhan = () => (
  <span title={CAU_PHAP_NHAN} className="inline-block px-1.5 py-0.5 rounded border border-slate-300 bg-slate-50 text-[9px] font-bold text-slate-500">
    Chỉ đứng pháp nhân
  </span>
);

/** LSX của PO "chỉ đứng pháp nhân": chờ IO trọn gói của nhà máy pháp nhân (tới khi có phân hệ IO) */
export const NhanChoIo = ({ tu }: { tu: string }) => <StatusChip tone="cam">Chờ IO từ {tu}</StatusChip>;
