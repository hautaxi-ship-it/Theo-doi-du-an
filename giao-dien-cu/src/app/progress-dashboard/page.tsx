'use client';

import React from 'react';
import { AppShell } from '@/components/layout/AppShell';
import { ProgressModuleContent } from '@/components/manufacturing/ProgressModuleContent';

export default function ProgressDashboardPage() {
  return (
    <AppShell>
      <ProgressModuleContent />
    </AppShell>
  );
}
