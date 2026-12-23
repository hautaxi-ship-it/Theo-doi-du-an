'use client';

import React, { useEffect, useState } from 'react';
import { usePathname, useRouter } from 'next/navigation';
import {
  ArrowLeftRight,
  BarChart3,
  ChevronDown,
  ClipboardList,
  Cog,
  Compass,
  DollarSign,
  Factory,
  FileText,
  LogOut,
  ShieldCheck,
  ShoppingCart,
  Warehouse,
  Wrench,
  X,
  type LucideIcon,
} from 'lucide-react';
import { useAuth } from '@/context/AuthContext';
import { tenNguoiDung } from '@/lib/msnv';
import { MENU, findMenu, itemHref, itemVisible, type MenuModule } from '@/lib/menu';
import { plantLabel } from '@/types';
import { cn } from '@/lib/utils';
import { ThacoLogo } from './ThacoLogo';

interface SidebarProps {
  isMobileOpen?: boolean;
  onCloseMobile?: () => void;
}

// Menu 2 cấp theo phân hệ (src/lib/menu.ts, docs/cau-truc-phan-mem.md). Cấp 1 = phân hệ (bấm để mở / thu), cấp 2 = mục.
// Màu lấy từ biến --sb-* (src/app/globals.css). Mục đã làm hiện theo quyền (ovw.x, scan.x, his.x, rep.x, data.x, cat.x; Nhân sự chỉ quản trị). Mục chưa làm có nhãn "Sắp có".
const ICON: Record<string, LucideIcon> = {
  'dieu-hanh': Compass,
  'don-hang': FileText,
  'ke-hoach': ClipboardList,
  'ky-thuat': Cog,
  io: ArrowLeftRight,
  kho: Warehouse,
  'tien-do': BarChart3,
  'chat-luong': ShieldCheck,
  'mua-hang': ShoppingCart,
  'thiet-bi': Wrench,
  'gia-thanh': DollarSign,
  'nen-tang': Factory,
};

