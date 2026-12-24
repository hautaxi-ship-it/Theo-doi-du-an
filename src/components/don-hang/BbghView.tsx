'use client';

import React, { useEffect, useMemo, useState } from 'react';
import { Check, Eye, Paperclip, Plus, Printer, Undo2 } from 'lucide-react';
import { ApprovalStepper, Col, DataTable, DetailDrawer, FilterBar, KpiStrip, PageHeader, PlantBadge, ScopeSwitcher, Skeleton, Tabs, tachNhaMay, useFilters, usePhamVi } from '@/components/chung';
import { Card, ErrorBox, Field, Modal, btnDanger, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { rpc } from '@/lib/supabase';
import type { BbDetailData, BbRow, KhTree } from '@/types';
import { BB_STATUS, FilePanel, LogList, StatusBadge, bbSteps, nodeSet, td, th, treeOptions, useAction, useRpc } from './common';
import { BbWizard } from './BbWizard';
import { today } from './PoForm';

type TabId = 'toi' | 'CHO_KT' | 'CHO_DUYET' | 'DA_DUYET' | 'TRA_LAI' | 'HUY' | 'tat';
const viecToi = (n: BbRow) => n.can_check || n.can_approve || (n.mine && (n.status === 'TRA_LAI' || n.status === 'NHAP'));
const inBb = (id: number) => window.open(`/bbgh/in?id=${id}`, '_blank', 'noopener');
const MAC_DINH = { q: '', node_id: '', po: '', dot: '', nguoi: '', tu: '', den: '' };

interface Buoc {
  id: number;
  step: 'KT' | 'DUYET';
}

/** Kiểm tra / duyệt / trả lại, dùng chung cho dòng trong bảng và khung chi tiết */
function useDuyet(done: () => void) {
  const act = useAction();
  const [reject, setReject] = useState<Buoc | null>(null);
  const [reason, setReason] = useState('');
  const gui = (b: Buoc, ok: boolean, why = '') =>
    act.run(() => rpc('bbgh_step', { p_id: b.id, p_step: b.step, p_ok: ok, p_reason: why })).then((r) => {
      if (!r) return;
      setReject(null);
      setReason('');
      done();
    });
  const dong = (b: Buoc) => {
    if (window.confirm(b.step === 'KT' ? 'Xác nhận đã kiểm tra biên bản?' : 'Duyệt biên bản? Duyệt xong không sửa được.')) gui(b, true);
  };
  const modal = (
    <Modal
      open={!!reject}
      title="Trả lại người lập"
      onClose={() => setReject(null)}
      footer={
        <button type="button" className={btnDanger} disabled={act.busy || !reason.trim()} onClick={() => gui(reject!, false, reason)}>
          Trả lại
        </button>
      }
    >
      <ErrorBox message={act.error} />
      <Field label="Lý do" required>
        <textarea className={inputCls} rows={3} value={reason} onChange={(e) => setReason(e.target.value)} />
      </Field>
    </Modal>
  );
  return { act, dong, traLai: setReject, modal };
}

function NutDuyet({ n, d }: { n: BbRow; d: ReturnType<typeof useDuyet> }) {
  const step = n.can_check ? 'KT' : n.can_approve ? 'DUYET' : null;
  if (!step) return null;
  return (
    <>
      <button type="button" className={btnPrimary} disabled={d.act.busy} onClick={() => d.dong({ id: n.id, step })}>
        <Check className="w-3.5 h-3.5" /> {step === 'KT' ? 'Kiểm tra' : 'Duyệt'}
      </button>
      <button type="button" className={btnSecondary} onClick={() => d.traLai({ id: n.id, step })}>
        <Undo2 className="w-3.5 h-3.5" /> Trả lại
      </button>
    </>
  );
}

function BbDetail({ id, onClose, onChanged, onEdit }: { id: number; onClose: () => void; onChanged: () => void; onEdit: (n: BbDetailData) => void }) {
  const { can } = useAuth();
  const { data: n, error, reload } = useRpc<BbDetailData>('bbgh_get', { p_id: id });
  const done = () => {
    reload();
    onChanged();
  };
  const d = useDuyet(done);
  return (
    <DetailDrawer
      title={n ? `BBGH ${n.doc_no}` : 'BBGH'}
      subtitle={n ? `PO ${n.po_no} · ${n.customer_name}` : undefined}
      onClose={onClose}
      footer={
        n && (
          <>
            <button type="button" className={btnSecondary} onClick={() => inBb(n.id)}>
              <Printer className="w-3.5 h-3.5" /> In / PDF
            </button>
            {n.can_edit && (
              <>
                <button
                  type="button"
                  className={btnSecondary}
                  disabled={d.act.busy}
                  onClick={() => window.confirm('Hủy biên bản này?') && d.act.run(() => rpc('bbgh_cancel', { p_id: id })).then((r) => r && done())}
                >
                  Hủy biên bản
                </button>
                <button type="button" className={btnSecondary} onClick={() => onEdit(n)}>
                  {n.status === 'TRA_LAI' ? 'Sửa và gửi lại' : n.status === 'NHAP' ? 'Làm tiếp' : 'Sửa'}
                </button>
              </>
            )}
            <NutDuyet n={n} d={d} />
          </>
        )
      }
    >
      <ErrorBox message={error || d.act.error} />
      {!n && !error && <Skeleton />}
      {n && (
        <>
          <div className="flex flex-wrap items-center gap-2">
            <StatusBadge map={BB_STATUS} value={n.status} />
            <PlantBadge plant={n.plant} />
          </div>
          {n.reject_reason && n.status === 'TRA_LAI' && <ErrorBox message={`Bị trả lại: ${n.reject_reason}`} />}
          <Card className="p-3">
            <ApprovalStepper steps={bbSteps(n)} />
          </Card>
          <Card className="p-3 grid sm:grid-cols-2 gap-1.5 text-xs">
            <div>
              PO:{' '}
              <a className="text-blue-700 font-semibold" href={`/po/${n.po_id}`}>
                {n.po_no}
              </a>
            </div>
            <div>Khách: {n.customer_name}</div>
            <div>
              Đợt {n.batch_no} · hạn {fmtDate(n.batch_due)}
            </div>
            <div>Ngày giao: {fmtDate(n.deliver_date)}</div>
            {n.note && <div className="sm:col-span-2">Ghi chú: {n.note}</div>}
          </Card>
          <div className="overflow-x-auto">
            <table className="w-full">
              <thead>
                <tr className="border-b border-slate-200">
                  {['Hạng mục', 'SL PO', 'Đã giao trước', 'Lần này', 'Còn lại'].map((h) => (
                    <th key={h} className={th}>
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {n.lines.map((l) => (
                  <tr key={l.line_id} className="border-b border-slate-100">
                    <td className={td}>{l.name}</td>
                    <td className={td}>
                      {fmtNum(l.po_qty, 2)} {l.unit}
                    </td>
                    <td className={td}>{fmtNum(l.before, 2)}</td>
                    <td className={`${td} font-bold`}>{fmtNum(l.qty, 2)}</td>
                    <td className={td}>{fmtNum(l.po_qty - l.before - l.qty, 2)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <div className="text-xs font-bold text-slate-700">Vận chuyển</div>
          <Card className="p-3 grid sm:grid-cols-2 gap-1.5 text-xs">
            <div>Biển số xe: {n.truck_no || '—'}</div>
            <div>Tài xế: {n.driver || '—'}</div>
            <div>Người nhận: {n.receiver || '—'}</div>
            <div>Địa điểm giao: {n.place || '—'}</div>
          </Card>
          <div className="text-xs font-bold text-slate-700">Hồ sơ đính kèm</div>
          <FilePanel ent="bb" entId={id} files={n.files} canEdit={(can('bbgh.lap') || can('po.s')) && n.status !== 'DA_DUYET' && n.status !== 'HUY'} onChange={done} />
          <div className="text-xs font-bold text-slate-700">Lịch sử thay đổi</div>
          <LogList logs={n.logs} />
        </>
      )}
      {d.modal}
    </DetailDrawer>
  );
}

export function BbghView() {
  const { can } = useAuth();
  const { data, error, loading, reload } = useRpc<BbRow[]>('bbgh_list');
  const tree = useRpc<KhTree>(can('po.x') ? 'kh_tree' : null);
  const { filters: f, set, replace, reset } = useFilters('bbgh', MAC_DINH);
  const [tab, setTab] = useState<TabId>('tat');
  const [open, setOpen] = useState<number | null>(null);
  const [wizard, setWizard] = useState<{ note?: BbDetailData; initial?: { po_id: number; delivery_id: number } } | null>(null);
  const [ver, setVer] = useState(0);
  const d = useDuyet(reload);
  const pv = usePhamVi();

  useEffect(() => {
    const u = new URLSearchParams(window.location.search);
    const id = Number(u.get('id'));
    if (id) setOpen(id);
    const po_id = Number(u.get('po'));
    const delivery_id = Number(u.get('dot'));
    if (po_id && delivery_id) setWizard({ initial: { po_id, delivery_id } });
  }, []);

  const loc = useMemo(() => {
    if (!data) return data;
    const nhom = f.node_id ? nodeSet(tree.data?.nodes || [], Number(f.node_id)) : null;
    const q = f.q.trim().toLowerCase();
    return data.filter(
      (n) =>
        (!q || n.doc_no.toLowerCase().includes(q)) &&
        (!nhom || nhom.has(n.node_id)) &&
        pv.trongPv(n.plant) &&
        (!f.po || String(n.po_id) === f.po) &&
        (!f.dot || String(n.batch_no) === f.dot) &&
        (!f.nguoi || n.created_name === f.nguoi) &&
        (!f.tu || n.deliver_date >= f.tu) &&
        (!f.den || n.deliver_date <= f.den)
    );
  }, [data, tree.data, f.q, f.node_id, pv.nm, f.po, f.dot, f.nguoi, f.tu, f.den]);
  const trongTab = (n: BbRow, t: TabId) => (t === 'tat' ? true : t === 'toi' ? viecToi(n) : n.status === t);
  const rows = loc?.filter((n) => trongTab(n, tab));
  const dem = (t: TabId) => (loc || []).filter((n) => trongTab(n, t)).length;

  const thang = today().slice(0, 7);
  const all = (data || []).filter((n) => pv.trongPv(n.plant));
  const duyet = (n: BbRow) => n.status === 'DA_DUYET' && (n.approved_at || '').slice(0, 7) === thang;
  const duyetThang = all.filter(duyet);
  const slGiao = (ds: BbRow[]) => ds.filter((n) => n.status === 'DA_DUYET' && n.deliver_date.slice(0, 7) === thang).reduce((s, n) => s + Number(n.qty), 0);
  const giaoThang = slGiao(all);
  const cua = (p: string) => (data || []).filter((n) => n.plant === p);
  const theoNm = (g: (n: BbRow) => boolean) => tachNhaMay(pv, (p) => cua(p).filter(g).length);
  const the = (id: TabId, label: string, value: number, tone?: 'do' | 'cam' | 'xong') => ({
    id,
    label,
    value,
    tone,
    active: tab === id,
    tach: theoNm((n) => n.status === id),
    onClick: () => setTab(tab === id ? 'tat' : id),
  });

  const uniq = (g: (n: BbRow) => [string, string]) => Array.from(new Map(all.map(g)).entries()).sort((a, b) => a[1].localeCompare(b[1], 'vi', { numeric: true }));
  const columns: Col<BbRow>[] = [
    {
      id: 'so',
      label: 'Số chứng từ',
      value: (n) => n.doc_no,
      cell: (n) => (
        <>
          <b className="text-blue-700">{n.doc_no}</b>
          {n.n_files > 0 && <Paperclip className="inline w-3 h-3 ml-1 text-slate-400" aria-label={`${n.n_files} tệp đính kèm`} />}
          <div className="mt-0.5">
            <StatusBadge map={BB_STATUS} value={n.status} />
          </div>
        </>
      ),
    },
    { id: 'ngay', label: 'Ngày giao', value: (n) => n.deliver_date, export: (n) => fmtDate(n.deliver_date), cell: (n) => fmtDate(n.deliver_date) },
    {
      id: 'po',
      label: 'PO · Khách',
      value: (n) => `${n.po_no} · ${n.customer_name}`,
      cell: (n) => (
        <>
          <b>{n.po_no}</b>
          <div className="text-[11px] text-slate-400">{n.customer_name}</div>
        </>
      ),
    },
    { id: 'nm', label: 'Nhà máy', value: (n) => n.plant, cell: (n) => <PlantBadge plant={n.plant} /> },
    { id: 'dot', label: 'Đợt', value: (n) => n.batch_no },
    {
      id: 'hm',
      label: 'Hạng mục',
      value: (n) => n.items.map((i) => `${i.name}: ${i.qty} ${i.unit}`).join('; '),
      cell: (n) => (
        <div className="max-w-[220px]">
          {n.items.slice(0, 2).map((i) => (
            <div key={i.name} className="truncate" title={i.name}>
              {i.name}: {fmtNum(i.qty, 2)} {i.unit}
            </div>
          ))}
          {n.items.length > 2 && <div className="text-[11px] text-slate-400">+{n.items.length - 2} hạng mục</div>}
        </div>
      ),
    },
    { id: 'sl', label: 'Tổng SL', value: (n) => Number(n.qty || 0), align: 'right', cell: (n) => <b>{fmtNum(n.qty, 2)}</b> },
    { id: 'duyet', label: 'Lập → Kiểm → Duyệt', cell: (n) => <ApprovalStepper gon steps={bbSteps(n)} /> },
    { id: 'nguoi', label: 'Người lập', value: (n) => n.created_name, hidden: true },
    { id: 'tt', label: 'Trạng thái', value: (n) => BB_STATUS[n.status][0], hidden: true },
    { id: 'xe', label: 'Biển số xe', value: (n) => n.truck_no, hidden: true },
  ];

  return (
    <div>
      <ScopeSwitcher />
      <PageHeader
        title="Biên bản giao hàng khách"
        subtitle="Lập → Kiểm tra → Duyệt. Chỉ biên bản đã duyệt mới tính là đã giao."
        actions={
          can('bbgh.lap') && (
            <button type="button" className={btnPrimary} onClick={() => setWizard({})}>
              <Plus className="w-3.5 h-3.5" /> Lập biên bản
            </button>
          )
        }
      />
      <ErrorBox message={error || d.act.error} />
      <KpiStrip
        loading={!data}
        items={[
          the('CHO_KT', 'Chờ kiểm tra', all.filter((n) => n.status === 'CHO_KT').length, 'cam'),
          the('CHO_DUYET', 'Chờ duyệt', all.filter((n) => n.status === 'CHO_DUYET').length, 'cam'),
          the('TRA_LAI', 'Bị trả lại', all.filter((n) => n.status === 'TRA_LAI').length, 'do'),
          { id: 'thang', label: 'Đã duyệt trong tháng', value: duyetThang.length, tach: theoNm(duyet), tone: 'xong', onClick: () => setTab('DA_DUYET') },
          { id: 'sl', label: 'Số lượng đã giao trong tháng', value: fmtNum(giaoThang, 2), sub: 'theo ngày giao', tach: tachNhaMay(pv, (p) => fmtNum(slGiao(cua(p)), 2)) },
        ]}
      />
      <Tabs<TabId>
        value={tab}
        onChange={setTab}
        tabs={(
          [
            ['toi', 'Việc của tôi'],
            ['CHO_KT', 'Chờ kiểm tra'],
            ['CHO_DUYET', 'Chờ duyệt'],
            ['DA_DUYET', 'Đã duyệt'],
            ['TRA_LAI', 'Trả lại'],
            ['HUY', 'Đã hủy'],
            ['tat', 'Tất cả'],
          ] as [TabId, string][]
        ).map(([id, label]) => ({ id, label, count: dem(id) }))}
      />
      <FilterBar
        page="bbgh"
        filters={f}
        set={set}
        replace={replace}
        reset={reset}
        search={{ key: 'q', placeholder: 'Tìm số chứng từ…' }}
        defs={[
          { key: 'node_id', label: 'Khách hàng', options: treeOptions(tree.data?.nodes || []) },
          { key: 'po', label: 'PO', options: uniq((n) => [String(n.po_id), n.po_no]) },
          { key: 'dot', label: 'Đợt', options: uniq((n) => [String(n.batch_no), String(n.batch_no)]) },
          { key: 'nguoi', label: 'Người lập', phu: true, options: uniq((n) => [n.created_name || '', n.created_name || '—']) },
          { key: 'tu', label: 'Giao từ', type: 'date', phu: true },
          { key: 'den', label: 'đến', type: 'date', phu: true },
        ]}
      />
      <DataTable
        id="bbgh"
        rows={rows}
        columns={columns}
        rowKey={(n) => n.id}
        onRowClick={(n) => setOpen(n.id)}
        loading={loading}
        exportName="BBGH"
        plantOf={(n) => n.plant}
        empty={tab === 'toi' ? 'Không có biên bản nào chờ bạn xử lý' : 'Không có biên bản phù hợp'}
        actions={(n) => (
          <span className="inline-flex gap-1">
            <NutDuyet n={n} d={d} />
            <button type="button" className={btnSecondary} title="Xem" aria-label="Xem" onClick={() => setOpen(n.id)}>
              <Eye className="w-3.5 h-3.5" />
            </button>
            <button type="button" className={btnSecondary} title="In / PDF" aria-label="In" onClick={() => inBb(n.id)}>
              <Printer className="w-3.5 h-3.5" />
            </button>
          </span>
        )}
      />
      {open && !wizard && <BbDetail key={`${open}-${ver}`} id={open} onClose={() => setOpen(null)} onChanged={reload} onEdit={(note) => setWizard({ note })} />}
      {wizard && (
        <BbWizard
          {...wizard}
          onClose={() => {
            setWizard(null);
            setVer((v) => v + 1);
            reload();
          }}
          onSaved={(id, sent) => {
            reload();
            if (sent) setOpen(id);
          }}
        />
      )}
      {d.modal}
    </div>
  );
}
