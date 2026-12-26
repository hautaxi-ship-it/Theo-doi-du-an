'use client';

// Tab Tổng quan của PO: chuỗi nhà máy, mốc thời gian, chỉ đạo, bản đồ PO → LSX → IO, hạng mục.
import React, { useState } from 'react';
import { AlertTriangle, Building2, CalendarDays, Info, Plus, Workflow } from 'lucide-react';
import { Card, PlantBadge, ProgressBar, StatusChip } from '@/components/chung';
import { ErrorBox, fmtDate, fmtNum } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import { useAuth } from '@/context/AuthContext';
import { LSX_KIND_LABEL, type PoDetailData } from '@/types';
import { Money, NhanChoIo, mauPct, tenPhuTrach, td, th, useRpc } from '../common';
import { hangPo } from '@/components/ke-hoach/gom';

const PLANT_TRACK = ['THCK', 'NMK', 'TBCD'];
const NhaMay = ({ p }: { p: string }) => (PLANT_TRACK.includes(p) ? <PlantBadge plant={p} /> : <span className="px-1.5 py-0.5 rounded border border-slate-300 text-[10px] font-bold text-slate-500">{p}</span>);

function Khung({ icon, title, children }: { icon: React.ReactNode; title: string; children: React.ReactNode }) {
  return (
    <Card className="p-4 space-y-2.5">
      <h3 className="text-xs font-bold text-slate-800 uppercase tracking-wide flex items-center gap-2">
        {icon}
        {title}
      </h3>
      <div className="space-y-2 text-xs">{children}</div>
    </Card>
  );
}
const Dong = ({ label, children }: { label: string; children: React.ReactNode }) => (
  <div className="flex justify-between gap-3">
    <span className="text-slate-500">{label}</span>
    <span className="font-semibold text-slate-800 text-right">{children}</span>
  </div>
);

/** PO chỉ đứng pháp nhân: PO → IO pháp nhân đặt → LSX nhà máy sản xuất → IO gia công cho nhà máy cùng làm */
function ChuoiPhapNhan({ po }: { po: PoDetailData }) {
  const { data, error } = useRpc<{ code: string; co: string[] }[]>('po_chuoi', { p_id: po.id });
  const nmCua = (code: string) => po.lsx.find((x) => x.code === code)?.plant || code.split('-')[0];
  const O = ({ children, cho }: { children: React.ReactNode; cho?: boolean }) => (
    <span className={cn('inline-block rounded-md border px-2 py-1 text-[11px] font-semibold whitespace-nowrap', cho ? 'border-dashed border-slate-300 text-slate-500' : 'border-blue-300 text-slate-800')}>
      {children}
    </span>
  );
  // mũi tên đi liền ô phía sau để khi xuống dòng không bị bỏ lại cuối dòng
  const Buoc = ({ children, cho }: { children: React.ReactNode; cho?: boolean }) => (
    <span className="inline-flex items-center gap-2">
      <span className="text-slate-500">→</span>
      <O cho={cho}>{children}</O>
    </span>
  );
  const dau = <O>PO ({po.plant}, chỉ đứng pháp nhân)</O>;
  return (
    <div className="rounded-xl border border-slate-200 divide-y divide-slate-100">
      <ErrorBox message={error} />
      {data?.length === 0 && (
        <div className="flex flex-wrap items-center gap-2 p-2">
          {dau}
          <Buoc cho>IO {po.plant} đặt nhà máy sản xuất (chưa lập)</Buoc>
          <Buoc cho>LSX tại nhà máy sản xuất (chưa phát hành)</Buoc>
        </div>
      )}
      {data?.map((c) => (
        <div key={c.code} className="flex flex-wrap items-center gap-2 p-2">
          {dau}
          <Buoc cho>
            IO {po.plant} đặt {nmCua(c.code)} (chưa lập)
          </Buoc>
          <Buoc>LSX {c.code}</Buoc>
          {c.co.map((p) => (
            <Buoc key={p} cho>
              IO {nmCua(c.code)} đặt {p} (chưa lập)
            </Buoc>
          ))}
        </div>
      ))}
    </div>
  );
}

