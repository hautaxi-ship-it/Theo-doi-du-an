'use client';

// Danh mục "Công đoạn BOM" (0052, 0053): mỗi cột AY–FX của BOM chuẩn ("Cột BOM": khối lượng, giai đoạn, kế hoạch) ánh xạ
// nhiều-một tới "Điểm quét" (nơi xưởng thật sự quét: tổ / máy / khu vực — bảng stages).
// Mọi tính toán kế hoạch theo giai đoạn đọc bảng này.
import React, { useState } from 'react';
import { Col, DataTable, DetailDrawer, FilterBar, KpiStrip, NHA_MAY, PageHeader, PlantBadge, ScopeSwitcher, StatusChip, Tabs, useFilters, usePhamVi } from '@/components/chung';
import { ErrorBox, Field, SuccessBox, btnPrimary, btnSecondary, inputCls } from '@/components/common/ui';
import { fmtTime, useAction, useRpc } from '@/components/don-hang/common';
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
  ngung: boolean;
  stage: string | null;
}
interface Diem {
  stage: string;
  plant: string | null;
  cu: boolean;
  gd: number | null;
  n: number;
}
interface Data {
  can_edit: boolean;
  gd: { id: number; ten: string; chuan_bi: boolean }[];
  stages: string[];
  diem: Diem[];
  ds: Cd[];
}
const LOAI: Record<string, string> = { TRONG: 'Trong nhà máy', GC_NGOAI: 'Gia công ngoài', MUA: 'Mua ngoài', KHO: 'Kho', NGOAI_PV: 'Ngoài phạm vi' };
const MAC_DINH = { q: '', gd: '', loai: '', noi: '' };
/** cột cần công đoạn quét: công đoạn làm trong nhà máy hoặc gia công ngoài */
const canQuet = (c: Cd) => (c.loai === 'TRONG' || c.loai === 'GC_NGOAI') && !c.ngung;

