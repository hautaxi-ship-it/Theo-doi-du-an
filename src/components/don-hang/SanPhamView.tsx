'use client';

// Danh mục sản phẩm (0045): mã SP = BOM; dòng sản phẩm để cấp mã LSX gom; quy cách đóng kiện để tính lấp đầy cont.
import React, { useState } from 'react';
import { Col, DataTable, PageHeader, StatusChip } from '@/components/chung';
import { ErrorBox, Field, Modal, btnPrimary, btnSecondary, fmtNum, inputCls } from '@/components/common/ui';
import { useAction, useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';
import { DONG_SP } from '@/components/ke-hoach/common';
import type { SanPham } from './DuBaoView';

interface Ds {
  can_sua: boolean;
  ds: SanPham[];
  chua_co: { code: string; name: string; unit: string }[];
}
const O: [keyof SanPham, string, boolean?][] = [
  ['code', 'Mã sản phẩm', true],
  ['name', 'Tên sản phẩm', true],
  ['unit', 'ĐVT'],
  ['line', 'Dòng sản phẩm', true],
  ['bo_kien', 'Bộ / kiện'],
  ['kien_20', 'Kiện / cont 20ft'],
  ['kien_40', 'Kiện / cont 40ft'],
];

export function SanPhamView() {
  const { data, error, loading, reload, setError } = useRpc<Ds>('sp_list');
  const [sua, setSua] = useState<Partial<SanPham> | null>(null);
  const act = useAction();
  const so = (id: 'bo_kien' | 'kien_20' | 'kien_40', label: string): Col<SanPham> => ({ id, label, align: 'right', value: (s) => s[id], cell: (s) => (s[id] ? fmtNum(s[id], 2) : '—') });
  const cols: Col<SanPham>[] = [
    { id: 'code', label: 'Mã sản phẩm', value: (s) => s.code, cell: (s) => <b className="whitespace-nowrap">{s.code}</b> },
    { id: 'name', label: 'Tên sản phẩm', value: (s) => s.name, cell: (s) => <span className="block min-w-[160px]">{s.name}</span> },
    { id: 'unit', label: 'ĐVT', value: (s) => s.unit },
    { id: 'line', label: 'Dòng SP', value: (s) => s.line || '', cell: (s) => s.line || '—' },
    so('bo_kien', 'Bộ / kiện'),
    so('kien_20', 'Kiện / 20ft'),
    so('kien_40', 'Kiện / 40ft'),
    { id: 'du', label: 'Quy cách', cell: (s) => (s.bo_kien && s.kien_40 ? <StatusChip tone="xong">Đủ</StatusChip> : <StatusChip tone="cam">Thiếu quy cách đóng kiện</StatusChip>) },
  ];
  return (
    <>
      <PageHeader
        title="Danh mục sản phẩm"
        subtitle="Mỗi mã sản phẩm là một mẫu (một BOM). Hạng mục PO cùng mã mới gom được vào một lệnh."
        actions={
          data?.can_sua && (
            <button type="button" className={btnPrimary} onClick={() => setSua({ unit: 'bộ' })}>
              Thêm sản phẩm
            </button>
          )
        }
      />
      <ErrorBox message={error} onClose={() => setError(null)} />
      {data?.can_sua && data.chua_co.length > 0 && (
        <div className="mb-3 text-xs text-slate-700 flex flex-wrap items-center gap-1.5">
          Mã có trên PO nhưng chưa khai:
          {data.chua_co.slice(0, 20).map((c) => (
            <button key={c.code} type="button" className="border border-slate-300 rounded-full px-2 py-0.5 font-semibold hover:border-blue-500" onClick={() => setSua(c)}>
              + {c.code}
            </button>
          ))}
        </div>
      )}
      <DataTable id="san-pham" rows={data?.ds} columns={cols} rowKey={(s) => s.code} onRowClick={data?.can_sua ? setSua : undefined} exportName="san-pham" loading={loading && !data} empty="Chưa khai sản phẩm nào" />
      {sua && (
        <Modal
          open
          title={data?.ds.some((s) => s.code === sua.code) ? `Sửa ${sua.code}` : 'Thêm sản phẩm'}
          onClose={() => setSua(null)}
          footer={
            <>
              <button type="button" className={btnSecondary} onClick={() => setSua(null)}>
                Bỏ qua
              </button>
              <button type="button" className={btnPrimary} disabled={act.busy || !sua.code || !sua.name || !sua.line} onClick={() => act.run(() => rpc('sp_save', { p: sua })).then((ok) => void (ok && (setSua(null), reload())))}>
                Lưu
              </button>
            </>
          }
        >
          <ErrorBox message={act.error} onClose={() => act.setError(null)} />
          <div className="grid sm:grid-cols-2 gap-2">
            {O.map(([k, l, b]) => (
              <Field key={k} label={l} required={b}>
                {k === 'line' ? (
                  <select className={inputCls} value={sua.line || ''} onChange={(e) => setSua({ ...sua, line: e.target.value })}>
                    <option value="">Chọn…</option>
                    {DONG_SP.map((p) => (
                      <option key={p}>{p}</option>
                    ))}
                  </select>
                ) : (
                  <input className={inputCls} value={String(sua[k] ?? '')} onChange={(e) => setSua({ ...sua, [k]: e.target.value })} />
                )}
              </Field>
            ))}
          </div>
        </Modal>
      )}
    </>
  );
}
