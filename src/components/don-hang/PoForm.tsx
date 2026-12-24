'use client';

import React, { useRef, useState } from 'react';
import { Plus, Trash2 } from 'lucide-react';
import { ErrorBox, Field, Modal, btnPrimary, btnSecondary, inputCls } from '@/components/common/ui';
import { rpc } from '@/lib/supabase';
import { tenNguoiDung } from '@/lib/msnv';
import type { DhLists, PoDetailData, PoPerson, QuoteDetailData } from '@/types';
import { PLANTS, td, th, useAction, useRpc } from './common';

interface Line {
  key: number;
  id?: number;
  name: string;
  code: string;
  qty: string;
  unit: string;
  price_usd: string;
  price_vnd: string;
  due: string;
}
interface Batch {
  key: number;
  id?: number;
  due: string;
  note: string;
  qty: Record<number, string>;
}

const s = (v: unknown) => (v === null || v === undefined ? '' : String(v));
export const today = () => new Date().toLocaleDateString('en-CA');

/** Đợt giao do máy chủ tự chia theo hạn hạng mục thì không cần hiện phần chia đợt */
function tuChia(po: PoDetailData) {
  return po.batches.every((b) => b.lines.every((l) => po.lines.some((x) => x.id === l.line_id && x.due === b.due && x.qty === l.qty)));
}

