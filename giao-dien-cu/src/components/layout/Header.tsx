'use client';

import React, { useState } from 'react';
import { useRouter } from 'next/navigation';
import { useApp } from '@/context/AppContext';
import { useAuth } from '@/context/AuthContext';
import { useTheme, APP_THEMES, AppTheme } from '@/context/ThemeContext';
import { ThacoLogo } from './ThacoLogo';
import { UserRole, USER_ROLES, getSystemRoleMeta } from '@/types';
import {
  Search,
  Plus,
  Bell,
  UserCheck,
  ChevronDown,
  Layers,
  ArrowLeftRight,
  Factory,
  LogOut,
  Users,
  Menu,
  Sun,
  Moon,
  Palette,
  Check,
} from 'lucide-react';
import { cn } from '@/lib/utils';

interface HeaderProps {
  onOpenCreateOrder: () => void;
  onOpenCreateMO: () => void;
  onOpenCreateIO: () => void;
  onOpenFirebaseConfig: () => void;
  onToggleMobileSidebar?: () => void;
}

export const Header: React.FC<HeaderProps> = ({
  onOpenCreateOrder,
  onOpenCreateMO,
  onOpenCreateIO,
  onOpenFirebaseConfig,
  onToggleMobileSidebar,
}) => {
  const router = useRouter();
  const { currentUser, userProfile, canManageUsers, logout } = useAuth();
  const { theme, themeMeta, setTheme } = useTheme();
  const {
    currentRole,
    setCurrentRole,
    searchQuery,
    setSearchQuery,
    issues,
    materials,
    moAdjustments,
    setActiveView,
    setManufacturingSubTab,
  } = useApp();

  const [showRoleDropdown, setShowRoleDropdown] = useState(false);
  const [showQuickMenu, setShowQuickMenu] = useState(false);
  const [showNotifications, setShowNotifications] = useState(false);
  const [showUserMenu, setShowUserMenu] = useState(false);
  const [showThemeMenu, setShowThemeMenu] = useState(false);

  // Urgent alerts + Pending MO adjustments for managers
  const pendingMOAdjustments = canManageUsers
    ? moAdjustments.filter((r) => r.status === 'CHO_DUYET')
    : [];
  const criticalIssues = issues.filter((i) => i.severity === 'NGHIEM_TRONG_DUNG_CHUYEN' && i.status !== 'DONG');
  const materialAlerts = materials.filter((m) => m.status === 'CANH_BAO_THIEU');
  const totalNotifications =
    pendingMOAdjustments.length + criticalIssues.length + materialAlerts.length;

  return (
    <header className="thaco-header h-16 bg-white border-b border-slate-200 px-4 lg:px-6 flex items-center justify-between gap-3 sticky top-0 z-30 shadow-xs">
      {/* Left: Mobile Sidebar Toggle + THACO Logo + Search */}
      <div className="flex items-center gap-3 flex-1 min-w-0 max-w-2xl">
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

        <button
          type="button"
          onClick={() => router.push('/dashboard')}
          className="hidden sm:inline-flex items-center shrink-0 pr-2 border-r border-slate-200/40"
          title="Về Dashboard Tổng quan"
        >
          <ThacoLogo variant={themeMeta.isDarkHeader ? 'light' : 'dark'} />
        </button>

        <div className="relative flex-1 min-w-[140px]">
          <Search className="w-4 h-4 text-slate-400 absolute left-3.5 top-1/2 -translate-y-1/2" />
          <input
            type="text"
            placeholder="Tìm kiếm mã PO, khách hàng, LSX, IO..."
            value={searchQuery}
            onChange={(e) => setSearchQuery(e.target.value)}
            className="thaco-search-input w-full pl-10 pr-4 py-2 bg-slate-50 hover:bg-slate-100/70 focus:bg-white text-xs border border-slate-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 transition"
          />
          {searchQuery && (
            <button
              onClick={() => setSearchQuery('')}
              className="absolute right-3 top-1/2 -translate-y-1/2 text-xs text-slate-400 hover:text-slate-600"
            >
              ×
            </button>
          )}
        </div>
      </div>

      {/* Right Controls */}
      <div className="flex items-center gap-2 sm:gap-2.5 shrink-0">
        {/* Theme Switcher: 8 themes with color swatch preview */}
        <div className="relative">
          <button
            type="button"
            onClick={() => {
              setShowThemeMenu(!showThemeMenu);
              setShowRoleDropdown(false);
              setShowQuickMenu(false);
              setShowNotifications(false);
              setShowUserMenu(false);
            }}
            className="thaco-header-control flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg border border-slate-200 bg-slate-50 hover:bg-slate-100 text-xs text-slate-700 font-semibold transition"
            title="Đổi giao diện hiển thị (8 theme)"
          >
            {theme === 'dark' ? (
              <Moon className="w-3.5 h-3.5 text-sky-400" />
            ) : theme === 'light' ? (
              <Sun className="w-3.5 h-3.5 text-amber-500" />
            ) : (
              <span
                className="w-3.5 h-3.5 rounded-full border border-white/60 shrink-0 shadow-2xs"
                style={{ backgroundColor: themeMeta.swatchAccent }}
              />
            )}
            <span className="hidden xl:inline">{themeMeta.label}</span>
            <ChevronDown className="w-3 h-3 opacity-60" />
          </button>

          {showThemeMenu && (
            <div className="absolute right-0 mt-2 w-72 bg-white rounded-xl shadow-2xl border border-slate-200 py-2 z-50 max-h-[80vh] overflow-y-auto">
              <div className="px-3.5 py-1.5 border-b border-slate-100 flex items-center justify-between">
                <span className="text-[10px] font-bold text-slate-400 uppercase tracking-wider flex items-center gap-1">
                  <Palette className="w-3 h-3" />
                  <span>Chọn Giao Diện (Theme)</span>
                </span>
                <span className="text-[10px] text-slate-400">8 tùy chọn</span>
              </div>
              <div className="p-1.5 space-y-1">
                {(Object.keys(APP_THEMES) as AppTheme[]).map((tKey) => {
                  const tMeta = APP_THEMES[tKey];
                  const isSelected = theme === tKey;
                  return (
                    <button
                      key={tKey}
                      type="button"
                      onClick={() => {
                        setTheme(tKey);
                        setShowThemeMenu(false);
                      }}
                      className={cn(
                        'w-full text-left px-2.5 py-2 rounded-lg text-xs hover:bg-slate-50 transition flex items-center justify-between gap-2 border',
                        isSelected
                          ? 'bg-blue-50/70 text-slate-900 font-bold border-blue-300'
                          : 'text-slate-700 border-transparent'
                      )}
                    >
                      <div className="flex items-center gap-2.5 min-w-0">
                        {/* Mini 3-dot palette preview (Sidebar / Header / Accent) */}
                        <div className="flex items-center -space-x-1 shrink-0">
                          <span
                            className="w-4 h-4 rounded-full border border-white shadow-2xs"
                            style={{ backgroundColor: tMeta.swatchSidebar }}
                            title="Màu Sidebar"
                          />
                          <span
                            className="w-4 h-4 rounded-full border border-slate-300 shadow-2xs"
                            style={{ backgroundColor: tMeta.swatchHeader }}
                            title="Màu Header"
                          />
                          <span
                            className="w-4 h-4 rounded-full border border-white shadow-2xs"
                            style={{ backgroundColor: tMeta.swatchAccent }}
                            title="Màu nhấn"
                          />
                        </div>
                        <div className="min-w-0">
                          <div className="font-bold text-slate-900 truncate">{tMeta.label}</div>
                          <div className="text-[10px] text-slate-500 font-normal truncate">
                            {tMeta.description}
                          </div>
                        </div>
                      </div>
                      {isSelected && <Check className="w-4 h-4 text-blue-600 shrink-0" />}
                    </button>
                  );
                })}
              </div>
            </div>
          )}
        </div>

        {/* Role Switcher */}
        <div className="relative">
          <button
            onClick={() => {
              setShowRoleDropdown(!showRoleDropdown);
              setShowQuickMenu(false);
              setShowNotifications(false);
              setShowThemeMenu(false);
              setShowUserMenu(false);
            }}
            className="thaco-header-control flex items-center gap-2 px-2.5 py-1.5 rounded-lg border border-slate-200 bg-slate-50 hover:bg-slate-100 text-xs text-slate-700 transition font-medium"
          >
            <UserCheck className="w-4 h-4 text-blue-600" />
            <div className="text-left hidden lg:block">
              <span className="text-[10px] opacity-70 block uppercase font-bold tracking-tight">Vai trò</span>
              <span className="font-semibold">{USER_ROLES[currentRole].title}</span>
            </div>
            <ChevronDown className="w-3.5 h-3.5 opacity-60" />
          </button>

          {showRoleDropdown && (
            <div className="absolute right-0 mt-2 w-72 bg-white rounded-xl shadow-xl border border-slate-200 py-2 z-50 animate-in fade-in slide-in-from-top-2 duration-150">
              <div className="px-3 py-1.5 border-b border-slate-100 text-[11px] font-bold text-slate-400 uppercase tracking-wider">
                Chuyển đổi góc nhìn vai trò
              </div>
              {(Object.keys(USER_ROLES) as UserRole[]).map((r) => (
                <button
                  key={r}
                  onClick={() => {
                    setCurrentRole(r);
                    setShowRoleDropdown(false);
                  }}
                  className={cn(
                    'w-full text-left px-3 py-2 text-xs hover:bg-slate-50 transition flex items-start gap-2.5',
                    currentRole === r ? 'bg-blue-50/80 text-blue-900 font-semibold' : 'text-slate-700'
                  )}
                >
                  <span
                    className={cn(
                      'w-2 h-2 rounded-full mt-1.5 shrink-0',
                      currentRole === r ? 'bg-blue-600' : 'bg-slate-300'
                    )}
                  />
                  <div>
                    <div className="font-medium">{USER_ROLES[r].title}</div>
                    <div className="text-[11px] text-slate-500 line-clamp-1">{USER_ROLES[r].description}</div>
                  </div>
                </button>
              ))}
            </div>
          )}
        </div>

        {/* Notifications Icon & Popover */}
        <div className="relative">
          <button
            onClick={() => {
              setShowNotifications(!showNotifications);
              setShowRoleDropdown(false);
              setShowQuickMenu(false);
            }}
            className="relative p-2 rounded-lg border border-slate-200 hover:bg-slate-50 text-slate-600 transition"
            title="Cảnh báo & Rủi ro khẩn cấp"
          >
            <Bell className="w-4 h-4" />
            {totalNotifications > 0 && (
              <span className="absolute -top-1 -right-1 bg-rose-500 text-white text-[10px] font-bold w-4 h-4 rounded-full flex items-center justify-center animate-bounce">
                {totalNotifications}
              </span>
            )}
          </button>

          {showNotifications && (
            <div className="absolute right-0 mt-2 w-80 bg-white rounded-xl shadow-xl border border-slate-200 p-3 z-50">
              <div className="flex items-center justify-between pb-2 border-b border-slate-100 text-xs font-bold text-slate-800">
                <span>Cảnh báo dây chuyền ({totalNotifications})</span>
                <span className="text-[10px] text-rose-600 font-medium bg-rose-50 px-2 py-0.5 rounded">Rủi ro cao</span>
              </div>

              <div className="divide-y divide-slate-100 max-h-72 overflow-y-auto text-xs py-1">
                {pendingMOAdjustments.map((adj) => (
                  <button
                    key={adj.id}
                    type="button"
                    onClick={() => {
                      setActiveView('manufacturing');
                      setManufacturingSubTab('adjustments');
                      setShowNotifications(false);
                      router.push('/');
                    }}
                    className="w-full text-left py-2.5 px-1 hover:bg-amber-50/70 rounded transition"
                  >
                    <div className="flex items-center justify-between text-amber-700 font-bold text-[11px]">
                      <span>[Chờ duyệt điều chỉnh LSX] {adj.moCode}</span>
                      <span className="text-[10px] underline">Duyệt ngay</span>
                    </div>
                    <p className="text-slate-700 font-medium line-clamp-2 mt-0.5">{adj.reason}</p>
                    <div className="text-[10px] text-slate-400 mt-1">
                      Đề xuất bởi: {adj.requestedByName} • PO: {adj.orderCode}
                    </div>
                  </button>
                ))}

                {criticalIssues.map((iss) => (
                  <div key={iss.id} className="py-2.5">
                    <div className="flex items-center gap-1.5 text-rose-600 font-semibold text-[11px]">
                      <span>[Dừng chuyền] {iss.orderCode}</span>
                    </div>
                    <p className="text-slate-700 font-medium line-clamp-2 mt-0.5">{iss.title}</p>
                    <div className="text-[10px] text-slate-400 mt-1 flex justify-between">
                      <span>Phụ trách: {iss.assignee}</span>
                      <span className="text-rose-600 font-bold">Chậm {iss.delayDaysImpact} ngày</span>
                    </div>
                  </div>
                ))}

                {materialAlerts.map((mat) => (
                  <div key={mat.id} className="py-2.5">
                    <div className="flex items-center gap-1.5 text-amber-600 font-semibold text-[11px]">
                      <span>[Thiếu vật tư] {mat.materialCode}</span>
                    </div>
                    <p className="text-slate-700 font-medium line-clamp-2 mt-0.5">{mat.materialName}</p>
                    <div className="text-[10px] text-slate-400 mt-1">
                      <span>Thiếu {mat.shortageQty} {mat.unit} ({mat.supplier || 'NCC'})</span>
                    </div>
                  </div>
                ))}

                {totalNotifications === 0 && (
                  <div className="py-4 text-center text-slate-400 text-xs">
                    Không có cảnh báo dừng chuyền nào. Hệ thống vận hành ổn định.
                  </div>
                )}
              </div>
            </div>
          )}
        </div>

        {/* Quick Action Button with dropdown */}
        <div className="relative">
          <button
            onClick={() => {
              setShowQuickMenu(!showQuickMenu);
              setShowRoleDropdown(false);
              setShowNotifications(false);
              setShowUserMenu(false);
              setShowThemeMenu(false);
            }}
            className="thaco-btn-primary flex items-center gap-1.5 px-3 py-2 bg-blue-600 hover:bg-blue-700 text-white rounded-lg text-xs font-semibold shadow-sm transition"
          >
            <Plus className="w-4 h-4" />
            <span className="hidden sm:inline">Tạo mới</span>
            <ChevronDown className="w-3.5 h-3.5" />
          </button>

          {showQuickMenu && (
            <div className="absolute right-0 mt-2 w-60 bg-white rounded-xl shadow-xl border border-slate-200 py-1.5 z-50">
              <button
                onClick={() => {
                  onOpenCreateOrder();
                  setShowQuickMenu(false);
                }}
                className="w-full text-left px-3 py-2 text-xs text-slate-700 hover:bg-blue-50 hover:text-blue-700 font-medium flex items-center gap-2.5"
              >
                <div className="w-6 h-6 rounded bg-blue-100 text-blue-600 flex items-center justify-center">
                  <Layers className="w-3.5 h-3.5" />
                </div>
                <div>
                  <div className="font-semibold">Đơn hàng khách (PO)</div>
                  <div className="text-[10px] text-slate-400">Xuất khẩu hoặc Trong nước</div>
                </div>
              </button>

              <button
                onClick={() => {
                  onOpenCreateMO();
                  setShowQuickMenu(false);
                }}
                className="w-full text-left px-3 py-2 text-xs text-slate-700 hover:bg-amber-50 hover:text-amber-700 font-medium flex items-center gap-2.5"
              >
                <div className="w-6 h-6 rounded bg-amber-100 text-amber-600 flex items-center justify-center">
                  <Factory className="w-3.5 h-3.5" />
                </div>
                <div>
                  <div className="font-semibold">Lệnh sản xuất (MO)</div>
                  <div className="text-[10px] text-slate-400">Gán cho THCK / TBCD / NMK</div>
                </div>
              </button>

              <button
                onClick={() => {
                  onOpenCreateIO();
                  setShowQuickMenu(false);
                }}
                className="w-full text-left px-3 py-2 text-xs text-slate-700 hover:bg-indigo-50 hover:text-indigo-700 font-medium flex items-center gap-2.5"
              >
                <div className="w-6 h-6 rounded bg-indigo-100 text-indigo-600 flex items-center justify-center">
                  <ArrowLeftRight className="w-3.5 h-3.5" />
                </div>
                <div>
                  <div className="font-semibold text-indigo-900">Đơn hàng nội bộ (IO)</div>
                  <div className="text-[10px] text-slate-400">Liên kết bắt buộc Đơn khách/LSX</div>
                </div>
              </button>
            </div>
          )}
        </div>

        {/* User Profile & Logout */}
        {currentUser && (
          <div className="relative pl-1 border-l border-slate-200">
            <button
              onClick={() => {
                setShowUserMenu(!showUserMenu);
                setShowRoleDropdown(false);
                setShowQuickMenu(false);
                setShowNotifications(false);
              }}
              className="flex items-center gap-2 px-2 py-1.5 rounded-lg hover:bg-slate-100 transition text-left"
            >
              {currentUser.photoURL ? (
                // eslint-disable-next-line @next/next/no-img-element
                <img
                  src={currentUser.photoURL}
                  alt={currentUser.displayName || 'Avatar'}
                  className="w-7 h-7 rounded-full object-cover border border-slate-200"
                />
              ) : (
                <div className="w-7 h-7 rounded-full bg-slate-800 text-white text-xs font-bold flex items-center justify-center">
                  {(userProfile?.displayName || currentUser.displayName || currentUser.email || 'U')
                    .charAt(0)
                    .toUpperCase()}
                </div>
              )}
              <div className="hidden md:block max-w-[130px]">
                <div className="text-xs font-bold text-slate-900 truncate">
                  {userProfile?.displayName || currentUser.displayName || 'Người dùng'}
                </div>
                <div className="text-[10px] text-slate-500 truncate">
                  {userProfile?.role ? getSystemRoleMeta(userProfile.role).label : currentUser.email}
                </div>
              </div>
              <ChevronDown className="w-3.5 h-3.5 text-slate-400 hidden md:block" />
            </button>

            {showUserMenu && (
              <div className="absolute right-0 mt-2 w-64 bg-white rounded-xl shadow-xl border border-slate-200 py-2 z-50">
                <div className="px-3.5 py-2 border-b border-slate-100">
                  <div className="text-xs font-bold text-slate-900 truncate">
                    {userProfile?.displayName || currentUser.displayName}
                  </div>
                  <div className="text-[11px] text-slate-500 truncate">{currentUser.email}</div>
                  {userProfile?.role && (
                    <span
                      className={cn(
                        'mt-1.5 inline-block text-[10px] font-bold px-2 py-0.5 rounded-full border',
                        getSystemRoleMeta(userProfile.role).badgeClass
                      )}
                    >
                      {getSystemRoleMeta(userProfile.role).label}
                    </span>
                  )}
                </div>

                {canManageUsers && (
                  <button
                    onClick={() => {
                      setShowUserMenu(false);
                      router.push('/users');
                    }}
                    className="w-full text-left px-3.5 py-2 text-xs text-slate-700 hover:bg-slate-50 font-medium flex items-center gap-2"
                  >
                    <Users className="w-3.5 h-3.5 text-blue-600" />
                    <span>Quản lý người dùng</span>
                  </button>
                )}

                <button
                  onClick={async () => {
                    setShowUserMenu(false);
                    await logout();
                    router.replace('/login');
                  }}
                  className="w-full text-left px-3.5 py-2 text-xs text-rose-600 hover:bg-rose-50 font-semibold flex items-center gap-2"
                >
                  <LogOut className="w-3.5 h-3.5" />
                  <span>Đăng xuất</span>
                </button>
              </div>
            )}
          </div>
        )}
      </div>
    </header>
  );
};
