'use client';

// Gantt “LSX → giai đoạn” (đặc tả F.4): mỗi LSX một dòng 13 giai đoạn, mở ra từng giai đoạn. Chỉ xem.
import React, { useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { ChevronDown, ChevronRight } from 'lucide-react';
import { Card, EmptyState, PlantBadge, Skeleton } from '@/components/chung';
import { ErrorBox, btnSecondary, fmtDate, fmtNum } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import { GD_MAU } from './gd-mau';
import { trangLsx } from './common';
import { GDS, GD_TEN, TINH_TRANG, kieuO, tinhTrang, useKhBang, type Hang } from './kh-bang';

const NGAY = 86400000;
const so = (d: string) => Math.round(Date.parse(d) / NGAY);
const chu = (n: number) => new Date(n * NGAY).toISOString().slice(0, 10);

export function KhGanttGd({ px, q, trongPv }: { px: number; q: string; trongPv: (p: string) => boolean }) {
  const { data, error } = useKhBang();
  const [mo, setMo] = useState<Set<string>>(new Set());
  const [soDong, setSoDong] = useState(50);
  const khung = useRef<HTMLDivElement>(null);
  const k = q.trim().toLowerCase();
  const ds = (data?.rows || []).filter((x) => trongPv(x.plant) && (!k || `${x.code} ${x.name}`.toLowerCase().includes(k)));
  const hien = ds.slice(0, soDong);
  const today = data ? so(data.today) : 0;
  const moc = hien.flatMap((x) => [...Object.values(x.gd).flatMap((o) => [o.bd, o.kt]), x.han]).filter(Boolean).map((d) => so(d!));
  const dau = Math.min(today, ...moc) - 5;
  const cuoi = Math.max(today, ...moc) + 14;
  const rong = (cuoi - dau) * px;
  useEffect(() => {
    if (khung.current && today) khung.current.scrollLeft = Math.max(0, (today - dau - 3) * px);
  }, [px, today, dau]);

  if (error) return <ErrorBox message={error} />;
  if (!data) return <Skeleton />;
  if (!ds.length) return <Card><EmptyState text="Không có LSX phù hợp" /></Card>;

  const thangs: { n: number; l: string }[] = [];
  for (let n = dau; n < cuoi; n++) if (n === dau || chu(n).endsWith('-01')) thangs.push({ n, l: `${chu(n).slice(5, 7)}/${chu(n).slice(0, 4)}` });
  const thanh = (x: Hang, g: number, cao: boolean) => {
    const o = x.gd[g];
    if (!o?.bd || !o.kt) return null;
    const kieu = kieuO(x, g, data.today);
    return (
      <div
        key={g}
        title={`${x.code} · ${GD_TEN[g]}: ${fmtDate(o.bd)} – ${fmtDate(o.kt)}${o.pct ? ` · ${fmtNum(o.pct, 0)}%` : ''}${kieu === 'tre' ? ' · quá ngày kế hoạch' : ''}`}
        className={cn('absolute rounded-sm', cao ? 'top-2 h-4' : 'top-2.5 h-3', kieu === 'tre' && 'ring-2 ring-rose-600', kieu === 'cho' && 'opacity-70')}
        style={{ left: (so(o.bd) - dau) * px, width: Math.max(3, (so(o.kt) - so(o.bd) + 1) * px), background: GD_MAU[g] }}
      />
    );
  };
  const vach = (x: Hang) => (
    <>
      <div className="absolute inset-y-0 border-l border-slate-500" style={{ left: (today - dau) * px }} title="Hôm nay" />
      {x.han && <div className="absolute inset-y-0 border-l-2 border-rose-600" style={{ left: (so(x.han) - dau + 1) * px }} title={`Hạn giao ${fmtDate(x.han)}`} />}
    </>
  );
  const nhan = 'sticky left-0 z-10 bg-white border-r border-slate-200 shrink-0 w-[var(--nhan)] flex items-center gap-1 px-1 min-w-0';

  return (
    <>
      <div className="flex flex-wrap gap-x-3 gap-y-1 mb-2 text-[11px] text-slate-700">
        {GDS.map((g) => (
          <span key={g} className="inline-flex items-center gap-1"><span className="w-3 h-2.5 rounded-sm" style={{ background: GD_MAU[g] }} /> {GD_TEN[g]}</span>
        ))}
        <span className="inline-flex items-center gap-1"><span className="w-0.5 h-3 bg-rose-600" /> Hạn giao</span>
      </div>
      {!!data.con && <div role="status" className="text-xs text-amber-800 mb-2">Đang tính lại ở nền, còn {data.con} LSX.</div>}
      <Card>
        <div ref={khung} className="overflow-auto max-h-[68vh] [--nhan:150px] sm:[--nhan:250px]">
          <div style={{ width: `calc(var(--nhan) + ${rong}px)` }}>
            <div className="flex sticky top-0 z-20 bg-slate-50 border-b border-slate-200">
              <div className={cn(nhan, 'bg-slate-50 py-2 text-[10px] font-bold uppercase text-slate-500')}>LSX / giai đoạn</div>
              <div className="relative h-8" style={{ width: rong }}>
                {thangs.map((t) => (
                  <span key={t.n} className="absolute top-2 text-[10px] font-bold text-slate-700 whitespace-nowrap border-l border-slate-300 pl-1" style={{ left: (t.n - dau) * px }}>{t.l}</span>
                ))}
              </div>
            </div>
            {hien.map((x) => (
              <React.Fragment key={x.code}>
                <div className="flex border-b border-slate-100 h-9">
                  <div className={nhan}>
                    <button
                      type="button" aria-expanded={mo.has(x.code)} aria-label={`Giai đoạn của ${x.code}`} className="shrink-0 text-slate-600"
                      onClick={() => setMo((s) => (s.has(x.code) ? new Set(Array.from(s).filter((c) => c !== x.code)) : new Set(s).add(x.code)))}
                    >
                      {mo.has(x.code) ? <ChevronDown className="w-4 h-4" /> : <ChevronRight className="w-4 h-4" />}
                    </button>
                    <span className="hidden sm:inline-flex"><PlantBadge plant={x.plant} /></span>
                    <Link href={`${trangLsx(x.code)}?tab=kh`} title={`${x.code} · ${x.name} · ${TINH_TRANG[tinhTrang(x)].ten}`} className={cn('text-xs font-bold break-all leading-tight sm:truncate hover:underline', tinhTrang(x) === 'TRE' ? 'text-rose-700' : 'text-blue-700')}>
                      {x.code}
                    </Link>
                  </div>
                  <div className="relative" style={{ width: rong }}>
                    {GDS.map((g) => thanh(x, g, true))}
                    {vach(x)}
                  </div>
                </div>
                {mo.has(x.code) &&
                  GDS.filter((g) => x.gd[g]).map((g) => (
                    <div key={g} className="flex border-b border-slate-100 h-8 bg-slate-50/60">
                      <div className={cn(nhan, 'pl-8 text-[11px] text-slate-700')}>
                        <span className="truncate">{g}. {GD_TEN[g]}{x.gd[g].xong || x.gd[g].qua ? ' ✓' : x.gd[g].pct ? ` · ${fmtNum(x.gd[g].pct!, 0)}%` : ''}</span>
                      </div>
                      <div className="relative" style={{ width: rong }}>
                        {thanh(x, g, false)}
                        {vach(x)}
                      </div>
                    </div>
                  ))}
              </React.Fragment>
            ))}
          </div>
        </div>
      </Card>
      {ds.length > soDong && <button type="button" className={cn(btnSecondary, 'mt-2')} onClick={() => setSoDong(soDong + 50)}>Xem thêm ({ds.length - soDong} LSX)</button>}
    </>
  );
}
