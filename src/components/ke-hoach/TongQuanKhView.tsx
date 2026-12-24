'use client';

// Tổng quan kế hoạch: KPI, LSX tạo theo tháng theo nhà máy, so sánh nhà máy, việc cần làm.
import React from 'react';
import Link from 'next/link';
import { Card, EmptyState, KpiStrip, PageHeader, PlantCompareTable, ScopeSwitcher, Skeleton, SoSanhHang, plantFill, tachNhaMay, usePhamVi } from '@/components/chung';
import { ErrorBox, fmtNum } from '@/components/common/ui';
import { useRpc } from '@/components/don-hang/common';
import { Lsx, LsxBang, canhBao, dangChay } from './common';
import { CanTai, tyLe } from './can-tai-tinh';

export function TongQuanKhView() {
  const pv = usePhamVi();
  const { data, error, loading, setError } = useRpc<LsxBang>('lsx_bang');
  const tai = useRpc<CanTai>('lsx_can_tai', { p_tuan: 1 });
  const lsx = data?.lsx || [];
  const trongPv = lsx.filter((x) => pv.trongPv(x.plant));

  // tải cao nhất tuần này (theo nhà máy của công đoạn)
  const taiMax = (p: string) => {
    let best: { stage: string; pct: number } | null = null;
    for (const r of tai.data?.rows || []) {
      if (p && r.plant !== p) continue;
      const pct = tyLe(r, 0);
      if (pct !== null && (!best || pct > best.pct)) best = { stage: r.stage, pct };
    }
    return best as { stage: string; pct: number } | null;
  };
  const max = taiMax(pv.nm);

  const the = (id: string, label: string, loc: (x: Lsx) => boolean, href: string, tone?: 'do' | 'cam') => ({
    id,
    label,
    tone,
    href,
    value: trongPv.filter(loc).length,
    tach: tachNhaMay(pv, (p) => lsx.filter((x) => x.plant === p && loc(x)).length),
  });

  const so = (loc: (x: Lsx) => boolean) => ({ ...Object.fromEntries(pv.duoc.map((p) => [p, lsx.filter((x) => x.plant === p && loc(x)).length])), TONG: lsx.filter(loc).length });
  const soSanh: SoSanhHang[] = [
    { id: 'chay', label: 'LSX đang chạy', values: so(dangChay) },
    { id: 'cho', label: 'Chờ duyệt', values: so((x) => x.tt === 'CHO_DUYET') },
    { id: 'tre', label: 'Trễ / nguy cơ', values: so(canhBao), tot: 'thap' },
    { id: 'dung', label: 'Đang dừng', values: so((x) => x.tt === 'DUNG'), tot: 'thap' },
    { id: 'xong', label: 'Hoàn thành', values: so((x) => x.tt === 'HOAN_THANH') },
    { id: 'tai', label: 'Tải cao nhất tuần này (%)', values: { ...Object.fromEntries(pv.duoc.map((p) => [p, taiMax(p)?.pct ?? null])), TONG: taiMax('')?.pct ?? null }, tot: 'thap' },
  ];

  // 12 tháng gần nhất theo yyyymm của mã LSX
  const nay = data?.today || new Date().toLocaleDateString('en-CA');
  const thang = Array.from({ length: 12 }, (_, i) => {
    const d = new Date(Number(nay.slice(0, 4)), Number(nay.slice(5, 7)) - 12 + i, 1);
    return `${d.getFullYear()}${String(d.getMonth() + 1).padStart(2, '0')}`;
  });
  const cot = thang.map((ym) => ({ ym, so: pv.hien.map((p) => ({ p, n: lsx.filter((x) => x.plant === p && x.code.split('-')[2] === ym && x.status !== 'HUY').length })) }));
  const dinh = Math.max(1, ...cot.map((c) => c.so.reduce((s, v) => s + v.n, 0)));

  const viec: [string, number, string][] = [
    ['LSX chờ bạn duyệt', trongPv.filter((x) => x.can_duyet).length + (data?.de_xuat || []).filter((d) => d.can_duyet && pv.trongPv(d.plant)).length, '/ke-hoach/de-xuat'],
    ['Đề nghị dừng / hủy / đổi hạn chờ bạn duyệt', (data?.de_nghi || []).filter((d) => d.can_duyet && pv.trongPv(d.plant)).length, '/ke-hoach/dung-huy'],
    ['LSX nháp chưa trình', trongPv.filter((x) => x.tt === 'NHAP' && x.mine).length, '/ke-hoach/lsx?tt=NHAP'],
    ['LSX đang chạy chưa có lịch (thiếu hạn)', trongPv.filter((x) => dangChay(x) && !x.due_date).length, '/ke-hoach/lsx?tt=CHAY'],
    ['LSX trễ / nguy cơ cần xử lý', trongPv.filter(canhBao).length, '/ke-hoach/canh-bao'],
  ];

  return (
    <>
      <ScopeSwitcher />
      <PageHeader title="Tổng quan kế hoạch" subtitle="Số đếm theo nhà máy đầu mối của LSX; tải theo nhà máy của công đoạn." />
      <ErrorBox message={error} onClose={() => setError(null)} />
      <KpiStrip
        loading={!data && loading}
        items={[
          the('chay', 'LSX đang chạy', dangChay, '/ke-hoach/lsx?tt=CHAY'),
          the('cho', 'Chờ duyệt', (x) => x.tt === 'CHO_DUYET', '/ke-hoach/de-xuat', 'cam'),
          the('tre', 'Trễ / nguy cơ', canhBao, '/ke-hoach/canh-bao', 'do'),
          the('dung', 'Đang dừng', (x) => x.tt === 'DUNG', '/ke-hoach/dung-huy', 'do'),
          {
            id: 'tai',
            label: 'Tải cao nhất tuần này',
            value: max ? `${fmtNum(max.pct)}%` : '—',
            sub: max?.stage,
            tone: max && max.pct > 100 ? 'do' : max && max.pct >= 85 ? 'cam' : undefined,
            href: '/ke-hoach/can-tai',
            tach: tachNhaMay(pv, (p) => (taiMax(p) ? `${fmtNum(taiMax(p)!.pct)}%` : '—')),
          },
        ]}
      />
      {!data ? (
        <Skeleton />
      ) : (
        <>
          <div className="grid lg:grid-cols-[3fr_2fr] gap-3 mb-3">
            <Card className="p-3">
              <div className="flex flex-wrap items-center justify-between gap-2 mb-2">
                <span className="text-xs font-bold text-slate-800">LSX tạo theo tháng</span>
                <span className="flex gap-3">
                  {pv.hien.map((p) => (
                    <span key={p} className="inline-flex items-center gap-1 text-[11px] text-slate-600">
                      <span className="w-2.5 h-2.5 rounded-sm" style={{ background: plantFill(p) }} /> {p}
                    </span>
                  ))}
                </span>
              </div>
              <div className="flex items-end gap-1 h-40">
                {cot.map((c) => {
                  const tong = c.so.reduce((s, v) => s + v.n, 0);
                  const nhan = `${c.ym.slice(4)}/${c.ym.slice(0, 4)}: ${c.so.map((v) => `${v.p} ${v.n}`).join(', ')}`;
                  return (
                    <div key={c.ym} className="flex-1 h-full flex flex-col justify-end items-center min-w-0" title={nhan} aria-label={nhan} role="img">
                      {tong > 0 && <span className="text-[10px] font-bold text-slate-700">{tong}</span>}
                      <div className="w-full max-w-[26px] flex flex-col-reverse gap-[2px] rounded-t overflow-hidden" style={{ height: `${(tong / dinh) * 80}%` }}>
                        {c.so.map((v) => (v.n ? <div key={v.p} style={{ flex: v.n, background: plantFill(v.p) }} /> : null))}
                      </div>
                      <span className="text-[10px] text-slate-500 mt-1 border-t border-slate-200 w-full text-center">T{Number(c.ym.slice(4))}</span>
                    </div>
                  );
                })}
              </div>
            </Card>
            <Card className="p-3">
              <div className="text-xs font-bold text-slate-800 mb-2">Việc cần làm</div>
              {viec.every((v) => !v[1]) && <EmptyState text="Không có việc chờ" />}
              <ul>
                {viec
                  .filter((v) => v[1])
                  .map(([t, n, href]) => (
                    <li key={t} className="border-b border-slate-100 last:border-0">
                      <Link href={href} className="flex items-center justify-between gap-2 py-2 text-xs text-slate-800 hover:text-blue-700">
                        <span>{t}</span>
                        <b className="tabular-nums">{n}</b>
                      </Link>
                    </li>
                  ))}
              </ul>
            </Card>
          </div>
          {pv.duoc.length > 1 && <PlantCompareTable rows={soSanh} exportName="So-sanh-ke-hoach" />}
        </>
      )}
    </>
  );
}
