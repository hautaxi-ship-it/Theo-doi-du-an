'use client';

import React, { useState } from 'react';
import { Eye, EyeOff, KeyRound, Loader2 } from 'lucide-react';
import { useAuth } from '@/context/AuthContext';
import { ErrorBox, Field, SuccessBox, btnPrimary, inputCls } from '@/components/common/ui';

// Form đổi mật khẩu. Dùng cho màn hình bắt buộc (lần đăng nhập đầu / sau khi đặt lại) và mục tự đổi mật khẩu.
// Máy chủ (pw_change) kiểm lại mọi điều kiện; kiểm ở đây chỉ để báo lỗi sớm.
export function DoiMatKhauForm({ batBuoc = false, onDone }: { batBuoc?: boolean; onDone?: () => void }) {
  const { profile, changePassword } = useAuth();
  const [oldPw, setOldPw] = useState('');
  const [newPw, setNewPw] = useState('');
  const [again, setAgain] = useState('');
  const [show, setShow] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);

  const macDinh = profile ? `${profile.msnv}123` : '';

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErr(null);
    setOk(null);
    if (!oldPw) return setErr('Chưa nhập mật khẩu hiện tại.');
    if (newPw.length < 6) return setErr('Mật khẩu mới tối thiểu 6 ký tự.');
    if (newPw.length > 72) return setErr('Mật khẩu mới tối đa 72 ký tự.');
    if (newPw === macDinh) return setErr('Mật khẩu mới không được trùng mật khẩu mặc định (MSNV + 123).');
    if (newPw === oldPw) return setErr('Mật khẩu mới phải khác mật khẩu hiện tại.');
    if (newPw !== again) return setErr('Hai lần nhập mật khẩu mới không khớp.');
    setBusy(true);
    try {
      await changePassword(oldPw, newPw);
      setOldPw('');
      setNewPw('');
      setAgain('');
      setOk('Đã đổi mật khẩu.');
      onDone?.();
    } catch (e2) {
      setErr((e2 as Error).message);
    } finally {
      setBusy(false);
    }
  };

  const type = show ? 'text' : 'password';
  return (
    <form onSubmit={submit} className="space-y-3.5">
      {batBuoc && (
        <div className="p-3 bg-amber-50 border border-amber-200 rounded-xl text-xs text-amber-900 leading-relaxed">
          Đây là lần đăng nhập đầu tiên hoặc mật khẩu vừa được quản trị viên đặt lại.
          <b> Bạn phải đổi mật khẩu trước khi dùng phần mềm.</b> Mật khẩu hiện tại là mật khẩu mặc định (MSNV + 123).
        </div>
      )}
      <ErrorBox message={err} />
      <SuccessBox message={ok} />
      <Field label="Mật khẩu hiện tại" required>
        <input type={type} autoComplete="current-password" value={oldPw} onChange={(e) => setOldPw(e.target.value)} className={inputCls} />
      </Field>
      <Field label="Mật khẩu mới" required hint="Từ 6 đến 72 ký tự, khác mật khẩu mặc định (MSNV + 123).">
        <input type={type} autoComplete="new-password" value={newPw} onChange={(e) => setNewPw(e.target.value)} className={inputCls} />
      </Field>
      <Field label="Nhập lại mật khẩu mới" required>
        <input type={type} autoComplete="new-password" value={again} onChange={(e) => setAgain(e.target.value)} className={inputCls} />
      </Field>
      <div className="flex items-center justify-between gap-2 pt-1">
        <button type="button" onClick={() => setShow((v) => !v)} className="text-[11px] text-slate-500 hover:text-slate-800 inline-flex items-center gap-1">
          {show ? <EyeOff className="w-3.5 h-3.5" /> : <Eye className="w-3.5 h-3.5" />}
          {show ? 'Ẩn mật khẩu' : 'Hiện mật khẩu'}
        </button>
        <button type="submit" disabled={busy} className={btnPrimary}>
          {busy ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <KeyRound className="w-3.5 h-3.5" />}
          Đổi mật khẩu
        </button>
      </div>
    </form>
  );
}
