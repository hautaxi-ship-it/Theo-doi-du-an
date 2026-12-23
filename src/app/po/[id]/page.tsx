'use client';

import { AppShell } from '@/components/layout/AppShell';
import { PoPage } from '@/components/don-hang/po/PoPage';

export default function Page({ params }: { params: { id: string } }) {
  return (
    <AppShell>
      <PoPage key={params.id} id={Number(params.id) || 0} />
    </AppShell>
  );
}
