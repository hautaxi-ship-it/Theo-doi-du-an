'use client';

import { AppShell } from '@/components/layout/AppShell';
import { CongDoanBomView } from '@/components/ke-hoach/CongDoanBomView';

export default function Page() {
  return (
    <AppShell>
      <CongDoanBomView />
    </AppShell>
  );
}
