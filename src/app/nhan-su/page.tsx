'use client';

import { AppShell } from '@/components/layout/AppShell';
import { NhanSuView } from '@/components/nhan-su/NhanSuView';

export default function Page() {
  return (
    <AppShell adminOnly>
      <NhanSuView />
    </AppShell>
  );
}
