'use client';

import React, { useMemo, useState } from 'react';
import { ChevronLeft, ChevronRight, FileSpreadsheet, Plus } from 'lucide-react';
import { Col, Countdown, DataTable, EmptyState, FilterBar, KpiStrip, PageHeader, PlantBadge, ProgressBar, ScopeSwitcher, Skeleton, Tabs, WarningChip, StatusChip, soNgay, tachNhaMay, useFilters, useLuu, usePhamVi } from '@/components/chung';
import { Card, ErrorBox, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { exportSheet, exportSheets } from '@/lib/dh-excel';
import { cn } from '@/lib/utils';
import type { DeliveryRow, KhTree, PoRow } from '@/types';
import { LOAI_KHACH, loaiKhach, nodeSet, treeOptions, useRpc } from './common';
import { today } from './PoForm';

const MAC_DINH = { q: '', node_id: '', loai: '', tinh: '', tu: '', den: '' };
type Che = 'ds' | 'lich' | 'khach';
type Nhom = '' | 'tuan' | 'khach' | 'nm';
type Dot = DeliveryRow & { customer_id: number; node_id: number; loai: string; san: Record<number, number> };

const cong = (d: string, n: number) => new Date(Date.parse(d) + n * 86400000).toISOString().slice(0, 10);
const thuHai = (d: string) => cong(d, -((new Date(d + 'T00:00:00Z').getUTCDay() + 6) % 7));
const tuan = (d: string) => `Tuần ${fmtDate(thuHai(d))} – ${fmtDate(cong(thuHai(d), 6))}`;
const tinhTrang = (r: Dot) => (r.done ? 'XONG' : r.status_manual ? 'DUNG_TAY' : r.delay === 'TRE' ? 'TRE' : r.delay === 'NGUY_CO' ? 'NGUY_CO' : 'DUNG');
const MAU: Record<string, string> = {
  XONG: 'bg-emerald-100 text-emerald-800 border-emerald-300',
  TRE: 'bg-rose-100 text-rose-800 border-rose-300',
  NGUY_CO: 'bg-amber-100 text-amber-900 border-amber-300',
  DUNG: 'bg-blue-100 text-blue-800 border-blue-300',
  DUNG_TAY: 'bg-slate-200 text-slate-600 border-slate-300',
};

function Nhan({ r }: { r: Dot }) {
  if (r.done)
    return (
      <>
        <StatusChip tone="xong">Đã giao đủ</StatusChip>
        <div className="text-[11px] text-slate-500">
          {fmtDate(r.done_date)} · {r.on_time ? 'đúng hạn' : 'trễ hạn'}
        </div>
      </>
    );
  if (r.status_manual) return <StatusChip tone="cam">PO tạm dừng</StatusChip>;
  return r.delay === 'TRE' || r.delay === 'NGUY_CO' ? <WarningChip level={r.delay} /> : <StatusChip tone="xanh">Đúng tiến độ</StatusChip>;
}

function HangMuc({ r }: { r: Dot }) {
  return (
    <div className="space-y-1.5 min-w-[220px]">
      {r.lines.map((l) => {
        const giao = Math.min(l.delivered, l.qty);
        const san = r.san[l.line_id] || 0;
        const con = Math.max(0, l.qty - giao - san);
        return (
          <div key={l.line_id}>
            <div className="flex justify-between gap-2">
              <span className="truncate" title={l.name}>{l.name}</span>
              <span className="text-slate-400 whitespace-nowrap">
                {fmtNum(l.qty, 2)} {l.unit}
              </span>
            </div>
            <ProgressBar
              total={l.qty}
              parts={[
                { label: 'Đã giao', value: giao, className: 'bg-emerald-500' },
                { label: 'Sẵn sàng', value: san, className: 'bg-blue-500' },
              ]}
            />
            <div className="text-[10px] text-slate-500">
              Đã giao {fmtNum(giao, 2)} · sẵn sàng {fmtNum(san, 2)} · còn lại {fmtNum(con, 2)}
            </div>
          </div>
        );
      })}
    </div>
  );
}

export function GiaoHangView() {
  const { can } = useAuth();
  const gh = useRpc<DeliveryRow[]>('giao_hang_list');
  const po = useRpc<{ rows: PoRow[] }>('po_list', { p: {} });
  const tree = useRpc<KhTree>('kh_tree');
  const { filters: f, set, replace, reset } = useFilters('giao-hang', MAC_DINH);
  const [che, setChe] = useLuu<Che>('giao-hang:che', 'ds');
  const [nhom, setNhom] = useLuu<Nhom>('giao-hang:nhom', '');
  const [moc, setMoc] = useState(() => thuHai(today()));
  const td = today();
  const pv = usePhamVi();

  const all = useMemo<Dot[] | null>(() => {
    if (!gh.data || !po.data) return null;
    const theoPo = new Map(po.data.rows.map((r) => [r.id, r]));
    // số "sẵn sàng" là của cả hạng mục: chia dần cho các đợt chưa giao đủ theo hạn
    const kho = new Map<number, number>();
    return [...gh.data]
      .sort((a, b) => a.due.localeCompare(b.due))
      .map((b) => {
        const p = theoPo.get(b.po_id);
        const san: Record<number, number> = {};
        for (const l of b.lines) {
          const con = kho.get(l.line_id) ?? l.ready;
          const lay = b.status_manual ? 0 : Math.max(0, Math.min(con, l.qty - l.delivered));
          san[l.line_id] = lay;
          kho.set(l.line_id, con - lay);
        }
        return { ...b, san, customer_id: p?.customer_id || 0, node_id: p?.node_id || 0, loai: p ? loaiKhach(p.attrs) : '' };
      });
  }, [gh.data, po.data]);

  const rows = useMemo(() => {
    if (!all) return null;
    const nh = f.node_id ? nodeSet(tree.data?.nodes || [], Number(f.node_id)) : null;
    const q = f.q.trim().toLowerCase();
    return all.filter(
      (r) =>
        (!q || r.po_no.toLowerCase().includes(q)) &&
        (!nh || nh.has(r.node_id)) &&
        (!f.loai || r.loai === f.loai) &&
        pv.trongPv(r.plant) &&
        (!f.tinh || (f.tinh === 'CHUA' ? !r.done : tinhTrang(r) === f.tinh)) &&
        (!f.tu || r.due >= f.tu) &&
        (!f.den || r.due <= f.den)
    );
  }, [all, tree.data, f.q, f.node_id, f.loai, pv.nm, f.tinh, f.tu, f.den]);

  const den7 = (r: Dot) => !r.done && soNgay(r.due, td) >= 0 && soNgay(r.due, td) <= 7;
  const trong = (all || []).filter((r) => pv.trongPv(r.plant));
  const cua = (p: string) => (all || []).filter((r) => r.plant === p);
  const trongThang = (ds: Dot[]) => ds.filter((r) => r.done && (r.done_date || '').slice(0, 7) === td.slice(0, 7));
  const tyLe = (ds: Dot[]) => (ds.length ? `${Math.round((100 * ds.filter((r) => r.on_time).length) / ds.length)}%` : '—');
  const chuaGiao = (ds: Dot[]) => ds.filter((r) => !r.done).reduce((s, r) => s + (r.qty - r.delivered), 0);
  const laTre = (r: Dot) => tinhTrang(r) === 'TRE';
  const xongThang = trongThang(trong);
  const conGiao = chuaGiao(trong);
  const bat7 = f.tinh === 'CHUA' && f.tu === td && f.den === cong(td, 7);

  const dongXuat = (ds: Dot[]) =>
      ds.flatMap((r) =>
        r.lines.map((l) => ({
          'Hạn giao': fmtDate(r.due),
          'Số PO': r.po_no,
          'Khách hàng': r.customer_name,
          Đợt: r.no,
          'Nhà máy': r.plant,
          'Hạng mục': l.name,
          ĐVT: l.unit,
          'Cần giao': l.qty,
          'Đã giao': l.delivered,
          'Sẵn sàng': r.san[l.line_id] || 0,
          'Còn phải giao': Math.max(0, l.qty - l.delivered),
          'Tình trạng': r.done ? 'Đã giao đủ' : r.delay === 'TRE' ? 'Trễ hạn' : r.delay === 'NGUY_CO' ? 'Nguy cơ trễ' : r.status_manual ? 'PO tạm dừng' : 'Đúng tiến độ',
        }))
      );
  // Toàn khối: mỗi nhà máy một sheet kèm sheet gộp; đang chọn một nhà máy: một sheet của nhà máy đó
  const xuat = () => {
    const ten = `Giao-hang${pv.nm ? `-${pv.nm}` : ''}-${td}.xlsx`;
    if (pv.nm || pv.duoc.length < 2) return exportSheet(dongXuat(rows || []), 'Giao hang', ten);
    exportSheets([['Tat ca', dongXuat(rows || [])], ...pv.duoc.map((p): [string, Record<string, unknown>[]] => [p, dongXuat((rows || []).filter((r) => r.plant === p))])], ten);
  };

  const lapBb = (r: Dot) =>
    can('bbgh.lap') && !r.done && !r.status_manual ? (
      <a className={btnPrimary} href={`/bbgh?po=${r.po_id}&dot=${r.id}`}>
        <Plus className="w-3.5 h-3.5" /> Lập BBGH
      </a>
    ) : null;
  const columns: Col<Dot>[] = [
    {
      id: 'han',
      label: 'Hạn giao',
      value: (r) => r.due,
      cell: (r) => (
        <>
          <b>{fmtDate(r.due)}</b>
          <div>
            <Countdown due={r.due} done={r.done} today={td} />
          </div>
        </>
      ),
    },
    {
      id: 'po',
      label: 'PO · Khách',
      value: (r) => `${r.po_no} · ${r.customer_name}`,
      cell: (r) => (
        <>
          <a className="text-blue-700 font-bold" href={`/po/${r.po_id}`}>
            {r.po_no}
          </a>
          <div className="text-[11px] text-slate-400">{r.customer_name}</div>
        </>
      ),
    },
    { id: 'dot', label: 'Đợt', value: (r) => r.no },
    { id: 'nm', label: 'Nhà máy', value: (r) => r.plant, cell: (r) => <PlantBadge plant={r.plant} /> },
    { id: 'hm', label: 'Hạng mục: đã giao / sẵn sàng / còn lại', cell: (r) => <HangMuc r={r} /> },
    { id: 'tt', label: 'Tình trạng', value: (r) => tinhTrang(r), cell: (r) => <Nhan r={r} /> },
  ];
  const groupBy = nhom === 'tuan' ? (r: Dot) => tuan(r.due) : nhom === 'khach' ? (r: Dot) => r.customer_name : nhom === 'nm' ? (r: Dot) => r.plant : undefined;

  const ngayTuan = Array.from({ length: 7 }, (_, i) => cong(moc, i));
  const khach = Array.from(new Set((rows || []).map((r) => r.customer_name))).sort((a, b) => a.localeCompare(b, 'vi'));
  const dues = (rows || []).map((r) => r.due).concat(td).sort();
  const tuNgay = dues[0];
  const khoang = Math.max(1, soNgay(dues[dues.length - 1], tuNgay));
  const viTri = (d: string) => `${2 + (96 * soNgay(d, tuNgay)) / khoang}%`;

  return (
    <div>
      <ScopeSwitcher />
      <PageHeader
        title="Theo dõi giao hàng"
        subtitle="Đúng hạn tính theo hạn của từng đợt; chỉ BBGH đã duyệt mới tính là đã giao."
        actions={
          can('po.xl') && (
            <button type="button" className={btnSecondary} disabled={!rows?.length} onClick={xuat}>
              <FileSpreadsheet className="w-3.5 h-3.5" /> Xuất Excel
            </button>
          )
        }
      />
      <ErrorBox message={gh.error || po.error || tree.error} />
      <KpiStrip
        loading={!all}
        items={[
          { id: '7', label: 'Đến hạn trong 7 ngày', value: trong.filter(den7).length, tach: tachNhaMay(pv, (p) => cua(p).filter(den7).length), tone: 'cam', active: bat7, onClick: () => replace(bat7 ? {} : { tinh: 'CHUA', tu: td, den: cong(td, 7) }) },
          { id: 'tre', label: 'Đợt trễ', value: trong.filter(laTre).length, tach: tachNhaMay(pv, (p) => cua(p).filter(laTre).length), tone: 'do', active: f.tinh === 'TRE', onClick: () => replace(f.tinh === 'TRE' ? {} : { tinh: 'TRE' }) },
          {
            id: 'dh',
            label: 'Đúng hạn trong tháng',
            value: tyLe(xongThang),
            tach: tachNhaMay(pv, (p) => tyLe(trongThang(cua(p)))),
            sub: `${xongThang.filter((r) => r.on_time).length}/${xongThang.length} đợt giao đủ trong tháng`,
          },
          { id: 'con', label: 'Số lượng còn phải giao', value: fmtNum(conGiao, 2), tach: tachNhaMay(pv, (p) => fmtNum(chuaGiao(cua(p)), 2)), sub: 'cộng các đợt chưa đủ (nhiều ĐVT)', onClick: () => replace({ tinh: 'CHUA' }) },
        ]}
      />
      <Tabs<Che>
        value={che}
        onChange={setChe}
        tabs={[
          { id: 'ds', label: 'Danh sách', count: rows?.length },
          { id: 'lich', label: 'Lịch theo tuần' },
          { id: 'khach', label: 'Theo khách hàng', count: khach.length },
        ]}
      />
      <FilterBar
        page="giao-hang"
        filters={f}
        set={set}
        replace={replace}
        reset={reset}
        search={{ key: 'q', placeholder: 'Tìm số PO…' }}
        defs={[
          { key: 'node_id', label: 'Khách hàng', options: treeOptions(tree.data?.nodes || []) },
          { key: 'loai', label: 'Loại hình', options: LOAI_KHACH },
          {
            key: 'tinh',
            label: 'Tình trạng',
            options: [
              ['TRE', 'Trễ'],
              ['NGUY_CO', 'Nguy cơ'],
              ['DUNG', 'Đúng tiến độ'],
              ['XONG', 'Đã giao đủ'],
              ['CHUA', 'Chưa giao đủ'],
            ],
          },
          { key: 'tu', label: 'Hạn từ', type: 'date', phu: true },
          { key: 'den', label: 'đến', type: 'date', phu: true },
        ]}
      >
        {che === 'ds' && (
          <select aria-label="Gom nhóm" className={cn(inputCls, 'w-auto ml-auto')} value={nhom} onChange={(e) => setNhom(e.target.value as Nhom)}>
            <option value="">Không gom nhóm</option>
            <option value="tuan">Gom theo tuần</option>
            <option value="khach">Gom theo khách</option>
            <option value="nm">Gom theo nhà máy</option>
          </select>
        )}
      </FilterBar>

      {che === 'ds' && (
        <DataTable id="giao-hang" rows={rows} columns={columns} rowKey={(r) => r.id} loading={!all} groupBy={groupBy} initialSort={{ id: 'han' }} empty="Không có đợt giao phù hợp" actions={lapBb} />
      )}

      {che === 'lich' && (
        <Card>
          <div className="flex items-center gap-2 px-3 py-2 border-b border-slate-100">
            <button type="button" className={btnSecondary} onClick={() => setMoc(cong(moc, -7))} aria-label="Tuần trước">
              <ChevronLeft className="w-3.5 h-3.5" />
            </button>
            <button type="button" className={btnSecondary} onClick={() => setMoc(thuHai(td))}>
              Tuần này
            </button>
            <button type="button" className={btnSecondary} onClick={() => setMoc(cong(moc, 7))} aria-label="Tuần sau">
              <ChevronRight className="w-3.5 h-3.5" />
            </button>
            <b className="text-xs text-slate-800">{tuan(moc)}</b>
          </div>
          {!rows ? (
            <Skeleton />
          ) : (
            <div className="grid grid-cols-1 md:grid-cols-7 divide-y md:divide-y-0 md:divide-x divide-slate-100">
              {ngayTuan.map((d, i) => {
                const trong = rows.filter((r) => r.due === d);
                return (
                  <div key={d} className={cn('p-2 md:min-h-[220px] min-w-0', d === td && 'bg-blue-50')}>
                    <div className="text-[10px] font-bold uppercase text-slate-500 mb-1">
                      {['Thứ 2', 'Thứ 3', 'Thứ 4', 'Thứ 5', 'Thứ 6', 'Thứ 7', 'CN'][i]} · {fmtDate(d).slice(0, 5)}
                    </div>
                    {trong.length === 0 && <div className="text-[11px] text-slate-300">—</div>}
                    {trong.map((r) => (
                      <a key={r.id} href={`/po/${r.po_id}`} className={cn('block border rounded-md px-1.5 py-1 mb-1 text-[11px] leading-tight', MAU[tinhTrang(r)])}>
                        <b className="block truncate" title={r.po_no}>{r.po_no}</b>
                        <span className="block truncate" title={r.customer_name}>{r.customer_name}</span>
                        <span>
                          Đợt {r.no} · {fmtNum(r.delivered, 2)}/{fmtNum(r.qty, 2)}
                        </span>
                      </a>
                    ))}
                  </div>
                );
              })}
            </div>
          )}
        </Card>
      )}

      {che === 'khach' && (
        <Card className="overflow-x-auto">
          {!rows ? (
            <Skeleton />
          ) : khach.length === 0 ? (
            <EmptyState text="Không có đợt giao phù hợp" />
          ) : (
            <div className="min-w-[640px] p-3">
              <div className="flex text-[10px] text-slate-400 mb-1">
                <span className="w-44 shrink-0">Khách hàng</span>
                <span className="flex-1 flex justify-between">
                  <span>{fmtDate(tuNgay)}</span>
                  <span>{fmtDate(dues[dues.length - 1])}</span>
                </span>
              </div>
              {khach.map((k) => (
                <div key={k} className="flex items-center border-t border-slate-100">
                  <span className="w-44 shrink-0 pr-2 text-xs font-semibold text-slate-700 truncate" title={k}>
                    {k}
                  </span>
                  <div className="relative flex-1 h-11">
                    <span className="absolute top-0 bottom-0 w-px bg-blue-500" style={{ left: viTri(td) }} title="Hôm nay" />
                    {rows
                      .filter((r) => r.customer_name === k)
                      .map((r, i) => (
                        <a
                          key={r.id}
                          href={`/po/${r.po_id}`}
                          title={`${r.po_no} · đợt ${r.no} · hạn ${fmtDate(r.due)} · đã giao ${fmtNum(r.delivered, 2)}/${fmtNum(r.qty, 2)}`}
                          className={cn('absolute -translate-x-1/2 border rounded px-1 text-[9px] font-bold whitespace-nowrap', MAU[tinhTrang(r)], i % 2 ? 'top-6' : 'top-1')}
                          style={{ left: viTri(r.due) }}
                        >
                          {fmtDate(r.due).slice(0, 5)}
                        </a>
                      ))}
                  </div>
                </div>
              ))}
              <div className="text-[10px] text-slate-500 mt-2 flex flex-wrap gap-2">
                {[
                  ['XONG', 'Đã giao đủ'],
                  ['TRE', 'Trễ'],
                  ['NGUY_CO', 'Nguy cơ'],
                  ['DUNG', 'Đúng tiến độ'],
                  ['DUNG_TAY', 'Tạm dừng'],
                ].map(([m, l]) => (
                  <span key={m} className={cn('border rounded px-1.5', MAU[m])}>
                    {l}
                  </span>
                ))}
                <span>· vạch xanh: hôm nay</span>
              </div>
            </div>
          )}
        </Card>
      )}
    </div>
  );
}
