'use client';

// Báo cáo lỗi (lệnh F): số lệnh và SL làm lại theo nhà máy gây lỗi × công đoạn / nguyên nhân / tháng; danh sách xuất Excel.
import React, { useMemo, useState } from 'react';
import Link from 'next/link';
import { Col, DataTable, KpiStrip, NHA_MAY, PageHeader, PlantBadge, PlantCompareTable, ScopeSwitcher, StatusChip, usePhamVi } from '@/components/chung';
import { ErrorBox, Field, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { useRpc } from '@/components/don-hang/common';
import { trangLsx } from './common';
import { CACH_LAM, FDong, NHOM_LOI } from './LsxF';

const tong = (ds: FDong[]) => ds.reduce((s, x) => s + Number(x.qty), 0);
const thang = (x: FDong) => `${x.created_at.slice(5, 7)}/${x.created_at.slice(0, 4)}`;
const nmGay = (x: FDong) => x.nm_gay || 'Bên ngoài';

export function BaoCaoLoiView() {
  const pv = usePhamVi();
  const nay = new Date().toLocaleDateString('en-CA');
  const [tu, setTu] = useState(`${nay.slice(0, 4)}-01-01`);
  const [den, setDen] = useState(nay);
  const [do_, setDo] = useState<'lenh' | 'sl'>('lenh');
  const { data, error, loading, setError } = useRpc<FDong[]>('lsx_f_bc', { p_tu: tu || null, p_den: den || null });
  const ds = useMemo(() => (data || []).filter((x) => !pv.nm || nmGay(x) === pv.nm), [data, pv.nm]);
  const so = (a: FDong[]) => (do_ === 'lenh' ? a.length : tong(a));

  const bang = (title: string, ten: string, khoa: (x: FDong) => string) => {
    const nhom = Array.from(new Set((data || []).map(khoa))).sort((a, b) => a.localeCompare(b, 'vi'));
    return (
      <PlantCompareTable
        title={title}
        exportName={ten}
        rows={nhom.map((g) => {
          const cua = (data || []).filter((x) => khoa(x) === g);
          return {
            id: g,
            label: g,
            values: Object.fromEntries([...NHA_MAY.map((p) => [p, so(cua.filter((x) => x.nm_gay === p))]), ['TONG', so(cua)]]),
            tot: 'thap' as const,
          };
        })}
      />
    );
  };
  const the = (id: string, label: string, loc: (x: FDong) => boolean, gia: (a: FDong[]) => number, tone?: 'do' | 'cam') => {
    const a = ds.filter(loc);
    return {
      id,
      label,
      tone: gia(a) ? tone : undefined,
      value: fmtNum(gia(a)),
      tach: pv.nm ? undefined : NHA_MAY.map((p) => ({ plant: p, value: fmtNum(gia(a.filter((x) => x.nm_gay === p))) })),
    };
  };

  const cols: Col<FDong>[] = [
    {
      id: 'code',
      label: 'Lệnh F',
      value: (x) => x.code,
      cell: (x) => (
        <Link href={trangLsx(x.code)} className="font-bold text-blue-700 hover:underline whitespace-nowrap">
          {x.code}
        </Link>
      ),
    },
    { id: 'goc', label: 'LSX gốc', value: (x) => x.origin, cell: (x) => <span className="whitespace-nowrap">{x.origin}</span> },
    { id: 'gay', label: 'NM gây lỗi', value: nmGay, cell: (x) => (x.nm_gay ? <PlantBadge plant={x.nm_gay} /> : 'Bên ngoài') },
    { id: 'dau', label: 'NM đầu mối', value: (x) => x.plant, cell: (x) => <PlantBadge plant={x.plant} />, hidden: true },
    { id: 'ct', label: 'Chi tiết', value: (x) => x.part_code || x.part_name },
    { id: 'sl', label: 'SL lỗi', align: 'right', value: (x) => Number(x.qty), cell: (x) => fmtNum(x.qty) },
    { id: 'cd', label: 'Công đoạn gây lỗi', value: (x) => x.stage_gay },
    { id: 'nhom', label: 'Nguyên nhân', value: (x) => NHOM_LOI[x.nhom] },
    { id: 'cach', label: 'Cách làm lại', value: (x) => CACH_LAM[x.cach], hidden: true },
    { id: 'mo', label: 'Mô tả', value: (x) => x.mo_ta, hidden: true },
    { id: 'phi', label: 'Ghi chú chi phí', value: (x) => x.chi_phi, hidden: true },
    { id: 'ngay', label: 'Ngày lập', value: (x) => x.created_at, export: (x) => fmtDate(x.created_at), cell: (x) => <span className="whitespace-nowrap">{fmtDate(x.created_at)}</span> },
    {
      id: 'tt',
      label: 'Trạng thái',
      value: (x) => (x.xong ? 'Đã làm xong' : x.tre ? 'Trễ LSX gốc' : 'Đang làm'),
      cell: (x) => <StatusChip tone={x.xong ? 'xong' : x.tre ? 'do' : 'cam'}>{x.xong ? 'Đã làm xong' : x.tre ? 'Trễ LSX gốc' : 'Đang làm'}</StatusChip>,
    },
  ];

  return (
    <>
      <ScopeSwitcher />
      <PageHeader title="Báo cáo lỗi (lệnh F)" subtitle="Tính theo nhà máy gây lỗi; không kể lệnh F đã hủy. Phạm vi nhà máy lọc thẻ và danh sách." />
      <ErrorBox message={error} onClose={() => setError(null)} />
      <div className="flex flex-wrap items-end gap-2 mb-3">
        <Field label="Từ ngày">
          <input type="date" className={inputCls} value={tu} onChange={(e) => setTu(e.target.value)} />
        </Field>
        <Field label="Đến ngày">
          <input type="date" className={inputCls} value={den} onChange={(e) => setDen(e.target.value)} />
        </Field>
        <Field label="Bảng so sánh hiện">
          <select className={inputCls} value={do_} onChange={(e) => setDo(e.target.value as 'lenh' | 'sl')}>
            <option value="lenh">Số lệnh F</option>
            <option value="sl">Số lượng làm lại</option>
          </select>
        </Field>
      </div>
      <KpiStrip
        loading={!data && loading}
        items={[
          the('n', 'Lệnh F', () => true, (a) => a.length),
          the('sl', 'SL làm lại', () => true, tong),
          the('dang', 'Đang làm', (x) => !x.xong, (a) => a.length, 'cam'),
          the('tre', 'Trễ LSX gốc', (x) => x.tre, (a) => a.length, 'do'),
        ]}
      />
      {!!data?.length && (
        <div className="space-y-3 mb-3">
          {bang('Theo nguyên nhân', 'Loi-theo-nguyen-nhan', (x) => NHOM_LOI[x.nhom])}
          {bang('Theo công đoạn gây lỗi', 'Loi-theo-cong-doan', (x) => x.stage_gay)}
          {bang('Theo tháng', 'Loi-theo-thang', thang)}
        </div>
      )}
      <DataTable id="bc-loi" rows={data ? ds : null} loading={loading} columns={cols} rowKey={(x) => x.code} exportName="Bao-cao-loi" plantOf={(x) => (x.nm_gay && (NHA_MAY as readonly string[]).includes(x.nm_gay) ? x.nm_gay : x.plant)} empty="Chưa có lệnh F trong kỳ" />
    </>
  );
}
