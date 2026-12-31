'use client';

// Gantt: theo PO → LSX → đợt · theo LSX → hạng mục → công đoạn · theo nhà máy → công đoạn. Kéo thanh (hoặc mép phải) để đổi ngày:
// không trễ hạn giao PO thì lưu luôn; trễ thì thành đề nghị đổi hạn, thanh đề nghị hiện nét đứt.
import React, { useEffect, useMemo, useRef, useState } from 'react';
import { ChevronDown, ChevronLeft, ChevronRight } from 'lucide-react';
import { Card, EmptyState, PageHeader, ScopeSwitcher, Skeleton, usePhamVi } from '@/components/chung';
import { ErrorBox, SuccessBox, btnSecondary, fmtDate, inputCls } from '@/components/common/ui';
import { useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import { Lsx, trangLsx, useCham } from './common';
import { KhGanttGd } from './KhGanttGd';
import { useAuth } from '@/context/AuthContext';

interface GLsx extends Lsx {
  dots: { no: number; qty: number | null; start_date: string; due_date: string; lines: { line_id: number; qty: number }[] }[];
  stages: { line_id: number; stage: string; start_date: string; end_date: string; manual: boolean; plant: string | null; workshop: string | null; pct: number }[];
  cho: { target: string; start: string; end: string }[];
}
interface GData {
  today: string;
  can_keo: boolean;
  tong: number;
  co: number;
  lsx: GLsx[];
}
interface Thanh {
  code: string;
  target: string;
  start: string;
  end: string;
  mau: string;
  title: string;
  keo: boolean;
  cho?: boolean;
}
interface Dong {
  id: string;
  cap: number;
  nhan: string;
  phu?: string;
  href?: string;
  mo?: boolean;
  thanh: Thanh[];
}
type Che = 'gd' | 'po' | 'lsx' | 'xuong';
type Zoom = 'ngay' | 'tuan' | 'thang';
const PX: Record<Zoom, number> = { ngay: 28, tuan: 9, thang: 3 };
const NGAY = 86400000;
const so = (d: string) => Math.round(Date.parse(d) / NGAY);
const chu = (n: number) => new Date(n * NGAY).toISOString().slice(0, 10);

/** Màu theo trạng thái trễ (docs/chuan-giao-dien.md): xanh lá xong, cam nguy cơ, đỏ trễ, xám dừng; hạng mục tô theo cảnh báo riêng */
const mauTre = (x: Lsx, delay = x.delay) =>
  x.tt === 'DUNG' ? 'bg-slate-500' : x.tt === 'HOAN_THANH' || delay === 'HOAN_THANH' ? 'bg-emerald-600' : delay === 'TRE' ? 'bg-rose-600' : delay === 'NGUY_CO' ? 'bg-amber-500' : x.duyet === 'PHAT_HANH' ? 'bg-blue-600' : 'bg-slate-400';

function thanhCua(x: GLsx, target: string, start: string, end: string, title: string, keo: boolean, mau = mauTre(x)): Thanh[] {
  const t: Thanh = { code: x.code, target, start, end, mau, title: `${title}: ${fmtDate(start)} – ${fmtDate(end)}`, keo: keo && x.tt !== 'HOAN_THANH' && x.duyet !== 'CHO_DUYET' };
  const cho = x.cho.find((c) => c.target === target);
  return cho ? [t, { ...t, start: cho.start, end: cho.end, cho: true, keo: false, title: `Đề nghị đổi hạn chờ duyệt: ${fmtDate(cho.start)} – ${fmtDate(cho.end)}` }] : [t];
}

const tenHm = (x: GLsx, line: number) => (!x.gom && x.hm.length > 1 ? x.hm.find((h) => h.line_id === line)?.name : undefined);
const mauCd = (x: GLsx, line: number) => mauTre(x, x.hm.find((h) => h.line_id === line)?.delay ?? x.delay);

function dungDong(ds: GLsx[], che: Che, dong: Set<string>, keo: boolean, pvNm: string): Dong[] {
  const out: Dong[] = [];
  const dongLsx = (x: GLsx, cap: number) => ({
    id: `${che}:${x.code}`,
    cap,
    nhan: x.code,
    phu: x.kind === 'F' ? `Ưu tiên · ${x.order_name}` : x.order_name,
    href: trangLsx(x.code),
    thanh: thanhCua(x, 'LSX', x.start_date!, x.due_date!, x.code, keo),
  });
  if (che === 'xuong') {
    const nhom = new Map<string, Map<string, { x: GLsx; s: GLsx['stages'][number] }[]>>();
    for (const x of ds)
      for (const s of x.stages) {
        if (pvNm && s.plant !== pvNm) continue;
        const nm = s.plant || 'Bên ngoài';
        if (!nhom.has(nm)) nhom.set(nm, new Map());
        const m = nhom.get(nm)!;
        m.set(s.stage, [...(m.get(s.stage) || []), { x, s }]);
      }
    for (const [nm, m] of Array.from(nhom).sort(([a], [b]) => a.localeCompare(b))) {
      const id = `x:${nm}`;
      const mo = !dong.has(id);
      out.push({ id, cap: 0, nhan: nm, phu: `${m.size} công đoạn`, mo, thanh: [] });
      if (!mo) continue;
      for (const [stage, list] of Array.from(m).sort(([a], [b]) => a.localeCompare(b, 'vi'))) {
        const sid = `${id}:${stage}`;
        const mo2 = !dong.has(sid);
        out.push({ id: sid, cap: 1, nhan: stage, phu: `${list.length} LSX`, mo: mo2, thanh: [] });
        if (mo2) for (const { x, s } of list) out.push({ id: `${sid}:${x.code}:${s.line_id}`, cap: 2, nhan: x.code, phu: tenHm(x, s.line_id) || x.order_name, href: trangLsx(x.code), thanh: thanhCua(x, `CD:${s.line_id}:${stage}`, s.start_date, s.end_date, `${x.code} · ${stage}`, keo, mauCd(x, s.line_id)) });
      }
    }
    return out;
  }
  if (che === 'lsx') {
    const congDoan = (x: GLsx, line: number, cap: number, goc: string) => {
      for (const s of x.stages.filter((z) => line < 0 || z.line_id === line))
        out.push({ id: `${goc}:${s.line_id}:${s.stage}`, cap, nhan: s.stage, phu: `${s.plant || 'Bên ngoài'} · ${Math.round(s.pct)}%`, thanh: thanhCua(x, `CD:${s.line_id}:${s.stage}`, s.start_date, s.end_date, `${x.code} · ${s.stage}`, keo, mauCd(x, s.line_id)) });
    };
    for (const x of ds) {
      const d = dongLsx(x, 0);
      const nhieu = !x.gom && x.hm.length > 1;
      const mo = nhieu || x.stages.length ? !dong.has(d.id) : undefined;
      out.push({ ...d, mo });
      if (!mo) continue;
      if (!nhieu) {
        congDoan(x, -1, 1, d.id);
        continue;
      }
      // LSX → hạng mục → công đoạn
      for (const h of x.hm) {
        const id = `${d.id}:h${h.line_id}`;
        const bd = x.stages.filter((s) => s.line_id === h.line_id).map((s) => s.start_date).sort()[0] || x.start_date!;
        const moHm = x.stages.some((s) => s.line_id === h.line_id) ? !dong.has(id) : undefined;
        out.push({
          id,
          cap: 1,
          nhan: h.name,
          phu: `${h.qty} ${h.unit} · ${Math.round(h.pct)}% · hạn ${fmtDate(h.due)}`,
          mo: moHm,
          thanh: thanhCua(x, `HM:${h.line_id}`, bd < h.due ? bd : h.due, h.due, `${x.code} · ${h.name}`, keo, mauTre(x, h.delay)),
        });
        if (moHm) congDoan(x, h.line_id, 2, id);
      }
    }
    return out;
  }
  const theoPo = new Map<string, GLsx[]>();
  const khoaPo = (x: GLsx) => (x.gom ? `Gom PO · ${x.sp_code} · ${x.customer}` : x.po || 'Chưa có PO');
  for (const x of ds) theoPo.set(khoaPo(x), [...(theoPo.get(khoaPo(x)) || []), x]);
  for (const [po, list] of Array.from(theoPo)) {
    const id = `p:${po}`;
    const mo = !dong.has(id);
    const han = list.map((x) => x.han_po).filter(Boolean).sort()[0];
    out.push({ id, cap: 0, nhan: po, phu: [list[0].customer, han && `hạn giao ${fmtDate(han)}`].filter(Boolean).join(' · '), mo, thanh: [] });
    if (!mo) continue;
    for (const x of list) {
      const d = dongLsx(x, 1);
      const mo2 = x.dots.length ? !dong.has(d.id) : undefined;
      out.push({ ...d, mo: mo2 });
      if (mo2)
        for (const t of x.dots)
          out.push({
            id: `${d.id}:${t.no}`,
            cap: 2,
            nhan: `Đợt ${t.no}`,
            phu: x.hm.length > 1 ? t.lines.map((k) => `${x.gom ? x.hm.find((h) => h.line_id === k.line_id)?.po_no : tenHm(x, k.line_id)}: ${k.qty}`).join(' · ') : `SL ${t.qty}`,
            thanh: thanhCua(x, `DOT:${t.no}`, t.start_date, t.due_date, `${x.code} · đợt ${t.no}`, keo),
          });
    }
  }
  return out;
}

export function GanttView() {
  const pv = usePhamVi();
  const { can } = useAuth();
  const coKh = can('kh.xem');
  const [che, setChe] = useState<Che>(coKh ? 'gd' : 'po');
  const [zoom, setZoom] = useState<Zoom>('tuan');
  const [q, setQ] = useState('');
  const [trang, setTrang] = useState(0);
  const tim = useCham(q.trim());
  // mỗi trang 50 LSX; lọc ở máy chủ. Xem theo nhà máy thì lọc công đoạn, không lọc LSX đầu mối
  const loc = { che, q: tim, nm: che === 'xuong' ? '' : pv.nm };
  const khoa = JSON.stringify(loc);
  const [khoaCu, setKhoaCu] = useState(khoa);
  if (khoa !== khoaCu) {
    setKhoaCu(khoa);
    setTrang(0);
  }
  const { data, error, reload, setError, loading } = useRpc<GData>(che === 'gd' ? null : 'lsx_gantt', { p: { ...loc, trang: khoa !== khoaCu ? 0 : trang } });
  const [dong, setDong] = useState<Set<string>>(new Set());
  const [keo, setKeo] = useState<{ key: string; d: number; mep: boolean } | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const goc = useRef(0);
  const px = PX[zoom];

  const ds = useMemo(() => data?.lsx || [], [data]);
  const soTrang = data ? Math.max(1, Math.ceil(data.tong / data.co)) : 1;
  const rows = useMemo(() => dungDong(ds, che, dong, !!data?.can_keo, pv.nm), [ds, che, dong, data?.can_keo, pv.nm]);

  const today = data ? so(data.today) : 0;
  const moc = ds.flatMap((x) => [so(x.start_date!), so(x.due_date!), ...x.cho.map((c) => so(c.end))]);
  const dau = Math.min(today, ...moc) - 7;
  const cuoi = Math.max(today, ...moc) + 21;
  const rong = (cuoi - dau) * px;
  // vạch đầu thang: tháng, và ngày / tuần theo mức phóng
  const thangs: { n: number; l: string }[] = [];
  const vach: { n: number; l: string }[] = [];
  for (let n = dau; n < cuoi; n++) {
    const s = chu(n);
    if (s.endsWith('-01') || n === dau) thangs.push({ n, l: `${s.slice(5, 7)}/${s.slice(0, 4)}` });
    if (zoom === 'ngay' || (zoom === 'tuan' && new Date(n * NGAY).getUTCDay() === 1)) vach.push({ n, l: s.slice(8, 10) });
  }

  // mở ra / đổi mức phóng thì cuộn tới quanh hôm nay
  const khung = useRef<HTMLDivElement>(null);
  const coDong = rows.length > 0;
  useEffect(() => {
    if (khung.current && today) khung.current.scrollLeft = Math.max(0, (today - dau - (zoom === 'ngay' ? 5 : zoom === 'tuan' ? 14 : 45)) * px);
  }, [zoom, che, coDong, trang]); // eslint-disable-line react-hooks/exhaustive-deps

  const gui = async (t: Thanh, d: number, mep: boolean) => {
    if (!d) return;
    const start = mep ? t.start : chu(so(t.start) + d);
    const end = chu(Math.max(so(start), so(t.end) + d));
    try {
      const r = await rpc<{ cho_duyet: boolean; han_po?: string }>('lsx_keo', { p_code: t.code, p_target: t.target, p_start: start, p_end: end });
      setOk(r.cho_duyet ? `Trễ hạn giao PO ${fmtDate(r.han_po)}: đã tạo đề nghị đổi hạn chờ TP kế hoạch duyệt.` : `Đã lưu ${t.code}: ${fmtDate(start)} – ${fmtDate(end)}.`);
      await reload();
    } catch (e) {
      setError((e as Error).message);
    }
  };

  const bat = (e: React.PointerEvent, key: string, mep: boolean) => {
    e.preventDefault();
    e.stopPropagation();
    (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
    goc.current = e.clientX;
    setKeo({ key, d: 0, mep });
  };
  const di = (e: React.PointerEvent) => keo && setKeo({ ...keo, d: Math.round((e.clientX - goc.current) / px) });
  const tha = (t: Thanh) => () => {
    if (!keo) return;
    const { d, mep } = keo;
    setKeo(null);
    gui(t, d, mep);
  };

  const nut = <T extends string>(gia: T, hien: T, set: (v: T) => void, l: string) => (
    <button type="button" key={gia} aria-pressed={hien === gia} onClick={() => set(gia)} className={cn('px-3 py-1.5 rounded-md text-xs font-bold', hien === gia ? 'bg-white text-slate-900 shadow-xs' : 'text-slate-600 hover:text-slate-900')}>
      {l}
    </button>
  );

  return (
    <>
      <ScopeSwitcher />
      <PageHeader title="Gantt" subtitle={che === 'gd' ? 'Chỉ xem. Ngày theo tab Kế hoạch của từng LSX; bấm mã LSX để sửa.' : data?.can_keo ? 'Kéo thanh để dời, kéo mép phải để đổi ngày kết thúc.' : 'Chỉ xem (cần quyền điều độ để kéo).'} />
      <ErrorBox message={error} onClose={() => setError(null)} />
      <SuccessBox message={ok} onClose={() => setOk(null)} />
      <div className="flex flex-wrap items-center gap-2 mb-2">
        <div className="inline-flex flex-wrap bg-slate-100 border border-slate-200 rounded-lg p-0.5">
          {coKh && nut('gd', che, setChe, 'LSX → giai đoạn')}
          {nut('po', che, setChe, 'PO → LSX → đợt')}
          {nut('lsx', che, setChe, 'LSX → hạng mục → công đoạn')}
          {nut('xuong', che, setChe, 'Theo nhà máy')}
        </div>
        <div className="inline-flex bg-slate-100 border border-slate-200 rounded-lg p-0.5">
          {nut('ngay', zoom, setZoom, 'Ngày')}
          {nut('tuan', zoom, setZoom, 'Tuần')}
          {nut('thang', zoom, setZoom, 'Tháng')}
        </div>
        <input className={cn(inputCls, 'w-44')} placeholder="Tìm LSX, PO…" value={q} onChange={(e) => setQ(e.target.value)} />
        {dong.size > 0 && (
          <button type="button" className={btnSecondary} onClick={() => setDong(new Set())}>
            Mở tất cả
          </button>
        )}
        {data && data.tong > data.co && (
          <div className="flex items-center gap-1.5 ml-auto text-[11px] text-slate-600">
            <span className="tabular-nums whitespace-nowrap">
              LSX {trang * data.co + 1}–{Math.min(data.tong, (trang + 1) * data.co)} / {data.tong}
            </span>
            <button type="button" className={btnSecondary} disabled={trang === 0 || loading} onClick={() => setTrang(trang - 1)} aria-label="Trang trước">
              <ChevronLeft className="w-3.5 h-3.5" />
            </button>
            <button type="button" className={btnSecondary} disabled={trang >= soTrang - 1 || loading} onClick={() => setTrang(trang + 1)} aria-label="Trang sau">
              <ChevronRight className="w-3.5 h-3.5" />
            </button>
          </div>
        )}
      </div>
      <div className={cn('flex-wrap gap-3 mb-2 text-[11px] text-slate-700', che === 'gd' ? 'hidden' : 'flex')}>
        {[
          ['bg-blue-600', 'Đúng tiến độ'],
          ['bg-amber-500', 'Nguy cơ trễ'],
          ['bg-rose-600', 'Trễ hạn'],
          ['bg-emerald-600', 'Hoàn thành'],
          ['bg-slate-400', 'Chưa phát hành'],
          ['bg-slate-500', 'Đang dừng'],
          ['border-2 border-dashed border-slate-600', 'Đề nghị chờ duyệt'],
        ].map(([c, l]) => (
          <span key={l} className="inline-flex items-center gap-1">
            <span className={cn('w-4 h-2.5 rounded-sm', c)} /> {l}
          </span>
        ))}
      </div>
      {che === 'gd' ? (
        <KhGanttGd px={px} q={q} trongPv={pv.trongPv} />
      ) : !data ? (
        <Skeleton />
      ) : !rows.length ? (
        <Card>
          <EmptyState text="Chưa có LSX nào có lịch" hint="Nhập ngày bắt đầu và hạn hoàn thành cho LSX." />
        </Card>
      ) : (
        <Card>
          <div ref={khung} className="overflow-auto max-h-[68vh] [--nhan:150px] sm:[--nhan:250px]">
            <div style={{ width: `calc(var(--nhan) + ${rong}px)` }}>
              <div className="flex sticky top-0 z-20 bg-slate-50 border-b border-slate-200">
                <div className="sticky left-0 z-10 bg-slate-50 border-r border-slate-200 px-2 py-2 text-[10px] font-bold uppercase text-slate-500 shrink-0 w-[var(--nhan)]">
                  {che === 'po' ? 'PO / LSX / đợt' : che === 'lsx' ? 'LSX / hạng mục / công đoạn' : 'Nhà máy / công đoạn / LSX'}
                </div>
                <div className="relative h-9" style={{ width: rong }}>
                  {thangs.map((t) => (
                    <span key={t.n} className="absolute top-0.5 text-[10px] font-bold text-slate-700 whitespace-nowrap border-l border-slate-300 pl-1" style={{ left: (t.n - dau) * px }}>
                      {t.l}
                    </span>
                  ))}
                  {vach.map((t) => (
                    <span key={t.n} className="absolute bottom-0.5 text-[10px] text-slate-500" style={{ left: (t.n - dau) * px + 2 }}>
                      {t.l}
                    </span>
                  ))}
                </div>
              </div>
              {rows.map((r) => (
                <div key={r.id} className="flex border-b border-slate-100 h-9">
                  <div className="sticky left-0 z-10 bg-white border-r border-slate-200 shrink-0 w-[var(--nhan)] flex items-center gap-1 pr-1 min-w-0" style={{ paddingLeft: 4 + r.cap * 12 }}>
                    {r.mo === undefined ? (
                      <span className="w-4 shrink-0" />
                    ) : (
                      <button
                        type="button"
                        className="w-4 shrink-0 text-slate-600"
                        aria-expanded={r.mo}
                        aria-label={`${r.mo ? 'Thu' : 'Mở'} ${r.nhan}`}
                        onClick={() => setDong((s) => (s.has(r.id) ? new Set(Array.from(s).filter((x) => x !== r.id)) : new Set(s).add(r.id)))}
                      >
                        {r.mo ? <ChevronDown className="w-3.5 h-3.5" /> : <ChevronRight className="w-3.5 h-3.5" />}
                      </button>
                    )}
                    <div className="min-w-0 leading-tight">
                      {r.href ? (
                        <a href={r.href} title={r.nhan} className="block truncate text-[11px] font-bold text-blue-700 hover:underline">
                          {r.nhan}
                        </a>
                      ) : (
                        <div title={r.nhan} className="truncate text-[11px] font-bold text-slate-800">
                          {r.nhan}
                        </div>
                      )}
                      {r.phu && (
                        <div title={r.phu} className="truncate text-[10px] text-slate-500">
                          {r.phu}
                        </div>
                      )}
                    </div>
                  </div>
                  <div className="relative" style={{ width: rong }}>
                    <span className="absolute inset-y-0 w-px bg-rose-500" style={{ left: (today - dau) * px }} title="Hôm nay" />
                    {r.thanh.map((t) => {
                      const key = `${r.id}|${t.target}`;
                      const k = !t.cho && keo?.key === key ? keo : null;
                      const a = so(t.start) + (k && !k.mep ? k.d : 0);
                      const b = Math.max(a, so(t.end) + (k ? k.d : 0));
                      return (
                        <div
                          key={t.cho ? 'cho' : 'chinh'}
                          title={k ? `${fmtDate(chu(a))} – ${fmtDate(chu(b))}` : t.title}
                          className={cn('absolute rounded', t.cho ? 'top-1 h-7 border-2 border-dashed border-slate-600 pointer-events-none' : cn('top-2 h-5', t.mau), t.keo && 'cursor-grab touch-none', k && 'ring-2 ring-blue-500 z-[5]')}
                          style={{ left: (a - dau) * px, width: Math.max((b - a + 1) * px, 4) }}
                          onPointerDown={t.keo ? (e) => bat(e, key, false) : undefined}
                          onPointerMove={t.keo ? di : undefined}
                          onPointerUp={t.keo ? tha(t) : undefined}
                          onPointerCancel={() => setKeo(null)}
                        >
                          {t.keo && (
                            <span
                              className="absolute right-0 top-0 h-full w-2 cursor-ew-resize rounded-r bg-black/25"
                              onPointerDown={(e) => bat(e, key, true)}
                              onPointerMove={di}
                              onPointerUp={(e) => (e.stopPropagation(), tha(t)())}
                            />
                          )}
                        </div>
                      );
                    })}
                  </div>
                </div>
              ))}
            </div>
          </div>
        </Card>
      )}
    </>
  );
}
