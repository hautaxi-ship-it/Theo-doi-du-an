'use client';

import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Loader2, Printer, RefreshCw, Search, X } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { useAuth } from '@/context/AuthContext';
import { NhanChoIo } from '@/components/don-hang/common';
import { InNhan } from '@/components/lenh/InNhan';
import { TtChip } from '@/components/ke-hoach/common';
import type { LabelCfgRaw, LabelItem } from '@/lib/qr-label';
import {
  DataPage,
  DataRow,
  LSX_KIND_LABEL,
  LSX_SRC_LABEL,
  LsxInTt,
  LsxPlanRow,
  LsxSrc,
  STEP_STATUS_LABEL,
  StepStatus,
} from '@/types';
import { Badge, Card, Empty, ErrorBox, Loading, PageHeader, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { cn } from '@/lib/utils';

const PAGE = 100;

const STEP_CLS: Record<StepStatus, string> = {
  todo: 'bg-slate-100 text-slate-500 border-slate-200',
  doing: 'bg-amber-50 text-amber-800 border-amber-200',
  late: 'bg-rose-50 text-rose-700 border-rose-200',
  done: 'bg-emerald-50 text-emerald-700 border-emerald-200',
};
const KIND_CLS: Record<string, string> = {
  L: 'bg-blue-50 text-blue-700',
  M: 'bg-purple-50 text-purple-700',
  F: 'bg-rose-50 text-rose-700',
};

type QField = 'lsx' | 'name' | 'item';
const QF_LABEL: Record<QField, string> = { lsx: 'LSX / PO', name: 'Tên chi tiết', item: 'Mã chi tiết' };

interface Filters {
  q: string;
  qf: QField[];
  stage: string;
  st: '' | StepStatus;
  sort: string;
  lsx: string[];
}

const th = 'px-3 py-2 text-left text-[10px] font-bold text-slate-500 uppercase tracking-wider bg-slate-50 border-b border-slate-200 whitespace-nowrap';
const td = 'px-3 py-2 text-xs text-slate-700 border-b border-slate-100 align-top';

const SRC_CLS: Record<LsxSrc, string> = {
  PO: 'bg-emerald-50 text-emerald-700',
  PHIEU: 'bg-amber-50 text-amber-700',
  BLD: 'bg-indigo-50 text-indigo-700',
  DU_BAO: 'bg-slate-100 text-slate-700',
};

/** Cột "Nguồn" (0027): nguồn phát sinh và chi tiết của nguồn — chỉ xem */
function NguonCell({ p }: { p: LsxPlanRow }) {
  const src = p.src || 'PO';
  let detail: React.ReactNode = null;
  if (src === 'PHIEU') {
    detail = (
      <>
        Phiếu <span className="font-semibold">{p.req_no}</span>
        <div>
          Duyệt: {p.req_approver}
          {p.req_date ? ` · ${fmtDate(p.req_date)}` : ''}
        </div>
      </>
    );
  } else if (src === 'BLD') {
    detail = (
      <>
        <div className="max-w-[260px]">{p.purpose}</div>
        {p.approved_name && <div>Duyệt bởi: {p.approved_name}</div>}
      </>
    );
  }
  return (
    <div className="space-y-0.5">
      <Badge className={SRC_CLS[src]}>{LSX_SRC_LABEL[src]}</Badge>
      {detail && <div className="text-[10px] text-slate-500 leading-snug">{detail}</div>}
      {p.kind === 'F' && <div className="text-[10px] text-slate-400">lấy theo LSX gốc</div>}
    </div>
  );
}

/** Cột PO (0060): LSX gom / theo dự báo ghi đúng loại; rê chuột hoặc bấm để xem danh sách PO */
function OPo({ x }: { x: Pick<LsxInTt, 'po_nhan' | 'pos'> }) {
  const [mo, setMo] = useState(false);
  const gom = x.pos.length > 1 || (x.pos.length === 1 && x.po_nhan !== x.pos[0]);
  if (!gom) return <span>{x.po_nhan}</span>;
  return (
    <div>
      <button
        type="button"
        aria-expanded={mo}
        title={x.pos.join('\n')}
        onClick={(e) => {
          e.stopPropagation();
          setMo((v) => !v);
        }}
        className="font-semibold text-blue-700 underline decoration-dotted underline-offset-2 whitespace-nowrap"
      >
        {x.po_nhan}
      </button>
      {mo && (
        <ul className="mt-0.5 text-[10px] text-slate-600">
          {x.pos.map((p) => (
            <li key={p} className="whitespace-nowrap">{p}</li>
          ))}
        </ul>
      )}
    </div>
  );
}

function buildFilter(f: Filters): Record<string, unknown> {
  const o: Record<string, unknown> = {};
  if (f.q.trim()) {
    o.q = f.q.trim();
    if (f.qf.length) o.qf = f.qf;
  }
  if (f.stage) o.stage = f.stage;
  if (f.st) o.st = f.st;
  if (f.sort) o.sort = f.sort;
  if (f.lsx.length) o.f_lsx = f.lsx;
  return o;
}

export function LenhView() {
  const { boot, can, isAdmin } = useAuth();
  const duocIn = can('data.qr');
  const stages = boot?.stages || [];

  // --- Danh sách LSX ---
  const [plans, setPlans] = useState<LsxPlanRow[] | null>(null);
  const [planQ, setPlanQ] = useState('');
  const [planErr, setPlanErr] = useState<string | null>(null);
  const [planLoading, setPlanLoading] = useState(false);

  const loadPlans = useCallback(async (q: string) => {
    setPlanLoading(true);
    setPlanErr(null);
    try {
      setPlans(await rpc<LsxPlanRow[]>('lsx_plan_list', { p_q: q || null, p_limit: 200 }));
    } catch (e) {
      setPlanErr((e as Error).message);
    } finally {
      setPlanLoading(false);
    }
  }, []);

  useEffect(() => {
    const t = setTimeout(() => void loadPlans(planQ), 300);
    return () => clearTimeout(t);
  }, [planQ, loadPlans]);

  // --- Danh sách chi tiết (data_page) ---
  const [f, setF] = useState<Filters>({ q: '', qf: [], stage: '', st: '', sort: '', lsx: [] });
  const [qInput, setQInput] = useState('');
  const [rows, setRows] = useState<DataRow[]>([]);
  const [meta, setMeta] = useState<Pick<DataPage, 'total' | 'facets' | 'next'> | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const [loadingMore, setLoadingMore] = useState(false);
  const reqId = useRef(0);

  // Liên kết từ trang khác: ?lsx=<mã> lọc sẵn chi tiết của LSX đó
  useEffect(() => {
    const lsx = new URLSearchParams(window.location.search).get('lsx');
    if (lsx) setF((o) => ({ ...o, lsx: [lsx] }));
  }, []);

  useEffect(() => {
    const t = setTimeout(() => setF((o) => (o.q === qInput ? o : { ...o, q: qInput })), 350);
    return () => clearTimeout(t);
  }, [qInput]);

  const load = useCallback(async (filters: Filters) => {
    const id = ++reqId.current;
    setLoading(true);
    setErr(null);
    try {
      const r = await rpc<DataPage>('data_page', { p_f: buildFilter(filters), p_after: null, p_limit: PAGE });
      if (id !== reqId.current) return;
      setRows(r.rows || []);
      setMeta({ total: r.total, facets: r.facets, next: r.next });
    } catch (e) {
      if (id === reqId.current) {
        setErr((e as Error).message);
        setRows([]);
        setMeta(null);
      }
    } finally {
      if (id === reqId.current) setLoading(false);
    }
  }, []);

  useEffect(() => {
    void load(f);
  }, [f, load]);

  const loadMore = async () => {
    if (!meta?.next) return;
    const id = reqId.current;
    setLoadingMore(true);
    try {
      const r = await rpc<DataPage>('data_page', { p_f: buildFilter(f), p_after: meta.next, p_limit: PAGE });
      if (id !== reqId.current) return;
      setRows((o) => [...o, ...(r.rows || [])]);
      setMeta((m) => (m ? { ...m, next: r.next } : m));
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setLoadingMore(false);
    }
  };

  // trạng thái, cột PO, lý do chặn in của các LSX có chi tiết đang hiện
  const [tt, setTt] = useState<Record<string, LsxInTt>>({});
  const layTt = useCallback(async (codes: string[]) => {
    if (!codes.length) return {};
    const r = await rpc<Record<string, LsxInTt>>('lsx_in_tt', { p_codes: codes });
    setTt((o) => ({ ...o, ...r }));
    return r;
  }, []);
  useEffect(() => {
    layTt(Array.from(new Set(rows.map((r) => r.lsx)))).catch((e) => setErr((e as Error).message));
  }, [rows, layTt]);
  const inDuoc = (r: DataRow) => !!tt[r.lsx] && !tt[r.lsx].chan;
  const [boQua, setBoQua] = useState(0);

  // --- In nhãn QR: chi tiết đã chọn giữ nguyên khi đổi bộ lọc ---
  const [chon, setChon] = useState<Map<string, DataRow>>(new Map());
  const [moIn, setMoIn] = useState(false);
  const [dangChon, setDangChon] = useState(false);
  const [cfgNhan, setCfgNhan] = useState<LabelCfgRaw>();
  const nhan = useMemo<LabelItem[]>(
    () => Array.from(chon.values()).map((r) => ({ ...(r as unknown as LabelItem), po: r.po || tt[r.lsx]?.po_nhan || '', rem: r.lbl_qty, steps: (r.steps || []).map((x) => x.stage) })),
    [chon, tt],
  );
  const doiChon = (ds: DataRow[], them: boolean) =>
    setChon((o) => {
      const m = new Map(o);
      ds.forEach((r) => (them ? m.set(r.id, r) : m.delete(r.id)));
      return m;
    });
  const chonHetLoc = async () => {
    setDangChon(true);
    try {
      const r = await rpc<DataPage>('data_page', { p_f: buildFilter(f), p_after: null, p_limit: 1000 });
      const ds = r.rows || [];
      const info = await layTt(Array.from(new Set(ds.map((x) => x.lsx))));
      const duoc = ds.filter((x) => info[x.lsx] && !info[x.lsx].chan);
      doiChon(duoc, true);
      setBoQua(ds.length - duoc.length);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setDangChon(false);
    }
  };
  const rowsIn = rows.filter(inDuoc);
  const hetTrang = rowsIn.length > 0 && rowsIn.every((r) => chon.has(r.id));
  const lyDoChan = Array.from(new Set(rows.map((r) => tt[r.lsx]?.chan).filter(Boolean))) as string[];

  const toggleLsx = (code: string) => setF((o) => ({ ...o, lsx: o.lsx.includes(code) ? o.lsx.filter((x) => x !== code) : [...o.lsx, code] }));
  const planMap = useMemo(() => new Map((plans || []).map((p) => [p.code, p])), [plans]);
  const st = meta?.facets?.st;

  return (
    <div className="space-y-4">
      <PageHeader
        title="Lệnh & In QR"
        subtitle="Danh sách lệnh sản xuất, chi tiết theo công đoạn và in nhãn QR chi tiết."
        actions={
          <button
            type="button"
            className={btnSecondary}
            onClick={() => {
              void loadPlans(planQ);
              void load(f);
            }}
          >
            <RefreshCw className={cn('w-3.5 h-3.5', (loading || planLoading) && 'animate-spin')} /> Tải lại
          </button>
        }
      />

      {/* LSX */}
      <Card className="overflow-hidden">
        <div className="flex flex-wrap items-center justify-between gap-2 px-4 py-3 border-b border-slate-100">
          <div className="text-xs font-bold text-slate-800">
            Lệnh sản xuất (LSX) <span className="text-slate-400 font-normal">· bấm một dòng để lọc chi tiết bên dưới</span>
          </div>
          <div className="relative w-72">
            <Search className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 top-1/2 -translate-y-1/2" />
            <input value={planQ} onChange={(e) => setPlanQ(e.target.value)} placeholder="Tìm mã LSX, PO, số phiếu, mục đích, đơn hàng…" className={cn(inputCls, 'pl-8')} />
          </div>
        </div>
        <ErrorBox message={planErr} />
        <div className="overflow-x-auto max-h-72 overflow-y-auto">
          <table className="w-full">
            <thead className="sticky top-0">
              <tr>
                <th className={th}>Mã LSX</th>
                <th className={th}>Loại</th>
                <th className={th}>Nguồn</th>
                <th className={th}>PO</th>
                <th className={th}>Đơn hàng</th>
                <th className={th}>LSX gốc</th>
                <th className={th}>Số chi tiết</th>
                <th className={th}>Tiến độ</th>
                <th className={th}>Trạng thái</th>
                <th className={th}>Người tạo</th>
              </tr>
            </thead>
            <tbody>
              {(plans || []).map((p) => {
                const sel = f.lsx.includes(p.code);
                return (
                  <tr key={p.code} onClick={() => toggleLsx(p.code)} className={cn('cursor-pointer hover:bg-blue-50/40', sel && 'bg-blue-50')}>
                    <td className={cn(td, 'font-mono font-bold text-slate-900 whitespace-nowrap')}>
                    {p.code}
                    {p.cho_io && (
                      <div className="font-sans mt-0.5">
                        <NhanChoIo tu={p.cho_io} />
                      </div>
                    )}
                  </td>
                    <td className={td}>
                      <Badge className={KIND_CLS[p.kind]}>{LSX_KIND_LABEL[p.kind]}</Badge>
                    </td>
                    <td className={td}>
                      <NguonCell p={p} />
                    </td>
                    <td className={cn(td, 'whitespace-nowrap')}>
                      <OPo x={p} />
                      {p.src !== 'PO' && p.src !== 'DU_BAO' && p.po && <div className="text-[10px] text-slate-500">PO bổ sung</div>}
                    </td>
                    <td className={td}>{p.order_name || '—'}</td>
                    <td className={cn(td, 'font-mono text-[11px]')}>{p.origin_code || '—'}</td>
                    <td className={td}>{p.n_items}</td>
                    <td className={td}>{p.pct === null || p.pct === undefined ? '—' : `${p.pct}%`}</td>
                    <td className={td}>
                      <TtChip tt={p.tt} />
                      {p.sx_truoc && p.tt !== 'PHAT_HANH' && p.tt !== 'DANG_SX' && <div className="text-[10px] text-slate-500">Cho sản xuất trước</div>}
                    </td>
                    <td className={cn(td, 'whitespace-nowrap')}>{p.created_name || '—'}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
          {plans && plans.length === 0 && <Empty text="Chưa có LSX nào theo mã mới." />}
          {!plans && planLoading && <Loading />}
        </div>
      </Card>

      {/* Chi tiết */}
      <Card className="overflow-hidden">
        <div className="p-3 border-b border-slate-100 space-y-2.5">
          <div className="flex flex-wrap gap-2 items-center">
            <div className="relative flex-1 min-w-[220px] max-w-md">
              <Search className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 top-1/2 -translate-y-1/2" />
              <input
                value={qInput}
                onChange={(e) => setQInput(e.target.value)}
                placeholder="Tìm chi tiết… (nhiều từ khóa cách nhau bằng dấu phẩy)"
                className={cn(inputCls, 'pl-8')}
              />
            </div>
            <div className="flex items-center gap-2 text-[11px] text-slate-600">
              {(Object.keys(QF_LABEL) as QField[]).map((k) => (
                <label key={k} className="inline-flex items-center gap-1 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={f.qf.includes(k)}
                    onChange={() => setF((o) => ({ ...o, qf: o.qf.includes(k) ? o.qf.filter((x) => x !== k) : [...o.qf, k] }))}
                  />
                  {QF_LABEL[k]}
                </label>
              ))}
            </div>
            <select value={f.stage} onChange={(e) => setF((o) => ({ ...o, stage: e.target.value }))} className={cn(inputCls, 'w-52')}>
              <option value="">Tất cả công đoạn</option>
              {stages.map((s) => (
                <option key={s.name} value={s.name}>
                  {s.name}
                </option>
              ))}
            </select>
            <select value={f.sort} onChange={(e) => setF((o) => ({ ...o, sort: e.target.value }))} className={cn(inputCls, 'w-44')}>
              <option value="">Sắp xếp mặc định</option>
              <option value="item_asc">Mã chi tiết A→Z</option>
              <option value="item_desc">Mã chi tiết Z→A</option>
              <option value="imp_desc">Nhập mới nhất</option>
              <option value="imp_asc">Nhập cũ nhất</option>
            </select>
          </div>
          <div className="flex flex-wrap gap-1.5 items-center">
            <button
              type="button"
              onClick={() => setF((o) => ({ ...o, st: '' }))}
              className={cn('px-2.5 py-1 rounded-full border text-[11px] font-bold', !f.st ? 'bg-blue-600 text-white border-blue-600' : 'bg-white text-slate-600 border-slate-200')}
            >
              Tất cả
            </button>
            {(Object.keys(STEP_STATUS_LABEL) as StepStatus[]).map((k) => (
              <button
                key={k}
                type="button"
                onClick={() => setF((o) => ({ ...o, st: o.st === k ? '' : k }))}
                className={cn('px-2.5 py-1 rounded-full border text-[11px] font-bold', f.st === k ? 'ring-2 ring-offset-1 ring-blue-400' : '', STEP_CLS[k])}
              >
                {STEP_STATUS_LABEL[k]} {st ? `· ${fmtNum(st[k])}` : ''}
              </button>
            ))}
            {f.lsx.map((c) => (
              <span key={c} className="inline-flex items-center gap-1 pl-2 pr-1 py-0.5 rounded-full bg-blue-100 text-blue-800 text-[11px] font-mono font-bold">
                {c}
                <button type="button" onClick={() => toggleLsx(c)} className="p-0.5 hover:text-blue-950" aria-label="Bỏ lọc LSX">
                  <X className="w-3 h-3" />
                </button>
              </span>
            ))}
            <span className="ml-auto text-[11px] text-slate-500">
              {meta ? `${fmtNum(meta.total)} chi tiết` : ''}
              {f.stage ? ` · trạng thái tính tại công đoạn "${f.stage}"` : ''}
            </span>
          </div>
        </div>
        {duocIn && (
          <div className="flex flex-wrap items-center gap-2 px-3 py-2 border-b border-slate-100 bg-slate-50">
            <span className="text-xs text-slate-600">
              Đã chọn <b className="text-slate-900">{fmtNum(chon.size)}</b> chi tiết để in nhãn
            </span>
            {meta && meta.total > 0 && (
              <button type="button" className={btnSecondary} disabled={dangChon} onClick={() => void chonHetLoc()}>
                {dangChon && <Loader2 className="w-3.5 h-3.5 animate-spin" />}
                {meta.total > 1000 ? 'Chọn 1.000 chi tiết đầu đang lọc' : `Chọn cả ${fmtNum(meta.total)} chi tiết đang lọc`}
              </button>
            )}
            {chon.size > 0 && (
              <button type="button" className={btnSecondary} onClick={() => {
                setChon(new Map());
                setBoQua(0);
              }}>
                Bỏ chọn
              </button>
            )}
            {boQua > 0 && <span className="text-[11px] text-amber-800">Bỏ qua {fmtNum(boQua)} chi tiết của LSX chưa phát hành</span>}
            <button type="button" className={cn(btnPrimary, 'ml-auto')} disabled={!chon.size} onClick={() => setMoIn(true)}>
              <Printer className="w-3.5 h-3.5" /> In nhãn QR
            </button>
          </div>
        )}
        {duocIn && lyDoChan.length > 0 && (
          <div className="px-3 py-2 text-[11px] text-amber-800 bg-amber-50 border-b border-amber-200">
            Không in được nhãn: {lyDoChan.slice(0, 3).join(' · ')}
            {lyDoChan.length > 3 ? ` · và ${lyDoChan.length - 3} LSX khác` : ''}
          </div>
        )}
        <ErrorBox message={err} />
        <div className="overflow-x-auto">
          <table className="w-full">
            <thead>
              <tr>
                {duocIn && (
                  <th className={th}>
                    <input type="checkbox" aria-label="Chọn các chi tiết đang hiện" checked={hetTrang} disabled={!rowsIn.length} onChange={() => doiChon(rowsIn, !hetTrang)} />
                  </th>
                )}
                <th className={th}>LSX</th>
                <th className={th}>Mục</th>
                <th className={th}>Mã chi tiết</th>
                <th className={th}>Tên chi tiết</th>
                <th className={th}>SL</th>
                <th className={th}>Còn lại</th>
                <th className={th}>KL (kg)</th>
                <th className={th}>Ngày giao</th>
                <th className={th}>Trình tự công đoạn</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => {
                const p = planMap.get(r.lsx);
                return (
                  <tr key={r.id} className={cn('hover:bg-slate-50/60', chon.has(r.id) && 'bg-blue-50')}>
                    {duocIn && (
                      <td className={td}>
                        <input type="checkbox" aria-label={`Chọn ${r.part_code}`} checked={chon.has(r.id)} disabled={!inDuoc(r)} title={tt[r.lsx]?.chan || undefined} onChange={() => doiChon([r], !chon.has(r.id))} />
                      </td>
                    )}
                    <td className={cn(td, 'whitespace-nowrap')}>
                      <div className="font-mono font-bold text-slate-900">{r.lsx}</div>
                      <div className="text-[10px] text-slate-400">
                        {tt[r.lsx]?.po_nhan || r.po}
                        {p ? ` · ${LSX_KIND_LABEL[p.kind]}` : ''}
                      </div>
                      {tt[r.lsx] && <div className="mt-0.5"><TtChip tt={tt[r.lsx].tt} /></div>}
                    </td>
                    <td className={td}>{r.item_no}</td>
                    <td className={cn(td, 'font-semibold whitespace-nowrap')}>{r.part_code}</td>
                    <td className={td}>{r.part_name || '—'}</td>
                    <td className={cn(td, 'text-right')}>{fmtNum(r.qty)}</td>
                    <td className={cn(td, 'text-right')}>{fmtNum(r.rem)}</td>
                    <td className={cn(td, 'text-right')}>{fmtNum(r.kl_dh, 1)}</td>
                    <td className={cn(td, 'whitespace-nowrap')}>{fmtDate(r.delivery_date)}</td>
                    <td className={td}>
                      <div className="flex flex-wrap items-center gap-1">
                        {(r.steps || []).map((s, i) => (
                          <React.Fragment key={`${s.stage}-${s.k}`}>
                            {i > 0 && <span className="text-slate-300 text-[10px]">→</span>}
                            <span
                              className={cn('px-1.5 py-0.5 rounded border text-[10px] font-semibold whitespace-nowrap', STEP_CLS[s.status])}
                              title={`${s.stage}: ${STEP_STATUS_LABEL[s.status]} · đã làm ${fmtNum(s.cum)}/${fmtNum(r.qty)} · hạn ${fmtDate(s.due)}`}
                            >
                              {s.stage}
                              {s.visit > 1 ? ` (lần ${s.visit})` : ''} · {fmtNum(s.cum)}
                            </span>
                          </React.Fragment>
                        ))}
                      </div>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
          {loading && <Loading />}
          {!loading && rows.length === 0 && !err && <Empty text="Không có chi tiết phù hợp bộ lọc." />}
        </div>
        {meta?.next && !loading && (
          <div className="p-3 border-t border-slate-100 flex justify-center">
            <button type="button" onClick={() => void loadMore()} disabled={loadingMore} className={btnSecondary}>
              {loadingMore && <Loader2 className="w-3.5 h-3.5 animate-spin" />}
              Tải thêm (đang hiện {fmtNum(rows.length)} / {fmtNum(meta.total)})
            </button>
          </div>
        )}
      </Card>
      {moIn && nhan.length > 0 && (
        <div>
          <InNhan items={nhan} cfgLuu={cfgNhan ?? boot?.settings?.label} isAdmin={isAdmin} onSaved={setCfgNhan} onClose={() => setMoIn(false)} />
        </div>
      )}
    </div>
  );
}
