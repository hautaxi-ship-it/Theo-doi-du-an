'use client';

import React, { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { Eye, EyeOff, Factory, IdCard, Loader2, Lock, LogIn } from 'lucide-react';
import { useAuth } from '@/context/AuthContext';
import { chiChuSo } from '@/lib/msnv';
import { ErrorBox } from '@/components/common/ui';
import { ThacoLogo } from '@/components/layout/ThacoLogo';

export default function LoginPage() {
  const router = useRouter();
  const { session, profile, loading, authError, login, configured } = useAuth();
  const [msnv, setMsnv] = useState('');
  const [password, setPassword] = useState('');
  const [show, setShow] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  // Đã đăng nhập (kể cả đang phải đổi mật khẩu) → vào phần mềm; AppShell tự hiện màn hình đổi mật khẩu nếu cần.
  useEffect(() => {
    if (!loading && session && profile) router.replace('/');
  }, [loading, session, profile, router]);

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErr(null);
    setBusy(true);
    try {
      await login(msnv, password);
    } catch (e2) {
      setErr((e2 as Error).message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="min-h-screen bg-page flex flex-col lg:flex-row">
      <div className="lg:w-[46%] bg-sb text-sb-fg border-b lg:border-b-0 lg:border-r border-sb-line p-6 sm:p-8 lg:p-12 flex flex-col justify-between relative overflow-hidden">
        <div className="relative z-10 space-y-8">
          <ThacoLogo />
          <div className="space-y-4 pt-4 lg:pt-10">
            <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-white border border-blue-200 text-blue-700 text-xs font-semibold">
              <Factory className="w-3.5 h-3.5" />
              <span>Khối 3 nhà máy: THCK • TBCD • NMK</span>
            </div>
            <h1 className="text-2xl lg:text-3xl font-black tracking-tight leading-snug">Kế hoạch &amp; tiến độ sản xuất</h1>
            <p className="text-sm text-sb-muted leading-relaxed max-w-md">
              Lệnh sản xuất chung, theo dõi tiến độ theo công đoạn bằng mã QR, giao nhận giữa các nhà máy.
            </p>
          </div>
        </div>
        <div className="relative z-10 mt-8 pt-6 border-t border-sb-line grid grid-cols-3 gap-2 sm:gap-3">
          {[
            ['THCK', 'text-plant-thck border-t-plant-thck-soft', 'Cơ khí'],
            ['TBCD', 'text-plant-tbcd border-t-plant-tbcd-soft', 'Thiết bị chuyên dụng'],
            ['NMK', 'text-plant-nmk border-t-plant-nmk-soft', 'Khuôn, gá'],
          ].map(([c, cls, t]) => (
            <div key={c} className={`bg-sb-card border border-sb-line border-t-2 rounded-xl p-3 ${cls}`}>
              <div className="text-xs font-bold">{c}</div>
              <div className="text-[11px] text-sb-muted mt-0.5">{t}</div>
            </div>
          ))}
        </div>
      </div>

      <div className="flex-1 flex items-center justify-center p-6 lg:p-12">
        <div className="w-full max-w-md bg-white rounded-2xl border border-slate-200 shadow-xl p-7 space-y-6">
          <div>
            <h2 className="text-xl font-black text-slate-900">Đăng nhập</h2>
            <p className="text-xs text-slate-500 mt-0.5">Dùng mã số nhân viên (MSNV) và mật khẩu được cấp.</p>
          </div>

          {!configured && (
            <ErrorBox message="Chưa cấu hình kết nối Supabase. Điền NEXT_PUBLIC_SUPABASE_URL và NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY trong .env.local rồi chạy lại npm run dev." />
          )}
          <ErrorBox message={err || authError} />

          <form onSubmit={submit} className="space-y-4">
            <label className="block">
              <span className="text-xs font-semibold text-slate-700 block mb-1.5">
                MSNV <span className="text-rose-500">*</span>
              </span>
              <div className="relative">
                <IdCard className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
                <input
                  type="text"
                  inputMode="numeric"
                  autoComplete="username"
                  autoFocus
                  value={msnv}
                  onChange={(e) => setMsnv(chiChuSo(e.target.value))}
                  placeholder="Ví dụ: 205316"
                  className="w-full pl-9 pr-3 py-2.5 bg-slate-50 focus:bg-white border border-slate-200 rounded-xl text-sm font-semibold tracking-wide focus:outline-none focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 transition"
                />
              </div>
            </label>

            <label className="block">
              <span className="text-xs font-semibold text-slate-700 block mb-1.5">
                Mật khẩu <span className="text-rose-500">*</span>
              </span>
              <div className="relative">
                <Lock className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
                <input
                  type={show ? 'text' : 'password'}
                  autoComplete="current-password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  className="w-full pl-9 pr-10 py-2.5 bg-slate-50 focus:bg-white border border-slate-200 rounded-xl text-sm focus:outline-none focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 transition"
                />
                <button
                  type="button"
                  onClick={() => setShow((v) => !v)}
                  className="absolute right-2.5 top-1/2 -translate-y-1/2 p-1 text-slate-400 hover:text-slate-700"
                  aria-label={show ? 'Ẩn mật khẩu' : 'Hiện mật khẩu'}
                >
                  {show ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                </button>
              </div>
            </label>

            <button
              type="submit"
              disabled={busy || !configured || !msnv || !password}
              className="thaco-btn-primary w-full py-2.5 bg-blue-600 hover:bg-blue-700 disabled:opacity-60 text-white rounded-xl text-sm font-bold flex items-center justify-center gap-2 transition"
            >
              {busy ? <Loader2 className="w-4 h-4 animate-spin" /> : <LogIn className="w-4 h-4" />}
              Đăng nhập
            </button>
          </form>

          <p className="text-[11px] text-slate-400 leading-relaxed">
            Chưa có tài khoản hoặc quên mật khẩu: liên hệ quản trị viên để được cấp / đặt lại. Lần đầu đăng nhập phần mềm sẽ yêu cầu đổi mật khẩu.
          </p>
        </div>
      </div>
    </div>
  );
}
