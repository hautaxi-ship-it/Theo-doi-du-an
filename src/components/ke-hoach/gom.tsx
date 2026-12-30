'use client';

// LSX gom nhiều PO theo tuần (0046, quy tắc mục 13): form lập lệnh, tab "PO trong lệnh", dải khóa kế hoạch, sửa kế hoạch.
import React, { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { Card, DetailDrawer, EmptyState, Skeleton, StatusChip, usePhamVi, type Tone } from '@/components/chung';
import { ErrorBox, Field, Modal, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { td, th, useAction, useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import { BuocLap, DONG_SP, LY_DO_VUOT, Lsx, NutLap, SlDong } from './common';
import { BangPhanBo, ChonPb, DongPb } from './PhanBo';
import { hangCd, soHopLe } from './DotSua';

export type Vung = 'DONG_BANG' | 'CHAC_CHAN' | 'DU_KIEN';
export const VUNG: Record<Vung, { ten: string; tone: Tone; nen: string; mo: string }> = {
  DONG_BANG: { ten: 'Đóng băng', tone: 'do', nen: 'bg-rose-50', mo: 'đổi SL / ngày phải đề nghị, TP kế hoạch duyệt' },
  CHAC_CHAN: { ten: 'Chắc chắn', tone: 'xanh', nen: 'bg-blue-50', mo: 'theo PO đã nhận, CV kế hoạch sửa được, có nhật ký' },
  DU_KIEN: { ten: 'Dự kiến', tone: 'xam', nen: 'bg-slate-50', mo: 'theo dự báo, tự cập nhật lệnh nháp khi dự báo đổi' },
};
export const VungChip = ({ v }: { v: Vung }) => <StatusChip tone={VUNG[v].tone}>{VUNG[v].ten}</StatusChip>;

const ngay = (s: string) => new Date(s + 'T00:00:00');
const iso = (d: Date) => d.toLocaleDateString('en-CA');
export const congNgay = (s: string, n: number) => {
  const d = ngay(s);
  d.setDate(d.getDate() + n);
  return iso(d);
};
export const thuHai = (s: string) => congNgay(s, -((ngay(s).getDay() + 6) % 7));
/** "Tuần 05/2027" theo chuẩn ISO (tuần thuộc năm của ngày Thứ Năm) */
export const tenTuan = (s: string) => {
  const nam = ngay(congNgay(thuHai(s), 3)).getFullYear();
  const t1 = thuHai(`${nam}-01-04`);
  const n = Math.round((ngay(thuHai(s)).getTime() - ngay(t1).getTime()) / 604800000) + 1;
  return `Tuần ${String(n).padStart(2, '0')}/${nam}`;
};

interface Chon {
  customer_id: number;
  customer: string;
  sp_code: string;
  sp_name: string;
  line: string | null;
  unit: string;
  con_po: number;
  co_du_bao: boolean;
}
interface DongUng {
  line_id: number;
  po_id: number;
  po_no: string;
  due: string;
  qty: number;
  con: number;
  unit: string;
  sl: SlDong;
  name: string | null;
}
interface Ung {
  tuan: string;
  cua_so_den: string;
  vung: Vung;
  thang: string;
  du_bao_thang: number;
  so_tuan: number;
  du_bao_tuan: number;
  da_lap_tuan: number;
  lsx_tuan: { code: string; qty: number; con: number; tuan: string }[];
  lines: DongUng[];
}
export interface GomSan {
  nguon?: 'PO' | 'DU_BAO';
  plant?: string;
  customer_id?: number;
  sp_code?: string;
  tuan?: string;
}

const dongPbGom = (lines: DongUng[], ten: string): DongPb[] =>
  lines.map((l) => ({ line_id: l.line_id, name: l.name || ten, unit: l.unit, po_no: l.po_no, po_qty: l.qty, po_due: l.due, sl: l.sl }));

export function GomForm({ san, onClose, onDone }: { san?: GomSan; onClose: () => void; onDone: (r: { code: string }) => void }) {
  const pv = usePhamVi();
  const nguon = san?.nguon || 'PO';
  const [plant, setPlant] = useState(san?.plant || pv.nm || pv.duoc[0] || '');
  const [khoa, setKhoa] = useState(san?.customer_id ? `${san.customer_id}|${san.sp_code}` : '');
  const [tuan, setTuan] = useState(san?.tuan || congNgay(thuHai(iso(new Date())), 7));
  const [cus, sp] = khoa.split('|');
  const chon = useRpc<Chon[]>(plant ? 'lsx_gom_chon' : null, { p_plant: plant });
  const ung = useRpc<Ung>(khoa ? 'lsx_gom_ung' : null, { p: { plant, customer_id: Number(cus), sp_code: sp, tuan } });
  // chỉ dùng dữ liệu đúng với lựa chọn hiện tại, không giữ của lần chọn trước
  const dsChon = chon.moi ? chon.data : null;
  const c = dsChon?.find((x) => `${x.customer_id}|${x.sp_code}` === khoa);
  const u = khoa && ung.moi ? ung.data : null;
  const [pb, setPb] = useState<ChonPb>({});
  const [qty, setQty] = useState('');
  const [qtyTay, setQtyTay] = useState(false);
  const [dong, setDong] = useState('');
  const [ten, setTen] = useState('');
  const [note, setNote] = useState('');
  const [lyDo, setLyDo] = useState({ vuot_ly_do: '', vuot_ghi_chu: '' });
  const [cd, setCd] = useState<string[]>([]);
  const std = useRpc<{ stages: { stage: string; plant: string | null }[]; std: { stage: string; line: string; hours_unit: number }[] }>('std_list');
  const act = useAction();
  const dongSp = dong || c?.line || '';
  const chonDs = dsChon?.filter((x) => !dongSp || x.line === dongSp);
  const dongCo = DONG_SP.map((d) => ({ d, n: new Set(dsChon?.filter((x) => x.line === d).map((x) => x.sp_code)).size })).filter((x) => x.n > 0);
  // đổi nhà máy / dòng / sản phẩm: xóa hết phần đã chọn và đã nhập của lựa chọn cũ
  const datLai = () => {
    setPb({});
    setQty('');
    setQtyTay(false);
    setTen('');
    setNote('');
    setLyDo({ vuot_ly_do: '', vuot_ghi_chu: '' });
    setCd(cdGoiY);
    act.setError(null);
    ung.setError(null);
  };

  // gợi ý: PO có hạn giao trong cửa sổ (kể cả đã quá hạn); theo dự báo thì lấy SL dự báo tuần trừ phần đã lập
  useEffect(() => {
    if (!u) return;
    setPb(Object.fromEntries(nguon === 'PO' ? u.lines.filter((l) => l.due <= u.cua_so_den).map((l) => [l.line_id, { qty: String(l.con), due: l.due }]) : []));
    setQtyTay(false);
  }, [u, nguon]);
  // nhập quá số còn lại của một dòng PO: phân bổ tối đa bằng số còn lại, phần vượt là làm dư
  const chonDong = (u?.lines || []).filter((l) => pb[l.line_id] !== undefined);
  const nhap = (l: DongUng) => Math.max(0, soHopLe(pb[l.line_id]?.qty || '') || 0);
  const tongNhap = chonDong.reduce((s, l) => s + nhap(l), 0);
  const tongPb = chonDong.reduce((s, l) => s + Math.min(nhap(l), l.con), 0);
  const vuotDong = tongNhap - tongPb;
  const goiY = nguon === 'PO' ? tongNhap : Math.max(0, (u?.du_bao_tuan || 0) - (u?.da_lap_tuan || 0));
  const q = qtyTay ? soHopLe(qty) || 0 : goiY;
  const du = q - tongPb;
  const han = chonDong.map((l) => l.due).sort();
  const sauHan = !!u && !!han[0] && u.tuan > han[0];
  const cach = han.length > 1 ? Math.round((Date.parse(han[han.length - 1]) - Date.parse(han[0])) / 86400000) : 0;
  const haiTuan = u && u.du_bao_thang > 0 ? (u.du_bao_thang / u.so_tuan) * 2 : 0;
  const canLyDo = nguon === 'PO' && du > 0;
  const cdGoiY = useMemo(
    () =>
      std.data?.std
        .filter((s) => s.line === dongSp && s.hours_unit > 0 && std.data!.stages.some((x) => x.stage === s.stage && x.plant === plant))
        .map((s) => s.stage)
        .sort((a, b) => hangCd(a) - hangCd(b) || a.localeCompare(b, 'vi')) || [],
    [std.data, dongSp, plant]
  );
  useEffect(() => setCd(cdGoiY), [cdGoiY]);
  const loi = !khoa
    ? 'Chọn khách hàng và sản phẩm'
    : !u
      ? 'Đang tải'
      : !c?.line
        ? 'Sản phẩm chưa khai dòng sản phẩm (Đơn hàng › Danh mục sản phẩm)'
        : nguon === 'PO' && !(tongPb > 0)
          ? 'Chọn ít nhất một dòng PO'
          : !(q > 0)
            ? 'Số lượng LSX phải lớn hơn 0'
            : du < 0 || (nguon === 'PO' && q < tongNhap)
              ? 'Số lượng LSX nhỏ hơn tổng “Lập LSX này”'
              : canLyDo && (!lyDo.vuot_ly_do || !lyDo.vuot_ghi_chu.trim())
                  ? 'Chọn lý do làm dư và ghi chú'
                  : null;

  const tao = (buocLuu: BuocLap) =>
    act.run(async () => {
      const r = await rpc<{ code: string }>('lsx_lap', {
        p_loai: 'GOM',
        p_buoc: buocLuu,
        p: {
          nguon,
          plant,
          customer_id: Number(cus),
          sp_code: sp,
          tuan,
          line: dongSp,
          qty: q,
          order_name: ten,
          note,
          stages: cd,
          ...(canLyDo ? lyDo : {}),
          lines: chonDong.map((l) => ({ line_id: l.line_id, qty: Math.min(nhap(l), l.con) })).filter((l) => l.qty > 0),
        },
      });
      onDone(r);
    });

  return (
    <DetailDrawer
      title={nguon === 'PO' ? 'Lập LSX gom PO theo kỳ' : 'Lập LSX theo dự báo'}
      subtitle="Một lệnh = một sản phẩm × một tuần sản xuất. Lệnh phải trình TP kế hoạch duyệt."
      onClose={onClose}
      footer={
        <>
          {loi && <span className="mr-auto self-center text-[11px] text-slate-600">Còn thiếu: {loi}</span>}
          <button type="button" className={btnSecondary} onClick={onClose}>
            Bỏ qua
          </button>
          <NutLap disabled={act.busy || !!loi} onLap={tao} />
        </>
      }
    >
      <ErrorBox message={act.error || chon.error || ung.error} onClose={() => (act.setError(null), chon.setError(null), ung.setError(null))} />
      <div className="grid sm:grid-cols-2 gap-2">
        <Field label="Nhà máy đầu mối" required>
          <select
            className={inputCls}
            value={plant}
            onChange={(e) => {
              datLai();
              setPlant(e.target.value);
              setKhoa('');
              setDong('');
            }}
          >
            {pv.duoc.map((p) => (
              <option key={p}>{p}</option>
            ))}
          </select>
        </Field>
        <Field label="Dòng sản phẩm" required>
          <select
            className={inputCls}
            value={dongSp}
            onChange={(e) => {
              datLai();
              setDong(e.target.value);
              if (c?.line !== e.target.value) setKhoa('');
            }}
          >
            <option value="">Chọn…</option>
            {DONG_SP.map((p) => (
              <option key={p}>{p}</option>
            ))}
          </select>
        </Field>
        <Field label="Khách hàng · Sản phẩm" required hint="Chọn trước thì tự điền dòng">
          <select
            className={inputCls}
            value={khoa}
            onChange={(e) => {
              datLai();
              setKhoa(e.target.value);
              const x = dsChon?.find((z) => `${z.customer_id}|${z.sp_code}` === e.target.value);
              if (x?.line) setDong(x.line);
            }}
          >
            <option value="">Chọn…</option>
            {chonDs?.map((x) => (
              <option key={`${x.customer_id}|${x.sp_code}`} value={`${x.customer_id}|${x.sp_code}`}>
                {x.customer} · {x.sp_code} · {x.sp_name}
              </option>
            ))}
          </select>
        </Field>
        <Field label="Tuần sản xuất" required hint={u ? `${tenTuan(u.tuan)}: ${fmtDate(u.tuan)} – ${fmtDate(congNgay(u.tuan, 6))}` : undefined}>
          <input type="date" className={inputCls} value={tuan} onChange={(e) => e.target.value && setTuan(thuHai(e.target.value))} />
        </Field>
      </div>

      {chonDs && !chonDs.length && (
        <div role="status" className="text-xs text-slate-800 bg-amber-50 border border-amber-200 rounded-lg px-3 py-2">
          <div className="font-semibold">{dongSp ? `Dòng ${dongSp}` : `Nhà máy ${plant}`} chưa có sản phẩm nào có PO hay dự báo</div>
          {dongCo.length > 0 && (
            <div className="mt-1 flex flex-wrap items-center gap-1.5">
              Dòng đang có:
              {dongCo.map((x) => (
                <button
                  key={x.d}
                  type="button"
                  className={cn(btnSecondary, 'whitespace-nowrap')}
                  onClick={() => {
                    datLai();
                    setKhoa('');
                    setDong(x.d);
                  }}
                >
                  {x.d}: {x.n} sản phẩm
                </button>
              ))}
            </div>
          )}
        </div>
      )}
      {khoa && !u && !ung.error && <Skeleton />}
      {u && (
        <>
          <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-slate-700 border border-slate-200 rounded-lg px-3 py-2">
            <VungChip v={u.vung} />
            <span>
              Dự báo tuần: <b>{fmtNum(u.du_bao_tuan)}</b> (tháng {fmtNum(u.du_bao_thang)} ÷ {u.so_tuan} tuần)
            </span>
            <span>
              Đã lập cho tuần này: <b>{fmtNum(u.da_lap_tuan)}</b>
            </span>
          </div>
          {u.lsx_tuan.some((z) => z.con > 0) && (
            <div className="text-xs bg-blue-50 border border-blue-200 rounded-lg px-3 py-2">
              Còn lệnh chưa phân bổ hết, có thể gắn PO vào đó thay vì lập lệnh mới:{' '}
              {u.lsx_tuan
                .filter((z) => z.con > 0)
                .map((z) => (
                  <Link key={z.code} href={`/ke-hoach/lsx/${z.code}`} className="mr-3 font-bold text-blue-700 hover:underline whitespace-nowrap">
                    {z.code} (còn {fmtNum(z.con)})
                  </Link>
                ))}
            </div>
          )}
          {!u.lines.length ? (
            <Card>
              <EmptyState text="Không còn dòng PO nào chưa lập LSX" hint={nguon === 'DU_BAO' ? 'Lệnh theo dự báo: phần này hiện là “Chưa phân bổ”.' : undefined} />
            </Card>
          ) : (
            <BangPhanBo
              ds={dongPbGom(u.lines, c?.sp_name || sp)}
              chon={pb}
              set={setPb}
              kind="L"
              noiBat={(id) => u.lines.some((l) => l.line_id === id && l.due <= u.cua_so_den)}
              duoi={
                nguon === 'DU_BAO' && (
                  <>
                    Phân bổ cho PO <b>{fmtNum(tongPb)}</b> · Chưa phân bổ <b>{fmtNum(Math.max(0, q - tongPb))}</b>
                  </>
                )
              }
            />
          )}
          {vuotDong > 0 && (
            <div className="text-[11px] font-semibold text-rose-700">
              Vượt số còn lại của PO {fmtNum(vuotDong)}: phần vượt không phân bổ cho PO {nguon === 'PO' ? '(tồn thành phẩm chờ PO, ghi lý do ở dưới).' : '(tính vào “Chưa phân bổ”).'}
            </div>
          )}
          <div className="text-[11px] text-slate-600">Gợi ý chọn các PO có hạn giao đến {fmtDate(u.cua_so_den)} (dòng tô nền).</div>
          <div className="grid sm:grid-cols-2 gap-2">
            <Field label="Số lượng LSX" required hint={`Phân bổ ${fmtNum(tongPb)} · ${du > 0 ? (nguon === 'PO' ? `dư ${fmtNum(du)}` : `chưa phân bổ ${fmtNum(du)}`) : 'không dư'}`}>
              <input
                className={inputCls}
                inputMode="decimal"
                value={qtyTay ? qty : goiY ? String(goiY) : ''}
                onChange={(e) => (setQty(e.target.value), setQtyTay(true))}
              />
            </Field>
            <Field label="Tên LSX">
              <input className={inputCls} value={ten} placeholder={`${c?.sp_name || ''} · ${tenTuan(u.tuan)}`} onChange={(e) => setTen(e.target.value)} />
            </Field>
          </div>
          {canLyDo && (
            <div className="grid sm:grid-cols-2 gap-2 bg-amber-50 border border-amber-300 rounded-lg p-2">
              <div className="sm:col-span-2 text-xs font-bold text-slate-800">Làm dư {fmtNum(du)} so với PO đã chọn: phần dư là “Tồn thành phẩm chờ PO”.</div>
              <Field label="Lý do" required>
                <select className={inputCls} value={lyDo.vuot_ly_do} onChange={(e) => setLyDo({ ...lyDo, vuot_ly_do: e.target.value })}>
                  <option value="">Chọn…</option>
                  {Object.entries(LY_DO_VUOT).map(([k, v]) => (
                    <option key={k} value={k}>
                      {v}
                    </option>
                  ))}
                </select>
              </Field>
              <Field label="Ghi chú" required>
                <input className={inputCls} value={lyDo.vuot_ghi_chu} onChange={(e) => setLyDo({ ...lyDo, vuot_ghi_chu: e.target.value })} />
              </Field>
            </div>
          )}
          {(sauHan || cach > 14 || (haiTuan > 0 && q > haiTuan)) && (
            <div role="alert" className="text-[11px] text-slate-800 bg-amber-50 border border-amber-200 rounded-lg px-3 py-2">
              {sauHan && (
                <div className="font-semibold text-rose-700">
                  Tuần sản xuất bắt đầu {fmtDate(u.tuan)}, sau hạn giao sớm nhất trong lệnh ({fmtDate(han[0])}).
                </div>
              )}
              {cach > 14 && <div>Hạn giao các PO cách nhau {cach} ngày (quá 14 ngày): nên tách thành nhiều lệnh tuần.</div>}
              {haiTuan > 0 && q > haiTuan && <div>Số lượng {fmtNum(q)} vượt sản lượng 2 tuần theo dự báo ({fmtNum(haiTuan)}).</div>}
            </div>
          )}
          <Field label="Ghi chú">
            <input className={inputCls} value={note} onChange={(e) => setNote(e.target.value)} />
          </Field>
          <div>
            <div className="text-xs font-bold text-slate-800 mb-1">Công đoạn để xếp lịch</div>
            <div className="flex flex-wrap gap-1.5">
              {cd.map((s) => (
                <button key={s} type="button" title="Bỏ công đoạn" onClick={() => setCd((a) => a.filter((x) => x !== s))} className="text-xs border border-slate-300 rounded-full px-2 py-0.5 hover:border-rose-500">
                  {s} ×
                </button>
              ))}
              <select className={cn(inputCls, 'w-52')} aria-label="Thêm công đoạn" value="" onChange={(e) => e.target.value && setCd((a) => [...a, e.target.value])}>
                <option value="">+ Thêm công đoạn…</option>
                {std.data?.stages
                  .filter((s) => !cd.includes(s.stage))
                  .map((s) => (
                    <option key={s.stage}>{s.stage}</option>
                  ))}
              </select>
            </div>
          </div>
        </>
      )}
    </DetailDrawer>
  );
}

export interface GomCt {
  code: string;
  src: string;
  tuan: string;
  vung: Vung;
  qty: number;
  phan_bo: number;
  chua_pb: number;
  xong: number;
  sp: { code: string; name: string; unit: string };
  customer_id: number;
  customer: string;
  dong_cont: string | null;
  dong_kien_xong: string | null;
  de_nghi_cho: boolean;
  lines: { line_id: number; po_id: number; po_no: string; due: string; qty: number; po_qty: number; unit: string; co: number; giao: number; cont: { id: number; so: string; ngay_dong: string; qty: number }[] }[];
}

/** Trạng thái hàng của một dòng PO (mục C): đã giao / đủ hàng / một phần / chưa có */
export function hangPo(qty: number, co: number, giao: number): [string, Tone] {
  if (giao >= qty) return ['Đã giao', 'xong'];
  if (co >= qty) return ['Đủ hàng', 'xong'];
  if (co > 0) return [`Đủ một phần (thiếu ${fmtNum(qty - co, 2)})`, 'cam'];
  return ['Chưa có hàng', 'xam'];
}

export function DaiKhoa({ d }: { d: GomCt }) {
  return (
    <div className="mt-2 grid sm:grid-cols-3 gap-1 text-[11px]" aria-label="Mốc khóa kế hoạch">
      {(Object.keys(VUNG) as Vung[]).map((v) => (
        <div key={v} className={cn('rounded-lg border px-2 py-1.5', d.vung === v ? cn(VUNG[v].nen, 'border-blue-600 ring-1 ring-blue-500 text-slate-900') : 'border-slate-200 text-slate-600')}>
          <b>
            {VUNG[v].ten}
            {d.vung === v && ` · lệnh này (${tenTuan(d.tuan)})`}
          </b>
          <div>{VUNG[v].mo}</div>
        </div>
      ))}
    </div>
  );
}

export function PoTrongLenh({ d, suaDuoc, onDone }: { d: GomCt; suaDuoc: boolean; onDone: () => void }) {
  const [gan, setGan] = useState(false);
  return (
    <>
      <Card className="p-3 mb-3 text-xs text-slate-700">
        <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
          <span>
            {d.customer} · <b>{d.sp.code}</b> {d.sp.name}
          </span>
          <span>
            Lệnh <b>{fmtNum(d.qty)}</b> · đã phân bổ <b>{fmtNum(d.phan_bo)}</b> · đã làm xong <b>{fmtNum(d.xong)}</b>
          </span>
          {d.chua_pb > 0 && <StatusChip tone="cam">{d.src === 'DU_BAO' ? 'Chưa phân bổ' : 'Tồn thành phẩm chờ PO'} {fmtNum(d.chua_pb)}</StatusChip>}
          {suaDuoc && (
            <button type="button" className={cn(btnSecondary, 'ml-auto')} onClick={() => setGan(true)}>
              Gắn / sửa phân bổ PO
            </button>
          )}
        </div>
        {d.dong_cont && d.dong_kien_xong && d.dong_kien_xong >= d.dong_cont && (
          <div className="mt-2 font-semibold text-rose-700">
            Đóng kiện xếp lịch xong ngày {fmtDate(d.dong_kien_xong)}, không kịp ngày đóng cont {fmtDate(d.dong_cont)}.
          </div>
        )}
      </Card>
      <Card>
        {!d.lines.length ? (
          <EmptyState text="Chưa gắn PO nào" hint="Toàn bộ số lượng đang là “Chưa phân bổ”; PO mới cùng sản phẩm sẽ tự gắn vào." />
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full min-w-[640px]">
              <thead>
                <tr className="border-b border-slate-200 bg-slate-50">
                  {['PO', 'Hạn giao', 'SL phân bổ', 'Đã có hàng', 'Trạng thái', 'Đã giao', 'Chuyến cont'].map((h) => (
                    <th key={h} className={th}>
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {d.lines.map((l) => {
                  const [ten, tone] = hangPo(l.qty, l.co, l.giao);
                  return (
                    <tr key={l.line_id} className="border-b border-slate-100">
                      <td className={cn(td, 'whitespace-nowrap')}>
                        <Link href={`/po/${l.po_id}`} className="font-bold text-blue-700 hover:underline">
                          {l.po_no}
                        </Link>
                      </td>
                      <td className={cn(td, 'whitespace-nowrap')}>{fmtDate(l.due)}</td>
                      <td className={td}>
                        {fmtNum(l.qty)}
                        {l.qty < l.po_qty && <span className="text-slate-500"> / {fmtNum(l.po_qty)}</span>}
                      </td>
                      <td className={td}>{fmtNum(l.co)}</td>
                      <td className={td}>
                        <StatusChip tone={tone}>{ten}</StatusChip>
                      </td>
                      <td className={td}>{fmtNum(l.giao)}</td>
                      <td className={td}>
                        {l.cont.length
                          ? l.cont.map((c) => (
                              <Link key={c.id} href="/giao-hang/cont" className="block whitespace-nowrap text-blue-700 hover:underline">
                                {c.so} · {fmtDate(c.ngay_dong)}
                              </Link>
                            ))
                          : '—'}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </Card>
      {gan && <GanPo d={d} onClose={() => setGan(false)} onDone={onDone} />}
    </>
  );
}

/** Dữ liệu sửa phân bổ: dòng đang gắn + dòng còn chưa lập LSX (số "đã lập" không tính lệnh này) */
function usePhanBoGom(d: GomCt, plant: string) {
  const ung = useRpc<Ung>('lsx_gom_ung', { p: { plant, customer_id: d.customer_id, sp_code: d.sp.code, tuan: d.tuan, code: d.code } });
  const dau = Object.fromEntries(d.lines.map((l) => [l.line_id, { qty: String(l.qty), due: l.due }]));
  const [pb, setPb] = useState<ChonPb>(dau);
  const lines = ung.data?.lines || [];
  const nhap = (id: number) => Math.max(0, soHopLe(pb[id]?.qty || '') || 0);
  const ids = Object.keys(pb).map(Number);
  const tong = ids.reduce((s, id) => s + nhap(id), 0);
  const vuot = lines.reduce((s, l) => s + (pb[l.line_id] ? Math.max(0, nhap(l.line_id) - l.con) : 0), 0);
  const gui = ids.map((id) => ({ line_id: id, qty: nhap(id) })).filter((l) => l.qty > 0);
  const doi = JSON.stringify(gui) !== JSON.stringify(d.lines.map((l) => ({ line_id: l.line_id, qty: Number(l.qty) })).sort((a, b) => a.line_id - b.line_id));
  return { ung, pb, setPb, lines, tong, vuot, gui, doi };
}

function BangGom({ d, h, qty, khoa }: { d: GomCt; h: ReturnType<typeof usePhanBoGom>; qty: number; khoa?: boolean }) {
  if (!h.ung.data) return h.ung.error ? <ErrorBox message={h.ung.error} onClose={() => h.ung.setError(null)} /> : <Skeleton />;
  return (
    <>
      <BangPhanBo
        ds={dongPbGom(h.lines, d.sp.name)}
        chon={h.pb}
        set={h.setPb}
        kind="L"
        khoaChon={khoa ? 'tat_ca' : undefined}
        duoi={
          <>
            Phân bổ cho PO <b>{fmtNum(h.tong)}</b> · {d.src === 'DU_BAO' ? 'Chưa phân bổ' : 'Tồn chờ PO'}{' '}
            <b className={cn(qty < h.tong && 'text-rose-700')}>{qty < h.tong ? `thiếu ${fmtNum(h.tong - qty)}` : fmtNum(qty - h.tong)}</b>
          </>
        }
      />
      {h.vuot > 0 && <div className="text-[11px] font-semibold text-rose-700">Vượt {fmtNum(h.vuot)}: lệnh gom không phân bổ quá số còn lại của PO. Muốn làm dư thì tăng Số lượng LSX và ghi lý do.</div>}
      {qty < h.tong && <div className="text-[11px] font-semibold text-rose-700">Tổng phân bổ vượt số lượng của LSX.</div>}
    </>
  );
}

function GanPo({ d, onClose, onDone }: { d: GomCt; onClose: () => void; onDone: () => void }) {
  const ct = useRpc<{ lsx: Lsx }>('lsx_chi_tiet', { p_code: d.code });
  return ct.data ? <GanPoHop d={d} plant={ct.data.lsx.plant} onClose={onClose} onDone={onDone} /> : null;
}

function GanPoHop({ d, plant, onClose, onDone }: { d: GomCt; plant: string; onClose: () => void; onDone: () => void }) {
  const h = usePhanBoGom(d, plant);
  const act = useAction();
  return (
    <Modal
      open
      width="max-w-3xl"
      title={`Phân bổ PO cho ${d.code}`}
      onClose={onClose}
      footer={
        <>
          <span className="mr-auto self-center text-xs text-slate-600">Số lượng LSX {fmtNum(d.qty)}</span>
          <button type="button" className={btnSecondary} onClick={onClose}>
            Bỏ qua
          </button>
          <button
            type="button"
            className={btnPrimary}
            disabled={act.busy || h.tong > d.qty || h.vuot > 0 || !h.ung.data}
            onClick={() => act.run(() => rpc('lsx_gom_gan', { p_code: d.code, p_lines: h.gui })).then((ok) => ok && (onDone(), onClose()))}
          >
            Lưu
          </button>
        </>
      }
    >
      <ErrorBox message={act.error} onClose={() => act.setError(null)} />
      <BangGom d={d} h={h} qty={d.qty} />
    </Modal>
  );
}

/** Sửa số lượng / ngày của lệnh gom: lệnh đã phát hành ở vùng đóng băng (hoặc tăng vượt PO) thì gửi đề nghị */
export function SuaGom({ x, d, onClose, onDone }: { x: Lsx; d: GomCt; onClose: () => void; onDone: () => void }) {
  const [qty, setQty] = useState(String(d.qty));
  const [bd, setBd] = useState(x.start_date || '');
  const [ten, setTen] = useState(x.order_name);
  const [note, setNote] = useState(x.note || '');
  const [lyDo, setLyDo] = useState('');
  const act = useAction();
  const { can } = useAuth();
  const h = usePhanBoGom(d, x.plant);
  const [ld, setLd] = useState({ vuot_ly_do: x.vuot_ly_do || '', vuot_ghi_chu: x.vuot_ghi_chu || '' });
  const q = soHopLe(qty) || 0;
  const doi = q !== d.qty || bd !== (x.start_date || '');
  const deNghi = x.duyet === 'PHAT_HANH' && doi && (d.vung === 'DONG_BANG' || q > Math.max(d.qty, d.phan_bo));
  const suaPb = !deNghi && can('lsx.tao') && h.doi;
  const canLyDo = !deNghi && d.src === 'PO' && q > h.tong;
  const loiPb = !deNghi && (h.tong > q || h.vuot > 0);
  return (
    <Modal
      open
      width="max-w-3xl"
      title={`Sửa kế hoạch ${x.code}`}
      onClose={onClose}
      footer={
        <>
          <button type="button" className={btnSecondary} onClick={onClose}>
            Bỏ qua
          </button>
          <button
            type="button"
            className={btnPrimary}
            disabled={act.busy || !(q > 0) || loiPb || (deNghi && (!lyDo.trim() || d.de_nghi_cho)) || (canLyDo && (!ld.vuot_ly_do || !ld.vuot_ghi_chu.trim()))}
            onClick={() =>
              act
                .run(() =>
                  deNghi
                    ? rpc('lsx_gom_de_nghi', { p_code: x.code, p: { qty: q, start_date: bd, reason: lyDo } })
                    : rpc('lsx_ke_hoach_put', { p_code: x.code, p: { qty: q, start_date: bd, order_name: ten, note, ...(suaPb ? { lines: h.gui } : {}), ...(canLyDo ? ld : {}) } })
                )
                .then((ok) => ok && (onDone(), onClose()))
            }
          >
            {deNghi ? 'Gửi đề nghị' : 'Lưu'}
          </button>
        </>
      }
    >
      <ErrorBox message={act.error} onClose={() => act.setError(null)} />
      <dl className="flex flex-wrap gap-x-4 gap-y-1 text-xs border border-slate-200 rounded-lg px-3 py-2">
        <div>
          <dt className="text-slate-500">Nhà máy đầu mối</dt>
          <dd className="font-semibold text-slate-800 break-words">{x.plant}</dd>
        </div>
        <div>
          <dt className="text-slate-500">Dòng sản phẩm</dt>
          <dd className="font-semibold text-slate-800 break-words">{x.line}</dd>
        </div>
        <div className="basis-full sm:basis-0 sm:flex-1 min-w-0">
          <dt className="text-slate-500">Khách hàng · Sản phẩm</dt>
          <dd className="font-semibold text-slate-800 break-words">{d.customer} · {d.sp.code} · {d.sp.name}</dd>
        </div>
      </dl>
      <div className="flex items-center gap-2 text-xs text-slate-700">
        <VungChip v={d.vung} /> {tenTuan(d.tuan)}
      </div>
      {!!h.lines.length && d.tuan > h.lines.filter((l) => h.pb[l.line_id]).map((l) => l.due).sort()[0] && (
        <div role="alert" className="text-[11px] font-semibold text-rose-700">
          Tuần sản xuất bắt đầu sau hạn giao sớm nhất trong lệnh.
        </div>
      )}
      <div className="grid sm:grid-cols-2 gap-2">
        <Field label="Số lượng LSX" required>
          <input className={inputCls} inputMode="decimal" value={qty} onChange={(e) => setQty(e.target.value)} />
        </Field>
        <Field label="Ngày bắt đầu">
          <input type="date" className={inputCls} value={bd} onChange={(e) => setBd(e.target.value)} />
        </Field>
      </div>
      <BangGom d={d} h={h} qty={q} khoa={deNghi || !can('lsx.tao')} />
      {canLyDo && (
        <div className="grid sm:grid-cols-2 gap-2 bg-amber-50 border border-amber-300 rounded-lg p-2">
          <div className="sm:col-span-2 text-xs font-bold text-slate-800">Làm dư {fmtNum(q - h.tong)} so với PO đã phân bổ.</div>
          <Field label="Lý do" required>
            <select className={inputCls} value={ld.vuot_ly_do} onChange={(e) => setLd({ ...ld, vuot_ly_do: e.target.value })}>
              <option value="">Chọn…</option>
              {Object.entries(LY_DO_VUOT).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </Field>
          <Field label="Ghi chú" required>
            <input className={inputCls} value={ld.vuot_ghi_chu} onChange={(e) => setLd({ ...ld, vuot_ghi_chu: e.target.value })} />
          </Field>
        </div>
      )}
      {deNghi ? (
        <>
          <div className="text-[11px] text-slate-600">Đang gửi đề nghị: phân bổ PO giữ nguyên, sửa sau khi được duyệt.</div>
          <div className="text-xs font-semibold text-rose-700">
            {d.de_nghi_cho ? 'Đang có đề nghị chờ duyệt, chưa gửi thêm được.' : 'Thay đổi này phải được TP kế hoạch duyệt.'}
          </div>
          <Field label="Lý do đề nghị" required>
            <textarea className={inputCls} rows={2} value={lyDo} onChange={(e) => setLyDo(e.target.value)} />
          </Field>
        </>
      ) : (
        <>
          <Field label="Tên LSX">
            <input className={inputCls} value={ten} onChange={(e) => setTen(e.target.value)} />
          </Field>
          <Field label="Ghi chú">
            <input className={inputCls} value={note} onChange={(e) => setNote(e.target.value)} />
          </Field>
        </>
      )}
    </Modal>
  );
}
