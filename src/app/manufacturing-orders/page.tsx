'use client';

import React, { Suspense, useState, useEffect } from 'react';
import { useSearchParams, useRouter } from 'next/navigation';
import { AppShell } from '@/components/layout/AppShell';
import { ManufacturingOrdersList } from '@/components/manufacturing/ManufacturingOrdersList';
import { MODetailView } from '@/components/manufacturing/MODetailView';
import { CreateManufacturingOrderModal } from '@/components/orders/CreateManufacturingOrderModal';
import { CreateInternalOrderModal } from '@/components/orders/CreateInternalOrderModal';
import { useApp } from '@/context/AppContext';
import { Loader2 } from 'lucide-react';

function ManufacturingOrdersContent() {
  const searchParams = useSearchParams();
  const router = useRouter();
  const {
    manufacturingOrders,
    setSelectedMOId,
    setSelectedOrderId,
    setManufacturingSubTab,
    setActiveView,
  } = useApp();

  const moIdParam = searchParams.get('moId');
  const tabParam = searchParams.get('tab');

  const [activeMOId, setActiveMOId] = useState<string | null>(moIdParam);
  const [isCreateMOOpen, setIsCreateMOOpen] = useState(false);
  const [isCreateIOOpen, setIsCreateIOOpen] = useState(false);
  const [modalPOId, setModalPOId] = useState<string | undefined>(undefined);
  const [modalMOId, setModalMOId] = useState<string | undefined>(undefined);

  useEffect(() => {
    setActiveMOId(moIdParam);
    if (moIdParam) {
      setSelectedMOId(moIdParam);
    }
  }, [moIdParam, setSelectedMOId]);

  useEffect(() => {
    if (tabParam === 'adjustments') {
      setManufacturingSubTab('adjustments');
    }
  }, [tabParam, setManufacturingSubTab]);

  const selectedMOExists = activeMOId && manufacturingOrders.some((m) => m.id === activeMOId);

  return (
    <>
      {selectedMOExists && activeMOId ? (
        <MODetailView
          moId={activeMOId}
          onBack={() => {
            setActiveMOId(null);
            router.replace('/manufacturing-orders');
          }}
          onOpenPO={(poId) => {
            setSelectedOrderId(poId);
            setActiveView('order-detail');
            router.push(`/orders?poId=${poId}`);
          }}
          onOpenCreateIO={(poId, moId) => {
            setModalPOId(poId);
            setModalMOId(moId);
            setIsCreateIOOpen(true);
          }}
        />
      ) : (
        <ManufacturingOrdersList
          onOpenCreateMO={() => setIsCreateMOOpen(true)}
          onOpenCreateIO={(poId, moId) => {
            setModalPOId(poId);
            setModalMOId(moId);
            setIsCreateIOOpen(true);
          }}
          onOpenMODetail={(moId) => {
            setActiveMOId(moId);
            setSelectedMOId(moId);
            router.replace(`/manufacturing-orders?moId=${moId}`);
          }}
          onOpenPODetail={(poId) => {
            setSelectedOrderId(poId);
            router.push(`/orders?poId=${poId}`);
          }}
        />
      )}

      <CreateManufacturingOrderModal
        isOpen={isCreateMOOpen}
        onClose={() => setIsCreateMOOpen(false)}
      />
      <CreateInternalOrderModal
        isOpen={isCreateIOOpen}
        onClose={() => {
          setIsCreateIOOpen(false);
          setModalMOId(undefined);
        }}
        defaultOrderId={modalPOId}
        defaultMOId={modalMOId}
      />
    </>
  );
}

export default function ManufacturingOrdersPage() {
  return (
    <AppShell>
      <Suspense
        fallback={
          <div className="p-10 flex items-center justify-center text-xs text-slate-500 gap-2">
            <Loader2 className="w-4 h-4 animate-spin" />
            <span>Đang tải Lệnh sản xuất...</span>
          </div>
        }
      >
        <ManufacturingOrdersContent />
      </Suspense>
    </AppShell>
  );
}