export function PoTongQuan({ po, onRuiRo }: { po: PoDetailData; onRuiRo: () => void }) {
  const { can } = useAuth();
  const [sapCo, setSapCo] = useState<string | null>(null);
  const dotCho = po.batches.find((b) => !b.done);
  const them = (label: string, module: string) => (
    <button type="button" className="text-[11px] font-bold text-blue-700 hover:underline inline-flex items-center gap-0.5" onClick={() => setSapCo(`${label}: sắp có (${module})`)}>
      <Plus className="w-3 h-3" /> {label}
    </button>
  );
  return (
    <div className="space-y-4">
      <div className="grid md:grid-cols-3 gap-4">
        <Khung icon={<Building2 className="w-4 h-4 text-blue-600" />} title="Chuỗi 3 nhà máy tham gia">
          <Dong label="NM chủ trì">
            <NhaMay p={po.plant} />
          </Dong>
          {po.chi_phap_nhan && <p className="text-[11px] font-semibold text-amber-700 text-right">{po.plant}: chỉ đứng pháp nhân, không sản xuất</p>}
          <Dong label="NM phối hợp">
            {po.co_plants.length ? (
              <span className="inline-flex flex-wrap justify-end gap-1">
                {po.co_plants.map((p) => (
                  <NhaMay key={p} p={p} />
                ))}
              </span>
            ) : (
              <span className="font-normal text-slate-400">{po.lsx.length ? 'Không có' : 'Chưa có LSX'}</span>
            )}
          </Dong>
          <Dong label="NV kinh doanh">{tenPhuTrach(po.sales)}</Dong>
          <Dong label="CV kế hoạch">{tenPhuTrach(po.planner)}</Dong>
        </Khung>
        <Khung icon={<CalendarDays className="w-4 h-4 text-blue-600" />} title="Mốc thời gian trọng yếu">
          <Dong label="Ngày đặt hàng">{fmtDate(po.po_date)}</Dong>
          <Dong label="Ngày nhận PO">{fmtDate(po.received_date)}</Dong>
          <Dong label="Hạn giao theo hợp đồng">{po.contract_due ? fmtDate(po.contract_due) : '—'}</Dong>
          <Dong label="Đợt giao gần nhất">{dotCho ? `Đợt ${dotCho.no} · ${fmtDate(dotCho.due)}` : '—'}</Dong>
          <Dong label="Ngày giao thực tế">{po.done_date ? <span className="text-emerald-600">{fmtDate(po.done_date)}</span> : <span className="font-normal text-slate-400">Chưa giao đủ</span>}</Dong>
        </Khung>
        <Khung icon={<Info className="w-4 h-4 text-amber-600" />} title="Chỉ đạo kế hoạch & lưu ý">
          <p className={cn('leading-relaxed whitespace-pre-wrap', po.directive ? 'text-slate-800' : 'text-slate-400')}>{po.directive || 'Chưa có chỉ đạo.'}</p>
          {po.note && <p className="text-slate-500">Ghi chú: {po.note}</p>}
          <button type="button" onClick={onRuiRo} className={cn('inline-flex items-center gap-1.5 font-semibold hover:underline', po.n_risk_open ? 'text-rose-600' : 'text-slate-500')}>
            <AlertTriangle className="w-3.5 h-3.5" />
            {po.n_risk_open ? `${po.n_risk_open} bất cập đang mở` : 'Không có bất cập đang mở'}
          </button>
        </Khung>
      </div>

      <Card className="p-4 space-y-3">
        <h3 className="text-sm font-bold text-slate-900 flex items-center gap-2">
          <Workflow className="w-4 h-4 text-blue-600" /> Bản đồ chuỗi sản xuất PO → LSX → IO
        </h3>
        {sapCo && <div className="text-xs text-amber-700">{sapCo}</div>}
        {po.chi_phap_nhan && <ChuoiPhapNhan po={po} />}
        <div className="grid md:grid-cols-3 gap-3 items-start">
          <div className="rounded-xl border border-blue-300 p-3 space-y-1">
            <div className="text-[10px] font-bold text-blue-700 uppercase">Cấp 1 · PO khách hàng</div>
            <div className="text-sm font-bold text-slate-900 break-all">{po.po_no}</div>
            <div className="text-xs text-slate-500">{po.customer_name}</div>
            <div className={cn('text-xs font-bold', mauPct(po.pct).chu)}>Tiến độ tổng: {po.pct}%</div>
            <ProgressBar parts={[{ label: '', value: po.pct, className: mauPct(po.pct).nen }]} title={`${po.pct}%`} />
          </div>
          <div className="rounded-xl border border-slate-300 p-3 space-y-2">
            <div className="flex justify-between items-center gap-2">
              <span className="text-[10px] font-bold text-slate-600 uppercase">Cấp 2 · Lệnh sản xuất ({po.lsx.length})</span>
              {can('lsx.tao') && (
                <a href={`/ke-hoach/lsx?tao=1&po=${po.id}`} className="text-xs font-bold text-blue-700 hover:underline">
                  + Thêm LSX
                </a>
              )}
            </div>
            {po.lsx.length === 0 && <div className="text-xs text-slate-400">Chưa phát hành LSX</div>}
            <div className="space-y-1.5 max-h-72 overflow-y-auto">
              {po.lsx.map((x) => (
                <a key={x.code} href={`/ke-hoach/lsx/${encodeURIComponent(x.code)}`} className="block rounded-lg border border-slate-200 px-2 py-1.5 hover:border-blue-400">
                  <div className="font-mono text-[11px] font-bold text-blue-700 break-all">{x.code}</div>
                  <div className="flex items-center gap-1.5 text-[11px] text-slate-500">
                    <NhaMay p={x.plant} /> {LSX_KIND_LABEL[x.kind] || x.kind}
                    {x.status === 'HUY' && <StatusChip tone="mo">Hủy</StatusChip>}
                    <b className={cn('ml-auto', mauPct(x.pct).chu)}>{x.pct}%</b>
                  </div>
                  {po.chi_phap_nhan && x.kind !== 'F' && x.status !== 'HUY' && (
                    <div className="mt-1">
                      <NhanChoIo tu={po.plant} />
                    </div>
                  )}
                </a>
              ))}
            </div>
          </div>
          <div className="rounded-xl border border-slate-300 p-3 space-y-2">
            <div className="flex justify-between items-center gap-2">
              <span className="text-[10px] font-bold text-slate-600 uppercase">Cấp 3 · Đơn hàng nội bộ (IO)</span>
              {them('Thêm IO', 'phân hệ IO')}
            </div>
            {/* phân hệ IO: mỗi dòng "NM đặt → NM làm · %" */}
            <div className="text-xs text-slate-400">Sắp có (phân hệ Đơn hàng nội bộ)</div>
          </div>
        </div>
      </Card>

      <Card className="p-4 space-y-2">
        <h3 className="text-xs font-bold text-slate-800 uppercase tracking-wide">Hạng mục ({po.lines.length})</h3>
        <div className="overflow-x-auto">
          <table className="w-full">
            <thead>
              <tr className="border-b border-slate-200">
                {['#', 'Hạng mục', 'Số lượng', 'Hạn giao', 'SL LSX loạt', 'Sản xuất', 'Sẵn sàng giao (gợi ý)', 'Đã giao', 'Tình trạng hàng', ...(po.can_gia ? ['Đơn giá'] : [])].map((h) => (
                  <th key={h} className={th}>
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {po.lines.map((l) => (
                <tr key={l.id} className="border-b border-slate-100">
                  <td className={td}>{l.seq}</td>
                  <td className={td}>
                    <b>{l.name}</b>
                    {l.code && <div className="text-[11px] text-slate-400">{l.code}</div>}
                  </td>
                  <td className={td}>
                    {fmtNum(l.qty, 2)} {l.unit}
                  </td>
                  <td className={td}>{fmtDate(l.due)}</td>
                  <td className={cn(td, l.qty_l > l.qty && 'text-amber-600 font-bold')} title={l.qty_l > l.qty ? 'Vượt số lượng PO' : ''}>
                    {fmtNum(l.qty_l, 2)}
                  </td>
                  <td className={td}>{l.prod}%</td>
                  <td className={td}>{l.ready > 0 ? fmtNum(l.ready, 2) : '—'}</td>
                  <td className={td}>{fmtNum(l.delivered, 2)}</td>
                  <td className={td}>
                    <StatusChip tone={hangPo(l.qty, l.co, l.delivered)[1]}>{hangPo(l.qty, l.co, l.delivered)[0]}</StatusChip>
                  </td>
                  {po.can_gia && (
                    <td className={td}>
                      <Money usd={l.price_usd} vnd={l.price_vnd} />
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </Card>
    </div>
  );
}
