'use client';

// Quản trị đơn hàng › Dự báo / Hợp đồng khung (0045): sản lượng dự báo theo khách × sản phẩm × tháng, có phiên bản.
import React, { useMemo, useState } from 'react';
import Link from 'next/link';
import { Col, DataTable, DetailDrawer, EmptyState, KpiStrip, PageHeader, PlantBadge, ScopeSwitcher, Skeleton, StatusChip, tachNhaMay, usePhamVi } from '@/components/chung';
import { Card, ErrorBox, Field, btnPrimary, btnSecondary, fmtNum, inputCls } from '@/components/common/ui';
import { fmtTime, td, th, useAction, useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { DhLists } from '@/types';

interface DuBao {
  id: number;
  customer_id: number;
  customer: string;
  plant: string;
  hd_no: string | null;
  ver: number;
  at: string;
  by_name: string;
  reason: string;
  gia: Record<string, { usd: number | null; vnd: number | null }> | null;
}
interface Dong {
  customer_id: number;
  customer: string;
  plant: string;
  sp_code: string;
  sp_name: string;
  unit: string;
  thang: string;
  du_bao: number;
  po: number;
  lsx: number;
  sx: number;
  giao: number;
  canh_bao: 'VUOT' | 'THIEU' | null;
}
interface Bang {
  tu: string;
  thang: number;
  today: string;
  cfg: { nguong_pct: number; con_ngay: number };
  can_sua: boolean;
  can_gia: boolean;
  du_bao: DuBao[];
  rows: Dong[];
}
export interface SanPham {
  code: string;
  name: string;
  unit: string;
  line: string | null;
  bo_kien: number | null;
  kien_20: number | null;
  kien_40: number | null;
}
interface Nhom {
  key: string;
  dau: Dong;
  thang: Record<string, Dong>;
}

const themThang = (m: string, n: number) => {
  const [y, mm] = m.split('-').map(Number);
  const d = new Date(y, mm - 1 + n, 1);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-01`;
};
const tenThang = (m: string) => `${m.slice(5, 7)}/${m.slice(0, 4)}`;
const pct = (po: number, fc: number) => (fc > 0 ? Math.round((100 * po) / fc) : null);
const CB = { VUOT: ['PO vượt dự báo', 'do'], THIEU: ['PO dưới ngưỡng dự báo', 'cam'] } as const;

export function DuBaoView() {
  const pv = usePhamVi();
  const [tu, setTu] = useState(() => new Date().toLocaleDateString('en-CA').slice(0, 7));
  const [soThang, setSoThang] = useState(3);
  const { data, error, loading, reload, setError } = useRpc<Bang>('du_bao_bang', { p: { tu: `${tu}-01`, thang: soThang } });
  const [mo, setMo] = useState<string | null>(null);
  const [sua, setSua] = useState<DuBao | 'moi' | null>(null);
  const [lichSu, setLichSu] = useState<DuBao | null>(null);
  const [spXem, setSpXem] = useState('');
  const [canhBao, setCanhBao] = useState<'' | 'VUOT' | 'THIEU'>('');
  const [bao, setBao] = useState<{ code: string; cu: number; moi: number; kieu: string }[]>([]);

  const months = useMemo(() => Array.from({ length: data?.thang || soThang }, (_, i) => themThang(data?.tu || `${tu}-01`, i)), [data, soThang, tu]);
  const rows = (data?.rows || []).filter((r) => pv.trongPv(r.plant));
  const nhom = useMemo(() => {
    const m = new Map<string, Nhom>();
    for (const r of rows) {
      const key = `${r.customer_id}|${r.plant}|${r.sp_code}`;
      if (!m.has(key)) m.set(key, { key, dau: r, thang: {} });
      m.get(key)!.thang[r.thang] = r;
    }
    return Array.from(m.values());
  }, [rows]);
  const hien = canhBao ? nhom.filter((n) => Object.values(n.thang).some((r) => r.canh_bao === canhBao)) : nhom;
  const spDs = Array.from(new Map(rows.map((r) => [r.sp_code, r.sp_name])).entries()).sort();
  const sp = spDs.some(([c]) => c === spXem) ? spXem : spDs[0]?.[0] || '';
  const bieuDo = months.map((m) => {
    const ds = rows.filter((r) => r.sp_code === sp && r.thang === m);
    return { m, fc: ds.reduce((s, r) => s + r.du_bao, 0), po: ds.reduce((s, r) => s + r.po, 0) };
  });
  const dinh = Math.max(1, ...bieuDo.flatMap((b) => [b.fc, b.po]));
  const dem = (f: (r: Dong) => boolean, p?: string) => new Set(rows.filter((r) => (!p || r.plant === p) && f(r)).map((r) => `${r.customer_id}|${r.plant}|${r.sp_code}`)).size;
  const the = (id: string, label: string, f: (r: Dong) => boolean, tone?: 'do' | 'cam', cb?: 'VUOT' | 'THIEU') => ({
    id,
    label,
    tone,
    value: dem(f),
    active: !!cb && canhBao === cb,
    onClick: cb ? () => setCanhBao(canhBao === cb ? '' : cb) : undefined,
    tach: tachNhaMay(pv, (p) => dem(f, p)),
  });

  const cols: Col<Nhom>[] = [
    {
      id: 'kh',
      label: 'Khách hàng · Sản phẩm',
      value: (n) => `${n.dau.customer} ${n.dau.sp_code}`,
      cell: (n) => (
        <div className="min-w-[180px] max-w-[280px]">
          <div className="font-semibold text-slate-800 truncate" title={n.dau.customer}>
            {n.dau.customer}
          </div>
          <div className="text-[11px] text-slate-600 truncate" title={`${n.dau.sp_code} · ${n.dau.sp_name}`}>
            {n.dau.sp_code} · {n.dau.sp_name}
          </div>
        </div>
      ),
    },
    { id: 'nm', label: 'Nhà máy', value: (n) => n.dau.plant, cell: (n) => <PlantBadge plant={n.dau.plant} /> },
    ...months.map(
      (m): Col<Nhom> => ({
        id: m,
        label: `T${tenThang(m)}`,
        align: 'right',
        value: (n) => n.thang[m]?.du_bao ?? 0,
        export: (n) => `${n.thang[m]?.po || 0} / ${n.thang[m]?.du_bao || 0}`,
        cell: (n) => {
          const r = n.thang[m];
          if (!r) return <span className="text-slate-500">—</span>;
          const p = pct(r.po, r.du_bao);
          return (
            <div className="whitespace-nowrap">
              <div className="font-semibold text-slate-800">{fmtNum(r.du_bao)}</div>
              <div className={cn('text-[11px]', r.canh_bao === 'VUOT' ? 'text-rose-700 font-bold' : r.canh_bao === 'THIEU' ? 'text-amber-700 font-bold' : 'text-slate-600')}>
                PO {fmtNum(r.po)}
                {p !== null && ` · ${p}%`}
              </div>
            </div>
          );
        },
      })
    ),
  ];
  const chon = nhom.find((n) => n.key === mo);
  const dbCua = (d: Dong) => data?.du_bao.find((x) => x.customer_id === d.customer_id && x.plant === d.plant);
  const dsDb = (data?.du_bao || []).filter((d) => pv.trongPv(d.plant));

  return (
    <>
      <PageHeader
        title="Dự báo / Hợp đồng khung"
        subtitle="Sản lượng dự báo theo khách, sản phẩm, tháng; PO tính theo tháng của hạn giao."
        actions={
          data?.can_sua && (
            <button type="button" className={btnPrimary} onClick={() => setSua('moi')}>
              Lập dự báo mới
            </button>
          )
        }
      />
      <ScopeSwitcher />
      <ErrorBox message={error} onClose={() => setError(null)} />
      {bao.length > 0 && (
        <Card className="p-3 mb-3 text-xs">
          <b>Dự báo đổi ảnh hưởng {bao.length} lệnh:</b>
          {bao.map((b) => (
            <div key={b.code}>
              <Link href={`/ke-hoach/lsx/${b.code}`} className="font-bold text-blue-700 hover:underline">
                {b.code}
              </Link>
              : {fmtNum(b.cu)} → {fmtNum(b.moi)} · {b.kieu === 'DA_SUA' ? 'đã cập nhật (lệnh nháp)' : 'đã tạo đề nghị chờ TP kế hoạch duyệt'}
            </div>
          ))}
        </Card>
      )}
      <KpiStrip
        loading={!data && loading}
        items={[
          the('co', 'Sản phẩm có dự báo', (r) => r.du_bao > 0),
          the('vuot', 'PO vượt dự báo', (r) => r.canh_bao === 'VUOT', 'do', 'VUOT'),
          the('thieu', `PO dưới ${data?.cfg.nguong_pct ?? 70}% dự báo`, (r) => r.canh_bao === 'THIEU', 'cam', 'THIEU'),
          the('ngoai', 'Có PO ngoài dự báo', (r) => r.du_bao === 0 && r.po > 0),
        ]}
      />
      <div className="flex flex-wrap items-end gap-2 mb-3">
        <Field label="Từ tháng">
          <input type="month" className={inputCls} value={tu} onChange={(e) => e.target.value && setTu(e.target.value)} />
        </Field>
        <Field label="Số tháng">
          <select className={inputCls} value={soThang} onChange={(e) => setSoThang(Number(e.target.value))}>
            {[3, 6, 12].map((n) => (
              <option key={n} value={n}>
                {n} tháng
              </option>
            ))}
          </select>
        </Field>
      </div>

      {sp && (
        <Card className="p-3 mb-3">
          <div className="flex flex-wrap items-center gap-x-4 gap-y-2 mb-2">
            <b className="text-xs text-slate-800">Dự báo và PO đã nhận</b>
            <select className={cn(inputCls, 'w-auto max-w-full')} aria-label="Sản phẩm trên biểu đồ" value={sp} onChange={(e) => setSpXem(e.target.value)}>
              {spDs.map(([c, t]) => (
                <option key={c} value={c}>
                  {c} · {t}
                </option>
              ))}
            </select>
            <span className="inline-flex items-center gap-1 text-[11px] text-slate-700">
              <i className="w-3 h-3 rounded-sm bg-slate-400" /> Dự báo
            </span>
            <span className="inline-flex items-center gap-1 text-[11px] text-slate-700">
              <i className="w-3 h-3 rounded-sm bg-blue-600" /> PO đã nhận
            </span>
          </div>
          <div className="flex items-end gap-4 overflow-x-auto pb-1">
            {bieuDo.map((b) => (
              <div key={b.m} className="flex-1 min-w-[88px] max-w-[160px]">
                <div className="flex items-end justify-center gap-[2px] h-32">
                  {(
                    [
                      [b.fc, 'bg-slate-400', 'Dự báo'],
                      [b.po, 'bg-blue-600', 'PO'],
                    ] as const
                  ).map(([v, c, t]) => (
                    <div key={t} className="flex-1 h-full flex flex-col justify-end items-center" title={`${t} tháng ${tenThang(b.m)}: ${fmtNum(v)}`}>
                      <span className="text-[10px] text-slate-700 whitespace-nowrap">{fmtNum(v)}</span>
                      <div className={cn('w-full max-w-[28px] rounded-t', c)} style={{ height: `${(85 * v) / dinh}%` }} />
                    </div>
                  ))}
                </div>
                <div className="text-center text-[11px] text-slate-600 border-t border-slate-300 pt-0.5">T{tenThang(b.m)}</div>
              </div>
            ))}
          </div>
        </Card>
      )}

      <DataTable
        id="du-bao"
        rows={data ? hien : null}
        columns={cols}
        rowKey={(n) => n.key}
        onRowClick={(n) => setMo(n.key)}
        plantOf={(n) => n.dau.plant}
        exportName="du-bao"
        loading={!data && loading}
        empty="Chưa có dự báo hay PO nào cho các tháng này"
      />

      {dsDb.length > 0 && (
        <Card className="p-3 mt-3">
          <div className="text-xs font-bold text-slate-800 mb-1">Dự báo theo khách hàng</div>
          {dsDb.map((d) => (
            <div key={d.id} className="flex flex-wrap items-center gap-2 py-1.5 border-b border-slate-100 text-xs">
              <PlantBadge plant={d.plant} />
              <b className="text-slate-800">{d.customer}</b>
              <StatusChip tone="xanh">v{d.ver}</StatusChip>
              <span className="text-slate-600">
                {d.by_name} · {fmtTime(d.at)} · {d.reason}
                {d.hd_no && ` · HĐ khung ${d.hd_no}`}
              </span>
              <span className="ml-auto flex gap-2">
                <button type="button" className={btnSecondary} onClick={() => setLichSu(d)}>
                  Phiên bản
                </button>
                {data?.can_sua && (
                  <button type="button" className={btnSecondary} onClick={() => setSua(d)}>
                    Cập nhật
                  </button>
                )}
              </span>
            </div>
          ))}
        </Card>
      )}

      {chon && (
        <DetailDrawer title={`${chon.dau.sp_code} · ${chon.dau.sp_name}`} subtitle={`${chon.dau.customer} · ${chon.dau.plant}`} onClose={() => setMo(null)}>
          <div className="overflow-x-auto">
            <table className="w-full min-w-[460px]">
              <thead>
                <tr className="border-b border-slate-200 bg-slate-50">
                  {['Tháng', 'Dự báo', 'PO đã nhận', '%', 'Đã lập LSX', 'Đã sản xuất', 'Đã giao', 'Cảnh báo'].map((h) => (
                    <th key={h} className={th}>
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {months.map((m) => {
                  const r = chon.thang[m];
                  return (
                    <tr key={m} className="border-b border-slate-100">
                      <td className={cn(td, 'whitespace-nowrap font-semibold')}>{tenThang(m)}</td>
                      {[r?.du_bao, r?.po, r ? pct(r.po, r.du_bao) : null, r?.lsx, r?.sx, r?.giao].map((v, i) => (
                        <td key={i} className={td}>
                          {v === null || v === undefined ? '—' : `${fmtNum(v)}${i === 2 ? '%' : ''}`}
                        </td>
                      ))}
                      <td className={td}>{r?.canh_bao ? <StatusChip tone={CB[r.canh_bao][1]}>{CB[r.canh_bao][0]}</StatusChip> : '—'}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
          {data?.can_gia && dbCua(chon.dau)?.gia?.[chon.dau.sp_code] && (
            <div className="text-xs text-slate-700">
              Giá tham khảo: {fmtNum(dbCua(chon.dau)!.gia![chon.dau.sp_code].usd, 2) || '—'} USD · {fmtNum(dbCua(chon.dau)!.gia![chon.dau.sp_code].vnd) || '—'} VNĐ
            </div>
          )}
        </DetailDrawer>
      )}
      {sua && (
        <SuaDuBao
          d={sua === 'moi' ? null : sua}
          canGia={!!data?.can_gia}
          onClose={() => setSua(null)}
          onDone={(dn) => {
            setBao(dn);
            setSua(null);
            reload();
          }}
        />
      )}
      {lichSu && <LichSu d={lichSu} onClose={() => setLichSu(null)} />}
    </>
  );
}

interface Ban {
  ver: number;
  reason: string;
  by_name: string;
  at: string;
  rows: { sp_code: string; thang: string; qty: number }[];
}

function LichSu({ d, onClose }: { d: DuBao; onClose: () => void }) {
  const { data, error } = useRpc<Ban[]>('du_bao_lich_su', { p_id: d.id });
  const [a, setA] = useState<number | null>(null);
  const [b, setB] = useState<number | null>(null);
  const vb = b ?? data?.[0]?.ver ?? 0;
  const va = a ?? data?.[1]?.ver ?? vb;
  const lay = (v: number) => new Map((data?.find((x) => x.ver === v)?.rows || []).map((r) => [`${r.sp_code}|${r.thang}`, r.qty]));
  const ma = lay(va);
  const mb = lay(vb);
  const khoa = Array.from(new Set([...Array.from(ma.keys()), ...Array.from(mb.keys())])).sort();
  const sps = Array.from(new Set(khoa.map((k) => k.split('|')[0])));
  const ms = Array.from(new Set(khoa.map((k) => k.split('|')[1]))).sort();
  const Delta = ({ x, y }: { x: number; y: number }) => (
    <span className={cn('text-[11px] font-bold', y > x ? 'text-emerald-700' : y < x ? 'text-rose-700' : 'text-slate-500')}>{y > x ? `▲ ${fmtNum(y - x)}` : y < x ? `▼ ${fmtNum(x - y)}` : '='}</span>
  );
  const tong = (m: Map<string, number>, loc: (k: string) => boolean) => khoa.filter(loc).reduce((s, k) => s + (m.get(k) || 0), 0);
  return (
    <DetailDrawer title={`Phiên bản dự báo · ${d.customer}`} subtitle={d.plant} onClose={onClose}>
      <ErrorBox message={error} />
      {!data ? (
        <Skeleton />
      ) : (
        <>
          <ul>
            {data.map((x) => (
              <li key={x.ver} className="text-xs py-1 border-b border-slate-100">
                <b>v{x.ver}</b> · {x.by_name} · {fmtTime(x.at)} · {x.reason}
              </li>
            ))}
          </ul>
          <div className="flex flex-wrap items-end gap-2">
            {(
              [
                ['So phiên bản', va, setA],
                ['với phiên bản', vb, setB],
              ] as const
            ).map(([l, v, set]) => (
              <Field key={l} label={l}>
                <select className={inputCls} value={v} onChange={(e) => set(Number(e.target.value))}>
                  {data.map((x) => (
                    <option key={x.ver} value={x.ver}>
                      v{x.ver}
                    </option>
                  ))}
                </select>
              </Field>
            ))}
          </div>
          {!khoa.length ? (
            <EmptyState text="Không có số liệu" />
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full min-w-[420px]">
                <thead>
                  <tr className="border-b border-slate-200 bg-slate-50">
                    <th className={th}>Sản phẩm</th>
                    {ms.map((m) => (
                      <th key={m} className={th}>
                        T{tenThang(m)}
                      </th>
                    ))}
                    <th className={th}>Cộng theo sản phẩm</th>
                  </tr>
                </thead>
                <tbody>
                  {sps.map((sp) => (
                    <tr key={sp} className="border-b border-slate-100">
                      <td className={cn(td, 'font-semibold whitespace-nowrap')}>{sp}</td>
                      {ms.map((m) => {
                        const k = `${sp}|${m}`;
                        return (
                          <td key={m} className={cn(td, 'whitespace-nowrap')}>
                            {fmtNum(ma.get(k) || 0)} → <b>{fmtNum(mb.get(k) || 0)}</b>
                            <br />
                            <Delta x={ma.get(k) || 0} y={mb.get(k) || 0} />
                          </td>
                        );
                      })}
                      <td className={cn(td, 'whitespace-nowrap')}>
                        <Delta x={tong(ma, (k) => k.startsWith(`${sp}|`))} y={tong(mb, (k) => k.startsWith(`${sp}|`))} />
                      </td>
                    </tr>
                  ))}
                  <tr className="bg-slate-50">
                    <td className={cn(td, 'font-bold')}>Cộng theo tháng</td>
                    {ms.map((m) => (
                      <td key={m} className={td}>
                        <Delta x={tong(ma, (k) => k.endsWith(`|${m}`))} y={tong(mb, (k) => k.endsWith(`|${m}`))} />
                      </td>
                    ))}
                    <td className={td} />
                  </tr>
                </tbody>
              </table>
            </div>
          )}
        </>
      )}
    </DetailDrawer>
  );
}

function SuaDuBao({ d, canGia, onClose, onDone }: { d: DuBao | null; canGia: boolean; onClose: () => void; onDone: (dn: { code: string; cu: number; moi: number; kieu: string }[]) => void }) {
  const pv = usePhamVi();
  const ds = useRpc<DhLists>('dh_lists');
  const sp = useRpc<{ ds: SanPham[] }>('sp_list');
  const cu = useRpc<Ban[]>(d ? 'du_bao_lich_su' : null, { p_id: d?.id });
  const [cus, setCus] = useState(d ? String(d.customer_id) : '');
  const [plant, setPlant] = useState(d?.plant || pv.nm || pv.duoc[0] || '');
  const [hd, setHd] = useState(d?.hd_no || '');
  const [lyDo, setLyDo] = useState('');
  const thangNay = new Date().toLocaleDateString('en-CA').slice(0, 7) + '-01';
  const ms = [0, 1, 2, 3, 4, 5].map((i) => themThang(thangNay, i));
  const [v, setV] = useState<Record<string, string>>({});
  const [gia, setGia] = useState<Record<string, { usd: string; vnd: string }>>({});
  const [them, setThem] = useState<string[]>([]);
  const act = useAction();
  const cuMap = new Map((cu.data?.[0]?.rows || []).map((r) => [`${r.sp_code}|${r.thang}`, r.qty]));
  const dong = Array.from(new Set([...(cu.data?.[0]?.rows || []).map((r) => r.sp_code), ...them]));
  const soRows = () =>
    Object.entries(v)
      .filter(([k, x]) => (x.trim() === '' ? cuMap.has(k) : Number(x) !== (cuMap.get(k) || 0)))
      .map(([k, x]) => ({ sp_code: k.split('|')[0], thang: k.split('|')[1], qty: x.trim() === '' ? 0 : x }));
  const doi = soRows().length > 0;
  return (
    <DetailDrawer
      width="sm:max-w-4xl"
      title={d ? `Cập nhật dự báo (v${d.ver + 1})` : 'Lập dự báo'}
      subtitle="Mỗi lần lưu là một phiên bản mới. Để trống hoặc 0 là bỏ sản lượng tháng đó."
      onClose={onClose}
      footer={
        <>
          <button type="button" className={btnSecondary} onClick={onClose}>
            Bỏ qua
          </button>
          <button
            type="button"
            className={btnPrimary}
            disabled={act.busy || !cus || !doi || (!!d && !lyDo.trim())}
            onClick={() =>
              act.run(async () => {
                const r = await rpc<{ de_nghi: { code: string; cu: number; moi: number; kieu: string }[] }>('du_bao_save', {
                  p: {
                    customer_id: Number(cus),
                    plant,
                    hd_no: hd,
                    reason: lyDo,
                    rows: soRows(),
                    gia: canGia ? Object.entries(gia).map(([sp_code, g]) => ({ sp_code, price_usd: g.usd, price_vnd: g.vnd })) : undefined,
                  },
                });
                onDone(r.de_nghi);
              })
            }
          >
            Lưu phiên bản
          </button>
        </>
      }
    >
      <ErrorBox message={act.error || ds.error || sp.error} onClose={() => act.setError(null)} />
      <div className="grid sm:grid-cols-3 gap-2">
        <Field label="Khách hàng" required>
          <select className={inputCls} value={cus} disabled={!!d} onChange={(e) => setCus(e.target.value)}>
            <option value="">Chọn…</option>
            {ds.data?.customers.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </Field>
        <Field label="Nhà máy đầu mối" required>
          <select className={inputCls} value={plant} disabled={!!d} onChange={(e) => setPlant(e.target.value)}>
            {pv.duoc.map((p) => (
              <option key={p}>{p}</option>
            ))}
          </select>
        </Field>
        <Field label="Số hợp đồng khung">
          <input className={inputCls} value={hd} onChange={(e) => setHd(e.target.value)} />
        </Field>
      </div>
      {d && (
        <Field label="Lý do cập nhật" required>
          <input className={inputCls} value={lyDo} onChange={(e) => setLyDo(e.target.value)} />
        </Field>
      )}
      {d && !cu.data ? (
        <Skeleton />
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full min-w-[640px]">
            <thead>
              <tr className="border-b border-slate-200 bg-slate-50">
                <th className={th}>Sản phẩm</th>
                {ms.map((m) => (
                  <th key={m} className={th}>
                    T{tenThang(m)}
                  </th>
                ))}
                {canGia && <th className={th}>Giá USD</th>}
                {canGia && <th className={th}>Giá VNĐ</th>}
              </tr>
            </thead>
            <tbody>
              {dong.map((c) => (
                <tr key={c} className="border-b border-slate-100">
                  <td className={cn(td, 'font-semibold whitespace-nowrap')}>{c}</td>
                  {ms.map((m) => {
                    const k = `${c}|${m}`;
                    return (
                      <td key={m} className="px-1 py-1">
                        <input className={cn(inputCls, 'w-20')} inputMode="decimal" aria-label={`${c} tháng ${tenThang(m)}`} value={v[k] ?? String(cuMap.get(k) ?? '')} onChange={(e) => setV((s) => ({ ...s, [k]: e.target.value }))} />
                      </td>
                    );
                  })}
                  {canGia &&
                    (['usd', 'vnd'] as const).map((t) => (
                      <td key={t} className="px-1 py-1">
                        <input
                          className={cn(inputCls, 'w-24')}
                          inputMode="decimal"
                          aria-label={`Giá ${t} ${c}`}
                          value={gia[c]?.[t] ?? String(d?.gia?.[c]?.[t] ?? '')}
                          onChange={(e) => setGia((s) => ({ ...s, [c]: { ...(s[c] || { usd: String(d?.gia?.[c]?.usd ?? ''), vnd: String(d?.gia?.[c]?.vnd ?? '') }), [t]: e.target.value } }))}
                        />
                      </td>
                    ))}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <select className={inputCls} aria-label="Thêm sản phẩm" value="" onChange={(e) => e.target.value && setThem((a) => [...a, e.target.value])}>
        <option value="">+ Thêm sản phẩm…</option>
        {sp.data?.ds
          .filter((s) => !dong.includes(s.code))
          .map((s) => (
            <option key={s.code} value={s.code}>
              {s.code} · {s.name}
            </option>
          ))}
      </select>
      {sp.data && !sp.data.ds.length && (
        <div className="text-[11px] text-slate-600">
          Chưa có sản phẩm nào: khai ở{' '}
          <Link href="/danh-muc/san-pham" className="font-bold text-blue-700 hover:underline">
            Danh mục sản phẩm
          </Link>
          .
        </div>
      )}
    </DetailDrawer>
  );
}
