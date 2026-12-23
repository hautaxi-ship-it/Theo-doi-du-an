'use client';

import { AppShell } from '@/components/layout/AppShell';
import { ThietLapView } from '@/components/nen-tang/ThietLapView';

export default function Page() {
  return (
    <AppShell adminOnly>
      <ThietLapView />
    </AppShell>
  );
}
