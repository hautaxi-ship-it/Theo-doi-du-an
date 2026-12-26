'use client';

// Giao hàng › Chuyến cont (0047): ghép dòng PO vào chuyến, thanh lấp đầy, lập BBGH từng PO, in Packing list.
import React, { useState } from 'react';
import Link from 'next/link';
import { Card, Col, DataTable, DetailDrawer, EmptyState, KpiStrip, PageHeader, PlantBadge, ProgressBar, ScopeSwitcher, Skeleton, StatusChip, tachNhaMay, usePhamVi, type Tone } from '@/components/chung';
import { ErrorBox, Field, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { td, th, useAction, useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';

export interface Chuyen {
  id: number;
  so: string;
  customer_id: number;
  customer: string;
  plant: string;
  loai: '20' | '40';
  ngay_dong: string;
  etd: string | null;
  status: 'DU_KIEN' | 'DA_DONG' | 'DA_XUAT';
  tt: 'DU_KIEN' | 'DU_HANG' | 'DA_DONG' | 'DA_XUAT';
  note: string | null;
  kien: number | null;
  lap_day: number | null;
  du_hang: boolean;
  canh_bao: string[];
  tre_dong_kien: string[];
  lines: {
    line_id: number;
    po_id: number;
    po_no: string;
    sp_code: string;
    name: string;
    unit: string;
    qty: number;
    po_qty: number;
    due: string;
    bo_kien: number | null;
    kien: number | null;
    co: number;
    bbgh: { id: number; doc_no: string; status: string }[] | null;
  }[];
}
interface Ds {
  today: string;
  can_sua: boolean;
  can_bbgh: boolean;
  ds: Chuyen[];
  khach: { customer_id: number; customer: string; plant: string }[];
}
export const CONT_TT: Record<Chuyen['tt'], [string, Tone]> = { DU_KIEN: ['Dự kiến', 'xam'], DU_HANG: ['Đủ hàng', 'xong'], DA_DONG: ['Đã đóng cont', 'xanh'], DA_XUAT: ['Đã xuất', 'mo'] };
const BB_TT: Record<string, string> = { NHAP: 'nháp', CHO_KT: 'chờ kiểm tra', CHO_DUYET: 'chờ duyệt', DA_DUYET: 'đã duyệt', TRA_LAI: 'trả lại' };

function LapDay({ h }: { h: Chuyen }) {
  if (h.lap_day === null) return <span className="text-[11px] text-slate-600">Thiếu quy cách đóng kiện</span>;
  return (
    <div className="w-32">
      <ProgressBar parts={[{ label: 'Lấp đầy', value: Math.min(100, h.lap_day), className: h.lap_day > 100 ? 'bg-rose-500' : h.lap_day >= 90 ? 'bg-emerald-500' : 'bg-blue-600' }]} total={100} />
      <div className="text-[11px] text-slate-700 whitespace-nowrap">
        {fmtNum(h.lap_day, 1)}% · {fmtNum(h.kien)} kiện / {h.loai}ft
      </div>
    </div>
  );
}

export function ChuyenContView() {
  const pv = usePhamVi();
  const { data, error, loading, reload, setError } = useRpc<Ds>('chuyen_list');
  const [mo, setMo] = useState<number | null>(null);
  const [sua, setSua] = useState<Chuyen | 'moi' | null>(null);
  const [loc, setLoc] = useState('');
  const act = useAction();
  const ds = (data?.ds || []).filter((h) => pv.trongPv(h.plant));
  const hien = ds.filter((h) => !loc || (loc === 'CB' ? h.canh_bao.length > 0 : h.tt === loc));
  const chon = data?.ds.find((h) => h.id === mo);
  const the = (id: string, label: string, f: (h: Chuyen) => boolean, tone?: 'do' | 'xong') => ({
    id,
    label,
    tone,
    value: ds.filter(f).length,
    active: loc === id,
    onClick: () => setLoc(loc === id ? '' : id),
    tach: tachNhaMay(pv, (p) => ds.filter((h) => h.plant === p && f(h)).length),
  });
  const cols: Col<Chuyen>[] = [
    { id: 'so', label: 'Số chuyến', value: (h) => h.so, cell: (h) => <b className="whitespace-nowrap">{h.so}</b> },
    { id: 'kh', label: 'Khách hàng', value: (h) => h.customer, cell: (h) => <span className="block max-w-[220px] truncate" title={h.customer}>{h.customer}</span> },
    { id: 'nm', label: 'Nhà máy', value: (h) => h.plant, cell: (h) => <PlantBadge plant={h.plant} /> },
    { id: 'dong', label: 'Ngày đóng cont', value: (h) => h.ngay_dong, export: (h) => fmtDate(h.ngay_dong), cell: (h) => <span className="whitespace-nowrap">{fmtDate(h.ngay_dong)}</span> },
    { id: 'etd', label: 'Tàu chạy (ETD)', value: (h) => h.etd || '', export: (h) => fmtDate(h.etd), cell: (h) => <span className="whitespace-nowrap">{fmtDate(h.etd)}</span> },
    { id: 'po', label: 'Số PO', align: 'right', value: (h) => new Set(h.lines.map((l) => l.po_id)).size },
    { id: 'lap', label: 'Lấp đầy', value: (h) => h.lap_day ?? -1, export: (h) => h.lap_day ?? '', cell: (h) => <LapDay h={h} /> },
    {
      id: 'tt',
      label: 'Trạng thái',
      value: (h) => CONT_TT[h.tt][0],
      cell: (h) => (
        <div className="space-y-0.5">
          <StatusChip tone={CONT_TT[h.tt][1]}>{CONT_TT[h.tt][0]}</StatusChip>
          {h.canh_bao.map((c) => (
            <div key={c} className="text-[11px] font-semibold text-rose-700">
              {c}
            </div>
          ))}
        </div>
      ),
    },
  ];
  const doiTt = (h: Chuyen, s: string, hoi?: string) => {
    if (hoi && !window.confirm(hoi)) return;
    act.run(() => rpc('chuyen_status', { p_id: h.id, p_status: s })).then((ok) => {
      if (!ok) return;
      if (s === 'XOA') setMo(null);
      reload();
    });
  };
  return (
    <>
      <PageHeader
        title="Chuyến cont"
        subtitle="Gộp nhiều PO cho đủ cont; biên bản giao hàng vẫn lập theo từng PO."
        actions={
          data?.can_sua && (
            <button type="button" className={btnPrimary} onClick={() => setSua('moi')}>
              Lập chuyến cont
            </button>
          )
        }
      />
      <ScopeSwitcher />
      <ErrorBox message={error || act.error} onClose={() => (setError(null), act.setError(null))} />
      <KpiStrip
        loading={!data && loading}
        items={[the('DU_KIEN', 'Dự kiến', (h) => h.tt === 'DU_KIEN'), the('DU_HANG', 'Đủ hàng', (h) => h.tt === 'DU_HANG', 'xong'), the('DA_XUAT', 'Đã xuất', (h) => h.tt === 'DA_XUAT'), { ...the('CB', 'Có cảnh báo', (h) => h.canh_bao.length > 0, 'do') }]}
      />
      <DataTable id="chuyen-cont" rows={data ? hien : null} columns={cols} rowKey={(h) => h.id} onRowClick={(h) => setMo(h.id)} plantOf={(h) => h.plant} exportName="chuyen-cont" loading={!data && loading} empty="Chưa có chuyến cont nào" />

      {chon && (
        <DetailDrawer
          width="sm:max-w-4xl"
          title={`${chon.so} · ${chon.customer}`}
          subtitle={`Đóng cont ${fmtDate(chon.ngay_dong)} · ETD ${fmtDate(chon.etd)} · cont ${chon.loai}ft`}
          onClose={() => setMo(null)}
          footer={
            <>
              {data?.can_sua && chon.status === 'DU_KIEN' && (
                <>
                  <button type="button" className={cn(btnSecondary, 'mr-auto')} disabled={act.busy} onClick={() => doiTt(chon, 'XOA', `Xóa chuyến ${chon.so}?`)}>
                    Xóa chuyến
                  </button>
                  <button type="button" className={btnSecondary} onClick={() => setSua(chon)}>
                    Sửa
                  </button>
                  <button type="button" className={btnSecondary} disabled={act.busy || !chon.du_hang} title={chon.du_hang ? undefined : 'Chưa đủ hàng'} onClick={() => doiTt(chon, 'DA_DONG')}>
                    Đã đóng cont
                  </button>
                </>
              )}
              {data?.can_sua && chon.status === 'DA_DONG' && (
                <>
                  <button type="button" className={btnSecondary} disabled={act.busy} onClick={() => doiTt(chon, 'DU_KIEN')}>
                    Mở lại
                  </button>
                  <button type="button" className={btnSecondary} disabled={act.busy} onClick={() => doiTt(chon, 'DA_XUAT', `Xác nhận chuyến ${chon.so} đã xuất?`)}>
                    Đã xuất
                  </button>
                </>
              )}
              <Link href={`/giao-hang/cont/in?id=${chon.id}`} target="_blank" className={btnSecondary}>
                In Packing list
              </Link>
              {data?.can_bbgh && (
                <button
                  type="button"
                  className={btnPrimary}
                  disabled={act.busy}
                  title="Mỗi PO một biên bản, lưu nháp"
                  onClick={() =>
                    act
                      .run(async () => {
                        const r = await rpc<{ doc_no: string }[]>('chuyen_bbgh', { p_id: chon.id });
                        window.alert(`Đã lập ${r.length} BBGH nháp:\n${r.map((x) => x.doc_no).join('\n')}\nVào Biên bản giao hàng để kiểm tra và gửi duyệt.`);
                      })
                      .then(() => reload())
                  }
                >
                  Lập BBGH cho các PO
                </button>
              )}
            </>
          }
        >
          <ErrorBox message={act.error} onClose={() => act.setError(null)} />
          <div className="flex flex-wrap items-center gap-3">
            <PlantBadge plant={chon.plant} />
            <StatusChip tone={CONT_TT[chon.tt][1]}>{CONT_TT[chon.tt][0]}</StatusChip>
            <LapDay h={chon} />
          </div>
          {chon.canh_bao.map((c) => (
            <div key={c} role="alert" className="text-xs font-semibold text-rose-700">
              {c}
            </div>
          ))}
          {chon.tre_dong_kien.length > 0 && (
            <div role="alert" className="text-xs font-semibold text-rose-700">
              Đóng kiện chưa xong trước ngày đóng cont: {chon.tre_dong_kien.join(', ')}
            </div>
          )}
          {chon.note && <div className="text-xs text-slate-700">{chon.note}</div>}
          <Card>
            <div className="overflow-x-auto">
              <table className="w-full min-w-[640px]">
                <thead>
                  <tr className="border-b border-slate-200 bg-slate-50">
                    {['PO', 'Sản phẩm', 'Hạn giao', 'SL trong chuyến', 'Kiện', 'Hàng sẵn', 'BBGH'].map((x) => (
                      <th key={x} className={th}>
                        {x}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {chon.lines.map((l) => (
                    <tr key={l.line_id} className="border-b border-slate-100">
                      <td className={cn(td, 'whitespace-nowrap')}>
                        <Link href={`/po/${l.po_id}`} className="font-bold text-blue-700 hover:underline">
                          {l.po_no}
                        </Link>
                      </td>
                      <td className={td}>
                        <div className="font-semibold whitespace-nowrap">{l.sp_code}</div>
                        <div className="text-[11px] text-slate-600 max-w-[200px] truncate" title={l.name}>
                          {l.name}
                        </div>
                      </td>
                      <td className={cn(td, 'whitespace-nowrap')}>{fmtDate(l.due)}</td>
                      <td className={cn(td, 'whitespace-nowrap')}>
                        {fmtNum(l.qty)} {l.unit}
                      </td>
                      <td className={td}>{l.kien === null ? '—' : fmtNum(l.kien)}</td>
                      <td className={td}>
                        <StatusChip tone={l.co >= l.qty ? 'xong' : 'cam'}>{l.co >= l.qty ? 'Đủ hàng' : `Thiếu ${fmtNum(l.qty - l.co)}`}</StatusChip>
                      </td>
                      <td className={td}>
                        {l.bbgh
                          ? l.bbgh.map((b) => (
                              <Link key={b.id} href="/bbgh" className="block whitespace-nowrap text-blue-700 hover:underline">
                                {b.doc_no} ({BB_TT[b.status] || b.status})
                              </Link>
                            ))
                          : '—'}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </Card>
        </DetailDrawer>
      )}
      {sua && data && (
        <SuaChuyen
          h={sua === 'moi' ? null : sua}
          khach={data.khach.filter((k) => pv.trongPv(k.plant))}
          onClose={() => setSua(null)}
          onDone={(id) => {
            setSua(null);
            reload().then(() => setMo(id));
          }}
        />
      )}
    </>
  );
}

interface GoiY {
  line_id: number;
  po_no: string;
  sp_code: string;
  unit: string;
  due: string;
  con: number;
  san: number;
  bo_kien: number | null;
  kien_20: number | null;
  kien_40: number | null;
}

function SuaChuyen({ h, khach, onClose, onDone }: { h: Chuyen | null; khach: Ds['khach']; onClose: () => void; onDone: (id: number) => void }) {
  const [khoa, setKhoa] = useState(h ? `${h.customer_id}|${h.plant}` : '');
  const [cus, plant] = khoa.split('|');
  const goiY = useRpc<GoiY[]>(khoa ? 'chuyen_goi_y' : null, { p_cus: Number(cus), p_plant: plant, p_skip: h?.id ?? null });
  const [so, setSo] = useState(h?.so || '');
  const [loai, setLoai] = useState<'20' | '40'>(h?.loai || '40');
  const [ngay, setNgay] = useState(h?.ngay_dong || '');
  const [etd, setEtd] = useState(h?.etd || '');
  const [note, setNote] = useState(h?.note || '');
  const [sl, setSl] = useState<Record<number, string>>(Object.fromEntries((h?.lines || []).map((l) => [l.line_id, String(l.qty)])));
  const act = useAction();
  const phan = (l: GoiY, q: number) => {
    const suc = loai === '20' ? l.kien_20 : l.kien_40;
    return l.bo_kien && suc ? Math.ceil(q / l.bo_kien) / suc : null;
  };
  const chon = (goiY.data || []).filter((l) => Number(sl[l.line_id]) > 0);
  const lap = chon.reduce((s, l) => s + (phan(l, Number(sl[l.line_id])) || 0), 0) * 100;
  // gợi ý: lượt 1 lấy hàng đã sẵn, lượt 2 phần còn lại; mỗi lượt theo hạn giao, cho tới khi đầy cont (cắt theo bộ / kiện)
  const ghep = () => {
    const ds = [...(goiY.data || [])].sort((a, b) => a.due.localeCompare(b.due));
    const r: Record<number, number> = {};
    const lap_ = () => ds.reduce((s, l) => s + (r[l.line_id] ? phan(l, r[l.line_id]) || 0 : 0), 0);
    for (const tran of [(l: GoiY) => l.san, (l: GoiY) => l.con]) {
      for (const l of ds) {
        const da = r[l.line_id] || 0;
        const q = tran(l);
        const suc = loai === '20' ? l.kien_20 : l.kien_40;
        if (q <= da || !suc || !l.bo_kien) continue;
        const trong = 1 - lap_() + (da ? phan(l, da)! : 0);
        const lay = Math.min(q, Math.floor(trong * suc + 1e-9) * l.bo_kien);
        if (lay > da) r[l.line_id] = lay;
      }
    }
    setSl(Object.fromEntries(Object.entries(r).map(([k, v]) => [k, String(v)])));
  };
  return (
    <DetailDrawer
      width="sm:max-w-3xl"
      title={h ? `Sửa chuyến ${h.so}` : 'Lập chuyến cont'}
      onClose={onClose}
      footer={
        <>
          <span className={cn('mr-auto self-center text-xs font-bold', lap > 100 ? 'text-rose-700' : 'text-slate-700')}>Lấp đầy {fmtNum(lap, 1)}%</span>
          <button type="button" className={btnSecondary} onClick={onClose}>
            Bỏ qua
          </button>
          <button
            type="button"
            className={btnPrimary}
            disabled={act.busy || !khoa || !ngay || !chon.length}
            onClick={() =>
              act.run(async () => {
                const r = await rpc<{ id: number }>('chuyen_save', {
                  p: { id: h?.id, so, customer_id: Number(cus), plant, loai, ngay_dong: ngay, etd, note, lines: chon.map((l) => ({ line_id: l.line_id, qty: sl[l.line_id] })) },
                });
                onDone(r.id);
              })
            }
          >
            Lưu
          </button>
        </>
      }
    >
      <ErrorBox message={act.error || goiY.error} onClose={() => act.setError(null)} />
      <div className="grid sm:grid-cols-3 gap-2">
        <Field label="Khách hàng · Nhà máy" required>
          <select className={inputCls} value={khoa} disabled={!!h} onChange={(e) => (setKhoa(e.target.value), setSl({}))}>
            <option value="">Chọn…</option>
            {khach.map((k) => (
              <option key={`${k.customer_id}|${k.plant}`} value={`${k.customer_id}|${k.plant}`}>
                {k.customer} · {k.plant}
              </option>
            ))}
          </select>
        </Field>
        <Field label="Số chuyến" hint="Để trống: tự đánh số">
          <input className={inputCls} value={so} onChange={(e) => setSo(e.target.value)} />
        </Field>
        <Field label="Loại cont" required>
          <select className={inputCls} value={loai} onChange={(e) => setLoai(e.target.value as '20' | '40')}>
            <option value="20">20ft</option>
            <option value="40">40ft</option>
          </select>
        </Field>
        <Field label="Ngày đóng cont" required>
          <input type="date" className={inputCls} value={ngay} onChange={(e) => setNgay(e.target.value)} />
        </Field>
        <Field label="Ngày tàu chạy (ETD)">
          <input type="date" className={inputCls} value={etd} onChange={(e) => setEtd(e.target.value)} />
        </Field>
        <Field label="Ghi chú">
          <input className={inputCls} value={note} onChange={(e) => setNote(e.target.value)} />
        </Field>
      </div>
      {khoa && (
        <>
          <button type="button" className={btnSecondary} disabled={!goiY.data?.length} onClick={ghep}>
            Gợi ý ghép đầy cont
          </button>
          {!goiY.data ? (
            <Skeleton />
          ) : !goiY.data.length ? (
            <EmptyState text="Không còn dòng PO nào để ghép" />
          ) : (
            <Card>
              <div className="overflow-x-auto">
                <table className="w-full min-w-[560px]">
                  <thead>
                    <tr className="border-b border-slate-200 bg-slate-50">
                      {['PO', 'Sản phẩm', 'Hạn giao', 'Còn phải giao', 'Hàng sẵn', 'Vào chuyến'].map((x) => (
                        <th key={x} className={th}>
                          {x}
                        </th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {goiY.data.map((l) => (
                      <tr key={l.line_id} className="border-b border-slate-100">
                        <td className={cn(td, 'font-semibold whitespace-nowrap')}>{l.po_no}</td>
                        <td className={cn(td, 'whitespace-nowrap')}>{l.sp_code}</td>
                        <td className={cn(td, 'whitespace-nowrap')}>{fmtDate(l.due)}</td>
                        <td className={td}>{fmtNum(l.con)}</td>
                        <td className={cn(td, l.san > 0 && 'font-semibold text-emerald-700')}>{fmtNum(l.san)}</td>
                        <td className={td}>
                          <input className={cn(inputCls, 'w-24')} inputMode="decimal" aria-label={`Số lượng ${l.po_no}`} value={sl[l.line_id] || ''} onChange={(e) => setSl((s) => ({ ...s, [l.line_id]: e.target.value }))} />
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </Card>
          )}
        </>
      )}
    </DetailDrawer>
  );
}
