'use client';

import React, { useState } from 'react';
import { ErrorBox, Modal, SuccessBox, btnPrimary, btnSecondary, fmtDate } from '@/components/common/ui';
import { ImportRow, parseImport } from '@/lib/dh-excel';
import { rpc } from '@/lib/supabase';
import { td, th, useAction } from './common';

interface Result {
  total: number;
  ok: number;
  errors: Record<string, string>;
  saved_rows: number;
  saved_po: number;
}

export function PoImport({ onClose, onSaved }: { onClose: () => void; onSaved: () => void }) {
  const [rows, setRows] = useState<ImportRow[]>([]);
  const [res, setRes] = useState<Result | null>(null);
  const [done, setDone] = useState<string | null>(null);
  const { busy, error, setError, run } = useAction();
  const nErr = res ? Object.keys(res.errors).length : 0;

  const doc = (file: File) =>
    run(async () => {
      setRes(null);
      setDone(null);
      setRows([]);
      const r = parseImport(await file.arrayBuffer());
      if (!r.length) throw new Error('Sheet "DuLieu" chưa có dòng nào.');
      setRows(r);
      setRes(await rpc<Result>('po_import', { p_rows: r, p_dry: true }));
    });
  const luu = (skip: boolean) =>
    run(async () => {
      const r = await rpc<Result>('po_import', { p_rows: rows, p_dry: false, p_skip: skip });
      setRes(r);
      if (r.saved_rows) {
        setDone(`Đã lưu ${r.saved_rows} dòng thành ${r.saved_po} PO${Object.keys(r.errors).length ? `; bỏ qua ${Object.keys(r.errors).length} dòng lỗi` : ''}.`);
        onSaved();
      }
    });

  const date = (s: string) => (/^\d{4}-/.test(s) ? fmtDate(s) : s);
  return (
    <Modal
      open
      width="max-w-6xl"
      title="Nhập PO từ Excel"
      onClose={onClose}
      footer={
        <>
          <button type="button" className={btnSecondary} onClick={onClose}>
            Đóng
          </button>
          {res && !done && nErr === 0 && (
            <button type="button" className={btnPrimary} disabled={busy} onClick={() => luu(false)}>
              Lưu {res.ok} dòng
            </button>
          )}
          {res && !done && nErr > 0 && res.ok > 0 && (
            <button type="button" className={btnPrimary} disabled={busy} onClick={() => luu(true)}>
              Bỏ qua {nErr} dòng lỗi, lưu {res.ok} dòng đúng
            </button>
          )}
        </>
      }
    >
      <ErrorBox message={error} onClose={() => setError(null)} />
      <SuccessBox message={done} />
      <input
        type="file"
        accept=".xlsx"
        className="text-xs"
        onChange={(e) => {
          const f = e.target.files?.[0];
          e.target.value = '';
          if (f) doc(f);
        }}
      />
      {res && (
        <>
          <div className="text-xs text-slate-600">
            {res.total} dòng: <b className="text-emerald-600">{res.ok} đúng</b>, <b className="text-rose-600">{nErr} lỗi</b>. Kiểm tra lại ngày trước khi lưu.
          </div>
          <div className="overflow-x-auto">
            <table className="w-full">
              <thead>
                <tr className="border-b border-slate-200">
                  {['Dòng', 'Khách', 'Số PO', 'Ngày đặt', 'STT', 'Hạng mục', 'SL', 'ĐVT', 'Đợt', 'Hạn giao', 'NV kinh doanh', 'CV kế hoạch', 'Chỉ pháp nhân', 'Kết quả'].map((h) => (
                    <th key={h} className={th}>
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {rows.slice(0, 300).map((r) => (
                  <tr key={r.r} className={`border-b border-slate-100 ${res.errors[r.r] ? 'bg-rose-50' : ''}`}>
                    <td className={td}>{r.r}</td>
                    <td className={td}>{r.customer_code}</td>
                    <td className={td}>{r.po_no}</td>
                    <td className={td}>{date(r.po_date)}</td>
                    <td className={td}>{r.line_no}</td>
                    <td className={td}>{r.name}</td>
                    <td className={td}>{r.qty}</td>
                    <td className={td}>{r.unit}</td>
                    <td className={td}>{r.batch_no}</td>
                    <td className={td}>{date(r.due)}</td>
                    <td className={td}>{r.sales}</td>
                    <td className={td}>{r.planner}</td>
                    <td className={td}>{r.legal_only}</td>
                    <td className={`${td} ${res.errors[r.r] ? 'text-rose-700 font-semibold' : 'text-emerald-600'}`}>{res.errors[r.r] || 'Đúng'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {rows.length > 300 && <div className="text-[11px] text-slate-400">Chỉ hiện 300 dòng đầu.</div>}
        </>
      )}
    </Modal>
  );
}
