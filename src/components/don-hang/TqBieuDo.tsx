'use client';

// Ba biểu đồ của Tổng quan đơn hàng. Màu nhà máy cố định theo plantFill (đã kiểm bảng màu).
import React from 'react';
import { Bar, BarChart, CartesianGrid, Cell, Legend, Line, LineChart, Pie, PieChart, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { EmptyState, plantFill } from '@/components/chung';
import { Card } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import { CHI_SO, ChiSo, ChiSoChon, soGon } from './kh-chung';

export interface Thang {
  ym: string;
  plant: string;
  loai: 'NGOAI' | 'THACO';
  n: number;
  usd: number | null;
  vnd: number | null;
  done: number;
  ok: number;
}
export const LOAI: Record<string, string> = { NGOAI: 'Kinh doanh ngoài', THACO: 'Nội bộ THACO' };
const MAU_LOAI: Record<string, string> = { NGOAI: 'rgb(var(--acc-600))', THACO: 'var(--chart-muted)' };
const TOAN_KHOI = 'var(--chart-ink)';

const truc = { fontSize: 10, fill: 'var(--chart-muted)' };
const hop = { contentStyle: { background: 'var(--chart-surface)', border: '1px solid var(--chart-grid)', borderRadius: 8, fontSize: 11 }, itemStyle: { color: 'var(--chart-ink)' }, labelStyle: { color: 'var(--chart-ink)', fontWeight: 700 } };
const chuGiai = { wrapperStyle: { fontSize: 11 }, formatter: (v: string) => <span className="text-slate-600">{v}</span> };

/** 12 tháng kết thúc ở tháng của ngày `moc` */
const muoiHai = (moc: string) =>
  Array.from({ length: 12 }, (_, i) => {
    const d = new Date(Date.UTC(Number(moc.slice(0, 4)), Number(moc.slice(5, 7)) - 12 + i, 1));
    return d.toISOString().slice(0, 7);
  });
const nhanThang = (ym: string) => `${ym.slice(5)}/${ym.slice(2, 4)}`;

function Khung({ title, extra, trong, className, children }: { title: string; extra?: React.ReactNode; trong: boolean; className?: string; children: React.ReactElement }) {
  return (
    <Card className={cn('p-3 min-w-0', className)}>
      <div className="flex flex-wrap items-center justify-between gap-2 mb-2">
        <span className="text-xs font-bold text-slate-800">{title}</span>
        {extra}
      </div>
      {trong ? (
        <EmptyState text="Chưa có số liệu trong 12 tháng" />
      ) : (
        <div className="h-60">
          <ResponsiveContainer width="100%" height="100%">
            {children}
          </ResponsiveContainer>
        </div>
      )}
    </Card>
  );
}

export function TqBieuDo({
  months,
  moc,
  plants,
  toanKhoi,
  canGia,
  metric,
  setMetric,
  loai,
  setLoai,
}: {
  months: Thang[];
  moc: string;
  /** nhà máy đang xem */
  plants: readonly string[];
  /** được xem đủ 3: thêm đường Toàn khối */
  toanKhoi: boolean;
  canGia: boolean;
  metric: ChiSo;
  setMetric: (m: ChiSo) => void;
  loai: string;
  setLoai: (l: string) => void;
}) {
  const m: ChiSo = canGia ? metric : 'po';
  const so = (r: Thang) => Number((m === 'po' ? r.n : r[m]) || 0);
  const cuaLoai = months.filter((r) => !loai || r.loai === loai);
  const ds = muoiHai(moc);
  const cot = ds.map((ym) => ({ ten: nhanThang(ym), ...Object.fromEntries(plants.map((p) => [p, cuaLoai.filter((r) => r.ym === ym && r.plant === p).reduce((s, r) => s + so(r), 0)])) }));
  const tyLe = (rs: Thang[]) => {
    const d = rs.reduce((s, r) => s + r.done, 0);
    return d ? Math.round((100 * rs.reduce((s, r) => s + r.ok, 0)) / d) : null;
  };
  const duong = ds.map((ym) => {
    const thang = cuaLoai.filter((r) => r.ym === ym);
    return { ten: nhanThang(ym), ...Object.fromEntries(plants.map((p) => [p, tyLe(thang.filter((r) => r.plant === p))])), ...(toanKhoi ? { TONG: tyLe(thang) } : {}) };
  });
  // tròn: theo nhà máy đang xem, không theo bộ lọc loại khách (để còn bấm chuyển)
  const tron = Object.keys(LOAI).map((k) => ({ k, ten: LOAI[k], v: months.filter((r) => r.loai === k && plants.includes(r.plant)).reduce((s, r) => s + so(r), 0) }));
  const tongTron = tron.reduce((s, x) => s + x.v, 0);
  const hienSo = (v: number) => (m === 'po' ? v.toLocaleString('vi-VN') : `${soGon(v)}${m === 'usd' ? ' USD' : ' đ'}`);

  return (
    <div className="grid lg:grid-cols-3 gap-3 mb-3">
      <Khung
        className="lg:col-span-3"
        title={`${m === 'po' ? 'Số PO nhận' : `${CHI_SO[m]} PO nhận`} theo tháng`}
        extra={canGia && <ChiSoChon value={metric} onChange={setMetric} />}
        trong={!cot.some((r) => plants.some((p) => Number((r as unknown as Record<string, number>)[p])))}
      >
        <BarChart data={cot} margin={{ top: 4, right: 4, left: 0, bottom: 0 }}>
          <CartesianGrid vertical={false} stroke="var(--chart-grid)" />
          <XAxis dataKey="ten" tick={truc} tickLine={false} />
          <YAxis tick={truc} tickLine={false} axisLine={false} width={48} allowDecimals={false} tickFormatter={(v) => soGon(Number(v))} />
          <Tooltip {...hop} cursor={{ fill: 'var(--chart-grid)', opacity: 0.4 }} formatter={(v: number, n: string) => [hienSo(v), n]} />
          <Legend {...chuGiai} />
          {plants.map((p, i) => (
            <Bar key={p} dataKey={p} stackId="nm" fill={plantFill(p)} stroke="var(--chart-surface)" strokeWidth={1} maxBarSize={36} radius={i === plants.length - 1 ? [4, 4, 0, 0] : 0} />
          ))}
        </BarChart>
      </Khung>

      <Khung className="lg:col-span-2" title="Tỷ lệ giao đúng hạn theo tháng (%)" trong={!cuaLoai.some((r) => r.done && plants.includes(r.plant))}>
        <LineChart data={duong} margin={{ top: 8, right: 12, left: 0, bottom: 0 }}>
          <CartesianGrid vertical={false} stroke="var(--chart-grid)" />
          <XAxis dataKey="ten" tick={truc} tickLine={false} />
          <YAxis tick={truc} tickLine={false} axisLine={false} width={32} domain={[0, 100]} />
          <Tooltip {...hop} formatter={(v: number, n: string) => [`${v}%`, n]} />
          <Legend {...chuGiai} />
          {plants.map((p) => (
            <Line key={p} dataKey={p} stroke={plantFill(p)} strokeWidth={2} dot={{ r: 4, fill: plantFill(p), stroke: 'var(--chart-surface)', strokeWidth: 2 }} connectNulls isAnimationActive={false} />
          ))}
          {toanKhoi && <Line dataKey="TONG" name="Toàn khối" stroke={TOAN_KHOI} strokeWidth={2} strokeDasharray="5 4" dot={{ r: 3, fill: TOAN_KHOI }} connectNulls isAnimationActive={false} />}
        </LineChart>
      </Khung>

      <Card className="p-3 min-w-0">
        <div className="text-xs font-bold text-slate-800">
          Cơ cấu khách hàng <span className="font-normal text-slate-400">({CHI_SO[m]}, 12 tháng)</span>
        </div>
        {!tongTron ? (
          <EmptyState text="Chưa có số liệu" />
        ) : (
          <>
            <div className="h-44">
              <ResponsiveContainer width="100%" height="100%">
                <PieChart>
                  <Pie data={tron} dataKey="v" nameKey="ten" innerRadius={45} outerRadius={75} stroke="var(--chart-surface)" strokeWidth={2} isAnimationActive={false} onClick={(d: { k: string }) => setLoai(loai === d.k ? '' : d.k)}>
                    {tron.map((x) => (
                      <Cell key={x.k} fill={MAU_LOAI[x.k]} opacity={loai && loai !== x.k ? 0.35 : 1} className="cursor-pointer" />
                    ))}
                  </Pie>
                  <Tooltip {...hop} formatter={(v: number, n: string) => [hienSo(v), n]} />
                </PieChart>
              </ResponsiveContainer>
            </div>
            <div className="space-y-1">
              {tron.map((x) => (
                <button key={x.k} type="button" aria-pressed={loai === x.k} onClick={() => setLoai(loai === x.k ? '' : x.k)} className={cn('flex w-full items-center gap-2 text-xs rounded px-1.5 py-1 hover:bg-slate-50', loai === x.k && 'bg-slate-100 font-bold')}>
                  <span className="w-2.5 h-2.5 rounded-sm shrink-0" style={{ background: MAU_LOAI[x.k] }} />
                  <span className="text-slate-700">{x.ten}</span>
                  <span className="ml-auto tabular-nums text-slate-800">
                    {hienSo(x.v)} · {Math.round((100 * x.v) / tongTron)}%
                  </span>
                </button>
              ))}
            </div>
          </>
        )}
      </Card>
    </div>
  );
}
