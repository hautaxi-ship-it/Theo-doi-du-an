'use client';

import { AppShell } from '@/components/layout/AppShell';
import { ImportBomView } from '@/components/ke-hoach/ImportBomView';

export default function Page({ params }: { params: { code: string } }) {
  return (
    <AppShell>
      <ImportBomView code={decodeURIComponent(params.code)} />
    </AppShell>
  );
}
