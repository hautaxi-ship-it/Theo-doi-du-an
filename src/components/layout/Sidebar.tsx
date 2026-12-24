'use client';

// Menu 2 tầng (src/lib/menu.ts, docs/cau-truc-phan-mem.md mục 4):
//  - Thanh phân hệ (cột trái hẹp, biến --sb-*): biểu tượng + tên ngắn.
//  - Khung mục con ngay bên phải (biến --sm-*): tên đầy đủ của phân hệ và các mục; thu / mở nhớ theo người dùng.
//  - Điện thoại: ngăn kéo, danh sách phân hệ trượt sang màn mục con.
// Mục đã làm hiện theo quyền; mục chưa làm có nhãn "Sắp có".
import React, { useEffect, useState } from 'react';
import { usePathname, useRouter } from 'next/navigation';
import {
  ArrowLeft,
  ArrowLeftRight,
  BarChart3,
  ChevronRight,
  ChevronsLeft,
  ClipboardList,
  Cog,
  Compass,
  Factory,
  FileText,
  Layers,
  ShieldCheck,
  Warehouse,
  X,
  type LucideIcon,
} from 'lucide-react';
import { useLuu } from '@/components/chung';
import { useSubModules } from '@/components/don-hang/common';
import { useAuth } from '@/context/AuthContext';
import { MENU, findMenu, itemHref, itemVisible, type MenuModule } from '@/lib/menu';
import { cn } from '@/lib/utils';
import { ThacoLogo } from './ThacoLogo';
import { useViecCho } from './viec-cho';

interface SidebarProps {
  isMobileOpen?: boolean;
  onCloseMobile?: () => void;
}

const ICON: Record<string, LucideIcon> = {
  'dieu-hanh': Compass,
  'don-hang': FileText,
  'ke-hoach': ClipboardList,
  'ky-thuat': Cog,
  io: ArrowLeftRight,
  kho: Warehouse,
  'tien-do': BarChart3,
  'chat-luong': ShieldCheck,
  'nen-tang': Factory,
};

/** Một ô trên thanh phân hệ; ô "Giai đoạn 2–3" gộp nhiều phân hệ */
interface Muc {
  id: string;
  short: string;
  label: string;
  icon: LucideIcon;
  mods: MenuModule[];
}

const SAU = 'gd23';

