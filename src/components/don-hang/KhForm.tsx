'use client';

// Thêm / sửa khách hàng (mã, tên, MST, địa chỉ, nhiều người liên hệ) — gắn vào một nhóm trên cây.
import React, { useEffect, useState } from 'react';
import { Plus, Trash2 } from 'lucide-react';
import { Skeleton } from '@/components/chung';
import { ErrorBox, Field, Modal, btnPrimary, btnSecondary, inputCls } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { rpc } from '@/lib/supabase';
import type { Contact, Customer, KhNode } from '@/types';
import { flatTree, thut, useAction, useRpc } from './common';

/** Giống kh_code_suggest trên máy chủ (máy chủ quyết định mã cuối cùng) */
const goiYMa = (ten: string) =>
  ten
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .replace(/[đĐ]/g, 'd')
    .replace(/[^a-z0-9]/gi, '')
    .toUpperCase()
    .slice(0, 12);

const TRONG: Contact = { name: '', title: '', phone: '', email: '' };

export function KhForm({ khach, nodeId, nodes, onClose, onSaved }: { khach?: Customer; nodeId?: number | null; nodes: KhNode[]; onClose: () => void; onSaved: () => void }) {
  const { isAdmin } = useAuth();
  const [f, setF] = useState({
    node_id: String(khach?.node_id ?? nodeId ?? ''),
    code: khach?.code || '',
    name: khach?.name || '',
    tax_code: khach?.tax_code || '',
    address: khach?.address || '',
    active: khach?.active ?? true,
    is_demo: khach?.is_demo ?? false,
  });
  const ds = useRpc<Contact[]>(khach ? 'kh_contacts' : null);
  const [lienHe, setLienHe] = useState<Contact[] | null>(khach ? null : [{ ...TRONG }]);
  const act = useAction();
  useEffect(() => {
    if (!khach || !ds.data) return;
    const cu = ds.data.filter((c) => c.customer_id === khach.id);
    // khách cũ chỉ có ô "người liên hệ" trên hồ sơ: đưa vào danh sách để không mất
    setLienHe(cu.length ? cu : khach.contact ? [{ name: khach.contact, title: '', phone: khach.phone, email: khach.email }] : []);
  }, [ds.data]); // eslint-disable-line react-hooks/exhaustive-deps

  const set = (k: keyof typeof f, v: string | boolean) => setF((x) => ({ ...x, [k]: v }));
  const luu = () =>
    act
      .run(() =>
        rpc('kh_save', {
          p: {
            ...f,
            id: khach?.id,
            node_id: Number(f.node_id) || null,
            // bỏ dòng để trống hoàn toàn
            contacts: lienHe!.filter((c) => c.name || c.title || c.phone || c.email),
          },
        })
      )
      .then((ok) => {
        if (ok) onSaved();
      });
  const sua = (i: number, k: 'name' | 'title' | 'phone' | 'email', label: string) => (
    <input className={inputCls} placeholder={label} aria-label={label} value={lienHe![i][k] || ''} onChange={(e) => setLienHe(lienHe!.map((c, j) => (j === i ? { ...c, [k]: e.target.value } : c)))} />
  );

  return (
    <Modal
      open
      width="max-w-3xl"
      title={khach ? `Sửa khách hàng ${khach.name}` : 'Thêm khách hàng'}
      onClose={onClose}
      footer={
        <button type="button" className={btnPrimary} disabled={act.busy || !lienHe} onClick={luu}>
          Lưu
        </button>
      }
    >
      <ErrorBox message={act.error || ds.error} />
      <Field label="Thuộc nhóm" required>
        <select className={inputCls} value={f.node_id} onChange={(e) => set('node_id', e.target.value)}>
          <option value="">— Chọn —</option>
          {flatTree(nodes).map((n) => (
            <option key={n.id} value={n.id}>
              {thut(n.depth)}
              {n.name}
            </option>
          ))}
        </select>
      </Field>
      <div className="grid sm:grid-cols-2 gap-3">
        <Field label="Tên khách hàng" required>
          <input className={inputCls} value={f.name} onChange={(e) => set('name', e.target.value)} />
        </Field>
        <Field label="Mã khách hàng" hint={khach ? undefined : 'Để trống: phần mềm tự đặt theo tên'}>
          <input className={inputCls} value={f.code} placeholder={goiYMa(f.name)} onChange={(e) => set('code', e.target.value)} />
        </Field>
        <Field label="Mã số thuế">
          <input className={inputCls} value={f.tax_code} onChange={(e) => set('tax_code', e.target.value)} />
        </Field>
        <Field label="Địa chỉ">
          <input className={inputCls} value={f.address} onChange={(e) => set('address', e.target.value)} />
        </Field>
      </div>

      <div className="text-xs font-bold text-slate-700">Người liên hệ (người đầu là liên hệ chính)</div>
      {!lienHe && <Skeleton rows={2} />}
      {lienHe?.map((_, i) => (
        <div key={i} className="grid grid-cols-2 sm:grid-cols-[1.3fr_1fr_1fr_1.2fr_auto] gap-1">
          {sua(i, 'name', 'Họ tên')}
          {sua(i, 'title', 'Chức vụ')}
          {sua(i, 'phone', 'Điện thoại')}
          {sua(i, 'email', 'Email')}
          <button type="button" className="p-1 text-slate-400 hover:text-rose-600 justify-self-start" aria-label="Xóa người liên hệ" onClick={() => setLienHe(lienHe.filter((__, j) => j !== i))}>
            <Trash2 className="w-4 h-4" />
          </button>
        </div>
      ))}
      {lienHe && (
        <button type="button" className={btnSecondary} onClick={() => setLienHe([...lienHe, { ...TRONG }])}>
          <Plus className="w-3.5 h-3.5" /> Thêm người liên hệ
        </button>
      )}

      {khach && (
        <label className="flex items-center gap-2 text-xs">
          <input type="checkbox" checked={f.active} onChange={(e) => set('active', e.target.checked)} /> Đang giao dịch
        </label>
      )}
      {isAdmin && (
        <label className="flex items-center gap-2 text-xs">
          <input type="checkbox" checked={f.is_demo} onChange={(e) => set('is_demo', e.target.checked)} />
          Khách demo (bị xóa cùng PO, BBGH khi bấm “Xóa toàn bộ dữ liệu demo”)
        </label>
      )}
    </Modal>
  );
}
