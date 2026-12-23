'use client';

import React, { useState } from 'react';
import { Settings } from 'lucide-react';
import { Card, Empty, ErrorBox, Field, Loading, Modal, PageHeader, SuccessBox, btnDanger, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { KpiStrip, Skeleton } from '@/components/chung';
import { useAuth } from '@/context/AuthContext';
import { getSupabase, rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { KhTree, PoRow } from '@/types';
import { DELAY, Money, PO_STATUS, StatusBadge, flatTree, resetSubModules, td, th, useAction, useRpc, useSubModules } from './common';

interface Tq {
  can_gia: boolean;
  n_open: number;
  usd_open: number | null;
  vnd_open: number | null;
  n_late: number;
  n_risk: number;
  n_batch_done: number;
  n_on_time: number;
  n_quote_wait: number;
  n_note_kt: number;
  n_note_duyet: number;
  open: PoRow[];
}
interface Settings_ {
  files: { max_mb: number; quota_mb: number; warn_pct: number };
  delay: { risk_days: number; risk_pct: number; gap_pct: number };
  bbgh: { duyet_tp_kh: boolean };
  roles: { cv: string; name: string; r: string[] }[];
}
interface Storage_ {
  used: number;
  quota: number;
  pct: number;
  warn_pct: number;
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

export function TongQuanDonHangView() {
  const { isAdmin } = useAuth();
  const { data: t, error, reload } = useRpc<Tq>('dh_tong_quan');
  const tree = useRpc<KhTree>('kh_tree');
  const kho = useRpc<Storage_>(isAdmin ? 'dh_storage' : null);
  const [cfg, setCfg] = useState(false);
  const sub = useSubModules();
  const nhanh = flatTree(tree.data?.nodes || []).filter((n) => n.n_po > 0);
  return (
    <div>
      <PageHeader
        title="Tổng quan đơn hàng"
        actions={
          isAdmin && (
            <button type="button" className={btnSecondary} onClick={() => setCfg(true)}>
              <Settings className="w-3.5 h-3.5" /> Thiết lập
            </button>
          )
        }
      />
      <ErrorBox message={error || tree.error || kho.error} />
      {kho.data && (
        <Card className={cn('p-3 mb-3', kho.data.pct >= kho.data.warn_pct && 'border-amber-200 bg-amber-50')}>
          <div className="flex justify-between text-xs mb-1">
            <span className="font-semibold">
              Dung lượng file đã dùng: {(kho.data.used / 1048576).toFixed(1)} MB / {fmtNum(kho.data.quota / 1048576)} MB
            </span>
            <span className={kho.data.pct >= kho.data.warn_pct ? 'text-amber-700 font-bold' : 'text-slate-500'}>
              {kho.data.pct}%{kho.data.pct >= kho.data.warn_pct && ' · Sắp đầy, hãy dọn hoặc nâng gói'}
            </span>
          </div>
          <div className="h-1.5 rounded-full bg-slate-100 overflow-hidden">
            <div className={cn('h-full', kho.data.pct >= kho.data.warn_pct ? 'bg-amber-500' : 'bg-blue-600')} style={{ width: `${Math.min(100, kho.data.pct)}%` }} />
          </div>
        </Card>
      )}
      {!t && !error && <Skeleton />}
      {t && (
        <>
          <KpiStrip
            items={[
              { id: 'mo', label: 'PO đang mở', value: t.n_open, href: '/po?status=_mo', sub: t.can_gia ? <Money usd={t.usd_open} vnd={t.vnd_open} /> : undefined },
              { id: 'tre', label: 'PO trễ / nguy cơ', value: `${t.n_late} / ${t.n_risk}`, tone: t.n_late ? 'do' : t.n_risk ? 'cam' : undefined, href: '/giao-hang' },
              { id: 'dh', label: 'Giao đúng hạn', value: t.n_batch_done ? `${Math.round((100 * t.n_on_time) / t.n_batch_done)}%` : '—', sub: `${t.n_on_time}/${t.n_batch_done} đợt đã giao đủ` },
              {
                id: 'cho',
                label: 'Chờ xử lý',
                value: (sub?.bao_gia ? t.n_quote_wait : 0) + t.n_note_kt + t.n_note_duyet,
                sub: `${sub?.bao_gia ? `${t.n_quote_wait} báo giá · ` : ''}${t.n_note_kt} BBGH chờ kiểm tra · ${t.n_note_duyet} chờ duyệt`,
                href: '/bbgh',
              },
            ]}
          />

          <Card className="overflow-x-auto mb-3">
            <div className="px-3 py-2 text-xs font-bold border-b border-slate-100">Theo nhóm khách hàng (cộng theo mọi cấp, không tính PO hủy)</div>
            {nhanh.length === 0 ? (
              <Empty text="Chưa có PO" />
            ) : (
              <table className="w-full">
                <thead>
                  <tr className="border-b border-slate-200">
                    {['Nhóm', 'Số PO', 'Trễ', ...(t.can_gia ? ['Giá trị USD', 'Giá trị VNĐ'] : [])].map((h) => (
                      <th key={h} className={th}>
                        {h}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {nhanh.map((n) => (
                    <tr key={n.id} className="border-b border-slate-100">
                      <td className={cn(td, n.depth === 0 && 'font-bold')} style={{ paddingLeft: 12 + n.depth * 18 }}>
                        {n.name}
                      </td>
                      <td className={td}>{n.n_po}</td>
                      <td className={cn(td, n.n_late > 0 && 'text-rose-600 font-bold')}>{n.n_late}</td>
                      {t.can_gia && (
                        <>
                          <td className={td}>{fmtNum(n.usd, 2)}</td>
                          <td className={td}>{fmtNum(n.vnd)}</td>
                        </>
                      )}
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Card>

          <Card className="overflow-x-auto">
            <div className="px-3 py-2 text-xs font-bold border-b border-slate-100">PO đang mở (trễ xếp trước)</div>
            {t.open.length === 0 ? (
              <Empty text="Không có PO đang mở" />
            ) : (
              <table className="w-full">
                <thead>
                  <tr className="border-b border-slate-200">
                    {['Số PO', 'Khách hàng', 'Hạn gần nhất', 'Tiến độ', 'Trạng thái'].map((h) => (
                      <th key={h} className={th}>
                        {h}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {t.open.map((r) => (
                    <tr key={r.id} className="border-b border-slate-100">
                      <td className={td}>
                        <a className="text-blue-700 font-bold" href={`/po?id=${r.id}`}>
                          {r.po_no}
                        </a>
                      </td>
                      <td className={td}>{r.customer_name}</td>
                      <td className={td}>{fmtDate(r.next_due)}</td>
                      <td className={td}>{r.pct}%</td>
                      <td className={td}>
                        <div className="flex flex-wrap gap-1">
                          <StatusBadge map={PO_STATUS} value={r.status} />
                          {(r.delay === 'TRE' || r.delay === 'NGUY_CO') && <StatusBadge map={DELAY} value={r.delay} />}
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Card>
        </>
      )}
      {cfg && <ThietLap onClose={() => setCfg(false)} onSaved={() => (reload(), kho.reload())} />}
    </div>
  );
}
