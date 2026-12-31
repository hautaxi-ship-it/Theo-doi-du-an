'use client';

import React, { useCallback, useEffect, useState } from 'react';
import Link from 'next/link';
import { Info, RefreshCw } from 'lucide-react';
import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { rpc } from '@/lib/supabase';
import { btnSecondary, Card, ErrorBox, fmtNum, PageHeader } from '@/components/common/ui';
import {
  Countdown,
  DataTable,
  EmptyState,
  KpiStrip,
  PlantBadge,
  PlantCompareTable,
  ProgressBar,
  ScopeSwitcher,
  Skeleton,
  StatusChip,
  tachNhaMay,
  usePhamVi,
  WarningChip,
} from '@/components/chung';
import type { Col, Kpi, SoSanhHang } from '@/components/chung';
import { useAuth } from '@/context/AuthContext';
import { cn } from '@/lib/utils';
import type { OvwStats, SxBuoc, SxLsx, SxSo, SxTongQuan } from '@/types';

// Tổng quan sản xuất (0057), đơn vị chính là LSX:
//  · tầng tổng quan: thẻ LSX, dải "LSX đang ở giai đoạn nào", % theo khối lượng (thiếu thì giờ công chuẩn, rồi lượt công đoạn);
//  · tầng nhà máy / xưởng / công đoạn: tồn đọng (chờ làm, chờ nhận) so với năng lực.
// Tầng từng LSX ("Chi tiết cản tiến độ") nằm ở trang chi tiết LSX, tab Tiến độ.

type Cach = 'kg' | 'gio' | 'luot';
type Nhom = 'chay' | 'tre' | 'nguy' | 'sap' | 'dung';
const CACH: Record<Cach, string> = { kg: 'theo khối lượng (kg)', gio: 'theo giờ công chuẩn', luot: 'theo lượt công đoạn' };
const TEN_NHOM: Record<Nhom, string> = { chay: 'LSX đang chạy', tre: 'LSX đang chạy bị trễ', nguy: 'LSX nguy cơ trễ', sap: 'LSX sắp giao trong 14 ngày', dung: 'LSX đang dừng' };
/** 0 = chưa có chi tiết, 99 = đã xong các công đoạn sản xuất */
const KHONG_CT = 0;
const XONG_CD = 99;
const NGHEN = 1;
const SAP_NGHEN = 0.7;

const GHI_CHU = {
  chay: 'Lệnh đã phát hành (hoặc được sản xuất trước), chưa hoàn thành, không dừng. Mỗi LSX đếm một lần ở Toàn khối; ở dòng nhà máy, LSX đi qua nhiều nhà máy được tính ở từng nhà máy nên cộng ba số có thể lớn hơn Toàn khối.',
  tre: 'Trong số đang chạy: LSX có hạng mục đã quá hạn giao mà chưa xong (cùng cách tính với màn hình Lệnh sản xuất).',
  nguy: 'Trong số đang chạy, chưa trễ: còn ít ngày mà % thấp, hoặc % làm được chậm hơn % thời gian đã qua (ngưỡng ở Thiết lập đơn hàng; % ở đây là % kế hoạch theo giờ công).',
  sap: 'LSX đang chạy có hạn giao từ hôm nay đến hết 7 ngày / 14 ngày tới (số 14 ngày đã gồm 7 ngày).',
  dung: 'LSX đang tạm dừng. Không tính vào tồn đọng công đoạn.',
  pct: 'Phần đã làm của mọi công đoạn trên mọi LSX đang chạy có chi tiết. Ưu tiên tính theo khối lượng chi tiết (kg); có LSX thiếu kg thì tính theo giờ công chuẩn; thiếu cả giờ chuẩn thì theo lượt công đoạn (số lượng × số công đoạn). Ở dòng nhà máy chỉ tính công đoạn của nhà máy đó; đơn vị bên ngoài tính cho nhà máy gửi đi.',
  gd: 'Mỗi LSX đang chạy đứng ở đúng một ô: giai đoạn sản xuất sớm nhất còn việc chưa xong. Bốn giai đoạn chuẩn bị chưa theo dõi ở đây.',
  ton: 'Chờ làm: công đoạn trước đã xong, công đoạn này chưa làm (đã trừ phần đang chờ nhận). Chờ nhận: đã giao sang nhưng chưa xác nhận. Số tuần = giờ công chuẩn của hàng tồn ÷ năng lực giờ / tuần; trên 1 tuần là nghẽn.',
};

