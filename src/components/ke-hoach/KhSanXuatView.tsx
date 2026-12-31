'use client';

// Kế hoạch sản xuất (đặc tả F.1): KPI theo nhà máy, LSX đang ở giai đoạn nào, ma trận LSX × 13 giai đoạn.
import React, { useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { FileSpreadsheet, RefreshCw } from 'lucide-react';
import { Card, EmptyState, FilterBar, KpiStrip, PageHeader, PlantBadge, ScopeSwitcher, Skeleton, StatusChip, useFilters, usePhamVi, type Kpi } from '@/components/chung';
import { ErrorBox, btnSecondary, fmtDate, fmtNum } from '@/components/common/ui';
import { useRpc } from '@/components/don-hang/common';
import { cn } from '@/lib/utils';
import { GD_MAU } from './gd-mau';
import { KH_TT } from './KhDuyet';
import { KhChoDuyet } from './KhChoDuyet';
import { trangLsx } from './common';
import { GDS, GD_NGAN, GD_TEN, TINH_TRANG, gdHienTai, kieuO, mauTai, tinhTrang, useKhBang, type Hang, type KieuO, type Tai } from './kh-bang';

const MAU_O: Record<KieuO, string> = {
  xong: 'bg-emerald-100 text-emerald-900', dang: 'bg-amber-100 text-amber-900', tre: 'bg-rose-100 text-rose-900 font-bold',
  dung: 'bg-slate-200 text-slate-700', cho: 'text-slate-700', khong: 'text-slate-400',
};
const ngan = (d?: string | null) => (d ? fmtDate(d).slice(0, 5) : '');
const chuO = (x: Hang, g: number, k: KieuO) => {
  const o = x.gd[g];
  if (k === 'khong') return '—';
  if (k === 'xong') return '✓';
  if (k === 'dung') return 'Dừng';
  return (o.pct ?? 0) > 0 ? `${fmtNum(o.pct!, 0)}%` : ngan(o.bd) || '·';
};
const th = 'px-1 py-2 text-[10px] font-bold uppercase text-slate-600 bg-slate-50 border-b border-slate-200 whitespace-nowrap';
const td = 'px-1 py-1 text-xs text-slate-800 border-b border-slate-100';
const lsxKh = (code: string) => `${trangLsx(code)}?tab=kh`;
const congNgay = (d: string, n: number) => new Date(Date.parse(d) + n * 86400000).toISOString().slice(0, 10);
const TRANG = 50;

export function KhSanXuatView() {
  const pv = usePhamVi();
  const { data, error, nap } = useKhBang();
  // tải đọc sau bảng (và đọc lại khi tính bù xong) để không tranh máy chủ lúc mở trang
  const tai = useRpc<Tai>(data ? 'kh_tai_tuan' : null, { p_so: 2 });
  const loc = useFilters('kh-san-xuat', { q: '', line: '', tt: '', kh: '', xuong: '', gd: '', giao: '' });
  const f = loc.filters;
  const [so, setSo] = useState(TRANG);

  // thẻ và bảng tải đọc cùng bộ đệm: tính xong kế hoạch thì đọc lại tải
  const du = !!data && !data.con;
  const napTai = tai.reload;
  const tungThieu = useRef(false);
  useEffect(() => {
    if (data?.con) tungThieu.current = true;
    else if (du && tungThieu.current) {
      tungThieu.current = false;
      void napTai();
    }
  }, [du, data, napTai]);
  const today = data?.today || '';
  const trongPv = (data?.rows || []).filter((x) => pv.trongPv(x.plant));
  const q = f.q.trim().toLowerCase();
  const han14 = today ? congNgay(today, 14) : '';
  const rows = trongPv.filter(
    (x) =>
      (!q || `${x.code} ${x.name}`.toLowerCase().includes(q)) && (!f.line || x.line === f.line) && (!f.tt || tinhTrang(x) === f.tt) && (!f.kh || x.kh === f.kh) &&
      (!f.xuong || x.dd) && (!f.gd || gdHienTai(x, today) === Number(f.gd)) && (!f.giao || (!!x.han && x.han <= han14))
  );

  const tach = (ds: Hang[]) => (!pv.nm && pv.duoc.length > 1 ? pv.duoc.map((p) => ({ plant: p, value: ds.filter((x) => x.plant === p).length })) : undefined);
  const the = (id: string, label: string, ds: Hang[], k: 'tt' | 'giao' | null, v: string, tone?: Kpi['tone']): Kpi => ({
    id, label, value: ds.length, tach: tach(ds), tone: ds.length ? tone : undefined, active: !!k && f[k] === v,
    onClick: k ? () => loc.set(k, f[k] === v ? '' : v) : () => loc.reset(),
  });
  const taiSau = (tai.data?.rows || []).filter((o) => o.w === 1 && pv.trongPv(o.plant));
  const that = [...taiSau].sort((a, b) => b.tai - a.tai).find((o) => o.tai >= 0.85); // dưới 85% thì không coi là nút thắt
  const kpi: Kpi[] = [
    the('tong', 'LSX trong kế hoạch', trongPv, null, ''),
    the('dung', 'Đúng kế hoạch', trongPv.filter((x) => tinhTrang(x) === 'DUNG_KH'), 'tt', 'DUNG_KH', 'xong'),
    the('nguy', 'Nguy cơ', trongPv.filter((x) => tinhTrang(x) === 'NGUY_CO'), 'tt', 'NGUY_CO', 'cam'),
    the('tre', 'Trễ', trongPv.filter((x) => tinhTrang(x) === 'TRE'), 'tt', 'TRE', 'do'),
    the('giao', 'Giao trong 14 ngày', trongPv.filter((x) => !!x.han && x.han <= han14), 'giao', '1'),
    {
      id: 'that', label: 'Nút thắt tuần tới', value: that ? GD_NGAN[that.gd] : 'Không có nút thắt', tone: that && that.tai > 1 ? 'do' : undefined,
      sub: that ? `${that.plant} · ${fmtNum(that.tai * 100, 0)}% năng lực` : 'Không giai đoạn nào đạt 85%',
      href: '/ke-hoach/can-tai',
    },
  ];

  const oGd = GDS.map((g) => {
    const ds = trongPv.filter((x) => gdHienTai(x, today) === g);
    return { g, n: ds.length, tre: ds.filter((x) => tinhTrang(x) === 'TRE').length };
  });
  const tre = trongPv.filter((x) => tinhTrang(x) === 'TRE').sort((a, b) => (a.du ?? 0) - (b.du ?? 0));
  const quaHan = trongPv.flatMap((x) => GDS.filter((g) => kieuO(x, g, today) === 'tre').slice(0, 1).map((g) => ({ x, g })));
  const chuaKh = trongPv.filter((x) => x.kh === 'CHUA_CO' && !!x.han && x.han <= han14);
  const dai = trongPv.flatMap((x) => GDS.filter((g) => x.gd[g]?.dai).map((g) => ({ x, g })));
  const viec = [
    ...dai.map(({ x, g }) => ({ x, text: `${GD_TEN[g]} kéo hơn 60 ngày: kiểm tra năng suất / đơn vị` })),
    ...tre.map((x) => ({ x, text: x.du != null && x.du < 0 ? `Trễ, thiếu ${fmtNum(-x.du)} ngày so với hạn giao` : 'Đang trễ so với hạn' })),
    ...quaHan.map(({ x, g }) => ({ x, text: `${GD_TEN[g]} quá ngày kế hoạch ${fmtDate(x.gd[g].kt_kh!)}` })),
    ...chuaKh.map((x) => ({ x, text: `Giao ${fmtDate(x.han!)} mà chưa lập kế hoạch` })),
  ];
  const tramTai = GDS.filter((g) => taiSau.some((o) => o.gd === g));

  const xuat = async () => {
    const xl = await import('@/lib/dh-excel');
    xl.exportSheet(
      rows.map((x) => ({
        'Nhà máy': x.plant, LSX: x.code, 'Sản phẩm / đơn hàng': x.name, 'Dòng': x.line, 'Xưởng Dân dụng': x.dd ? 'Có' : '',
        'Tình trạng': TINH_TRANG[tinhTrang(x)].ten, 'Kế hoạch': KH_TT[x.kh].ten, '% hoàn thành': x.pct,
        'Hạn giao': x.han ? fmtDate(x.han) : '', 'Giao dự kiến': x.kt ? fmtDate(x.kt) : '',
        ...Object.fromEntries(GDS.map((g) => [GD_TEN[g], chuO(x, g, kieuO(x, g, today))])),
      })),
      'Ke hoach SX',
      `Ke-hoach-san-xuat${pv.nm ? `-${pv.nm}` : ''}-${today}.xlsx`
    );
  };

  return (
    <>
      <ScopeSwitcher />
      <PageHeader
        title="Kế hoạch sản xuất"
        subtitle="LSX đang chạy × 13 giai đoạn. Ngày lấy theo tab Kế hoạch của từng LSX; chưa lưu kế hoạch thì tính tự động."
        actions={
          <>
            <button type="button" className={btnSecondary} disabled={!data} onClick={() => void nap(true)}>
              <RefreshCw className="w-3.5 h-3.5" /> Tính lại
            </button>
            <button type="button" className={btnSecondary} disabled={!rows.length} onClick={() => void xuat()}>
              <FileSpreadsheet className="w-3.5 h-3.5" /> Xuất Excel
            </button>
          </>
        }
      />
      <ErrorBox message={error || tai.error} />
      {!!data?.con && <div role="status" className="text-xs text-amber-800 bg-amber-50 border border-amber-200 rounded-lg px-3 py-2 mb-3">Đang tính lại ở nền, còn {data.con} LSX. Số đang hiện là của lần tính trước.</div>}
      <KpiStrip items={kpi} loading={!data} />

      <Card className="p-2 mb-3">
        <div className="text-[10px] font-bold uppercase text-slate-600 mb-1">LSX đang ở giai đoạn nào (đỏ = có LSX trễ)</div>
        <div className="grid grid-cols-4 sm:grid-cols-7 xl:grid-cols-[repeat(13,minmax(0,1fr))] gap-1">
          {oGd.map(({ g, n, tre: t }) => (
            <button
              key={g} type="button" aria-pressed={f.gd === String(g)} onClick={() => loc.set('gd', f.gd === String(g) ? '' : String(g))}
              title={`${GD_TEN[g]}: ${n} LSX${t ? `, ${t} trễ` : ''}`}
              className={cn('rounded-md border px-1 py-1 text-center hover:ring-2 hover:ring-blue-500', t ? 'bg-rose-50 border-rose-300' : 'border-slate-200', f.gd === String(g) && 'ring-2 ring-blue-600')}
              style={{ borderTopColor: GD_MAU[g], borderTopWidth: 3 }}
            >
              <div className={cn('text-base font-black', t ? 'text-rose-700' : n ? 'text-slate-900' : 'text-slate-400')}>{n}</div>
              <div className="text-[10px] text-slate-600 truncate">{GD_NGAN[g]}</div>
            </button>
          ))}
        </div>
      </Card>

      <FilterBar
        page="kh-san-xuat" filters={f} set={loc.set} replace={loc.replace} reset={loc.reset} search={{ key: 'q', placeholder: 'Tìm LSX, sản phẩm…' }}
        defs={[
          { key: 'line', label: 'Dòng sản phẩm', options: Array.from(new Set(trongPv.map((x) => x.line))).sort().map((l) => [l, l] as [string, string]) },
          { key: 'tt', label: 'Tình trạng', options: Object.entries(TINH_TRANG).map(([k, v]) => [k, v.ten]) },
          { key: 'kh', label: 'Kế hoạch', options: Object.entries(KH_TT).map(([k, v]) => [k, v.ten]) },
          { key: 'xuong', label: 'Xưởng', options: [['DD', 'X. Dân dụng (THCK)']] },
          { key: 'gd', label: 'Đang ở giai đoạn', options: GDS.map((g) => [String(g), GD_TEN[g]] as [string, string]), phu: true },
          { key: 'giao', label: 'Hạn giao', options: [['1', 'Trong 14 ngày']], phu: true },
        ]}
      />

      <Card className="overflow-hidden mb-3">
        {!data ? (
          <Skeleton />
        ) : !rows.length ? (
          <EmptyState text="Không có LSX phù hợp" hint="Thử xóa bớt bộ lọc." />
        ) : (
          <div className="overflow-auto max-h-[68vh]">
            <table className="w-full border-separate border-spacing-0">
              <thead className="sticky top-0 z-20">
                <tr>
                  <th className={cn(th, 'sticky left-0 z-10 text-left pl-2')}>LSX</th>
                  {GDS.map((g) => (
                    <th key={g} className={cn(th, 'text-center')} title={GD_TEN[g]} style={{ borderTop: `3px solid ${GD_MAU[g]}` }}>{GD_NGAN[g]}</th>
                  ))}
                  <th className={cn(th, 'text-left')}>Hạn giao</th>
                  <th className={cn(th, 'text-left')}>Dự kiến</th>
                  <th className={cn(th, 'text-left')}>Trạng thái</th>
                </tr>
              </thead>
              <tbody>
                {rows.slice(0, so).map((x) => {
                  const t = TINH_TRANG[tinhTrang(x)];
                  return (
                    <tr key={x.code}>
                      <td className={cn(td, 'sticky left-0 z-10 bg-white pl-2 max-w-[150px] sm:max-w-[250px]')}>
                        <div className="flex items-center gap-1">
                          <span className="hidden sm:inline-flex"><PlantBadge plant={x.plant} /></span>
                          <Link href={lsxKh(x.code)} className="font-bold text-blue-700 break-all sm:break-normal sm:truncate hover:underline" title={x.code}>{x.code}</Link>
                        </div>
                        <div className="text-[11px] text-slate-500 truncate" title={x.name}>{x.name}{x.dd ? ' · X. Dân dụng' : ''}</div>
                      </td>
                      {GDS.map((g) => {
                        const k = kieuO(x, g, today);
                        return (
                          <td key={g} className={cn(td, 'text-center p-0.5')}>
                            {k === 'khong' ? (
                              <span className="text-slate-400">—</span>
                            ) : (
                              <Link
                                href={lsxKh(x.code)}
                                title={`${GD_TEN[g]}: ${x.gd[g].bd ? `${fmtDate(x.gd[g].bd!)} – ${fmtDate(x.gd[g].kt!)}` : k === 'xong' ? 'xong' : 'chưa xếp lịch'}`}
                                className={cn('block rounded px-1 py-1 tabular-nums whitespace-nowrap hover:ring-2 hover:ring-blue-500', MAU_O[k])}
                              >
                                {chuO(x, g, k)}
                              </Link>
                            )}
                          </td>
                        );
                      })}
                      <td className={cn(td, 'whitespace-nowrap')}>{x.han ? fmtDate(x.han) : '—'}</td>
                      <td className={cn(td, 'whitespace-nowrap', (x.du ?? 0) < 0 && 'text-rose-700 font-bold')}>{x.kt ? fmtDate(x.kt) : '—'}</td>
                      <td className={cn(td, 'whitespace-nowrap')}>
                        <StatusChip tone={t.tone}>{t.ten}</StatusChip>
                        <div className="text-[10px] text-slate-500">{KH_TT[x.kh].ten}</div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
        <div className="flex flex-wrap items-center gap-2 px-3 py-2 border-t border-slate-100 text-[11px] text-slate-600">
          <span>{Math.min(so, rows.length)} / {rows.length} LSX</span>
          {rows.length > so && <button type="button" className={btnSecondary} onClick={() => setSo(so + TRANG)}>Xem thêm</button>}
          <span className="ml-auto">✓ xong · % đã quét · ngày = bắt đầu kế hoạch · vàng đang làm · đỏ quá ngày kế hoạch đã lưu · — không có</span>
        </div>
      </Card>

      <KhChoDuyet trongPv={pv.trongPv} />
      <div className="grid lg:grid-cols-2 gap-3 items-start">
        <Card className="p-3">
          <b className="text-xs text-slate-900">Tải giai đoạn tuần tới</b>
          {!tai.data ? (
            <Skeleton rows={3} />
          ) : !tramTai.length ? (
            <EmptyState text="Tuần tới chưa có tải" />
          ) : (
            <table className="w-full mt-1">
              <thead>
                <tr>
                  <th className={cn(th, 'text-left')}>Giai đoạn</th>
                  {pv.duoc.filter(pv.trongPv).map((p) => <th key={p} className={cn(th, 'text-right')}>{p}</th>)}
                </tr>
              </thead>
              <tbody>
                {tramTai.map((g) => (
                  <tr key={g}>
                    <td className={td}>{GD_TEN[g]}</td>
                    {pv.duoc.filter(pv.trongPv).map((p) => {
                      const o = taiSau.find((z) => z.gd === g && z.plant === p);
                      return (
                        <td key={p} className={cn(td, 'text-right tabular-nums')}>
                          {o ? <span className={cn('inline-block rounded px-1.5 py-0.5', mauTai(o.tai))} title={`${o.lsx} LSX`}>{fmtNum(o.tai * 100, 0)}%</span> : '—'}
                        </td>
                      );
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          )}
          <Link href="/ke-hoach/can-tai" className="text-[11px] font-bold text-blue-700">Xem cân tải theo tuần</Link>
        </Card>
        <Card className="p-3">
          <b className="text-xs text-slate-900">Cần xử lý hôm nay ({viec.length})</b>
          {!viec.length ? (
            <EmptyState text="Không có việc gấp" />
          ) : (
            <ul className="mt-1 divide-y divide-slate-100 max-h-72 overflow-y-auto">
              {viec.slice(0, 50).map(({ x, text }) => (
                <li key={x.code + text} className="py-1.5 flex flex-wrap items-center gap-2 text-xs text-slate-800">
                  <PlantBadge plant={x.plant} />
                  <Link href={lsxKh(x.code)} className="font-bold text-blue-700 hover:underline">{x.code}</Link>
                  <span>{text}</span>
                </li>
              ))}
            </ul>
          )}
        </Card>
      </div>
    </>
  );
}
