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
import { useSubModules } from '@/components/don-hang/common';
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
  const sub = useSubModules();
  const [open, setOpen] = useState<Set<string>>(() => new Set(['tien-do']));
  useEffect(() => {
    if (cur) setOpen((o) => (o.has(cur.m.id) ? o : new Set(o).add(cur.m.id)));
  }, [cur?.m.id]); // eslint-disable-line react-hooks/exhaustive-deps

  // Ngăn kéo điện thoại: Esc để đóng
  useEffect(() => {
    if (!isMobileOpen || !onCloseMobile) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onCloseMobile();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [isMobileOpen, onCloseMobile]);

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
      <div key={m.id} className="border-t border-sb-line first:border-t-0 py-1">
        <div className={cn('relative rounded-lg', isOpen && 'bg-sb-open')}>
          {here && <span className="absolute left-0 top-1 bottom-1 w-[3px] rounded-full bg-sb-mark" aria-hidden="true" />}
          <button
            type="button"
            onClick={() => toggle(m.id)}
            aria-expanded={isOpen}
            className="w-full flex items-start gap-2.5 pl-3.5 pr-2 py-2.5 lg:py-2 rounded-lg text-[13px] font-semibold leading-snug transition text-left text-sb-fg hover:bg-sb-hover"
          >
            <Icon className="w-4 h-4 shrink-0 mt-px" />
            <span className="flex-1 min-w-0 break-words">{m.label}</span>
            {nReady === 0 && (
              <span className="mt-px text-[9px] leading-4 px-1 rounded border border-white/40 text-sb-fg shrink-0 whitespace-nowrap" title="Phân hệ đang chờ làm theo kế hoạch các mốc">
                Sắp có
              </span>
            )}
            <ChevronDown className={cn('w-3.5 h-3.5 shrink-0 mt-0.5 opacity-80 transition-transform', isOpen && 'rotate-180')} />
          </button>
          {isOpen && (
            <div className="ml-5 pl-2 mr-1 border-l border-sb-line space-y-0.5 pb-1.5">
              {items.map((i) => {
                const h = itemHref(m, i);
                const active = pathname === h || pathname.startsWith(h + '/');
                const tat = !!i.sub && sub !== null && !sub[i.sub];
                return (
                  <button
                    key={i.id}
                    type="button"
                    onClick={() => go(h)}
                    aria-current={active ? 'page' : undefined}
                    className={cn(
                      'w-full flex items-start justify-between gap-2 px-2.5 py-2 lg:py-1.5 rounded-md text-xs leading-snug transition text-left',
                      active ? 'bg-sb-active text-sb-active-fg font-bold shadow-sm' : 'text-sb-muted hover:bg-sb-hover hover:text-sb-fg',
                      tat && !active && 'opacity-50'
                    )}
                  >
                    <span className="min-w-0 break-words">{i.label}</span>
                    {tat && <span className="text-[9px] leading-4 px-1 rounded border border-current shrink-0 whitespace-nowrap">Tạm chưa dùng</span>}
                    {!i.href && !active && (
                      <span className="text-[9px] leading-4 px-1 rounded border border-white/30 text-sb-fg/90 shrink-0 whitespace-nowrap" title="Chức năng đang chờ làm">
                        Sắp có
                      </span>
                    )}
                  </button>
                );
              })}
            </div>
          )}
        </div>
      </div>
    );
  };

  /** Nhóm menu: Giai đoạn 1 / Nền tảng dùng chung / Giai đoạn 2 – 3, ngăn bằng đường kẻ */
  const group = (title: string | null, mods: MenuModule[], first = false) => (
    <div className={cn('pb-1', !first && 'mt-2 pt-2 border-t-2 border-sb-line')}>
      {title && <div className="text-[10px] font-bold text-sb-muted px-3 pt-1 pb-1 tracking-wider uppercase">{title}</div>}
      {mods.map(renderModule)}
    </div>
  );

  // THCK / TBCD / NMK: nền trắng mờ, chữ trắng; vạch màu nhà máy ở trên
  const PLANTS: [string, string, string][] = [
    ['THCK', 'border-t-amber-300', 'Cơ khí'],
    ['TBCD', 'border-t-cyan-300', 'Chuyên dụng'],
    ['NMK', 'border-t-purple-300', 'Khuôn gá'],
  ];

  const content = (
    <aside className="app-sb w-64 max-w-[85vw] bg-sb text-sb-fg flex flex-col h-screen border-r border-sb-line select-none shrink-0 sticky top-0">
      <div className="p-4 border-b border-sb-line">
        <div className="flex items-center justify-between gap-2">
          <ThacoLogo variant="light" />
          {onCloseMobile && (
            <button type="button" onClick={onCloseMobile} className="lg:hidden p-1.5 rounded-lg text-sb-fg hover:bg-sb-hover" aria-label="Đóng menu">
              <X className="w-4 h-4" />
            </button>
          )}
        </div>
        <div className="mt-3 grid grid-cols-3 gap-1.5 text-center">
          {PLANTS.map(([c, cls, t]) => (
            <div key={c} className={cn('bg-sb-card p-1 rounded border border-sb-line border-t-2 text-sb-fg', cls)}>
              <div className="text-[10px] font-bold">{c}</div>
              <div className="text-[9px] text-sb-muted">{t}</div>
            </div>
          ))}
        </div>
      </div>

      <nav className="flex-1 px-2 py-2 overflow-y-auto" aria-label="Menu phân hệ">
        {group('Giai đoạn 1', MENU.filter((m) => m.stage === 'GD1' && m.id !== 'nen-tang'), true)}
        {group(null, MENU.filter((m) => m.id === 'nen-tang'))}
        {group('Giai đoạn 2 – 3', MENU.filter((m) => m.stage !== 'GD1'))}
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
              className="p-1.5 text-sb-fg hover:bg-sb-hover rounded-md transition shrink-0"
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
        <div className="fixed inset-0 z-50 lg:hidden flex" role="dialog" aria-modal="true" aria-label="Menu">
          <div className="app-sb-overlay fixed inset-0" onClick={onCloseMobile} aria-hidden="true" />
          <div className="relative z-10 shadow-2xl">{content}</div>
        </div>
      )}
    </>
  );
};
