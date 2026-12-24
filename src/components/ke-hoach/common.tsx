'use client';

// Kiểu dữ liệu và phần dùng chung của phân hệ Kế hoạch & LSX (hàm SQL 0039).
import React, { useState } from 'react';
import { PlantBadge, StatusChip, WarningChip, type Tone } from '@/components/chung';
import { ErrorBox, Field, Modal, btnDanger, btnPrimary, btnSecondary, inputCls } from '@/components/common/ui';
import { useAction } from '@/components/don-hang/common';
import { cn } from '@/lib/utils';

export type Tt = 'NHAP' | 'CHO_DUYET' | 'PHAT_HANH' | 'DANG_SX' | 'HOAN_THANH' | 'DUNG' | 'HUY';
export interface Lsx {
  code: string;
  plant: string;
  line: string;
  kind: 'L' | 'M' | 'F';
  src: 'PO' | 'PHIEU' | 'BLD';
  po: string;
  po_id: number | null;
  customer: string | null;
  order_name: string;
  origin_code: string | null;
  note: string | null;
  status: string;
  duyet: string;
  tt: Tt;
  qty: number | null;
  start_date: string | null;
  due_date: string | null;
  han_po: string | null;
  pct: number;
  n_items: number;
  delay: string | null;
  cho_io: string | null;
  created_at: string;
  created_name: string | null;
  submitted_name: string | null;
  submitted_at: string | null;
  approved_name: string | null;
  sx_truoc: boolean;
  sx_truoc_name: string | null;
  sx_truoc_at: string | null;
  can_sx_truoc: boolean;
  approved_at: string | null;
  reject_reason: string | null;
  req_no: string | null;
  req_approver: string | null;
  req_date: string | null;
  req_file: string | null;
  purpose: string | null;
  mine: boolean;
  can_duyet: boolean;
  co_l: boolean;
}
export interface DeXuat {
  id: string;
  plant: string;
  line: string;
  kind: 'L' | 'M';
  order_name: string;
  purpose: string;
  status: 'CHO_DUYET' | 'DA_DUYET' | 'TU_CHOI';
  created_at: string;
  created_name: string;
  decided_name: string | null;
  decided_at: string | null;
  reject_reason: string | null;
  lsx_code: string | null;
  mine: boolean;
  can_duyet: boolean;
}
export type LoaiDn = 'DUNG' | 'TIEP_TUC' | 'HUY' | 'DOI_HAN';
export interface DeNghi {
  id: number;
  lsx_code: string;
  plant: string;
  order_name: string;
  lsx_status: string;
  kind: LoaiDn;
  reason: string;
  payload: { target?: string; start?: string; end?: string; han_po?: string };
  status: 'CHO_DUYET' | 'DA_DUYET' | 'TU_CHOI';
  requested_name: string;
  requested_at: string;
  decided_name: string | null;
  decided_at: string | null;
  decide_note: string | null;
  mine: boolean;
  can_duyet: boolean;
}
export interface LsxBang {
  today: string;
  allowed: string[];
  lsx: Lsx[];
  de_xuat: DeXuat[];
  de_nghi: DeNghi[];
}

