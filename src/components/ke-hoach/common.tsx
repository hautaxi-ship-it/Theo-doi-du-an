'use client';

// Kiểu dữ liệu và phần dùng chung của phân hệ Kế hoạch & LSX (hàm SQL 0039, 0041).
import React, { useEffect, useState } from 'react';
import { PlantBadge, ProgressBar, StatusChip, WarningChip, type Tone } from '@/components/chung';
import { ErrorBox, Field, Modal, btnDanger, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { useAction, useRpc } from '@/components/don-hang/common';
import { useAuth } from '@/context/AuthContext';
import { cn } from '@/lib/utils';

/** Bước lưu khi lập LSX (hàm lsx_lap, 0049) */
export type BuocLap = 'NHAP' | 'TRINH' | 'DUYET';
/** Nút lưu dùng chung của mọi form lập LSX; đề xuất BLĐ không có bản nháp */
export function NutLap({ disabled, onLap, deXuat }: { disabled: boolean; onLap: (b: BuocLap) => void; deXuat?: boolean }) {
  const { isAdmin } = useAuth();
  const qtv = useRpc<boolean>(isAdmin ? 'qtv_duyet_get' : null);
  return (
    <>
      {!deXuat && (
        <button type="button" className={btnSecondary} disabled={disabled} onClick={() => onLap('NHAP')}>
          Lưu nháp
        </button>
      )}
      {isAdmin && qtv.data && (
        <button type="button" className={btnSecondary} disabled={disabled} title="Quản trị viên duyệt thay TP kế hoạch" onClick={() => onLap('DUYET')}>
          Tạo và duyệt luôn
        </button>
      )}
      <button type="button" className={btnPrimary} disabled={disabled} onClick={() => onLap('TRINH')}>
        {deXuat ? 'Gửi đề xuất' : 'Tạo và trình duyệt'}
      </button>
    </>
  );
}

export type Tt = 'NHAP' | 'CHO_DUYET' | 'PHAT_HANH' | 'DANG_SX' | 'HOAN_THANH' | 'DUNG' | 'HUY';
/** Một hạng mục PO trong LSX: SL, hạn, tiến độ và cảnh báo riêng */
export interface HangMuc {
  line_id: number;
  po_id?: number;
  po_no?: string;
  name: string;
  code: string | null;
  unit: string;
  qty: number;
  due: string;
  po_due: string;
  po_qty: number;
  pct: number;
  co_bom: boolean;
  delay: string | null;
  /** phần lệnh này vượt SL đơn hàng, và tổng các lệnh L của hạng mục */
  vuot: number;
  tong_l: number | null;
}
/** SL đã lập của một hạng mục PO (không kể LSX đang sửa): chỉ lệnh L trừ vào đơn hàng */
export interface SlDong {
  da: number;
  mau: number;
  lai: number;
  ds: { code: string; kind: string; plant: string; status: string; duyet: string; qty: number }[];
}
export const LY_DO_VUOT: Record<string, string> = {
  HAO_HUT: 'Bù hao hụt / phế phẩm',
  DU_PHONG: 'Làm dư dự phòng',
  CHO_PO: 'Khách tăng SL, chờ PO bổ sung',
  KHAC: 'Khác',
};
export interface Lsx {
  vuot_ly_do: string | null;
  vuot_ghi_chu: string | null;
  /** đã phát hành, đang chờ duyệt lại vì tăng SL */
  duyet_lai: boolean;
  hm: HangMuc[];
  n_tre: number;
  code: string;
  plant: string;
  line: string;
  kind: 'L' | 'M' | 'F';
  src: 'PO' | 'PHIEU' | 'BLD' | 'DU_BAO';
  /** lệnh gom nhiều PO theo tuần: một SL chung, hm là phân bổ cho các dòng PO */
  gom: boolean;
  sp_code: string | null;
  tuan: string | null;
  vung: 'DONG_BANG' | 'CHAC_CHAN' | 'DU_KIEN' | null;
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
export type LoaiDn = 'DUNG' | 'TIEP_TUC' | 'HUY' | 'DOI_HAN' | 'DOI_KH';
export interface DeNghi {
  id: number;
  lsx_code: string;
  plant: string;
  order_name: string;
  lsx_status: string;
  kind: LoaiDn;
  reason: string;
  payload: { qty?: number; qty_cu?: number; target?: string; start?: string; end?: string; han_po?: string };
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

/** lsx_ds: một trang của danh sách LSX */
export interface LsxDs {
  today: string;
  allowed: string[];
  tong: number;
  co: number;
  lsx: Lsx[];
  dem: Record<string, { chay: number; cho: number; tre: number; dung: number }>;
  dong: string[];
}
/** lsx_tq: số đếm theo nhà máy cho Tổng quan kế hoạch */
export interface LsxTq {
  today: string;
  plants: Record<string, Record<'chay' | 'cho' | 'tre' | 'dung' | 'xong' | 'cho_toi' | 'de_nghi' | 'nhap' | 'khong_lich', number> & { thang: Record<string, number> }>;
}
/** Ô tìm kiếm: chờ ngừng gõ rồi mới gọi máy chủ */
export function useCham<T>(v: T, ms = 300) {
  const [r, setR] = useState(v);
  useEffect(() => {
    const h = setTimeout(() => setR(v), ms);
    return () => clearTimeout(h);
  }, [v, ms]);
  return r;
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
export const DN: Record<LoaiDn, string> = { DUNG: 'Dừng sản xuất', TIEP_TUC: 'Tiếp tục sản xuất', HUY: 'Hủy LSX', DOI_HAN: 'Đổi hạn', DOI_KH: 'Đổi kế hoạch' };
export const DN_TT: Record<string, [string, Tone]> = { CHO_DUYET: ['Chờ duyệt', 'cam'], DA_DUYET: ['Đã duyệt', 'xong'], TU_CHOI: ['Từ chối', 'do'] };
export const NGUON: Record<string, string> = { PO: 'PO khách hàng', PHIEU: 'Phiếu BLĐ duyệt', BLD: 'Chỉ đạo BLĐ', DU_BAO: 'Theo dự báo' };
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
export function OLsx({ x, f }: { x: Lsx; f?: { dang: number; tre: number } }) {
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
      {f && <StatusChip tone={f.tre ? 'do' : 'cam'}>{`${f.dang} lệnh F đang làm${f.tre ? ' · trễ' : ''}`}</StatusChip>}
    </div>
  );
}
/** SL hiển thị của LSX: nhiều hạng mục thì không cộng, chỉ đếm */
export const slLsx = (x: Lsx) => (!x.gom && x.hm.length > 1 ? `${x.hm.length} hạng mục` : fmtNum(x.qty, 2));

/** "Vượt SL ĐH +n"; nhiều hạng mục vượt thì chỉ đếm (không cộng SL khác hạng mục) */
export const chuVuot = (x: Lsx) => {
  const v = x.hm.filter((h) => h.vuot > 0);
  return !v.length ? null : v.length === 1 ? `Vượt SL ĐH +${fmtNum(v[0].vuot, 2)}` : `Vượt SL ĐH: ${v.length} hạng mục`;
};
export const lyDoVuot = (x: Lsx) => (x.vuot_ly_do ? `${LY_DO_VUOT[x.vuot_ly_do]}: ${x.vuot_ghi_chu || ''}` : 'Chưa ghi lý do');
export const NhanVuot = ({ x }: { x: Lsx }) => (chuVuot(x) ? <StatusChip tone="cam">{chuVuot(x)!}</StatusChip> : null);
export const NhanNm = ({ x }: { x: { plant: string } }) => <PlantBadge plant={x.plant} />;
export const CanhBao = ({ x }: { x: Lsx }) => {
  if (!canhBao(x)) return null;
  if (x.gom && x.n_tre > 0) return <StatusChip tone="do">{`Trễ ${new Set(x.hm.filter((h) => h.delay === 'TRE').map((h) => h.po_id)).size}/${new Set(x.hm.map((h) => h.po_id)).size} PO`}</StatusChip>;
  if (x.hm.length > 1 && x.n_tre > 0) return <StatusChip tone="do">{`Trễ ${x.n_tre}/${x.hm.length} hạng mục`}</StatusChip>;
  return <WarningChip level={x.delay} />;
};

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

/** Danh sách hạng mục của LSX (ngăn chi tiết nhanh) */
export function BangHm({ hm }: { hm: HangMuc[] }) {
  return (
    <ul className="border-t border-slate-200">
      {hm.map((h) => (
        <li key={h.line_id} className="py-1.5 border-b border-slate-100 text-xs">
          <div className="flex items-start justify-between gap-2">
            <b className="text-slate-800 break-words min-w-0">
              {h.po_no ? `${h.po_no} · ` : ''}
              {h.name}
            </b>
            {(h.delay === 'TRE' || h.delay === 'NGUY_CO') && <WarningChip level={h.delay} />}
          </div>
          <div className="text-[11px] text-slate-600">
            {fmtNum(h.qty, 2)} {h.unit} · hạn {fmtDate(h.due)} · {fmtNum(h.pct)}%
          </div>
          <ProgressBar value={h.pct} />
        </li>
      ))}
    </ul>
  );
}