const phan = (s: SxSo | undefined, c: Cach): [number, number] => (!s ? [0, 0] : c === 'kg' ? [s.kg_xong || 0, s.kg || 0] : c === 'gio' ? [s.gio_xong || 0, s.gio || 0] : [s.luot_xong || 0, s.luot || 0]);
const chonCach = (ds: (SxSo | undefined)[]): Cach => {
  const co = ds.filter((s): s is SxSo => !!s && s.luot > 0);
  if (co.every((s) => s.thieu_kg === 0)) return 'kg';
  if (co.every((s) => s.thieu_gio === 0 && s.gio > 0)) return 'gio';
  return 'luot';
};
const tinhPct = (ds: (SxSo | undefined)[], c: Cach) => {
  let a = 0;
  let b = 0;
  ds.forEach((s) => {
    const [x, y] = phan(s, c);
    a += x;
    b += y;
  });
  return b > 0 ? Math.min(a < b ? 99.9 : 100, Math.round((1000 * a) / b) / 10) : null;
};
const ngaySau = (today: string, n: number) => new Date(Date.parse(today) + n * 86400000).toISOString().slice(0, 10);
const soKg = (v: number) => `${fmtNum(Math.round(v))} kg`;

export function TongQuanView() {
  const { can } = useAuth();
  const [d, setD] = useState<SxTongQuan | null>(null);
  const [ov, setOv] = useState<OvwStats | null>(null);
  const [loading, setLoading] = useState(true);
  const [err, setErr] = useState<string | null>(null);
  const [theo, setTheo] = useState<'lsx' | 'kg'>('lsx');
  const [nhom, setNhom] = useState<Nhom>('chay');
  const [gdChon, setGdChon] = useState<number | null>(null);

  const pv = usePhamVi();
  const load = useCallback(async () => {
    setLoading(true);
    setErr(null);
    try {
      const [a, b] = await Promise.all([rpc<SxTongQuan>('sx_tong_quan'), pv.nm ? rpc<OvwStats>('tq_san_luong', { p_nm: pv.nm }) : rpc<OvwStats>('ovw_stats', {})]);
      setD(a);
      setOv(b);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setLoading(false);
    }
  }, [pv.nm]);
  useEffect(() => {
    load();
  }, [load]);

  const today = d?.today || '';
  const han7 = today ? ngaySau(today, 7) : '';
  const han14 = today ? ngaySau(today, 14) : '';
  const chay = (x: SxLsx) => x.tt === 'CHAY';
  const thuoc: Record<Nhom, (x: SxLsx) => boolean> = {
    chay,
    tre: (x) => chay(x) && x.delay === 'TRE',
    nguy: (x) => chay(x) && x.delay === 'NGUY_CO',
    sap: (x) => chay(x) && !!x.due && x.due >= today && x.due <= han14,
    dung: (x) => x.tt === 'DUNG',
  };
  // phạm vi: '' = Toàn khối (số chung của lệnh), còn lại = phần của một nhà máy
  const cua = (p: string) => (d?.ds || []).filter((x) => !p || p in x.nm);
  const so = (x: SxLsx, p: string): SxSo | undefined => (p ? x.nm[p] : x.tong) || undefined;
  const ds = cua(pv.nm);
  const cach = chonCach(ds.filter(chay).map((x) => so(x, pv.nm)));
  const gdCua = (x: SxLsx) => {
    const s = so(x, pv.nm);
    return !s || !s.luot ? KHONG_CT : s.gd ?? XONG_CD;
  };
  const tenGd = (id: number) => (id === KHONG_CT ? 'Chưa có chi tiết' : id === XONG_CD ? 'Xong sản xuất, chờ giao' : d?.gd.find((g) => g.id === id)?.ten || '');

  // giá trị của một nhóm: số LSX hoặc tổng khối lượng
  const tri = (list: SxLsx[], p: string) => (theo === 'lsx' ? list.length : list.reduce((t, x) => t + (so(x, p)?.kg || 0), 0));
  const hienTri = (v: number) => (theo === 'lsx' ? fmtNum(v) : soKg(v));
  const thieuKg = (list: SxLsx[]) => list.filter((x) => !so(x, pv.nm)?.luot || (so(x, pv.nm)?.thieu_kg || 0) > 0).length;

  const the = (id: Nhom, label: string, tone?: Kpi['tone']): Kpi => {
    const list = ds.filter(thuoc[id]);
    const bay = id === 'sap' ? list.filter((x) => x.due! <= han7) : null;
    const thieu = theo === 'kg' ? thieuKg(list) : 0;
    return {
      id,
      label,
      tone,
      active: nhom === id && gdChon === null,
      onClick: () => {
        setNhom(id);
        setGdChon(null);
      },
      value: bay ? (
        <span title="7 ngày / 14 ngày">
          {theo === 'lsx' ? fmtNum(bay.length) : fmtNum(Math.round(tri(bay, pv.nm)))} <span className="text-slate-500 text-sm font-bold">/ {hienTri(tri(list, pv.nm))}</span>
        </span>
      ) : (
        hienTri(tri(list, pv.nm))
      ),
      sub: (
        <span title={GHI_CHU[id]} className="inline-flex items-start gap-1">
          <Info className="w-3 h-3 mt-0.5 shrink-0" aria-hidden />
          <span>{thieu ? `${thieu} LSX chưa đủ kg` : bay ? '7 ngày / 14 ngày' : 'cách tính'}</span>
        </span>
      ),
      tach: tachNhaMay(pv, (p) => (theo === 'lsx' ? fmtNum(cua(p).filter(thuoc[id]).length) : fmtNum(Math.round(tri(cua(p).filter(thuoc[id]), p))))),
    };
  };
  const pct = tinhPct(ds.filter(chay).map((x) => so(x, pv.nm)), cach);
  const thePct: Kpi = {
    id: 'pct',
    label: 'Tiến độ chung',
    value: pct === null ? '—' : `${fmtNum(pct, 1)}%`,
    sub: (
      <span title={GHI_CHU.pct} className="inline-flex items-start gap-1">
        <Info className="w-3 h-3 mt-0.5 shrink-0" aria-hidden />
        <span className="font-semibold text-slate-700">{CACH[cach]}</span>
      </span>
    ),
    // cùng một cách tính cho cả khối và từng nhà máy để so sánh được
    tach: tachNhaMay(pv, (p) => {
      const v = tinhPct(cua(p).filter(chay).map((x) => so(x, p)), cach);
      return v === null ? '—' : `${fmtNum(v, 1)}%`;
    }),
  };

  // dải giai đoạn
  const dangChay = ds.filter(chay);
  const oGd = [KHONG_CT, ...(d?.gd.map((g) => g.id) || []), XONG_CD].map((id) => ({ id, ten: tenGd(id), list: dangChay.filter((x) => gdCua(x) === id) }));
  const dsBang = gdChon === null ? ds.filter(thuoc[nhom]) : dangChay.filter((x) => gdCua(x) === gdChon);

  // tồn đọng theo công đoạn
  const tuan = (b: SxBuoc) => (b.nang_luc && b.nang_luc > 0 ? b.gio / b.nang_luc : null);
  const buoc = (d?.buoc || []).filter((b) => pv.trongPv(b.plant));
  const kgO = (v: number, thieu: number) => (
    <span title={thieu ? `${fmtNum(thieu)} lượt chưa có khối lượng, chưa cộng vào đây` : undefined}>
      {fmtNum(Math.round(v))}
      {thieu > 0 && <span className="text-amber-700">*</span>}
    </span>
  );
  const cotBuoc: Col<SxBuoc>[] = [
    { id: 'stage', label: 'Công đoạn', value: (b) => b.stage, cell: (b) => <span className="font-semibold text-slate-800">{b.stage}</span> },
    { id: 'plant', label: 'Nhà máy', value: (b) => b.plant, cell: (b) => <PlantBadge plant={b.plant} /> },
    { id: 'xuong', label: 'Xưởng', value: (b) => b.xuong || '', hidden: true },
    { id: 'gd', label: 'Giai đoạn', value: (b) => b.gd ?? 99, export: (b) => (b.gd ? tenGd(b.gd) : ''), cell: (b) => (b.gd ? tenGd(b.gd) : '—') },
    { id: 'cl', label: 'Chờ làm (lượt)', align: 'right', value: (b) => b.cho_luot, cell: (b) => fmtNum(b.cho_luot) },
    { id: 'ck', label: 'Chờ làm (kg)', align: 'right', value: (b) => b.cho_kg, cell: (b) => kgO(b.cho_kg, b.cho_thieu_kg) },
    { id: 'nl', label: 'Chờ nhận (lượt)', align: 'right', value: (b) => b.nhan_luot, cell: (b) => fmtNum(b.nhan_luot) },
    { id: 'nk', label: 'Chờ nhận (kg)', align: 'right', value: (b) => b.nhan_kg, cell: (b) => kgO(b.nhan_kg, b.nhan_thieu_kg) },
    { id: 'gio', label: 'Giờ công tồn', align: 'right', value: (b) => Math.round(b.gio * 10) / 10, cell: (b) => (b.gio ? fmtNum(b.gio, 1) : '—') },
    { id: 'nang', label: 'Năng lực (giờ/tuần)', align: 'right', value: (b) => b.nang_luc ?? '', cell: (b) => (b.nang_luc ? fmtNum(b.nang_luc) : '—') },
    {
      id: 'tuan',
      label: 'So với năng lực',
      value: (b) => {
        const t = tuan(b);
        return t === null ? -1 : Math.round(t * 100) / 100;
      },
      export: (b) => {
        const t = tuan(b);
        return t === null ? 'Chưa khai năng lực' : Math.round(t * 100) / 100;
      },
      cell: (b) => {
        const t = tuan(b);
        if (t === null) return <span className="text-slate-500">chưa khai năng lực</span>;
        const chu = `${b.thieu_gio ? '≥ ' : ''}${fmtNum(t, 1)} tuần`;
        return (
          <span title={b.thieu_gio ? `${fmtNum(b.thieu_gio)} lượt chưa khai giờ chuẩn, số tuần thực tế cao hơn` : undefined} className="whitespace-nowrap">
            {t > NGHEN ? <StatusChip tone="do">Nghẽn · {chu}</StatusChip> : t >= SAP_NGHEN ? <StatusChip tone="cam">Sắp nghẽn · {chu}</StatusChip> : <span className="text-slate-700">{chu}</span>}
          </span>
        );
      },
    },
  ];

  const cotLsx: Col<SxLsx>[] = [
    {
      id: 'code',
      label: 'Mã LSX',
      value: (x) => x.code,
      cell: (x) =>
        x.xem && can('lsx.x') ? (
          <Link href={`/ke-hoach/lsx/${encodeURIComponent(x.code)}`} className="font-bold text-blue-700 hover:underline whitespace-nowrap">
            {x.code}
          </Link>
        ) : (
          <span className="font-bold text-slate-800 whitespace-nowrap">{x.code}</span>
        ),
    },
    {
      id: 'ten',
      label: 'Đơn hàng',
      value: (x) => x.order_name || '',
      cell: (x) => (
        <span className="block max-w-[240px] truncate" title={x.order_name || undefined}>
          {x.order_name || '—'}
        </span>
      ),
    },
    { id: 'plant', label: 'NM chủ trì', value: (x) => x.plant, cell: (x) => <PlantBadge plant={x.plant} /> },
    { id: 'gd', label: 'Giai đoạn', value: (x) => gdCua(x), export: (x) => tenGd(gdCua(x)), cell: (x) => tenGd(gdCua(x)) },
    {
      id: 'pct',
      label: 'Tiến độ',
      value: (x) => tinhPct([so(x, pv.nm)], chonCach([so(x, pv.nm)])) ?? -1,
      export: (x) => tinhPct([so(x, pv.nm)], chonCach([so(x, pv.nm)])) ?? '',
      cell: (x) => {
        const c = chonCach([so(x, pv.nm)]);
        const v = tinhPct([so(x, pv.nm)], c);
        return v === null ? (
          <span className="text-slate-500">—</span>
        ) : (
          <div className="min-w-[110px]" title={CACH[c]}>
            <div className="flex justify-between gap-2 text-[11px]">
              <b>{fmtNum(v, 1)}%</b>
              <span className="text-slate-500">{c === 'kg' ? 'kg' : c === 'gio' ? 'giờ công' : 'lượt'}</span>
            </div>
            <ProgressBar value={v} />
          </div>
        );
      },
    },
    { id: 'kg', label: 'Khối lượng (kg)', align: 'right', value: (x) => Math.round(so(x, pv.nm)?.kg || 0), cell: (x) => (so(x, pv.nm)?.kg ? fmtNum(Math.round(so(x, pv.nm)!.kg)) : '—') },
    { id: 'due', label: 'Hạn giao', value: (x) => x.due || '', export: (x) => (x.due ? x.due.split('-').reverse().join('/') : ''), cell: (x) => <Countdown due={x.due} today={today} /> },
    {
      id: 'tt',
      label: 'Cảnh báo',
      value: (x) => (x.tt === 'DUNG' ? 'Đang dừng' : x.delay === 'TRE' ? 'Trễ' : x.delay === 'NGUY_CO' ? 'Nguy cơ' : ''),
      cell: (x) => (x.tt === 'DUNG' ? <StatusChip tone="xam">Đang dừng</StatusChip> : x.delay === 'TRE' || x.delay === 'NGUY_CO' ? <WarningChip level={x.delay} /> : <span className="text-slate-500">—</span>),
    },
  ];

  // bảng so sánh nhà máy
  const hang = (id: string, label: string, lay: (p: string) => number | undefined, ca: number | undefined, them: Partial<SoSanhHang> = {}): SoSanhHang => ({
    id,
    label,
    values: { ...Object.fromEntries(pv.duoc.map((p) => [p, lay(p)])), TONG: ca },
    ...them,
  });
  const dem = (p: string, n: Nhom) => cua(p).filter(thuoc[n]).length;
  const pctNm = (p: string) => tinhPct(cua(p).filter(chay).map((x) => so(x, p)), cach) ?? undefined;
  const tongBuoc = (p: string, k: 'cho_luot' | 'cho_kg' | 'nhan_luot') => Math.round((d?.buoc || []).filter((b) => !p || b.plant === p).reduce((t, b) => t + b[k], 0));
  const soSanh: SoSanhHang[] = [
    hang('chay', 'LSX đang chạy', (p) => dem(p, 'chay'), dem('', 'chay')),
    hang('tre', 'LSX trễ', (p) => dem(p, 'tre'), dem('', 'tre'), { tot: 'thap' }),
    hang('nguy', 'LSX nguy cơ trễ', (p) => dem(p, 'nguy'), dem('', 'nguy'), { tot: 'thap' }),
    hang('sap', 'LSX sắp giao (14 ngày)', (p) => dem(p, 'sap'), dem('', 'sap')),
    hang('dung', 'LSX đang dừng', (p) => dem(p, 'dung'), dem('', 'dung'), { tot: 'thap' }),
    hang('pct', `Tiến độ (${CACH[cach]})`, pctNm, pctNm(''), { tot: 'cao', dinhDang: (v) => `${fmtNum(v, 1)}%` }),
    hang('ck', 'Chờ làm (kg)', (p) => tongBuoc(p, 'cho_kg'), tongBuoc('', 'cho_kg')),
    hang('cl', 'Chờ làm (lượt)', (p) => tongBuoc(p, 'cho_luot'), tongBuoc('', 'cho_luot')),
    hang('nl', 'Chờ nhận (lượt)', (p) => tongBuoc(p, 'nhan_luot'), tongBuoc('', 'nhan_luot'), { tot: 'thap' }),
  ];
  const days = (ov?.days || []).map((x) => ({ ...x, n: x.d.slice(8, 10) + '/' + x.d.slice(5, 7) }));

  return (
    <div className="max-w-6xl">
      <ScopeSwitcher />
      <PageHeader
        title="Tổng quan sản xuất"
        subtitle={`Theo lệnh sản xuất. Ngày ${today ? today.split('-').reverse().join('/') : '—'}.`}
        actions={
          <>
            <div className="inline-flex items-center gap-1 text-xs" role="group" aria-label="Xem theo">
              <span className="text-slate-600 mr-1">Xem theo:</span>
              {(
                [
                  ['lsx', 'LSX'],
                  ['kg', 'Khối lượng (kg)'],
                ] as const
              ).map(([k, t]) => (
                <button
                  key={k}
                  type="button"
                  aria-pressed={theo === k}
                  onClick={() => setTheo(k)}
                  className={cn('rounded-lg border px-2.5 py-1.5 font-bold', theo === k ? 'bg-blue-600 border-blue-600 text-white' : 'bg-white border-slate-200 text-slate-700 hover:border-blue-400')}
                >
                  {t}
                </button>
              ))}
            </div>
            <button type="button" className={btnSecondary} onClick={load} disabled={loading}>
              <RefreshCw className={cn('w-3.5 h-3.5', loading && 'animate-spin')} /> Tải lại
            </button>
          </>
        }
      />
      <ErrorBox message={err} onClose={() => setErr(null)} />
      {loading && !d ? (
        <Skeleton rows={8} />
      ) : !d ? null : (
        <div className="space-y-4">
          <KpiStrip
            items={[the('chay', 'LSX đang chạy'), the('tre', 'Trong đó trễ', 'do'), the('nguy', 'Nguy cơ trễ', 'cam'), the('sap', 'Sắp giao 7 / 14 ngày'), the('dung', 'Đang dừng'), thePct]}
          />

          <Card className="p-3">
            <div className="text-xs font-bold text-slate-800 mb-2" title={GHI_CHU.gd}>
              LSX đang ở giai đoạn nào <Info className="inline w-3 h-3 -mt-0.5 text-slate-500" aria-hidden />
              <span className="font-normal text-slate-600"> · {theo === 'lsx' ? 'số LSX' : 'khối lượng, kg'}; bấm một ô để lọc danh sách</span>
            </div>
            <div className="grid grid-cols-2 sm:grid-cols-4 lg:grid-cols-6 xl:grid-cols-11 gap-1.5">
              {oGd.map((o) => (
                <button
                  key={o.id}
                  type="button"
                  aria-pressed={gdChon === o.id}
                  onClick={() => setGdChon(gdChon === o.id ? null : o.id)}
                  className={cn(
                    'flex flex-col justify-between rounded-lg border p-2 text-left min-w-0 hover:border-blue-400',
                    gdChon === o.id ? 'border-blue-600 ring-2 ring-blue-500/30' : 'border-slate-200',
                    o.list.length ? 'bg-blue-50' : 'bg-white'
                  )}
                >
                  <span className="text-[11px] leading-tight text-slate-700">{o.ten}</span>
                  <span className={cn('text-base font-black mt-1', o.list.length ? 'text-slate-900' : 'text-slate-500')}>{theo === 'lsx' ? fmtNum(o.list.length) : fmtNum(Math.round(tri(o.list, pv.nm)))}</span>
                </button>
              ))}
            </div>
          </Card>

          <div>
            <div className="text-xs font-bold text-slate-800 mb-2">
              {gdChon === null ? TEN_NHOM[nhom] : `LSX ở giai đoạn: ${tenGd(gdChon)}`}
              {pv.nm && <span className="font-normal text-slate-600"> · gồm cả lệnh do nhà máy khác chủ trì có công đoạn tại {pv.nm}; tiến độ và kg là phần của {pv.nm}</span>}
            </div>
            <DataTable
              id="tq-sx-lsx"
              rows={dsBang}
              columns={cotLsx}
              rowKey={(x) => x.code}
              exportName="Tong-quan-san-xuat-LSX"
              plantOf={(x) => x.plant}
              pageSize={10}
              empty="Không có LSX nào trong nhóm này"
            />
          </div>

          <div>
            <div className="text-xs font-bold text-slate-800 mb-2" title={GHI_CHU.ton}>
              Tồn đọng theo công đoạn <Info className="inline w-3 h-3 -mt-0.5 text-slate-500" aria-hidden />
              <span className="font-normal text-slate-600"> · tô đỏ = hàng tồn nhiều hơn năng lực 1 tuần; dấu * = còn lượt chưa có kg</span>
            </div>
            <DataTable
              id="tq-sx-ton"
              rows={buoc}
              columns={cotBuoc}
              rowKey={(b) => `${b.stage}|${b.plant}`}
              rowClass={(b) => {
                const t = tuan(b);
                return t === null ? '' : t > NGHEN ? 'bg-rose-50' : t >= SAP_NGHEN ? 'bg-amber-50' : '';
              }}
              initialSort={{ id: 'tuan', desc: true }}
              exportName="Ton-dong-cong-doan"
              plantOf={(b) => b.plant}
              pageSize={15}
              empty="Không có công đoạn nào đang tồn việc"
            />
          </div>

          <PlantCompareTable rows={soSanh} exportName="Tong-quan-san-xuat-nha-may" title="So sánh các nhà máy" />

          <details className="text-xs text-slate-700">
            <summary className="cursor-pointer font-bold text-slate-800">Cách tính các số trên trang này</summary>
            <ul className="mt-2 space-y-1 list-disc pl-5">
              <li>Đang chạy: {GHI_CHU.chay}</li>
              <li>Trễ: {GHI_CHU.tre}</li>
              <li>Nguy cơ trễ: {GHI_CHU.nguy}</li>
              <li>Sắp giao: {GHI_CHU.sap}</li>
              <li>Đang dừng: {GHI_CHU.dung}</li>
              <li>Tiến độ: {GHI_CHU.pct}</li>
              <li>Giai đoạn: {GHI_CHU.gd}</li>
              <li>Tồn đọng: {GHI_CHU.ton}</li>
            </ul>
          </details>

          <Card className="p-4">
            <div className="text-xs font-bold text-slate-800 mb-2">Sản lượng quét 14 ngày (số lượng chi tiết)</div>
            {days.length === 0 ? (
              <EmptyState text="Chưa có số quét" />
            ) : (
              <div className="h-48">
                <ResponsiveContainer width="100%" height="100%">
                  <BarChart data={days} margin={{ top: 4, right: 4, left: -16, bottom: 0 }}>
                    <CartesianGrid strokeDasharray="3 3" vertical={false} stroke="var(--chart-grid)" />
                    <XAxis dataKey="n" tick={{ fontSize: 10, fill: 'var(--chart-muted)' }} interval={1} />
                    <YAxis tick={{ fontSize: 10, fill: 'var(--chart-muted)' }} allowDecimals={false} />
                    <Tooltip formatter={(v: number) => [fmtNum(v), 'Số lượng']} labelFormatter={(l) => `Ngày ${l}`} />
                    <Bar dataKey="q" fill="rgb(var(--acc-600))" radius={[3, 3, 0, 0]} />
                  </BarChart>
                </ResponsiveContainer>
              </div>
            )}
          </Card>
        </div>
      )}
    </div>
  );
}
