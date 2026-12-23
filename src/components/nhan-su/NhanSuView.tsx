'use client';

import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { KeyRound, Loader2, Lock, LockOpen, Pencil, RefreshCw, Search, UserPlus } from 'lucide-react';
import { rpc } from '@/lib/supabase';
import { useAuth } from '@/context/AuthContext';
import { chiChuSo, laMsnvHopLe, tenNguoiDung } from '@/lib/msnv';
import { IO_TITLE_OPTIONS, NhanSuList, NhanSuRow, PLANT_OPTIONS, PlantCode, ioTitleLabel, plantLabel } from '@/types';
import {
  Badge,
  Card,
  Empty,
  ErrorBox,
  Field,
  Loading,
  Modal,
  PageHeader,
  SuccessBox,
  btnDanger,
  btnPrimary,
  btnSecondary,
  inputCls,
} from '@/components/common/ui';
import { cn } from '@/lib/utils';

const th = 'px-3 py-2 text-left text-[10px] font-bold text-slate-500 uppercase tracking-wider bg-slate-50 border-b border-slate-200 whitespace-nowrap';
const td = 'px-3 py-2 text-xs text-slate-700 border-b border-slate-100 align-middle';

interface FormState {
  msnv: string;
  full_name: string;
  plant: PlantCode;
  cv: string;
  io_title: string;
  /** phạm vi xem số liệu cấp riêng; rỗng = theo nhà máy */
  xem: string[];
}

type Confirm = { kind: 'lock' | 'unlock' | 'reset'; row: NhanSuRow } | null;