export const Sidebar: React.FC<SidebarProps> = ({ isMobileOpen = false, onCloseMobile }) => {
  const router = useRouter();
  const pathname = usePathname();
  const { profile, isAdmin, can, logout } = useAuth();
  const cur = findMenu(pathname);
  const [open, setOpen] = useState<Set<string>>(() => new Set(['tien-do']));
  useEffect(() => {
    if (cur) setOpen((o) => (o.has(cur.m.id) ? o : new Set(o).add(cur.m.id)));
  }, [cur?.m.id]); // eslint-disable-line react-hooks/exhaustive-deps

  const toggle = (id: string) =>
    setOpen((o) => {
      const n = new Set(o);
      if (n.has(id)) n.delete(id);
      else n.add(id);
      return n;
    });

  const go = (href: string) => {
    router.push(href);
    onCloseMobile?.();
  };

  const renderModule = (m: MenuModule) => {
    const Icon = ICON[m.id] || Factory;
    const items = m.items.filter((i) => itemVisible(i, can, isAdmin));
    if (!items.length) return null;
    const isOpen = open.has(m.id);
    const here = cur?.m.id === m.id;
    const nReady = items.filter((i) => i.href).length;
    return (
      <div key={m.id} className={cn('rounded-lg', isOpen && 'bg-sb-open')}>
        <button
          type="button"
          onClick={() => toggle(m.id)}
          aria-expanded={isOpen}
          className={cn(
            'w-full flex items-center gap-2.5 px-3 py-2.5 lg:py-2 rounded-lg text-[13px] font-semibold transition text-left text-sb-fg hover:bg-sb-hover',
            here && 'font-bold'
          )}
        >
          <Icon className={cn('w-4 h-4 shrink-0', here ? 'text-sb-active' : 'text-sb-muted')} />
          <span className="flex-1 min-w-0 truncate">{m.label}</span>
          {nReady === 0 && <span className="text-[9px] px-1 py-0.5 rounded bg-sb-card border border-sb-line text-sb-muted shrink-0">Sắp có</span>}
          <ChevronDown className={cn('w-3.5 h-3.5 shrink-0 text-sb-muted transition-transform', isOpen && 'rotate-180')} />
        </button>
        {isOpen && (
          <div className="ml-4 pl-2 mr-1 border-l border-sb-line space-y-0.5 pb-1.5">
            {items.map((i) => {
              const h = itemHref(m, i);
              const active = pathname === h || pathname.startsWith(h + '/');
              return (
                <button
                  key={i.id}
                  type="button"
                  onClick={() => go(h)}
                  aria-current={active ? 'page' : undefined}
                  className={cn(
                    'w-full flex items-center justify-between gap-2 px-2.5 py-2 lg:py-1.5 rounded-md text-xs transition text-left',
                    active
                      ? 'bg-sb-active text-sb-active-fg font-semibold shadow-sm'
                      : i.href
                        ? 'text-sb-fg font-medium hover:bg-sb-hover'
                        : 'text-sb-muted hover:bg-sb-hover'
                  )}
                >
                  <span className="truncate">{i.label}</span>
                  {!i.href && !active && <span className="text-[9px] text-sb-muted opacity-80 shrink-0">Sắp có</span>}
                </button>
              );
            })}
          </div>
        )}
      </div>
    );
  };

  const PLANTS: [string, string, string][] = [
    ['THCK', 'text-plant-thck border-t-plant-thck-soft', 'Cơ khí'],
    ['TBCD', 'text-plant-tbcd border-t-plant-tbcd-soft', 'Chuyên dụng'],
    ['NMK', 'text-plant-nmk border-t-plant-nmk-soft', 'Khuôn gá'],
  ];

  const content = (
    <aside className="w-64 max-w-[85vw] bg-sb text-sb-fg flex flex-col h-screen border-r border-sb-line select-none shrink-0 sticky top-0">
      <div className="p-4 border-b border-sb-line">
        <div className="flex items-center justify-between gap-2">
          <ThacoLogo />
          {onCloseMobile && (
            <button type="button" onClick={onCloseMobile} className="lg:hidden p-1.5 rounded-lg text-sb-muted hover:text-sb-fg hover:bg-sb-hover" aria-label="Đóng menu">
              <X className="w-4 h-4" />
            </button>
          )}
        </div>
        <div className="mt-3 grid grid-cols-3 gap-1.5 text-center">
          {PLANTS.map(([c, cls, t]) => (
            <div key={c} className={cn('bg-sb-card p-1 rounded border border-sb-line border-t-2', cls)}>
              <div className="text-[10px] font-bold">{c}</div>
              <div className="text-[9px] text-sb-muted">{t}</div>
            </div>
          ))}
        </div>
      </div>

      <nav className="flex-1 px-2 py-3 space-y-0.5 overflow-y-auto">
        {MENU.filter((m) => m.stage === 'GD1' && m.id !== 'nen-tang').map(renderModule)}
        {MENU.filter((m) => m.id === 'nen-tang').map(renderModule)}
        <div className="text-[10px] font-bold text-sb-muted px-3 pt-4 pb-1 tracking-wider uppercase">Giai đoạn 2 – 3</div>
        {MENU.filter((m) => m.stage !== 'GD1').map(renderModule)}
      </nav>

      {profile && (
        <div className="p-3 border-t border-sb-line">
          <div className="flex items-center justify-between px-2 py-2 bg-sb-card rounded-lg border border-sb-line">
            <div className="min-w-0 pr-2">
              <div className="text-xs font-semibold text-sb-fg truncate">{tenNguoiDung(profile.msnv, profile.full_name)}</div>
              <div className="text-[10px] text-sb-muted truncate">
                {isAdmin ? 'Quản trị viên' : 'Người dùng'} · {plantLabel(profile.plant)}
              </div>
            </div>
            <button
              type="button"
              onClick={async () => {
                await logout();
                router.replace('/login');
              }}
              className="p-1.5 text-sb-muted hover:text-rose-600 hover:bg-sb-hover rounded-md transition shrink-0"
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
