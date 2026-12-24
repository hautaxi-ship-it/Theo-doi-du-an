'use client';

// Tạo LSX theo 3 nguồn, từng bước: Nguồn → Nội dung → Kế hoạch. Số LSX do máy chủ cấp khi lưu.
import React, { useEffect, useMemo, useState } from 'react';
import { ArrowDown, ArrowUp, Plus, Trash2 } from 'lucide-react';
import { DetailDrawer, StatusChip, usePhamVi } from '@/components/chung';
import { ErrorBox, Field, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { NhanPhapNhan, useAction } from '@/components/don-hang/common';
import { taiTepLsx } from '@/lib/dh-files';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import { DONG_SP, LOAI, NGUON } from './common';

interface PoChon {
  id: number;
  po_no: string;
  plant: string;
  project: string | null;
  chi_phap_nhan: boolean;
  customer: string;
  lines: { id: number; name: string; code: string | null; qty: number; unit: string; due: string; allocated: number }[] | null;
}
interface Dot {
  qty: string;
  start_date: string;
  due_date: string;
}
export interface KqTao {
  code?: string;
  de_xuat?: boolean;
}

const conLai = (l: { qty: number; allocated: number }) => Math.max(0, Number(l.qty) - Number(l.allocated));
const soHopLe = (v: string) => Number(v.replace(',', '.'));
const TRINH_TU = ['cắt', 'chấn', 'tiện', 'phay', 'gia công', 'mài', 'hàn', 'mạ', 'sơn', 'lắp', 'đóng kiện'];
const hangCd = (ten: string) => {
  const i = TRINH_TU.findIndex((k) => ten.toLowerCase().startsWith(k));
  return i < 0 ? TRINH_TU.length : i;
};

export function LsxForm({ poId, onClose, onDone }: { poId?: number; onClose: () => void; onDone: (r: KqTao) => void }) {
  const pv = usePhamVi();
  const [buoc, setBuoc] = useState(0);
  const [src, setSrc] = useState<'PO' | 'PHIEU' | 'BLD'>('PO');
  const [plant, setPlant] = useState<string>(pv.nm || pv.duoc[0] || '');
  const [line, setLine] = useState('');
  const [kind, setKind] = useState<'L' | 'M'>('L');
  const [ten, setTen] = useState('');
  const [note, setNote] = useState('');
  const [phieu, setPhieu] = useState({ req_no: '', req_approver: '', req_date: '', req_file: '' });
  const [purpose, setPurpose] = useState('');
  const [teps, setTeps] = useState<File[]>([]);
  const [dsPo, setDsPo] = useState<PoChon[] | null>(null);
  const [po, setPo] = useState<number | ''>(poId || '');
  const [chon, setChon] = useState<Record<number, string>>({});
  const [qty, setQty] = useState('');
  const [bd, setBd] = useState(() => new Date().toLocaleDateString('en-CA'));
  const [han, setHan] = useState('');
  const [dots, setDots] = useState<Dot[]>([]);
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
  const dongChon = useMemo(() => Object.entries(chon).map(([id, q]) => ({ line_id: Number(id), qty: soHopLe(q) })), [chon]);
  const tongChon = dongChon.reduce((s, x) => s + (x.qty || 0), 0);
  const hanPo = poDang?.lines?.filter((l) => chon[l.id] !== undefined).map((l) => l.due).sort()[0];
  const tongDot = dots.reduce((s, d) => s + (soHopLe(d.qty) || 0), 0);

  const loi1 = !plant
    ? 'Chọn nhà máy đầu mối'
    : !line
      ? 'Chọn dòng sản phẩm'
      : src === 'PO'
        ? !po
          ? 'Chọn PO khách hàng'
          : !dongChon.length
            ? 'Chọn ít nhất một hạng mục của PO'
            : dongChon.some((x) => !(x.qty > 0))
              ? 'Số lượng hạng mục phải lớn hơn 0'
              : null
        : src === 'PHIEU'
          ? !phieu.req_no || !phieu.req_approver || !phieu.req_date
            ? 'Nhập số phiếu, người duyệt bên BLĐ và ngày duyệt'
            : null
          : !purpose.trim()
            ? 'Ghi mục đích / phục vụ cho hạng mục gì'
            : null;

  const sangKeHoach = () => {
    if (!qty && tongChon) setQty(String(tongChon));
    if (!han && hanPo) setHan(hanPo);
    setBuoc(2);
  };

  const gui = () =>
    run(async () => {
      const r = await rpc<KqTao>('lsx_tao', {
        p: {
          src,
          plant,
          line,
          kind,
          order_name: ten,
          note,
          ...(src === 'PHIEU' ? phieu : {}),
          ...(src === 'BLD' ? { purpose } : {}),
          ...(src === 'PO' ? { lines: dongChon } : {}),
          ...(src === 'BLD'
            ? {}
            : {
                qty,
                start_date: bd,
                due_date: han,
                dots: dots.map((d) => ({ ...d, qty: String(soHopLe(d.qty)) })),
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
            <button type="button" className={btnPrimary} onClick={() => setBuoc(1)}>
              Tiếp tục
            </button>
          )}
          {buoc === 1 && src !== 'BLD' && (
            <button type="button" className={btnPrimary} disabled={!!loi1} title={loi1 || undefined} onClick={sangKeHoach}>
              Tiếp tục
            </button>
          )}
          {((buoc === 1 && src === 'BLD') || buoc === 2) && (
            <button type="button" className={btnPrimary} disabled={busy || !!loi1 || (src !== 'BLD' && (!qty || !han))} onClick={gui}>
              {src === 'BLD' ? 'Gửi đề xuất' : 'Tạo LSX (nháp)'}
            </button>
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
              aria-pressed={src === s}
              onClick={() => setSrc(s)}
              className={cn('block w-full text-left border rounded-xl p-3', src === s ? 'border-blue-600 ring-2 ring-blue-500/30 bg-blue-50' : 'border-slate-200 hover:border-blue-400')}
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
        </div>
      )}

      {buoc === 1 && (
        <>
          <div className="grid sm:grid-cols-3 gap-2">
            <Field label="Nhà máy đầu mối" required>
              <select
                className={inputCls}
                value={plant}
                onChange={(e) => {
                  setPlant(e.target.value);
                  setPo('');
                  setChon({});
                }}
              >
                {pv.duoc.map((p) => (
                  <option key={p}>{p}</option>
                ))}
              </select>
            </Field>
            <Field label="Dòng sản phẩm" required>
              <select className={inputCls} value={line} onChange={(e) => setLine(e.target.value)}>
                <option value="">Chọn…</option>
                {DONG_SP.map((p) => (
                  <option key={p}>{p}</option>
                ))}
              </select>
            </Field>
            <Field label="Loại lệnh" required>
              <select className={inputCls} value={kind} onChange={(e) => setKind(e.target.value as 'L' | 'M')}>
                <option value="L">{LOAI.L}</option>
                <option value="M">{LOAI.M}</option>
              </select>
            </Field>
          </div>
          <Field label="Tên đơn hàng / sản phẩm">
            <input className={inputCls} value={ten} onChange={(e) => setTen(e.target.value)} />
          </Field>

          {src === 'PO' && (
            <>
              <Field label="PO khách hàng" required hint={dsPo === null ? 'Đang tải danh sách PO…' : !dsPo.length ? 'Không có PO nào chọn được cho nhà máy này' : undefined}>
                <select
                  className={inputCls}
                  value={po}
                  onChange={(e) => {
                    setPo(e.target.value ? Number(e.target.value) : '');
                    setChon({});
                  }}
                >
                  <option value="">Chọn PO…</option>
                  {dsPo?.map((x) => (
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
              {poDang?.lines?.map((l) => {
                const co = chon[l.id] !== undefined;
                const con = conLai(l);
                return (
                  <label key={l.id} className={cn('flex flex-wrap items-center gap-2 border rounded-lg px-3 py-2', co ? 'border-blue-500' : 'border-slate-200', !con && 'bg-slate-50')}>
                    <input
                      type="checkbox"
                      checked={co}
                      disabled={!con && !co}
                      onChange={(e) =>
                        setChon((c) => {
                          const n = { ...c };
                          if (e.target.checked) n[l.id] = String(con);
                          else delete n[l.id];
                          return n;
                        })
                      }
                    />
                    <span className="flex-1 min-w-[160px] text-xs">
                      <b className="text-slate-800">{l.name}</b>
                      <span className="block text-[11px] text-slate-600">
                        PO {fmtNum(l.qty, 2)} {l.unit} · còn phân bổ {fmtNum(con, 2)} · giao {fmtDate(l.due)}
                      </span>
                    </span>
                    {co && (
                      <input className={cn(inputCls, 'w-24')} inputMode="decimal" aria-label={`Số lượng ${l.name}`} value={chon[l.id]} onChange={(e) => setChon((c) => ({ ...c, [l.id]: e.target.value }))} />
                    )}
                  </label>
                );
              })}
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
          <div className="grid sm:grid-cols-3 gap-2">
            <Field label="Số lượng LSX" required>
              <input className={inputCls} inputMode="decimal" value={qty} onChange={(e) => setQty(e.target.value)} />
            </Field>
            <Field label="Ngày bắt đầu">
              <input type="date" className={inputCls} value={bd} onChange={(e) => setBd(e.target.value)} />
            </Field>
            <Field label="Hạn hoàn thành" required hint={hanPo ? `Hạn giao PO: ${fmtDate(hanPo)}` : undefined}>
              <input type="date" className={inputCls} value={han} onChange={(e) => setHan(e.target.value)} />
            </Field>
          </div>
          {hanPo && han > hanPo && <div className="text-[11px] font-semibold text-rose-700">Hạn hoàn thành trễ hạn giao PO.</div>}

          <div className="text-xs font-bold text-slate-800 pt-1">Đợt sản xuất (không bắt buộc)</div>
          {dots.map((d, i) => (
            <div key={i} className="grid grid-cols-[70px_1fr_1fr_auto] gap-2 items-center">
              <input className={inputCls} inputMode="decimal" placeholder="SL" aria-label={`Số lượng đợt ${i + 1}`} value={d.qty} onChange={(e) => setDots((a) => a.map((x, j) => (j === i ? { ...x, qty: e.target.value } : x)))} />
              <input type="date" className={inputCls} aria-label={`Bắt đầu đợt ${i + 1}`} value={d.start_date} onChange={(e) => setDots((a) => a.map((x, j) => (j === i ? { ...x, start_date: e.target.value } : x)))} />
              <input type="date" className={inputCls} aria-label={`Hạn đợt ${i + 1}`} value={d.due_date} onChange={(e) => setDots((a) => a.map((x, j) => (j === i ? { ...x, due_date: e.target.value } : x)))} />
              <button type="button" className="p-1.5 text-slate-500 hover:text-rose-600" title="Bỏ đợt" onClick={() => setDots((a) => a.filter((_, j) => j !== i))}>
                <Trash2 className="w-4 h-4" />
              </button>
            </div>
          ))}
          <div className="flex items-center gap-3">
            <button type="button" className={btnSecondary} onClick={() => setDots((a) => [...a, { qty: String(Math.max(0, (soHopLe(qty) || 0) - tongDot) || ''), start_date: bd, due_date: han }])}>
              <Plus className="w-3.5 h-3.5" /> Thêm đợt
            </button>
            {dots.length > 0 && (
              <span className={cn('text-[11px] font-semibold', tongDot === soHopLe(qty) ? 'text-emerald-700' : 'text-rose-700')}>
                Tổng các đợt {fmtNum(tongDot, 2)} / {qty || '0'}
              </span>
            )}
          </div>

          <div className="text-xs font-bold text-slate-800 pt-1">Công đoạn theo thứ tự làm (tự lùi lịch từ hạn hoàn thành)</div>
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
