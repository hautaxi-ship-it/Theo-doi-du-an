'use client';

// Lệnh F làm lại hàng lỗi (0050, quy tắc mục 5): form lập dùng chung (trang LSX gốc, form Tạo LSX, sau này phiếu lỗi QC)
// và khối thông tin lỗi ở trang chi tiết. Cấp số và phát hành ngay; máy chủ tự trừ / cộng trả số của LSX gốc.
import React, { useState } from 'react';
import Link from 'next/link';
import { Camera } from 'lucide-react';
import { Card, DetailDrawer, Skeleton, StatusChip } from '@/components/chung';
import { ErrorBox, Field, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { useAction, useRpc } from '@/components/don-hang/common';
import { QrScanner } from '@/components/tien-do/QrScanner';
import { taiTepLsx } from '@/lib/dh-files';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import { trangLsx } from './common';

export const NHOM_LOI: Record<string, string> = {
  CON_NGUOI: 'Con người / thao tác',
  MAY: 'Máy móc, đồ gá',
  VAT_TU: 'Vật tư',
  PHUONG_PHAP: 'Phương pháp, công nghệ',
  BAN_VE: 'Bản vẽ, thiết kế',
  KHAC: 'Khác',
};
export const CACH_LAM: Record<string, string> = { MOI: 'Làm mới từ phôi', SUA: 'Sửa từ công đoạn' };

interface Buoc {
  k: number;
  stage: string;
  visit: number;
  da: number;
  bao: number;
  plant: string | null;
  ngay_can: string | null;
}
interface Ct {
  code: string;
  plant: string;
  line: string;
  po: string;
  src: string;
  order_name: string;
  today: string;
  items: { id: string; item_no: string; part_code: string; part_name: string; qty: number; buoc: Buoc[] }[];
}
export interface FDong {
  code: string;
  origin: string;
  plant: string;
  line: string;
  item_no: string;
  part_code: string;
  part_name: string;
  qty: number;
  stage_ph: string;
  stage_gay: string;
  nm_gay: string | null;
  cach: string;
  tu_stage: string | null;
  nhom: string;
  mo_ta: string;
  chi_phi: string | null;
  ngay_can: string | null;
  due_date: string;
  xong: boolean;
  tre: boolean;
  created_at: string;
  created_name: string;
  tru: { stage: string; q: number }[];
  steps: string[];
  can_io: boolean;
}

const khoaBuoc = (b: Buoc) => `${b.stage}|${b.visit}`;
const tenBuoc = (b: Buoc) => (b.visit > 1 ? `${b.stage} (lần ${b.visit})` : b.stage);
const tenCt = (i: Ct['items'][number]) => [i.item_no, i.part_code, i.part_name].filter(Boolean).join(' · ');

/** Tìm chi tiết theo tem QR (LSX|Mục|Mã CT|…), mã nội bộ của tem cũ hoặc mã chi tiết */
function timTheoMa(ds: Ct['items'], ma: string) {
  const k = ma.trim().toLowerCase();
  const p = k.split('|').map((x) => x.trim());
  if (p.length >= 3) return ds.filter((i) => i.item_no.toLowerCase() === p[1] && (i.part_code || '').toLowerCase() === p[2]);
  return ds.filter((i) => i.id === k || (k.length === 12 && i.id.replace(/-/g, '').startsWith(k)) || (i.part_code || '').toLowerCase() === k);
}

export function LsxFForm({ origin, itemId, onClose, onDone }: { origin?: string; itemId?: string; onClose: () => void; onDone: (code: string) => void }) {
  const [goc, setGoc] = useState(origin || '');
  const dsGoc = useRpc<{ code: string; order_name: string; po: string }[]>(origin ? null : 'lsx_f_goc');
  const [timGoc, setTimGoc] = useState('');
  const ct = useRpc<Ct>(goc ? 'lsx_f_ct' : null, { p_origin: goc });
  const d = goc && ct.moi ? ct.data : null;
  const [ctId, setCtId] = useState(itemId || '');
  const [tim, setTim] = useState('');
  const [quet, setQuet] = useState(false);
  const [ph, setPh] = useState('');
  const [gay, setGay] = useState('');
  const [sl, setSl] = useState('');
  const [cach, setCach] = useState<'MOI' | 'SUA'>('MOI');
  const [tu, setTu] = useState('');
  const [nhom, setNhom] = useState('');
  const [moTa, setMoTa] = useState('');
  const [chiPhi, setChiPhi] = useState('');
  const [han, setHan] = useState('');
  const [teps, setTeps] = useState<File[]>([]);
  const act = useAction();

  const datLaiLoi = () => {
    setPh('');
    setGay('');
    setTu('');
    setSl('');
    setHan('');
  };
  const chonCt = (id: string) => {
    setCtId(id);
    datLaiLoi();
  };
  const it = d?.items.find((i) => i.id === ctId) || null;
  const bPh = it?.buoc.find((b) => khoaBuoc(b) === ph) || null;
  const bGay = it?.buoc.find((b) => khoaBuoc(b) === gay) || null;
  const bTu = cach === 'SUA' ? it?.buoc.find((b) => khoaBuoc(b) === (tu || gay)) || null : it?.buoc[0] || null;
  const q = Number(sl.replace(',', '.')) || 0;
  // các bước phải quét của lệnh F: giống cách máy chủ tính phần trừ ở LSX gốc
  const buocF = (() => {
    if (!it || !bPh || !bGay || !bTu) return [] as Buoc[];
    let cuoi = bGay.k;
    for (const b of it.buoc) if (b.k >= bTu.k && b.bao > Math.max(0, b.k <= bPh.k ? b.da - q : bPh.da - q)) cuoi = Math.max(cuoi, b.k);
    return it.buoc.filter((b) => b.k >= bTu.k && b.k <= Math.max(cuoi, bTu.k));
  })();
  const canNgay = buocF.length ? buocF[buocF.length - 1].ngay_can : null;
  const hanGoiY = d ? (canNgay && canNgay > d.today ? canNgay : d.today) : '';
  const hanDung = han || hanGoiY;
  const loc = d?.items.filter((i) => i.id === ctId || !tim.trim() || tenCt(i).toLowerCase().includes(tim.trim().toLowerCase())) || [];
  const loi = !d
    ? 'Chọn LSX gốc'
    : !it
      ? 'Chọn chi tiết lỗi'
      : !bPh
        ? 'Chọn công đoạn phát hiện lỗi'
        : !bGay
          ? 'Chọn công đoạn gây lỗi'
          : !(q > 0)
            ? 'Nhập số lượng lỗi'
            : q > bGay.da
              ? `Số lỗi vượt số đã làm tại ${bGay.stage} (${fmtNum(bGay.da)})`
              : !bTu || bTu.k > bGay.k
                ? 'Công đoạn bắt đầu sửa không được sau công đoạn gây lỗi'
                : !nhom
                  ? 'Chọn nhóm nguyên nhân'
                  : !moTa.trim()
                    ? 'Mô tả lỗi'
                    : null;

  const tao = () =>
    act.run(async () => {
      const r = await rpc<{ code: string }>('lsx_f_tao', {
        p: {
          origin: d!.code,
          item_id: ctId,
          qty: q,
          stage_ph: bPh!.stage,
          visit_ph: bPh!.visit,
          stage_gay: bGay!.stage,
          visit_gay: bGay!.visit,
          cach,
          ...(cach === 'SUA' ? { tu_stage: bTu!.stage, tu_visit: bTu!.visit } : {}),
          nhom,
          mo_ta: moTa,
          chi_phi: chiPhi,
          due_date: hanDung,
        },
      });
      // lệnh đã tạo rồi: tệp lỗi thì báo, không tạo lại
      const hong: string[] = [];
      for (const f of teps) await taiTepLsx(r.code, f).catch((e) => hong.push(`${f.name}: ${(e as Error).message}`));
      if (hong.length) window.alert(`Đã tạo ${r.code} nhưng chưa tải được tệp (thêm lại ở trang LSX):\n${hong.join('\n')}`);
      onDone(r.code);
    });

  const chonBuoc = (nhan: string, v: string, set: (s: string) => void, ds: Buoc[]) => (
    <Field label={nhan} required>
      <select className={inputCls} value={v} onChange={(e) => set(e.target.value)}>
        <option value="">Chọn…</option>
        {ds.map((b) => (
          <option key={khoaBuoc(b)} value={khoaBuoc(b)}>
            {tenBuoc(b)} · đã làm {fmtNum(b.da)}
          </option>
        ))}
      </select>
    </Field>
  );

  return (
    <DetailDrawer
      title="Lệnh F – làm lại hàng lỗi"
      subtitle="Cấp số và phát hành ngay, không qua đề xuất. TP kế hoạch nhà máy đầu mối được báo."
      onClose={onClose}
      footer={
        <>
          {loi && <span className="mr-auto self-center text-[11px] text-slate-600">Còn thiếu: {loi}</span>}
          <button type="button" className={btnSecondary} onClick={onClose}>
            Bỏ qua
          </button>
          <button type="button" className={btnPrimary} disabled={act.busy || !!loi} onClick={tao}>
            Cấp số và phát hành lệnh F
          </button>
        </>
      }
    >
      <ErrorBox message={act.error || ct.error || dsGoc.error} onClose={() => (act.setError(null), ct.setError(null), dsGoc.setError(null))} />
      {!origin && (
        <div className="grid sm:grid-cols-2 gap-2">
          <Field label="Tìm LSX gốc">
            <input className={inputCls} value={timGoc} placeholder="Mã LSX, đơn hàng, PO" onChange={(e) => setTimGoc(e.target.value)} />
          </Field>
          <Field label="LSX gốc (L / M đã phát hành)" required>
            <select
              className={inputCls}
              value={goc}
              onChange={(e) => {
                setGoc(e.target.value);
                chonCt('');
                setTim('');
              }}
            >
              <option value="">Chọn…</option>
              {dsGoc.data
                ?.filter((x) => x.code === goc || `${x.code} ${x.order_name} ${x.po}`.toLowerCase().includes(timGoc.trim().toLowerCase()))
                .map((x) => (
                  <option key={x.code} value={x.code}>
                    {x.code} · {x.order_name}
                  </option>
                ))}
            </select>
          </Field>
        </div>
      )}
      {goc && !d && !ct.error && <Skeleton />}
      {d && (
        <>
          <dl className="flex flex-wrap gap-x-4 gap-y-1 text-xs border border-slate-200 rounded-lg px-3 py-2">
            {[
              ['LSX gốc', d.code],
              ['Nhà máy đầu mối', d.plant],
              ['Dòng sản phẩm', d.line],
              ['PO', d.po || '—'],
            ].map(([k, v]) => (
              <div key={k}>
                <dt className="text-slate-500">{k}</dt>
                <dd className="font-semibold text-slate-800 break-words">{v}</dd>
              </div>
            ))}
          </dl>
          <div className="flex flex-wrap items-end gap-2">
            <div className="flex-1 min-w-[180px]">
              <Field label="Tìm chi tiết lỗi">
                <input className={inputCls} value={tim} placeholder="Mục, mã hoặc tên chi tiết" onChange={(e) => setTim(e.target.value)} />
              </Field>
            </div>
            <button type="button" className={cn(btnSecondary, 'inline-flex items-center gap-1')} aria-pressed={quet} onClick={() => setQuet(!quet)}>
              <Camera className="w-3.5 h-3.5" /> Quét QR
            </button>
          </div>
          {quet && (
            <QrScanner
              onCode={(ma) => {
                const ds = timTheoMa(d.items, ma);
                if (ds.length === 1) {
                  chonCt(ds[0].id);
                  setQuet(false);
                  act.setError(null);
                } else act.setError(ds.length ? 'Mã trùng nhiều chi tiết: chọn trong danh sách' : 'Mã không thuộc BOM của LSX gốc này');
              }}
            />
          )}
          <Field label="Chi tiết lỗi (trong BOM LSX gốc)" required hint={!d.items.length ? 'LSX này chưa có BOM' : undefined}>
            <select className={inputCls} value={ctId} onChange={(e) => chonCt(e.target.value)}>
              <option value="">Chọn…</option>
              {loc.map((i) => (
                <option key={i.id} value={i.id}>
                  {tenCt(i)} (SL {fmtNum(i.qty)})
                </option>
              ))}
            </select>
          </Field>
          {it && (
            <>
              <div className="grid sm:grid-cols-2 gap-2">
                {chonBuoc('Công đoạn phát hiện lỗi', ph, (v) => (setPh(v), setGay(''), setTu('')), it.buoc)}
                {chonBuoc('Công đoạn gây lỗi', gay, (v) => (setGay(v), setTu('')), it.buoc.filter((b) => !bPh || b.k <= bPh.k))}
                <Field label="Số lượng lỗi" required hint={bGay ? `Tối đa ${fmtNum(bGay.da)} (đã làm tại công đoạn gây lỗi)` : undefined}>
                  <input className={inputCls} inputMode="decimal" value={sl} onChange={(e) => setSl(e.target.value)} />
                </Field>
                <div className="text-xs">
                  <div className="text-slate-600 mb-1">Nhà máy gây lỗi (chịu chi phí)</div>
                  {bGay ? <StatusChip tone="cam">{bGay.plant || 'Bên ngoài'}</StatusChip> : <span className="text-slate-500">Chọn công đoạn gây lỗi</span>}
                </div>
              </div>
              <fieldset className="text-xs">
                <legend className="font-bold text-slate-800 mb-1">Cách làm lại</legend>
                <div className="flex flex-wrap gap-4">
                  {(['MOI', 'SUA'] as const).map((k) => (
                    <label key={k} className="inline-flex items-center gap-1.5 cursor-pointer">
                      <input type="radio" name="cach-f" checked={cach === k} onChange={() => setCach(k)} /> {CACH_LAM[k]}
                      {k === 'SUA' && ' X'}
                    </label>
                  ))}
                </div>
              </fieldset>
              {cach === 'SUA' && chonBuoc('Sửa từ công đoạn', tu || gay, setTu, it.buoc.filter((b) => !bGay || b.k <= bGay.k))}
              {buocF.length > 0 && (
                <div className="text-xs text-slate-800 bg-blue-50 border border-blue-200 rounded-lg px-3 py-2">
                  Các bước phải quét của lệnh F: <b>{buocF.map(tenBuoc).join(' → ')}</b>
                </div>
              )}
              {bGay && bGay.plant !== d.plant && (
                <div role="note" className="text-xs text-slate-800 bg-amber-50 border border-amber-300 rounded-lg px-3 py-2">
                  Cần <b>IO sửa lỗi</b>: bên đặt là {bGay.plant || 'đơn vị gây lỗi'} (lập ở phân hệ IO, chưa có trong phần mềm).
                </div>
              )}
              <div className="grid sm:grid-cols-2 gap-2">
                <Field label="Nhóm nguyên nhân" required>
                  <select className={inputCls} value={nhom} onChange={(e) => setNhom(e.target.value)}>
                    <option value="">Chọn…</option>
                    {Object.entries(NHOM_LOI).map(([k, v]) => (
                      <option key={k} value={k}>
                        {v}
                      </option>
                    ))}
                  </select>
                </Field>
                <Field label="Hạn hoàn thành" required hint={canNgay ? `LSX gốc cần chi tiết ngày ${fmtDate(canNgay)}` : 'LSX gốc chưa xếp lịch'}>
                  <input type="date" className={inputCls} value={hanDung} onChange={(e) => setHan(e.target.value)} />
                </Field>
              </div>
              {canNgay && hanDung > canNgay && <div className="text-[11px] font-semibold text-rose-700">Hạn lệnh F sau ngày LSX gốc cần: sẽ làm trễ LSX gốc.</div>}
              <Field label="Mô tả lỗi" required>
                <textarea className={inputCls} rows={2} value={moTa} onChange={(e) => setMoTa(e.target.value)} />
              </Field>
              <Field label="Ghi chú chi phí" hint="Kế toán xác định; phần mềm không tính tiền">
                <input className={inputCls} value={chiPhi} onChange={(e) => setChiPhi(e.target.value)} />
              </Field>
              <Field label="Ảnh / tệp đính kèm (PDF, JPG, PNG, XLSX, DOCX, tối đa 10 MB)">
                <input type="file" multiple accept=".pdf,.jpg,.jpeg,.png,.xlsx,.docx" className="block w-full text-xs" onChange={(e) => setTeps(Array.from(e.target.files || []))} />
              </Field>
            </>
          )}
        </>
      )}
    </DetailDrawer>
  );
}

const Ma = ({ code }: { code: string }) => (
  <Link href={trangLsx(code)} className="font-bold text-blue-700 hover:underline whitespace-nowrap">
    {code}
  </Link>
);

const TtF = ({ f }: { f: FDong & { huy?: boolean } }) =>
  f.huy ? <StatusChip tone="xam">Đã hủy</StatusChip> : f.xong ? <StatusChip tone="xong">Đã làm xong, đã cộng trả</StatusChip> : <StatusChip tone={f.tre ? 'do' : 'cam'}>{f.tre ? 'Đang làm · trễ LSX gốc' : 'Đang làm'}</StatusChip>;

/** Khối lỗi ở trang chi tiết: thông tin của lệnh F, hoặc các lệnh F làm lại của LSX này */
export function KhoiF({ code }: { code: string }) {
  const { data } = useRpc<{ f: (FDong & { huy: boolean }) | null; con: (FDong & { huy: boolean })[] }>('lsx_f_cua', { p_code: code });
  const f = data?.f;
  return (
    <>
      {f && (
        <Card className="p-3 mb-3 text-xs text-slate-700">
          <div className="flex flex-wrap items-center gap-2 mb-2">
            <span>
              Lệnh F của <Ma code={f.origin} />
            </span>
            <TtF f={f} />
            {f.can_io && <StatusChip tone="cam">Cần IO sửa lỗi: {f.nm_gay || 'đơn vị gây lỗi'} đặt</StatusChip>}
          </div>
          <dl className="grid grid-cols-[auto_1fr] sm:grid-cols-[auto_1fr_auto_1fr] gap-x-3 gap-y-1">
            {[
              ['Chi tiết lỗi', [f.item_no, f.part_code, f.part_name].filter(Boolean).join(' · ')],
              ['Số lượng lỗi', fmtNum(f.qty)],
              ['Phát hiện tại', f.stage_ph],
              ['Gây lỗi tại', `${f.stage_gay} · ${f.nm_gay || 'Bên ngoài'}`],
              ['Cách làm lại', f.cach === 'SUA' ? `${CACH_LAM.SUA} ${f.tu_stage}` : CACH_LAM.MOI],
              ['Các bước quét', (f.steps || []).join(' → ')],
              ['Nguyên nhân', NHOM_LOI[f.nhom]],
              ['Mô tả', f.mo_ta],
              ['LSX gốc cần', fmtDate(f.ngay_can)],
              ['Ghi chú chi phí', f.chi_phi || '—'],
              ['Đã trừ ở LSX gốc', f.tru.length ? f.tru.map((t) => `${t.stage}: ${fmtNum(t.q)}`).join(' · ') : 'Không (chưa có số báo)'],
            ].map(([k, v]) => (
              <React.Fragment key={k}>
                <dt className="text-slate-500">{k}</dt>
                <dd className="font-medium text-slate-800 break-words min-w-0">{v}</dd>
              </React.Fragment>
            ))}
          </dl>
        </Card>
      )}
      {!!data?.con.length && (
        <Card className="p-3 mb-3 text-xs text-slate-700">
          <div className="font-bold text-slate-800 mb-1">Lệnh F làm lại của LSX này</div>
          <ul className="divide-y divide-slate-100">
            {data.con.map((z) => (
              <li key={z.code} className="flex flex-wrap items-center gap-x-3 gap-y-1 py-1.5">
                <Ma code={z.code} />
                <span className="min-w-0 break-words">
                  {z.part_code || z.part_name} × {fmtNum(z.qty)} · {z.stage_gay} ({z.nm_gay || 'Bên ngoài'}) · hạn {fmtDate(z.due_date)}
                </span>
                <TtF f={z} />
              </li>
            ))}
          </ul>
        </Card>
      )}
    </>
  );
}
