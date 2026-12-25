'use client';

import React, { useEffect, useMemo, useState } from 'react';
import { ArrowDown, ArrowUp, ChevronLeft, ChevronRight, Columns3, FileSpreadsheet } from 'lucide-react';
import { btnSecondary, inputCls } from '@/components/common/ui';
import { cn } from '@/lib/utils';
import { EmptyState, Skeleton } from './badges';
import { useLuu } from './luu';
import { usePhamVi } from './pham-vi';

export interface Col<R> {
  id: string;
  label: string;
  /** giá trị để sắp xếp và xuất Excel; không có thì cột không sắp xếp / không xuất */
  value?: (r: R) => string | number | null | undefined;
  cell?: (r: R) => React.ReactNode;
  /** giá trị xuất Excel khi khác value (ví dụ ngày dạng dd/mm/yyyy) */
  export?: (r: R) => string | number | null | undefined;
  align?: 'right';
  /** mặc định ẩn */
  hidden?: boolean;
  className?: string;
}

export function DataTable<R>({
  id,
  rows,
  columns,
  rowKey,
  onRowClick,
  rowClass,
  exportName,
  groupBy,
  initialSort,
  pageSize = 25,
  loading,
  empty = 'Không có dữ liệu',
  actions,
  plantOf,
  may,
}: {
  /** khóa để nhớ cột hiển thị */
  id: string;
  rows: R[] | null | undefined;
  columns: Col<R>[];
  rowKey: (r: R) => React.Key;
  onRowClick?: (r: R) => void;
  /** có tên tệp thì hiện nút Xuất Excel (xuất đúng các dòng đang lọc, các cột đang hiện) */
  exportName?: string;
  groupBy?: (r: R) => string;
  initialSort?: { id: string; desc?: boolean };
  pageSize?: number;
  loading?: boolean;
  empty?: string;
  /** nút phụ ở mỗi dòng */
  actions?: (r: R) => React.ReactNode;
  /** tô nổi dòng cần chú ý */
  rowClass?: (r: R) => string;
  /** nhà máy của dòng: file Excel luôn có cột Nhà máy và tách được mỗi nhà máy một sheet */
  plantOf?: (r: R) => string | string[];
  /** phân trang ở máy chủ: rows là đúng một trang đã lọc + sắp xếp; tatCa lấy mọi dòng đang lọc để xuất Excel */
  may?: {
    tong: number;
    trang: number;
    setTrang: (p: number) => void;
    sort: { id: string; desc?: boolean } | null;
    setSort: React.Dispatch<React.SetStateAction<{ id: string; desc?: boolean } | null>>;
    tatCa: () => Promise<R[]>;
  };
}) {
  const [an, setAn] = useLuu<Record<string, boolean>>(`${id}:cot`, {});
  const [sortTai, setSortTai] = useState<{ id: string; desc?: boolean } | null>(initialSort || null);
  const [pageTai, setPageTai] = useState(0);
  const sort = may ? may.sort : sortTai;
  const setSort = may ? may.setSort : setSortTai;
  const page = may ? may.trang : pageTai;
  const setPage = may ? may.setTrang : setPageTai;
  const [chon, setChon] = useState(false);
  const [kieuXuat, setKieuXuat] = useState(false);
  const pv = usePhamVi();
  const cols = columns.filter((c) => !(an[c.id] ?? c.hidden));

  const sorted = useMemo(() => {
    const out = [...(rows || [])];
    const c = may ? undefined : columns.find((x) => x.id === sort?.id);
    if (c?.value) {
      const d = sort!.desc ? -1 : 1;
      out.sort((a, b) => {
        const x = c.value!(a);
        const y = c.value!(b);
        if (x === y) return 0;
        if (x === null || x === undefined || x === '') return 1; // ô trống luôn ở cuối
        if (y === null || y === undefined || y === '') return -1;
        return d * (typeof x === 'number' && typeof y === 'number' ? x - y : String(x).localeCompare(String(y), 'vi', { numeric: true }));
      });
    }
    if (groupBy) out.sort((a, b) => groupBy(a).localeCompare(groupBy(b), 'vi', { numeric: true }));
    return out;
  }, [rows, columns, sort, groupBy]);

  const tong = may ? may.tong : sorted.length;
  const pages = Math.max(1, Math.ceil(tong / pageSize));
  useEffect(() => {
    if (!may) setPageTai(0);
  }, [rows?.length]); // eslint-disable-line react-hooks/exhaustive-deps
  const p = Math.min(page, pages - 1);
  const shown = may ? sorted : sorted.slice(p * pageSize, (p + 1) * pageSize);

  const tachSheet = !!plantOf && !pv.nm && pv.duoc.length > 1;
  const xuat = async (moiNm = false) => {
    setKieuXuat(false);
    const xl = await import('@/lib/dh-excel');
    const ex = cols.filter((c) => c.export || c.value);
    const nmCua = (r: R) => ([] as string[]).concat(plantOf?.(r) || []);
    const dong = (r: R) => {
      const o = Object.fromEntries(ex.map((c) => [c.label, (c.export || c.value)!(r) ?? '']));
      if (plantOf && !ex.some((c) => c.label === 'Nhà máy')) o['Nhà máy'] = nmCua(r).join(', ');
      return o;
    };
    const het = may ? await may.tatCa() : sorted;
    const ten = `${exportName}${plantOf && pv.nm ? `-${pv.nm}` : ''}-${new Date().toLocaleDateString('en-CA')}.xlsx`;
    if (moiNm) xl.exportSheets(pv.duoc.map((p) => [p, het.filter((r) => nmCua(r).includes(p)).map(dong)]), ten);
    else xl.exportSheet(het.map(dong), 'Du lieu', ten);
  };
  const show = (c: Col<R>, r: R) => (c.cell ? c.cell(r) : c.value?.(r));
  const nhom = (r: R, i: number) => (groupBy && (i === 0 || groupBy(shown[i - 1]) !== groupBy(r)) ? groupBy(r) : null);

  return (
    <div className="bg-white border border-slate-200 rounded-xl shadow-2xs">
      <div className="flex items-center justify-between gap-2 px-3 py-2 border-b border-slate-100">
        <span className="text-[11px] text-slate-500">{loading && !rows ? 'Đang tải…' : `${tong} dòng`}</span>
        <span className="flex gap-2 items-center">
          <span className="relative hidden md:block">
            <button type="button" className={btnSecondary} onClick={() => setChon(!chon)} aria-expanded={chon}>
              <Columns3 className="w-3.5 h-3.5" /> Cột
            </button>
            {chon && (
              <>
                <span className="fixed inset-0 z-20" onClick={() => setChon(false)} />
                <span className="absolute right-0 mt-1 z-30 w-56 max-h-72 overflow-y-auto bg-white border border-slate-200 rounded-xl shadow-xl p-2 block">
                  {columns.map((c, i) => (
                    <label key={c.id} className="flex items-center gap-2 px-1.5 py-1 text-xs">
                      <input type="checkbox" disabled={i === 0} checked={!(an[c.id] ?? c.hidden)} onChange={(e) => setAn({ ...an, [c.id]: !e.target.checked })} />
                      {c.label}
                    </label>
                  ))}
                </span>
              </>
            )}
          </span>
          {exportName && (
            <span className="relative">
              <button type="button" className={btnSecondary} disabled={!sorted.length} aria-expanded={tachSheet ? kieuXuat : undefined} onClick={() => (tachSheet ? setKieuXuat(!kieuXuat) : xuat())}>
                <FileSpreadsheet className="w-3.5 h-3.5" /> Xuất Excel
              </button>
              {kieuXuat && (
                <>
                  <span className="fixed inset-0 z-20" onClick={() => setKieuXuat(false)} />
                  <span className="absolute right-0 mt-1 z-30 w-52 bg-white border border-slate-200 rounded-xl shadow-xl p-1 flex flex-col">
                    <button type="button" className="text-left text-xs px-2 py-1.5 rounded hover:bg-slate-50" onClick={() => xuat()}>
                      Một sheet (có cột Nhà máy)
                    </button>
                    <button type="button" className="text-left text-xs px-2 py-1.5 rounded hover:bg-slate-50" onClick={() => xuat(true)}>
                      Mỗi nhà máy một sheet
                    </button>
                  </span>
                </>
              )}
            </span>
          )}
        </span>
      </div>

      {loading && !rows ? (
        <Skeleton />
      ) : sorted.length === 0 ? (
        <EmptyState text={empty} />
      ) : (
        <>
          {/* Máy tính: bảng, tiêu đề cố định */}
          <div className="hidden md:block overflow-auto max-h-[65vh]">
            <table className="w-full">
              <thead className="sticky top-0 z-10">
                <tr>
                  {cols.map((c) => (
                    <th key={c.id} className={cn('bg-slate-50 border-b border-slate-200 px-2 py-2 text-[10px] font-bold text-slate-500 uppercase tracking-wider whitespace-nowrap', c.align === 'right' ? 'text-right' : 'text-left')}>
                      {c.value ? (
                        <button type="button" className="inline-flex items-center gap-1 uppercase font-bold" onClick={() => setSort((s) => (s?.id === c.id ? { id: c.id, desc: !s.desc } : { id: c.id }))}>
                          {c.label}
                          {sort?.id === c.id && (sort.desc ? <ArrowDown className="w-3 h-3" /> : <ArrowUp className="w-3 h-3" />)}
                        </button>
                      ) : (
                        c.label
                      )}
                    </th>
                  ))}
                  {actions && <th className="sticky right-0 bg-slate-50 border-b border-slate-200" />}
                </tr>
              </thead>
              <tbody>
                {shown.map((r, i) => (
                  <React.Fragment key={rowKey(r)}>
                    {nhom(r, i) !== null && (
                      <tr>
                        <td colSpan={cols.length + (actions ? 1 : 0)} className="px-3 py-1.5 bg-blue-50 text-[11px] font-bold text-slate-700">
                          {nhom(r, i)}
                        </td>
                      </tr>
                    )}
                    <tr
                      className={cn('border-b border-slate-100', onRowClick && 'cursor-pointer hover:bg-slate-50', rowClass?.(r))}
                      onClick={() => onRowClick?.(r)}
                      tabIndex={onRowClick ? 0 : undefined}
                      onKeyDown={(e) => e.key === 'Enter' && onRowClick?.(r)}
                    >
                      {cols.map((c) => (
                        <td key={c.id} className={cn('px-2 py-2 text-xs text-slate-700 align-top', c.align === 'right' && 'text-right', c.className)}>
                          {show(c, r)}
                        </td>
                      ))}
                      {actions && (
                        <td className="sticky right-0 bg-white border-l border-slate-100 px-2 py-1.5 align-top text-right whitespace-nowrap" onClick={(e) => e.stopPropagation()}>
                          {actions(r)}
                        </td>
                      )}
                    </tr>
                  </React.Fragment>
                ))}
              </tbody>
            </table>
          </div>
          {/* Điện thoại: thẻ */}
          <div className="md:hidden divide-y divide-slate-100">
            {shown.map((r, i) => (
              <React.Fragment key={rowKey(r)}>
                {nhom(r, i) !== null && <div className="px-3 py-1.5 bg-blue-50 text-[11px] font-bold text-slate-700">{nhom(r, i)}</div>}
                <div className={cn('p-3 space-y-1', onRowClick && 'cursor-pointer', rowClass?.(r))} onClick={() => onRowClick?.(r)}>
                  <div className="text-xs text-slate-800">{show(cols[0], r)}</div>
                  {cols.slice(1).map((c) => (
                    <div key={c.id} className="flex gap-2 text-xs">
                      <span className="w-24 shrink-0 text-[11px] text-slate-400">{c.label}</span>
                      <div className="min-w-0 flex-1 text-slate-700">{show(c, r)}</div>
                    </div>
                  ))}
                  {actions && (
                    <div className="flex flex-wrap gap-2 pt-1" onClick={(e) => e.stopPropagation()}>
                      {actions(r)}
                    </div>
                  )}
                </div>
              </React.Fragment>
            ))}
          </div>
          {pages > 1 && (
            <div className="flex items-center justify-end gap-2 px-3 py-2 border-t border-slate-100 text-[11px] text-slate-500">
              <span>
                Trang {p + 1}/{pages}
              </span>
              <button type="button" className={btnSecondary} disabled={p === 0} onClick={() => setPage(p - 1)} aria-label="Trang trước">
                <ChevronLeft className="w-3.5 h-3.5" />
              </button>
              <button type="button" className={btnSecondary} disabled={p >= pages - 1} onClick={() => setPage(p + 1)} aria-label="Trang sau">
                <ChevronRight className="w-3.5 h-3.5" />
              </button>
              <select className={cn(inputCls, 'w-auto')} aria-label="Chọn trang" value={p} onChange={(e) => setPage(Number(e.target.value))}>
                {Array.from({ length: pages }, (_, i) => (
                  <option key={i} value={i}>
                    {i + 1}
                  </option>
                ))}
              </select>
            </div>
          )}
        </>
      )}
    </div>
  );
}
