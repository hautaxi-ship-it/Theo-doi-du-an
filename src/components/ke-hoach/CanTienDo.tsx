'use client';

// "Chi tiết cản tiến độ" của một LSX (0057): chỉ nêu ngoại lệ, chi tiết chạy bình thường không liệt kê.
import React from 'react';
import Link from 'next/link';
import { Card, EmptyState, Skeleton, StatusChip } from '@/components/chung';
import type { Tone } from '@/components/chung';
import { ErrorBox, fmtDate, fmtNum } from '@/components/common/ui';
import { useRpc } from '@/components/don-hang/common';

interface Ct {
  item_no: string;
  part_code: string;
  part_name: string | null;
}
interface CanTd {
  ngay_cho_nhan: number;
  tre: (Ct & { stage: string; thieu: number; req: number; due: string; ngay_tre: number })[];
  chan: (Ct & { stage: string; thieu: (Ct & { stage: string; con: number })[] })[];
  cho_nhan: (Ct & { from: string; to: string; qty: number; ngay: number })[];
  f: (Ct & { code: string; qty: number; stage: string; cach: 'MOI' | 'SUA'; ngay_can: string | null })[];
}

const ma = (c: Ct) => (
  <span className="min-w-0">
    <span className="text-slate-500 whitespace-nowrap">{c.item_no}</span> <b className="whitespace-nowrap">{c.part_code}</b>
    {c.part_name ? <span className="text-slate-700"> · {c.part_name}</span> : null}
  </span>
);

function Muc({ ten, tone, so, ghiChu, children }: { ten: string; tone: Tone; so: number; ghiChu: string; children: React.ReactNode }) {
  if (!so) return null;
  return (
    <div className="border-t border-slate-100 pt-2 mt-2">
      <div className="flex flex-wrap items-center gap-2 mb-1" title={ghiChu}>
        <StatusChip tone={tone}>
          {ten} · {fmtNum(so)}
        </StatusChip>
        <span className="text-[11px] text-slate-600">{ghiChu}</span>
      </div>
      <ul className="divide-y divide-slate-100">{children}</ul>
    </div>
  );
}

export function CanTienDo({ code }: { code: string }) {
  const { data, error, loading, setError } = useRpc<CanTd>('sx_can_tien_do', { p_code: code });
  const tong = data ? data.tre.length + data.chan.length + data.cho_nhan.length + data.f.length : 0;
  return (
    <Card className="p-3 mb-3 text-xs">
      <div className="text-xs font-bold text-slate-800">Chi tiết cản tiến độ</div>
      <div className="text-[11px] text-slate-600">Chỉ nêu chi tiết có vấn đề; chi tiết đang chạy bình thường không liệt kê.</div>
      <ErrorBox message={error} onClose={() => setError(null)} />
      {loading && !data ? (
        <Skeleton rows={3} />
      ) : !data ? null : (
        <>
          {tong === 0 && <EmptyState text="Không có chi tiết nào cản tiến độ" hint="Không có chi tiết trễ hạn, cụm thiếu đồng bộ, hàng chờ nhận lâu hay lệnh F đang làm." />}
          <Muc ten="Trễ hạn" tone="do" so={data.tre.length} ghiChu="Công đoạn đầu tiên đã quá hạn mà chưa đủ số lượng.">
            {data.tre.map((r) => (
              <li key={`${r.item_no}|${r.part_code}`} className="flex flex-wrap justify-between gap-x-3 py-1">
                {ma(r)}
                <span className="text-right">
                  {r.stage}: thiếu <b>{fmtNum(r.thieu, 2)}</b>/{fmtNum(r.req, 2)} · hạn {fmtDate(r.due)} · <b className="text-rose-600 whitespace-nowrap">trễ {r.ngay_tre} ngày</b>
                </span>
              </li>
            ))}
          </Muc>
          <Muc ten="Thiếu đồng bộ" tone="do" so={data.chan.length} ghiChu="Cụm hàn / lắp ráp đang đứng vì còn chi tiết con chưa xong.">
            {data.chan.map((c) => (
              <li key={`${c.item_no}|${c.part_code}`} className="py-1">
                <div className="flex flex-wrap justify-between gap-x-3">
                  <span>Cụm bị chặn: {ma(c)}</span>
                  <span className="text-slate-700">{c.stage}</span>
                </div>
                <ul className="pl-4 mt-0.5 space-y-0.5">
                  {c.thieu.map((k) => (
                    <li key={`${k.item_no}|${k.part_code}`} className="flex flex-wrap justify-between gap-x-3">
                      {ma(k)}
                      <span className="text-slate-700">
                        chờ {k.stage}, còn <b>{fmtNum(k.con, 2)}</b>
                      </span>
                    </li>
                  ))}
                </ul>
              </li>
            ))}
          </Muc>
          <Muc ten={`Chờ nhận quá ${data.ngay_cho_nhan} ngày`} tone="cam" so={data.cho_nhan.length} ghiChu="Đã giao sang công đoạn sau nhưng chưa xác nhận (số ngày chỉnh ở Thiết lập).">
            {data.cho_nhan.map((h, i) => (
              <li key={i} className="flex flex-wrap justify-between gap-x-3 py-1">
                {ma(h)}
                <span className="text-right">
                  {h.from} → {h.to}: <b>{fmtNum(h.qty, 2)}</b> · <b className="text-amber-700 whitespace-nowrap">{h.ngay} ngày</b>
                </span>
              </li>
            ))}
          </Muc>
          <Muc ten="Đang làm lại (lệnh F)" tone="cam" so={data.f.length} ghiChu="Số lượng lỗi đã trừ khỏi LSX này, sẽ cộng lại khi lệnh F xong.">
            {data.f.map((f) => (
              <li key={f.code} className="flex flex-wrap justify-between gap-x-3 py-1">
                <span>
                  <Link href={`/ke-hoach/lsx/${encodeURIComponent(f.code)}`} className="font-bold text-blue-700 hover:underline whitespace-nowrap">
                    {f.code}
                  </Link>{' '}
                  {ma(f)}
                </span>
                <span className="text-right">
                  {f.cach === 'MOI' ? 'Làm mới' : 'Sửa'} <b>{fmtNum(f.qty, 2)}</b> · lỗi tại {f.stage}
                  {f.ngay_can ? ` · cần ${fmtDate(f.ngay_can)}` : ''}
                </span>
              </li>
            ))}
          </Muc>
          <div className="border-t border-slate-100 pt-2 mt-2 text-[11px] text-slate-500">“Chưa có phiếu giao việc”: chưa bật, chờ giai đoạn Giao việc máy.</div>
        </>
      )}
    </Card>
  );
}
