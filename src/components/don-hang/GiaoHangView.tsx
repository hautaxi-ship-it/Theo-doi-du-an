'use client';

import React, { useState } from 'react';
import { Card, Empty, ErrorBox, Loading, PageHeader, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import type { DeliveryRow } from '@/types';
import { DELAY, PLANTS, StatusBadge, td, th, useRpc } from './common';

export function GiaoHangView() {
  const { data, error, loading } = useRpc<DeliveryRow[]>('giao_hang_list');
  const [plant, setPlant] = useState('');
  const [loc, setLoc] = useState('mo');
  const all = (data || []).filter((r) => !plant || r.plant === plant);
  const done = all.filter((r) => r.done);
  const onTime = done.filter((r) => r.on_time).length;
  const rows = all.filter((r) => (loc === 'mo' ? !r.done : loc === 'tre' ? r.delay === 'TRE' : loc === 'xong' ? r.done : true));
  return (
    <div>
      <PageHeader
        title="Theo dõi giao hàng"
        subtitle={`Đúng hạn tính theo hạn từng đợt: ${done.length ? `${onTime}/${done.length} đợt đã giao đủ đúng hạn (${Math.round((100 * onTime) / done.length)}%)` : 'chưa có đợt giao đủ'}`}
      />
      <ErrorBox message={error} />
      <div className="flex flex-col sm:flex-row gap-2 mb-3">
        <select className={`${inputCls} sm:w-48`} value={loc} onChange={(e) => setLoc(e.target.value)}>
          <option value="mo">Đợt chưa giao đủ</option>
          <option value="tre">Đợt trễ hạn</option>
          <option value="xong">Đợt đã giao đủ</option>
          <option value="">Tất cả</option>
        </select>
        <select className={`${inputCls} sm:w-40`} value={plant} onChange={(e) => setPlant(e.target.value)}>
          <option value="">Mọi nhà máy</option>
          {PLANTS.map((p) => (
            <option key={p}>{p}</option>
          ))}
        </select>
      </div>
      <Card className="overflow-x-auto">
        {loading && !data && <Loading />}
        {data && rows.length === 0 && <Empty text="Không có đợt giao phù hợp" />}
        {rows.length > 0 && (
          <table className="w-full">
            <thead>
              <tr className="border-b border-slate-200">
                {['Hạn giao', 'PO · Khách', 'Đợt', 'Đầu mối', 'Hạng mục (đã giao / cần giao · sẵn sàng)', 'Đã giao', 'Tình trạng'].map((h) => (
                  <th key={h} className={th}>
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={r.id} className="border-b border-slate-100">
                  <td className={td}>{fmtDate(r.due)}</td>
                  <td className={td}>
                    <a className="text-blue-700 font-bold" href={`/po?id=${r.po_id}`}>
                      {r.po_no}
                    </a>
                    <div className="text-[11px] text-slate-400">{r.customer_name}</div>
                  </td>
                  <td className={td}>{r.no}</td>
                  <td className={td}>{r.plant}</td>
                  <td className={td}>
                    {r.lines.map((l) => (
                      <div key={l.line_id}>
                        {l.name}: {fmtNum(l.delivered, 2)} / {fmtNum(l.qty, 2)} {l.unit}
                        {!r.done && l.ready > 0 && <span className="text-emerald-600"> · sẵn sàng {fmtNum(l.ready, 2)}</span>}
                      </div>
                    ))}
                  </td>
                  <td className={td}>
                    {fmtNum(r.delivered, 2)} / {fmtNum(r.qty, 2)}
                  </td>
                  <td className={td}>
                    {r.status_manual ? <span className="text-amber-600">Tạm dừng</span> : <StatusBadge map={DELAY} value={r.delay} />}
                    {r.done && (
                      <div className="text-[11px] text-slate-500">
                        {fmtDate(r.done_date)} · {r.on_time ? 'đúng hạn' : 'trễ hạn'}
                      </div>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </Card>
    </div>
  );
}
