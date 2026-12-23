'use client';

import React from 'react';
import { usePathname, useRouter } from 'next/navigation';
import { BarChart3, BookOpen, FileSpreadsheet, History, KeyRound, ArrowLeftRight, LayoutDashboard, ListChecks, LogOut, ScanLine, Truck, Users, X } from 'lucide-react';
import { useAuth } from '@/context/AuthContext';
import { tenNguoiDung } from '@/lib/msnv';
import { plantLabel } from '@/types';
import { cn } from '@/lib/utils';
import { ThacoLogo } from './ThacoLogo';

interface SidebarProps {
  isMobileOpen?: boolean;
  onCloseMobile?: () => void;
}

// Menu theo từng mốc. Các màn hình PO / LSX kế hoạch / IO cũ tạm ẩn tới khi dựng lại trên Supabase (Mốc 5–6).
// Quyền: ovw.x Tổng quan, scan.x Quét / Chuyển giao, his.x Lịch sử, rep.x Báo cáo (bảng role_rights).
const SAP_CO = [
  { label: 'Đơn hàng PO & kế hoạch LSX', moc: 'Mốc 5', icon: FileSpreadsheet },
  { label: 'Đơn hàng nội bộ (IO)', moc: 'Mốc 6', icon: ArrowLeftRight },
];

