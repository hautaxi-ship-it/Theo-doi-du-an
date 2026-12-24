'use client';

import { AppShell } from '@/components/layout/AppShell';
import { GanttView } from '@/components/ke-hoach/GanttView';

export default function Page() {
  return (
    <AppShell>
      <GanttView />
    </AppShell>
  );
}
