'use client';

// Gán người quét theo điểm quét (0054): dùng đúng cơ chế quyền quét công đoạn của hệ thống cũ (profiles.stages).
import React, { useState } from 'react';
import { Card, EmptyState, KpiStrip, NHA_MAY, PageHeader, PlantBadge, ScopeSwitcher, Skeleton, StatusChip, usePhamVi } from '@/components/chung';
import { ErrorBox, SuccessBox, btnPrimary, btnSecondary, inputCls } from '@/components/common/ui';
import { useAction, useRpc } from '@/components/don-hang/common';
import { rpc } from '@/lib/supabase';
import { cn } from '@/lib/utils';

interface Diem {
  stage: string;
  plant: string | null;
  xuong: string | null;
  cu: boolean;
  n: number;
}
interface Nguoi {
  id: string;
  msnv: string;
  name: string;
  plant: string | null;
  rieng: string[];
  tat_ca: string[];
  quet: boolean | null;
}

export function NguoiQuetView() {
  const pv = usePhamVi();
  const { data, error, loading, reload, setError } = useRpc<{ diem: Diem[]; nguoi: Nguoi[] }>('dq_nhan_su');
  const [tim, setTim] = useState('');
  const [ai, setAi] = useState<string | null>(null);
  const [chon, setChon] = useState<Set<string>>(new Set());
  const [xuong, setXuong] = useState('');
  const [timDiem, setTimDiem] = useState('');
  const [chuaNguoi, setChuaNguoi] = useState(false);
  const [ok, setOk] = useState<string | null>(null);
  const act = useAction();

  const diemPv = (data?.diem || []).filter((d) => !pv.nm || d.plant === pv.nm);
  const nguoi = (data?.nguoi || []).filter((p) => (!pv.nm || !p.plant || p.plant === pv.nm) && `${p.msnv} ${p.name}`.toLowerCase().includes(tim.trim().toLowerCase()));
  const p = data?.nguoi.find((x) => x.id === ai) || null;
  const cacXuong = Array.from(new Set(diemPv.map((d) => d.xuong || 'Khác'))).sort((a, b) => a.localeCompare(b, 'vi'));
  const hien = diemPv.filter(
    (d) => (!xuong || (d.xuong || 'Khác') === xuong) && d.stage.toLowerCase().includes(timDiem.trim().toLowerCase()) && (!chuaNguoi || !d.n)
  );
  const doi = p && (chon.size !== p.rieng.length || p.rieng.some((s) => !chon.has(s)));
  const chonNguoi = (x: Nguoi) => {
    if (doi && !window.confirm('Bỏ các thay đổi chưa lưu?')) return;
    setAi(x.id);
    setChon(new Set(x.rieng));
    setOk(null);
  };
  const the = (id: string, label: string, loc: (d: Diem) => boolean, tone?: 'cam') => {
    const a = diemPv.filter(loc);
    return { id, label, value: a.length, tone: a.length ? tone : undefined, tach: pv.nm ? undefined : NHA_MAY.map((m) => ({ plant: m, value: a.filter((d) => d.plant === m).length })) };
  };

  return (
    <>
      <ScopeSwitcher />
      <PageHeader title="Gán người quét" subtitle="Chọn người, đánh dấu các điểm quét người đó được báo tiến độ. Quản trị viên quét được mọi điểm nên không tính ở đây." />
      <ErrorBox message={error || act.error} onClose={() => (setError(null), act.setError(null))} />
      <SuccessBox message={ok} onClose={() => setOk(null)} />
      <KpiStrip
        loading={!data && loading}
        items={[the('tong', 'Điểm quét', () => true), the('co', 'Đã có người quét', (d) => d.n > 0), the('chua', 'Chưa có người quét', (d) => !d.n, 'cam')]}
      />
      {!data ? (
        <Skeleton />
      ) : (
        <div className="grid md:grid-cols-[280px_1fr] gap-3 items-start">
          <Card className="p-2">
            <input className={inputCls} value={tim} onChange={(e) => setTim(e.target.value)} placeholder="Tìm MSNV, họ tên" aria-label="Tìm nhân sự" />
            {!nguoi.length && <div className="text-xs text-slate-600 p-2">Chưa có nhân sự phù hợp. Tạo tài khoản ở trang Nhân sự.</div>}
            <ul className="mt-2 max-h-56 md:max-h-[60vh] overflow-y-auto divide-y divide-slate-100">
              {nguoi.map((x) => (
                <li key={x.id}>
                  <button type="button" aria-pressed={ai === x.id} onClick={() => chonNguoi(x)} className={cn('w-full text-left text-xs px-2 py-1.5 rounded', ai === x.id ? 'bg-blue-50 ring-1 ring-blue-500' : 'hover:bg-slate-50')}>
                    <span className="flex items-center justify-between gap-2">
                      <b className="text-slate-900 min-w-0 break-words">
                        {x.msnv} · {x.name}
                      </b>
                      {x.plant && <PlantBadge plant={x.plant} />}
                    </span>
                    <span className="text-slate-600">
                      {x.tat_ca.length} điểm{!x.quet && ' · chưa có quyền báo tiến độ'}
                    </span>
                  </button>
                </li>
              ))}
            </ul>
          </Card>
          <Card className="p-3">
            {!p ? (
              <EmptyState text="Chọn một người ở danh sách bên trái" />
            ) : (
              <>
                <div className="flex flex-wrap items-center gap-2 mb-2">
                  <b className="text-xs text-slate-900 mr-auto">
                    {p.msnv} · {p.name}: {chon.size} điểm chọn riêng
                  </b>
                  <button type="button" className={btnSecondary} disabled={!doi || act.busy} onClick={() => setChon(new Set(p.rieng))}>
                    Bỏ thay đổi
                  </button>
                  <button
                    type="button"
                    className={btnPrimary}
                    disabled={!doi || act.busy}
                    onClick={() =>
                      act.run(async () => {
                        await rpc('dq_gan', { p_id: p.id, p_stages: Array.from(chon) });
                        setOk(`Đã lưu điểm quét của ${p.msnv} · ${p.name}.`);
                        await reload();
                      })
                    }
                  >
                    Lưu
                  </button>
                </div>
                {!p.quet && <div className="mb-2 text-xs text-slate-800 bg-amber-50 border border-amber-300 rounded-lg px-3 py-2">Người này chưa có quyền “Báo tiến độ” nên chưa quét được. Cấp quyền ở Phân quyền.</div>}
                <div className="flex flex-wrap items-center gap-2 mb-2">
                  <select className={cn(inputCls, 'max-w-[240px]')} value={xuong} onChange={(e) => setXuong(e.target.value)} aria-label="Lọc theo xưởng">
                    <option value="">Xưởng: tất cả</option>
                    {cacXuong.map((x) => (
                      <option key={x} value={x}>
                        {x}
                      </option>
                    ))}
                  </select>
                  <input className={cn(inputCls, 'max-w-[200px]')} value={timDiem} onChange={(e) => setTimDiem(e.target.value)} placeholder="Tìm điểm quét" aria-label="Tìm điểm quét" />
                  <label className="inline-flex items-center gap-1.5 text-xs text-slate-800">
                    <input type="checkbox" checked={chuaNguoi} onChange={(e) => setChuaNguoi(e.target.checked)} /> Chỉ điểm chưa có người
                  </label>
                  <button type="button" className={btnSecondary} disabled={!hien.length} onClick={() => setChon(new Set([...Array.from(chon), ...hien.map((d) => d.stage)]))}>
                    Chọn cả {hien.length} điểm đang lọc
                  </button>
                </div>
                {!hien.length && <div className="text-xs text-slate-600">Không có điểm quét phù hợp.</div>}
                <ul className="grid sm:grid-cols-2 xl:grid-cols-3 gap-1.5">
                  {hien.map((d) => {
                    const theoNhom = !chon.has(d.stage) && p.tat_ca.includes(d.stage) && !p.rieng.includes(d.stage);
                    return (
                      <li key={d.stage}>
                        <label className={cn('flex items-start gap-2 text-xs border rounded-lg px-2 py-1.5 cursor-pointer', chon.has(d.stage) ? 'border-blue-500 bg-blue-50' : 'border-slate-200')}>
                          <input
                            type="checkbox"
                            className="mt-0.5"
                            checked={chon.has(d.stage)}
                            onChange={(e) => {
                              const s = new Set(chon);
                              if (e.target.checked) s.add(d.stage);
                              else s.delete(d.stage);
                              setChon(s);
                            }}
                          />
                          <span className="min-w-0">
                            <b className="text-slate-900 break-words">{d.stage}</b>
                            <span className="block text-slate-600">
                              {d.plant || 'Bên ngoài'}
                              {d.xuong ? ` · ${d.xuong}` : ''} · {d.n} người quét
                            </span>
                            {d.cu && <StatusChip tone="xam">Điểm cũ</StatusChip>}
                            {theoNhom && <StatusChip tone="xanh">Đang có theo nhóm công đoạn</StatusChip>}
                          </span>
                        </label>
                      </li>
                    );
                  })}
                </ul>
              </>
            )}
          </Card>
        </div>
      )}
    </>
  );
}
