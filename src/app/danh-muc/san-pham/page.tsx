'use client';

import { AppShell } from '@/components/layout/AppShell';
import { SanPhamView } from '@/components/don-hang/SanPhamView';

export default function Page() {
  return (
    <AppShell>
      <SanPhamView />
    </AppShell>
  );
}
