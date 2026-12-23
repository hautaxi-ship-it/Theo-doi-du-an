'use client';

import { AppShell } from '@/components/layout/AppShell';
import { DanhMucView } from '@/components/danh-muc/DanhMucView';

export default function Page() {
  return (
    <AppShell>
      <DanhMucView />
    </AppShell>
  );
}
