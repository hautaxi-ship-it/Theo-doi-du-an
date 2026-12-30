'use client';

// Tạo LSX theo 3 nguồn, từng bước: Nguồn → Nội dung → Kế hoạch. Số LSX do máy chủ cấp khi lưu.
import React, { useEffect, useMemo, useState } from 'react';
import { ArrowDown, ArrowUp, Trash2 } from 'lucide-react';
import { DetailDrawer, StatusChip, usePhamVi } from '@/components/chung';
import { ErrorBox, Field, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { NhanPhapNhan, useAction } from '@/components/don-hang/common';
import { taiTepLsx } from '@/lib/dh-files';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import { BuocLap, DONG_SP, LOAI, NGUON, NutLap, SlDong } from './common';
import { BangPhanBo, DongPb, HopVuot, LyDo, dongVuot } from './PhanBo';
import { DotNhap, DotSua, dotGui, hangCd, soHopLe } from './DotSua';
import { GomForm } from './gom';
import { LsxFForm } from './LsxF';

interface PoChon {
  id: number;
  po_no: string;
  plant: string;
  project: string | null;
  chi_phap_nhan: boolean;
  customer: string;
  lines: { id: number; name: string; code: string | null; qty: number; unit: string; due: string; sl: SlDong; line: string | null; sp_name: string | null }[] | null;
}
export interface KqTao {
  code?: string;
  de_xuat?: boolean;
}

export function LsxForm({ poId, onClose, onDone }: { poId?: number; onClose: () => void; onDone: (r: KqTao) => void }) {
  const pv = usePhamVi();
  const [buoc, setBuoc] = useState(0);
  const [gom, setGom] = useState<'PO' | 'DU_BAO' | null>(null); // lệnh tuần gom PO / theo dự báo: form riêng
  const [moGom, setMoGom] = useState(false);
  const [lenhF, setLenhF] = useState(false); // lệnh F: form riêng (chọn LSX gốc, chi tiết lỗi)
  const [moF, setMoF] = useState(false);
  const [src, setSrc] = useState<'PO' | 'PHIEU' | 'BLD'>('PO');
  const [plant, setPlant] = useState<string>(pv.nm || pv.duoc[0] || '');
  const [line, setLine] = useState('');
  const [khsp, setKhsp] = useState(''); // lọc theo "khách hàng · sản phẩm"
  const [kind, setKind] = useState<'L' | 'M'>('L');
  const [ten, setTen] = useState('');
  const [note, setNote] = useState('');
  const [phieu, setPhieu] = useState({ req_no: '', req_approver: '', req_date: '', req_file: '' });
  const [purpose, setPurpose] = useState('');
  const [teps, setTeps] = useState<File[]>([]);
  const [dsPo, setDsPo] = useState<PoChon[] | null>(null);
  const [po, setPo] = useState<number | ''>(poId || '');
  const [chon, setChon] = useState<Record<number, { qty: string; due: string }>>({});
  const [lyDo, setLyDo] = useState<LyDo>({ vuot_ly_do: '', vuot_ghi_chu: '' });
  const [tenSua, setTenSua] = useState(false); // đã tự gõ tên thì không điền đè
  const [lech, setLech] = useState(30);
  const [qty, setQty] = useState('');
  const [bd, setBd] = useState(() => new Date().toLocaleDateString('en-CA'));
  const [han, setHan] = useState('');
  const [dots, setDots] = useState<DotNhap[]>([]);
  const [cd, setCd] = useState<string[]>([]);
  const [dm, setDm] = useState<{ stages: { stage: string; plant: string | null }[]; std: { stage: string; line: string; hours_unit: number }[] } | null>(null);
  const { busy, error, setError, run } = useAction();

  useEffect(() => {
    if (src !== 'PO' || !plant) return;
    setDsPo(null);
    rpc<PoChon[]>('lsx_po_chon', { p_plant: plant })
      .then(setDsPo)
      .catch((e) => {
        setError((e as Error).message);
        setDsPo([]);
      });
  }, [src, plant, setError]);
  useEffect(() => {
    rpc<NonNullable<typeof dm>>('std_list')
      .then(setDm)
      .catch(() => setDm({ stages: [], std: [] }));
  }, []);
  useEffect(() => {
    rpc<{ lech_ngay: number }>('lsx_cfg_get')
      .then((r) => setLech(r.lech_ngay))
      .catch(() => undefined);
  }, []);
  // công đoạn đề xuất: công đoạn của nhà máy đầu mối có giờ chuẩn cho dòng sản phẩm, theo trình tự gia công thường gặp
  useEffect(() => {
    if (!dm || !line) return;
    const cuaNm = new Set(dm.stages.filter((s) => s.plant === plant).map((s) => s.stage));
    setCd(
      dm.std
        .filter((s) => s.line === line && s.hours_unit > 0 && cuaNm.has(s.stage))
        .map((s) => s.stage)
        .sort((a, b) => hangCd(a) - hangCd(b) || a.localeCompare(b, 'vi'))
    );
  }, [dm, line, plant]);

  const poDang = dsPo?.find((x) => x.id === po) || null;
  // hạng mục chưa có mã trong danh mục sản phẩm thì chưa rõ dòng: cho chọn ở mọi dòng (máy chủ chặn khi khác dòng)
  const hopDong = (l: { line: string | null }) => !line || !l.line || l.line === line;
  const spDs = useMemo(() => {
    const m = new Map<string, { nhan: string; line: string }>();
    dsPo?.forEach((p) => p.lines?.forEach((l) => l.line && l.code && m.set(`${p.customer}|${l.code.trim().toUpperCase()}`, { nhan: `${p.customer} · ${l.code.trim().toUpperCase()} · ${l.sp_name}`, line: l.line })));
    return Array.from(m.entries()).sort((a, b) => a[1].nhan.localeCompare(b[1].nhan, 'vi'));
  }, [dsPo]);
  const coSp = (p: PoChon, k: string) => p.lines?.some((l) => `${p.customer}|${(l.code || '').trim().toUpperCase()}` === k);
  const dsPoLoc = dsPo?.filter((p) => p.lines?.some(hopDong) && (!khsp || coSp(p, khsp)));
  const dongThay = (poDang?.lines || []).filter(hopDong);
  const dongPo = src === 'PO' ? dongThay.filter((l) => chon[l.id] !== undefined) : [];
  const dongTuChon = dongPo.find((l) => l.line)?.line || '';
  useEffect(() => {
    if (!line && dongTuChon) setLine(dongTuChon); // chọn sản phẩm trước thì tự điền dòng
  }, [line, dongTuChon]);
  const doiDong = (v: string) => {
    setLine(v);
    if (khsp && spDs.find(([k]) => k === khsp)?.[1].line !== v) setKhsp('');
    if (v && poDang && !poDang.lines?.some((l) => !l.line || l.line === v)) setPo('');
    if (v) setChon((c) => Object.fromEntries(Object.entries(c).filter(([id]) => poDang?.lines?.some((l) => l.id === Number(id) && (!l.line || l.line === v)))));
  };
  const hm = dongPo.map((l) => ({ line_id: l.id, name: l.name, unit: l.unit, qty: soHopLe(chon[l.id].qty) || 0 }));
  const hanSom = dongPo.map((l) => chon[l.id].due).filter(Boolean).sort()[0] || ''; // hạn LSX = hạn sớm nhất
  const nay = new Date().toLocaleDateString('en-CA');
  // cảnh báo (không chặn): hạn giao các hạng mục cách xa nhau, hạng mục đã quá hạn giao
  const hanGiao = dongPo.map((l) => l.due).sort();
  const cachNgay = hanGiao.length > 1 ? Math.round((Date.parse(hanGiao[hanGiao.length - 1]) - Date.parse(hanGiao[0])) / 86400000) : 0;
  const quaHan = dongPo.filter((l) => l.due < nay);
  const canhBaoHan = (cachNgay > lech || quaHan.length > 0 || (!!hanGiao[0] && bd > hanGiao[0])) && (
    <div role="alert" className="text-[11px] text-slate-700 bg-amber-50 border border-amber-200 rounded-lg px-3 py-2 space-y-0.5">
      {cachNgay > lech && (
        <div>
          Hạn giao các hạng mục cách nhau {cachNgay} ngày (quá {lech} ngày): nên tách thành nhiều LSX.
        </div>
      )}
      {!!hanGiao[0] && bd > hanGiao[0] && (
        <div className="font-semibold text-rose-700">
          Ngày bắt đầu sản xuất {fmtDate(bd)} sau hạn giao sớm nhất trong lệnh ({fmtDate(hanGiao[0])}).
        </div>
      )}
      {quaHan.map((l) => (
        <div key={l.id} className="font-semibold text-rose-700">
          “{l.name}” đã quá hạn giao ({fmtDate(l.due)}).
        </div>
      ))}
    </div>
  );

  const dsPb: DongPb[] = dongThay.map((l) => ({ line_id: l.id, name: l.name, unit: l.unit, po_no: poDang?.po_no, po_qty: l.qty, po_due: l.due, sl: l.sl }));

  const vuot = src === 'PO' ? dongVuot(dsPb, chon, kind) : [];
  // tên đơn hàng tự điền theo hạng mục
  const tenGoiY = dongPo.length > 3 ? `${dongPo.slice(0, 3).map((l) => l.name).join(', ')} và ${dongPo.length - 3} hạng mục khác` : dongPo.map((l) => l.name).join(', ');
  useEffect(() => {
    if (!tenSua && src === 'PO') setTen(tenGoiY);
  }, [tenGoiY, tenSua, src]);

  const loi1 = !plant
    ? 'Chọn nhà máy đầu mối'
    : !line
      ? 'Chọn dòng sản phẩm'
      : src === 'PO'
        ? !po
          ? 'Chọn PO khách hàng'
          : !hm.length
            ? 'Chọn ít nhất một hạng mục của PO'
            : hm.some((x) => !(x.qty > 0))
              ? 'Số lượng hạng mục phải lớn hơn 0'
              : dongPo.some((l) => !chon[l.id].due)
                ? 'Nhập hạn của từng hạng mục'
                : vuot.length > 0 && (!lyDo.vuot_ly_do || !lyDo.vuot_ghi_chu.trim())
                  ? 'Chọn lý do vượt SL đơn hàng và ghi chú'
                  : null
        : src === 'PHIEU'
          ? !phieu.req_no || !phieu.req_approver || !phieu.req_date
            ? 'Nhập số phiếu, người duyệt bên BLĐ và ngày duyệt'
            : null
          : !purpose.trim()
            ? 'Ghi mục đích / phục vụ cho hạng mục gì'
            : null;

  const theoHm = src === 'PO';

  const gui = (buocLuu: BuocLap) =>
    run(async () => {
      const r = await rpc<KqTao>('lsx_lap', {
        p_loai: 'THUONG',
        p_buoc: buocLuu,
        p: {
          src,
          plant,
          line,
          kind,
          order_name: ten,
          note,
          ...(src === 'PHIEU' ? phieu : {}),
          ...(src === 'BLD' ? { purpose } : {}),
          ...(theoHm ? { lines: hm.map((h) => ({ line_id: h.line_id, qty: h.qty, due: chon[h.line_id].due })) } : {}),
          ...(vuot.length ? lyDo : {}),
          ...(src === 'BLD'
            ? {}
            : {
                ...(theoHm ? {} : { qty, due_date: han }),
                start_date: bd,
                dots: dotGui(dots, hm),
                stages: cd,
              }),
        },
      });
      // LSX đã tạo rồi: tệp lỗi thì báo, không tạo lại
      if (src === 'PHIEU' && r.code) {
        const loi: string[] = [];
        for (const f of teps) await taiTepLsx(r.code, f).catch((e) => loi.push(`${f.name}: ${(e as Error).message}`));
        if (loi.length) window.alert(`Đã tạo ${r.code} nhưng chưa tải được tệp (thêm lại ở trang LSX):\n${loi.join('\n')}`);
      }
      onDone(r);
    });

  const BUOC = src === 'BLD' ? ['Nguồn', 'Nội dung đề xuất'] : ['Nguồn', 'Nội dung', 'Kế hoạch'];
  const themCd = (s: string) => s && setCd((a) => (a.includes(s) ? a : [...a, s]));
  const doiCho = (i: number, j: number) =>
    setCd((a) => {
      const b = [...a];
      [b[i], b[j]] = [b[j], b[i]];
      return b;
    });

  if (moF) return <LsxFForm onClose={onClose} onDone={(code) => onDone({ code })} />;
  if (gom && moGom) return <GomForm san={{ nguon: gom, plant }} onClose={onClose} onDone={onDone} />;

  return (
    <DetailDrawer
      title="Tạo lệnh sản xuất"
      subtitle={`Bước ${buoc + 1}/${BUOC.length}: ${BUOC[buoc]}`}
      onClose={onClose}
      footer={
        <>
          {buoc > 0 && (
            <button type="button" className={btnSecondary} onClick={() => setBuoc(buoc - 1)}>
              Quay lại
            </button>
          )}
          {buoc === 0 && (
            <button type="button" className={btnPrimary} onClick={() => (lenhF ? setMoF(true) : gom ? setMoGom(true) : setBuoc(1))}>
              Tiếp tục
            </button>
          )}
          {buoc === 1 && src !== 'BLD' && (
            <button type="button" className={btnPrimary} disabled={!!loi1} title={loi1 || undefined} onClick={() => setBuoc(2)}>
              Tiếp tục
            </button>
          )}
          {((buoc === 1 && src === 'BLD') || buoc === 2) && (
            <NutLap disabled={busy || !!loi1 || (src === 'PHIEU' && (!qty || !han))} onLap={gui} deXuat={src === 'BLD'} />
          )}
        </>
      }
    >
      <ErrorBox message={error} onClose={() => setError(null)} />

      {buoc === 0 && (
        <div className="space-y-2">
          {(['PO', 'PHIEU', 'BLD'] as const).map((s) => (
            <button
              key={s}
              type="button"
              aria-pressed={!gom && !lenhF && src === s}
              onClick={() => (setSrc(s), setGom(null), setLenhF(false))}
              className={cn('block w-full text-left border rounded-xl p-3', !gom && !lenhF && src === s ? 'border-blue-600 ring-2 ring-blue-500/30 bg-blue-50' : 'border-slate-200 hover:border-blue-400')}
            >
              <div className="text-xs font-bold text-slate-900">{NGUON[s]}</div>
              <div className="text-[11px] text-slate-600 mt-0.5">
                {s === 'PO'
                  ? 'Chọn PO đã nhập và hạng mục. Cấp số ngay khi tạo.'
                  : s === 'PHIEU'
                    ? 'Phiếu yêu cầu đã được BLĐ duyệt: số phiếu, người duyệt, ngày duyệt, link file. Cấp số ngay.'
                    : 'Lập đề xuất. TP kế hoạch nhà máy đầu mối duyệt thì mới cấp số và phát hành.'}
              </div>
            </button>
          ))}
          {(
            [
              ['PO', 'Gom PO theo kỳ', 'Nhiều PO nhỏ cùng khách, cùng sản phẩm, gom thành một lệnh theo tuần.'],
              ['DU_BAO', 'Theo dự báo', 'Lập lệnh tuần khi chưa đủ PO, số lượng lấy từ dự báo tháng chia tuần. Bắt buộc duyệt.'],
            ] as const
          ).map(([k, ten_, mo]) => (
            <button
              key={k + 'g'}
              type="button"
              aria-pressed={gom === k}
              onClick={() => (setGom(k), setLenhF(false))}
              className={cn('block w-full text-left border rounded-xl p-3', gom === k ? 'border-blue-600 ring-2 ring-blue-500/30 bg-blue-50' : 'border-slate-200 hover:border-blue-400')}
            >
              <div className="text-xs font-bold text-slate-900">{ten_}</div>
              <div className="text-[11px] text-slate-600 mt-0.5">{mo}</div>
            </button>
          ))}
          <button
            type="button"
            aria-pressed={lenhF}
            onClick={() => (setLenhF(true), setGom(null))}
            className={cn('block w-full text-left border rounded-xl p-3', lenhF ? 'border-blue-600 ring-2 ring-blue-500/30 bg-blue-50' : 'border-slate-200 hover:border-blue-400')}
          >
            <div className="text-xs font-bold text-slate-900">Lệnh F – làm lại hàng lỗi</div>
            <div className="text-[11px] text-slate-600 mt-0.5">Chọn LSX gốc và chi tiết lỗi. Cấp số, phát hành ngay.</div>
          </button>
        </div>
      )}

      {buoc === 1 && (
        <>
          <div className={cn('grid gap-2', src === 'PO' ? 'sm:grid-cols-2' : 'sm:grid-cols-3')}>
            <Field label="Nhà máy đầu mối" required>
              <select
                className={inputCls}
                value={plant}
                onChange={(e) => {
                  setPlant(e.target.value);
                  setPo('');
                  setKhsp('');
                  setChon({});
                }}
              >
                {pv.duoc.map((p) => (
                  <option key={p}>{p}</option>
                ))}
              </select>
            </Field>
            <Field label="Dòng sản phẩm" required>
              <select className={inputCls} value={line} onChange={(e) => doiDong(e.target.value)}>
                <option value="">Chọn…</option>
                {DONG_SP.map((p) => (
                  <option key={p}>{p}</option>
                ))}
              </select>
            </Field>
            {src === 'PO' && (
              <Field label="Khách hàng · Sản phẩm" hint="Lọc PO theo sản phẩm; chọn trước thì tự điền dòng">
                <select
                  className={inputCls}
                  value={khsp}
                  onChange={(e) => {
                    const v = e.target.value;
                    setKhsp(v);
                    const sp = spDs.find(([k]) => k === v)?.[1];
                    if (sp) doiDong(sp.line);
                    if (v && poDang && !coSp(poDang, v)) {
                      setPo('');
                      setChon({});
                    }
                  }}
                >
                  <option value="">Tất cả</option>
                  {spDs
                    .filter(([, x]) => !line || x.line === line)
                    .map(([k, x]) => (
                      <option key={k} value={k}>
                        {x.nhan}
                      </option>
                    ))}
                </select>
              </Field>
            )}
            <Field label="Loại lệnh" required>
              <select className={inputCls} value={kind} onChange={(e) => (e.target.value === 'F' ? setMoF(true) : setKind(e.target.value as 'L' | 'M'))}>
                <option value="L">{LOAI.L}</option>
                <option value="M">{LOAI.M}</option>
                <option value="F">{LOAI.F}</option>
              </select>
            </Field>
          </div>
          <Field label="Tên đơn hàng / sản phẩm">
            <input
              className={inputCls}
              value={ten}
              placeholder={src === 'PO' ? 'Tự điền theo hạng mục đã chọn' : undefined}
              onChange={(e) => {
                setTen(e.target.value);
                setTenSua(!!e.target.value);
              }}
            />
          </Field>

          {src === 'PO' && (
            <>
              <Field label="PO khách hàng" required hint={dsPo === null ? 'Đang tải danh sách PO…' : !dsPoLoc?.length ? 'Không có PO nào chọn được theo nhà máy / dòng / sản phẩm này' : undefined}>
                <select
                  className={inputCls}
                  value={po}
                  onChange={(e) => {
                    setPo(e.target.value ? Number(e.target.value) : '');
                    setChon({});
                  }}
                >
                  <option value="">Chọn PO…</option>
                  {dsPoLoc?.map((x) => (
                    <option key={x.id} value={x.id}>
                      {x.po_no} · {x.customer} · {x.plant}
                      {x.chi_phap_nhan ? ' (chỉ đứng pháp nhân)' : ''}
                    </option>
                  ))}
                </select>
              </Field>
              {poDang?.chi_phap_nhan && (
                <div className="text-[11px] text-slate-700 bg-amber-50 border border-amber-200 rounded-lg px-3 py-2 flex flex-wrap items-center gap-2">
                  <NhanPhapNhan /> LSX mang mã {plant}, hiện nhãn <StatusChip tone="cam">Chờ IO từ {poDang.plant}</StatusChip>
                </div>
              )}
              {poDang && <BangPhanBo ds={dsPb} chon={chon} set={setChon} kind={kind} coHan />}
              {poDang && kind !== 'L' && <div className="text-[11px] text-slate-600">Lệnh mẫu không trừ vào SL đơn hàng.</div>}
              <HopVuot ds={vuot} lyDo={lyDo} set={setLyDo} canLyDo />
              {canhBaoHan}
            </>
          )}

          {src === 'PHIEU' && (
            <div className="grid sm:grid-cols-2 gap-2">
              {(
                [
                  ['req_no', 'Số phiếu', 'text', true],
                  ['req_approver', 'Người duyệt bên BLĐ', 'text', true],
                  ['req_date', 'Ngày duyệt', 'date', true],
                  ['req_file', 'Link file phiếu', 'url', false],
                ] as const
              ).map(([k, l, t, b]) => (
                <Field key={k} label={l} required={b}>
                  <input type={t} className={inputCls} value={phieu[k]} onChange={(e) => setPhieu((s) => ({ ...s, [k]: e.target.value }))} />
                </Field>
              ))}
            </div>
          )}
          {src === 'PHIEU' && (
            <Field label="Tệp phiếu (PDF, JPG, PNG, XLSX, DOCX, tối đa 10 MB)" hint="Tải lên khi bấm Tạo LSX. Có thể vừa gửi tệp vừa nhập link.">
              <input type="file" multiple accept=".pdf,.jpg,.jpeg,.png,.xlsx,.docx" className="block w-full text-xs" onChange={(e) => setTeps(Array.from(e.target.files || []))} />
            </Field>
          )}

          {src === 'BLD' && (
            <Field label="Mục đích / phục vụ cho hạng mục gì" required hint="Ghi chú tự động: “Theo yêu cầu BLĐ”">
              <textarea className={inputCls} rows={3} value={purpose} onChange={(e) => setPurpose(e.target.value)} />
            </Field>
          )}
          <Field label="Ghi chú">
            <input className={inputCls} value={note} onChange={(e) => setNote(e.target.value)} />
          </Field>
          {loi1 && <div className="text-[11px] text-slate-600">Còn thiếu: {loi1}</div>}
        </>
      )}

      {buoc === 2 && (
        <>
          {theoHm ? (
            <>
              <ul className="border border-slate-200 rounded-lg divide-y divide-slate-100">
                {dongPo.map((l) => (
                  <li key={l.id} className="flex flex-wrap items-baseline justify-between gap-x-3 px-3 py-1.5 text-xs">
                    <b className="text-slate-800 min-w-0">{l.name}</b>
                    <span className={cn('whitespace-nowrap', chon[l.id].due > l.due ? 'text-rose-700 font-semibold' : 'text-slate-600')}>
                      {chon[l.id].qty} {l.unit} · hạn {fmtDate(chon[l.id].due)}
                      {chon[l.id].due > l.due && ' (trễ hạn giao PO)'}
                    </span>
                  </li>
                ))}
              </ul>
              {canhBaoHan}
              <div className="grid sm:grid-cols-2 gap-2">
                <Field label="Ngày bắt đầu">
                  <input type="date" className={inputCls} value={bd} onChange={(e) => setBd(e.target.value)} />
                </Field>
                <Field label="Hạn LSX" hint="Hạn sớm nhất của các hạng mục">
                  <input type="date" className={inputCls} value={hanSom} disabled />
                </Field>
              </div>
            </>
          ) : (
            <div className="grid sm:grid-cols-3 gap-2">
              <Field label="Số lượng LSX" required>
                <input className={inputCls} inputMode="decimal" value={qty} onChange={(e) => setQty(e.target.value)} />
              </Field>
              <Field label="Ngày bắt đầu">
                <input type="date" className={inputCls} value={bd} onChange={(e) => setBd(e.target.value)} />
              </Field>
              <Field label="Hạn hoàn thành" required>
                <input type="date" className={inputCls} value={han} onChange={(e) => setHan(e.target.value)} />
              </Field>
            </div>
          )}

          <DotSua dots={dots} set={setDots} hm={hm} tong={theoHm ? (hm[0]?.qty ?? 0) : soHopLe(qty) || 0} bd={bd} han={theoHm ? hanSom : han} />

          <div className="text-xs font-bold text-slate-800 pt-1">Công đoạn theo thứ tự làm (tự lùi lịch từ hạn của từng hạng mục)</div>
          {!cd.length && <div className="text-[11px] text-slate-600">Dòng {line} chưa có thời gian chuẩn: chọn công đoạn bên dưới, hoặc xếp lịch sau.</div>}
          <ol className="space-y-1">
            {cd.map((s, i) => (
              <li key={s} className="flex items-center gap-2 text-xs border border-slate-200 rounded-lg px-2 py-1">
                <span className="w-5 text-slate-500">{i + 1}.</span>
                <span className="flex-1">{s}</span>
                <button type="button" className="p-1 disabled:opacity-30" disabled={i === 0} title="Lên" onClick={() => doiCho(i, i - 1)}>
                  <ArrowUp className="w-3.5 h-3.5" />
                </button>
                <button type="button" className="p-1 disabled:opacity-30" disabled={i === cd.length - 1} title="Xuống" onClick={() => doiCho(i, i + 1)}>
                  <ArrowDown className="w-3.5 h-3.5" />
                </button>
                <button type="button" className="p-1 text-slate-500 hover:text-rose-600" title="Bỏ công đoạn" onClick={() => setCd((a) => a.filter((x) => x !== s))}>
                  <Trash2 className="w-3.5 h-3.5" />
                </button>
              </li>
            ))}
          </ol>
          <select className={inputCls} aria-label="Thêm công đoạn" value="" onChange={(e) => themCd(e.target.value)}>
            <option value="">+ Thêm công đoạn…</option>
            {dm?.stages
              .filter((s) => !cd.includes(s.stage))
              .map((s) => (
                <option key={s.stage} value={s.stage}>
                  {s.stage}
                </option>
              ))}
          </select>
        </>
      )}
    </DetailDrawer>
  );
}
