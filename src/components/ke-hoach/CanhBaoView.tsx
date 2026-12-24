'use client';

// Cảnh báo trễ: cùng ngưỡng DELAY_RULES như PO, máy chủ tính (dh_delay) từ tiến độ thực tế so với lịch.
import React from 'react';
import { Col, Countdown, DataTable, FilterBar, KpiStrip, PageHeader, ProgressBar, ScopeSwitcher, WarningChip, tachNhaMay, useFilters, usePhamVi } from '@/components/chung';
import { ErrorBox, fmtDate, fmtNum } from '@/components/common/ui';
import { useRpc } from '@/components/don-hang/common';
import { Lsx, LsxBang, NhanNm, OLsx, TtChip, trangLsx } from './common';

/** % đáng lẽ phải đạt hôm nay theo lịch bắt đầu – hạn */
function keHoach(x: Lsx, today: string) {
  if (!x.due_date) return null;
  const a = Date.parse(x.start_date || x.created_at.slice(0, 10));
  const b = Date.parse(x.due_date);
  return b > a ? Math.round(Math.min(1, Math.max(0, (Date.parse(today) - a) / (b - a))) * 100) : null;
}

export function CanhBaoView() {
  const pv = usePhamVi();
  const { data, error, loading, setError } = useRpc<LsxBang>('lsx_bang');
  const { filters: f, set, replace, reset } = useFilters('lsx-canh-bao', { q: '', muc: '' });
  const ds = (data?.lsx || []).filter((x) => (x.delay === 'TRE' || x.delay === 'NGUY_CO') && x.tt !== 'HOAN_THANH' && pv.trongPv(x.plant));
  const q = f.q.trim().toLowerCase();
  const rows = ds.filter((x) => (!f.muc || x.delay === f.muc) && (!q || `${x.code} ${x.order_name} ${x.po}`.toLowerCase().includes(q)));
  const the = (id: string, label: string, muc: string, tone: 'do' | 'cam') => ({
    id,
    label,
    tone,
    value: ds.filter((x) => x.delay === muc).length,
    active: f.muc === muc,
    onClick: () => set('muc', f.muc === muc ? '' : muc),
    tach: tachNhaMay(pv, (p) => ds.filter((x) => x.plant === p && x.delay === muc).length),
  });
  const cols: Col<Lsx>[] = [
    { id: 'code', label: 'LSX', value: (x) => x.code, cell: (x) => <OLsx x={x} /> },
    { id: 'nm', label: 'Nhà máy', value: (x) => x.plant, cell: (x) => <NhanNm x={x} /> },
    { id: 'muc', label: 'Mức', value: (x) => (x.delay === 'TRE' ? 'Trễ hạn' : 'Nguy cơ trễ'), cell: (x) => <WarningChip level={x.delay} /> },
    { id: 'tt', label: 'Trạng thái', cell: (x) => <TtChip tt={x.tt} /> },
    {
      id: 'han',
      label: 'Hạn',
      value: (x) => x.due_date,
      export: (x) => fmtDate(x.due_date),
      cell: (x) => (
        <div>
          <span className="whitespace-nowrap">{fmtDate(x.due_date)}</span>
          <div>
            <Countdown due={x.due_date} today={data!.today} />
          </div>
        </div>
      ),
    },
    {
      id: 'pct',
      label: 'Thực tế',
      value: (x) => x.pct,
      cell: (x) => (
        <div className="w-24">
          <ProgressBar value={x.pct} />
          <div className="text-[11px] text-slate-600">{fmtNum(x.pct)}%</div>
        </div>
      ),
    },
    { id: 'kh', label: 'Theo lịch %', align: 'right', value: (x) => keHoach(x, data!.today), cell: (x) => fmtNum(keHoach(x, data!.today)) },
    { id: 'po', label: 'PO', value: (x) => x.po },
  ];
  return (
    <>
      <ScopeSwitcher />
      <PageHeader title="Cảnh báo trễ" subtitle="Trễ: quá hạn mà chưa xong. Nguy cơ: còn ít ngày mà tiến độ thấp, hoặc chậm hơn lịch quá ngưỡng (cùng ngưỡng như PO)." />
      <ErrorBox message={error} onClose={() => setError(null)} />
      <KpiStrip loading={!data && loading} items={[the('tre', 'Trễ hạn', 'TRE', 'do'), the('nguy', 'Nguy cơ trễ', 'NGUY_CO', 'cam')]} />
      <FilterBar page="lsx-canh-bao" filters={f} set={set} replace={replace} reset={reset} search={{ key: 'q', placeholder: 'Mã LSX, đơn hàng, PO…' }} defs={[{ key: 'muc', label: 'Mức', options: [['TRE', 'Trễ hạn'], ['NGUY_CO', 'Nguy cơ trễ']] }]} />
      <DataTable
        id="lsx-canh-bao"
        rows={data ? rows : null}
        loading={loading}
        columns={cols}
        rowKey={(x) => x.code}
        onRowClick={(x) => window.location.assign(trangLsx(x.code))}
        exportName="LSX-tre"
        plantOf={(x) => x.plant}
        initialSort={{ id: 'han' }}
        empty="Không có LSX trễ hay nguy cơ trễ"
      />
    </>
  );
}