export function CongDoanBomView() {
  const pv = usePhamVi();
  const { data, error, loading, reload, setError } = useRpc<Data>('bom_cd_list');
  const { filters: f, set, replace, reset } = useFilters('cong-doan-bom', MAC_DINH);
  const [chon, setChon] = useState<Cd | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [tab, setTab] = useState<'cot' | 'diem'>('cot');
  const [diem, setDiem] = useState<Diem | null>(null);
  const tenGd = (c: Cd) => (c.ngung ? '—' : c.sau_giao ? 'Sau giao' : c.gd ? `${c.gd}. ${data?.gd.find((g) => g.id === c.gd)?.ten || ''}` : '—');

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
    { id: 'ten', label: 'Công đoạn', value: (c) => c.ten, cell: (c) => (
      <span className="font-semibold">
        {c.ten} {c.ngung && <StatusChip tone="xam">Ngừng sử dụng</StatusChip>}
      </span>
    ) },
    { id: 'nm', label: 'Nhà máy', value: (c) => c.plant || 'Bên ngoài', cell: (c) => (c.plant ? <PlantBadge plant={c.plant} /> : 'Bên ngoài') },
    { id: 'xuong', label: 'Xưởng / tổ', value: (c) => c.xuong },
    { id: 'gd', label: 'Giai đoạn', value: (c) => c.gd || (c.sau_giao ? 14 : 99), export: tenGd, cell: tenGd },
    { id: 'loai', label: 'Loại', value: (c) => LOAI[c.loai] },
    {
      id: 'stage',
      label: 'Điểm quét',
      value: (c) => c.stage,
      cell: (c) => c.stage || (canQuet(c) ? <StatusChip tone="cam">Chưa có điểm quét</StatusChip> : '—'),
    },
  ];

  return (
    <>
      <ScopeSwitcher />
      <PageHeader title="Công đoạn BOM" subtitle="Cột BOM (sheet ĐMVT(CHÍNH)) thuộc giai đoạn nào và xưởng quét ở Điểm quét nào. Xưởng TBDD thuộc THCK." />
      <ErrorBox message={error} onClose={() => setError(null)} />
      <SuccessBox message={ok} onClose={() => setOk(null)} />
      <KpiStrip
        loading={!data && loading}
        items={[
          the('tong', 'Cột BOM', () => true),
          the('trong', 'Làm trong / gia công', canQuet),
          the('noi', 'Đã có điểm quét', (c) => !!c.stage, undefined, 'roi'),
          the('chua', 'Chưa có điểm quét', (c) => canQuet(c) && !c.stage, 'cam', 'chua'),
        ]}
      />
      <Tabs
        value={tab}
        onChange={setTab}
        tabs={[
          { id: 'cot', label: 'Cột BOM' },
          { id: 'diem', label: 'Điểm quét' },
        ]}
      />
      {tab === 'diem' && data ? (
        <DiemQuet data={data} nm={pv.nm} tenGd={tenGd} onChon={data.can_edit ? setChon : undefined} onDiem={data.can_edit ? setDiem : undefined} />
      ) : (
        <>
      <FilterBar
        page="cong-doan-bom"
        filters={f}
        set={set}
        replace={replace}
        reset={reset}
        search={{ key: 'q', placeholder: 'Cột, tên, xưởng, điểm quét…' }}
        defs={[
          { key: 'gd', label: 'Giai đoạn', options: [...(data?.gd || []).filter((g) => !g.chuan_bi).map((g) => [String(g.id), `${g.id}. ${g.ten}`] as [string, string]), ['sau', 'Sau giao']] },
          { key: 'loai', label: 'Loại', options: Object.entries(LOAI) },
          { key: 'noi', label: 'Điểm quét', options: [['roi', 'Đã có'], ['chua', 'Chưa có']] },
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
        </>
      )}
      {diem && data && (
        <SuaDiem
          d={diem}
          gd={data.gd}
          onClose={() => setDiem(null)}
          onDone={async () => {
            setDiem(null);
            setOk(`Đã lưu điểm quét ${diem.stage}.`);
            await reload();
          }}
        />
      )}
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

/** Mỗi điểm quét đang nhận những cột BOM nào; điểm gom nhiều giai đoạn được ghi rõ */
function DiemQuet({ data, nm, tenGd, onChon, onDiem }: { data: Data; nm: string; tenGd: (c: Cd) => string; onChon?: (c: Cd) => void; onDiem?: (d: Diem) => void }) {
  const hang = data.stages
    .map((s) => {
      const cot = data.ds.filter((c) => c.stage === s);
      const d = data.diem.find((x) => x.stage === s) || { stage: s, plant: null, cu: false, gd: null, n: 0 };
      const nha = d.plant || 'Bên ngoài';
      const gdCu = data.gd.find((g) => g.id === d.gd);
      const gd = d.cu && gdCu ? [`${gdCu.id}. ${gdCu.ten}`] : Array.from(new Set(cot.filter((c) => c.gd || c.sau_giao).map(tenGd)));
      return { s, cot, gd, nha, d };
    })
    .filter((h) => !nm || h.nha === nm);
  type H = (typeof hang)[number];
  const cols: Col<H>[] = [
    {
      id: 's',
      label: 'Điểm quét',
      value: (h) => h.s,
      cell: (h) => (
        <span className="flex flex-col items-start gap-1">
          <button type="button" disabled={!onDiem} onClick={() => onDiem?.(h.d)} className="font-bold text-left enabled:hover:text-blue-700">
            {h.s}
          </button>
          {h.d.cu && <StatusChip tone="xam">Điểm quét cũ – không dùng cho BOM mới</StatusChip>}
        </span>
      ),
    },
    {
      id: 'n',
      label: 'Người quét',
      align: 'right',
      value: (h) => h.d.n,
      cell: (h) => (h.d.n ? h.d.n : <StatusChip tone="cam">Chưa có người quét</StatusChip>),
    },
    { id: 'nm', label: 'Nhà máy', value: (h) => h.nha },
    {
      id: 'cot',
      label: 'Cột BOM',
      value: (h) => h.cot.length,
      export: (h) => h.cot.map((c) => `${c.cot} ${c.ten}`).join('; '),
      cell: (h) =>
        h.cot.length ? (
          <span className="flex flex-wrap gap-1">
            {h.cot.map((c) => (
              <button
                key={c.cot}
                type="button"
                disabled={!onChon}
                onClick={() => onChon?.(c)}
                className="border border-slate-200 rounded px-1.5 py-0.5 text-[11px] enabled:hover:border-blue-400"
              >
                <b>{c.cot}</b> {c.ten}
              </button>
            ))}
          </span>
        ) : (
          <span className="text-slate-500">{h.d.cu ? 'Chỉ dùng cho LSX cũ' : 'Chưa có cột nào'}</span>
        ),
    },
    {
      id: 'gd',
      label: 'Giai đoạn',
      value: (h) => h.gd.join(', '),
      cell: (h) => (
        <span className="flex flex-col items-start gap-1">
          {h.gd.join(', ') || '—'}
          {h.gd.length > 1 && <StatusChip tone="cam">{`Gom ${h.gd.length} giai đoạn`}</StatusChip>}
        </span>
      ),
    },
  ];
  return <DataTable id="diem-quet" rows={hang} columns={cols} rowKey={(h) => h.s} exportName="Diem-quet" plantOf={(h) => h.nha} pageSize={50} empty="Không có điểm quét" />;
}

function SuaCd({ c, data, onClose, onDone }: { c: Cd; data: Data; onClose: () => void; onDone: () => void }) {
  const [v, setV] = useState({ ngung: c.ngung, ten: c.ten, plant: c.plant || '', xuong: c.xuong || '', gd: c.sau_giao ? 'sau' : c.gd ? String(c.gd) : '', loai: c.loai, stage: c.stage || '' });
  const act = useAction();
  const ls = useRpc<{ id: number; cu: string | null; moi: string | null; at: string; by_name: string | null }[]>('bom_cd_lich_su', { p_cot: c.cot });
  const dat = (k: Exclude<keyof typeof v, 'ngung'>) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => setV({ ...v, [k]: e.target.value });
  const coGd = v.loai !== 'KHO' && v.loai !== 'NGOAI_PV' && !v.ngung;
  const chon = (k: Exclude<keyof typeof v, 'ngung'>, nhan: string, ds: [string, string][], required?: boolean) => (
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
      {!v.ngung && v.loai !== 'NGOAI_PV' && chon('stage', 'Điểm quét', [['', 'Chưa có điểm quét'], ...data.stages.filter((s) => !data.diem.some((d) => d.stage === s && d.cu)).map((s) => [s, s] as [string, string])])}
      <label className="flex items-start gap-2 text-xs text-slate-800 mt-2">
        <input type="checkbox" className="mt-0.5" checked={v.ngung} onChange={(e) => setV({ ...v, ngung: e.target.checked })} />
        <span>
          <b>Ngừng sử dụng</b> — BOM có đánh dấu cột này sẽ bị báo lỗi để Kỹ thuật sửa.
        </span>
      </label>
      <div className="mt-3 pt-3 border-t border-slate-100 text-xs">
        <div className="font-bold text-slate-800 mb-1">Nhật ký ánh xạ điểm quét</div>
        {!ls.data?.length && <div className="text-slate-600">{ls.loading ? 'Đang tải…' : 'Chưa đổi lần nào.'}</div>}
        <ul className="divide-y divide-slate-100">
          {ls.data?.map((n) => (
            <li key={n.id} className="py-1 text-slate-700">
              {fmtTime(n.at)} · {n.by_name || 'Hệ thống'}: {n.cu || 'chưa có'} → <b>{n.moi || 'chưa có'}</b>
            </li>
          ))}
        </ul>
      </div>
    </DetailDrawer>
  );
}

/** Đánh dấu điểm quét cũ (chỉ cho LSX cũ) và giai đoạn của nó để báo cáo cộng được */
function SuaDiem({ d, gd, onClose, onDone }: { d: Diem; gd: Data['gd']; onClose: () => void; onDone: () => void }) {
  const [cu, setCu] = useState(d.cu);
  const [g, setG] = useState(d.gd ? String(d.gd) : '');
  const act = useAction();
  return (
    <DetailDrawer
      title={d.stage}
      subtitle="Điểm quét"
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
            disabled={act.busy || (cu && !g)}
            onClick={() =>
              act.run(async () => {
                await rpc('diem_quet_put', { p_stage: d.stage, p_cu: cu, p_gd: g ? Number(g) : null });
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
      <label className="flex items-start gap-2 text-xs text-slate-800 mb-3">
        <input type="checkbox" className="mt-0.5" checked={cu} onChange={(e) => setCu(e.target.checked)} />
        <span>
          <b>Điểm quét cũ – không dùng cho BOM mới.</b> LSX cũ vẫn quét tiếp.
        </span>
      </label>
      <Field label="Giai đoạn (để báo cáo cộng được)" required={cu}>
        <select className={inputCls} value={g} onChange={(e) => setG(e.target.value)}>
          <option value="">Theo cột BOM</option>
          {gd
            .filter((x) => !x.chuan_bi)
            .map((x) => (
              <option key={x.id} value={x.id}>
                {x.id}. {x.ten}
              </option>
            ))}
        </select>
      </Field>
    </DetailDrawer>
  );
}
