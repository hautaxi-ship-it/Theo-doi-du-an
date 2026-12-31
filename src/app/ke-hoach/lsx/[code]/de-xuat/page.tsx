'use client';

import { AppShell } from '@/components/layout/AppShell';
import { KhDeXuatView } from '@/components/ke-hoach/KhDeXuatView';

export default function Page({ params }: { params: { code: string } }) {
  return (
    <AppShell>
      <KhDeXuatView code={decodeURIComponent(params.code)} />
    </AppShell>
  );
}
