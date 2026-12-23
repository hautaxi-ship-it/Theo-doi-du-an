'use client';

import { AppShell } from '@/components/layout/AppShell';
import { TongQuanDonHangView } from '@/components/don-hang/TongQuanDonHangView';

export default function Page() {
  return (
    <AppShell>
      <TongQuanDonHangView />
    </AppShell>
  );
}
