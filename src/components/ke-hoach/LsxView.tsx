'use client';

// Danh sách lệnh sản xuất: lọc (lưu được), bảng, ngăn chi tiết nhanh, tạo LSX.
import React, { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { Plus } from 'lucide-react';
import { Col, DataTable, DetailDrawer, FilterBar, KpiStrip, PageHeader, ProgressBar, ScopeSwitcher, tachNhaMay, useFilters, usePhamVi } from '@/components/chung';
import { ErrorBox, SuccessBox, btnPrimary, btnSecondary, fmtDate, fmtNum } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import { useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';
import { useAuth } from '@/context/AuthContext';
import { BangHm, CanhBao, LOAI, Lsx, LsxDs, NGUON, NhanNm, OLsx, TT, Tt, TtChip, NhanVuot, slLsx, trangLsx, useCham } from './common';
import { LsxForm } from './LsxForm';

const MAC_DINH = { q: '', tt: '', loai: '', nguon: '', dong: '', cb: '', tu: '', den: '' };

export function LsxView() {
  const { can } = useAuth();
  const router = useRouter();
  const pv = usePhamVi();
  const { filters: f, set, replace, reset } = useFilters('lsx', MAC_DINH);
  // lọc, sắp xếp, phân trang, đếm thẻ KPI đều ở máy chủ
  const [sort, setSort] = useState<{ id: string; desc?: boolean } | null>(null);
  const [trang, setTrang] = useState(0);
  const q = useCham(f.q.trim());
  const loc = { ...f, q, nm: pv.nm, sort: sort?.id || '', desc: !!sort?.desc };
  const khoa = JSON.stringify(loc);
  const [khoaCu, setKhoaCu] = useState(khoa);
  if (khoa !== khoaCu) {
    // đổi bộ lọc thì về trang 1 ngay trong lần vẽ này, không gọi thừa trang cũ
    setKhoaCu(khoa);
    setTrang(0);
  }
  const { data, error, loading, reload, setError } = useRpc<LsxDs>('lsx_ds', { p: { ...loc, trang: khoa !== khoaCu ? 0 : trang } });
  const [chon, setChon] = useState<Lsx | null>(null);
  const [tao, setTao] = useState<{ po?: number } | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  // lệnh F: nhãn ở LSX gốc, và báo cho TP kế hoạch các lệnh mới phát hành
  const nhanF = useRpc<{ goc: Record<string, { dang: number; tre: number }>; moi: string[] }>('lsx_f_nhan');

  // vào từ trang PO hoặc Tổng quan: ?tao=1&po=<id>, ?tt=…, ?cb=1
  useEffect(() => {
    const q = new URLSearchParams(window.location.search);
    if (q.get('tao')) setTao({ po: Number(q.get('po')) || undefined });
    if (q.get('tt')) replace({ tt: q.get('tt')! });
    if (q.get('tao') || q.get('tt')) window.history.replaceState(null, '', window.location.pathname);
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const dem = (p: string, k: 'chay' | 'cho' | 'tre' | 'dung') => data?.dem[p]?.[k] || 0;

  const the = (id: 'chay' | 'cho' | 'tre' | 'dung', label: string, ap: Partial<typeof MAC_DINH>, tone?: 'do' | 'cam') => {
    const active = Object.entries(ap).every(([k, v]) => f[k as keyof typeof f] === v);
    return {
      id,
      label,
      tone,
      value: pv.duoc.filter((p) => pv.trongPv(p)).reduce((s, p) => s + dem(p, id), 0),
      active,
      onClick: () => (active ? reset() : replace(ap)),
      tach: tachNhaMay(pv, (p) => dem(p, id)),
    };
  };

  const cols: Col<Lsx>[] = [
    { id: 'code', label: 'LSX', value: (x) => x.code, cell: (x) => <OLsx x={x} f={nhanF.data?.goc[x.code]} /> },
    { id: 'nm', label: 'Nhà máy', value: (x) => x.plant, cell: (x) => <NhanNm x={x} /> },
    {
      id: 'po',
      label: 'PO / nguồn',
      value: (x) => (x.gom ? 'Gom PO' : x.po || x.req_no || NGUON[x.src]),
      cell: (x) => (
        <div className="max-w-[190px]">
          <div className="font-semibold truncate" title={x.gom ? x.hm.map((h) => h.po_no).join(', ') : x.po || x.req_no || ''}>
            {x.gom ? (x.hm.length ? `Gom ${new Set(x.hm.map((h) => h.po_id)).size} PO` : NGUON[x.src]) : x.po || x.req_no || NGUON[x.src]}
          </div>
          <div className="text-[11px] text-slate-500 truncate" title={x.customer || ''}>
            {x.customer || NGUON[x.src]}
          </div>
        </div>
      ),
    },
    {
      id: 'qty',
      label: 'SL',
      align: 'right',
      value: (x) => (x.hm.length > 1 ? slLsx(x) : x.qty),
      cell: (x) =>
        x.hm.length > 1 ? (
          <button
            type="button"
            className="font-semibold text-blue-700 hover:underline whitespace-nowrap"
            onClick={(e) => {
              e.stopPropagation();
              setChon(x);
            }}
          >
            {slLsx(x)}
          </button>
        ) : (
          slLsx(x)
        ),
    },
    { id: 'han', label: 'Hạn', value: (x) => x.due_date, export: (x) => (x.due_date ? fmtDate(x.due_date) : ''), cell: (x) => <span className="whitespace-nowrap">{fmtDate(x.due_date)}</span> },
    {
      id: 'pct',
      label: 'Tiến độ',
      value: (x) => x.pct,
      cell: (x) => (
        <div className="w-24">
          <ProgressBar value={x.pct} />
          <div className="text-[11px] text-slate-600 mt-0.5">{fmtNum(x.pct)}%</div>
        </div>
      ),
    },
    {
      id: 'tt',
      label: 'Trạng thái',
      value: (x) => TT[x.tt][0],
      cell: (x) => (
        <div className="flex flex-col items-start gap-1">
          <TtChip tt={x.tt} />
          <CanhBao x={x} />
          <NhanVuot x={x} />
        </div>
      ),
    },
    { id: 'loai', label: 'Loại', value: (x) => LOAI[x.kind], hidden: true },
    { id: 'dong', label: 'Dòng SP', value: (x) => x.line, hidden: true },
    { id: 'bd', label: 'Bắt đầu', value: (x) => x.start_date, export: (x) => (x.start_date ? fmtDate(x.start_date) : ''), cell: (x) => fmtDate(x.start_date), hidden: true },
    { id: 'lap', label: 'Người lập', value: (x) => x.created_name, hidden: true },
  ];

  return (
    <>
      <ScopeSwitcher />
      <PageHeader
        title="Lệnh sản xuất"
        subtitle="Một LSX chạy xuyên các nhà máy; nhà máy trong mã là nhà máy đầu mối."
        actions={
          can('lsx.tao') && (
            <button type="button" className={btnPrimary} onClick={() => setTao({})}>
              <Plus className="w-3.5 h-3.5" /> Tạo LSX
            </button>
          )
        }
      />
      <ErrorBox message={error} onClose={() => setError(null)} />
      <SuccessBox message={ok} onClose={() => setOk(null)} />
      {!!nhanF.data?.moi.length && (
        <div role="status" className="mb-3 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-slate-800 bg-amber-50 border border-amber-300 rounded-lg px-3 py-2">
          <b>{nhanF.data.moi.length} lệnh F mới đã phát hành:</b>
          {nhanF.data.moi.map((c) => (
            <a key={c} href={trangLsx(c)} className="font-bold text-blue-700 hover:underline whitespace-nowrap">
              {c}
            </a>
          ))}
          <button type="button" className={cn(btnSecondary, 'ml-auto')} onClick={() => rpc('lsx_f_da_xem').then(nhanF.reload)}>
            Đã xem
          </button>
        </div>
      )}
      <KpiStrip
        loading={!data && loading}
        items={[
          the('chay', 'Đang chạy', { tt: 'CHAY' }),
          the('cho', 'Chờ duyệt', { tt: 'CHO_DUYET' }, 'cam'),
          the('tre', 'Trễ / nguy cơ', { cb: '1' }, 'do'),
          the('dung', 'Đang dừng', { tt: 'DUNG' }, 'do'),
        ]}
      />
      <FilterBar
        page="lsx"
        filters={f}
        set={set}
        replace={replace}
        reset={reset}
        search={{ key: 'q', placeholder: 'Mã LSX, đơn hàng, PO, khách…' }}
        defs={[
          { key: 'tt', label: 'Trạng thái', options: [['CHAY', 'Đang chạy'], ...(Object.keys(TT) as Tt[]).map((k) => [k, TT[k][0]] as [string, string])] },
          { key: 'loai', label: 'Loại', options: Object.entries(LOAI) },
          { key: 'nguon', label: 'Nguồn', options: Object.entries(NGUON) },
          { key: 'cb', label: 'Cảnh báo', options: [['1', 'Trễ / nguy cơ']] },
          { key: 'dong', label: 'Dòng SP', options: (data?.dong || []).map((v) => [v, v]), phu: true },
          { key: 'tu', label: 'Hạn từ', type: 'date', phu: true },
          { key: 'den', label: 'Hạn đến', type: 'date', phu: true },
        ]}
      />
      <DataTable
        id="lsx"
        rows={data ? data.lsx : null}
        may={{
          tong: data?.tong || 0,
          trang,
          setTrang,
          sort,
          setSort,
          tatCa: async () => (await rpc<LsxDs>('lsx_ds', { p: { ...loc, tat_ca: true } })).lsx,
        }}
        loading={loading}
        columns={cols}
        rowKey={(x) => x.code}
        onRowClick={setChon}
        exportName="LSX"
        plantOf={(x) => x.plant}
        empty="Chưa có LSX phù hợp"
      />

      {chon && (
        <DetailDrawer
          title={chon.code}
          subtitle={chon.order_name}
          onClose={() => setChon(null)}
          width="sm:max-w-md"
          footer={
            <button type="button" className={btnPrimary} onClick={() => router.push(trangLsx(chon.code))}>
              Mở trang chi tiết
            </button>
          }
        >
          <div className="flex flex-wrap gap-2">
            <NhanNm x={chon} />
            <TtChip tt={chon.tt} />
            <CanhBao x={chon} />
            <NhanVuot x={chon} />
          </div>
          <ProgressBar value={chon.pct} />
          <dl className="grid grid-cols-[120px_1fr] gap-y-1.5 text-xs">
            {[
              ['Tiến độ', `${fmtNum(chon.pct)}% · ${chon.n_items} chi tiết`],
              ['Loại / dòng', `${LOAI[chon.kind]} · ${chon.line}`],
              ['Nguồn', NGUON[chon.src]],
              ['PO', chon.gom ? chon.hm.map((h) => h.po_no).join(', ') || 'Chưa phân bổ' : chon.po || '—'],
              ['Khách hàng', chon.customer || '—'],
              ['Số lượng', slLsx(chon)],
              ['Thời gian', `${fmtDate(chon.start_date)} – ${fmtDate(chon.due_date)}`],
              ['Hạn giao PO', fmtDate(chon.han_po)],
              ['Người lập', chon.created_name || '—'],
              ['Người duyệt', chon.approved_name || '—'],
            ].map(([k, v]) => (
              <React.Fragment key={k}>
                <dt className="text-slate-500">{k}</dt>
                <dd className="text-slate-800 font-medium break-words">{v}</dd>
              </React.Fragment>
            ))}
          </dl>
          {chon.hm.length > 0 && <BangHm hm={chon.hm} />}
        </DetailDrawer>
      )}
      {tao && (
        <LsxForm
          poId={tao.po}
          onClose={() => setTao(null)}
          onDone={(r) => {
            setTao(null);
            if (r.de_xuat) setOk('Đã gửi đề xuất LSX. TP kế hoạch duyệt thì mới cấp số.');
            else if (r.code) router.push(trangLsx(r.code));
            reload();
          }}
        />
      )}
    </>
  );
}
