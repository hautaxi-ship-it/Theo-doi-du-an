'use client';

// Dừng / tiếp tục / hủy / đổi hạn LSX: đề nghị chờ duyệt và lịch sử.
import React, { useState } from 'react';
import { Col, DataTable, PageHeader, PlantBadge, ScopeSwitcher, StatusChip, Tabs, usePhamVi } from '@/components/chung';
import { ErrorBox, btnPrimary, btnSecondary, fmtDate, fmtNum } from '@/components/common/ui';
import { fmtTime, useAction, useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';
import { DN, DN_TT, DeNghi, HopLyDo, LsxBang, trangLsx } from './common';

const chiTiet = (d: DeNghi) =>
  d.kind === 'DOI_HAN'
    ? `${d.payload.target === 'LSX' ? 'Cả LSX' : d.payload.target?.replace('CD:', 'Công đoạn ').replace('DOT:', 'Đợt ')}: ${fmtDate(d.payload.start)} – ${fmtDate(d.payload.end)} (hạn giao PO ${fmtDate(d.payload.han_po)})`
    : d.kind === 'DOI_KH'
      ? `Số lượng ${fmtNum(d.payload.qty_cu)} → ${fmtNum(d.payload.qty)} · bắt đầu ${fmtDate(d.payload.start)}`
      : '';

export function DungHuyView() {
  const pv = usePhamVi();
  const { data, error, loading, reload, setError } = useRpc<LsxBang>('lsx_bang');
  const [tab, setTab] = useState<'cho' | 'dung' | 'da'>('cho');
  const [tuChoi, setTuChoi] = useState<DeNghi | null>(null);
  const act = useAction();

  const ds = (data?.de_nghi || []).filter((d) => pv.trongPv(d.plant));
  const dung = (data?.lsx || []).filter((x) => x.tt === 'DUNG' && pv.trongPv(x.plant));
  const rows = ds.filter((d) => (tab === 'cho' ? d.status === 'CHO_DUYET' : d.status !== 'CHO_DUYET'));

  const cols: Col<DeNghi>[] = [
    {
      id: 'ma',
      label: 'LSX',
      value: (d) => d.lsx_code,
      cell: (d) => (
        <div className="max-w-[240px]">
          <a className="font-bold text-blue-700 hover:underline whitespace-nowrap" href={trangLsx(d.lsx_code)}>
            {d.lsx_code}
          </a>
          <div className="text-[11px] text-slate-600 truncate" title={d.order_name}>
            {d.order_name}
          </div>
        </div>
      ),
    },
    { id: 'nm', label: 'Nhà máy', value: (d) => d.plant, cell: (d) => <PlantBadge plant={d.plant} /> },
    {
      id: 'viec',
      label: 'Đề nghị',
      value: (d) => DN[d.kind],
      cell: (d) => (
        <div className="max-w-[260px]">
          <b>{DN[d.kind]}</b>
          {chiTiet(d) && <div className="text-[11px] text-slate-600">{chiTiet(d)}</div>}
        </div>
      ),
    },
    { id: 'ly', label: 'Lý do', value: (d) => d.reason, cell: (d) => <div className="max-w-[240px] break-words">{d.reason}</div> },
    {
      id: 'nguoi',
      label: 'Người đề nghị',
      value: (d) => d.requested_name,
      cell: (d) => (
        <div>
          {d.requested_name}
          <div className="text-[11px] text-slate-500">{fmtTime(d.requested_at)}</div>
        </div>
      ),
    },
    {
      id: 'kq',
      label: 'Kết quả',
      value: (d) => DN_TT[d.status][0],
      cell: (d) => (
        <div className="max-w-[200px]">
          <StatusChip tone={DN_TT[d.status][1]}>{DN_TT[d.status][0]}</StatusChip>
          {d.decided_name && (
            <div className="text-[11px] text-slate-600">
              {d.status === 'TU_CHOI' ? 'Từ chối bởi' : 'Duyệt bởi'} {d.decided_name} · {fmtTime(d.decided_at!)}
              {d.decide_note && `: ${d.decide_note}`}
            </div>
          )}
        </div>
      ),
    },
  ];

  return (
    <>
      <ScopeSwitcher />
      <PageHeader title="Dừng / tiếp tục / hủy LSX" subtitle="Đề nghị từ trang chi tiết LSX; TP kế hoạch nhà máy đầu mối duyệt. LSX đang dừng hoặc đã hủy không quét được tiến độ." />
      <ErrorBox message={act.error || error} onClose={() => (act.setError(null), setError(null))} />
      <Tabs
        value={tab}
        onChange={setTab}
        tabs={[
          { id: 'cho', label: 'Chờ duyệt', count: ds.filter((d) => d.status === 'CHO_DUYET').length },
          { id: 'dung', label: 'LSX đang dừng', count: dung.length },
          { id: 'da', label: 'Đã xử lý' },
        ]}
      />
      {tab === 'dung' ? (
        <DataTable
          id="lsx-dung"
          rows={data ? dung : null}
          loading={loading}
          rowKey={(x) => x.code}
          plantOf={(x) => x.plant}
          exportName="LSX-dang-dung"
          empty="Không có LSX nào đang dừng"
          columns={[
            {
              id: 'ma',
              label: 'LSX',
              value: (x) => x.code,
              cell: (x) => (
                <a className="font-bold text-blue-700 hover:underline whitespace-nowrap" href={trangLsx(x.code)}>
                  {x.code}
                </a>
              ),
            },
            { id: 'nm', label: 'Nhà máy', value: (x) => x.plant, cell: (x) => <PlantBadge plant={x.plant} /> },
            { id: 'ten', label: 'Đơn hàng', value: (x) => x.order_name },
            { id: 'han', label: 'Hạn', value: (x) => x.due_date, cell: (x) => fmtDate(x.due_date) },
            { id: 'pct', label: 'Tiến độ %', align: 'right', value: (x) => x.pct },
          ]}
        />
      ) : (
        <DataTable
          id={`de-nghi-${tab}`}
          rows={data ? rows : null}
          loading={loading}
          columns={cols}
          rowKey={(d) => d.id}
          plantOf={(d) => d.plant}
          exportName="De-nghi-LSX"
          empty="Không có đề nghị"
          actions={
            tab === 'cho'
              ? (d) =>
                  d.can_duyet ? (
                    <span className="inline-flex gap-1">
                      <button type="button" className={btnPrimary} disabled={act.busy} onClick={() => act.run(() => rpc('lsx_de_nghi_duyet', { p_id: d.id, p_ok: true })).then(async (k) => void (k && (await reload())))}>
                        Duyệt
                      </button>
                      <button type="button" className={btnSecondary} onClick={() => setTuChoi(d)}>
                        Từ chối
                      </button>
                    </span>
                  ) : (
                    <span className="text-[11px] text-slate-500">{d.mine ? 'Bạn đề nghị' : 'Chờ TP KH'}</span>
                  )
              : undefined
          }
        />
      )}
      {tuChoi && (
        <HopLyDo
          title={`Từ chối: ${DN[tuChoi.kind]} ${tuChoi.lsx_code}`}
          nut="Từ chối"
          nguyHiem
          onClose={() => setTuChoi(null)}
          onOk={async (ly) => {
            await rpc('lsx_de_nghi_duyet', { p_id: tuChoi.id, p_ok: false, p_note: ly });
            await reload();
          }}
        />
      )}
    </>
  );
}
