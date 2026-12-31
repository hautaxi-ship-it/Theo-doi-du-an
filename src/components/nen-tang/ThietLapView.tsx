'use client';

// Nền tảng › Thiết lập (chỉ quản trị viên): quản trị viên duyệt thay, dung lượng hồ sơ đính kèm.
import React from 'react';
import Link from 'next/link';
import { PageHeader, Skeleton } from '@/components/chung';
import { Card, ErrorBox, fmtNum, inputCls } from '@/components/common/ui';
import { useAction, useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';

const O_GOM: [string, string, string][] = [
  ['tuan_dong_bang', 'Số tuần vùng Đóng băng (tính cả tuần này)', 'tuần'],
  ['tuan_chac', 'Số tuần vùng Chắc chắn tiếp theo', 'tuần'],
  ['cua_so_ngay', 'Gom PO có hạn giao trong vòng … sau tuần sản xuất', 'ngày'],
  ['dong_kien_ngay', 'Cộng thêm thời gian đóng kiện', 'ngày'],
  ['nguong_pct', 'Cảnh báo khi PO tháng dưới … % dự báo', '%'],
  ['con_ngay', 'Bắt đầu cảnh báo khi tháng còn', 'ngày'],
];

/** Cài đặt LSX gom, dự báo và mốc khóa kế hoạch (0045) */
function CaiGom() {
  const cfg = useRpc<Record<string, number>>('gom_cfg');
  const act = useAction();
  if (!cfg.data) return null;
  return (
    <Card className="p-3 mb-3 text-xs">
      <div className="font-bold text-slate-800 mb-2">Dự báo, lệnh gom và mốc khóa kế hoạch</div>
      <ErrorBox message={act.error} onClose={() => act.setError(null)} />
      {O_GOM.map(([k, l, dv]) => (
        <label key={k} className="flex flex-wrap items-center gap-2 py-1">
          <span className="flex-1 min-w-[180px] text-slate-700">{l}</span>
          <input
            key={cfg.data![k]}
            type="number"
            min={0}
            className={cn(inputCls, 'w-20')}
            defaultValue={cfg.data![k]}
            disabled={act.busy}
            onBlur={(e) => {
              const v = Number(e.target.value);
              if (e.target.value !== '' && v !== cfg.data![k]) act.run(() => rpc('gom_cfg_put', { p: { [k]: v } })).then(() => cfg.reload());
            }}
          />
          <span className="w-10 text-slate-600">{dv}</span>
        </label>
      ))}
    </Card>
  );
}

export function ThietLapView() {
  const { data, error } = useRpc<{ used: number; quota: number; pct: number; warn_pct: number }>('dh_storage');
  const day = !!data && data.pct >= data.warn_pct;
  const qtv = useRpc<boolean>('qtv_duyet_get');
  const act = useAction();
  const form = useRpc<{ lech_ngay: number }>('lsx_cfg_get');
  const cho = useRpc<{ cho_nhan_ngay: number }>('sx_rules_get');
  return (
    <div className="max-w-3xl">
      <PageHeader title="Thiết lập" subtitle="Cấu hình chung của phần mềm." />
      <Card className="p-3 mb-3 text-xs">
        <Link href="/thiet-lap/lich-lam-viec" className="block font-bold text-blue-700 underline">Lịch làm việc</Link>
        <span className="block text-slate-600 mt-0.5">Ngày nghỉ lễ, Tết, ngày làm bù, lịch riêng theo nhà máy.</span>
      </Card>
      <ErrorBox message={error || qtv.error || act.error} />
      {qtv.data !== null && qtv.data !== undefined && (
        <Card className="p-3 mb-3">
          <label className="flex items-start gap-3">
            <input
              type="checkbox"
              role="switch"
              className="mt-0.5 w-4 h-4"
              checked={qtv.data}
              disabled={act.busy}
              onChange={(e) => {
                const on = e.target.checked;
                act.run(() => rpc('qtv_duyet_put', { p_on: on })).then(() => qtv.reload());
              }}
            />
            <span className="text-xs">
              <span className="block font-bold text-slate-800">Quản trị viên được duyệt thay</span>
              <span className="block text-slate-600 mt-0.5">
                Bật: quản trị viên duyệt được LSX, dừng / hủy / đổi hạn, cho phép sản xuất trước, BBGH, kể cả mục do mình lập; nhật ký ghi “Duyệt bởi Quản trị viên”. Tắt khi đã gán TP kế
                hoạch cho các nhà máy.
              </span>
            </span>
          </label>
        </Card>
      )}
      {form.data && (
        <Card className="p-3 mb-3 text-xs">
          <label className="flex flex-wrap items-center gap-2">
            <span className="font-bold text-slate-800">Cảnh báo khi hạn giao các hạng mục trong một LSX cách nhau quá</span>
            <input
              key={form.data.lech_ngay}
              type="number"
              min={1}
              max={365}
              className={cn(inputCls, 'w-20')}
              defaultValue={form.data.lech_ngay}
              disabled={act.busy}
              onBlur={(e) => {
                const v = Number(e.target.value);
                if (v !== form.data!.lech_ngay) act.run(() => rpc('lsx_cfg_put', { p_lech: v })).then(() => form.reload());
              }}
            />
            <span>ngày</span>
          </label>
          <div className="text-slate-600 mt-1">Chỉ cảnh báo ở form Tạo LSX, không chặn.</div>
        </Card>
      )}
      {cho.data && (
        <Card className="p-3 mb-3 text-xs">
          <label className="flex flex-wrap items-center gap-2">
            <span className="font-bold text-slate-800">Chi tiết chờ nhận quá</span>
            <input
              key={cho.data.cho_nhan_ngay}
              type="number"
              min={0}
              max={90}
              className={cn(inputCls, 'w-20')}
              defaultValue={cho.data.cho_nhan_ngay}
              disabled={act.busy}
              onBlur={(e) => {
                const v = Number(e.target.value);
                if (e.target.value !== '' && v !== cho.data!.cho_nhan_ngay) act.run(() => rpc('sx_rules_put', { p_cho_nhan: v })).then(() => cho.reload());
              }}
            />
            <span>ngày thì nêu ở “Chi tiết cản tiến độ”</span>
          </label>
        </Card>
      )}
      <CaiGom />
      {!data && !error && <Skeleton />}
      {data && (
        <Card className={cn('p-3', day && 'border-amber-200 bg-amber-50')}>
          <div className="flex flex-wrap justify-between gap-2 text-xs mb-1">
            <span className="font-semibold">
              Dung lượng file đã dùng: {(data.used / 1048576).toFixed(1)} MB / {fmtNum(data.quota / 1048576)} MB
            </span>
            <span className={day ? 'text-amber-700 font-bold' : 'text-slate-500'}>
              {data.pct}%{day && ' · Sắp đầy, hãy dọn hoặc nâng gói'}
            </span>
          </div>
          <div className="h-1.5 rounded-full bg-slate-100 overflow-hidden">
            <div className={cn('h-full', day ? 'bg-amber-500' : 'bg-blue-600')} style={{ width: `${Math.min(100, data.pct)}%` }} />
          </div>
          <div className="text-[11px] text-slate-500 mt-2">Giới hạn mỗi file và tổng dung lượng gói chỉnh ở Quản trị đơn hàng › Tổng quan đơn hàng › Thiết lập.</div>
        </Card>
      )}
    </div>
  );
}
