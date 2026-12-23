'use client';

import React, { Suspense, useState, useEffect } from 'react';
import { useSearchParams, useRouter } from 'next/navigation';
import { AppShell } from '@/components/layout/AppShell';
import { OrderList } from '@/components/orders/OrderList';
import { OrderDetailView } from '@/components/orders/OrderDetailView';
import { CreateOrderModal } from '@/components/orders/CreateOrderModal';
import { CreateManufacturingOrderModal } from '@/components/orders/CreateManufacturingOrderModal';
import { CreateInternalOrderModal } from '@/components/orders/CreateInternalOrderModal';
import { CreateIssueModal } from '@/components/orders/CreateIssueModal';
import { useApp } from '@/context/AppContext';
import { ArrowLeft, Loader2 } from 'lucide-react';

function OrdersModuleContent() {
  const searchParams = useSearchParams();
  const router = useRouter();
  const { orders, setSelectedOrderId, setSelectedMOId, setActiveView } = useApp();

  const poIdParam = searchParams.get('poId');
  const [activePOId, setActivePOId] = useState<string | null>(poIdParam);

  const [isCreateOrderOpen, setIsCreateOrderOpen] = useState(false);
  const [isCreateMOOpen, setIsCreateMOOpen] = useState(false);
  const [isCreateIOOpen, setIsCreateIOOpen] = useState(false);
  const [isCreateIssueOpen, setIsCreateIssueOpen] = useState(false);
  const [modalOrderId, setModalOrderId] = useState<string | undefined>(undefined);
  const [modalMOId, setModalMOId] = useState<string | undefined>(undefined);

  useEffect(() => {
    if (poIdParam) {
      setActivePOId(poIdParam);
      setSelectedOrderId(poIdParam);
    }
  }, [poIdParam, setSelectedOrderId]);

  const handleSelectOrder = (orderId: string) => {
    setActivePOId(orderId);
    setSelectedOrderId(orderId);
    router.replace(`/orders?poId=${orderId}`);
  };

  const handleBackToList = () => {
    setActivePOId(null);
    setSelectedOrderId(null);
    router.replace('/orders');
  };

  const selectedPOExists = activePOId && orders.some((o) => o.id === activePOId);

  return (
    <>
      {selectedPOExists && activePOId ? (
        <div>
          <div className="px-6 pt-4 max-w-7xl mx-auto">
            <button
              type="button"
              onClick={handleBackToList}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-white border border-slate-200 hover:bg-slate-50 text-xs font-bold text-slate-700 transition"
            >
              <ArrowLeft className="w-3.5 h-3.5" />
              <span>Quay lại Danh sách Đơn hàng (PO)</span>
            </button>
          </div>

          <OrderDetailView
            orderId={activePOId}
            onOpenCreateMO={(ordId) => {
              setModalOrderId(ordId);
              setIsCreateMOOpen(true);
            }}
            onOpenCreateIO={(ordId, moId) => {
              setModalOrderId(ordId);
              setModalMOId(moId);
              setIsCreateIOOpen(true);
            }}
            onOpenCreateIssue={(ordId) => {
              setModalOrderId(ordId);
              setIsCreateIssueOpen(true);
            }}
            onOpenMODetail={(moId) => {
              setSelectedMOId(moId);
              setActiveView('mo-detail');
              router.push(`/manufacturing-orders?moId=${moId}`);
            }}
          />
        </div>
      ) : (
        <OrderList
          onOpenCreateOrder={() => setIsCreateOrderOpen(true)}
          onSelectOrder={handleSelectOrder}
        />
      )}

      <CreateOrderModal
        isOpen={isCreateOrderOpen}
        onClose={() => setIsCreateOrderOpen(false)}
      />
      <CreateManufacturingOrderModal
        isOpen={isCreateMOOpen}
        onClose={() => setIsCreateMOOpen(false)}
        defaultOrderId={modalOrderId}
      />
      <CreateInternalOrderModal
        isOpen={isCreateIOOpen}
        onClose={() => {
          setIsCreateIOOpen(false);
          setModalMOId(undefined);
        }}
        defaultOrderId={modalOrderId}
        defaultMOId={modalMOId}
      />
      <CreateIssueModal
        isOpen={isCreateIssueOpen}
        onClose={() => setIsCreateIssueOpen(false)}
        defaultOrderId={modalOrderId}
      />
    </>
  );
}

export default function OrdersPage() {
  return (
    <AppShell>
      <Suspense
        fallback={
          <div className="p-10 flex items-center justify-center text-xs text-slate-500 gap-2">
            <Loader2 className="w-4 h-4 animate-spin" />
            <span>Đang tải Quản trị đơn hàng...</span>
          </div>
        }
      >
        <OrdersModuleContent />
      </Suspense>
    </AppShell>
  );
}
