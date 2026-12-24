'use client';

// Danh mục thời gian chuẩn (công đoạn × dòng sản phẩm) và năng lực công đoạn (giờ công / tuần). Nhập tay hoặc từ Excel mẫu.
import React, { useState } from 'react';
import { Download, Upload } from 'lucide-react';
import { Card, EmptyState, PageHeader, PlantBadge, ScopeSwitcher, Skeleton, Tabs, usePhamVi } from '@/components/chung';
import { ErrorBox, SuccessBox, btnSecondary, inputCls } from '@/components/common/ui';
import { td, th, useAction, useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';
import { DONG_SP } from './common';

interface Data {
  stages: { stage: string; plant: string | null; workshop: string | null; hours_week: number | null }[];
  std: { stage: string; line: string; hours_unit: number; wait_days: number }[];
  can_edit: boolean;
}

export function ThoiGianChuanView() {
  const pv = usePhamVi();
  const { data, error, reload, setError } = useRpc<Data>('std_list');
  const [tab, setTab] = useState<'std' | 'cap'>('std');
  const [line, setLine] = useState('SMRM');
  const [ok, setOk] = useState<string | null>(null);
  const act = useAction();
  const stages = (data?.stages || []).filter((s) => !pv.nm || s.plant === pv.nm);
  const std = (s: string) => data?.std.find((t) => t.stage === s && t.line === line);

  const luu = (p: { std?: unknown[]; cap?: unknown[] }) =>
    act.run(async () => {
      const r = await rpc<{ n: number }>('std_put', { p });
      setOk(`Đã lưu ${r.n} dòng.`);
      await reload();
    });

  const mauExcel = async () => {
    const xl = await import('@/lib/dh-excel');
    xl.exportSheets(
      [
        [
          'Thoi gian chuan',
          DONG_SP.filter((l) => l === line).flatMap((l) =>
            stages.map((s) => {
              const t = data!.std.find((z) => z.stage === s.stage && z.line === l);
              return { 'Nhà máy': s.plant || '', 'Công đoạn': s.stage, 'Dòng sản phẩm': l, 'Giờ / sản phẩm': t?.hours_unit ?? '', 'Ngày chờ chuyển': t?.wait_days ?? '' };
            })
          ),
        ],
        ['Nang luc', stages.map((s) => ({ 'Nhà máy': s.plant || '', 'Công đoạn': s.stage, 'Giờ công / tuần': s.hours_week ?? '' }))],
      ],
      `Thoi-gian-chuan-${line}${pv.nm ? `-${pv.nm}` : ''}.xlsx`
    );
  };

  // đọc đúng file mẫu: 2 sheet, ô trống giữ nguyên dữ liệu đang có
  const nhap = (file: File) =>
    act.run(async () => {
      const XLSX = await import('xlsx');
      const wb = XLSX.read(await file.arrayBuffer());
      const doc = (ten: string) => (wb.Sheets[ten] ? XLSX.utils.sheet_to_json<Record<string, unknown>>(wb.Sheets[ten]) : []);
      const txt = (v: unknown) => String(v ?? '').trim();
      const p = {
        std: doc('Thoi gian chuan')
          .filter((r) => txt(r['Giờ / sản phẩm']) !== '')
          .map((r) => ({ stage: txt(r['Công đoạn']), line: txt(r['Dòng sản phẩm']), hours_unit: txt(r['Giờ / sản phẩm']), wait_days: txt(r['Ngày chờ chuyển']) })),
        cap: doc('Nang luc')
          .filter((r) => txt(r['Giờ công / tuần']) !== '')
          .map((r) => ({ stage: txt(r['Công đoạn']), hours_week: txt(r['Giờ công / tuần']) })),
      };
      if (!p.std.length && !p.cap.length) throw new Error('File không có dòng nào để nhập. Dùng đúng file mẫu tải từ trang này.');
      const r = await rpc<{ n: number }>('std_put', { p });
      setOk(`Đã nhập ${r.n} dòng từ Excel.`);
      await reload();
    });

  const O = ({ v, nhan, onSave }: { v: number | null | undefined; nhan: string; onSave: (v: string) => void }) =>
    data?.can_edit ? (
      <input key={`${v}`} aria-label={nhan} inputMode="decimal" defaultValue={v ?? ''} className={cn(inputCls, 'w-28')} onBlur={(e) => e.target.value.trim() !== String(v ?? '') && onSave(e.target.value.trim())} />
    ) : (
      <span className="tabular-nums">{v ?? '—'}</span>
    );

  return (
    <>
      <ScopeSwitcher />
      <PageHeader
        title="Thời gian chuẩn & năng lực"
        subtitle="Dùng để lùi lịch công đoạn và cân tải. Ô trống = xóa giá trị."
        actions={
          <>
            <button type="button" className={btnSecondary} disabled={!data} onClick={mauExcel}>
              <Download className="w-3.5 h-3.5" /> Tải Excel mẫu
            </button>
            {data?.can_edit && (
              <label className={cn(btnSecondary, 'cursor-pointer')}>
                <Upload className="w-3.5 h-3.5" /> Nhập từ Excel
                <input
                  type="file"
                  accept=".xlsx"
                  className="hidden"
                  onChange={(e) => {
                    const f = e.target.files?.[0];
                    e.target.value = '';
                    if (f) nhap(f);
                  }}
                />
              </label>
            )}
          </>
        }
      />
      <ErrorBox message={act.error || error} onClose={() => (act.setError(null), setError(null))} />
      <SuccessBox message={ok} onClose={() => setOk(null)} />
      <Tabs
        value={tab}
        onChange={setTab}
        tabs={[
          { id: 'std', label: 'Thời gian chuẩn' },
          { id: 'cap', label: 'Năng lực công đoạn' },
        ]}
      />
      {tab === 'std' && (
        <label className="inline-flex items-center gap-2 mb-2 text-xs font-semibold text-slate-700">
          Dòng sản phẩm
          <select className={cn(inputCls, 'w-auto')} value={line} onChange={(e) => setLine(e.target.value)}>
            {DONG_SP.map((l) => (
              <option key={l}>{l}</option>
            ))}
          </select>
        </label>
      )}
      {!data ? (
        <Skeleton />
      ) : (
        <Card>
          {!stages.length ? (
            <EmptyState text="Không có công đoạn của nhà máy này" />
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full min-w-[420px]">
                <thead>
                  <tr className="border-b border-slate-200 bg-slate-50">
                    <th className={th}>Công đoạn</th>
                    <th className={th}>Nhà máy</th>
                    {tab === 'std' ? (
                      <>
                        <th className={th}>Giờ / sản phẩm</th>
                        <th className={th}>Ngày chờ chuyển</th>
                      </>
                    ) : (
                      <th className={th}>Giờ công / tuần</th>
                    )}
                  </tr>
                </thead>
                <tbody>
                  {stages.map((s) => {
                    const t = std(s.stage);
                    return (
                      <tr key={`${s.stage}:${line}:${tab}`} className="border-b border-slate-100">
                        <td className={cn(td, 'font-semibold align-middle')}>{s.stage}</td>
                        <td className={cn(td, 'align-middle')}>{s.plant ? <PlantBadge plant={s.plant} /> : '—'}</td>
                        {tab === 'std' ? (
                          <>
                            <td className={td}>
                              <O v={t?.hours_unit} nhan={`Giờ ${s.stage}`} onSave={(v) => luu({ std: [{ stage: s.stage, line, hours_unit: v, wait_days: t?.wait_days ?? 0 }] })} />
                            </td>
                            <td className={td}>
                              {t ? <O v={t.wait_days} nhan={`Ngày chờ ${s.stage}`} onSave={(v) => luu({ std: [{ stage: s.stage, line, hours_unit: t.hours_unit, wait_days: v }] })} /> : '—'}
                            </td>
                          </>
                        ) : (
                          <td className={td}>
                            <O v={s.hours_week} nhan={`Năng lực ${s.stage}`} onSave={(v) => luu({ cap: [{ stage: s.stage, hours_week: v }] })} />
                          </td>
                        )}
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
        </Card>
      )}
    </>
  );
}
