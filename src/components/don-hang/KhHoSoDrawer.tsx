'use client';

// Hồ sơ khách hàng 360°.
import React, { useState } from 'react';
import { ExternalLink, Paperclip, Plus, Save, Trash2 } from 'lucide-react';
import { ApprovalStepper, DetailDrawer, EmptyState, PlantBadge, Skeleton, StatusChip, Tabs, WarningChip, plantFill } from '@/components/chung';
import { Card, ErrorBox, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { moTep } from '@/lib/dh-files';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import type { Contact, Customer, DeliveryRow, KhHoSo, PoRow } from '@/types';
import { BB_STATUS, PO_STATUS, StatusBadge, bbSteps, fmtTime, useAction, useRpc } from './common';
import { CHI_SO, ChiSo, ChiSoChon, NM_NHOM, giaTri, soGon, tiLeDungHan } from './kh-chung';

type Tab = 'chung' | 'po' | 'bbgh' | 'trao-doi' | 'ho-so';

function LienHe({ customerId, canSua, onChanged }: { customerId: number; canSua: boolean; onChanged: () => void }) {
  const { data, error, reload } = useRpc<Contact[]>('kh_contacts');
  const act = useAction();
  const [sua, setSua] = useState<Contact[] | null>(null);
  const ds = (data || []).filter((c) => c.customer_id === customerId);
  const o = (i: number, k: 'name' | 'title' | 'phone' | 'email', label: string) => (
    <input className={inputCls} placeholder={label} aria-label={label} value={sua![i][k] || ''} onChange={(e) => setSua(sua!.map((c, j) => (j === i ? { ...c, [k]: e.target.value } : c)))} />
  );
  const luu = () =>
    act.run(async () => {
      await rpc('kh_contacts_put', { p_customer: customerId, p_list: sua });
      setSua(null);
      await reload();
      onChanged();
    });
  return (
    <Card className="p-3">
      <div className="flex items-center justify-between mb-2">
        <b className="text-xs text-slate-800">Người liên hệ</b>
        {canSua && !sua && (
          <button type="button" className={btnSecondary} onClick={() => setSua(ds)}>
            Sửa danh sách
          </button>
        )}
      </div>
      <ErrorBox message={error || act.error} />
      {!data && !error && <Skeleton rows={2} />}
      {!sua && data && ds.length === 0 && <div className="text-xs text-slate-400">Chưa có người liên hệ</div>}
      {!sua &&
        ds.map((c) => (
          <div key={c.id} className="text-xs py-1 border-t border-slate-100 first:border-0">
            <b>{c.name}</b>
            {c.title && <span className="text-slate-500"> · {c.title}</span>}
            <div className="text-[11px] text-slate-500">{[c.phone, c.email].filter(Boolean).join(' · ')}</div>
          </div>
        ))}
      {sua && (
        <div className="space-y-2">
          {sua.map((_, i) => (
            <div key={i} className="grid grid-cols-2 sm:grid-cols-[1.3fr_1fr_1fr_1.2fr_auto] gap-1">
              {o(i, 'name', 'Họ tên')}
              {o(i, 'title', 'Chức vụ')}
              {o(i, 'phone', 'Điện thoại')}
              {o(i, 'email', 'Email')}
              <button type="button" className="p-1 text-slate-400 hover:text-rose-600 justify-self-start" aria-label="Xóa người liên hệ" onClick={() => setSua(sua.filter((__, j) => j !== i))}>
                <Trash2 className="w-4 h-4" />
              </button>
            </div>
          ))}
          <div className="flex flex-wrap gap-2">
            <button type="button" className={btnSecondary} onClick={() => setSua([...sua, { name: '', title: '', phone: '', email: '' }])}>
              <Plus className="w-3.5 h-3.5" /> Thêm người
            </button>
            <button type="button" className={btnPrimary} disabled={act.busy} onClick={luu}>
              <Save className="w-3.5 h-3.5" /> Lưu
            </button>
            <button type="button" className={btnSecondary} onClick={() => setSua(null)}>
              Bỏ qua
            </button>
          </div>
        </div>
      )}
    </Card>
  );
}

/** Cột chồng theo năm, mỗi phần một nhà máy */
function BieuDoNam({ pos, metric }: { pos: PoRow[]; metric: ChiSo }) {
  const nam = Array.from(new Set(pos.map((r) => r.po_date.slice(0, 4)))).sort();
  const cot = nam.map((y) => ({
    y,
    phan: NM_NHOM.map((nm) => ({ nm, v: giaTri(pos.filter((r) => r.po_date.startsWith(y) && (NM_NHOM.includes(r.plant) ? r.plant : 'Ngoài') === nm), metric) })),
  }));
  const max = Math.max(...cot.map((c) => c.phan.reduce((s, p) => s + p.v, 0)), 0);
  if (!max) return <EmptyState text="Chưa có số liệu" />;
  return (
    <>
      <div className="flex items-end gap-6 h-40 border-b border-slate-200 px-3">
        {cot.map((c) => {
          const tong = c.phan.reduce((s, p) => s + p.v, 0);
          return (
            <div key={c.y} className="flex flex-col items-center justify-end h-full w-14">
              <div className="text-[11px] font-bold text-slate-700 mb-0.5">{soGon(tong)}</div>
              <div className="w-7 flex flex-col-reverse gap-[2px] rounded-t overflow-hidden" style={{ height: `${(85 * tong) / max}%` }}>
                {c.phan
                  .filter((p) => p.v > 0)
                  .map((p) => (
                    <div key={p.nm} title={`${c.y} · ${p.nm}: ${p.v.toLocaleString('vi-VN')}`} style={{ flexGrow: p.v, flexBasis: 0, background: plantFill(p.nm) }} />
                  ))}
              </div>
            </div>
          );
        })}
      </div>
      <div className="flex gap-6 px-3 text-[11px] text-slate-500">
        {nam.map((y) => (
          <span key={y} className="w-14 text-center">
            {y}
          </span>
        ))}
      </div>
      <div className="flex flex-wrap gap-3 mt-2 text-[11px] text-slate-600">
        {NM_NHOM.filter((nm) => cot.some((c) => c.phan.find((p) => p.nm === nm)!.v > 0)).map((nm) => (
          <span key={nm} className="flex items-center gap-1">
            <span className="w-2.5 h-2.5 rounded-sm" style={{ background: plantFill(nm) }} />
            {nm === 'Ngoài' ? 'Bên ngoài' : nm}
          </span>
        ))}
      </div>
    </>
  );
}

export function KhHoSoDrawer({
  khach: k,
  pos,
  dots,
  canGia,
  onClose,
  onChanged,
  onEdit,
}: {
  khach: Customer;
  pos: PoRow[];
  dots: DeliveryRow[];
  canGia: boolean;
  onClose: () => void;
  onChanged: () => void;
  onEdit: () => void;
}) {
  const { can } = useAuth();
  const canSua = can('po.t') || can('po.s');
  const { data: h, error, reload } = useRpc<KhHoSo>('kh_ho_so', { p_id: k.id });
  const act = useAction();
  const [tab, setTab] = useState<Tab>('chung');
  const [chiSo, setChiSo] = useState<ChiSo>('po');
  const [poId, setPoId] = useState('');
  const [noiDung, setNoiDung] = useState('');
  const hieuLuc = pos.filter((r) => r.status !== 'HUY');
  const dh = tiLeDungHan(dots);
  const metric: ChiSo = canGia ? chiSo : 'po';
  const gui = () =>
    act.run(async () => {
      await rpc('po_comm_add', { p_id: Number(poId || pos[0]?.id), p_content: noiDung });
      setNoiDung('');
      await reload();
    });

  return (
    <DetailDrawer title={`${k.code} · ${k.name}`} subtitle={k.attrs.path} onClose={onClose}>
      <ErrorBox message={error || act.error} />
      <div className="grid grid-cols-3 gap-2 text-center">
        {[
          ['PO đang mở', hieuLuc.filter((r) => r.status !== 'HOAN_THANH').length],
          ['Tổng số PO', hieuLuc.length],
          ['Đúng hạn', dh.pct === null ? '—' : `${dh.pct}%`],
        ].map(([l, v]) => (
          <Card key={l as string} className="p-2">
            <div className="text-[10px] uppercase font-bold text-slate-500">{l}</div>
            <div className={cn('text-lg font-black', l === 'Đúng hạn' && dh.pct !== null && dh.pct < 80 ? 'text-rose-600' : 'text-slate-900')}>{v}</div>
          </Card>
        ))}
      </div>
      <Tabs<Tab>
        value={tab}
        onChange={setTab}
        tabs={[
          { id: 'chung', label: 'Thông tin' },
          { id: 'po', label: 'Lịch sử PO', count: pos.length },
          ...(can('bbgh.x') ? [{ id: 'bbgh' as Tab, label: 'BBGH', count: h?.notes.length }] : []),
          { id: 'trao-doi', label: 'Trao đổi', count: h?.comms.length },
          { id: 'ho-so', label: 'Đính kèm', count: h?.files.length },
        ]}
      />

      {tab === 'chung' && (
        <>
          <Card className="p-3 grid sm:grid-cols-2 gap-1.5 text-xs">
            <div>Mã số thuế: {k.tax_code || '—'}</div>
            <div>{k.active ? <StatusChip tone="xong">Đang giao dịch</StatusChip> : <StatusChip tone="mo">Ngừng giao dịch</StatusChip>}</div>
            <div className="sm:col-span-2">Địa chỉ: {k.address || '—'}</div>
            {canSua && (
              <div className="sm:col-span-2">
                <button type="button" className={btnSecondary} onClick={onEdit}>
                  Sửa thông tin khách
                </button>
              </div>
            )}
          </Card>
          <LienHe key={`${k.contact}|${k.phone}|${k.name}`} customerId={k.id} canSua={canSua} onChanged={onChanged} />
          <Card className="p-3">
            <div className="flex flex-wrap items-center justify-between gap-2 mb-2">
              <b className="text-xs text-slate-800">{CHI_SO[metric]} theo năm và nhà máy</b>
              {canGia && <ChiSoChon value={metric} onChange={setChiSo} />}
            </div>
            <BieuDoNam pos={hieuLuc} metric={metric} />
          </Card>
        </>
      )}

      {tab === 'po' &&
        (pos.length === 0 ? (
          <EmptyState text="Chưa có PO" />
        ) : (
          <div className="space-y-1.5">
            {[...pos]
              .sort((a, b) => b.po_date.localeCompare(a.po_date))
              .map((r) => (
                <a key={r.id} href={`/po?id=${r.id}`} className="flex flex-wrap items-center gap-2 border border-slate-200 rounded-lg px-3 py-2 text-xs hover:border-blue-400">
                  <b className="text-blue-700">{r.po_no}</b>
                  <span className="text-slate-500">{fmtDate(r.po_date)}</span>
                  <PlantBadge plant={r.plant} />
                  <StatusBadge map={PO_STATUS} value={r.status} />
                  <WarningChip level={r.delay} />
                  <span className="ml-auto text-slate-500">
                    đã giao {fmtNum(r.delivered, 2)}/{fmtNum(r.qty, 2)}
                    {canGia && r.value_usd ? ` · ${soGon(r.value_usd)} USD` : ''}
                    {canGia && r.value_vnd ? ` · ${soGon(r.value_vnd)} VNĐ` : ''}
                  </span>
                </a>
              ))}
          </div>
        ))}

      {!h && !error && tab !== 'chung' && tab !== 'po' && <Skeleton />}
      {tab === 'bbgh' &&
        h &&
        (h.notes.length === 0 ? (
          <EmptyState text="Chưa có biên bản giao hàng" />
        ) : (
          <div className="space-y-1.5">
            {h.notes.map((n) => (
              <a key={n.id} href={`/bbgh?id=${n.id}`} className="flex flex-wrap items-center gap-2 border border-slate-200 rounded-lg px-3 py-2 text-xs hover:border-blue-400">
                <b className="text-blue-700">{n.doc_no}</b>
                <span className="text-slate-500">
                  {fmtDate(n.deliver_date)} · PO {n.po_no} · đợt {n.batch_no} · SL {fmtNum(n.qty, 2)}
                </span>
                <span className="ml-auto flex items-center gap-2">
                  <ApprovalStepper gon steps={bbSteps(n)} />
                  <StatusBadge map={BB_STATUS} value={n.status} />
                </span>
              </a>
            ))}
          </div>
        ))}

      {tab === 'trao-doi' && h && (
        <>
          {canSua && pos.length > 0 && (
            <div className="flex flex-col sm:flex-row gap-2">
              <select className={cn(inputCls, 'sm:w-48')} aria-label="PO" value={poId || pos[0].id} onChange={(e) => setPoId(e.target.value)}>
                {pos.map((r) => (
                  <option key={r.id} value={r.id}>
                    {r.po_no}
                  </option>
                ))}
              </select>
              <input className={inputCls} placeholder="Nội dung trao đổi với khách…" value={noiDung} onChange={(e) => setNoiDung(e.target.value)} />
              <button type="button" className={btnPrimary} disabled={act.busy || !noiDung.trim()} onClick={gui}>
                Ghi lại
              </button>
            </div>
          )}
          {h.comms.length === 0 ? (
            <EmptyState text="Chưa có trao đổi" />
          ) : (
            h.comms.map((c) => (
              <div key={c.id} className="border-b border-slate-100 pb-1.5 text-xs">
                <div className="text-[11px] text-slate-400">
                  {fmtTime(c.at)} · {c.by_name} · PO{' '}
                  <a className="text-blue-700" href={`/po?id=${c.po_id}`}>
                    {c.po_no}
                  </a>
                </div>
                <div className="whitespace-pre-wrap">{c.content}</div>
              </div>
            ))
          )}
        </>
      )}

      {tab === 'ho-so' &&
        h &&
        (h.files.length === 0 ? (
          <EmptyState text="Chưa có hồ sơ đính kèm" hint="Đính kèm thêm ở chi tiết PO hoặc BBGH." />
        ) : (
          h.files.map((f) => (
            <div key={f.id} className="flex items-center gap-2 text-xs border-b border-slate-100 py-1.5">
              {f.kind === 'LINK' ? <ExternalLink className="w-3.5 h-3.5 text-slate-400" /> : <Paperclip className="w-3.5 h-3.5 text-slate-400" />}
              <button
                type="button"
                className="text-blue-700 font-semibold text-left truncate"
                onClick={() => (f.kind === 'LINK' ? window.open(f.url!, '_blank', 'noopener,noreferrer') : act.run(() => moTep(f.path!)))}
              >
                {f.name}
              </button>
              <span className="ml-auto text-[11px] text-slate-400 whitespace-nowrap">PO {f.po_no}</span>
            </div>
          ))
        ))}
    </DetailDrawer>
  );
}
