'use client';

import React, { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { Loader2, LogOut } from 'lucide-react';
import { useAuth } from '@/context/AuthContext';
import { Sidebar } from '@/components/layout/Sidebar';
import { Header } from '@/components/layout/Header';
import { ThacoLogo } from '@/components/layout/ThacoLogo';
import { DoiMatKhauForm } from '@/components/auth/DoiMatKhauForm';
import { ErrorBox } from '@/components/common/ui';
import { tenNguoiDung } from '@/lib/msnv';

interface AppShellProps {
  children: React.ReactNode;
  /** Trang chỉ dành cho quản trị viên */
  adminOnly?: boolean;
}

export const AppShell: React.FC<AppShellProps> = ({ children, adminOnly = false }) => {
  const router = useRouter();
  const { loading, session, profile, authError, mustChangePassword, isAdmin, logout } = useAuth();
  const [mobileOpen, setMobileOpen] = useState(false);

  useEffect(() => {
    if (!loading && !session) router.replace('/login');
  }, [loading, session, router]);

  if (loading || !session) {
    return (
      <div className="min-h-screen bg-slate-100 flex flex-col items-center justify-center p-4">
        <Loader2 className="w-8 h-8 text-blue-600 animate-spin mb-3" />
        <p className="text-xs font-semibold text-slate-600">{loading ? 'Đang kiểm tra phiên đăng nhập…' : 'Đang chuyển đến trang đăng nhập…'}</p>
      </div>
    );
  }

  if (!profile) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-4">
        <div className="w-full max-w-md bg-white rounded-2xl border border-slate-200 shadow-xl p-6 space-y-4">
          <ErrorBox message={authError || 'Không tải được hồ sơ tài khoản.'} />
          <button type="button" onClick={() => void logout().then(() => router.replace('/login'))} className="text-xs font-bold text-blue-700 hover:underline">
            Đăng nhập lại
          </button>
        </div>
      </div>
    );
  }

  // Chưa đổi mật khẩu: chỉ hiện màn hình đổi mật khẩu (máy chủ cũng chặn mọi chức năng khác)
  if (mustChangePassword) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-4">
        <div className="w-full max-w-md bg-white rounded-2xl border border-slate-200 shadow-xl p-7 space-y-5">
          <div className="flex items-center justify-between">
            <ThacoLogo variant="dark" />
            <button
              type="button"
              onClick={() => void logout().then(() => router.replace('/login'))}
              className="text-[11px] text-slate-500 hover:text-rose-600 inline-flex items-center gap-1"
            >
              <LogOut className="w-3.5 h-3.5" /> Đăng xuất
            </button>
          </div>
          <div>
            <h2 className="text-lg font-black text-slate-900">Đổi mật khẩu</h2>
            <p className="text-xs text-slate-500 mt-0.5">{tenNguoiDung(profile.msnv, profile.full_name)}</p>
          </div>
          <DoiMatKhauForm batBuoc />
        </div>
      </div>
    );
  }

  return (
    <div className="flex h-screen bg-slate-100 overflow-hidden font-sans">
      <Sidebar isMobileOpen={mobileOpen} onCloseMobile={() => setMobileOpen(false)} />
      <div className="flex-1 flex flex-col min-w-0 overflow-hidden">
        <Header onToggleMobileSidebar={() => setMobileOpen((v) => !v)} />
        <main className="flex-1 overflow-y-auto bg-slate-100/70 p-4 lg:p-6 pb-12">
          {adminOnly && !isAdmin ? <ErrorBox message="Trang này chỉ dành cho quản trị viên." /> : children}
        </main>
      </div>
    </div>
  );
};
