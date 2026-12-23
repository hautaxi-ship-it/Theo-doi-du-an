'use client';

import { AppShell } from '@/components/layout/AppShell';
import { KhachHangView } from '@/components/don-hang/KhachHangView';

export default function Page() {
  return (
    <AppShell>
      <KhachHangView />
    </AppShell>
  );
}
