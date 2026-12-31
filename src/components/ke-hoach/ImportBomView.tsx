'use client';

// Import BOM chuẩn vào LSX (0055). Trình duyệt đọc file, máy chủ kiểm và ghi (bom_nhap).
// Sau này chuyển sang phân hệ Kỹ thuật: giữ nguyên lib/bom và các hàm bom_*.
import React, { useState } from 'react';
import Link from 'next/link';
import { ArrowLeft } from 'lucide-react';
import * as XLSX from 'xlsx';
import { DataTable, EmptyState, KpiStrip, PageHeader, PlantBadge, Skeleton, StatusChip } from '@/components/chung';
import { Card, ErrorBox, SuccessBox, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { fmtTime, useAction, useRpc } from '@/components/don-hang/common';
import { BomRead, BomSheet, bomSheets, dongNhap, ghepCot, readBomSheet } from '@/lib/bom/doc-bom';
import { rpc, supabase } from '@/lib/supabase';
import { useAuth } from '@/context/AuthContext';
import { cn } from '@/lib/utils';

interface Cot {
  cot: string;
  ten: string;
  plant: string | null;
  xuong: string | null;
  loai: string;
  ngung: boolean;
  stage: string | null;
  h_ten: string | null;
  h_nm: string | null;
  h_nhom: string | null;
}
interface DanhMuc {
  can_tao: boolean;
  diem: string[] | null;
  ds: Cot[];
}
type Muc = { item_no: string; part_code: string };
interface Diff {
  them: (Muc & { qty: number })[];
  bot: (Muc & { qty: number; da_quet: boolean })[];
  doi_sl: (Muc & { cu: number; moi: number })[];
  doi_cd: (Muc & { cu: string[]; moi: string[] })[];
}
interface Dong {
  row: number;
  item_no: string;
  part_code: string;
  part_name: string;
  steps: string[];
  mua: boolean;
  errors: string[];
  warns: string[];
}
interface KetQua {
  dong: Dong[];
  targets: (Diff & { lsx: string; line_id: number | null; sl: number | null; ver: number; n: number; errors: string[]; warns: string[] })[];
}
interface VatTu {
  vat_lieu: string;
  quy_cach: string;
  n: number;
  sl: number;
  kg: number | null;
  ton: number | null;
  ngay_ve: string | null;
  updated_name: string | null;
}
interface Ds {
  lsx: { code: string; plant: string; qty: number | null; status: string; order_name: string | null };
  duoc_import: boolean;
  lines: { line_id: number; name: string; code: string | null; qty: number }[];
  cung_po: { code: string; qty: number | null; order_name: string | null }[];
  n_chi_tiet: number;
  phien_ban: { id: number; ver: number; line_id: number | null; file_name: string | null; ver_issue: string | null; ver_rev: string | null; n: number; n_mua: number; diff: Diff; at: string; by: string | null }[];
  vat_tu: VatTu[];
}

/** Tên điểm quét gợi ý: "Công đoạn – Xưởng/Nhà máy" */
function goiY(c: Cot): string {
  const x = (c.xuong || '').toUpperCase();
  const nhom: [RegExp, string][] = [
    [/TẠO PHÔI/, 'Tạo phôi'], [/ĐỊNH HÌNH/, 'Định hình'], [/CẮT GỌT/, 'Cắt gọt'], [/THÙNG XE/, 'Thùng xe'], [/HÀN SMRM/, 'Hàn SMRM'],
    [/LINH KIỆN|LKCK/, 'LKCK'], [/MÂM XE/, 'Mâm xe'], [/BỀ MẶT/, 'Bề mặt'], [/TRONG NƯỚC/, 'SP trong nước'], [/XUẤT KHẨU|NƯỚC NGOÀI/, 'SP xuất khẩu'],
  ];
  const n = nhom.find(([re]) => re.test(x))?.[1];
  const nha = /TBDD|DÂN DỤNG/.test(x) ? 'TBDD' : /SMRM/.test(x) && n !== 'Hàn SMRM' ? 'SMRM' : c.plant || '';
  const don = nha === 'SMRM' ? 'SMRM' : [n, nha].filter(Boolean).join(' ');
  return `${c.ten.replace(/\s*\/\s*/g, '/').replace(/\s+/g, ' ').trim()} – ${don}`;
}

export function ImportBomView({ code }: { code: string }) {
  const ds = useRpc<Ds>('bom_ds', { p_code: code });
  const d = ds.data;
  return (
    <>
      <Link href={`/ke-hoach/lsx/${encodeURIComponent(code)}`} className="inline-flex items-center gap-1 text-xs font-semibold text-blue-700 hover:underline mb-2">
        <ArrowLeft className="w-3.5 h-3.5" /> {code}
      </Link>
      <PageHeader title="Import BOM" subtitle={d ? d.lsx.order_name || code : code} />
      <ErrorBox message={ds.error} onClose={() => ds.setError(null)} />
      {!d ? (
        ds.loading ? <Skeleton /> : <EmptyState text="Không có dữ liệu" />
      ) : (
        <>
          <div className="flex flex-wrap items-center gap-2 mb-3 text-xs text-slate-700">
            <PlantBadge plant={d.lsx.plant} />
            <span>
              SL lệnh <b>{d.lsx.qty != null ? fmtNum(d.lsx.qty, 2) : '—'}</b> · đang có <b>{d.n_chi_tiet}</b> chi tiết
            </span>
          </div>
          {d.duoc_import ? <NhapFile code={code} d={d} onDone={ds.reload} /> : <Card className="p-3 mb-3 text-xs text-slate-700">Bạn chỉ xem được: cần quyền “Import BOM vào LSX” (lệnh F và lệnh đã hủy không import).</Card>}
          <PhienBan d={d} />
          <VatTuBang code={code} d={d} onDone={ds.reload} />
        </>
      )}
    </>
  );
}

function NhapFile({ code, d, onDone }: { code: string; d: Ds; onDone: () => Promise<unknown> }) {
  const dm = useRpc<DanhMuc>('bom_cot');
  const act = useAction();
  const [ten, setTen] = useState('');
  const [sheets, setSheets] = useState<BomSheet[]>([]);
  const [bom, setBom] = useState<BomRead | null>(null);
  const [line, setLine] = useState('');
  const [them, setThem] = useState<string[]>([]);
  const [kq, setKq] = useState<KetQua | null>(null);
  const [ok, setOk] = useState<string | null>(null);

  const xoaKq = () => (setKq(null), setOk(null));
  const chonFile = (f: File | undefined) =>
    f &&
    act.run(async () => {
      xoaKq();
      setBom(null);
      const wb = XLSX.read(await f.arrayBuffer(), { type: 'array' });
      const all: BomSheet[] = wb.SheetNames.map((n, i) => ({
        name: n,
        aoa: XLSX.utils.sheet_to_json<unknown[]>(wb.Sheets[n], { header: 1, raw: true, defval: '', range: 'A1:' + XLSX.utils.encode_cell(XLSX.utils.decode_range(wb.Sheets[n]['!ref'] || 'A1').e) }),
        merges: wb.Sheets[n]['!merges'] || [],
        hidden: !!wb.Workbook?.Sheets?.[i]?.Hidden,
      }));
      const s = bomSheets(all);
      if (!s.length) throw new Error('Không thấy sheet đúng mẫu BOM chuẩn (tiêu đề "Mã số chi tiết", "SL/bộ", "SL/ĐH" ở hàng 4–7).');
      setTen(f.name);
      setSheets(s);
      setBom(readBomSheet(s[0]));
    });

  const cot = bom && dm.data ? ghepCot(bom, dm.data.ds) : null;
  const dung = new Set<string>();
  if (bom && cot) for (const r of bom.rows) for (const c of Object.keys(r.cells)) dung.add(cot.get(Number(c)) || '');
  const thieu = (dm.data?.ds || []).filter((c) => dung.has(c.cot) && !c.stage && !c.ngung && (c.loai === 'TRONG' || c.loai === 'GC_NGOAI' || c.loai === 'KHO'));
  const loiFile = bom?.issues.filter((i) => i.lv === 'e') || [];
  const targets = () => [{ lsx: code, line_id: line || null }, ...them.map((x) => ({ lsx: x, line_id: null }))];
  const goi = (mode: 'check' | 'write') =>
    act.run(async () => {
      if (!bom || !cot) return;
      const r = await rpc<KetQua>('bom_nhap', {
        p_targets: targets(),
        p_rows: dongNhap(bom, cot),
        p_meta: { file_name: ten, sheet: bom.sheet, ver_issue: bom.ver_issue, ver_rev: bom.ver_rev, order_name: bom.order_name },
        p_mode: mode,
      });
      if (mode === 'write') {
        setKq(null);
        setBom(null);
        setTen('');
        setOk(`Đã ghi BOM: ${r.targets.map((t) => `${t.lsx} v${t.ver} (${t.n} chi tiết)`).join(', ')}.`);
        await onDone();
      } else setKq(r);
    });

  const loiDong = kq?.dong.filter((x) => x.errors.length) || [];
  const canhDong = kq?.dong.filter((x) => x.warns.length) || [];
  const loiLenh = kq?.targets.flatMap((t) => t.errors.map((e) => `${t.lsx}: ${e}`)) || [];
  const dongCanhParser = bom?.issues.filter((i) => i.lv === 'w') || [];
  const duocGhi = !!kq && !loiDong.length && !loiLenh.length && !loiFile.length;

  return (
    <>
      <ErrorBox message={act.error || dm.error} onClose={() => (act.setError(null), dm.setError(null))} />
      <SuccessBox message={ok} onClose={() => setOk(null)} />
      <Card className="p-3 mb-3 space-y-2">
        <div className="text-xs text-slate-700">
          <b>Đơn vị trong file:</b> Diện tích sơn (cột FZ) và diện tích ED / Phốt phát / Xi mạ (cột GA) là m²/ĐH (đã nhân SL/ĐH), phần mềm chia SL/ĐH (cột AU) ra m²/CT. Chiều dài đường hàn (cột GB, nhập tay) là m/CT.
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <label className={cn(btnSecondary, 'cursor-pointer focus-within:ring-2 focus-within:ring-blue-500')}>
            Chọn file BOM (.xlsx)
            <input type="file" accept=".xlsx,.xlsm,.xls" className="sr-only" onChange={(e) => (chonFile(e.target.files?.[0]), (e.target.value = ''))} />
          </label>
          <FileMauBom />
          {ten && <span className="text-xs text-slate-800 break-all">{ten}</span>}
          {sheets.length > 1 && bom && (
            <select className={cn(inputCls, 'max-w-[220px]')} value={bom.sheet} aria-label="Sheet" onChange={(e) => (setBom(readBomSheet(sheets.find((s) => s.name === e.target.value)!)), xoaKq())}>
              {sheets.map((s) => (
                <option key={s.name}>{s.name}</option>
              ))}
            </select>
          )}
        </div>
        {d.lines.length > 1 && (
          <label className="block text-xs text-slate-800">
            <b>BOM của hạng mục</b>
            <select className={cn(inputCls, 'mt-1 max-w-md block')} value={line} onChange={(e) => (setLine(e.target.value), xoaKq())}>
              <option value="">Chọn hạng mục</option>
              {d.lines.map((l) => (
                <option key={l.line_id} value={l.line_id}>
                  {l.name} · SL {fmtNum(l.qty, 2)}
                </option>
              ))}
            </select>
          </label>
        )}
        {!!d.cung_po.length && (
          <div className="text-xs text-slate-800">
            <b>Dùng cùng BOM cho LSX khác của PO này</b>
            <div className="flex flex-wrap gap-x-4 gap-y-1 mt-1">
              {d.cung_po.map((x) => (
                <label key={x.code} className="inline-flex items-center gap-1.5">
                  <input type="checkbox" checked={them.includes(x.code)} onChange={(e) => (setThem(e.target.checked ? [...them, x.code] : them.filter((c) => c !== x.code)), xoaKq())} />
                  {x.code} {x.qty != null && `· SL ${fmtNum(x.qty, 2)}`}
                </label>
              ))}
            </div>
          </div>
        )}
        {bom && !bom.ok && <div className="text-xs font-semibold text-rose-700">{bom.err}</div>}
        {bom?.ok && (
          <div className="flex flex-wrap items-center gap-3">
            <span className="text-xs text-slate-700">
              Đọc được <b>{bom.rows.length}</b> dòng chi tiết từ sheet “{bom.sheet}”{bom.ver_issue && ` · ban hành ${bom.ver_issue}`}
              {bom.ver_rev && ` · sửa đổi ${bom.ver_rev}`}
            </span>
            <button type="button" className={btnPrimary} disabled={act.busy || !cot || !bom.rows.length || (d.lines.length > 1 && !line)} onClick={() => goi('check')}>
              Kiểm tra
            </button>
          </div>
        )}
      </Card>

      {bom?.ok && !!thieu.length && dm.data && (
        <Card className="p-3 mb-3">
          <b className="text-xs text-slate-900">Chưa có điểm quét ({thieu.length} cột file này dùng tới)</b>
          <p className="text-xs text-slate-600 mb-2">
            {dm.data.can_tao ? 'Giữ tên gợi ý để tạo điểm quét mới, hoặc chọn một điểm đã có.' : 'Cần người có quyền “Công đoạn BOM · Sửa” tạo hoặc nối điểm quét.'}
          </p>
          <datalist id="diem-quet">
            {(dm.data.diem || []).map((s) => (
              <option key={s} value={s} />
            ))}
          </datalist>
          <ul className="space-y-1.5">
            {thieu.map((c) => (
              <DiemTao key={c.cot} c={c} duoc={dm.data!.can_tao} onDone={async () => (xoaKq(), await dm.reload())} />
            ))}
          </ul>
        </Card>
      )}

      {!!loiFile.length && (
        <Card className="p-3 mb-3 text-xs text-rose-700 font-semibold">
          {loiFile.map((i) => (
            <div key={i.m}>{i.m}</div>
          ))}
        </Card>
      )}

      {kq && (
        <>
          <KpiStrip
            items={[
              { id: 'n', label: 'Chi tiết sẽ tạo', value: kq.targets[0]?.n || 0 },
              { id: 'mua', label: 'Mua ngoài / khách cấp', value: kq.dong.filter((x) => x.mua).length },
              { id: 'loi', label: 'Dòng lỗi', value: loiDong.length, tone: loiDong.length ? 'do' : undefined },
              { id: 'canh', label: 'Cảnh báo', value: canhDong.length + dongCanhParser.length, tone: canhDong.length + dongCanhParser.length ? 'cam' : undefined },
            ]}
          />
          {!!loiDong.length && (
            <Card className="p-3 mb-3">
              <b className="text-xs text-rose-700">Lỗi theo dòng Excel — sửa file rồi chọn lại</b>
              <DataTable<Dong>
                id="bom-loi"
                rows={loiDong}
                rowKey={(r) => r.row}
                exportName={`Loi-BOM-${code}`}
                columns={[
                  { id: 'row', label: 'Dòng', align: 'right', value: (r) => r.row, cell: (r) => r.row },
                  { id: 'muc', label: 'Mục', value: (r) => r.item_no, cell: (r) => r.item_no || '—' },
                  { id: 'ma', label: 'Mã chi tiết', value: (r) => r.part_code, cell: (r) => r.part_code || '—' },
                  { id: 'loi', label: 'Lỗi', value: (r) => r.errors.join('; '), cell: (r) => <span className="text-rose-700">{r.errors.join('; ')}</span> },
                ]}
              />
            </Card>
          )}
          {!!(canhDong.length || dongCanhParser.length) && (
            <details className="mb-3 text-xs">
              <summary className="cursor-pointer font-semibold text-slate-800">Xem cảnh báo (vẫn ghi được)</summary>
              <ul className="mt-1 space-y-0.5 text-slate-700 max-h-60 overflow-y-auto">
                {dongCanhParser.map((i, k) => (
                  <li key={`p${k}`}>
                    {i.row != null && `Dòng ${i.row}: `}
                    {i.m}
                  </li>
                ))}
                {canhDong.map((x) => (
                  <li key={x.row}>
                    Dòng {x.row}: {x.warns.join('; ')}
                  </li>
                ))}
              </ul>
            </details>
          )}
          {kq.targets.map((t) => (
            <Card key={t.lsx} className="p-3 mb-3 text-xs">
              <b className="text-slate-900">
                {t.lsx} · phiên bản v{t.ver}
              </b>
              {t.errors.map((e) => (
                <div key={e} className="text-rose-700 font-semibold">
                  {e}
                </div>
              ))}
              {t.warns.map((w) => (
                <div key={w} className="text-slate-800 bg-amber-50 border border-amber-300 rounded px-2 py-1 mt-1">
                  {w}
                </div>
              ))}
              <ThayDoi d={t} />
            </Card>
          ))}
          <div className="flex justify-end mb-4">
            <button
              type="button"
              className={btnPrimary}
              disabled={!duocGhi || act.busy}
              onClick={() => window.confirm(`Ghi BOM vào ${kq.targets.map((t) => t.lsx).join(', ')}?`) && goi('write')}
            >
              Ghi vào LSX
            </button>
          </div>
        </>
      )}
    </>
  );
}

function DiemTao({ c, duoc, onDone }: { c: Cot; duoc: boolean; onDone: () => Promise<unknown> }) {
  const [v, setV] = useState(() => goiY(c));
  const act = useAction();
  return (
    <li className="flex flex-wrap items-center gap-2 text-xs">
      <span className="min-w-[190px] text-slate-800">
        <b>{c.cot}</b> {c.ten} <StatusChip tone="cam">Chưa có điểm quét</StatusChip>
      </span>
      {duoc && (
        <>
          <input className={cn(inputCls, 'max-w-sm flex-1 min-w-[200px]')} list="diem-quet" value={v} onChange={(e) => setV(e.target.value)} aria-label={`Điểm quét cho cột ${c.cot}`} />
          <button
            type="button"
            className={btnSecondary}
            disabled={act.busy || !v.trim()}
            onClick={() => act.run(() => rpc('bom_diem_tao', { p_cot: c.cot, p_stage: v })).then((ok) => void (ok && onDone()))}
          >
            Tạo / nối
          </button>
        </>
      )}
      {act.error && <span className="text-rose-700 font-semibold">{act.error}</span>}
    </li>
  );
}

function ThayDoi({ d }: { d: Diff }) {
  const nhom: [string, string[]][] = [
    ['Thêm', d.them.map((x) => `${x.item_no} ${x.part_code} (SL ${fmtNum(x.qty, 2)})`)],
    ['Bớt', d.bot.map((x) => `${x.item_no} ${x.part_code}${x.da_quet ? ' — đã quét' : ''}`)],
    ['Đổi SL', d.doi_sl.map((x) => `${x.item_no} ${x.part_code}: ${fmtNum(x.cu, 2)} → ${fmtNum(x.moi, 2)}`)],
    ['Đổi công đoạn', d.doi_cd.map((x) => `${x.item_no} ${x.part_code}: ${x.cu.join(' › ')} → ${x.moi.join(' › ')}`)],
  ];
  if (nhom.every(([, a]) => !a.length)) return <div className="mt-1 text-slate-600">Không thay đổi chi tiết nào.</div>;
  return (
    <div className="mt-1 space-y-1">
      {nhom
        .filter(([, a]) => a.length)
        .map(([ten, a]) => (
          <details key={ten}>
            <summary className="cursor-pointer text-slate-800">
              {ten}: <b>{a.length}</b>
            </summary>
            <ul className="pl-4 text-slate-700 max-h-48 overflow-y-auto">
              {a.map((x) => (
                <li key={x} className="break-words">
                  {x}
                </li>
              ))}
            </ul>
          </details>
        ))}
    </div>
  );
}

function PhienBan({ d }: { d: Ds }) {
  return (
    <Card className="p-3 mb-3">
      <b className="text-xs text-slate-900">Phiên bản BOM</b>
      {!d.phien_ban.length && <div className="text-xs text-slate-600 mt-1">Chưa import BOM nào cho lệnh này.</div>}
      {d.phien_ban.map((p) => (
        <div key={p.id} className="text-xs border-t border-slate-100 mt-2 pt-2">
          <b>v{p.ver}</b> · {p.by || '—'} · {fmtTime(p.at)} · {p.n} chi tiết{p.n_mua > 0 && `, ${p.n_mua} dòng mua ngoài`}
          {p.line_id != null && ` · ${d.lines.find((l) => l.line_id === p.line_id)?.name || 'hạng mục đã gỡ'}`}
          <div className="text-slate-600 break-all">{p.file_name}</div>
          <ThayDoi d={p.diff} />
        </div>
      ))}
    </Card>
  );
}

function VatTuBang({ code, d, onDone }: { code: string; d: Ds; onDone: () => Promise<unknown> }) {
  const act = useAction();
  const luu = (v: VatTu, ton: string, ngay: string) => {
    const so = ton.trim() === '' ? null : Number(ton.replace(',', '.'));
    if (so != null && !(so >= 0)) return act.setError('Tồn kho phải là số không âm');
    if (so === v.ton && (ngay || null) === v.ngay_ve) return;
    act.run(() => rpc('bom_vt_put', { p_code: code, p_vat_lieu: v.vat_lieu, p_quy_cach: v.quy_cach, p_ton: so, p_ngay_ve: ngay || null })).then((ok) => void (ok && onDone()));
  };
  const thieu = (v: VatTu) => (v.kg == null ? null : Math.max(v.kg - (v.ton || 0), 0));
  return (
    <Card className="p-3">
      <b className="text-xs text-slate-900">Cân đối vật tư (giai đoạn 2) — nhập tồn kho tay đến khi có phân hệ Kho</b>
      <ErrorBox message={act.error} onClose={() => act.setError(null)} />
      <DataTable<VatTu>
        id="bom-vat-tu"
        rows={d.vat_tu}
        rowKey={(r) => `${r.vat_lieu}|${r.quy_cach}`}
        exportName={`Can-doi-vat-tu-${code}`}
        plantOf={() => d.lsx.plant}
        empty="Chưa có vật liệu từ BOM"
        columns={[
          { id: 'vl', label: 'Vật liệu', value: (r) => r.vat_lieu, cell: (r) => <b>{r.vat_lieu}</b> },
          { id: 'qc', label: 'Quy cách', value: (r) => r.quy_cach, cell: (r) => r.quy_cach || '—' },
          { id: 'sl', label: 'SL chi tiết', align: 'right', value: (r) => r.sl, cell: (r) => fmtNum(r.sl, 2) },
          { id: 'kg', label: 'Cần (kg)', align: 'right', value: (r) => r.kg, cell: (r) => (r.kg == null ? '—' : fmtNum(r.kg, 2)) },
          {
            id: 'ton',
            label: 'Tồn kho (kg)',
            align: 'right',
            value: (r) => r.ton,
            cell: (r) =>
              d.duoc_import ? (
                <input key={`t${r.ton}`} className={cn(inputCls, 'w-24 text-right')} defaultValue={r.ton ?? ''} inputMode="decimal" aria-label={`Tồn kho ${r.vat_lieu}`} onBlur={(e) => luu(r, e.target.value, r.ngay_ve || '')} />
              ) : r.ton == null ? (
                '—'
              ) : (
                fmtNum(r.ton, 2)
              ),
          },
          {
            id: 'thieu',
            label: 'Tình trạng',
            value: (r) => (thieu(r) == null ? 'Chưa có KL' : thieu(r) ? `Thiếu ${thieu(r)}` : 'Đủ'),
            cell: (r) => (thieu(r) == null ? <StatusChip tone="xam">Chưa có khối lượng</StatusChip> : thieu(r) ? <StatusChip tone="cam">Thiếu {fmtNum(thieu(r)!, 2)} kg</StatusChip> : <StatusChip tone="xanh">Đủ</StatusChip>),
          },
          {
            id: 've',
            label: 'Dự kiến về',
            value: (r) => r.ngay_ve,
            cell: (r) =>
              d.duoc_import ? (
                <input key={`n${r.ngay_ve}`} type="date" className={cn(inputCls, 'w-36')} defaultValue={r.ngay_ve || ''} aria-label={`Ngày về ${r.vat_lieu}`} onBlur={(e) => luu(r, r.ton == null ? '' : String(r.ton), e.target.value)} />
              ) : r.ngay_ve ? (
                fmtDate(r.ngay_ve)
              ) : (
                '—'
              ),
          },
        ]}
      />
    </Card>
  );
}

const MAU = 'mau/BOM_CHUAN.xlsx';
/** File mẫu chuẩn nằm trong kho tệp riêng tư (không đưa vào mã nguồn); quản trị viên tải bản mới lên tại đây */
function FileMauBom() {
  const { isAdmin } = useAuth();
  const [busy, setBusy] = useState(false);
  const [bao, setBao] = useState<{ loi: boolean; text: string } | null>(null);
  const chay = async (f: () => Promise<string>) => {
    setBusy(true);
    setBao(null);
    try {
      const text = await f();
      if (text) setBao({ loi: false, text });
    } catch (e) {
      setBao({ loi: true, text: (e as Error).message });
    } finally {
      setBusy(false);
    }
  };
  const tai = () =>
    chay(async () => {
      const { data, error } = await supabase!.storage.from('dh').download(MAU);
      if (error || !data) throw new Error('Chưa có file mẫu trên máy chủ. Quản trị viên cần tải file mẫu lên trước.');
      const a = document.createElement('a');
      a.href = URL.createObjectURL(data);
      a.download = 'BOM_CHUAN.xlsx';
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 1000);
      return '';
    });
  const len = (f?: File) =>
    f &&
    chay(async () => {
      const { error } = await supabase!.storage.from('dh').upload(MAU, new File([f], 'BOM_CHUAN.xlsx', { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' }), { upsert: true });
      if (error) throw new Error(`Không tải file mẫu lên được: ${error.message}`);
      return 'Đã cập nhật file mẫu.';
    });
  return (
    <>
      <button type="button" className={btnSecondary} disabled={busy} onClick={() => void tai()}>Tải file mẫu BOM</button>
      {isAdmin && (
        <label className={cn(btnSecondary, 'cursor-pointer focus-within:ring-2 focus-within:ring-blue-500')}>
          Cập nhật file mẫu
          <input type="file" accept=".xlsx" aria-label="File mẫu BOM mới" disabled={busy} className="sr-only" onChange={(e) => (void len(e.target.files?.[0]), (e.target.value = ''))} />
        </label>
      )}
      {bao && <span role={bao.loi ? 'alert' : 'status'} className={cn('text-xs', bao.loi ? 'text-rose-700' : 'text-emerald-700')}>{bao.text}</span>}
    </>
  );
}
