'use client';

import { AppShell } from '@/components/layout/AppShell';
import { LsxPage } from '@/components/ke-hoach/LsxPage';

export default function Page({ params }: { params: { code: string } }) {
  return (
    <AppShell>
      <LsxPage code={decodeURIComponent(params.code)} />
    </AppShell>
  );
}
