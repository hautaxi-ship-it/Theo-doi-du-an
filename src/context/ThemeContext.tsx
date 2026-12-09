'use client';

import React, { createContext, useContext, useState, useEffect } from 'react';

export type AppTheme = 'light' | 'dark' | 'thaco-blue';

export const APP_THEMES: Record<
  AppTheme,
  { id: AppTheme; label: string; description: string; previewClass: string }
> = {
  light: {
    id: 'light',
    label: 'Light',
    description: 'Giao diện sáng tiêu chuẩn',
    previewClass: 'bg-slate-100 border-slate-300',
  },
  dark: {
    id: 'dark',
    label: 'Dark',
    description: 'Giao diện tối dịu mắt',
    previewClass: 'bg-slate-900 border-slate-700',
  },
  'thaco-blue': {
    id: 'thaco-blue',
    label: 'THACO Blue',
    description: 'Nhận diện xanh dương THACO Industries',
    previewClass: 'bg-[#0A3D78] border-blue-400',
  },
};

const THEME_STORAGE_KEY = 'thaco_app_theme';

interface ThemeContextType {
  theme: AppTheme;
  setTheme: (theme: AppTheme) => void;
}

const ThemeContext = createContext<ThemeContextType>({
  theme: 'light',
  setTheme: () => {},
});

export const ThemeProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [theme, setThemeState] = useState<AppTheme>('light');

  useEffect(() => {
    if (typeof window === 'undefined') return;
    try {
      const saved = localStorage.getItem(THEME_STORAGE_KEY) as AppTheme | null;
      if (saved === 'light' || saved === 'dark' || saved === 'thaco-blue') {
        setThemeState(saved);
      }
    } catch {
      // ignore storage errors
    }
  }, []);

  useEffect(() => {
    if (typeof document === 'undefined') return;
    const root = document.documentElement;
    root.classList.remove('theme-light', 'theme-dark', 'theme-thaco-blue', 'dark');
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
    <ThemeContext.Provider value={{ theme, setTheme }}>
      {children}
    </ThemeContext.Provider>
  );
};

export const useTheme = () => useContext(ThemeContext);
