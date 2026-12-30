'use client';

// Danh mục "Công đoạn BOM" (0052): mỗi cột công đoạn AY–FX của BOM chuẩn thuộc giai đoạn nào, quét ở công đoạn nào.
// Mọi tính toán kế hoạch theo giai đoạn đọc bảng này.
import React, { useState } from 'react';
import { Col, DataTable, DetailDrawer, FilterBar, KpiStrip, NHA_MAY, PageHeader, PlantBadge, ScopeSwitcher, StatusChip, useFilters, usePhamVi } from '@/components/chung';
import { ErrorBox, Field, SuccessBox, btnPrimary, btnSecondary, inputCls } from '@/components/common/ui';
import { useAction, useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';

interface Cd {
  cot: string;
  tt: number;
  plant: string | null;
  xuong: string | null;
  ten: string;
  gd: number | null;
  loai: string;
  sau_giao: boolean;
  stage: string | null;
}
interface Data {
  can_edit: boolean;
  gd: { id: number; ten: string; chuan_bi: boolean }[];
  stages: string[];
  ds: Cd[];
}
const LOAI: Record<string, string> = { TRONG: 'Trong nhà máy', GC_NGOAI: 'Gia công ngoài', MUA: 'Mua ngoài', KHO: 'Kho', NGOAI_PV: 'Ngoài phạm vi' };
const MAC_DINH = { q: '', gd: '', loai: '', noi: '' };
/** cột cần công đoạn quét: công đoạn làm trong nhà máy hoặc gia công ngoài */
const canQuet = (c: Cd) => c.loai === 'TRONG' || c.loai === 'GC_NGOAI';

export function CongDoanBomView() {
  const pv = usePhamVi();
  const { data, error, loading, reload, setError } = useRpc<Data>('bom_cd_list');
  const { filters: f, set, replace, reset } = useFilters('cong-doan-bom', MAC_DINH);
  const [chon, setChon] = useState<Cd | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const tenGd = (c: Cd) => (c.sau_giao ? 'Sau giao' : c.gd ? `${c.gd}. ${data?.gd.find((g) => g.id === c.gd)?.ten || ''}` : '—');

  const trongPv = (data?.ds || []).filter((c) => !pv.nm || c.plant === pv.nm);
  const q = f.q.trim().toLowerCase();
  const ds = trongPv.filter(
    (c) =>
      (!q || `${c.cot} ${c.ten} ${c.xuong || ''} ${c.stage || ''}`.toLowerCase().includes(q)) &&
      (!f.gd || String(c.gd || (c.sau_giao ? 'sau' : '')) === f.gd) &&
      (!f.loai || c.loai === f.loai) &&
      (!f.noi || (f.noi === 'chua' ? canQuet(c) && !c.stage : !!c.stage))
  );
  const the = (id: string, label: string, loc: (c: Cd) => boolean, tone?: 'cam', noi?: string) => {
    const a = trongPv.filter(loc);
    return {
      id,
      label,
      value: a.length,
      tone: a.length ? tone : undefined,
      tach: pv.nm ? undefined : NHA_MAY.map((p) => ({ plant: p, value: a.filter((c) => c.plant === p).length })),
      onClick: noi === undefined ? undefined : () => replace({ noi: f.noi === noi ? '' : noi }),
      active: noi !== undefined && f.noi === noi,
    };
  };

  const cols: Col<Cd>[] = [
    { id: 'cot', label: 'Cột Excel', value: (c) => c.tt, export: (c) => c.cot, cell: (c) => <b className="tabular-nums">{c.cot}</b> },
    { id: 'ten', label: 'Công đoạn', value: (c) => c.ten, cell: (c) => <span className="font-semibold">{c.ten}</span> },
    { id: 'nm', label: 'Nhà máy', value: (c) => c.plant || 'Bên ngoài', cell: (c) => (c.plant ? <PlantBadge plant={c.plant} /> : 'Bên ngoài') },
    { id: 'xuong', label: 'Xưởng / tổ', value: (c) => c.xuong },
    { id: 'gd', label: 'Giai đoạn', value: (c) => c.gd || (c.sau_giao ? 14 : 99), export: tenGd, cell: tenGd },
    { id: 'loai', label: 'Loại', value: (c) => LOAI[c.loai] },
    {
      id: 'stage',
      label: 'Công đoạn quét',
      value: (c) => c.stage,
      cell: (c) => c.stage || (canQuet(c) ? <StatusChip tone="cam">Chưa nối</StatusChip> : '—'),
    },
  ];

  return (
    <>
      <ScopeSwitcher />
      <PageHeader title="Công đoạn BOM" subtitle="Cột công đoạn của BOM chuẩn (sheet ĐMVT(CHÍNH)) thuộc giai đoạn nào và quét tiến độ ở công đoạn nào. Xưởng TBDD thuộc THCK." />
      <ErrorBox message={error} onClose={() => setError(null)} />
      <SuccessBox message={ok} onClose={() => setOk(null)} />
      <KpiStrip
        loading={!data && loading}
        items={[
          the('tong', 'Công đoạn BOM', () => true),
          the('trong', 'Làm trong / gia công', canQuet),
          the('noi', 'Đã nối công đoạn quét', (c) => !!c.stage, undefined, 'roi'),
          the('chua', 'Chưa nối', (c) => canQuet(c) && !c.stage, 'cam', 'chua'),
        ]}
      />
      <FilterBar
        page="cong-doan-bom"
        filters={f}
        set={set}
        replace={replace}
        reset={reset}
        search={{ key: 'q', placeholder: 'Cột, tên, xưởng, công đoạn quét…' }}
        defs={[
          { key: 'gd', label: 'Giai đoạn', options: [...(data?.gd || []).filter((g) => !g.chuan_bi).map((g) => [String(g.id), `${g.id}. ${g.ten}`] as [string, string]), ['sau', 'Sau giao']] },
          { key: 'loai', label: 'Loại', options: Object.entries(LOAI) },
          { key: 'noi', label: 'Công đoạn quét', options: [['roi', 'Đã nối'], ['chua', 'Chưa nối']] },
        ]}
      />
      <DataTable
        id="cong-doan-bom"
        rows={data ? ds : null}
        loading={loading}
        columns={cols}
        rowKey={(c) => c.cot}
        onRowClick={data?.can_edit ? setChon : undefined}
        exportName="Cong-doan-BOM"
        plantOf={(c) => c.plant || []}
        pageSize={50}
        empty="Không có công đoạn phù hợp"
      />
      {chon && data && (
        <SuaCd
          c={chon}
          data={data}
          onClose={() => setChon(null)}
          onDone={async () => {
            setChon(null);
            setOk(`Đã lưu cột ${chon.cot}.`);
            await reload();
          }}
        />
      )}
    </>
  );
}

function SuaCd({ c, data, onClose, onDone }: { c: Cd; data: Data; onClose: () => void; onDone: () => void }) {
  const [v, setV] = useState({ ten: c.ten, plant: c.plant || '', xuong: c.xuong || '', gd: c.sau_giao ? 'sau' : c.gd ? String(c.gd) : '', loai: c.loai, stage: c.stage || '' });
  const act = useAction();
  const dat = (k: keyof typeof v) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => setV({ ...v, [k]: e.target.value });
  const coGd = v.loai !== 'KHO' && v.loai !== 'NGOAI_PV';
  const chon = (k: keyof typeof v, nhan: string, ds: [string, string][], required?: boolean) => (
    <Field label={nhan} required={required}>
      <select className={inputCls} value={v[k]} onChange={dat(k)}>
        {ds.map(([a, b]) => (
          <option key={a} value={a}>
            {b}
          </option>
        ))}
      </select>
    </Field>
  );
  return (
    <DetailDrawer
      title={`Cột ${c.cot}`}
      subtitle={c.ten}
      onClose={onClose}
      width="sm:max-w-md"
      footer={
        <>
          <button type="button" className={btnSecondary} onClick={onClose}>
            Bỏ qua
          </button>
          <button
            type="button"
            className={btnPrimary}
            disabled={act.busy || !v.ten.trim() || (coGd && !v.gd)}
            onClick={() =>
              act.run(async () => {
                await rpc('bom_cd_put', { p_cot: c.cot, p: { ...v, gd: coGd && v.gd !== 'sau' ? v.gd : '', sau_giao: coGd && v.gd === 'sau' } });
                onDone();
              })
            }
          >
            Lưu
          </button>
        </>
      }
    >
      <ErrorBox message={act.error} onClose={() => act.setError(null)} />
      <Field label="Tên công đoạn" required>
        <input className={inputCls} value={v.ten} onChange={dat('ten')} />
      </Field>
      {chon('plant', 'Nhà máy', [['', 'Bên ngoài'], ...NHA_MAY.map((p) => [p, p] as [string, string])])}
      <Field label="Xưởng / tổ">
        <input className={inputCls} value={v.xuong} onChange={dat('xuong')} />
      </Field>
      {chon('loai', 'Loại', Object.entries(LOAI), true)}
      {coGd &&
        chon('gd', 'Giai đoạn', [['', 'Chọn…'], ...data.gd.filter((g) => !g.chuan_bi).map((g) => [String(g.id), `${g.id}. ${g.ten}`] as [string, string]), ['sau', 'Sau giao (không tính hạn giao)']], true)}
      {chon('stage', 'Công đoạn quét tiến độ', [['', 'Chưa nối'], ...data.stages.map((s) => [s, s] as [string, string])])}
    </DetailDrawer>
  );
}