export const Sidebar: React.FC<SidebarProps> = ({ isMobileOpen = false, onCloseMobile }) => {
  const router = useRouter();
  const pathname = usePathname();
  const { isAdmin, can } = useAuth();
  const sub = useSubModules();
  const viec = useViecCho();

  const hienMuc = (m: MenuModule) => m.items.filter((i) => itemVisible(i, can, isAdmin));
  const gd1 = [...MENU.filter((m) => m.stage === 'GD1' && m.id !== 'nen-tang'), ...MENU.filter((m) => m.id === 'nen-tang')];
  const danhSach: Muc[] = [
    ...gd1.map((m) => ({ id: m.id, short: m.short, label: m.label, icon: ICON[m.id] || Factory, mods: [m] })),
    { id: SAU, short: 'Giai đoạn 2–3', label: 'Giai đoạn 2–3', icon: Layers, mods: MENU.filter((m) => m.stage !== 'GD1') },
  ].filter((x) => x.mods.some((m) => hienMuc(m).length));

  const cur = findMenu(pathname);
  const dangO = cur ? (cur.m.stage === 'GD1' ? cur.m.id : SAU) : null;

  // Khung mục con: theo trang đang mở, trừ khi vừa bấm xem phân hệ khác
  const [chon, setChon] = useState<string | null>(null);
  const [thu, setThu] = useLuu<boolean>('menu:thu', false);
  useEffect(() => setChon(null), [pathname]);
  const xem = danhSach.find((x) => x.id === (chon || dangO)) || null;
  const moKhung = !thu && !!xem;

  // Điện thoại: null = danh sách phân hệ
  const [man, setMan] = useState<string | null>(null);
  const [truot, setTruot] = useState<Muc | null>(null); // giữ nội dung khi đang trượt về
  useEffect(() => {
    if (isMobileOpen) setMan(null);
  }, [isMobileOpen]);
  useEffect(() => {
    if (!isMobileOpen || !onCloseMobile) return;
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onCloseMobile();
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [isMobileOpen, onCloseMobile]);

  const go = (href: string) => {
    router.push(href);
    onCloseMobile?.();
  };

  const cacMuc = (x: Muc) => (
    <div className="pb-2">
      {x.mods.map((m) => {
        const items = hienMuc(m);
        return (
          <React.Fragment key={m.id}>
            {x.mods.length > 1 && <div className="app-sm-mod px-3 pt-3 pb-1 text-xs font-black">{m.label}</div>}
            {Array.from(new Set(items.map((i) => i.group))).map((g) => (
              <section key={g} className="app-sm-group" aria-label={g}>
                <h3 className="app-sm-gtitle px-3 pt-3 pb-1 text-[11px] font-bold uppercase tracking-wider">{g}</h3>
                <ul>
                  {items
                    .filter((i) => i.group === g)
                    .map((i) => {
                      const h = itemHref(m, i);
                      const active = pathname === h || pathname.startsWith(h + '/');
                      const tat = !!i.sub && sub !== null && !sub[i.sub];
                      const nhan = tat ? 'Tạm chưa dùng' : !i.href ? 'Sắp có' : null;
                      const so = viec[`${m.id}/${i.id}`] || 0;
                      const Icon = i.icon;
                      return (
                        <li key={i.id} className="app-sm-li px-2 py-px">
                          <button
                            type="button"
                            onClick={() => go(h)}
                            title={i.label}
                            aria-current={active ? 'page' : undefined}
                            className={cn('app-sm-item relative w-full h-10 flex items-center gap-2 pl-2.5 pr-1.5 rounded-md text-xs leading-4 text-left', active ? 'font-bold' : 'font-medium', nhan && !active && 'app-sm-off')}
                          >
                            <Icon className="w-4 h-4 shrink-0" aria-hidden="true" />
                            <span className="flex-1 min-w-0 line-clamp-2">{i.label}</span>
                            {nhan && <span className="app-sm-tag leading-4 px-1.5 rounded shrink-0 whitespace-nowrap">{nhan}</span>}
                            {so > 0 && (
                              <span className="app-sm-so shrink-0 min-w-[20px] px-1 rounded-full text-center text-[11px] leading-5 font-bold" aria-label={`${so} việc đang chờ`}>
                                {so > 99 ? '99+' : so}
                              </span>
                            )}
                          </button>
                        </li>
                      );
                    })}
                </ul>
              </section>
            ))}
          </React.Fragment>
        );
      })}
    </div>
  );

  const may = (
    <div className="hidden lg:flex h-screen shrink-0 select-none">
      <aside className="app-sb w-[88px] h-full flex flex-col border-r border-sb-line">
        <button type="button" onClick={() => router.push('/')} className="h-16 shrink-0 flex items-center justify-center border-b border-sb-line" title="THACO ID TECH & AUTO · Về trang đầu">
          <ThacoLogo variant="light" compact />
        </button>
        <nav className="flex-1 overflow-y-auto overflow-x-hidden" aria-label="Phân hệ">
          {danhSach.map((x) => {
            const Icon = x.icon;
            const sang = x.id === (moKhung ? xem!.id : dangO);
            return (
              <button
                key={x.id}
                type="button"
                title={x.label}
                aria-current={x.id === dangO ? 'true' : undefined}
                aria-expanded={moKhung && xem!.id === x.id}
                onClick={() => {
                  setChon(x.id);
                  setThu(false);
                }}
                className={cn('relative w-full flex flex-col items-center gap-1 px-1 py-2.5 border-b border-sb-line text-center', sang ? 'bg-sb-card' : 'hover:bg-sb-hover')}
              >
                {sang && <span className="absolute left-0 top-0 bottom-0 w-[3px] bg-sb-mark" aria-hidden="true" />}
                <Icon className="w-5 h-5 shrink-0" />
                <span className={cn('text-[10px] leading-tight', sang ? 'font-bold' : 'font-semibold')}>{x.short}</span>
              </button>
            );
          })}
        </nav>
      </aside>
      {moKhung && (
        <aside className="app-sm w-[230px] h-full flex flex-col border-r" aria-label={`Mục của ${xem!.label}`}>
          <div className="app-sm-head h-16 shrink-0 flex items-center justify-between gap-2 pl-4 pr-2 border-b">
            <h2 className="app-sm-title text-[13px] font-black leading-snug">{xem!.label}</h2>
            <button type="button" onClick={() => setThu(true)} className="app-sm-item p-1.5 rounded-md shrink-0" title="Thu khung mục con" aria-label="Thu khung mục con">
              <ChevronsLeft className="w-4 h-4" />
            </button>
          </div>
          <nav className="flex-1 overflow-y-auto">{cacMuc(xem!)}</nav>
        </aside>
      )}
    </div>
  );

  const dienThoai = isMobileOpen && (
    <div className="fixed inset-0 z-50 lg:hidden flex" role="dialog" aria-modal="true" aria-label="Menu">
      <div className="app-sb-overlay fixed inset-0" onClick={onCloseMobile} aria-hidden="true" />
      <div className="relative z-10 w-72 max-w-[85vw] h-full overflow-hidden shadow-2xl select-none">
        {/* màn 1: phân hệ */}
        <aside className={cn('app-sb absolute inset-0 flex flex-col transition-[transform,visibility] duration-200', man && '-translate-x-full invisible')}>
          <div className="flex items-center justify-between gap-2 p-4 border-b border-sb-line">
            <ThacoLogo variant="light" />
            <button type="button" onClick={onCloseMobile} className="p-1.5 rounded-lg hover:bg-sb-hover" aria-label="Đóng menu">
              <X className="w-4 h-4" />
            </button>
          </div>
          <nav className="flex-1 overflow-y-auto" aria-label="Phân hệ">
            {danhSach.map((x) => {
              const Icon = x.icon;
              return (
                <button
                  key={x.id}
                  type="button"
                  onClick={() => {
                    setTruot(x);
                    setMan(x.id);
                  }}
                  className={cn('relative w-full flex items-center gap-3 px-4 py-3.5 border-b border-sb-line text-left text-[13px] font-semibold', x.id === dangO ? 'bg-sb-card' : 'hover:bg-sb-hover')}
                >
                  {x.id === dangO && <span className="absolute left-0 top-0 bottom-0 w-[3px] bg-sb-mark" aria-hidden="true" />}
                  <Icon className="w-5 h-5 shrink-0" />
                  <span className="flex-1">{x.label}</span>
                  <ChevronRight className="w-4 h-4 opacity-80" />
                </button>
              );
            })}
          </nav>
        </aside>
        {/* màn 2: mục con */}
        <aside className={cn('app-sm absolute inset-0 flex flex-col transition-[transform,visibility] duration-200', !man && 'translate-x-full invisible')}>
          <div className="app-sm-head flex items-center gap-2 p-3 border-b">
            <button type="button" onClick={() => setMan(null)} className="app-sm-item p-2 rounded-md shrink-0" aria-label="Quay lại danh sách phân hệ">
              <ArrowLeft className="w-4 h-4" />
            </button>
            <h2 className="app-sm-title flex-1 text-sm font-black leading-snug">{truot?.label}</h2>
            <button type="button" onClick={onCloseMobile} className="app-sm-item p-2 rounded-md shrink-0" aria-label="Đóng menu">
              <X className="w-4 h-4" />
            </button>
          </div>
          <nav className="flex-1 overflow-y-auto">{truot && cacMuc(truot)}</nav>
        </aside>
      </div>
    </div>
  );

  return (
    <>
      {may}
      {dienThoai}
    </>
  );
};
