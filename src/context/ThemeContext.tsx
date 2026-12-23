'use client';

import React, { createContext, useCallback, useContext, useEffect, useState } from 'react';
import { DEFAULT_THEME, THEME_LAST_KEY as LAST_KEY } from '@/lib/theme-boot';

// Giao diện: Xanh nhạt (mặc định) / Sáng / Tối. Màu khai báo một chỗ ở src/app/globals.css (class theme-<id> trên <html>).
// Lưu lựa chọn theo TỪNG NGƯỜI DÙNG trên máy đó (localStorage 'thaco_theme:<id người dùng>'); trước khi đăng nhập
// dùng lựa chọn gần nhất trên máy ('thaco_theme_last'). Đây là thứ duy nhất lưu ở trình duyệt.
export type AppTheme = 'xanh-nhat' | 'sang' | 'toi';

export interface ThemeMeta {
  id: AppTheme;
  label: string;
  description: string;
  swatch: [string, string, string]; // menu, nền trang, màu nhấn
}

export const APP_THEMES: Record<AppTheme, ThemeMeta> = {
  'xanh-nhat': { id: 'xanh-nhat', label: 'Xanh nhạt', description: 'Mặc định, sáng sủa tông xanh dương nhạt', swatch: ['#eaf3fc', '#f5f9fe', '#2f80ed'] },
  sang: { id: 'sang', label: 'Sáng', description: 'Trắng xám trung tính', swatch: ['#ffffff', '#f6f6f7', '#2f80ed'] },
  toi: { id: 'toi', label: 'Tối', description: 'Nền tối dịu mắt', swatch: ['#090e1a', '#0b1220', '#2f80ed'] },
};
export const THEME_ORDER: AppTheme[] = ['xanh-nhat', 'sang', 'toi'];
export { DEFAULT_THEME };
const userKey = (uid: string) => `thaco_theme:${uid}`;
/** Lựa chọn của bản cũ (8 giao diện) → giao diện mới gần nhất */
const LEGACY: Record<string, AppTheme> = { light: 'sang', dark: 'toi' };

function parse(v: string | null): AppTheme | null {
  if (!v) return null;
  if (v in APP_THEMES) return v as AppTheme;
  return LEGACY[v] || (v ? DEFAULT_THEME : null);
}
function read(key: string): AppTheme | null {
  try {
    return parse(localStorage.getItem(key));
  } catch {
    return null;
  }
}
function write(key: string, v: AppTheme) {
  try {
    localStorage.setItem(key, v);
  } catch {
    // bỏ qua lỗi bộ nhớ trình duyệt
  }
}

interface ThemeContextType {
  theme: AppTheme;
  themeMeta: ThemeMeta;
  setTheme: (theme: AppTheme) => void;
  /** AuthProvider gọi khi đăng nhập / đăng xuất để đọc lựa chọn riêng của người đó */
  bindUser: (uid: string | null) => void;
}

const ThemeContext = createContext<ThemeContextType>({
  theme: DEFAULT_THEME,
  themeMeta: APP_THEMES[DEFAULT_THEME],
  setTheme: () => {},
  bindUser: () => {},
});

export const ThemeProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [theme, setThemeState] = useState<AppTheme>(DEFAULT_THEME);
  const [uid, setUid] = useState<string | null>(null);

  useEffect(() => {
    setThemeState(read(LAST_KEY) || read('thaco_app_theme') || DEFAULT_THEME);
  }, []);

  useEffect(() => {
    const root = document.documentElement;
    Array.from(root.classList)
      .filter((c) => c.startsWith('theme-'))
      .forEach((c) => root.classList.remove(c));
    root.classList.add(`theme-${theme}`);
    root.classList.toggle('dark', theme === 'toi');
  }, [theme]);

  const bindUser = useCallback((id: string | null) => {
    setUid(id);
    if (!id) return;
    const own = read(userKey(id));
    if (own) {
      setThemeState(own);
      write(LAST_KEY, own);
    }
  }, []);

  const setTheme = useCallback(
    (next: AppTheme) => {
      setThemeState(next);
      write(LAST_KEY, next);
      if (uid) write(userKey(uid), next);
    },
    [uid],
  );

  return <ThemeContext.Provider value={{ theme, themeMeta: APP_THEMES[theme], setTheme, bindUser }}>{children}</ThemeContext.Provider>;
};

export const useTheme = () => useContext(ThemeContext);
