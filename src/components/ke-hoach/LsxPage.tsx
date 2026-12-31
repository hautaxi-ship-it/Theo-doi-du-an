'use client';

// Trang chi tiết LSX: thông tin, hạng mục PO, đợt, lịch công đoạn, tiến độ, IO, nhật ký; duyệt và đề nghị thay đổi.
import React, { useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { ArrowLeft, Trash2 } from 'lucide-react';
import { ApprovalStepper, Card, EmptyState, PlantBadge, ProgressBar, Skeleton, StatusChip, Step, Tabs, WarningChip } from '@/components/chung';
import { ErrorBox, Field, Modal, PageHeader, btnDanger, btnPrimary, btnSecondary, fmtDate, fmtNum, inputCls } from '@/components/common/ui';
import { fmtTime, td, th, useAction, useRpc } from '@/components/don-hang/common';
import { useAuth } from '@/context/AuthContext';
import { KhSoBoTab } from './KhSoBo';
import { moTep, taiTepLsx, xoaTepLsx } from '@/lib/dh-files';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import { CanhBao, DN, DN_TT, HangMuc, HopLyDo, LOAI, LoaiDn, Lsx, DeNghi, NGUON, TtChip, slLsx, NhanVuot, SlDong, lyDoVuot, chuVuot, NutLap, BuocLap } from './common';
import { BangPhanBo, DongPb, HopVuot, LyDo, dongVuot } from './PhanBo';
import { DotNhap, DotSua, dotGui } from './DotSua';
import { KhoiF, LsxFForm } from './LsxF';
import { CanTienDo } from './CanTienDo';
import { DaiKhoa, GomCt, PoTrongLenh, SuaGom, congNgay } from './gom';

type Line = HangMuc & { po_no: string; sl: SlDong };
interface Dot {
  no: number;
  qty: number | null;
  start_date: string;
  due_date: string;
  lines: { line_id: number; qty: number }[];
}
interface Cd {
  line_id: number;
  stage: string;
  start_date: string;
  end_date: string;
  manual: boolean;
  plant: string | null;
  workshop: string | null;
  pct: number;
}
interface ChiTiet {
  lsx: Lsx;
  lines: Line[];
  dots: Dot[];
  stages: Cd[];
  goi_y: string[];
  items: { po_line_id: number | null; item_no: string; part_code: string; part_name: string; qty_required: number; qty_per_product: number | null; steps: string[] }[];
  de_nghi: DeNghi[];
  log: { action: string; detail: string | null; by_name: string; at: string }[];
  lien_quan: { code: string; kind: string; status: string }[];
  quyen: { tao: boolean; dieu_do: boolean };
  files: { id: number; path: string; name: string; size: number; at: string; by_name: string; xoa: boolean }[];
  them_file: boolean;
}
type Tab = 'tt' | 'po' | 'dot' | 'kh' | 'lich' | 'td' | 'io' | 'nk';

function buoc(x: Lsx): Step[] {
  const trinh = x.duyet !== 'NHAP';
  const sx: Step[] = [
    { label: 'Sản xuất', state: x.tt === 'HOAN_THANH' ? 'xong' : x.tt === 'DANG_SX' ? 'dang' : x.tt === 'DUNG' || x.tt === 'HUY' ? 'tu_choi' : 'cho', who: x.tt === 'DUNG' ? 'Đang dừng' : x.tt === 'HUY' ? 'Đã hủy' : null },
    { label: 'Hoàn thành', state: x.tt === 'HOAN_THANH' ? 'xong' : 'cho' },
  ];
  // lệnh F cấp số và phát hành ngay: không có bước nháp / duyệt
  if (x.kind === 'F')
    return [{ label: 'Lập', state: 'xong', who: x.created_name, at: x.created_at }, { label: 'Phát hành ngay', state: 'xong', at: x.approved_at }, ...sx];
  return [
    { label: 'Lập (nháp)', state: trinh ? 'xong' : x.reject_reason ? 'tu_choi' : 'dang', who: x.created_name, at: x.created_at },
    { label: 'TP kế hoạch duyệt', state: x.duyet === 'PHAT_HANH' ? 'xong' : x.duyet === 'CHO_DUYET' ? 'dang' : 'cho', who: x.approved_name ? `Duyệt bởi ${x.approved_name}` : null, at: x.approved_at },
    ...sx,
  ];
}

export function LsxPage({ code }: { code: string }) {
  const router = useRouter();
  const { can } = useAuth();
  const { data, error, loading, reload, setError } = useRpc<ChiTiet>('lsx_chi_tiet', { p_code: code });
  const [tab, setTab] = useState<Tab>(() => (typeof window !== 'undefined' && new URLSearchParams(window.location.search).get('tab') === 'kh' ? 'kh' : 'tt'));
  const [hop, setHop] = useState<'DUNG' | 'TIEP_TUC' | 'HUY' | 'TU_CHOI' | null>(null);
  const [sua, setSua] = useState(false);
  const [chuyen, setChuyen] = useState(false);
  const [lapF, setLapF] = useState(false);
  const act = useAction();
  const x = data?.lsx;
  const gom = useRpc<GomCt>(x?.gom ? 'lsx_gom_chi_tiet' : null, { p_code: code });
  const canhBaoMay = useRpc<string[]>('lsx_canh_bao', { p_code: code });
  const taiLai = async () => {
    await reload();
    await canhBaoMay.reload();
    if (x?.gom) await gom.reload();
  };

  const goi = (fn: string, args: Record<string, unknown>) => act.run(() => rpc(fn, args)).then(async (ok) => void (ok && (await taiLai())));

  if (!x)
    return (
      <>
        <ErrorBox message={error} onClose={() => setError(null)} />
        {loading ? <Skeleton /> : <EmptyState text="Không có dữ liệu" />}
      </>
    );

  const dong = x.status === 'HUY' || x.tt === 'HOAN_THANH';
  const choDn = data.de_nghi.filter((d) => d.status === 'CHO_DUYET');
  const coTao = can('lsx.tao');
  const suaDuoc = !dong && (x.duyet === 'NHAP' ? coTao : x.duyet === 'PHAT_HANH' && can('lsx.dieu_do'));

  return (
    <>
      <Link href="/ke-hoach/lsx" className="inline-flex items-center gap-1 text-xs font-semibold text-blue-700 hover:underline mb-2">
        <ArrowLeft className="w-3.5 h-3.5" /> Lệnh sản xuất
      </Link>
      <PageHeader
        title={x.code}
        subtitle={x.order_name || NGUON[x.src]}
        actions={
          <>
            {x.kind !== 'F' && x.status !== 'HUY' && (
              <Link href={`/ke-hoach/lsx/${encodeURIComponent(x.code)}/bom`} className={btnSecondary}>
                Import BOM
              </Link>
            )}
            {suaDuoc && (
              <button type="button" className={btnSecondary} onClick={() => setSua(true)}>
                Sửa kế hoạch
              </button>
            )}
            {x.duyet === 'NHAP' && x.status === 'DANG_CHAY' && coTao && (
              <button type="button" className={btnPrimary} disabled={act.busy} onClick={() => goi('lsx_trinh', { p_code: x.code })}>
                Trình duyệt
              </button>
            )}
            {x.can_duyet && (
              <>
                <button type="button" className={btnPrimary} disabled={act.busy} onClick={() => goi('lsx_duyet', { p_code: x.code, p_ok: true })}>
                  Duyệt phát hành
                </button>
                <button type="button" className={btnSecondary} onClick={() => setHop('TU_CHOI')}>
                  Từ chối
                </button>
              </>
            )}
            {x.can_sx_truoc && (
              <button
                type="button"
                className={btnSecondary}
                disabled={act.busy}
                title="Cho quét tiến độ khi LSX chưa phát hành"
                onClick={() => {
                  if (window.confirm(x.sx_truoc ? `Bỏ cho phép sản xuất trước với ${x.code}?` : `Cho phép sản xuất trước ${x.code}? Xưởng quét được tiến độ dù LSX chưa phát hành.`))
                    goi('lsx_sx_truoc', { p_code: x.code, p_on: !x.sx_truoc });
                }}
              >
                {x.sx_truoc ? 'Bỏ sản xuất trước' : 'Cho phép sản xuất trước'}
              </button>
            )}
            {x.kind !== 'F' && x.duyet === 'PHAT_HANH' && x.status === 'DANG_CHAY' && coTao && (
              <button type="button" className={btnSecondary} onClick={() => setLapF(true)}>
                Lập lệnh làm lại (F)
              </button>
            )}
            {x.kind === 'M' && !x.co_l && x.status !== 'HUY' && coTao && (
              <button type="button" className={btnSecondary} onClick={() => setChuyen(true)}>
                Chuyển thành lệnh L
              </button>
            )}
            {coTao && x.status === 'DANG_CHAY' && !dong && (
              <button type="button" className={btnSecondary} onClick={() => setHop('DUNG')}>
                Đề nghị dừng
              </button>
            )}
            {coTao && x.status === 'TAM_DUNG' && (
              <button type="button" className={btnPrimary} onClick={() => setHop('TIEP_TUC')}>
                Đề nghị tiếp tục
              </button>
            )}
            {coTao && x.status !== 'HUY' && x.tt !== 'HOAN_THANH' && (
              <button type="button" className={btnDanger} onClick={() => setHop('HUY')}>
                Đề nghị hủy
              </button>
            )}
          </>
        }
      />
      <ErrorBox message={act.error || error} onClose={() => (act.setError(null), setError(null))} />

      <Card className="p-3 mb-3">
        <div className="flex flex-wrap items-center gap-2 mb-3">
          <PlantBadge plant={x.plant} />
          <TtChip tt={x.tt} />
          <CanhBao x={x} />
          <NhanVuot x={x} />
          {x.cho_io && <StatusChip tone="cam">Chờ IO từ {x.cho_io}</StatusChip>}
          {x.sx_truoc && x.duyet !== 'PHAT_HANH' && <StatusChip tone="xanh">Cho sản xuất trước</StatusChip>}
          <span className="text-xs text-slate-600">
            {LOAI[x.kind]} · SL {slLsx(x)}
            {!x.gom && ` · ${fmtDate(x.start_date)} – ${fmtDate(x.due_date)}`}
          </span>
        </div>
        {x.gom && gom.data && (
          <div className="flex flex-wrap gap-x-5 gap-y-1 text-xs text-slate-700 mb-3">
            <span>
              Tuần sản xuất{' '}
              <b className="whitespace-nowrap">
                {fmtDate(gom.data.tuan)} – {fmtDate(congNgay(gom.data.tuan, 6))}
              </b>
            </span>
            {gom.data.lines.length ? (
              <span>
                Hạn giao PO sớm nhất <b>{fmtDate(gom.data.lines.map((l) => l.due).sort()[0])}</b> · muộn nhất <b>{fmtDate(gom.data.lines.map((l) => l.due).sort().slice(-1)[0])}</b>
              </span>
            ) : (
              <span>Chưa gắn PO nào (chưa có hạn giao)</span>
            )}
          </div>
        )}
        {!!canhBaoMay.data?.length && (
          <div role="alert" className="mb-3 text-xs font-semibold text-slate-800 bg-amber-50 border border-amber-300 rounded-lg px-3 py-2 space-y-0.5">
            {canhBaoMay.data.map((w) => (
              <div key={w}>{w}</div>
            ))}
          </div>
        )}
        <ApprovalStepper steps={buoc(x)} />
        {x.gom && gom.data && <DaiKhoa d={gom.data} />}
        {x.gom && x.vuot_ly_do && <div className="mt-2 text-xs text-slate-800">Làm dư so với PO — {lyDoVuot(x)}</div>}
        {x.sx_truoc && x.duyet !== 'PHAT_HANH' && (
          <div className="mt-2 text-xs text-slate-700">
            Cho phép sản xuất trước bởi <b>{x.sx_truoc_name}</b> · {fmtTime(x.sx_truoc_at!)}
          </div>
        )}
        {chuVuot(x) && (
          <div className="mt-2 text-xs text-slate-800 bg-amber-50 border border-amber-300 rounded-lg px-3 py-2">
            <b>{x.hm.filter((h) => h.vuot > 0).map((h) => `“${h.name}”: tổng LSX ${fmtNum(h.tong_l, 2)} > SL ĐH ${fmtNum(h.po_qty, 2)} (lệnh này vượt ${fmtNum(h.vuot, 2)})`).join(' · ')}</b>
            <div>Lý do: {lyDoVuot(x)}</div>
            {x.duyet_lai && <div>Đã phát hành, chờ duyệt lại vì tăng SL. Không duyệt thì trở về SL cũ.</div>}
          </div>
        )}
        {x.duyet === 'PHAT_HANH' && x.reject_reason && <div className="mt-2 text-xs text-rose-700 font-semibold">Phần tăng SL không được duyệt: {x.reject_reason}</div>}
        {x.duyet === 'NHAP' && x.reject_reason && <div className="mt-2 text-xs text-rose-700 font-semibold">Bị trả lại: {x.reject_reason}</div>}
        {choDn.map((d) => (
          <div key={d.id} className="mt-2 text-xs bg-amber-50 border border-amber-200 rounded-lg px-3 py-2">
            Đang chờ duyệt: <b>{DN[d.kind]}</b> — {d.reason} ({d.requested_name}).{' '}
            <Link href="/ke-hoach/dung-huy" className="font-bold text-blue-700 hover:underline">
              Xem đề nghị
            </Link>
          </div>
        ))}
      </Card>

      <KhoiF key={data.log.length} code={x.code} />

      <Tabs<Tab>
        cuon
        value={tab}
        onChange={setTab}
        tabs={[
          { id: 'tt', label: 'Thông tin' },
          { id: 'po', label: x.gom ? 'PO trong lệnh' : 'Hạng mục', count: data.lines.length },
          { id: 'dot', label: 'Đợt', count: data.dots.length },
          ...(can('kh.xem') ? [{ id: 'kh' as const, label: 'Kế hoạch' }] : []),
          { id: 'lich', label: 'Lịch công đoạn', count: data.stages.length },
          { id: 'td', label: 'Tiến độ' },
          { id: 'io', label: 'IO' },
          { id: 'nk', label: 'Nhật ký' },
        ]}
      />

      {tab === 'tt' && (
        <Card className="p-3">
          <dl className="grid grid-cols-[130px_1fr] sm:grid-cols-[150px_1fr_150px_1fr] gap-x-3 gap-y-2 text-xs">
            {(
              [
                ['Nhà máy đầu mối', x.plant],
                ['Dòng sản phẩm', x.line],
                ['Nguồn', NGUON[x.src]],
                ['PO', x.gom ? `${new Set(x.hm.map((h) => h.po_id)).size} PO (gom)` : x.po || '—'],
                ...(x.gom ? [['Sản phẩm', x.sp_code]] : []),
                ['Khách hàng', x.customer || '—'],
                ['Hạn giao PO', fmtDate(x.han_po)],
                ...(x.src === 'PHIEU'
                  ? [
                      ['Số phiếu', x.req_no || '—'],
                      ['Người duyệt BLĐ', `${x.req_approver || '—'} · ${fmtDate(x.req_date)}`],
                      [
                        'Link phiếu',
                        x.req_file && /^https?:\/\//.test(x.req_file) ? (
                          <a className="text-blue-700 hover:underline break-all" href={x.req_file} target="_blank" rel="noopener noreferrer">
                            Mở link
                          </a>
                        ) : (
                          x.req_file || '—'
                        ),
                      ],
                    ]
                  : []),
                ...(x.purpose ? [['Mục đích (BLĐ)', x.purpose]] : []),
                ['Ghi chú', x.note || '—'],
                ['Người lập', x.created_name || '—'],
                ...(x.kind === 'F'
                  ? []
                  : [
                      ['Người trình', x.submitted_name || '—'],
                      ['Người duyệt', x.approved_name || '—'],
                    ]),
              ] as [string, React.ReactNode][]
            ).map(([k, v]) => (
              <React.Fragment key={k}>
                <dt className="text-slate-500">{k}</dt>
                <dd className="text-slate-800 font-medium break-words min-w-0">{v}</dd>
              </React.Fragment>
            ))}
          </dl>
          {(x.src === 'PHIEU' || x.kind === 'F') && (
            <div className="mt-3 pt-3 border-t border-slate-100 text-xs">
              <div className="font-bold text-slate-800 mb-1">{x.kind === 'F' ? 'Ảnh lỗi / chứng từ chi phí' : 'Tệp phiếu yêu cầu'}</div>
              {!data.files.length && <div className="text-slate-600">Chưa có tệp.</div>}
              <ul>
                {data.files.map((f) => (
                  <li key={f.id} className="flex items-center gap-2 py-1 border-b border-slate-100">
                    <button
                      type="button"
                      className="font-semibold text-blue-700 hover:underline text-left break-all"
                      onClick={() => act.run(() => moTep(f.path, 'lsx_file_cfg'))}
                    >
                      {f.name}
                    </button>
                    <span className="text-slate-500 whitespace-nowrap">
                      {fmtNum(Math.max(1, f.size / 1024))} KB · {f.by_name}
                    </span>
                    {f.xoa && (
                      <button
                        type="button"
                        className="ml-auto p-1 text-slate-500 hover:text-rose-600"
                        title={`Xóa ${f.name}`}
                        onClick={() => window.confirm(`Xóa tệp ${f.name}?`) && act.run(() => xoaTepLsx(f.id)).then(() => reload())}
                      >
                        <Trash2 className="w-4 h-4" />
                      </button>
                    )}
                  </li>
                ))}
              </ul>
              {(data.them_file || (x.kind === 'F' && x.status !== 'HUY' && coTao)) && (
                <label className="inline-block mt-2">
                  <span className="text-slate-600 mr-2">Thêm tệp (tối đa 10 MB):</span>
                  <input
                    type="file"
                    accept=".pdf,.jpg,.jpeg,.png,.xlsx,.docx"
                    disabled={act.busy}
                    onChange={(e) => {
                      const f = e.target.files?.[0];
                      e.target.value = '';
                      if (f) act.run(() => taiTepLsx(x.code, f)).then(() => reload());
                    }}
                  />
                </label>
              )}
            </div>
          )}
          {data.lien_quan.length > 0 && (
            <div className="mt-3 pt-3 border-t border-slate-100 text-xs">
              <span className="text-slate-500">LSX liên quan: </span>
              {data.lien_quan.map((z) => (
                <Link key={z.code} href={`/ke-hoach/lsx/${z.code}`} className="mr-3 font-bold text-blue-700 hover:underline whitespace-nowrap">
                  {z.code}
                </Link>
              ))}
            </div>
          )}
        </Card>
      )}

      {tab === 'po' && x.gom && (gom.data ? <PoTrongLenh d={gom.data} suaDuoc={coTao && !dong && x.duyet !== 'CHO_DUYET'} onDone={taiLai} /> : <Skeleton />)}

      {tab === 'po' && !x.gom && (
        <Bang
          rong="LSX chưa nối hạng mục PO"
          cot={['Hạng mục', 'PO', 'SL phân bổ', 'SL trong PO', 'Hạn', 'Hạn giao PO', 'Tiến độ', 'Cảnh báo']}
          dong={data.lines.map((l) => [
            <span key="n" className="block min-w-[150px] font-semibold">
              {l.name}
              {!l.co_bom && <span className="block text-[11px] font-normal text-slate-500">chưa có BOM riêng</span>}
            </span>,
            <Link key="p" href={`/po/${x.po_id}`} className="text-blue-700 hover:underline whitespace-nowrap">
              {l.po_no}
            </Link>,
            `${fmtNum(l.qty, 2)} ${l.unit}`,
            fmtNum(l.po_qty, 2),
            <span key="h" className="whitespace-nowrap">
              {fmtDate(l.due)}
            </span>,
            <span key="hp" className="whitespace-nowrap">
              {fmtDate(l.po_due)}
            </span>,
            <TienDo key="t" v={l.pct} />,
            l.delay === 'TRE' || l.delay === 'NGUY_CO' ? <WarningChip key="c" level={l.delay} /> : '—',
          ])}
        />
      )}

      {tab === 'dot' && (
        <Bang
          rong="LSX chưa chia đợt (làm một đợt)"
          cot={['Đợt', ...(data.lines.length > 1 ? data.lines.map((l) => `${x.gom ? l.po_no : l.name} (${l.unit})`) : ['Số lượng']), 'Bắt đầu', 'Hạn hoàn thành']}
          dong={data.dots.map((d) => [
            `Đợt ${d.no}`,
            ...(data.lines.length > 1
              ? data.lines.map((l) => {
                  const k = d.lines.find((z) => z.line_id === l.line_id);
                  return k ? fmtNum(k.qty, 2) : '—';
                })
              : [fmtNum(d.qty, 2)]),
            fmtDate(d.start_date),
            fmtDate(d.due_date),
          ])}
        />
      )}

      {tab === 'kh' && <KhSoBoTab code={x.code} />}

      {tab === 'lich' && (
        <>
          {suaDuoc && (
            <div className="mb-2 flex flex-wrap gap-2">
              <button
                type="button"
                className={btnSecondary}
                disabled={act.busy || !(data.stages.length || data.goi_y.length) || !x.due_date}
                title="Lùi ngày bắt đầu từng công đoạn từ hạn của từng hạng mục theo thời gian chuẩn"
                onClick={() => {
                  if (data.stages.some((s) => s.manual) && !window.confirm('Xếp lại sẽ bỏ các ngày đã sửa tay. Tiếp tục?')) return;
                  goi('lsx_xep_lich', { p_code: x.code, p_stages: data.stages.length ? Array.from(new Set(data.stages.map((s) => s.stage))) : data.goi_y });
                }}
              >
                Tự xếp lịch từ hạn hoàn thành
              </button>
              <Link href="/ke-hoach/gantt" className={btnSecondary}>
                Mở Gantt
              </Link>
            </div>
          )}
          {(data.lines.length > 1 && !x.gom ? data.lines : [null]).map((l) => (
            <div key={l?.line_id ?? 0} className="mb-3">
              {l && (
                <div className="text-xs font-bold text-slate-800 mb-1">
                  {l.name}{' '}
                  <span className="font-normal text-slate-600">
                    · {fmtNum(l.qty, 2)} {l.unit} · hạn {fmtDate(l.due)}
                  </span>
                </div>
              )}
              <Bang
                rong="Chưa có lịch công đoạn"
                cot={['Công đoạn', 'Nhà máy', 'Bắt đầu', 'Kết thúc', 'Tiến độ']}
                dong={data.stages
                  .filter((s) => !l || s.line_id === l.line_id)
                  .map((s) => [
                    <span key="s" className="font-semibold">
                      {s.stage}
                      {s.manual && <span className="ml-1 text-[10px] text-slate-500">(sửa tay)</span>}
                    </span>,
                    s.plant ? <PlantBadge key="p" plant={s.plant} /> : '—',
                    <NgaySua key="b" v={s.start_date} duoc={suaDuoc} onSave={(v) => goi('lsx_keo', { p_code: x.code, p_target: `CD:${s.line_id}:${s.stage}`, p_start: v, p_end: s.end_date })} />,
                    <NgaySua key="k" v={s.end_date} duoc={suaDuoc} onSave={(v) => goi('lsx_keo', { p_code: x.code, p_target: `CD:${s.line_id}:${s.stage}`, p_start: s.start_date, p_end: v })} />,
                    <TienDo key="t" v={s.pct} />,
                  ])}
              />
            </div>
          ))}
        </>
      )}

      {tab === 'td' && (
        <>
          <Card className="p-3 mb-3">
            <div className="text-xs font-bold text-slate-800 mb-1">
              Toàn LSX: {fmtNum(x.pct)}% · {x.n_items} chi tiết
            </div>
            <ProgressBar value={x.pct} />
            {data.lines.length > 1 &&
              data.lines.map((l) => (
                <div key={l.line_id} className="mt-2 text-xs">
                  <div className="flex flex-wrap justify-between gap-x-3 text-slate-700 mb-0.5">
                    <span className="min-w-0">{x.gom ? `${l.po_no} · hạn ${fmtDate(l.due)}` : l.name}</span>
                    <b>{fmtNum(l.pct)}%</b>
                  </div>
                  <ProgressBar value={l.pct} />
                </div>
              ))}
            <div className="text-[11px] text-slate-600 mt-2">
              Số liệu từ quét QR. % hạng mục tính theo giờ công chuẩn (công đoạn chưa khai giờ chuẩn thì theo số chi tiết); % LSX là bình quân theo giờ công.
            </div>
          </Card>
          <CanTienDo code={x.code} />
          <details className="group">
            <summary className="cursor-pointer text-xs font-bold text-slate-800 py-2">Xem toàn bộ {fmtNum(data.items.length)} chi tiết và công đoạn</summary>
            <Bang
              rong="Chưa có chi tiết (bấm Import BOM để nạp)"
              cot={[...(data.lines.length > 1 && !x.gom ? ['Hạng mục'] : []), 'Mục', 'Mã chi tiết', 'Tên', 'Định mức', 'SL cần', 'Công đoạn']}
              dong={data.items.map((i) => [
                ...(data.lines.length > 1 && !x.gom ? [data.lines.find((l) => l.line_id === i.po_line_id)?.name || 'Chưa gắn'] : []),
                i.item_no,
                i.part_code,
                i.part_name,
                fmtNum(i.qty_per_product, 2),
                fmtNum(i.qty_required, 2),
                (i.steps || []).join(' → '),
              ])}
            />
          </details>
        </>
      )}

      {tab === 'io' && (
        <Card className="p-3 text-xs text-slate-700">
          {x.cho_io && (
            <div className="mb-2">
              <StatusChip tone="cam">Chờ IO từ {x.cho_io}</StatusChip>
              <span className="ml-2">IO trọn gói do {x.cho_io} (nhà máy pháp nhân) đặt cho {x.plant}.</span>
            </div>
          )}
          <EmptyState text="Sắp có" hint="Đơn hàng nội bộ (IO) làm ở mốc sau; hiện LSX vẫn phát hành được khi chưa có IO." />
        </Card>
      )}

      {tab === 'nk' && (
        <Card className="p-3">
          {!data.log.length && <EmptyState text="Chưa có nhật ký" />}
          <ul className="space-y-1.5">
            {data.log.map((l, i) => (
              <li key={i} className="text-xs border-b border-slate-100 pb-1.5">
                <span className="text-slate-500">{fmtTime(l.at)}</span> · <b>{l.by_name}</b> · {tenViec(l.action)}
                {l.detail && <span className="text-slate-600">: {l.detail}</span>}
              </li>
            ))}
            {data.de_nghi
              .filter((d) => d.status !== 'CHO_DUYET')
              .map((d) => (
                <li key={`d${d.id}`} className="text-xs text-slate-600">
                  <StatusChip tone={DN_TT[d.status][1]}>{DN_TT[d.status][0]}</StatusChip> {DN[d.kind]} — đề nghị: {d.requested_name}, duyệt: {d.decided_name}
                </li>
              ))}
          </ul>
        </Card>
      )}

      {hop === 'TU_CHOI' && (
        <HopLyDo
          title={x.duyet_lai ? `Không duyệt phần tăng SL của ${x.code}` : `Từ chối ${x.code}`}
          nut={x.duyet_lai ? 'Không duyệt, giữ SL cũ' : 'Trả về nháp'}
          nguyHiem
          onClose={() => setHop(null)}
          onOk={async (ly) => {
            await rpc('lsx_duyet', { p_code: x.code, p_ok: false, p_reason: ly });
            await reload();
          }}
        />
      )}
      {hop && hop !== 'TU_CHOI' && (
        <HopLyDo
          title={`Đề nghị: ${DN[hop as LoaiDn]}`}
          nut="Gửi đề nghị"
          nguyHiem={hop === 'HUY'}
          moTa={
            hop === 'HUY'
              ? 'Hủy không xóa tiến độ đã ghi. Sau khi TP kế hoạch duyệt, LSX không quét được nữa và không mở lại được.'
              : hop === 'DUNG'
                ? 'Sau khi TP kế hoạch duyệt, LSX đang dừng không ghi được tiến độ.'
                : 'Sau khi TP kế hoạch duyệt, LSX quét tiến độ lại được.'
          }
          onClose={() => setHop(null)}
          onOk={async (ly) => {
            await rpc('lsx_de_nghi', { p_code: x.code, p_kind: hop, p_reason: ly });
            await reload();
          }}
        />
      )}
      {sua && !x.gom && <SuaKeHoach d={data} onClose={() => setSua(false)} onDone={reload} />}
      {sua && x.gom && gom.data && <SuaGom x={x} d={gom.data} onClose={() => setSua(false)} onDone={taiLai} />}
      {lapF && <LsxFForm origin={x.code} onClose={() => setLapF(false)} onDone={(c) => router.push(`/ke-hoach/lsx/${c}`)} />}
      {chuyen && <ChuyenL d={data} onClose={() => setChuyen(false)} onDone={(c) => router.push(`/ke-hoach/lsx/${c}`)} />}
    </>
  );
}

