'use client';

// Kế hoạch tuần theo sản phẩm (0046): lưới Sản phẩm × Tuần, màu theo vùng khóa kế hoạch; bấm ô để lập / mở LSX tuần.
import React, { useState } from 'react';
import { useRouter } from 'next/navigation';
import Link from 'next/link';
import { Card, DetailDrawer, EmptyState, PageHeader, PlantBadge, ScopeSwitcher, Skeleton, usePhamVi } from '@/components/chung';
import { ErrorBox, btnPrimary, btnSecondary, fmtDate, fmtNum } from '@/components/common/ui';
import { useRpc } from '@/components/don-hang/common';
import { useAuth } from '@/context/AuthContext';
import { cn } from '@/lib/utils';
import { GomForm, GomSan, VUNG, Vung, VungChip, congNgay, tenTuan, thuHai } from './gom';

interface O {
  du_bao: number;
  po: number;
  lsx: number;
  ds: { code: string; qty: number; duyet: string; src: string }[];
}
interface Bang {
  tu: string;
  can_tao: boolean;
  tuan: { tuan: string; vung: Vung }[];
  rows: { customer_id: number; customer: string; plant: string; sp_code: string; sp_name: string; o: Record<string, O> }[];
}

export function KeHoachTuanView() {
  const pv = usePhamVi();
  const router = useRouter();
  const { can } = useAuth();
  const [tu, setTu] = useState(() => thuHai(new Date().toLocaleDateString('en-CA')));
  const { data, error, loading, setError, reload } = useRpc<Bang>('lsx_tuan_bang', { p: { tu, so_tuan: 8, nm: pv.nm } });
  const [o, setO] = useState<{ r: Bang['rows'][number]; t: Bang['tuan'][number] } | null>(null);
  const [tao, setTao] = useState<GomSan | null>(null);
  const oChon = o ? o.r.o[o.t.tuan] : null;
  return (
    <>
      <PageHeader
        title="Kế hoạch tuần theo sản phẩm"
        subtitle="Một ô = một sản phẩm × một tuần sản xuất. Chênh lệch = LSX đã lập − nhu cầu (số lớn hơn giữa dự báo tuần và PO)."
        actions={
          <>
            <button type="button" className={btnSecondary} onClick={() => setTu(congNgay(tu, -28))}>
              ← 4 tuần
            </button>
            <button type="button" className={btnSecondary} onClick={() => setTu(thuHai(new Date().toLocaleDateString('en-CA')))}>
              Tuần này
            </button>
            <button type="button" className={btnSecondary} onClick={() => setTu(congNgay(tu, 28))}>
              4 tuần →
            </button>
          </>
        }
      />
      <ScopeSwitcher />
      <ErrorBox message={error} onClose={() => setError(null)} />
      <div className="flex flex-wrap items-center gap-3 mb-2 text-[11px] text-slate-700">
        {(Object.keys(VUNG) as Vung[]).map((v) => (
          <span key={v} className="inline-flex items-center gap-1">
            <VungChip v={v} /> {VUNG[v].mo}
          </span>
        ))}
      </div>
      <Card>
        {!data ? (
          loading && <Skeleton rows={6} />
        ) : !data.rows.length ? (
          <EmptyState text="Chưa có dự báo, PO hay LSX gom nào trong 8 tuần này" hint="Khai sản phẩm trong Danh mục sản phẩm, gắn mã cho hạng mục PO hoặc lập dự báo." />
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full border-collapse text-xs">
              <thead>
                <tr className="border-b border-slate-300">
                  <th className="sticky left-0 z-[1] bg-white text-left px-3 py-2 min-w-[170px] max-w-[220px] border-r border-slate-200 text-[11px] font-bold text-slate-600">Sản phẩm</th>
                  {data.tuan.map((t) => (
                    <th key={t.tuan} className={cn('px-2 py-1.5 text-left min-w-[104px] border-r border-slate-200', VUNG[t.vung].nen)}>
                      <div className="font-bold text-slate-800 whitespace-nowrap">{tenTuan(t.tuan)}</div>
                      <div className="text-[10px] text-slate-600 whitespace-nowrap">{fmtDate(t.tuan)}</div>
                      <div className="text-[10px] font-semibold text-slate-700">{VUNG[t.vung].ten}</div>
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {data.rows.map((r) => (
                  <tr key={`${r.customer_id}|${r.plant}|${r.sp_code}`} className="border-b border-slate-200">
                    <th scope="row" className="sticky left-0 z-[1] bg-white text-left px-3 py-2 align-top border-r border-slate-200 max-w-[220px]">
                      <div className="font-bold text-slate-800 whitespace-nowrap">{r.sp_code}</div>
                      <div className="font-normal text-[11px] text-slate-600 truncate" title={`${r.sp_name} · ${r.customer}`}>
                        {r.customer}
                      </div>
                      <PlantBadge plant={r.plant} />
                    </th>
                    {data.tuan.map((t) => {
                      const c = r.o[t.tuan];
                      const can_ = c ? Math.max(c.du_bao, c.po) : 0;
                      const lech = c ? c.lsx - can_ : 0;
                      return (
                        <td key={t.tuan} className={cn('p-0 align-top border-r border-slate-200', VUNG[t.vung].nen)}>
                          <button
                            type="button"
                            className="block w-full h-full text-left px-2 py-1.5 hover:ring-2 hover:ring-inset hover:ring-blue-500 focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-blue-600"
                            aria-label={`${r.sp_code} ${tenTuan(t.tuan)}`}
                            onClick={() => (c?.ds.length === 1 ? router.push(`/ke-hoach/lsx/${c.ds[0].code}`) : setO({ r, t }))}
                          >
                            {!c ? (
                              <span className="text-slate-500">—</span>
                            ) : (
                              <span className="block whitespace-nowrap text-slate-700">
                                <span className="block">Dự báo {fmtNum(c.du_bao)}</span>
                                <span className="block">PO {fmtNum(c.po)}</span>
                                <span className="block font-bold text-slate-900">LSX {fmtNum(c.lsx)}</span>
                                <span className={cn('block font-bold', lech < 0 ? 'text-rose-700' : lech > 0 ? 'text-amber-800' : 'text-emerald-700')}>
                                  {lech < 0 ? `Thiếu ${fmtNum(-lech)}` : lech > 0 ? `Dư ${fmtNum(lech)}` : 'Đủ'}
                                </span>
                              </span>
                            )}
                          </button>
                        </td>
                      );
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Card>

      {o && (
        <DetailDrawer title={`${o.r.sp_code} · ${tenTuan(o.t.tuan)}`} subtitle={`${o.r.customer} · ${o.r.plant} · ${VUNG[o.t.vung].ten}`} onClose={() => setO(null)}>
          <div className="text-xs text-slate-700">
            Dự báo tuần <b>{fmtNum(oChon?.du_bao || 0)}</b> · PO <b>{fmtNum(oChon?.po || 0)}</b> · LSX đã lập <b>{fmtNum(oChon?.lsx || 0)}</b>
          </div>
          {oChon?.ds.map((z) => (
            <div key={z.code} className="text-xs border-b border-slate-100 py-1">
              <Link href={`/ke-hoach/lsx/${z.code}`} className="font-bold text-blue-700 hover:underline">
                {z.code}
              </Link>{' '}
              · {fmtNum(z.qty)} · {z.src === 'DU_BAO' ? 'theo dự báo' : 'gom PO'} · {z.duyet === 'PHAT_HANH' ? 'đã phát hành' : z.duyet === 'CHO_DUYET' ? 'chờ duyệt' : 'nháp'}
            </div>
          ))}
          {can('lsx.tao') && o.t.tuan >= thuHai(new Date().toLocaleDateString('en-CA')) && (
            <div className="flex flex-wrap gap-2">
              {(['PO', 'DU_BAO'] as const).map((n) => (
                <button
                  key={n}
                  type="button"
                  className={n === 'PO' ? btnPrimary : btnSecondary}
                  onClick={() => {
                    setTao({ nguon: n, plant: o.r.plant, customer_id: o.r.customer_id, sp_code: o.r.sp_code, tuan: o.t.tuan });
                    setO(null);
                  }}
                >
                  {n === 'PO' ? 'Lập lệnh gom PO' : 'Lập lệnh theo dự báo'}
                </button>
              ))}
            </div>
          )}
        </DetailDrawer>
      )}
      {tao && (
        <GomForm
          san={tao}
          onClose={() => setTao(null)}
          onDone={(r) => {
            setTao(null);
            reload();
            router.push(`/ke-hoach/lsx/${r.code}`);
          }}
        />
      )}
    </>
  );
}
