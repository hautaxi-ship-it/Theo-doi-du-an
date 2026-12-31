'use client';

// Hàng đợi duyệt của TP kế hoạch: LSX nháp đã trình và Đề xuất LSX theo chỉ đạo BLĐ; duyệt / từ chối hàng loạt.
import React, { useState } from 'react';
import { Col, DataTable, PageHeader, PlantBadge, ScopeSwitcher, StatusChip, Tabs, usePhamVi } from '@/components/chung';
import { ErrorBox, SuccessBox, btnPrimary, btnSecondary, fmtDate, fmtNum } from '@/components/common/ui';
import { fmtTime, useAction, useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';
import { KhChoDuyet } from './KhChoDuyet';
import { DN_TT, HopLyDo, LOAI, LsxBang, NGUON, slLsx, trangLsx, chuVuot, lyDoVuot } from './common';

interface Viec {
  key: string;
  loai: 'LSX' | 'DX';
  id: string;
  plant: string;
  ma: string;
  ten: string;
  nguon: string;
  qty: number | string | null;
  han: string | null;
  nguoi: string;
  luc: string;
  duoc: boolean;
  tt: string;
  ghiChu: string;
  vuot?: { nhan: string; lyDo: string };
}

export function DeXuatView() {
  const pv = usePhamVi();
  const { data, error, loading, reload, setError } = useRpc<LsxBang>('lsx_bang');
  const [tab, setTab] = useState<'cho' | 'da'>('cho');
  const [chon, setChon] = useState<Set<string>>(new Set());
  const [tuChoi, setTuChoi] = useState(false);
  const [ok, setOk] = useState<string | null>(null);
  const act = useAction();

  const tatCa: Viec[] = [
    ...(data?.lsx || [])
      .filter((x) => x.tt === 'CHO_DUYET')
      .map((x) => ({
        key: x.code,
        loai: 'LSX' as const,
        id: x.code,
        plant: x.plant,
        ma: x.code,
        ten: x.order_name,
        nguon: x.po || x.req_no || NGUON[x.src],
        qty: x.hm.length > 1 ? slLsx(x) : x.qty,
        han: x.due_date,
        nguoi: x.submitted_name || x.created_name || '',
        luc: x.submitted_at || x.created_at,
        duoc: x.can_duyet,
        tt: 'CHO_DUYET',
        ghiChu: '',
        vuot: chuVuot(x) ? { nhan: chuVuot(x)!, lyDo: lyDoVuot(x) } : undefined,
      })),
    ...(data?.de_xuat || []).map((d) => ({
      key: d.id,
      loai: 'DX' as const,
      id: d.id,
      plant: d.plant,
      ma: d.lsx_code || `Đề xuất ${d.plant}-${d.line} · ${LOAI[d.kind]}`,
      ten: d.order_name,
      nguon: d.purpose,
      qty: null,
      han: null,
      nguoi: d.created_name,
      luc: d.created_at,
      duoc: d.can_duyet,
      tt: d.status,
      ghiChu: d.reject_reason || (d.decided_name ? `Duyệt bởi ${d.decided_name}` : ''),
    })),
  ].filter((v) => pv.trongPv(v.plant));
  const rows = tatCa.filter((v) => (tab === 'cho' ? v.tt === 'CHO_DUYET' : v.tt !== 'CHO_DUYET'));
  const duocChon = rows.filter((v) => v.duoc);
  const daChon = duocChon.filter((v) => chon.has(v.key));

  const xuLy = async (ds: Viec[], dongY: boolean, lyDo?: string) => {
    const loi: string[] = [];
    let n = 0;
    for (const v of ds) {
      try {
        if (v.loai === 'LSX') await rpc('lsx_duyet', { p_code: v.id, p_ok: dongY, p_reason: lyDo });
        else if (dongY) await rpc('lsx_proposal_approve', { p_id: v.id });
        else await rpc('lsx_proposal_reject', { p_id: v.id, p_reason: lyDo });
        n++;
      } catch (e) {
        loi.push(`${v.ma}: ${(e as Error).message}`);
      }
    }
    setChon(new Set());
    await reload();
    if (n) setOk(`Đã ${dongY ? 'duyệt' : 'từ chối'} ${n} mục.`);
    if (loi.length) throw new Error(loi.join(' · '));
  };

  const cols: Col<Viec>[] = [
    ...(tab === 'cho' && duocChon.length
      ? [
          {
            id: 'chon',
            label: 'Chọn',
            cell: (v: Viec) => (
              <input
                type="checkbox"
                aria-label={`Chọn ${v.ma}`}
                disabled={!v.duoc}
                checked={chon.has(v.key)}
                onClick={(e) => e.stopPropagation()}
                onChange={(e) =>
                  setChon((s) => {
                    const n = new Set(s);
                    if (e.target.checked) n.add(v.key);
                    else n.delete(v.key);
                    return n;
                  })
                }
              />
            ),
          },
        ]
      : []),
    {
      id: 'ma',
      label: 'LSX / đề xuất',
      value: (v) => v.ma,
      cell: (v) => (
        <div className="max-w-[260px]">
          {v.loai === 'LSX' || v.tt === 'DA_DUYET' ? (
            <a className="font-bold text-blue-700 hover:underline whitespace-nowrap" href={trangLsx(v.ma)}>
              {v.ma}
            </a>
          ) : (
            <span className="font-bold text-slate-800">{v.ma}</span>
          )}
          {v.ten && (
            <div className="text-[11px] text-slate-600 truncate" title={v.ten}>
              {v.ten}
            </div>
          )}
          {v.vuot && (
            <div className="mt-1 space-y-0.5">
              <StatusChip tone="cam">{v.vuot.nhan}</StatusChip>
              <div className="text-[11px] font-semibold text-slate-800">{v.vuot.lyDo}</div>
            </div>
          )}
        </div>
      ),
    },
    { id: 'nm', label: 'Nhà máy', value: (v) => v.plant, cell: (v) => <PlantBadge plant={v.plant} /> },
    {
      id: 'nguon',
      label: 'PO / mục đích',
      value: (v) => v.nguon,
      cell: (v) => (
        <div className="max-w-[240px] line-clamp-2" title={v.nguon}>
          {v.nguon}
        </div>
      ),
    },
    { id: 'qty', label: 'SL', align: 'right', value: (v) => v.qty, cell: (v) => (typeof v.qty === 'string' ? v.qty : fmtNum(v.qty, 2)) },
    { id: 'han', label: 'Hạn', value: (v) => v.han, cell: (v) => fmtDate(v.han) },
    {
      id: 'nguoi',
      label: 'Người trình',
      value: (v) => v.nguoi,
      cell: (v) => (
        <div>
          {v.nguoi}
          <div className="text-[11px] text-slate-500">{fmtTime(v.luc)}</div>
        </div>
      ),
    },
    ...(tab === 'da'
      ? [
          {
            id: 'kq',
            label: 'Kết quả',
            value: (v: Viec) => DN_TT[v.tt]?.[0],
            cell: (v: Viec) => (
              <div className="max-w-[200px]">
                <StatusChip tone={DN_TT[v.tt][1]}>{DN_TT[v.tt][0]}</StatusChip>
                <div className="text-[11px] text-slate-600">{v.ghiChu}</div>
              </div>
            ),
          },
        ]
      : []),
  ];

  return (
    <>
      <ScopeSwitcher />
      <PageHeader title="Đề xuất LSX chờ duyệt" subtitle="TP kế hoạch nhà máy đầu mối duyệt. Không tự duyệt mục do chính mình lập hoặc trình." />
      <ErrorBox message={act.error || error} onClose={() => (act.setError(null), setError(null))} />
      <SuccessBox message={ok} onClose={() => setOk(null)} />
      <KhChoDuyet trongPv={pv.trongPv} />
      <Tabs
        value={tab}
        onChange={(t) => (setTab(t), setChon(new Set()))}
        tabs={[
          { id: 'cho', label: 'Chờ duyệt', count: tatCa.filter((v) => v.tt === 'CHO_DUYET').length },
          { id: 'da', label: 'Đề xuất BLĐ đã xử lý' },
        ]}
      />
      {tab === 'cho' && duocChon.length > 0 && (
        <div className="flex flex-wrap items-center gap-2 mb-2">
          <button type="button" className={btnSecondary} onClick={() => setChon(daChon.length === duocChon.length ? new Set() : new Set(duocChon.map((v) => v.key)))}>
            {daChon.length === duocChon.length ? 'Bỏ chọn' : `Chọn tất cả (${duocChon.length})`}
          </button>
          <button type="button" className={btnPrimary} disabled={act.busy || !daChon.length} onClick={() => act.run(() => xuLy(daChon, true))}>
            Duyệt {daChon.length || ''}
          </button>
          <button type="button" className={btnSecondary} disabled={act.busy || !daChon.length} onClick={() => setTuChoi(true)}>
            Từ chối {daChon.length || ''}
          </button>
        </div>
      )}
      <DataTable id={`de-xuat-${tab}`} rows={data ? rows : null} loading={loading} columns={cols} rowKey={(v) => v.key} plantOf={(v) => v.plant} rowClass={(v) => (v.vuot ? 'bg-amber-50' : '')} exportName="De-xuat-LSX" empty="Không có mục nào" />
      {tuChoi && <HopLyDo title={`Từ chối ${daChon.length} mục`} nut="Từ chối" nguyHiem onClose={() => setTuChoi(false)} onOk={(ly) => xuLy(daChon, false, ly)} />}
    </>
  );
}
