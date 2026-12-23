'use client';

import React from 'react';
import { useRouter, usePathname } from 'next/navigation';
import { useApp } from '@/context/AppContext';
import { useAuth } from '@/context/AuthContext';
import { getSystemRoleMeta } from '@/types';
import {
  LayoutDashboard,
  FileSpreadsheet,
  Factory as FactoryIcon,
  ArrowLeftRight,
  Boxes,
  AlertTriangle,
  RotateCcw,
  Settings,
  Building2,
  Users,
  LogOut,
  BarChart3,
  Package,
  Warehouse,
  GitBranch,
  X,
} from 'lucide-react';
import { cn } from '@/lib/utils';
import { ThacoLogo } from './ThacoLogo';

interface SidebarProps {
  onOpenFirebaseConfig: () => void;
  isMobileOpen?: boolean;
  onCloseMobile?: () => void;
}

export const Sidebar: React.FC<SidebarProps> = ({
  onOpenFirebaseConfig,
  isMobileOpen = false,
  onCloseMobile,
}) => {
  const router = useRouter();
  const pathname = usePathname();
  const { currentUser, userProfile, canManageUsers, logout } = useAuth();
  const {
    activeView,
    setActiveView,
    setSelectedOrderId,
    orders,
    manufacturingOrders,
    internalOrders,
    issues,
    materials,
    moAdjustments,
    warehouseAlertCount,
    isFirebaseActive,
    isSeeding,
    resetToDefaultData,
  } = useApp();

  // Compute metrics for badges
  const pendingMOAdjustmentsCount = moAdjustments.filter((r) => r.status === 'CHO_DUYET').length;
  const openIssuesCount = issues.filter((i) => i.status !== 'DA_KHAC_PHUC' && i.status !== 'DONG').length;
  const criticalIssuesCount = issues.filter(
    (i) => i.severity === 'NGHIEM_TRONG_DUNG_CHUYEN' && i.status !== 'DONG'
  ).length;
  const openInternalOrdersCount = internalOrders.filter(
    (io) => io.status !== 'NGHIEM_THU_DAT'
  ).length;
  const materialShortageCount = materials.filter((m) => m.status === 'CANH_BAO_THIEU').length;

  const moduleRoutes = [
    {
      href: '/dashboard',
      label: 'Tổng quan Kế hoạch',
      subtitle: 'KPI & Cảnh báo ưu tiên',
      icon: LayoutDashboard,
      badge: null as string | number | null,
      badgeClass: '',
    },
    {
      href: '/orders',
      label: 'Quản trị đơn hàng (PO)',
      subtitle: 'Khách hàng & Tiến độ PO',
      icon: FileSpreadsheet,
      badge: orders.length,
      badgeClass: 'bg-blue-100 text-blue-700',
    },
    {
      href: '/materials',
      label: 'Quản trị vật tư',
      subtitle: 'Định mức LSX & Đề nghị mua',
      icon: Boxes,
      badge: materialShortageCount > 0 ? `${materialShortageCount} thiếu` : null,
      badgeClass: 'bg-rose-100 text-rose-700 font-bold animate-pulse',
    },
    {
      href: '/warehouse',
      label: 'Quản lý kho (Sheet)',
      subtitle: 'Tồn chi tiết & Cảnh báo',
      icon: Warehouse,
      badge: warehouseAlertCount > 0 ? `${warehouseAlertCount} CB` : null,
      badgeClass: 'bg-rose-500 text-white font-bold',
    },
    {
      href: '/manufacturing-orders',
      label: 'Lệnh sản xuất (LSX)',
      subtitle: 'Mã chuẩn & Điều chỉnh',
      icon: FactoryIcon,
      badge:
        pendingMOAdjustmentsCount > 0
          ? `${manufacturingOrders.length} (+${pendingMOAdjustmentsCount} ĐC)`
          : manufacturingOrders.length,
      badgeClass:
        pendingMOAdjustmentsCount > 0
          ? 'bg-rose-100 text-rose-700 font-bold'
          : 'bg-amber-100 text-amber-700',
    },
    {
      href: '/progress',
      label: 'Tiến độ sản xuất',
      subtitle: 'Bảng mốc & Biểu đồ Gantt',
      icon: BarChart3,
      badge: 'GANTT',
      badgeClass: 'bg-sky-500/20 text-sky-300 font-bold',
    },
    {
      href: '/product-lines',
      label: 'Theo dòng sản phẩm',
      subtitle: '12 dòng SP (THUG..MOLD)',
      icon: Package,
      badge: 12,
      badgeClass: 'bg-purple-500/20 text-purple-200 font-bold',
    },
    {
      href: '/process-stages',
      label: 'Ánh xạ công đoạn BOM',
      subtitle: 'Tiêu đề BOM → mã chuẩn',
      icon: GitBranch,
      badge: null as string | number | null,
      badgeClass: '',
    },
  ];

  const operationalViews = [
    {
      id: 'internal-orders',
      label: 'Đơn hàng nội bộ (IO)',
      icon: ArrowLeftRight,
      badge: openInternalOrdersCount,
      badgeClass: 'bg-indigo-100 text-indigo-700 font-bold',
      subtitle: 'Chuỗi liên kết 3 NM',
    },
    {
      id: 'issues',
      label: 'Bất cập & Rủi ro',
      icon: AlertTriangle,
      badge: openIssuesCount,
      badgeClass: criticalIssuesCount > 0 ? 'bg-red-500 text-white font-bold' : 'bg-amber-100 text-amber-800',
    },
  ];

  const handleNavigate = (href: string) => {
    router.push(href);
    onCloseMobile?.();
  };

  const sidebarContent = (
    <aside className="thaco-sidebar w-64 bg-slate-900 text-slate-100 flex flex-col h-screen border-r border-slate-800 select-none shrink-0 sticky top-0">
      {/* Brand & Factory Header */}
      <div className="thaco-sidebar-footer p-4 border-b border-slate-800 bg-slate-950/60">
        <div className="flex items-center justify-between gap-2">
          <ThacoLogo variant="light" />
          {onCloseMobile && (
            <button
              type="button"
              onClick={onCloseMobile}
              className="lg:hidden p-1.5 rounded-lg text-slate-400 hover:text-white hover:bg-slate-800"
              aria-label="Đóng menu"
            >
              <X className="w-4 h-4" />
            </button>
          )}
        </div>

        {/* 3 Factories Tags */}
        <div className="mt-3 pt-3 border-t border-slate-800/80 grid grid-cols-3 gap-1.5 text-center">
          <button
            type="button"
            onClick={() => handleNavigate('/manufacturing-orders')}
            className="bg-slate-800/70 hover:bg-slate-800 p-1 rounded border border-slate-700/60 transition"
            title="Tổ hợp Cơ khí"
          >
            <div className="text-[10px] font-bold text-amber-400">THCK</div>
            <div className="text-[9px] text-slate-400">Cơ khí</div>
          </button>
          <button
            type="button"
            onClick={() => handleNavigate('/manufacturing-orders')}
            className="bg-slate-800/70 hover:bg-slate-800 p-1 rounded border border-slate-700/60 transition"
            title="Thiết bị Chuyên dụng"
          >
            <div className="text-[10px] font-bold text-cyan-400">TBCD</div>
            <div className="text-[9px] text-slate-400">Thiết bị</div>
          </button>
          <button
            type="button"
            onClick={() => handleNavigate('/manufacturing-orders')}
            className="bg-slate-800/70 hover:bg-slate-800 p-1 rounded border border-slate-700/60 transition"
            title="Nhà máy Khuôn"
          >
            <div className="text-[10px] font-bold text-purple-400">NMK</div>
            <div className="text-[9px] text-slate-400">Khuôn gá</div>
          </button>
        </div>
      </div>

      {/* Main Navigation */}
      <nav className="flex-1 px-3 py-4 space-y-1 overflow-y-auto">
        <div className="text-[11px] font-semibold text-slate-400 px-3 pb-1 tracking-wider uppercase">
          Các Module Kế Hoạch Khối
        </div>

        {moduleRoutes.map((mod) => {
          const Icon = mod.icon;
          const isActive =
            pathname === mod.href ||
            (mod.href === '/progress' && pathname === '/progress-dashboard') ||
            (pathname === '/' &&
              ((mod.href === '/dashboard' && activeView === 'dashboard') ||
                (mod.href === '/orders' && (activeView === 'orders' || activeView === 'order-detail')) ||
                (mod.href === '/materials' && activeView === 'materials') ||
                (mod.href === '/manufacturing-orders' &&
                  (activeView === 'manufacturing' || activeView === 'mo-detail'))));

          return (
            <button
              key={mod.href}
              onClick={() => handleNavigate(mod.href)}
              className={cn(
                'w-full flex items-center justify-between px-3 py-2.5 rounded-lg text-sm font-medium transition-all group text-left',
                isActive
                  ? 'thaco-sidebar-active bg-blue-600 text-white shadow-sm font-semibold'
                  : 'text-slate-200/85 hover:bg-white/10 hover:text-white'
              )}
            >
              <div className="flex items-center gap-3 min-w-0">
                <Icon
                  className={cn(
                    'w-4 h-4 shrink-0 transition-transform group-hover:scale-110',
                    isActive ? 'text-white' : 'text-slate-400'
                  )}
                />
                <div className="min-w-0">
                  <div className="truncate">{mod.label}</div>
                  {mod.subtitle && (
                    <div className="text-[10px] text-slate-400 font-normal leading-tight truncate">
                      {mod.subtitle}
                    </div>
                  )}
                </div>
              </div>

              {mod.badge !== null && mod.badge !== undefined && (
                <span
                  className={cn(
                    'text-[10px] px-2 py-0.5 rounded-full font-medium shrink-0',
                    isActive ? 'bg-white/20 text-white' : mod.badgeClass
                  )}
                >
                  {mod.badge}
                </span>
              )}
            </button>
          );
        })}

        <div className="text-[11px] font-semibold text-slate-400 px-3 pt-3 pb-1 tracking-wider uppercase">
          Điều phối liên nhà máy
        </div>

        {operationalViews.map((item) => {
          const Icon = item.icon;
          const isOnHome = pathname === '/';
          const isActive = isOnHome && activeView === item.id;

          return (
            <button
              key={item.id}
              onClick={() => {
                setSelectedOrderId(null);
                setActiveView(item.id as any);
                if (pathname !== '/') {
                  router.push('/');
                }
                onCloseMobile?.();
              }}
              className={cn(
                'w-full flex items-center justify-between px-3 py-2 rounded-lg text-sm font-medium transition-all group text-left',
                isActive
                  ? 'thaco-sidebar-active bg-blue-600 text-white shadow-sm font-semibold'
                  : 'text-slate-200/85 hover:bg-white/10 hover:text-white'
              )}
            >
              <div className="flex items-center gap-3">
                <Icon
                  className={cn(
                    'w-4 h-4 transition-transform group-hover:scale-110',
                    isActive ? 'text-white' : 'text-slate-400'
                  )}
                />
                <div>
                  <span>{item.label}</span>
                  {item.subtitle && (
                    <div className="text-[10px] text-slate-400 font-normal leading-tight">
                      {item.subtitle}
                    </div>
                  )}
                </div>
              </div>

              {item.badge !== null && item.badge !== undefined && (
                <span
                  className={cn(
                    'text-[11px] px-2 py-0.5 rounded-full font-medium',
                    isActive ? 'bg-white/20 text-white' : item.badgeClass
                  )}
                >
                  {item.badge}
                </span>
              )}
            </button>
          );
        })}
        {canManageUsers && (
          <div className="pt-3 mt-3 border-t border-slate-800/80">
            <div className="text-[11px] font-semibold text-slate-400 px-3 pb-1 tracking-wider uppercase">
              Quản trị hệ thống
            </div>
            <button
              onClick={() => handleNavigate('/users')}
              className={cn(
                'w-full flex items-center justify-between px-3 py-2.5 rounded-lg text-sm font-medium transition-all group text-left',
                pathname === '/users'
                  ? 'thaco-sidebar-active bg-blue-600 text-white shadow-sm font-semibold'
                  : 'text-slate-200/85 hover:bg-white/10 hover:text-white'
              )}
            >
              <div className="flex items-center gap-3">
                <Users
                  className={cn(
                    'w-4 h-4 transition-transform group-hover:scale-110',
                    pathname === '/users' ? 'text-white' : 'text-rose-400'
                  )}
                />
                <div>
                  <span>Quản lý người dùng</span>
                  <div className="text-[10px] text-slate-400 font-normal leading-tight">
                    Phân quyền &amp; Tài khoản
                  </div>
                </div>
              </div>
              <span
                className={cn(
                  'text-[10px] px-1.5 py-0.5 rounded font-bold',
                  pathname === '/users' ? 'bg-white/20 text-white' : 'bg-rose-500/20 text-rose-300'
                )}
              >
                {userProfile?.role === 'ADMIN' ? 'ADMIN' : 'KHỐI'}
              </span>
            </button>
          </div>
        )}

        {/* Multi-tier Supply Chain Highlight */}
        <div className="pt-4 mt-4 border-t border-slate-800">
          <div className="text-[11px] font-semibold text-slate-400 px-3 pb-2 uppercase tracking-wider flex items-center justify-between">
            <span>Tải công việc 3 NM</span>
            <Building2 className="w-3.5 h-3.5 text-slate-500" />
          </div>

          <div className="space-y-2.5 px-3 py-2 bg-slate-950/40 rounded-lg border border-slate-800/60 text-xs">
            <div>
              <div className="flex justify-between text-[11px] text-slate-300 mb-1">
                <span className="font-semibold text-amber-400">THCK</span>
                <span>82% công suất</span>
              </div>
              <div className="w-full bg-slate-800 rounded-full h-1.5 overflow-hidden">
                <div className="bg-amber-400 h-1.5 rounded-full" style={{ width: '82%' }}></div>
              </div>
            </div>

            <div>
              <div className="flex justify-between text-[11px] text-slate-300 mb-1">
                <span className="font-semibold text-cyan-400">TBCD</span>
                <span>74% công suất</span>
              </div>
              <div className="w-full bg-slate-800 rounded-full h-1.5 overflow-hidden">
                <div className="bg-cyan-400 h-1.5 rounded-full" style={{ width: '74%' }}></div>
              </div>
            </div>

            <div>
              <div className="flex justify-between text-[11px] text-slate-300 mb-1">
                <span className="font-semibold text-purple-400">NMK</span>
                <span>65% công suất</span>
              </div>
              <div className="w-full bg-slate-800 rounded-full h-1.5 overflow-hidden">
                <div className="bg-purple-400 h-1.5 rounded-full" style={{ width: '65%' }}></div>
              </div>
            </div>
          </div>
        </div>
      </nav>

      {/* Footer & User Info & Mode Switcher */}
      <div className="thaco-sidebar-footer p-3 border-t border-slate-800 bg-slate-950/80 space-y-2">
        {/* Logged-in User Compact Card */}
        {currentUser && (
          <div className="flex items-center justify-between px-2 py-2 bg-black/25 rounded-lg border border-white/10">
            <div className="min-w-0 pr-2">
              <div className="text-xs font-semibold text-white truncate">
                {userProfile?.displayName || currentUser.displayName || currentUser.email}
              </div>
              <div className="text-[10px] text-slate-400 truncate">
                {userProfile?.role ? getSystemRoleMeta(userProfile.role).label : currentUser.email}
              </div>
            </div>
            <button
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
        )}

        {/* Firebase Status & Fallback Indicator */}
        <div className="flex items-center justify-between px-2 py-1.5 bg-black/25 rounded border border-white/10 text-[11px]">
          <div className="flex items-center gap-2">
            <span
              className={cn(
                'w-2 h-2 rounded-full',
                isFirebaseActive ? 'bg-emerald-500 shadow-sm shadow-emerald-500/50' : 'bg-amber-400'
              )}
            ></span>
            <span className="text-slate-300">
              {isFirebaseActive ? 'Firestore Live' : 'Mock Data Store'}
            </span>
          </div>

          <button
            onClick={onOpenFirebaseConfig}
            className="text-slate-400 hover:text-white transition p-1 hover:bg-slate-800 rounded"
            title="Cấu hình Firebase API"
          >
            <Settings className="w-3.5 h-3.5" />
          </button>
        </div>

        <button
          disabled={isSeeding}
          onClick={() => {
            const msg = isFirebaseActive
              ? 'Bạn có chắc muốn nạp toàn bộ dữ liệu mẫu lên Cloud Firestore?'
              : 'Bạn có chắc muốn khôi phục dữ liệu mẫu ban đầu cho toàn bộ hệ thống?';
            if (confirm(msg)) {
              void resetToDefaultData();
            }
          }}
          className="w-full flex items-center justify-center gap-1.5 py-1.5 px-2 rounded bg-slate-800/80 hover:bg-slate-800 disabled:opacity-60 text-slate-300 text-xs transition border border-slate-700/60"
        >
          <RotateCcw className={cn('w-3.5 h-3.5 text-slate-400', isSeeding && 'animate-spin')} />
          <span>
            {isSeeding
              ? 'Đang nạp dữ liệu...'
              : isFirebaseActive
              ? 'Nạp mẫu lên Firestore'
              : 'Nạp lại Mock Data'}
          </span>
        </button>
      </div>
      {/* Close aside + mobile drawer wrapper */}
    </aside>
  );

  return (
    <>
      <div className="hidden lg:block shrink-0">{sidebarContent}</div>

      {isMobileOpen && (
        <div className="fixed inset-0 z-50 lg:hidden flex">
          <div
            className="fixed inset-0 bg-slate-950/60 backdrop-blur-xs"
            onClick={onCloseMobile}
          />
          <div className="relative z-10">{sidebarContent}</div>
        </div>
      )}
    </>
  );
};