/** Form PO và báo giá (cùng cấu trúc hạng mục). kind = 'po' | 'bg' */
export function PoForm({
  kind,
  po,
  quote,
  canGia,
  onClose,
  onSaved,
}: {
  kind: 'po' | 'bg';
  po?: PoDetailData | null;
  quote?: QuoteDetailData | null;
  canGia: boolean;
  onClose: () => void;
  onSaved: (id: number) => void;
}) {
  const isPo = kind === 'po';
  const old = isPo ? po : quote;
  const lists = useRpc<DhLists>('dh_lists');
  const seq = useRef(1e12); // khóa tạm của dòng mới, không đụng ID thật
  const [head, setHead] = useState({
    customer_id: s(old?.customer_id),
    no: s(isPo ? po?.po_no : quote?.quote_no),
    date: (isPo ? po?.po_date : quote?.quote_date) || today(),
    valid_to: s(quote?.valid_to),
    plant: old?.plant || '',
    project: s(old?.project),
    note: s(old?.note),
    value_usd: s(old?.input_usd),
    value_vnd: s(old?.input_vnd),
  });
  const newLine = (): Line => ({ key: seq.current++, name: '', code: '', qty: '', unit: 'cái', price_usd: '', price_vnd: '', due: '' });
  const [lines, setLines] = useState<Line[]>(() =>
    old?.lines?.length
      ? old.lines.map((l) => ({ key: l.id, id: l.id, name: l.name, code: s(l.code), qty: s(l.qty), unit: l.unit, price_usd: s(l.price_usd), price_vnd: s(l.price_vnd), due: s(l.due) }))
      : [newLine()]
  );
  const [chiaDot, setChiaDot] = useState(() => !!po && !tuChia(po));
  const [batches, setBatches] = useState<Batch[]>(() =>
    (po?.batches || []).map((b) => ({ key: b.id, id: b.id, due: b.due, note: s(b.note), qty: Object.fromEntries(b.lines.map((l) => [l.line_id, s(l.qty)])) }))
  );
  const { busy, error, setError, run } = useAction();
  const people = useRpc<PoPerson[]>(isPo ? 'po_people' : null);
  const me = people.data?.find((x) => x.me);
  const [extra, setExtra] = useState({
    received_date: po?.received_date || today(),
    contract_due: s(po?.contract_due),
    // NV kinh doanh: '' chưa có · 'TEN' gõ tên · còn lại là id tài khoản
    sales: po?.sales ? po.sales.id || 'TEN' : '',
    sales_name: po?.sales && !po.sales.id ? po.sales.name : '',
    planner_user: s(po?.planner?.id),
    directive: s(po?.directive),
  });
  const [phapNhan, setPhapNhan] = useState(!!po?.chi_phap_nhan);
  const setX = (k: keyof typeof extra, v: string) => setExtra((x) => ({ ...x, [k]: v }));
  // PO mới: CV kế hoạch mặc định là người nhập
  const planner = extra.planner_user || (po ? '' : me?.id || '');
  const planners = (people.data || []).filter((x) => x.planner || x.me || x.id === po?.planner?.id);

  const set = (k: keyof typeof head, v: string) => setHead((h) => ({ ...h, [k]: v }));
  const setLine = (key: number, k: keyof Line, v: string) => setLines((ls) => ls.map((l) => (l.key === key ? { ...l, [k]: v } : l)));
  const setBatch = (key: number, p: Partial<Batch>) => setBatches((bs) => bs.map((b) => (b.key === key ? { ...b, ...p } : b)));

  const bat = () => {
    setChiaDot((v) => !v);
    if (!batches.length) setBatches([{ key: seq.current++, due: lines[0]?.due || '', note: '', qty: Object.fromEntries(lines.map((l) => [l.key, l.qty])) }]);
  };

  const save = () =>
    run(async () => {
      const p: Record<string, unknown> = {
        id: old?.id,
        customer_id: head.customer_id ? Number(head.customer_id) : null,
        plant: head.plant,
        project: head.project,
        note: head.note,
        value_usd: head.value_usd,
        value_vnd: head.value_vnd,
        lines: lines.map(({ key: _key, ...l }) => l),
      };
      if (isPo) {
        p.po_no = head.no;
        p.po_date = head.date;
        p.received_date = extra.received_date;
        p.contract_due = extra.contract_due;
        p.sales_user = extra.sales === 'TEN' ? '' : extra.sales;
        p.sales_name = extra.sales === 'TEN' ? extra.sales_name : '';
        p.planner_user = planner;
        p.directive = extra.directive;
        p.chi_phap_nhan = phapNhan;
        p.batches = chiaDot
          ? batches.map((b) => ({ id: b.id, due: b.due, note: b.note, lines: lines.map((l, idx) => ({ idx, qty: b.qty[l.key] || '' })).filter((x) => x.qty !== '') }))
          : null;
      } else {
        p.quote_no = head.no;
        p.quote_date = head.date;
        p.valid_to = head.valid_to;
      }
      const r = await rpc<{ id: number }>(isPo ? 'po_save' : 'bg_save', { p });
      onSaved(r.id);
    });

  const cell = 'px-1 py-1';
  return (
    <Modal
      open
      width="max-w-6xl"
      title={`${old ? 'Sửa' : 'Thêm'} ${isPo ? 'PO khách hàng' : 'báo giá'}`}
      onClose={onClose}
      footer={
        <>
          <button type="button" className={btnSecondary} onClick={onClose}>
            Đóng
          </button>
          <button type="button" className={btnPrimary} disabled={busy} onClick={save}>
            Lưu
          </button>
        </>
      }
    >
      <ErrorBox message={error || lists.error} onClose={() => setError(null)} />
      <div className="grid sm:grid-cols-3 gap-3">
        <Field label="Khách hàng" required>
          <select className={inputCls} value={head.customer_id} onChange={(e) => set('customer_id', e.target.value)}>
            <option value="">— Chọn —</option>
            {lists.data?.customers.map((c) => (
              <option key={c.id} value={c.id}>
                {c.code} · {c.name}
              </option>
            ))}
          </select>
        </Field>
        <Field label={isPo ? 'Số PO (của khách)' : 'Số báo giá'} required>
          <input className={inputCls} value={head.no} onChange={(e) => set('no', e.target.value)} />
        </Field>
        <Field label={isPo ? 'Ngày đặt hàng (trên PO)' : 'Ngày báo giá'} required>
          <input type="date" className={inputCls} value={head.date} onChange={(e) => set('date', e.target.value)} />
        </Field>
        {isPo && (
          <>
            <Field label="Ngày nhận PO">
              <input type="date" className={inputCls} value={extra.received_date} onChange={(e) => setX('received_date', e.target.value)} />
            </Field>
            <Field label="Hạn giao theo hợp đồng" hint="Bỏ trống = hạn muộn nhất của hạng mục">
              <input type="date" className={inputCls} value={extra.contract_due} onChange={(e) => setX('contract_due', e.target.value)} />
            </Field>
          </>
        )}
        <Field label="Nhà máy đầu mối" required>
          <select className={inputCls} value={head.plant} onChange={(e) => set('plant', e.target.value)}>
            <option value="">— Chọn —</option>
            {PLANTS.map((p) => (
              <option key={p}>{p}</option>
            ))}
          </select>
        </Field>
        {isPo && (
          <label className="flex items-center gap-2 text-xs text-slate-700 self-end pb-2">
            <input type="checkbox" checked={phapNhan} onChange={(e) => setPhapNhan(e.target.checked)} />
            NM đầu mối chỉ đứng pháp nhân, không sản xuất
          </label>
        )}
        <Field label="Dự án / nội dung">
          <input className={inputCls} value={head.project} onChange={(e) => set('project', e.target.value)} />
        </Field>
        {!isPo && (
          <Field label="Hiệu lực đến">
            <input type="date" className={inputCls} value={head.valid_to} onChange={(e) => set('valid_to', e.target.value)} />
          </Field>
        )}
        {canGia && (
          <>
            <Field label="Giá trị USD" hint="Bỏ trống = cộng từ đơn giá hạng mục">
              <input type="number" min="0" step="any" className={inputCls} value={head.value_usd} onChange={(e) => set('value_usd', e.target.value)} />
            </Field>
            <Field label="Giá trị VNĐ" hint="Không quy đổi giữa hai loại tiền">
              <input type="number" min="0" step="any" className={inputCls} value={head.value_vnd} onChange={(e) => set('value_vnd', e.target.value)} />
            </Field>
          </>
        )}
        <Field label="Ghi chú">
          <input className={inputCls} value={head.note} onChange={(e) => set('note', e.target.value)} />
        </Field>
      </div>

      {isPo && (
        <div className="grid sm:grid-cols-3 gap-3">
          <Field label="NV kinh doanh phụ trách">
            <select className={inputCls} value={extra.sales} onChange={(e) => setX('sales', e.target.value)}>
              <option value="">— Chọn —</option>
              <option value="TEN">Người chưa có tài khoản (gõ tên)</option>
              {people.data?.map((x) => (
                <option key={x.id} value={x.id}>
                  {tenNguoiDung(x.msnv, x.name)}
                </option>
              ))}
            </select>
            {extra.sales === 'TEN' && (
              <input className={`${inputCls} mt-1.5`} placeholder="Họ tên NV kinh doanh" maxLength={100} value={extra.sales_name} onChange={(e) => setX('sales_name', e.target.value)} />
            )}
          </Field>
          <Field label="CV kế hoạch quản trị đơn hàng">
            <select className={inputCls} value={planner} onChange={(e) => setX('planner_user', e.target.value)}>
              <option value="">— Chọn —</option>
              {planners.map((x) => (
                <option key={x.id} value={x.id}>
                  {tenNguoiDung(x.msnv, x.name)}
                </option>
              ))}
            </select>
          </Field>
          <Field label="Chỉ đạo kế hoạch / lưu ý">
            <textarea className={inputCls} rows={2} maxLength={1000} value={extra.directive} onChange={(e) => setX('directive', e.target.value)} />
          </Field>
        </div>
      )}

      <datalist id="dh-dvt">
        {lists.data?.units.map((u) => (
          <option key={u} value={u} />
        ))}
      </datalist>
      <div className="text-xs font-bold text-slate-700">Hạng mục</div>
      <div className="overflow-x-auto">
        <table className="w-full min-w-[760px]">
          <thead>
            <tr>
              {['Tên hạng mục *', 'Mã', 'Số lượng *', 'ĐVT *', ...(canGia ? ['Đơn giá USD', 'Đơn giá VNĐ'] : []), isPo ? 'Hạn giao *' : 'Hạn giao', ''].map((h) => (
                <th key={h} className={th}>
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {lines.map((l) => (
              <tr key={l.key}>
                <td className={cell}>
                  <input className={inputCls} value={l.name} onChange={(e) => setLine(l.key, 'name', e.target.value)} />
                </td>
                <td className={cell}>
                  <input className={`${inputCls} w-24`} value={l.code} onChange={(e) => setLine(l.key, 'code', e.target.value)} />
                </td>
                <td className={cell}>
                  <input type="number" min="0" step="any" className={`${inputCls} w-24`} value={l.qty} onChange={(e) => setLine(l.key, 'qty', e.target.value)} />
                </td>
                <td className={cell}>
                  <input list="dh-dvt" className={`${inputCls} w-20`} value={l.unit} onChange={(e) => setLine(l.key, 'unit', e.target.value)} />
                </td>
                {canGia && (
                  <>
                    <td className={cell}>
                      <input type="number" min="0" step="any" className={`${inputCls} w-28`} value={l.price_usd} onChange={(e) => setLine(l.key, 'price_usd', e.target.value)} />
                    </td>
                    <td className={cell}>
                      <input type="number" min="0" step="any" className={`${inputCls} w-32`} value={l.price_vnd} onChange={(e) => setLine(l.key, 'price_vnd', e.target.value)} />
                    </td>
                  </>
                )}
                <td className={cell}>
                  <input type="date" className={inputCls} value={l.due} onChange={(e) => setLine(l.key, 'due', e.target.value)} />
                </td>
                <td className={cell}>
                  <button type="button" className="text-rose-500 p-1" disabled={lines.length === 1} onClick={() => setLines((ls) => ls.filter((x) => x.key !== l.key))} title="Bỏ hạng mục">
                    <Trash2 className="w-3.5 h-3.5" />
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <button type="button" className={btnSecondary} onClick={() => setLines((ls) => [...ls, newLine()])}>
        <Plus className="w-3.5 h-3.5" /> Thêm hạng mục
      </button>

      {isPo && (
        <div className="space-y-2 border-t border-slate-100 pt-3">
          <label className="flex items-center gap-2 text-xs font-semibold text-slate-700">
            <input type="checkbox" checked={chiaDot} onChange={bat} /> Chia đợt giao (mỗi đợt một hạn). Không chọn: gộp theo hạn của hạng mục.
          </label>
          {chiaDot && (
            <>
              <div className="overflow-x-auto">
                <table className="w-full">
                  <thead>
                    <tr>
                      <th className={th}>Đợt</th>
                      <th className={th}>Hạn giao</th>
                      {lines.map((l, i) => (
                        <th key={l.key} className={th}>
                          SL: {l.name || `hạng mục ${i + 1}`} ({l.qty || 0})
                        </th>
                      ))}
                      <th className={th}>Ghi chú</th>
                      <th />
                    </tr>
                  </thead>
                  <tbody>
                    {batches.map((b, i) => (
                      <tr key={b.key}>
                        <td className={td}>{i + 1}</td>
                        <td className={cell}>
                          <input type="date" className={inputCls} value={b.due} onChange={(e) => setBatch(b.key, { due: e.target.value })} />
                        </td>
                        {lines.map((l) => (
                          <td key={l.key} className={cell}>
                            <input type="number" min="0" step="any" className={`${inputCls} w-24`} value={b.qty[l.key] || ''} onChange={(e) => setBatch(b.key, { qty: { ...b.qty, [l.key]: e.target.value } })} />
                          </td>
                        ))}
                        <td className={cell}>
                          <input className={inputCls} value={b.note} onChange={(e) => setBatch(b.key, { note: e.target.value })} />
                        </td>
                        <td className={cell}>
                          <button type="button" className="text-rose-500 p-1" onClick={() => setBatches((bs) => bs.filter((x) => x.key !== b.key))} title="Bỏ đợt">
                            <Trash2 className="w-3.5 h-3.5" />
                          </button>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              <button type="button" className={btnSecondary} onClick={() => setBatches((bs) => [...bs, { key: seq.current++, due: '', note: '', qty: {} }])}>
                <Plus className="w-3.5 h-3.5" /> Thêm đợt
              </button>
            </>
          )}
        </div>
      )}
    </Modal>
  );
}
