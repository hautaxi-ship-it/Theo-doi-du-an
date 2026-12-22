'use client';

import React from 'react';
import { AppShell } from '@/components/layout/AppShell';
import { ProcessStagesManager } from '@/components/settings/ProcessStagesManager';

export default function ProcessStagesPage() {
  return (
    <AppShell>
      <ProcessStagesManager />
    </AppShell>
  );
}
