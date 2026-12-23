'use client';

import { AppShell } from '@/components/layout/AppShell';
import { ChuyenGiaoView } from '@/components/tien-do/ChuyenGiaoView';

export default function Page() {
  return (
    <AppShell>
      <ChuyenGiaoView />
    </AppShell>
  );
}