export const TT: Record<Tt, [string, Tone]> = {
  NHAP: ['Nháp', 'xam'],
  CHO_DUYET: ['Chờ duyệt', 'cam'],
  PHAT_HANH: ['Đã phát hành', 'xanh'],
  DANG_SX: ['Đang sản xuất', 'xanh'],
  HOAN_THANH: ['Hoàn thành', 'xong'],
  DUNG: ['Đang dừng', 'do'],
  HUY: ['Đã hủy', 'mo'],
};
export const DN: Record<LoaiDn, string> = { DUNG: 'Dừng sản xuất', TIEP_TUC: 'Tiếp tục sản xuất', HUY: 'Hủy LSX', DOI_HAN: 'Đổi hạn' };
export const DN_TT: Record<string, [string, Tone]> = { CHO_DUYET: ['Chờ duyệt', 'cam'], DA_DUYET: ['Đã duyệt', 'xong'], TU_CHOI: ['Từ chối', 'do'] };
export const NGUON: Record<string, string> = { PO: 'PO khách hàng', PHIEU: 'Phiếu BLĐ duyệt', BLD: 'Chỉ đạo BLĐ' };
export const LOAI: Record<string, string> = { L: 'L · Hàng loạt', M: 'M · Mẫu', F: 'F · Lỗi' };
export const DONG_SP = ['THUG', 'CHAS', 'SMRM', 'DBUS', 'TBCN', 'TBNN', 'CKXD', 'LKPT', 'KDNG', 'TTRD', 'DHRO', 'MOLD'];
export const trangLsx = (code: string) => `/ke-hoach/lsx/${encodeURIComponent(code)}`;

/** Đang chạy: đã phát hành, chưa xong, không dừng / hủy */
export const dangChay = (x: Lsx) => x.tt === 'PHAT_HANH' || x.tt === 'DANG_SX';
export const canhBao = (x: Lsx) => (x.delay === 'TRE' || x.delay === 'NGUY_CO') && x.tt !== 'DUNG' && x.tt !== 'HOAN_THANH';

export function TtChip({ tt }: { tt: Tt }) {
  return <StatusChip tone={TT[tt][1]}>{TT[tt][0]}</StatusChip>;
}

/** Ô "LSX" chung cho các bảng: mã (không ngắt), tên đơn hàng, nhãn chờ IO */
export function OLsx({ x }: { x: Lsx }) {
  return (
    <div className="min-w-0">
      <a href={trangLsx(x.code)} onClick={(e) => e.stopPropagation()} className="font-bold text-blue-700 hover:underline whitespace-nowrap">
        {x.code}
      </a>
      {x.order_name && (
        <div className="text-[11px] text-slate-600 max-w-[260px] truncate" title={x.order_name}>
          {x.order_name}
        </div>
      )}
      {x.cho_io && <StatusChip tone="cam">Chờ IO từ {x.cho_io}</StatusChip>}
    </div>
  );
}
export const NhanNm = ({ x }: { x: { plant: string } }) => <PlantBadge plant={x.plant} />;
export const CanhBao = ({ x }: { x: Lsx }) => (canhBao(x) ? <WarningChip level={x.delay} /> : null);

/** Hộp nhập lý do (bắt buộc hoặc không) rồi chạy thao tác */
export function HopLyDo({
  title,
  nhan = 'Lý do',
  batBuoc = true,
  nguyHiem,
  nut = 'Xác nhận',
  moTa,
  onClose,
  onOk,
}: {
  title: string;
  nhan?: string;
  batBuoc?: boolean;
  nguyHiem?: boolean;
  nut?: string;
  moTa?: React.ReactNode;
  onClose: () => void;
  onOk: (lyDo: string) => Promise<unknown>;
}) {
  const [v, setV] = useState('');
  const { busy, error, setError, run } = useAction();
  return (
    <Modal
      open
      title={title}
      onClose={onClose}
      footer={
        <>
          <button type="button" className={btnSecondary} onClick={onClose}>
            Bỏ qua
          </button>
          <button
            type="button"
            className={cn(nguyHiem ? btnDanger : btnPrimary)}
            disabled={busy || (batBuoc && !v.trim())}
            onClick={() => run(() => onOk(v.trim())).then((ok) => ok && onClose())}
          >
            {nut}
          </button>
        </>
      }
    >
      <ErrorBox message={error} onClose={() => setError(null)} />
      {moTa && <div className="text-xs text-slate-600">{moTa}</div>}
      <Field label={nhan} required={batBuoc}>
        <textarea className={inputCls} rows={3} autoFocus value={v} onChange={(e) => setV(e.target.value)} />
      </Field>
    </Modal>
  );
}
