// Dùng chung cho layout.tsx (máy chủ) và ThemeContext (trình duyệt) — file này KHÔNG có 'use client'.
export const DEFAULT_THEME = 'xanh-nhat' as const;
export const THEME_LAST_KEY = 'thaco_theme_last';

/** Chạy trước khi trang hiện ra: gắn class giao diện gần nhất lên <html> để không nháy màu */
export const THEME_BOOT_SCRIPT = `(function(){var d=document.documentElement;try{var v=localStorage.getItem('${THEME_LAST_KEY}')||localStorage.getItem('thaco_app_theme');var m={light:'sang',dark:'toi'};if(v&&!/^(xanh-nhat|sang|toi)$/.test(v))v=m[v]||'${DEFAULT_THEME}';v=v||'${DEFAULT_THEME}';d.classList.add('theme-'+v);if(v==='toi')d.classList.add('dark');}catch(e){d.classList.add('theme-${DEFAULT_THEME}');}})();`;
