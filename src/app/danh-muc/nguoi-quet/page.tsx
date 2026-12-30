'use client';

import { AppShell } from '@/components/layout/AppShell';
import { NguoiQuetView } from '@/components/ke-hoach/NguoiQuetView';

export default function Page() {
  return (
    <AppShell adminOnly>
      <NguoiQuetView />
    </AppShell>
  );
}
