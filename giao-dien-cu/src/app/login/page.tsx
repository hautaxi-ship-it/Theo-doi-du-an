'use client';

import React, { useState, useEffect } from 'react';
import { useRouter } from 'next/navigation';
import { useAuth } from '@/context/AuthContext';
import { FirebaseConfigModal } from '@/components/config/FirebaseConfigModal';
import {
  Mail,
  Lock,
  User as UserIcon,
  Eye,
  EyeOff,
  AlertCircle,
  Loader2,
  LogIn,
  UserPlus,
  Settings,
  Factory,
  ShieldCheck,
  Sparkles,
} from 'lucide-react';
import { cn } from '@/lib/utils';

export default function LoginPage() {
  const router = useRouter();
  const {
    currentUser,
    loading: authLoading,
    authError,
    isFirebaseAuthConfigured,
    clearAuthError,
    signInWithEmail,
    signUpWithEmail,
    signInWithGoogle,
    signInDemoFallback,
  } = useAuth();

  const [mode, setMode] = useState<'login' | 'register'>('login');
  const [fullName, setFullName] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [localError, setLocalError] = useState<string | null>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [isGoogleLoading, setIsGoogleLoading] = useState(false);
  const [isConfigOpen, setIsConfigOpen] = useState(false);

  // Nếu đã đăng nhập, tự động chuyển hướng vào trang chính
  useEffect(() => {
    if (!authLoading && currentUser) {
      router.replace('/');
    }
  }, [authLoading, currentUser, router]);

  const handleModeSwitch = (newMode: 'login' | 'register') => {
    setMode(newMode);
    setLocalError(null);
    clearAuthError();
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setLocalError(null);
    clearAuthError();

    if (!email.trim()) {
      setLocalError('Vui lòng nhập địa chỉ Email.');
      return;
    }
    if (!password) {
      setLocalError('Vui lòng nhập mật khẩu.');
      return;
    }
    if (mode === 'register') {
      if (!fullName.trim()) {
        setLocalError('Vui lòng nhập Họ và tên.');
        return;
      }
      if (password.length < 6) {
        setLocalError('Mật khẩu phải có tối thiểu 6 ký tự.');
        return;
      }
      if (password !== confirmPassword) {
        setLocalError('Mật khẩu xác nhận không khớp.');
        return;
      }
    }

    setIsSubmitting(true);
    try {
      const ok =
        mode === 'login'
          ? await signInWithEmail(email, password)
          : await signUpWithEmail(email, password, fullName);

      if (ok) {
        router.replace('/');
      }
    } finally {
      setIsSubmitting(false);
    }
  };

  const handleGoogleSignIn = async () => {
    setLocalError(null);
    clearAuthError();
    setIsGoogleLoading(true);
    try {
      const ok = await signInWithGoogle();
      if (ok) {
        router.replace('/');
      }
    } finally {
      setIsGoogleLoading(false);
    }
  };

  const displayError = localError || authError;

  // Màn hình chờ khi đang kiểm tra phiên đăng nhập
  if (authLoading || currentUser) {
    return (
      <div className="min-h-screen bg-slate-100 flex flex-col items-center justify-center p-4">
        <Loader2 className="w-8 h-8 text-blue-600 animate-spin mb-3" />
        <p className="text-xs font-semibold text-slate-600">Đang kiểm tra phiên đăng nhập...</p>
      </div>
    );
  }

  return (
    <div className="min-h-screen bg-slate-100 flex flex-col lg:flex-row">
      {/* Left Brand Panel */}
      <div className="lg:w-[46%] bg-slate-900 text-white p-8 lg:p-12 flex flex-col justify-between relative overflow-hidden">
        <div className="absolute inset-0 bg-gradient-to-br from-blue-950/80 via-slate-900 to-indigo-950/70 pointer-events-none" />

        <div className="relative z-10 space-y-6">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-xl bg-gradient-to-br from-blue-600 to-indigo-700 flex items-center justify-center font-black text-white text-xl shadow-lg shadow-blue-500/30">
              T
            </div>
            <div>
              <div className="font-bold text-base tracking-wide uppercase flex items-center gap-2">
                <span>Cơ khí &amp; TBCD</span>
                <span className="text-[10px] bg-blue-500/30 text-blue-300 font-semibold px-2 py-0.5 rounded border border-blue-400/30">
                  PRO
                </span>
              </div>
              <p className="text-xs text-slate-400">Hệ thống Quản trị Đơn hàng &amp; Sản xuất Tập trung</p>
            </div>
          </div>

          <div className="pt-6 lg:pt-12 space-y-4">
            <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-blue-500/15 border border-blue-400/30 text-blue-300 text-xs font-semibold">
              <Factory className="w-3.5 h-3.5" />
              <span>Chuỗi liên kết 3 Nhà máy: THCK • TBCD • NMK</span>
            </div>

            <h1 className="text-2xl lg:text-3xl font-black tracking-tight leading-snug">
              Kiểm soát toàn diện vòng đời đơn hàng &amp; điều phối đa nhà máy
            </h1>

            <p className="text-sm text-slate-300 leading-relaxed max-w-md">
              Theo dõi tập trung từ tiếp nhận PO, hồ sơ kỹ thuật, vật tư, Lệnh sản xuất (MO) đến Đơn hàng nội bộ (IO) theo thời gian thực.
            </p>
          </div>
        </div>

        {/* 3 Factories Summary Cards */}
        <div className="relative z-10 mt-8 pt-6 border-t border-slate-800 grid grid-cols-3 gap-3">
          <div className="bg-slate-800/60 border border-slate-700/60 rounded-xl p-3">
            <div className="text-xs font-bold text-amber-400">THCK</div>
            <div className="text-[11px] text-slate-300 mt-0.5">Tổ hợp Cơ khí</div>
          </div>
          <div className="bg-slate-800/60 border border-slate-700/60 rounded-xl p-3">
            <div className="text-xs font-bold text-cyan-400">TBCD</div>
            <div className="text-[11px] text-slate-300 mt-0.5">TB Chuyên dụng</div>
          </div>
          <div className="bg-slate-800/60 border border-slate-700/60 rounded-xl p-3">
            <div className="text-xs font-bold text-purple-400">NMK</div>
            <div className="text-[11px] text-slate-300 mt-0.5">Nhà máy Khuôn</div>
          </div>
        </div>
      </div>

      {/* Right Auth Card */}
      <div className="flex-1 flex items-center justify-center p-6 lg:p-12">
        <div className="w-full max-w-md bg-white rounded-2xl border border-slate-200 shadow-xl p-7 space-y-6">
          {/* Header & Tabs */}
          <div className="space-y-4">
            <div className="flex items-center justify-between">
              <div>
                <h2 className="text-xl font-black text-slate-900">
                  {mode === 'login' ? 'Đăng nhập hệ thống' : 'Đăng ký tài khoản mới'}
                </h2>
                <p className="text-xs text-slate-500 mt-0.5">
                  {mode === 'login'
                    ? 'Sử dụng tài khoản nội bộ hoặc Google để tiếp tục'
                    : 'Tạo tài khoản mới với Email và Mật khẩu'}
                </p>
              </div>
              <button
                type="button"
                onClick={() => setIsConfigOpen(true)}
                className="p-2 rounded-lg border border-slate-200 text-slate-500 hover:text-slate-900 hover:bg-slate-50 transition"
                title="Cấu hình Firebase SDK"
              >
                <Settings className="w-4 h-4" />
              </button>
            </div>

            {/* Mode Switcher Tabs (shadcn/ui style) */}
            <div className="grid grid-cols-2 bg-slate-100 p-1 rounded-xl border border-slate-200">
              <button
                type="button"
                onClick={() => handleModeSwitch('login')}
                className={cn(
                  'py-2 text-xs font-bold rounded-lg transition flex items-center justify-center gap-1.5',
                  mode === 'login'
                    ? 'bg-white text-slate-900 shadow-xs'
                    : 'text-slate-500 hover:text-slate-900'
                )}
              >
                <LogIn className="w-3.5 h-3.5" />
                <span>Đăng nhập</span>
              </button>
              <button
                type="button"
                onClick={() => handleModeSwitch('register')}
                className={cn(
                  'py-2 text-xs font-bold rounded-lg transition flex items-center justify-center gap-1.5',
                  mode === 'register'
                    ? 'bg-white text-slate-900 shadow-xs'
                    : 'text-slate-500 hover:text-slate-900'
                )}
              >
                <UserPlus className="w-3.5 h-3.5" />
                <span>Đăng ký</span>
              </button>
            </div>
          </div>

          {/* Fallback Warning if Firebase API Key is missing */}
          {!isFirebaseAuthConfigured && (
            <div className="p-3.5 bg-amber-50 border border-amber-200 rounded-xl text-xs text-amber-900 space-y-2">
              <div className="flex items-start gap-2">
                <Sparkles className="w-4 h-4 text-amber-600 shrink-0 mt-0.5" />
                <div>
                  <div className="font-bold">Chưa cấu hình Firebase API Key</div>
                  <p className="text-[11px] text-amber-800 mt-0.5 leading-relaxed">
                    Để đăng nhập bằng Email/Google thật, hãy điền biến môi trường trong <code className="font-mono">.env.local</code> hoặc bấm nút cấu hình bên trên. Hoặc bạn có thể dùng thử ngay chế độ Demo:
                  </p>
                </div>
              </div>
              <button
                type="button"
                onClick={() => {
                  signInDemoFallback(email || undefined, fullName || undefined);
                  router.replace('/');
                }}
                className="w-full py-2 px-3 bg-amber-600 hover:bg-amber-700 text-white rounded-lg text-xs font-bold transition shadow-2xs"
              >
                Vào hệ thống bằng Phiên Demo (Mock Data)
              </button>
            </div>
          )}

          {/* Error Banner */}
          {displayError && (
            <div className="p-3 bg-rose-50 border border-rose-200 rounded-xl text-xs text-rose-700 space-y-2.5">
              <div className="flex items-start gap-2">
                <AlertCircle className="w-4 h-4 text-rose-600 shrink-0 mt-0.5" />
                <span className="leading-relaxed font-medium">{displayError}</span>
              </div>
              {(displayError.includes('API Key') || displayError.includes('Firebase Authentication')) && (
                <div className="flex flex-wrap gap-2 pl-6">
                  <button
                    type="button"
                    onClick={() => setIsConfigOpen(true)}
                    className="px-2.5 py-1.5 bg-white hover:bg-rose-100/60 border border-rose-300 text-rose-800 rounded-lg text-[11px] font-bold transition"
                  >
                    Kiểm tra / Sửa cấu hình Firebase
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      signInDemoFallback(email || undefined, fullName || undefined);
                      router.replace('/');
                    }}
                    className="px-2.5 py-1.5 bg-slate-800 hover:bg-slate-900 text-white rounded-lg text-[11px] font-bold transition"
                  >
                    Vào tạm chế độ Demo
                  </button>
                </div>
              )}
            </div>
          )}

          {/* Email / Password Form */}
          <form onSubmit={handleSubmit} className="space-y-4">
            {mode === 'register' && (
              <div>
                <label className="text-xs font-semibold text-slate-700 block mb-1.5">
                  Họ và tên <span className="text-rose-500">*</span>
                </label>
                <div className="relative">
                  <UserIcon className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
                  <input
                    type="text"
                    value={fullName}
                    onChange={(e) => setFullName(e.target.value)}
                    placeholder="VD: Nguyễn Văn A"
                    className="w-full pl-9 pr-3 py-2.5 bg-slate-50 focus:bg-white border border-slate-200 rounded-xl text-xs font-medium focus:outline-none focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 transition"
                  />
                </div>
              </div>
            )}

            <div>
              <label className="text-xs font-semibold text-slate-700 block mb-1.5">
                Địa chỉ Email <span className="text-rose-500">*</span>
              </label>
              <div className="relative">
                <Mail className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
                <input
                  type="email"
                  required
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  placeholder="ten@thaco.com.vn"
                  className="w-full pl-9 pr-3 py-2.5 bg-slate-50 focus:bg-white border border-slate-200 rounded-xl text-xs font-medium focus:outline-none focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 transition"
                />
              </div>
            </div>

            <div>
              <label className="text-xs font-semibold text-slate-700 block mb-1.5">
                Mật khẩu <span className="text-rose-500">*</span>
              </label>
              <div className="relative">
                <Lock className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
                <input
                  type={showPassword ? 'text' : 'password'}
                  required
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  placeholder="Nhập mật khẩu (tối thiểu 6 ký tự)"
                  className="w-full pl-9 pr-10 py-2.5 bg-slate-50 focus:bg-white border border-slate-200 rounded-xl text-xs font-medium focus:outline-none focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 transition"
                />
                <button
                  type="button"
                  onClick={() => setShowPassword(!showPassword)}
                  className="absolute right-3 top-1/2 -translate-y-1/2 text-slate-400 hover:text-slate-600"
                  tabIndex={-1}
                >
                  {showPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                </button>
              </div>
            </div>

            {mode === 'register' && (
              <div>
                <label className="text-xs font-semibold text-slate-700 block mb-1.5">
                  Xác nhận mật khẩu <span className="text-rose-500">*</span>
                </label>
                <div className="relative">
                  <Lock className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
                  <input
                    type={showPassword ? 'text' : 'password'}
                    required
                    value={confirmPassword}
                    onChange={(e) => setConfirmPassword(e.target.value)}
                    placeholder="Nhập lại mật khẩu"
                    className="w-full pl-9 pr-3 py-2.5 bg-slate-50 focus:bg-white border border-slate-200 rounded-xl text-xs font-medium focus:outline-none focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 transition"
                  />
                </div>
              </div>
            )}

            <button
              type="submit"
              disabled={isSubmitting || isGoogleLoading}
              className="w-full py-2.5 px-4 bg-blue-600 hover:bg-blue-700 disabled:opacity-60 text-white rounded-xl text-xs font-bold shadow-sm shadow-blue-500/30 transition flex items-center justify-center gap-2"
            >
              {isSubmitting ? (
                <>
                  <Loader2 className="w-4 h-4 animate-spin" />
                  <span>{mode === 'login' ? 'Đang đăng nhập...' : 'Đang tạo tài khoản...'}</span>
                </>
              ) : (
                <span>{mode === 'login' ? 'Đăng nhập bằng Email' : 'Đăng ký tài khoản'}</span>
              )}
            </button>
          </form>

          {/* Divider */}
          <div className="relative flex items-center py-1">
            <div className="flex-grow border-t border-slate-200" />
            <span className="flex-shrink mx-3 text-[11px] font-semibold text-slate-400 uppercase">
              Hoặc tiếp tục với
            </span>
            <div className="flex-grow border-t border-slate-200" />
          </div>

          {/* Google Sign-in Button */}
          <button
            type="button"
            onClick={handleGoogleSignIn}
            disabled={isSubmitting || isGoogleLoading}
            className="w-full py-2.5 px-4 bg-white hover:bg-slate-50 disabled:opacity-60 text-slate-800 border border-slate-300 rounded-xl text-xs font-bold shadow-2xs transition flex items-center justify-center gap-2.5"
          >
            {isGoogleLoading ? (
              <Loader2 className="w-4 h-4 animate-spin text-slate-600" />
            ) : (
              <svg className="w-4 h-4" viewBox="0 0 24 24" aria-hidden="true">
                <path
                  fill="#4285F4"
                  d="M23.745 12.27c0-.7-.06-1.4-.19-2.07H12v4.51h6.6c-.29 1.52-1.14 2.82-2.4 3.68v3.05h3.88c2.27-2.09 3.665-5.17 3.665-9.17Z"
                />
                <path
                  fill="#34A853"
                  d="M12 24c3.24 0 5.95-1.08 7.93-2.91l-3.88-3.05c-1.08.72-2.45 1.16-4.05 1.16-3.12 0-5.77-2.11-6.72-4.96H1.29v3.14C3.26 21.3 7.31 24 12 24Z"
                />
                <path
                  fill="#FBBC05"
                  d="M5.28 14.24c-.24-.72-.38-1.49-.38-2.24s.14-1.52.38-2.24V6.62H1.29C.47 8.24 0 10.06 0 12s.47 3.76 1.29 5.38l3.99-3.14Z"
                />
                <path
                  fill="#EA4335"
                  d="M12 4.75c1.77 0 3.35.61 4.6 1.8l3.42-3.42C17.95 1.19 15.24 0 12 0 7.31 0 3.26 2.7 1.29 6.62l3.99 3.14c.95-2.85 3.6-4.96 6.72-4.96Z"
                />
              </svg>
            )}
            <span>{isGoogleLoading ? 'Đang kết nối Google...' : 'Đăng nhập bằng Google'}</span>
          </button>

          {/* Footer info */}
          <div className="pt-2 border-t border-slate-100 flex items-center justify-center gap-1.5 text-[11px] text-slate-400">
            <ShieldCheck className="w-3.5 h-3.5 text-emerald-500" />
            <span>Bảo mật qua Firebase Authentication</span>
          </div>
        </div>
      </div>

      {/* Firebase Config Modal */}
      <FirebaseConfigModal isOpen={isConfigOpen} onClose={() => setIsConfigOpen(false)} />
    </div>
  );
}