export function NhanSuView() {
  const { profile } = useAuth();
  const [data, setData] = useState<NhanSuList | null>(null);
  const [loading, setLoading] = useState(true);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [q, setQ] = useState('');
  const [plantF, setPlantF] = useState('');

  const [formOpen, setFormOpen] = useState<'create' | 'edit' | null>(null);
  const [editId, setEditId] = useState<string | null>(null);
  const [form, setForm] = useState<FormState>({ msnv: '', full_name: '', plant: 'THCK', cv: 'nv', io_title: '', xem: [] });
  const [formErr, setFormErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [confirm, setConfirm] = useState<Confirm>(null);

  const load = useCallback(async () => {
    setLoading(true);
    setErr(null);
    try {
      setData(await rpc<NhanSuList>('nv_list'));
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const rows = useMemo(() => {
    const n = q.trim().toLowerCase();
    return (data?.rows || []).filter(
      (r) => (!plantF || r.plant === plantF) && (!n || `${r.msnv} ${r.full_name} ${r.cv_name || ''}`.toLowerCase().includes(n))
    );
  }, [data, q, plantF]);

  const replaceRow = (r: NhanSuRow) =>
    setData((d) => (d ? { ...d, rows: d.rows.some((x) => x.id === r.id) ? d.rows.map((x) => (x.id === r.id ? r : x)) : [...d.rows, r] } : d));

  const openCreate = () => {
    setForm({ msnv: '', full_name: '', plant: 'THCK', cv: 'nv', io_title: '', xem: [] });
    setFormErr(null);
    setEditId(null);
    setFormOpen('create');
  };
  const openEdit = (r: NhanSuRow) => {
    setForm({ msnv: r.msnv, full_name: r.full_name, plant: r.plant, cv: r.cv || 'nv', io_title: r.io_title || '', xem: r.xem_nm || [] });
    setFormErr(null);
    setEditId(r.id);
    setFormOpen('edit');
  };

  const save = async () => {
    setFormErr(null);
    if (formOpen === 'create' && !laMsnvHopLe(form.msnv)) return setFormErr('MSNV chỉ gồm chữ số (3–20 chữ số).');
    if (!form.full_name.trim()) return setFormErr('Chưa nhập họ tên.');
    if (!form.cv) return setFormErr('Chưa chọn chức vụ.');
    setBusy(true);
    try {
      const payload = { full_name: form.full_name.trim(), plant: form.plant, cv: form.cv, io_title: form.io_title || null };
      if (formOpen === 'create') {
        let r = await rpc<NhanSuRow>('nv_create', { p: { ...payload, msnv: form.msnv } });
        if (form.xem.length) r = await rpc<NhanSuRow>('nv_xem_put', { p_id: r.id, p_nm: form.xem });
        replaceRow(r);
        setOk(`Đã tạo tài khoản ${tenNguoiDung(r.msnv, r.full_name)}. Mật khẩu ban đầu: MSNV + 123 — người dùng phải đổi ở lần đăng nhập đầu.`);
      } else if (editId) {
        let r = await rpc<NhanSuRow>('nv_update', { p_id: editId, p: payload });
        const moi = form.xem.length ? [...form.xem].sort() : null;
        if (JSON.stringify(moi) !== JSON.stringify(r.xem_nm ? [...r.xem_nm].sort() : null)) r = await rpc<NhanSuRow>('nv_xem_put', { p_id: editId, p_nm: moi });
        replaceRow(r);
        setOk(`Đã cập nhật ${tenNguoiDung(r.msnv, r.full_name)}.`);
      }
      setFormOpen(null);
    } catch (e) {
      setFormErr((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  const doConfirm = async () => {
    if (!confirm) return;
    setBusy(true);
    setErr(null);
    try {
      const { kind, row } = confirm;
      if (kind === 'reset') {
        const r = await rpc<NhanSuRow>('nv_reset_pw', { p_id: row.id });
        replaceRow(r);
        setOk(`Đã đặt lại mật khẩu của ${tenNguoiDung(r.msnv, r.full_name)} về MSNV + 123. Người dùng phải đổi mật khẩu khi đăng nhập.`);
      } else {
        const r = await rpc<NhanSuRow>('nv_set_lock', { p_id: row.id, p_lock: kind === 'lock' });
        replaceRow(r);
        setOk(`${kind === 'lock' ? 'Đã khóa' : 'Đã mở khóa'} tài khoản ${tenNguoiDung(r.msnv, r.full_name)}.`);
      }
      setConfirm(null);
    } catch (e) {
      setErr((e as Error).message);
      setConfirm(null);
    } finally {
      setBusy(false);
    }
  };

  if (loading && !data) return <Loading text="Đang tải danh sách nhân sự…" />;

  return (
    <div className="space-y-4">
      <PageHeader
        title="Nhân sự"
        subtitle="Tài khoản đăng nhập bằng MSNV. Chỉ quản trị viên thấy và dùng trang này. Phân quyền chi tiết, nhập từ Excel làm ở Mốc 8."
        actions={
          <>
            <button type="button" onClick={() => void load()} className={btnSecondary} disabled={loading}>
              <RefreshCw className={cn('w-3.5 h-3.5', loading && 'animate-spin')} /> Tải lại
            </button>
            <button type="button" onClick={openCreate} className={btnPrimary}>
              <UserPlus className="w-3.5 h-3.5" /> Thêm nhân sự
            </button>
          </>
        }
      />
      <ErrorBox message={err} onClose={() => setErr(null)} />
      <SuccessBox message={ok} onClose={() => setOk(null)} />

      <Card className="overflow-hidden">
        <div className="flex flex-wrap gap-2 p-3 border-b border-slate-100 items-center">
          <div className="relative w-72">
            <Search className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 top-1/2 -translate-y-1/2" />
            <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Tìm MSNV, họ tên, chức vụ…" className={cn(inputCls, 'pl-8')} />
          </div>
          <select value={plantF} onChange={(e) => setPlantF(e.target.value)} className={cn(inputCls, 'w-48')}>
            <option value="">Tất cả nhà máy</option>
            {PLANT_OPTIONS.map((p) => (
              <option key={p.code} value={p.code}>
                {p.label}
              </option>
            ))}
          </select>
          <span className="text-[11px] text-slate-400">{rows.length} tài khoản</span>
        </div>
        <div className="overflow-x-auto">
          <table className="w-full">
            <thead>
              <tr>
                <th className={th}>MSNV</th>
                <th className={th}>Họ tên</th>
                <th className={th}>Nhà máy</th>
                <th className={th}>Chức vụ</th>
                <th className={th}>Chức danh duyệt IO</th>
                <th className={th}>Trạng thái</th>
                <th className={cn(th, 'text-right')}>Thao tác</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => {
                const self = r.id === profile?.id;
                return (
                  <tr key={r.id} className={cn('hover:bg-slate-50/60', r.locked && 'opacity-60')}>
                    <td className={cn(td, 'font-mono font-bold text-slate-900')}>{r.msnv}</td>
                    <td className={cn(td, 'font-semibold')}>
                      {r.full_name || '—'}
                      {self && <span className="text-[10px] text-blue-600 ml-1">(bạn)</span>}
                    </td>
                    <td className={td}>{plantLabel(r.plant)}</td>
                    <td className={td}>{r.cv_name || r.cv || '—'}</td>
                    <td className={td}>{ioTitleLabel(r.io_title)}</td>
                    <td className={td}>
                      <div className="flex flex-wrap gap-1">
                        {r.locked ? <Badge className="bg-rose-50 text-rose-700">Đã khóa</Badge> : <Badge className="bg-emerald-50 text-emerald-700">Hoạt động</Badge>}
                        {r.must_change_pw && <Badge className="bg-amber-50 text-amber-700">Chờ đổi mật khẩu</Badge>}
                      </div>
                    </td>
                    <td className={cn(td, 'text-right whitespace-nowrap')}>
                      <div className="inline-flex gap-1">
                        <button type="button" onClick={() => openEdit(r)} className="p-1.5 rounded-md text-slate-500 hover:text-blue-700 hover:bg-blue-50" title="Sửa">
                          <Pencil className="w-3.5 h-3.5" />
                        </button>
                        {!self && r.msnv_ok && (
                          <button
                            type="button"
                            onClick={() => setConfirm({ kind: 'reset', row: r })}
                            className="p-1.5 rounded-md text-slate-500 hover:text-amber-700 hover:bg-amber-50"
                            title="Đặt lại mật khẩu"
                          >
                            <KeyRound className="w-3.5 h-3.5" />
                          </button>
                        )}
                        {!self && (
                          <button
                            type="button"
                            onClick={() => setConfirm({ kind: r.locked ? 'unlock' : 'lock', row: r })}
                            className={cn(
                              'p-1.5 rounded-md text-slate-500',
                              r.locked ? 'hover:text-emerald-700 hover:bg-emerald-50' : 'hover:text-rose-700 hover:bg-rose-50'
                            )}
                            title={r.locked ? 'Mở khóa' : 'Khóa'}
                          >
                            {r.locked ? <LockOpen className="w-3.5 h-3.5" /> : <Lock className="w-3.5 h-3.5" />}
                          </button>
                        )}
                      </div>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
          {rows.length === 0 && <Empty text="Không có tài khoản phù hợp." />}
        </div>
      </Card>

      <Modal
        open={formOpen !== null}
        title={formOpen === 'create' ? 'Thêm nhân sự' : `Sửa nhân sự ${form.msnv}`}
        onClose={() => !busy && setFormOpen(null)}
        footer={
          <>
            <button type="button" onClick={() => setFormOpen(null)} className={btnSecondary} disabled={busy}>
              Hủy
            </button>
            <button type="button" onClick={() => void save()} className={btnPrimary} disabled={busy}>
              {busy && <Loader2 className="w-3.5 h-3.5 animate-spin" />}
              {formOpen === 'create' ? 'Tạo tài khoản' : 'Lưu'}
            </button>
          </>
        }
      >
        <ErrorBox message={formErr} />
        <Field label="MSNV" required hint={formOpen === 'create' ? 'Chỉ chữ số. Mật khẩu ban đầu = MSNV + 123, người dùng phải đổi ở lần đăng nhập đầu.' : 'Không đổi được MSNV.'}>
          <input
            value={form.msnv}
            disabled={formOpen === 'edit'}
            inputMode="numeric"
            onChange={(e) => setForm((o) => ({ ...o, msnv: chiChuSo(e.target.value) }))}
            placeholder="Ví dụ: 205316"
            className={cn(inputCls, 'font-mono')}
          />
        </Field>
        <Field label="Họ tên" required>
          <input value={form.full_name} onChange={(e) => setForm((o) => ({ ...o, full_name: e.target.value }))} className={inputCls} />
        </Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label="Nhà máy" required>
            <select value={form.plant} onChange={(e) => setForm((o) => ({ ...o, plant: e.target.value as PlantCode }))} className={inputCls}>
              {PLANT_OPTIONS.map((p) => (
                <option key={p.code} value={p.code}>
                  {p.label}
                </option>
              ))}
            </select>
          </Field>
          <Field label="Chức vụ (phân quyền)" required>
            <select value={form.cv} onChange={(e) => setForm((o) => ({ ...o, cv: e.target.value }))} className={inputCls}>
              {(data?.roles || []).map((r) => (
                <option key={r.cv} value={r.cv}>
                  {r.name}
                </option>
              ))}
            </select>
          </Field>
        </div>
        <Field label="Được xem số liệu nhà máy" hint="Không tick ô nào: theo nhà máy ở trên (Khối xem cả 3). Đủ 3 nhà máy mới xem được Toàn khối. Quản trị viên luôn xem tất cả.">
          <div className="flex flex-wrap gap-4 text-xs">
            {['THCK', 'NMK', 'TBCD'].map((p) => (
              <label key={p} className="flex items-center gap-1.5">
                <input type="checkbox" checked={form.xem.includes(p)} onChange={(e) => setForm((o) => ({ ...o, xem: e.target.checked ? [...o.xem, p] : o.xem.filter((x) => x !== p) }))} />
                {p}
              </label>
            ))}
          </div>
        </Field>
        <Field label="Chức danh duyệt IO" hint="Dùng cho luồng duyệt IO 5 cấp (Mốc 6). Để trống nếu không tham gia duyệt.">
          <select value={form.io_title} onChange={(e) => setForm((o) => ({ ...o, io_title: e.target.value }))} className={inputCls}>
            <option value="">— Không —</option>
            {IO_TITLE_OPTIONS.map((t) => (
              <option key={t.code} value={t.code}>
                {t.label}
              </option>
            ))}
          </select>
        </Field>
      </Modal>

      <Modal
        open={confirm !== null}
        title={confirm?.kind === 'reset' ? 'Đặt lại mật khẩu' : confirm?.kind === 'lock' ? 'Khóa tài khoản' : 'Mở khóa tài khoản'}
        onClose={() => !busy && setConfirm(null)}
        width="max-w-md"
        footer={
          <>
            <button type="button" onClick={() => setConfirm(null)} className={btnSecondary} disabled={busy}>
              Hủy
            </button>
            <button type="button" onClick={() => void doConfirm()} className={confirm?.kind === 'unlock' ? btnPrimary : btnDanger} disabled={busy}>
              {busy && <Loader2 className="w-3.5 h-3.5 animate-spin" />}
              Xác nhận
            </button>
          </>
        }
      >
        {confirm && (
          <p className="text-xs text-slate-700 leading-relaxed">
            {confirm.kind === 'reset' && (
              <>
                Đặt lại mật khẩu của <b>{tenNguoiDung(confirm.row.msnv, confirm.row.full_name)}</b> về mật khẩu mặc định (MSNV + 123)? Người này bị đăng xuất khỏi mọi
                thiết bị và phải đổi mật khẩu ở lần đăng nhập kế tiếp.
              </>
            )}
            {confirm.kind === 'lock' && (
              <>
                Khóa tài khoản <b>{tenNguoiDung(confirm.row.msnv, confirm.row.full_name)}</b>? Người này không đăng nhập và không dùng được phần mềm cho đến khi được mở
                khóa.
              </>
            )}
            {confirm.kind === 'unlock' && (
              <>
                Mở khóa tài khoản <b>{tenNguoiDung(confirm.row.msnv, confirm.row.full_name)}</b>?
              </>
            )}
          </p>
        )}
      </Modal>
    </div>
  );
}
