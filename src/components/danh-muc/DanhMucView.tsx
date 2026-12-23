'use client';

import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { RefreshCw, Search } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { CatView, STAGE_KIND_LABEL, StageKind } from '@/types';
import { Badge, Card, Empty, ErrorBox, Loading, PageHeader, Tabs, btnSecondary, inputCls } from '@/components/common/ui';
import { cn } from '@/lib/utils';

type TabId = 'nha-may' | 'cong-doan' | 'nhom' | 'dong-sp' | 'don-vi' | 'quy-trinh';

const KIND_CLS: Record<StageKind, string> = {
  SAN_XUAT: 'bg-blue-50 text-blue-700',
  KHO: 'bg-amber-50 text-amber-700',
  GIAO_HANG: 'bg-emerald-50 text-emerald-700',
  BEN_NGOAI: 'bg-slate-100 text-slate-600',
};

const th = 'px-3 py-2 text-left text-[10px] font-bold text-slate-500 uppercase tracking-wider bg-slate-50 border-b border-slate-200 whitespace-nowrap';
const td = 'px-3 py-2 text-xs text-slate-700 border-b border-slate-100 align-top';

export function DanhMucView() {
  const [data, setData] = useState<CatView | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [tab, setTab] = useState<TabId>('nha-may');
  const [q, setQ] = useState('');
  const [plantFilter, setPlantFilter] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    setErr(null);
    try {
      setData(await rpc<CatView>('cat_view'));
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const groupName = useMemo(() => new Map((data?.groups || []).map((g) => [g.id, g.name])), [data]);
  const needle = q.trim().toLowerCase();

  const stages = useMemo(
    () =>
      (data?.stages || []).filter(
        (s) =>
          (!plantFilter || (s.plant || '') === plantFilter) &&
          (!needle || `${s.name} ${s.fac || ''} ${s.workshop_name || ''}`.toLowerCase().includes(needle))
      ),
    [data, plantFilter, needle]
  );

  if (loading && !data) return <Loading text="Đang tải danh mục…" />;

  return (
    <div>
      <PageHeader
        title="Danh mục sản xuất"
        subtitle="Chỉ xem. Quản trị viên sửa danh mục ở các mốc sau (Thiết lập)."
        actions={
          <button type="button" onClick={() => void load()} className={btnSecondary} disabled={loading}>
            <RefreshCw className={cn('w-3.5 h-3.5', loading && 'animate-spin')} /> Tải lại
          </button>
        }
      />
      <ErrorBox message={err} />
      {data && (
        <>
          <Tabs<TabId>
            value={tab}
            onChange={setTab}
            tabs={[
              { id: 'nha-may', label: 'Nhà máy', count: data.plants.length },
              { id: 'cong-doan', label: 'Công đoạn', count: data.stages.length },
              { id: 'nhom', label: 'Nhóm công đoạn', count: data.groups.length },
              { id: 'dong-sp', label: 'Dòng sản phẩm', count: data.lines.length },
              { id: 'don-vi', label: 'Đơn vị giao nhận', count: data.units.length },
              { id: 'quy-trinh', label: 'Quy trình', count: data.processes.length },
            ]}
          />

          {tab === 'nha-may' && (
            <div className="grid gap-4 xl:grid-cols-2">
              <Card className="overflow-x-auto">
                <div className="px-4 py-3 text-xs font-bold text-slate-800 border-b border-slate-100">Nhà máy chuẩn (7 mã)</div>
                <table className="w-full">
                  <thead>
                    <tr>
                      <th className={th}>Mã</th>
                      <th className={th}>Tên</th>
                      <th className={th}>Loại</th>
                      <th className={th}>Tên tương đương</th>
                    </tr>
                  </thead>
                  <tbody>
                    {data.plants.map((p) => (
                      <tr key={p.code}>
                        <td className={cn(td, 'font-bold text-slate-900')}>{p.code}</td>
                        <td className={td}>{p.name}</td>
                        <td className={td}>
                          {p.internal ? <Badge className="bg-blue-50 text-blue-700">Nội bộ · theo dõi chi tiết</Badge> : <Badge>Bên ngoài</Badge>}
                        </td>
                        <td className={td}>
                          <div className="space-y-0.5">
                            {p.aliases.map((a) => (
                              <div key={a.alias} className="text-[11px]">
                                {a.alias}
                                {a.workshop && <span className="text-indigo-600 font-semibold"> → xưởng {a.workshop_name || a.workshop}</span>}
                              </div>
                            ))}
                          </div>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </Card>
              <Card className="overflow-x-auto">
                <div className="px-4 py-3 text-xs font-bold text-slate-800 border-b border-slate-100">
                  Tên nhà máy trong danh mục công đoạn (stage_groups) → mã chuẩn
                </div>
                <table className="w-full">
                  <thead>
                    <tr>
                      <th className={th}>Tên đang dùng</th>
                      <th className={th}>Mã chuẩn</th>
                      <th className={th}>Xưởng</th>
                    </tr>
                  </thead>
                  <tbody>
                    {data.fac_names.length === 0 && (
                      <tr>
                        <td className={td} colSpan={3}>
                          <Empty text="Chưa có danh sách nhà máy trong stage_groups." />
                        </td>
                      </tr>
                    )}
                    {data.fac_names.map((f) => (
                      <tr key={f.name}>
                        <td className={td}>{f.name}</td>
                        <td className={cn(td, 'font-bold')}>{f.plant || <span className="text-rose-600">Chưa ánh xạ</span>}</td>
                        <td className={td}>{f.workshop || '—'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
                <div className="px-4 py-3 text-[11px] text-slate-500 leading-relaxed">
                  Chuyển giữa THCK và Xưởng Dân dụng (cùng mã THCK) không tính là chuyển nhà máy: không IO, không hóa đơn, vẫn ghi giao nhận.
                </div>
              </Card>
            </div>
          )}

          {tab === 'cong-doan' && (
            <Card className="overflow-x-auto">
              <div className="flex flex-wrap gap-2 p-3 border-b border-slate-100">
                <div className="relative w-64">
                  <Search className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 top-1/2 -translate-y-1/2" />
                  <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Tìm công đoạn…" className={cn(inputCls, 'pl-8')} />
                </div>
                <select value={plantFilter} onChange={(e) => setPlantFilter(e.target.value)} className={cn(inputCls, 'w-44')}>
                  <option value="">Tất cả nhà máy</option>
                  {data.plants.map((p) => (
                    <option key={p.code} value={p.code}>
                      {p.code}
                    </option>
                  ))}
                </select>
                <span className="text-[11px] text-slate-400 self-center">{stages.length} công đoạn</span>
              </div>
              <table className="w-full">
                <thead>
                  <tr>
                    <th className={th}>Công đoạn</th>
                    <th className={th}>Nhà máy (tên đang dùng)</th>
                    <th className={th}>Mã NM</th>
                    <th className={th}>Xưởng</th>
                    <th className={th}>Nhóm</th>
                    <th className={th}>Loại</th>
                  </tr>
                </thead>
                <tbody>
                  {stages.map((s) => (
                    <tr key={s.name}>
                      <td className={cn(td, 'font-semibold text-slate-900')}>{s.name}</td>
                      <td className={td}>{s.fac || <span className="text-rose-600">Chưa gán nhà máy</span>}</td>
                      <td className={cn(td, 'font-bold')}>{s.plant || '—'}</td>
                      <td className={td}>{s.workshop_name || '—'}</td>
                      <td className={td}>{(s.group && groupName.get(s.group)) || '—'}</td>
                      <td className={td}>
                        <Badge className={KIND_CLS[s.kind]}>{STAGE_KIND_LABEL[s.kind]}</Badge>
                        {s.kind !== s.kind_auto && <span className="text-[10px] text-slate-400 ml-1">(sửa tay)</span>}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {stages.length === 0 && <Empty text="Không có công đoạn phù hợp." />}
            </Card>
          )}

          {tab === 'nhom' && (
            <Card className="overflow-x-auto">
              <table className="w-full">
                <thead>
                  <tr>
                    <th className={th}>Nhóm công đoạn</th>
                    <th className={th}>Số công đoạn</th>
                    <th className={th}>Các công đoạn</th>
                  </tr>
                </thead>
                <tbody>
                  {data.groups.map((g) => (
                    <tr key={g.id}>
                      <td className={cn(td, 'font-semibold text-slate-900')}>{g.name}</td>
                      <td className={td}>{g.n_stages}</td>
                      <td className={td}>
                        {data.stages
                          .filter((s) => s.group === g.id)
                          .map((s) => s.name)
                          .join(' · ') || '—'}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {data.groups.length === 0 && <Empty text="Chưa có nhóm công đoạn." />}
            </Card>
          )}

          {tab === 'dong-sp' && (
            <div className="grid gap-4 xl:grid-cols-2">
              <Card className="overflow-x-auto">
                <div className="px-4 py-3 text-xs font-bold text-slate-800 border-b border-slate-100">12 dòng sản phẩm (phần thứ 2 của mã LSX)</div>
                <table className="w-full">
                  <thead>
                    <tr>
                      <th className={th}>Mã</th>
                      <th className={th}>Tên</th>
                    </tr>
                  </thead>
                  <tbody>
                    {data.lines.map((l) => (
                      <tr key={l.code}>
                        <td className={cn(td, 'font-bold text-slate-900')}>{l.code}</td>
                        <td className={td}>{l.name}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
                <div className="px-4 py-3 text-[11px] text-slate-500 leading-relaxed">
                  Mã LSX: <b>[Đầu mối]-[Dòng SP]-[YYYYMM]-[STT]-[Loại]</b>, ví dụ <code className="font-mono">TBCD-SMRM-202612-0005-L</code>. STT do máy chủ cấp,
                  chung cả khối, đánh lại từ 0001 mỗi tháng.
                </div>
              </Card>
              <Card className="overflow-x-auto">
                <div className="px-4 py-3 text-xs font-bold text-slate-800 border-b border-slate-100">Đối chiếu mã hạng mục cũ → dòng sản phẩm</div>
                <table className="w-full">
                  <thead>
                    <tr>
                      <th className={th}>Mã cũ</th>
                      <th className={th}>Dòng SP</th>
                      <th className={th}>Ghi chú</th>
                    </tr>
                  </thead>
                  <tbody>
                    {data.cat_map.map((m) => (
                      <tr key={m.old_code}>
                        <td className={cn(td, 'font-bold')}>{m.old_code}</td>
                        <td className={td}>
                          {m.new_code} <span className="text-slate-400">· {data.lines.find((l) => l.code === m.new_code)?.name}</span>
                        </td>
                        <td className={td}>{m.note || '—'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
                <div className="px-4 py-3 text-[11px] text-slate-500">Mã cũ chưa có trong bảng sẽ được liệt kê để người dùng quyết định khi chuyển dữ liệu.</div>
              </Card>
            </div>
          )}

          {tab === 'don-vi' && (
            <Card className="overflow-x-auto">
              <table className="w-full">
                <thead>
                  <tr>
                    <th className={th}>#</th>
                    <th className={th}>Đơn vị</th>
                    <th className={th}>Mã số thuế</th>
                  </tr>
                </thead>
                <tbody>
                  {data.units.map((u, i) => (
                    <tr key={`${u.name}-${i}`}>
                      <td className={cn(td, 'text-slate-400')}>{i + 1}</td>
                      <td className={cn(td, 'font-semibold text-slate-900')}>{u.name}</td>
                      <td className={td}>{(u.tax as string) || '—'}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {data.units.length === 0 && <Empty text="Chưa có đơn vị giao nhận." />}
            </Card>
          )}

          {tab === 'quy-trinh' && (
            <Card className="overflow-x-auto">
              <table className="w-full">
                <thead>
                  <tr>
                    <th className={th}>Quy trình</th>
                    <th className={th}>Trình tự công đoạn</th>
                  </tr>
                </thead>
                <tbody>
                  {data.processes.map((p) => (
                    <tr key={p.id}>
                      <td className={cn(td, 'font-semibold text-slate-900 whitespace-nowrap')}>{p.name}</td>
                      <td className={td}>
                        <div className="flex flex-wrap items-center gap-1">
                          {p.stages.map((s, i) => (
                            <React.Fragment key={`${s}-${i}`}>
                              {i > 0 && <span className="text-slate-300">→</span>}
                              <Badge className="bg-slate-100 text-slate-700">{s}</Badge>
                            </React.Fragment>
                          ))}
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {data.processes.length === 0 && <Empty text="Chưa có quy trình." />}
            </Card>
          )}
        </>
      )}
    </div>
  );
}
