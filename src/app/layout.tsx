import type { Metadata } from 'next';
import './globals.css';
import { AuthProvider } from '@/context/AuthContext';
import { ThemeProvider } from '@/context/ThemeContext';
import { THEME_BOOT_SCRIPT } from '@/lib/theme-boot';

export const metadata: Metadata = {
  title: 'THACO ID TECH & AUTO • Ban Kế hoạch Khối Cơ khí & TBCD',
  description: 'Phần mềm kế hoạch và tiến độ sản xuất khối 3 nhà máy: THCK, TBCD, NMK',
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="vi" suppressHydrationWarning>
      <head>
        <script dangerouslySetInnerHTML={{ __html: THEME_BOOT_SCRIPT }} />
      </head>
      <body className="bg-page text-slate-900 antialiased selection:bg-blue-600 selection:text-white">
        <ThemeProvider>
          <AuthProvider>{children}</AuthProvider>
        </ThemeProvider>
      </body>
    </html>
  );
}
