'use client';

import React, { createContext, useContext, useState, useEffect } from 'react';

export type AppTheme =
  | 'light'
  | 'dark'
  | 'thaco-blue'
  | 'ocean-blue'
  | 'rose-pink'
  | 'lavender-purple'
  | 'crimson-red'
  | 'forest-green';

export interface ThemeMeta {
  id: AppTheme;
  label: string;
  description: string;
  isDarkHeader: boolean;
  swatchSidebar: string;
  swatchHeader: string;
  swatchAccent: string;
  swatchBg: string;
}

export const APP_THEMES: Record<AppTheme, ThemeMeta> = {
  light: {
    id: 'light',
    label: 'Light',
    description: 'Mặc định sáng, tương phản cao',
    isDarkHeader: false,
    swatchSidebar: '#0f172a',
    swatchHeader: '#ffffff',
    swatchAccent: '#2563eb',
    swatchBg: '#f8fafc',
  },
  dark: {
    id: 'dark',
    label: 'Dark',
    description: 'Giao diện tối dịu mắt',
    isDarkHeader: true,
    swatchSidebar: '#090e1a',
    swatchHeader: '#0f172a',
    swatchAccent: '#3b82f6',
    swatchBg: '#0b1220',
  },
  'thaco-blue': {
    id: 'thaco-blue',
    label: 'THACO Blue',
    description: 'Xanh dương đậm THACO Industries',
    isDarkHeader: true,
    swatchSidebar: '#072b57',
    swatchHeader: '#0A3D78',
    swatchAccent: '#0284c7',
    swatchBg: '#eef4fb',
  },
  'ocean-blue': {
    id: 'ocean-blue',
    label: 'Ocean Blue',
    description: 'Xanh dương tươi, sáng',
    isDarkHeader: false,
    swatchSidebar: '#0369a1',
    swatchHeader: '#e0f2fe',
    swatchAccent: '#0284c7',
    swatchBg: '#f0f9ff',
  },
  'rose-pink': {
    id: 'rose-pink',
    label: 'Rose Pink',
    description: 'Hồng nhạt thanh lịch, nhẹ nhàng',
    isDarkHeader: false,
    swatchSidebar: '#881337',
    swatchHeader: '#fff1f2',
    swatchAccent: '#e11d48',
    swatchBg: '#fff5f7',
  },
  'lavender-purple': {
    id: 'lavender-purple',
    label: 'Lavender Purple',
    description: 'Tím nhạt hiện đại, tinh tế',
    isDarkHeader: false,
    swatchSidebar: '#4c1d95',
    swatchHeader: '#f5f3ff',
    swatchAccent: '#7c3aed',
    swatchBg: '#faf8ff',
  },
  'crimson-red': {
    id: 'crimson-red',
    label: 'Crimson Red',
    description: 'Đỏ đậm mạnh mẽ, quyết đoán',
    isDarkHeader: true,
    swatchSidebar: '#7f1d1d',
    swatchHeader: '#991b1b',
    swatchAccent: '#dc2626',
    swatchBg: '#fef2f2',
  },
  'forest-green': {
    id: 'forest-green',
    label: 'Forest Green',
    description: 'Xanh lá tự nhiên, bền vững',
    isDarkHeader: true,
    swatchSidebar: '#064e3b',
    swatchHeader: '#065f46',
    swatchAccent: '#059669',
    swatchBg: '#ecfdf5',
  },
};

const VALID_THEME_KEYS = new Set<string>(Object.keys(APP_THEMES));
const THEME_STORAGE_KEY = 'thaco_app_theme';

interface ThemeContextType {
  theme: AppTheme;
  themeMeta: ThemeMeta;
  setTheme: (theme: AppTheme) => void;
}

const ThemeContext = createContext<ThemeContextType>({
  theme: 'light',
  themeMeta: APP_THEMES.light,
  setTheme: () => {},
});

export const ThemeProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [theme, setThemeState] = useState<AppTheme>('light');

  useEffect(() => {
    if (typeof window === 'undefined') return;
    try {
      const saved = localStorage.getItem(THEME_STORAGE_KEY);
      if (saved && VALID_THEME_KEYS.has(saved)) {
        setThemeState(saved as AppTheme);
      }
    } catch {
      // ignore storage errors
    }
  }, []);

  useEffect(() => {
    if (typeof document === 'undefined') return;
    const root = document.documentElement;
    (Object.keys(APP_THEMES) as AppTheme[]).forEach((key) => {
      root.classList.remove(`theme-${key}`);
    });
    root.classList.remove('dark');
    root.classList.add(`theme-${theme}`);
    if (theme === 'dark') {
      root.classList.add('dark');
    }
  }, [theme]);

  const setTheme = (nextTheme: AppTheme) => {
    setThemeState(nextTheme);
    if (typeof window !== 'undefined') {
      try {
        localStorage.setItem(THEME_STORAGE_KEY, nextTheme);
      } catch {
        // ignore storage errors
      }
    }
  };

  return (
    <ThemeContext.Provider value={{ theme, themeMeta: APP_THEMES[theme], setTheme }}>
      {children}
    </ThemeContext.Provider>
  );
};

export const useTheme = () => useContext(ThemeContext);