const VIEC: Record<string, string> = {
  TAO: 'Tạo',
  PHAN_BO: 'Phân bổ PO',
  TRINH: 'Trình duyệt',
  DUYET: 'Duyệt',
  TU_CHOI: 'Từ chối',
  SUA_KE_HOACH: 'Sửa kế hoạch',
  XEP_LICH: 'Xếp lịch',
  KEO_LICH: 'Sửa lịch',
  CHUYEN_L: 'Chuyển thành lệnh L',
  SX_TRUOC: 'Cho phép sản xuất trước',
  BO_SX_TRUOC: 'Bỏ cho phép sản xuất trước',
  THEM_TEP: 'Thêm tệp phiếu',
  XOA_TEP: 'Xóa tệp phiếu',
};
function tenViec(a: string) {
  if (VIEC[a]) return VIEC[a];
  for (const [p, l] of [
    ['DE_NGHI_', 'Đề nghị '],
    ['DUYET_', 'Duyệt '],
    ['TU_CHOI_', 'Từ chối '],
  ] as const)
    if (a.startsWith(p)) return l + (DN[a.slice(p.length) as LoaiDn] || '').toLowerCase();
  return a;
}

function Bang({ cot, dong, rong }: { cot: string[]; dong: React.ReactNode[][]; rong: string }) {
  return (
    <Card>
      {!dong.length ? (
        <EmptyState text={rong} />
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full min-w-[520px]">
            <thead>
              <tr className="border-b border-slate-200 bg-slate-50">
                {cot.map((c) => (
                  <th key={c} className={th}>
                    {c}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {dong.map((r, i) => (
                <tr key={i} className="border-b border-slate-100">
                  {r.map((v, j) => (
                    <td key={j} className={td}>
                      {v}
                    </td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </Card>
  );
}

/** Ngày sửa tại chỗ: lưu khi rời ô và có đổi */
function TienDo({ v }: { v: number }) {
  return (
    <div className="w-28">
      <ProgressBar value={v} />
      <div className="text-[11px] text-slate-600">{fmtNum(v)}%</div>
    </div>
  );
}

function NgaySua({ v, duoc, onSave }: { v: string; duoc: boolean; onSave: (v: string) => void }) {
  if (!duoc) return <span className="whitespace-nowrap">{fmtDate(v)}</span>;
  return <input key={v} type="date" defaultValue={v} className={cn(inputCls, 'w-36')} onBlur={(e) => e.target.value && e.target.value !== v && onSave(e.target.value)} />;
}

function SuaKeHoach({ d, onClose, onDone }: { d: ChiTiet; onClose: () => void; onDone: () => void }) {
  const x = d.lsx;
  const nhap = x.duyet === 'NHAP';
  const theoHm = d.lines.length > 0;
  const [qty, setQty] = useState(x.qty ? String(x.qty) : '');
  const [bd, setBd] = useState(x.start_date || '');
  const [han, setHan] = useState(x.due_date || '');
  const [ten, setTen] = useState(x.order_name);
  const [note, setNote] = useState(x.note || '');
  const [sl, setSl] = useState<Record<number, { qty: string; due: string }>>(Object.fromEntries(d.lines.map((l) => [l.line_id, { qty: String(l.qty), due: l.due }])));
  const [dots, setDots] = useState<DotNhap[]>(
    d.dots.map((t) => ({ start_date: t.start_date, due_date: t.due_date, qty: t.qty === null ? '' : String(t.qty), sl: Object.fromEntries(t.lines.map((k) => [k.line_id, String(k.qty)])) }))
  );
  const act = useAction();
  const [lyDo, setLyDo] = useState<LyDo>({ vuot_ly_do: x.vuot_ly_do || '', vuot_ghi_chu: x.vuot_ghi_chu || '' });
  const dsPb: DongPb[] = d.lines.map((l) => ({ line_id: l.line_id, name: l.name, unit: l.unit, po_no: l.po_no, po_qty: l.po_qty, po_due: l.po_due, sl: l.sl }));
  const vuot = dongVuot(dsPb, sl, x.kind);
  const tang = (id: number) => (Number(sl[id].qty.replace(',', '.')) || 0) > Number(d.lines.find((l) => l.line_id === id)!.qty);
  // cần lý do khi lệnh này là lệnh vượt: tăng SL vào phần vượt, hoặc đang mang cờ vượt
  const canLyDo = vuot.some((v) => tang(v.line_id) || d.lines.some((l) => l.line_id === v.line_id && l.vuot > 0));
  const duyetLai = !nhap && vuot.some((v) => tang(v.line_id));
  const hm = d.lines.map((l) => ({ line_id: l.line_id, name: l.name, unit: l.unit, qty: Number(sl[l.line_id].qty.replace(',', '.')) || 0 }));
  const hanSom = Object.values(sl).map((v) => v.due).filter(Boolean).sort()[0] || '';
  return (
    <Modal
      open
      width={theoHm ? 'max-w-4xl' : 'max-w-xl'}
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
            disabled={act.busy || (canLyDo && (!lyDo.vuot_ly_do || !lyDo.vuot_ghi_chu.trim()))}
            onClick={() =>
              act
                .run(() =>
                  rpc('lsx_ke_hoach_put', {
                    p_code: x.code,
                    p: {
                      start_date: bd,
                      order_name: ten,
                      note,
                      dots: dotGui(dots, hm),
                      ...(canLyDo ? lyDo : {}),
                      ...(theoHm
                        ? { lines: d.lines.map((l) => ({ line_id: l.line_id, qty: sl[l.line_id].qty, due: sl[l.line_id].due })) }
                        : { ...(nhap || !x.qty ? { qty } : {}), due_date: han }),
                    },
                  })
                )
                .then((ok) => {
                  if (!ok) return;
                  onDone();
                  onClose();
                })
            }
          >
            Lưu
          </button>
        </>
      }
    >
      <ErrorBox message={act.error} onClose={() => act.setError(null)} />
      <DauLsx x={x} />
      {theoHm && bd && bd > d.lines.map((l) => l.po_due).sort()[0] && (
        <div role="alert" className="text-[11px] font-semibold text-rose-700">
          Ngày bắt đầu sản xuất {fmtDate(bd)} sau hạn giao sớm nhất trong lệnh ({fmtDate(d.lines.map((l) => l.po_due).sort()[0])}).
        </div>
      )}
      {theoHm ? (
        <>
          <BangPhanBo ds={dsPb} chon={sl} set={setSl} kind={x.kind} khoaChon coHan />
          {!nhap && <div className="text-[11px] text-slate-600">Đã phát hành: SL chỉ được tăng; giảm phải đi qua Dừng / hủy LSX.</div>}
          <HopVuot ds={vuot} lyDo={lyDo} set={setLyDo} canLyDo={canLyDo} />
          {duyetLai && <div className="text-[11px] font-semibold text-rose-700">Lưu sẽ đưa LSX về Chờ duyệt: xưởng tạm không quét được, trừ khi TP kế hoạch cho phép sản xuất trước.</div>}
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
          <Field label="Số lượng" hint={!nhap && x.qty ? 'Đã phát hành: không đổi' : undefined}>
            <input className={inputCls} inputMode="decimal" disabled={!nhap && !!x.qty} value={qty} onChange={(e) => setQty(e.target.value)} />
          </Field>
          <Field label="Ngày bắt đầu">
            <input type="date" className={inputCls} value={bd} onChange={(e) => setBd(e.target.value)} />
          </Field>
          <Field label="Hạn hoàn thành">
            <input type="date" className={inputCls} value={han} onChange={(e) => setHan(e.target.value)} />
          </Field>
        </div>
      )}
      <Field label="Tên đơn hàng">
        <input className={inputCls} value={ten} onChange={(e) => setTen(e.target.value)} />
      </Field>
      {x.src !== 'BLD' && (
        <Field label="Ghi chú">
          <input className={inputCls} value={note} onChange={(e) => setNote(e.target.value)} />
        </Field>
      )}
      <DotSua dots={dots} set={setDots} hm={hm} tong={theoHm ? (hm[0]?.qty ?? 0) : Number(qty.replace(',', '.')) || 0} bd={bd} han={theoHm ? hanSom : han} />
    </Modal>
  );
}

/** Đầu form sửa: nhà máy đầu mối → dòng sản phẩm → khách hàng · sản phẩm (đã nằm trong mã, không đổi được) */
function DauLsx({ x }: { x: Lsx }) {
  const sp = x.gom ? x.sp_code : x.hm.map((h) => h.code || h.name).join(', ');
  return (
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
          <dd className="font-semibold text-slate-800 break-words">{[x.customer, sp].filter(Boolean).join(' · ') || '—'}</dd>
        </div>
      </dl>
  );
}

function ChuyenL({ d, onClose, onDone }: { d: ChiTiet; onClose: () => void; onDone: (code: string) => void }) {
  const [qty, setQty] = useState('');
  const [han, setHan] = useState('');
  const [sl, setSl] = useState<Record<number, { qty: string; due: string }>>({});
  const act = useAction();
  const [lyDo, setLyDo] = useState<LyDo>({ vuot_ly_do: '', vuot_ghi_chu: '' });
  const dsPb: DongPb[] = d.lines.map((l) => ({ line_id: l.line_id, name: l.name, unit: l.unit, po_no: l.po_no, po_qty: l.po_qty, po_due: l.po_due, sl: l.sl }));
  const vuot = dongVuot(dsPb, sl, 'L');
  const so = (v: string) => Number(v.replace(',', '.')) || 0;
  return (
    <Modal
      open
      width={d.lines.length ? 'max-w-3xl' : undefined}
      title={`Chuyển ${d.lsx.code} thành lệnh L`}
      onClose={onClose}
      footer={
        <>
          <button type="button" className={btnSecondary} onClick={onClose}>
            Bỏ qua
          </button>
          <NutLap
            disabled={act.busy || !han || (vuot.length > 0 && (!lyDo.vuot_ly_do || !lyDo.vuot_ghi_chu.trim())) || (d.lines.length ? !Object.values(sl).some((v) => so(v.qty) > 0) : !qty)}
            onLap={(buocLuu: BuocLap) =>
              act.run(async () => {
                const lines = Object.entries(sl)
                  .filter(([, v]) => so(v.qty) > 0)
                  .map(([id, v]) => ({ line_id: Number(id), qty: so(v.qty) }));
                const r = await rpc<{ code: string }>('lsx_lap', {
                  p_loai: 'CHUYEN_L',
                  p_buoc: buocLuu,
                  p: { code: d.lsx.code, ...(d.lines.length ? {} : { qty }), due_date: han, lines, ...(vuot.length ? lyDo : {}) },
                });
                onDone(r.code);
              })
            }
          />
        </>
      }
    >
      <ErrorBox message={act.error} onClose={() => act.setError(null)} />
      <DauLsx x={d.lsx} />
      <div className="text-xs text-slate-600">Cấp mã mới, chép chi tiết / công đoạn, ghi liên kết về lệnh mẫu. Lệnh L vẫn phải được duyệt.</div>
      <div className="grid sm:grid-cols-2 gap-2">
        {!d.lines.length && (
          <Field label="Số lượng" required>
            <input className={inputCls} inputMode="decimal" value={qty} onChange={(e) => setQty(e.target.value)} />
          </Field>
        )}
        <Field label="Hạn hoàn thành" required>
          <input type="date" className={inputCls} value={han} onChange={(e) => setHan(e.target.value)} />
        </Field>
      </div>
      {d.lines.length > 0 && <BangPhanBo ds={dsPb} chon={sl} set={setSl} kind="L" />}
      <HopVuot ds={vuot} lyDo={lyDo} set={setLyDo} canLyDo />
    </Modal>
  );
}
