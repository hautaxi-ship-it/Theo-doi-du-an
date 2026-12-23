'use client';

import { AppShell } from '@/components/layout/AppShell';
import { SapCoView } from '@/components/common/SapCoView';

export default function Page({ params }: { params: { slug: string[] } }) {
  return (
    <AppShell>
      <SapCoView slug={params.slug} />
    </AppShell>
  );
}
