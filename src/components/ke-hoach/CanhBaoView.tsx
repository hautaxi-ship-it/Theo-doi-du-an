'use client';

// Cảnh báo trễ: cùng ngưỡng DELAY_RULES như PO, máy chủ tính (dh_delay) từ tiến độ thực tế so với lịch.
import React from 'react';
import { Col, Countdown, DataTable, FilterBar, KpiStrip, PageHeader, ProgressBar, ScopeSwitcher, WarningChip, tachNhaMay, useFilters, usePhamVi } from '@/components/chung';
import { ErrorBox, fmtDate, fmtNum } from '@/components/common/ui';
import { useRpc } from '@/components/don-hang/common';
import { HangMuc, Lsx, LsxBang, NhanNm, OLsx, TtChip, trangLsx } from './common';

/** Một dòng cảnh báo: một hạng mục của LSX (LSX không theo hạng mục PO thì cả LSX) */
interface Dong {
  key: string;
  x: Lsx;
  h?: HangMuc;
  delay: string;
  due: string | null;
  pct: number;
}
const laTre = (d: string | null) => d === 'TRE' || d === 'NGUY_CO';
function dongCanhBao(x: Lsx): Dong[] {
  if (!x.hm.length) return laTre(x.delay) && x.tt !== 'HOAN_THANH' ? [{ key: x.code, x, delay: x.delay!, due: x.due_date, pct: x.pct }] : [];
  return x.hm.filter((h) => laTre(h.delay) && x.tt !== 'HOAN_THANH').map((h) => ({ key: `${x.code}|${h.line_id}`, x, h, delay: h.delay!, due: h.due, pct: h.pct }));
}

/** % đáng lẽ phải đạt hôm nay theo lịch bắt đầu – hạn */
function keHoach(r: Dong, today: string) {
  if (!r.due) return null;
  const a = Date.parse(r.x.start_date || r.x.created_at.slice(0, 10));
  const b = Date.parse(r.due);
  return b > a ? Math.round(Math.min(1, Math.max(0, (Date.parse(today) - a) / (b - a))) * 100) : null;
}

export function CanhBaoView() {
  const pv = usePhamVi();
  const { data, error, loading, setError } = useRpc<LsxBang>('lsx_bang');
  const { filters: f, set, replace, reset } = useFilters('lsx-canh-bao', { q: '', muc: '' });
  const ds = (data?.lsx || []).filter((x) => pv.trongPv(x.plant)).flatMap(dongCanhBao);
  const q = f.q.trim().toLowerCase();
  const rows = ds.filter((r) => (!f.muc || r.delay === f.muc) && (!q || `${r.x.code} ${r.x.order_name} ${r.x.po} ${r.h?.po_no || ''} ${r.h?.name || ''}`.toLowerCase().includes(q)));
  const the = (id: string, label: string, muc: string, tone: 'do' | 'cam') => ({
    id,
    label,
    tone,
    value: ds.filter((r) => r.delay === muc).length,
    active: f.muc === muc,
    onClick: () => set('muc', f.muc === muc ? '' : muc),
    tach: tachNhaMay(pv, (p) => ds.filter((r) => r.x.plant === p && r.delay === muc).length),
  });
  const cols: Col<Dong>[] = [
    { id: 'code', label: 'LSX', value: (r) => r.x.code, cell: (r) => <OLsx x={r.x} /> },
    {
      id: 'hm',
      label: 'Hạng mục',
      value: (r) => r.h?.name || '',
      cell: (r) =>
        r.h ? (
          <div className="min-w-[140px] max-w-[240px]">
            <div className="font-semibold break-words">
              {r.x.gom ? `${r.h.po_no} · ` : ''}
              {r.h.name}
            </div>
            <div className="text-[11px] text-slate-600">
              {fmtNum(r.h.qty, 2)} {r.h.unit}
              {!r.x.gom && r.x.hm.length > 1 && ` · LSX trễ ${r.x.n_tre}/${r.x.hm.length} hạng mục`}
            </div>
          </div>
        ) : (
          '—'
        ),
    },
    { id: 'nm', label: 'Nhà máy', value: (r) => r.x.plant, cell: (r) => <NhanNm x={r.x} /> },
    { id: 'muc', label: 'Mức', value: (r) => (r.delay === 'TRE' ? 'Trễ hạn' : 'Nguy cơ trễ'), cell: (r) => <WarningChip level={r.delay} /> },
    { id: 'tt', label: 'Trạng thái', cell: (r) => <TtChip tt={r.x.tt} /> },
    {
      id: 'han',
      label: 'Hạn',
      value: (r) => r.due,
      export: (r) => fmtDate(r.due),
      cell: (r) => (
        <div>
          <span className="whitespace-nowrap">{fmtDate(r.due)}</span>
          <div>
            <Countdown due={r.due} today={data!.today} />
          </div>
        </div>
      ),
    },
    {
      id: 'pct',
      label: 'Thực tế',
      value: (r) => r.pct,
      cell: (r) => (
        <div className="w-24">
          <ProgressBar value={r.pct} />
          <div className="text-[11px] text-slate-600">{fmtNum(r.pct)}%</div>
        </div>
      ),
    },
    { id: 'kh', label: 'Theo lịch %', align: 'right', value: (r) => keHoach(r, data!.today), cell: (r) => fmtNum(keHoach(r, data!.today)) },
    { id: 'po', label: 'PO', value: (r) => (r.x.gom ? r.h?.po_no || '' : r.x.po), cell: (r) => <span className="whitespace-nowrap">{(r.x.gom ? r.h?.po_no : r.x.po) || '—'}</span> },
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
        rowKey={(r) => r.key}
        onRowClick={(r) => window.location.assign(trangLsx(r.x.code))}
        exportName="LSX-tre"
        plantOf={(r) => r.x.plant}
        initialSort={{ id: 'han' }}
        empty="Không có LSX trễ hay nguy cơ trễ"
      />
    </>
  );
}