export const Sidebar: React.FC<SidebarProps> = ({ isMobileOpen = false, onCloseMobile }) => {
  const router = useRouter();
  const pathname = usePathname();
  const { profile, isAdmin, can, logout } = useAuth();

  const items = [
    { href: '/tong-quan', label: 'Tổng quan sản xuất', subtitle: 'Đang làm, trễ hạn, xong theo nhà máy', icon: LayoutDashboard, show: can('ovw.x') },
    { href: '/quet', label: 'Quét QR tiến độ', subtitle: 'Camera hoặc gõ mã', icon: ScanLine, show: can('scan.x') },
    { href: '/chuyen-giao', label: 'Chuyển giao', subtitle: 'Giao nhận giữa công đoạn, nhà máy', icon: Truck, show: can('scan.x') },
    { href: '/lich-su', label: 'Lịch sử quét', subtitle: 'Ai, lúc nào, bao nhiêu; hoàn tác', icon: History, show: can('his.x') },
    { href: '/bao-cao', label: 'Báo cáo tiến độ', subtitle: 'Theo LSX, nhà máy, công đoạn', icon: BarChart3, show: can('rep.x') },
    { href: '/lenh', label: 'Lệnh & In QR', subtitle: 'Chi tiết theo LSX, công đoạn', icon: ListChecks, show: can('data.x') },
    { href: '/danh-muc', label: 'Danh mục sản xuất', subtitle: 'Nhà máy, công đoạn, dòng SP', icon: BookOpen, show: can('cat.x') },
    { href: '/nhan-su', label: 'Nhân sự', subtitle: 'Tài khoản MSNV', icon: Users, show: isAdmin },
    { href: '/doi-mat-khau', label: 'Đổi mật khẩu', subtitle: null, icon: KeyRound, show: true },
  ].filter((i) => i.show);

  const go = (href: string) => {
    router.push(href);
    onCloseMobile?.();
  };

  const content = (
    <aside className="thaco-sidebar w-64 bg-slate-900 text-slate-100 flex flex-col h-screen border-r border-slate-800 select-none shrink-0 sticky top-0">
      <div className="thaco-sidebar-footer p-4 border-b border-slate-800 bg-slate-950/60">
        <div className="flex items-center justify-between gap-2">
          <ThacoLogo variant="light" />
          {onCloseMobile && (
            <button type="button" onClick={onCloseMobile} className="lg:hidden p-1.5 rounded-lg text-slate-400 hover:text-white hover:bg-slate-800" aria-label="Đóng menu">
              <X className="w-4 h-4" />
            </button>
          )}
        </div>
        <div className="mt-3 pt-3 border-t border-slate-800/80 grid grid-cols-3 gap-1.5 text-center">
          {[
            ['THCK', 'text-amber-400', 'Cơ khí'],
            ['TBCD', 'text-cyan-400', 'Chuyên dụng'],
            ['NMK', 'text-purple-400', 'Khuôn gá'],
          ].map(([c, cls, t]) => (
            <div key={c} className="bg-slate-800/70 p-1 rounded border border-slate-700/60">
              <div className={cn('text-[10px] font-bold', cls)}>{c}</div>
              <div className="text-[9px] text-slate-400">{t}</div>
            </div>
          ))}
        </div>
      </div>

      <nav className="flex-1 px-3 py-4 space-y-1 overflow-y-auto">
        <div className="text-[11px] font-semibold text-slate-400 px-3 pb-1 tracking-wider uppercase">Chức năng</div>
        {items.map((it) => {
          const Icon = it.icon;
          const active = pathname === it.href || pathname.startsWith(it.href + '/');
          return (
            <button
              key={it.href}
              type="button"
              onClick={() => go(it.href)}
              className={cn(
                'w-full flex items-center gap-3 px-3 py-2.5 rounded-lg text-sm font-medium transition-all group text-left',
                active ? 'thaco-sidebar-active bg-blue-600 text-white shadow-sm font-semibold' : 'text-slate-200/85 hover:bg-white/10 hover:text-white'
              )}
            >
              <Icon className={cn('w-4 h-4 shrink-0', active ? 'text-white' : 'text-slate-400')} />
              <div className="min-w-0">
                <div className="truncate">{it.label}</div>
                {it.subtitle && <div className="text-[10px] text-slate-400 font-normal leading-tight truncate">{it.subtitle}</div>}
              </div>
            </button>
          );
        })}

        <div className="text-[11px] font-semibold text-slate-500 px-3 pt-4 pb-1 tracking-wider uppercase">Sắp có</div>
        {SAP_CO.map((it) => {
          const Icon = it.icon;
          return (
            <div key={it.label} className="flex items-center justify-between gap-2 px-3 py-2 rounded-lg text-xs text-slate-500 cursor-not-allowed" title="Đang dựng lại trên Supabase">
              <div className="flex items-center gap-3 min-w-0">
                <Icon className="w-4 h-4 shrink-0 text-slate-600" />
                <span className="truncate">{it.label}</span>
              </div>
              <span className="text-[9px] px-1.5 py-0.5 rounded bg-slate-800 text-slate-400 shrink-0">{it.moc}</span>
            </div>
          );
        })}
      </nav>

      {profile && (
        <div className="thaco-sidebar-footer p-3 border-t border-slate-800 bg-slate-950/80">
          <div className="flex items-center justify-between px-2 py-2 bg-black/25 rounded-lg border border-white/10">
            <div className="min-w-0 pr-2">
              <div className="text-xs font-semibold text-white truncate">{tenNguoiDung(profile.msnv, profile.full_name)}</div>
              <div className="text-[10px] text-slate-400 truncate">
                {isAdmin ? 'Quản trị viên' : 'Người dùng'} · {plantLabel(profile.plant)}
              </div>
            </div>
            <button
              type="button"
              onClick={async () => {
                await logout();
                router.replace('/login');
              }}
              className="p-1.5 text-slate-400 hover:text-rose-400 hover:bg-slate-800 rounded-md transition shrink-0"
              title="Đăng xuất"
            >
              <LogOut className="w-3.5 h-3.5" />
            </button>
          </div>
        </div>
      )}
    </aside>
  );

  return (
    <>
      <div className="hidden lg:block shrink-0">{content}</div>
      {isMobileOpen && (
        <div className="fixed inset-0 z-50 lg:hidden flex">
          <div className="fixed inset-0 bg-slate-950/60" onClick={onCloseMobile} />
          <div className="relative z-10">{content}</div>
        </div>
      )}
    </>
  );
};
