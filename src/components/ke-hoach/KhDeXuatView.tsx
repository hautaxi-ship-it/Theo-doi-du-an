'use client';

// Đề xuất kế hoạch từ BOM (0064, đặc tả D.2): số ngày theo khối lượng ÷ năng suất, so với kế hoạch sơ bộ, sửa tay được.
import React, { useCallback, useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { ArrowLeft, ChevronDown, ChevronRight, RotateCcw } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { Card, PageHeader, Skeleton, StatusChip } from '@/components/chung';
import { ErrorBox, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { KH_TT, KhDuyet, type Duyet } from './KhDuyet';
import { GD_MAU } from './gd-mau';
import { cn } from '@/lib/utils';

interface Kl {
  dv: 'LUOT' | 'CUM' | 'MET' | 'M2' | 'SP' | 'KIEN'; sl: number; luot: number | null; kg: number | null; ns: number; them: number; thieu: number; tam: boolean;
  cd: { stage: string; sl: number; luot: number; kg: number | null; ngay: number }[];
}
interface Gd {
  gd: number; ten: string; chuan_bi: boolean; ngay: number; bd: string | null; kt: string | null; khong_can: boolean; ly_do: string;
  nguon: 'KH' | 'THUC_TE' | 'DA_QUA'; an: boolean; tay: boolean; kl: Kl | null; tai_ds: { code: string; tai: number; luu: boolean }[] | null; pt: number | null; qua_tai: boolean; dai: boolean;
}
interface Kq {
  code: string; plant: string; order_name: string; trang_thai: string; cach: 'SOM' | 'MUON'; han_giao: string | null; han_tu: string;
  kt: string | null; du: number | null; duoc_sua: boolean; co_bom: boolean; gd: Gd[]; thieu_tet: number[];
  bom: { ver: number; at: string; by: string; n: number; n_mua: number; file: string; diff: Record<string, unknown[]> } | null;
  bom_ver_kh: number | null; so_bo: Gd[] | null; duyet: Duyet; goc: { gd: number; bd: string | null; kt: string | null }[] | null; tai_con: number;
  tom_tat: { chi_tiet: number; kg: number | null; chua_gd: number };
  vat_tu: { thieu: number; chua_ngay: number; ve: string | null };
}
type Tay = Record<number, { bd_tay: string; kt_tay: string }>;

const DV = { LUOT: 'lượt', CUM: 'cụm', MET: 'm hàn', M2: 'm²', SP: 'sản phẩm', KIEN: 'kiện' } as const;
const CACH = [{ id: 'SOM', ten: 'Sớm nhất (từ hôm nay)' }, { id: 'MUON', ten: 'Muộn nhất (lùi từ hạn giao)' }] as const;
const th = 'px-1.5 py-2 text-left text-[10px] font-bold text-slate-600 uppercase tracking-wide bg-slate-50 border-b border-slate-200 whitespace-nowrap';
const td = 'px-1.5 py-1.5 text-xs text-slate-800 border-b border-slate-100 align-middle';
const ngan = (d: string) => fmtDate(d).slice(0, 5);
const khoang = (a: string | null, b: string | null) => (a && b ? (a === b ? ngan(a) : `${ngan(a)} – ${ngan(b)}`) : '—');
const lech = (a: string, b: string) => Math.round((Date.parse(b) - Date.parse(a)) / 86400000);
// gửi lại máy chủ: chỉ “Không cần” và ngày nhập tay; số ngày do máy chủ tính từ BOM
const goiGd = (gd: Gd[], tay: Tay) =>
  gd.map((g) => {
    const t = tay[g.gd];
    return { gd: g.gd, khong_can: g.khong_can, ly_do: g.ly_do, tay: !!t && g.nguon === 'KH', bd_tay: t?.bd_tay || null, kt_tay: t?.kt_tay || null };
  });
const layTay = (r: Kq): Tay =>
  Object.fromEntries(r.gd.filter((g) => (g.tay || g.nguon === 'DA_QUA') && g.bd && g.kt).map((g) => [g.gd, { bd_tay: g.bd!, kt_tay: g.kt! }]));

export function KhDeXuatView({ code }: { code: string }) {
  const [kq, setKq] = useState<Kq | null>(null);
  const [soBo, setSoBo] = useState<Gd[]>([]);
  const [tay, setTay] = useState<Tay>({});
  const [cach, setCach] = useState<'SOM' | 'MUON' | null>(null);
  const [mo, setMo] = useState<Record<number, boolean>>({});
  const [doi, setDoi] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [msg, setMsg] = useState<string | null>(null);
  const [lyDoDc, setLyDoDc] = useState('');
  const lan = useRef(0);

  const nap = useCallback(async () => {
    setErr(null);
    try {
      const r = await rpc<Kq>('kh_so_bo', { p_code: code, p: { che_do: 'DE_XUAT' } });
      const sb = r.so_bo || (await rpc<Kq>('kh_so_bo', { p_code: code, p: { che_do: 'SO_BO', chep: 'MAU', cach: r.cach } })).gd;
      setKq(r);
      setSoBo(sb);
      setTay(layTay(r));
      setCach(r.cach);
      setDoi(false);
    } catch (e) {
      setErr((e as Error).message);
    }
  }, [code]);
  useEffect(() => void nap(), [nap]);

  const thamSo = (t: Tay, c: 'SOM' | 'MUON') => ({ che_do: 'DE_XUAT', cach: c, gd: goiGd(kq!.gd, t) });
  const tinhLai = async (t: Tay, c: 'SOM' | 'MUON') => {
    const id = ++lan.current;
    setTay(t);
    setCach(c);
    setDoi(true);
    setMsg(null);
    setErr(null);
    try {
      const r = await rpc<Kq>('kh_so_bo', { p_code: code, p: thamSo(t, c) });
      if (id === lan.current) setKq(r);
    } catch (e) {
      if (id === lan.current) setErr((e as Error).message);
    }
  };
  const suaNgay = (g: Gd, k: 'bd_tay' | 'kt_tay', v: string) => {
    if (!v || !cach) return;
    const cu = tay[g.gd] || { bd_tay: g.bd || v, kt_tay: g.kt || v };
    const moi = { ...cu, [k]: v };
    // dời ngày bắt đầu quá ngày kết thúc: giữ nguyên độ dài
    if (moi.bd_tay > moi.kt_tay) {
      if (k === 'bd_tay') moi.kt_tay = new Date(Date.parse(v) + lech(cu.bd_tay, cu.kt_tay) * 86400000).toISOString().slice(0, 10);
      else moi.bd_tay = v;
    }
    void tinhLai({ ...tay, [g.gd]: moi }, cach);
  };
  const boTay = (gd: number) => cach && void tinhLai(Object.fromEntries(Object.entries(tay).filter(([k]) => Number(k) !== gd)), cach);
  const tinhTheoDeXuat = () => {
    if (!kq || !cach) return;
    const daQua = new Set(kq.gd.filter((g) => g.nguon === 'DA_QUA').map((g) => g.gd));
    void tinhLai(Object.fromEntries(Object.entries(tay).filter(([k]) => daQua.has(Number(k)))), cach);
  };
  const luu = async () => {
    if (!cach) return;
    lan.current++;
    setBusy(true);
    setErr(null);
    try {
      const r = await rpc<Kq>('kh_so_bo_luu', { p_code: code, p: { ...thamSo(tay, cach), ly_do_dc: lyDoDc } });
      setLyDoDc('');
      setKq(r);
      setSoBo(r.so_bo || soBo);
      setTay(layTay(r));
      setDoi(false);
      setMsg('Đã lưu kế hoạch đề xuất (chờ xác nhận).');
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  const veLsx = (
    <Link href={`/ke-hoach/lsx/${encodeURIComponent(code)}`} className="inline-flex items-center gap-1 text-xs font-bold text-blue-700">
      <ArrowLeft className="w-3.5 h-3.5" /> {code}
    </Link>
  );
  if (!kq) return <div className="space-y-3">{veLsx}{err ? <ErrorBox message={err} /> : <Skeleton />}</div>;

  const hang = kq.gd.filter((g) => !g.an);
  const quaTai = hang.filter((g) => g.qua_tai);
  const thieuSo = hang.filter((g) => (g.kl?.thieu || 0) > 0);
  const coTay = hang.some((g) => g.tay);
  const bomMoi = kq.bom && kq.bom_ver_kh != null && kq.bom.ver > kq.bom_ver_kh;
  const vb = (k: string) => kq.bom?.diff?.[k]?.length || 0;
  const canhBao = (mau: 'do' | 'cam', noi: React.ReactNode) => (
    <div role="alert" className={cn('text-xs rounded-lg px-3 py-2 border', mau === 'do' ? 'text-rose-800 bg-rose-50 border-rose-200' : 'text-amber-800 bg-amber-50 border-amber-200')}>{noi}</div>
  );

  return (
    <div className="space-y-3">
      {veLsx}
      <PageHeader
        title="Đề xuất kế hoạch từ BOM"
        subtitle={`${kq.order_name} · ${kq.plant} · hạn giao ${kq.han_giao ? fmtDate(kq.han_giao) : 'chưa có'} (${kq.han_tu})`}
        actions={
          kq.duoc_sua && (
            <>
              <button type="button" className={btnSecondary} disabled={!coTay} onClick={tinhTheoDeXuat}>Tính lại theo đề xuất</button>
              <button type="button" className={btnPrimary} disabled={busy || (!doi && kq.trang_thai === 'DE_XUAT' && !bomMoi)} onClick={() => void luu()}>Lưu kế hoạch đề xuất</button>
            </>
          )
        }
      />
      <div className="flex flex-wrap items-center gap-2">
        <StatusChip tone={KH_TT[kq.duyet.tt].tone}>{KH_TT[kq.duyet.tt].ten}</StatusChip>
        {doi && <StatusChip tone="xanh">Đang xem thử, chưa lưu</StatusChip>}
        <div role="group" aria-label="Cách xếp lịch" className="inline-flex flex-wrap rounded-lg border border-slate-200 bg-white p-0.5">
          {CACH.map((c) => (
            <button
              key={c.id} type="button" aria-pressed={cach === c.id} onClick={() => c.id !== cach && void tinhLai(tay, c.id)}
              className={cn('px-3 py-1.5 rounded-md text-xs font-bold focus-visible:outline focus-visible:outline-2 focus-visible:outline-blue-600', cach === c.id ? 'bg-blue-600 text-white' : 'text-slate-700 hover:bg-slate-100')}
            >
              {c.ten}
            </button>
          ))}
        </div>
      </div>

      {kq.trang_thai === 'DE_XUAT' && <KhDuyet<Kq> code={code} duyet={kq.duyet} chuaLuu={doi} onDone={(r) => { setKq(r); setTay(layTay(r)); setDoi(false); setMsg(null); }} />}
      {kq.duoc_sua && kq.duyet.co_goc && (
        <input aria-label="Lý do điều chỉnh" placeholder="Lý do điều chỉnh kế hoạch gốc (bắt buộc khi lưu thay đổi)" value={lyDoDc} onChange={(e) => setLyDoDc(e.target.value)} className={cn(inputCls, 'w-full max-w-xl')} />
      )}

      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        {[
          ['BOM', kq.bom ? `Phiên bản v${kq.bom.ver}` : 'Chưa import', kq.bom ? `${fmtDate(kq.bom.at)} · ${kq.bom.by}` : 'Dùng chi tiết đang có của LSX'],
          ['Chi tiết', fmtNum(kq.tom_tat.chi_tiet), `${kq.tom_tat.kg ? `${fmtNum(kq.tom_tat.kg, 1)} kg` : 'chưa có khối lượng kg'}${kq.bom?.n_mua ? ` · ${fmtNum(kq.bom.n_mua)} dòng mua ngoài` : ''}`],
          ['Xong dự kiến', kq.kt ? fmtDate(kq.kt) : '—', ''],
          ['Dự phòng', kq.du == null ? '—' : kq.du < 0 ? `Thiếu ${fmtNum(-kq.du)} ngày` : `Dư ${fmtNum(kq.du)} ngày`, 'so với hạn giao (ngày làm việc)'],
        ].map(([n, v, p], i) => (
          <Card key={n} className="p-3">
            <div className="text-[10px] font-bold uppercase text-slate-500">{n}</div>
            <div className={cn('text-lg font-black', i === 3 && kq.du != null && kq.du < 0 ? 'text-rose-700' : i === 3 && kq.du === 0 ? 'text-amber-700' : 'text-slate-900')}>{v}</div>
            <div className="text-[11px] text-slate-600">{p}</div>
          </Card>
        ))}
      </div>

      {bomMoi && canhBao('cam', <><b>BOM v{kq.bom!.ver} mới hơn kế hoạch đã lưu (v{kq.bom_ver_kh}).</b> So với bản trước: thêm {vb('them')}, bớt {vb('bot')}, đổi số lượng {vb('doi_sl')}, đổi công đoạn {vb('doi_cd')}. Số dưới đây đã tính theo v{kq.bom!.ver}; kiểm tra rồi lưu lại.</>)}
      {kq.du != null && kq.du < 0 && canhBao('do', <><b>Vượt hạn giao: thiếu {fmtNum(-kq.du)} ngày làm việc.</b> Gợi ý: tăng ca, chia đợt giao, chuyển bớt sang nhà máy khác, thuê ngoài. Phần mềm không tự dời hạn giao.</>)}
      {hang.some((g) => g.kl?.tam) && canhBao('cam', <><b>Số tạm – chưa xác nhận:</b> năng suất {hang.filter((g) => g.kl?.tam).map((g) => `${g.ten} ${fmtNum(g.kl!.ns)} ${DV[g.kl!.dv]}/ngày`).join(' · ')}. <Link href="/danh-muc/mau-ke-hoach" className="underline font-bold">Xác nhận ở Mẫu kế hoạch giai đoạn</Link></>)}
      {kq.tai_con > 0 && canhBao('cam', `Còn ${kq.tai_con} LSX chưa kịp tính vào tải xưởng. Tải lại trang để tính tiếp.`)}
      {hang.some((g) => g.dai) && canhBao('do', <><b>Kiểm tra năng suất / đơn vị:</b> {hang.filter((g) => g.dai).map((g) => g.ten).join(', ')} kéo hơn 60 ngày làm việc.</>)}
      {quaTai.length > 0 && canhBao('do', <><b>Quá tải xưởng:</b> {quaTai.map((g) => `${g.ten} ${fmtNum((g.pt || 0) * 100, 0)}% năng lực`).join(' · ')}. Không còn chỗ trống trước hạn. Gợi ý: tăng ca, chia đợt, chuyển nhà máy, thuê ngoài.</>)}
      {kq.vat_tu.thieu > 0 && canhBao('cam', <><b>Thiếu {kq.vat_tu.thieu} loại vật tư.</b> {kq.vat_tu.ve ? `Nesting và Tạo phôi xếp sau ngày vật tư về ${fmtDate(kq.vat_tu.ve)}.` : ''} {kq.vat_tu.chua_ngay > 0 ? `${kq.vat_tu.chua_ngay} loại chưa có ngày về nên chưa tính được.` : ''}</>)}
      {thieuSo.length > 0 && canhBao('cam', thieuSo.map((g) => (g.gd === 8 ? `Hàn tính theo cụm vì ${g.kl!.thieu} chi tiết hàn thiếu chiều dài đường hàn.` : `Xử lý bề mặt tính theo lượt vì ${g.kl!.thieu} chi tiết thiếu diện tích.`)).join(' '))}
      {kq.tom_tat.chua_gd > 0 && canhBao('cam', `${kq.tom_tat.chua_gd} bước công đoạn chưa gán giai đoạn nên không tính vào kế hoạch.`)}
      {kq.thieu_tet.length > 0 && canhBao('cam', <>Khoảng lịch đi qua tháng có Tết {kq.thieu_tet.join(', ')} nhưng chưa nhập ngày nghỉ Tết. <Link href="/thiet-lap/lich-lam-viec" className="underline font-bold">Nhập ở Lịch làm việc</Link></>)}
      <ErrorBox message={err} />
      {msg && <div role="status" className="text-xs text-emerald-800 bg-emerald-50 border border-emerald-200 rounded-lg px-3 py-2">{msg}</div>}

      <Card className="overflow-hidden">
        <div className="overflow-x-auto">
          <table className="w-full">
            <thead>
              <tr>
                <th className={cn(th, 'sticky left-0 z-10')}>Giai đoạn</th>
                <th className={th}>Sơ bộ</th>
                {kq.goc && <th className={th} title="Bản được duyệt đầu tiên">KH gốc</th>}
                <th className={th}>Đề xuất từ</th>
                <th className={th}>Đến</th>
                <th className={cn(th, 'text-right')}>Số ngày</th>
                <th className={th} title="Ngày kết thúc đề xuất so với sơ bộ, tính theo ngày lịch">Lệch xong</th>
                <th className={th}>Khối lượng</th>
                <th className={cn(th, 'text-right')} title="Phần năng lực mỗi ngày: LSX này cộng các LSX khác của nhà máy đang cùng chạy">Năng lực</th>
              </tr>
            </thead>
            <tbody>
              {hang.map((g) => {
                const s = soBo.find((x) => x.gd === g.gd);
                const d = s?.kt && g.kt ? lech(s.kt, g.kt) : null;
                const cd = g.kl?.cd || [];
                const ct = g.tai_ds || [];
                const goc = kq.goc?.find((x) => x.gd === g.gd);
                const sua = kq.duoc_sua && g.nguon === 'KH' && !g.khong_can && g.ngay > 0;
                return (
                  <React.Fragment key={g.gd}>
                    <tr>
                      <td className={cn(td, 'whitespace-nowrap font-semibold sticky left-0 z-10 bg-white')}>
                        {cd.length || ct.length ? (
                          <button type="button" aria-expanded={!!mo[g.gd]} aria-label={`Công đoạn của ${g.ten}`} onClick={() => setMo((m) => ({ ...m, [g.gd]: !m[g.gd] }))} className="mr-1 align-middle text-slate-500 hover:text-blue-700">
                            {mo[g.gd] ? <ChevronDown className="w-3.5 h-3.5" /> : <ChevronRight className="w-3.5 h-3.5" />}
                          </button>
                        ) : (
                          <span className="inline-block w-[18px]" />
                        )}
                        <span aria-hidden="true" className="inline-block w-2.5 h-2.5 rounded-sm mr-1.5 align-middle" style={{ background: GD_MAU[g.gd] }} />
                        {g.gd}. {g.ten}
                        {g.nguon === 'THUC_TE' && <span className="ml-1.5"><StatusChip tone="xanh">Thực tế</StatusChip></span>}
                        {g.nguon === 'DA_QUA' && <span className="ml-1.5"><StatusChip tone="xam">Đã qua</StatusChip></span>}
                        {g.tay && <span className="ml-1.5"><StatusChip tone="cam">Sửa tay</StatusChip></span>}
                      </td>
                      <td className={cn(td, 'whitespace-nowrap text-slate-600')}>{g.khong_can ? 'Không cần' : khoang(s?.bd ?? null, s?.kt ?? null)}</td>
                      {kq.goc && <td className={cn(td, 'whitespace-nowrap text-slate-600')}>{khoang(goc?.bd ?? null, goc?.kt ?? null)}</td>}
                      <td className={cn(td, 'whitespace-nowrap')}>
                        {sua ? <input type="date" aria-label={`Ngày bắt đầu ${g.ten}`} value={g.bd || ''} onChange={(e) => suaNgay(g, 'bd_tay', e.target.value)} className={cn(inputCls, 'w-32 px-1.5', g.tay && 'border-amber-500')} /> : g.bd ? fmtDate(g.bd) : '—'}
                      </td>
                      <td className={cn(td, 'whitespace-nowrap')}>
                        {sua ? (
                          <span className="inline-flex items-center gap-1">
                            <input type="date" aria-label={`Ngày kết thúc ${g.ten}`} value={g.kt || ''} onChange={(e) => suaNgay(g, 'kt_tay', e.target.value)} className={cn(inputCls, 'w-32 px-1.5', g.tay && 'border-amber-500')} />
                            {g.tay && (
                              <button type="button" aria-label={`Bỏ sửa tay ${g.ten}`} title="Bỏ sửa tay" onClick={() => boTay(g.gd)} className="p-1 text-slate-500 hover:text-blue-700"><RotateCcw className="w-3.5 h-3.5" /></button>
                            )}
                          </span>
                        ) : g.kt ? fmtDate(g.kt) : '—'}
                      </td>
                      <td className={cn(td, 'text-right')}>{g.khong_can ? '—' : fmtNum(g.ngay)}</td>
                      <td className={cn(td, 'whitespace-nowrap font-bold', d == null || d === 0 ? 'text-slate-500' : d > 0 ? 'text-rose-700' : 'text-emerald-700')}>
                        {d == null ? '—' : d === 0 ? 'Không đổi' : d > 0 ? `Muộn hơn ${d}` : `Sớm hơn ${-d}`}
                      </td>
                      <td className={cn(td, 'whitespace-nowrap')}>
                        {g.kl ? (
                          <>
                            {fmtNum(g.kl.sl, 1)} {DV[g.kl.dv]}
                            {g.kl.kg ? <span className="text-slate-500"> · {fmtNum(g.kl.kg, 1)} kg</span> : null}
                            {g.kl.them > 0 && <span className="text-slate-500"> · +{g.kl.them} ngày mạ kẽm</span>}
                          </>
                        ) : g.chuan_bi ? <span className="text-slate-500">theo mẫu</span> : '—'}
                      </td>
                      <td className={cn(td, 'text-right whitespace-nowrap', g.qua_tai && 'text-rose-700 font-bold')}>{g.pt ? `${fmtNum(g.pt * 100, 0)}%` : '—'}</td>
                    </tr>
                    {mo[g.gd] &&
                      cd.map((c) => (
                        <tr key={c.stage} className="bg-slate-50/60">
                          <td className={cn(td, 'sticky left-0 z-10 bg-slate-50 pl-9 whitespace-nowrap text-slate-700')}>{c.stage}</td>
                          <td className={td} colSpan={kq.goc ? 4 : 3} />
                          <td className={cn(td, 'text-right text-slate-700')} title="Khối lượng ÷ năng suất của giai đoạn">{fmtNum(c.ngay)}</td>
                          <td className={td} />
                          <td className={cn(td, 'whitespace-nowrap text-slate-700')}>
                            {fmtNum(c.sl, 1)} {DV[g.kl!.dv]}
                            {c.kg ? <span className="text-slate-500"> · {fmtNum(c.kg, 1)} kg</span> : null}
                          </td>
                          <td className={td} />
                        </tr>
                      ))}
                    {mo[g.gd] && ct.length > 0 && (
                      <tr className="bg-slate-50/60">
                        <td className={cn(td, 'sticky left-0 z-10 bg-slate-50 pl-9 text-slate-700')}>Cùng tải</td>
                        <td className={cn(td, 'text-slate-700')} colSpan={kq.goc ? 9 : 8}>
                          {ct.map((t) => (
                            <span key={t.code} className="inline-block mr-3">{t.code} {fmtNum(t.tai * 100, 0)}%{!t.luu && <span className="text-slate-500"> (chưa lưu)</span>}</span>
                          ))}
                        </td>
                      </tr>
                    )}
                  </React.Fragment>
                );
              })}
            </tbody>
          </table>
        </div>
        <div className="px-3 py-2 text-[11px] text-slate-600 border-t border-slate-100">
          Số ngày = lớn hơn giữa tối thiểu và khối lượng ÷ năng suất (<Link href="/danh-muc/mau-ke-hoach" className="underline">chỉnh năng suất</Link>). Chuẩn bị theo mẫu dòng sản phẩm. Giai đoạn đã có tiến độ giữ ngày thực tế. Ngày sửa tay không bị tính đè.
        </div>
      </Card>
    </div>
  );
}
