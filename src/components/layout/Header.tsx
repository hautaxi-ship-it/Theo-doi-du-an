'use client';

import React, { useState } from 'react';
import { useRouter } from 'next/navigation';
import { Check, ChevronDown, KeyRound, LogOut, Menu, Moon, Palette, Sun, UserCircle2 } from 'lucide-react';
import { PlantBadge } from '@/components/chung';
import { useAuth } from '@/context/AuthContext';
import { APP_THEMES, THEME_ORDER, useTheme } from '@/context/ThemeContext';
import { tenNguoiDung } from '@/lib/msnv';
import { plantLabel } from '@/types';
import { cn } from '@/lib/utils';
import { Notices } from './Notices';
import { ThacoLogo } from './ThacoLogo';

export const Header: React.FC<{ onToggleMobileSidebar?: () => void }> = ({ onToggleMobileSidebar }) => {
  const router = useRouter();
  const { profile, isAdmin, logout } = useAuth();
  const { theme, themeMeta, setTheme } = useTheme();
  const [menu, setMenu] = useState<'theme' | 'user' | null>(null);

  return (
    <header className="thaco-header h-14 sm:h-16 border-b px-3 sm:px-4 lg:px-6 flex items-center justify-between gap-3 sticky top-0 z-30 shadow-xs">
      <div className="flex items-center gap-3 min-w-0">
        {onToggleMobileSidebar && (
          <button
            type="button"
            onClick={onToggleMobileSidebar}
            className="lg:hidden p-2 rounded-lg border border-slate-200 hover:bg-slate-100 text-slate-700 thaco-header-control shrink-0"
            aria-label="Mở menu điều hướng"
          >
            <Menu className="w-4 h-4" />
          </button>
        )}
        <button type="button" onClick={() => router.push('/')} className="inline-flex lg:hidden items-center min-w-0 overflow-hidden" title="Về trang đầu">
          <ThacoLogo gonTrenDienThoai />
        </button>
        {/* Máy tính: tên đơn vị và 3 nhà máy (thanh phân hệ chỉ còn biểu tượng) */}
        <div className="hidden lg:flex items-center gap-3 min-w-0">
          <span className="flex items-baseline gap-1 whitespace-nowrap">
            <span className="font-black text-sm tracking-wide text-brand">THACO</span>
            <span className="font-extrabold text-[11px] tracking-wide text-brand-accent">ID TECH &amp; AUTO</span>
          </span>
          <span className="flex gap-1" aria-label="3 nhà máy">
            {[['THCK', 'Cơ khí'], ['TBCD', 'Chuyên dụng'], ['NMK', 'Khuôn gá']].map(([p, t]) => (
              <span key={p} title={t}>
                <PlantBadge plant={p} />
              </span>
            ))}
          </span>
        </div>
      </div>

      <div className="flex items-center gap-2 shrink-0">
        {profile && <Notices />}
        <div className="relative">
          <button
            type="button"
            onClick={() => setMenu(menu === 'theme' ? null : 'theme')}
            className="thaco-header-control flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg border border-slate-200 bg-slate-50 hover:bg-slate-100 text-xs text-slate-700 font-semibold transition"
            title="Đổi giao diện hiển thị"
          >
            {theme === 'toi' ? (
              <Moon className="w-3.5 h-3.5 text-sky-400" />
            ) : theme === 'sang' ? (
              <Sun className="w-3.5 h-3.5 text-amber-500" />
            ) : (
              <Palette className="w-3.5 h-3.5 text-blue-600" />
            )}
            <span className="hidden sm:inline">{themeMeta.label}</span>
            <ChevronDown className="w-3 h-3 opacity-60" />
          </button>
          {menu === 'theme' && (
            <div className="absolute right-0 mt-2 w-64 max-w-[calc(100vw-1.5rem)] bg-white rounded-xl shadow-2xl border border-slate-200 py-2 z-50 max-h-[80vh] overflow-y-auto">
              <div className="px-3.5 py-1.5 border-b border-slate-100 text-[10px] font-bold text-slate-400 uppercase tracking-wider flex items-center gap-1">
                <Palette className="w-3 h-3" /> Chọn giao diện
              </div>
              <div className="p-1.5 space-y-1">
                {THEME_ORDER.map((k) => {
                  const t = APP_THEMES[k];
                  const sel = theme === k;
                  return (
                    <button
                      key={k}
                      type="button"
                      onClick={() => {
                        setTheme(k);
                        setMenu(null);
                      }}
                      className={cn(
                        'w-full text-left px-2.5 py-2 rounded-lg text-xs hover:bg-slate-50 transition flex items-center justify-between gap-2 border',
                        sel ? 'bg-blue-50/70 text-slate-900 font-bold border-blue-300' : 'text-slate-700 border-transparent'
                      )}
                    >
                      <div className="flex items-center gap-2.5 min-w-0">
                        <div className="flex items-center -space-x-1 shrink-0">
                          {t.swatch.map((c, i) => (
                            <span key={i} className="w-4 h-4 rounded-full border border-slate-300" style={{ backgroundColor: c }} />
                          ))}
                        </div>
                        <div className="min-w-0">
                          <div className="font-bold text-slate-900 truncate">{t.label}</div>
                          <div className="text-[10px] text-slate-500 font-normal truncate">{t.description}</div>
                        </div>
                      </div>
                      {sel && <Check className="w-4 h-4 text-blue-600 shrink-0" />}
                    </button>
                  );
                })}
              </div>
            </div>
          )}
        </div>

        {profile && (
          <div className="relative">
            <button
              type="button"
              onClick={() => setMenu(menu === 'user' ? null : 'user')}
              className="thaco-header-control flex items-center gap-2 px-2.5 py-1.5 rounded-lg border border-slate-200 bg-slate-50 hover:bg-slate-100 text-xs text-slate-700 font-semibold transition max-w-[240px]"
            >
              <UserCircle2 className="w-4 h-4 text-blue-600 shrink-0" />
              <span className="truncate hidden sm:inline">{tenNguoiDung(profile.msnv, profile.full_name)}</span>
              <ChevronDown className="w-3 h-3 opacity-60 shrink-0" />
            </button>
            {menu === 'user' && (
              <div className="absolute right-0 mt-2 w-64 bg-white rounded-xl shadow-2xl border border-slate-200 py-2 z-50">
                <div className="px-3.5 py-2 border-b border-slate-100">
                  <div className="text-xs font-bold text-slate-900">{tenNguoiDung(profile.msnv, profile.full_name)}</div>
                  <div className="text-[11px] text-slate-500">
                    {isAdmin ? 'Quản trị viên' : 'Người dùng'} · Nhà máy: {plantLabel(profile.plant)}
                  </div>
                </div>
                <button
                  type="button"
                  onClick={() => {
                    setMenu(null);
                    router.push('/doi-mat-khau');
                  }}
                  className="w-full text-left px-3.5 py-2 text-xs text-slate-700 hover:bg-slate-50 flex items-center gap-2"
                >
                  <KeyRound className="w-3.5 h-3.5 text-slate-400" /> Đổi mật khẩu
                </button>
                <button
                  type="button"
                  onClick={async () => {
                    setMenu(null);
                    await logout();
                    router.replace('/login');
                  }}
                  className="w-full text-left px-3.5 py-2 text-xs text-rose-600 hover:bg-rose-50 flex items-center gap-2"
                >
                  <LogOut className="w-3.5 h-3.5" /> Đăng xuất
                </button>
              </div>
            )}
          </div>
        )}
      </div>
    </header>
  );
};
