'use client';

// Tổng quan đơn hàng: phạm vi nhà máy + kỳ, thẻ chỉ số, so sánh 3 nhà máy, biểu đồ, ma trận khách × nhà máy,
// việc cần xử lý ngay, đợt giao 14 ngày tới. Số liệu theo nhà máy chủ trì (docs/quy-tac-nghiep-vu.md mục 11).
import React, { useState } from 'react';
import { Eye, Settings } from 'lucide-react';
import { Card, ErrorBox, Field, Loading, Modal, PageHeader, SuccessBox, btnDanger, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { Countdown, EmptyState, KpiStrip, PlantBadge, PlantCompareTable, ProgressBar, ScopeSwitcher, Skeleton, SoSanhHang, WarningChip, plantFill, tachNhaMay, useLuu, usePhamVi } from '@/components/chung';
import type { Kpi } from '@/components/chung';
import { useAuth } from '@/context/AuthContext';
import { getSupabase, rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { DeliveryRow, KhTree, PoRow } from '@/types';
import { MaTran } from './MaTran';
import { today } from './PoForm';
import { LOAI, Thang, TqBieuDo } from './TqBieuDo';
import { mauPct, resetSubModules, td, tenPhuTrach, th, useAction, useRpc, useSubModules } from './common';
import { ChiSo, ChiSoChon, soGon } from './kh-chung';

interface Settings_ {
  files: { max_mb: number; quota_mb: number; warn_pct: number };
  delay: { risk_days: number; risk_pct: number; gap_pct: number };
  bbgh: { duyet_tp_kh: boolean };
  roles: { cv: string; name: string; r: string[] }[];
}
/** Dọn dữ liệu demo trước khi chạy thật (chỉ quản trị viên) */
function XoaDemo({ onDone }: { onDone: () => void }) {
  const { data, error, reload } = useRpc<{ customers: string[]; pos: string[]; notes: number; contacts: number; lsx: number }>('demo_preview');
  const act = useAction();
  const [xn, setXn] = useState('');
  const [done, setDone] = useState<string | null>(null);
  const trong = data && !data.customers.length && !data.pos.length && !data.contacts && !data.lsx && !data.notes;
  const xoa = () =>
    act.run(async () => {
      const r = await rpc<{ customers: number; pos: number; notes: number; lsx: number; files: string[] }>('demo_delete', { p_confirm: xn });
      let sot = '';
      if (r.files.length) {
        const x = await getSupabase().storage.from('dh').remove(r.files);
        if (x.error) sot = ` Còn ${r.files.length} tệp chưa xóa khỏi kho: ${x.error.message}`;
      }
      setDone(`Đã xóa ${r.customers} khách, ${r.pos} PO, ${r.notes} BBGH, ${r.lsx} LSX demo.${sot}`);
      setXn('');
      await reload();
      onDone();
    });
  return (
    <div className="pt-3 border-t border-slate-100 space-y-2">
      <div className="text-xs font-bold">Dữ liệu demo</div>
      <ErrorBox message={error || act.error} />
      <SuccessBox message={done} />
      {trong && <div className="text-xs text-slate-500">Không còn dữ liệu demo.</div>}
      {data && !trong && (
        <>
          <div className="text-xs text-slate-600">
            Sẽ xóa vĩnh viễn: <b>{data.customers.length}</b> khách demo, <b>{data.pos.length}</b> PO, <b>{data.notes}</b> BBGH, <b>{data.contacts}</b> người liên hệ mẫu,{' '}
            <b>{data.lsx}</b> LSX demo (kèm chi tiết và tiến độ). Khách hàng thật trên cây được giữ.
          </div>
          {(data.customers.length > 0 || data.pos.length > 0) && (
            <div className="text-[11px] text-slate-500 max-h-24 overflow-y-auto border border-slate-200 rounded-lg p-2">
              {data.customers.length > 0 && <div>Khách: {data.customers.join('; ')}</div>}
              {data.pos.length > 0 && <div>PO: {data.pos.join(', ')}</div>}
            </div>
          )}
          <div className="flex flex-wrap items-end gap-2">
            <Field label='Gõ "XOA DEMO" để xác nhận'>
              <input className={inputCls} value={xn} onChange={(e) => setXn(e.target.value)} />
            </Field>
            <button type="button" className={btnDanger} disabled={act.busy || xn.trim().toUpperCase() !== 'XOA DEMO'} onClick={xoa}>
              Xóa toàn bộ dữ liệu demo
            </button>
          </div>
        </>
      )}
    </div>
  );
}

function ThietLap({ onClose, onSaved }: { onClose: () => void; onSaved: () => void }) {
  const { data, reload, error } = useRpc<Settings_>('dh_settings');
  const act = useAction();
  const [form, setForm] = useState<Settings_ | null>(null);
  const [done, setDone] = useState<string | null>(null);
  const sub = useSubModules();
  const f = form || data;
  const put = (p: Record<string, unknown>) =>
    act.run(async () => {
      setDone(null);
      await rpc('dh_settings_put', { p });
      setDone('Đã lưu');
      await reload();
      onSaved();
    });
  const num = (label: string, group: 'delay' | 'files', key: string) => (
    <Field label={label}>
      <input
        type="number"
        min="0"
        className={inputCls}
        value={(f![group] as Record<string, number>)[key]}
        onChange={(e) => setForm({ ...f!, [group]: { ...f![group], [key]: e.target.value === '' ? '' : Number(e.target.value) } })}
      />
    </Field>
  );
  return (
    <Modal open width="max-w-3xl" title="Thiết lập đơn hàng (quản trị viên)" onClose={onClose}>
      <ErrorBox message={error || act.error} />
      <SuccessBox message={done} />
      {!f && !error && <Loading />}
      {f && (
        <>
          {sub && (
            <>
              <div className="text-xs font-bold">Phân hệ con</div>
              <label className="flex items-center gap-2 text-xs pb-3 border-b border-slate-100">
                <input
                  type="checkbox"
                  checked={!!sub.bao_gia}
                  disabled={act.busy}
                  onChange={(e) =>
                    act.run(async () => {
                      await rpc('sub_module_put', { p_key: 'bao_gia', p_on: e.target.checked });
                      resetSubModules();
                      window.location.reload();
                    })
                  }
                />
                Dùng phân hệ Báo giá (tắt: mục menu mờ, không thao tác được; dữ liệu được giữ)
              </label>
            </>
          )}
          <div className="text-xs font-bold">Cảnh báo trễ</div>
          <div className="grid sm:grid-cols-3 gap-3">
            {num('Còn lại (ngày)', 'delay', 'risk_days')}
            {num('mà tiến độ dưới (%)', 'delay', 'risk_pct')}
            {num('hoặc chậm hơn kế hoạch (điểm)', 'delay', 'gap_pct')}
          </div>
          <button type="button" className={btnPrimary} disabled={act.busy} onClick={() => put({ delay: f.delay })}>
            Lưu ngưỡng cảnh báo
          </button>
          <div className="text-xs font-bold pt-3 border-t border-slate-100">Hồ sơ đính kèm</div>
          <div className="grid sm:grid-cols-3 gap-3">
            {num('Tối đa mỗi file (MB)', 'files', 'max_mb')}
            {num('Tổng dung lượng gói (MB)', 'files', 'quota_mb')}
            {num('Cảnh báo khi vượt (%)', 'files', 'warn_pct')}
          </div>
          <button type="button" className={btnPrimary} disabled={act.busy} onClick={() => put({ files: f.files })}>
            Lưu giới hạn file
          </button>
          <div className="text-xs font-bold pt-3 border-t border-slate-100">BBGH giao khách: ai lập / kiểm tra / duyệt</div>
          <label className="flex items-center gap-2 text-xs">
            <input type="checkbox" checked={f.bbgh.duyet_tp_kh} disabled={act.busy} onChange={(e) => (setForm(null), put({ duyet_tp_kh: e.target.checked }))} />
            TP kế hoạch nhà máy đầu mối được duyệt
          </label>
          <table className="w-full">
            <thead>
              <tr className="border-b border-slate-200">
                {['Chức vụ', 'Lập', 'Kiểm tra', 'Duyệt'].map((h) => (
                  <th key={h} className={th}>
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {f.roles.map((g) => (
                <tr key={g.cv} className="border-b border-slate-100">
                  <td className={td}>{g.name}</td>
                  {(['lap', 'kt', 'duyet'] as const).map((k) => (
                    <td key={k} className={td}>
                      <input
                        type="checkbox"
                        aria-label={`${g.name} ${k}`}
                        disabled={act.busy}
                        checked={g.r.includes(`bbgh.${k}`)}
                        onChange={(e) => {
                          const has = { lap: g.r.includes('bbgh.lap'), kt: g.r.includes('bbgh.kt'), duyet: g.r.includes('bbgh.duyet') };
                          setForm(null);
                          put({ role: { cv: g.cv, ...has, [k]: e.target.checked } });
                        }}
                      />
                    </td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
          <div className="text-[11px] text-slate-400">Đổi quyền áp dụng cho mọi tài khoản đang giữ chức vụ đó.</div>
          <XoaDemo onDone={onSaved} />
        </>
      )}
    </Modal>
  );
}

interface ChiSoNm {
  open: number;
  usd: number | null;
  vnd: number | null;
  remain: number;
  late: number;
  risk: number | null;
  join: number | null;
  dh_done: number;
  dh_ok: number;
  bb: number;
  rr: number;
}
interface Tq {
  can_gia: boolean;
  today: string;
  tu: string;
  den: string;
  moc: string;
  ptu: string;
  pden: string;
  cur: Record<string, ChiSoNm>;
  prev: Record<string, ChiSoNm>;
  months: Thang[];
}

const KY: [string, string][] = [['thang', 'Tháng này'], ['quy', 'Quý này'], ['nam', 'Năm nay'], ['tuy', 'Tùy chọn']];
const phanTram = (c?: ChiSoNm) => (c?.dh_done ? Math.round((100 * c.dh_ok) / c.dh_done) : null);
const tien = (v: number | null | undefined) => (v === null || v === undefined ? '—' : soGon(v));
const cong = (d: string, n: number) => new Date(Date.parse(d) + n * 86400000).toISOString().slice(0, 10);

/** Đợt giao chưa xong trong 14 ngày tới, xếp theo ngày, màu theo nhà máy */
function DaiGiaoHang({ dots }: { dots: DeliveryRow[] }) {
  const t = today();
  const ngay = Array.from({ length: 14 }, (_, i) => cong(t, i));
  const co = dots.filter((d) => !d.done && d.due >= t && d.due <= ngay[13]);
  return (
    <Card className="mb-3">
      <div className="px-3 py-2 text-xs font-bold text-slate-800 border-b border-slate-100">
        Đợt giao 14 ngày tới <span className="font-normal text-slate-400">({co.length} đợt)</span>
      </div>
      {!co.length ? (
        <EmptyState text="Không có đợt giao nào trong 14 ngày tới" />
      ) : (
        <div className="overflow-x-auto p-2">
          <div className="grid gap-x-1 gap-y-3 grid-cols-2 sm:grid-cols-4 lg:grid-cols-7">
            {ngay.map((d) => (
              <div key={d} className="min-w-0">
                <div className={cn('text-center text-[10px] font-bold pb-1 border-b', d === t ? 'text-blue-700 border-blue-600' : 'text-slate-500 border-slate-200')}>
                  {d.slice(8, 10)}/{d.slice(5, 7)}
                </div>
                <div className="space-y-1 pt-1">
                  {co
                    .filter((x) => x.due === d)
                    .map((x) => (
                      <a
                        key={x.id}
                        href={`/po/${x.po_id}`}
                        title={`${x.plant} · PO ${x.po_no} đợt ${x.no} · ${x.customer_name}`}
                        className="relative block rounded border border-slate-200 pl-2.5 pr-1 py-0.5 hover:bg-slate-50 overflow-hidden"
                      >
                        <span className="absolute inset-y-0 left-0 w-1" style={{ background: plantFill(x.plant) }} />
                        <div className="text-[10px] leading-tight font-bold text-slate-800 truncate">{x.po_no}</div>
                        <div className="text-[9px] text-slate-500 truncate">{x.plant}</div>
                      </a>
                    ))}
                </div>
              </div>
            ))}
          </div>
        </div>
      )}
    </Card>
  );
}

/** PO trễ và nguy cơ trễ, tối đa 10 dòng */
function CanXuLy({ rows }: { rows: PoRow[] }) {
  const t = today();
  const gap = rows
    .filter((r) => r.delay === 'TRE' || r.delay === 'NGUY_CO')
    .sort((a, b) => (a.delay === b.delay ? String(a.next_due || a.due).localeCompare(String(b.next_due || b.due)) : a.delay === 'TRE' ? -1 : 1));
  return (
    <Card className="mb-3">
      <div className="flex items-center justify-between gap-2 px-3 py-2 border-b border-slate-100">
        <span className="text-xs font-bold text-slate-800">
          Cần xử lý ngay <span className="font-normal text-slate-400">({gap.length} PO trễ / nguy cơ)</span>
        </span>
        {gap.length > 0 && (
          <a className="text-[11px] font-bold text-blue-700" href="/po?status=_mo">
            Xem tất cả
          </a>
        )}
      </div>
      {!gap.length && <EmptyState text="Không có PO trễ hoặc nguy cơ trễ" />}
      <div className="divide-y divide-slate-100">
        {gap.slice(0, 10).map((r) => {
          const han = r.next_due || r.due;
          return (
            <div key={r.id} className="grid grid-cols-2 md:grid-cols-[1fr_1.6fr_auto_1fr_1fr_1.2fr_auto] items-center gap-x-3 gap-y-1 px-3 py-2 text-xs">
              <div>
                <a href={`/po/${r.id}`} className="font-bold text-blue-700 text-[13px]">
                  {r.po_no}
                </a>
                <div>
                  <WarningChip level={r.delay} />
                </div>
              </div>
              <div className="min-w-0">
                <div className="font-semibold truncate" title={r.customer_name}>{r.customer_name}</div>
                <div className="text-[11px] text-slate-500 truncate" title={r.project || r.main_line || undefined}>{r.project || r.main_line}</div>
              </div>
              <div>
                <PlantBadge plant={r.plant} />
              </div>
              <div className="whitespace-nowrap">
                {han ? fmtDate(han) : '—'}
                {han && (
                  <div>
                    <Countdown due={han} today={t} />
                  </div>
                )}
              </div>
              <div>
                <b className={mauPct(r.pct).chu}>{r.pct}%</b>
                <ProgressBar parts={[{ label: '', value: r.pct, className: mauPct(r.pct).nen }]} title={`${r.pct}%`} className="mt-1" />
              </div>
              <div className="text-[11px] min-w-0">
                <div className="truncate">
                  <span className="text-slate-400">KD </span>
                  {tenPhuTrach(r.sales)}
                </div>
                <div className="truncate">
                  <span className="text-slate-400">KH </span>
                  {tenPhuTrach(r.planner)}
                </div>
              </div>
              <a href={`/po/${r.id}`} className={cn(btnSecondary, '!px-2 !py-1 justify-self-end whitespace-nowrap')}>
                <Eye className="w-3.5 h-3.5" /> Chi tiết
              </a>
            </div>
          );
        })}
      </div>
    </Card>
  );
}

export function TongQuanDonHangView() {
  const { isAdmin } = useAuth();
  const pv = usePhamVi();
  const [chonKy, setChonKy] = useLuu('don-hang:ky', { ky: 'thang', tu: '', den: '', ss: true });
  const [metric, setMetric] = useLuu<ChiSo>('don-hang:chi-so', 'po');
  const [loai, setLoai] = useState('');
  const thieuNgay = chonKy.ky === 'tuy' && !(chonKy.tu && chonKy.den);
  const tq = useRpc<Tq>(thieuNgay ? null : 'dh_tong_quan', { p: { ky: chonKy.ky, tu: chonKy.tu, den: chonKy.den, loai } });
  const po = useRpc<{ rows: PoRow[] }>('po_list', { p: {} });
  const gh = useRpc<DeliveryRow[]>('giao_hang_list');
  const tree = useRpc<KhTree>('kh_tree');
  const [cfg, setCfg] = useState(false);
  const sub = useSubModules();
  const t = tq.data;

  const khoa = pv.nm || (pv.toanKhoi ? 'TONG' : '');
  // không được xem đủ 3 nhà máy thì luôn đang ở một nhà máy
  const nay = t?.cur[khoa];
  const truoc = t?.prev[khoa];
  const ss = (lay: (c?: ChiSoNm) => number | null | undefined, tot?: 'tang' | 'giam', dinhDang?: (v: number) => string) =>
    chonKy.ss ? { nay: lay(nay), truoc: lay(truoc), tot, dinhDang } : undefined;
  const tach = (lay: (c?: ChiSoNm) => React.ReactNode) => tachNhaMay(pv, (p) => lay(t?.cur[p]));
  const viecCho = (c?: ChiSoNm) => (c ? c.bb + c.rr : null);

  const poLoc = (po.data?.rows || []).filter((r) => r.status !== 'HUY' && (!loai || (r.attrs.thaco ? 'THACO' : 'NGOAI') === loai));
  const poNm = poLoc.filter((r) => pv.trongPv(r.plant));
  const idLoc = new Set(poLoc.map((r) => r.id));
  const dots = (gh.data || []).filter((d) => pv.trongPv(d.plant) && idLoc.has(d.po_id) && !d.status_manual);

  const the: Kpi[] = [
    { id: 'mo', label: 'PO đang mở', value: nay?.open ?? '—', href: '/po?status=_mo', soSanh: ss((c) => c?.open), tach: tach((c) => c?.open ?? '—') },
    ...(t?.can_gia
      ? ([
          { id: 'usd', label: 'Giá trị USD đang mở', value: tien(nay?.usd), href: '/po?status=_mo', soSanh: ss((c) => c?.usd, undefined, soGon), tach: tach((c) => tien(c?.usd)) },
          { id: 'vnd', label: 'Giá trị VNĐ đang mở', value: tien(nay?.vnd), href: '/po?status=_mo', soSanh: ss((c) => c?.vnd, undefined, soGon), tach: tach((c) => tien(c?.vnd)) },
        ] as Kpi[])
      : []),
    {
      id: 'tre',
      label: 'PO trễ / nguy cơ',
      value: nay ? `${nay.late} / ${nay.risk ?? '—'}` : '—',
      tone: nay?.late ? 'do' : nay?.risk ? 'cam' : undefined,
      href: '/po?delay=TRE',
      soSanh: ss((c) => c?.late, 'giam'),
      tach: tach((c) => (c ? `${c.late} / ${c.risk ?? '—'}` : '—')),
    },
    {
      id: 'dh',
      label: 'Giao đúng hạn trong kỳ',
      value: phanTram(nay) === null ? '—' : `${phanTram(nay)}%`,
      sub: nay ? `${nay.dh_ok}/${nay.dh_done} đợt giao đủ` : undefined,
      href: '/giao-hang',
      soSanh: ss(phanTram, 'tang', (v) => `${v}%`),
      tach: tach((c) => (phanTram(c) === null ? '—' : `${phanTram(c)}%`)),
    },
    { id: 'con', label: 'Số lượng còn phải giao', value: nay ? fmtNum(nay.remain, 2) : '—', href: '/giao-hang', soSanh: ss((c) => c?.remain, 'giam'), tach: tach((c) => (c ? fmtNum(c.remain, 2) : '—')) },
    {
      id: 'cho',
      label: 'Việc chờ xử lý',
      value: viecCho(nay) ?? '—',
      sub: nay ? `${nay.bb} BBGH chờ · ${nay.rr} bất cập mở` : undefined,
      href: '/bbgh',
      soSanh: ss(viecCho, 'giam'),
      tach: tach((c) => viecCho(c) ?? '—'),
    },
  ];

  const hang = (id: string, label: string, lay: (c?: ChiSoNm) => number | null | undefined, them: Partial<SoSanhHang> = {}): SoSanhHang => ({
    id,
    label,
    values: Object.fromEntries(Object.entries(t?.cur || {}).map(([k, c]) => [k, lay(c)])),
    ...them,
  });
  const soSanh: SoSanhHang[] = [
    hang('open', 'PO đang mở', (c) => c?.open),
    hang('join', 'PO có tham gia', (c) => c?.join, { ghiChu: 'PO chủ trì (trừ PO chỉ đứng pháp nhân) và PO có công đoạn của nhà máy; không cộng thành tổng khối' }),
    ...(t?.can_gia ? [hang('usd', 'Giá trị USD', (c) => c?.usd, { dinhDang: soGon }), hang('vnd', 'Giá trị VNĐ', (c) => c?.vnd, { dinhDang: soGon })] : []),
    hang('late', 'PO trễ', (c) => c?.late, { tot: 'thap' }),
    hang('risk', 'PO nguy cơ trễ', (c) => c?.risk, { tot: 'thap' }),
    hang('dh', 'Giao đúng hạn trong kỳ', phanTram, { tot: 'cao', dinhDang: (v) => `${v}%` }),
    hang('con', 'Số lượng còn phải giao', (c) => c?.remain),
    hang('bb', 'BBGH chờ xử lý', (c) => c?.bb, { tot: 'thap' }),
    hang('rr', 'Bất cập đang mở', (c) => c?.rr, { tot: 'thap' }),
  ];
  const ngay = (d?: string) => (d ? fmtDate(d) : '—');

  return (
    <div>
      <ScopeSwitcher />
      <PageHeader
        title="Tổng quan đơn hàng"
        subtitle={t ? `Kỳ ${ngay(t.tu)} – ${ngay(t.den)}; số tại ngày ${ngay(t.moc)}${chonKy.ss ? `, so với ${ngay(t.ptu)} – ${ngay(t.pden)}` : ''}. Tính theo nhà máy chủ trì.` : undefined}
        actions={
          isAdmin && (
            <button type="button" className={btnSecondary} onClick={() => setCfg(true)}>
              <Settings className="w-3.5 h-3.5" /> Thiết lập
            </button>
          )
        }
      />
      <div className="flex flex-wrap items-center gap-2 mb-3">
        <select aria-label="Kỳ" className={cn(inputCls, 'w-auto')} value={chonKy.ky} onChange={(e) => setChonKy({ ...chonKy, ky: e.target.value })}>
          {KY.map(([v, l]) => (
            <option key={v} value={v}>
              {l}
            </option>
          ))}
        </select>
        {chonKy.ky === 'tuy' && (
          <>
            <input type="date" aria-label="Từ ngày" className={cn(inputCls, 'w-36')} value={chonKy.tu} onChange={(e) => setChonKy({ ...chonKy, tu: e.target.value })} />
            <input type="date" aria-label="Đến ngày" className={cn(inputCls, 'w-36')} value={chonKy.den} onChange={(e) => setChonKy({ ...chonKy, den: e.target.value })} />
          </>
        )}
        <label className="flex items-center gap-1.5 text-xs text-slate-600">
          <input type="checkbox" checked={chonKy.ss} onChange={(e) => setChonKy({ ...chonKy, ss: e.target.checked })} />
          So với kỳ trước
        </label>
        {loai && (
          <button type="button" className={btnSecondary} onClick={() => setLoai('')}>
            Đang lọc: {LOAI[loai]} ×
          </button>
        )}
      </div>
      <ErrorBox message={tq.error || po.error || gh.error || tree.error} />
      {thieuNgay && <EmptyState text="Chọn từ ngày và đến ngày" />}
      {!t && !tq.error && !thieuNgay && <Skeleton />}
      {t && (
        <>
          <KpiStrip items={the} />
          <PlantCompareTable rows={soSanh} exportName="So-sanh-nha-may" />
          <TqBieuDo months={t.months} moc={t.moc} plants={pv.hien} toanKhoi={pv.toanKhoi} canGia={t.can_gia} metric={metric} setMetric={setMetric} loai={loai} setLoai={setLoai} />
          {tree.data && (
            <div className="mb-3">
              <MaTran
                nodes={tree.data.nodes}
                customers={tree.data.customers}
                pos={poNm}
                sel={null}
                metric={t.can_gia ? metric : 'po'}
                chon={t.can_gia && <ChiSoChon value={metric} onChange={setMetric} />}
              />
            </div>
          )}
          <CanXuLy rows={poNm} />
          <DaiGiaoHang dots={dots} />
        </>
      )}
      {cfg && <ThietLap onClose={() => setCfg(false)} onSaved={() => tq.reload()} />}
    </div>
  );
}
