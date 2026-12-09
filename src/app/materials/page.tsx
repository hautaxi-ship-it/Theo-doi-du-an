'use client';

import React from 'react';
import { useRouter } from 'next/navigation';
import { AppShell } from '@/components/layout/AppShell';
import { MaterialsManagement } from '@/components/materials/MaterialsManagement';
import { useApp } from '@/context/AppContext';

export default function MaterialsPage() {
  const router = useRouter();
  const { setSelectedOrderId, setSelectedMOId, setActiveView } = useApp();

  return (
    <AppShell>
      <MaterialsManagement
        onNavigatePO={(poId) => {
          setSelectedOrderId(poId);
          setActiveView('order-detail');
          router.push(`/orders?poId=${poId}`);
        }}
        onNavigateMO={(moId) => {
          setSelectedMOId(moId);
          setActiveView('mo-detail');
          router.push(`/manufacturing-orders?moId=${moId}`);
        }}
      />
    </AppShell>
  );
}
