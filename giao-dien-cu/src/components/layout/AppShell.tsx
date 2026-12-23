'use client';

import React, { useState, useEffect } from 'react';
import { useRouter } from 'next/navigation';
import { useAuth } from '@/context/AuthContext';
import { useApp } from '@/context/AppContext';
import { Sidebar } from '@/components/layout/Sidebar';
import { Header } from '@/components/layout/Header';
import { CreateOrderModal } from '@/components/orders/CreateOrderModal';
import { CreateManufacturingOrderModal } from '@/components/orders/CreateManufacturingOrderModal';
import { CreateInternalOrderModal } from '@/components/orders/CreateInternalOrderModal';
import { FirebaseConfigModal } from '@/components/config/FirebaseConfigModal';
import { Loader2, AlertCircle, UploadCloud, X } from 'lucide-react';

interface AppShellProps {
  children: React.ReactNode;
}

export const AppShell: React.FC<AppShellProps> = ({ children }) => {
  const router = useRouter();
  const { currentUser, loading: authLoading } = useAuth();
  const {
    selectedOrderId,
    isFirebaseActive,
    isLoading,
    isSeeding,
    isFirestoreEmpty,
    error,
    clearError,
    seedFirestoreWithMockData,
  } = useApp();

  const [isMobileSidebarOpen, setIsMobileSidebarOpen] = useState(false);
  const [isCreateOrderOpen, setIsCreateOrderOpen] = useState(false);
  const [isCreateMOOpen, setIsCreateMOOpen] = useState(false);
  const [isCreateIOOpen, setIsCreateIOOpen] = useState(false);
  const [isFirebaseConfigOpen, setIsFirebaseConfigOpen] = useState(false);

  useEffect(() => {
    if (!authLoading && !currentUser) {
      router.replace('/login');
    }
  }, [authLoading, currentUser, router]);

  if (authLoading || !currentUser) {
    return (
      <div className="min-h-screen bg-slate-100 flex flex-col items-center justify-center p-4">
        <Loader2 className="w-8 h-8 text-blue-600 animate-spin mb-3" />
        <p className="text-xs font-semibold text-slate-600">
          {authLoading ? 'Đang kiểm tra phiên đăng nhập...' : 'Đang chuyển hướng đến trang đăng nhập...'}
        </p>
      </div>
    );
  }

  return (
    <div className="flex h-screen bg-slate-100 overflow-hidden font-sans">
      <Sidebar
        onOpenFirebaseConfig={() => setIsFirebaseConfigOpen(true)}
        isMobileOpen={isMobileSidebarOpen}
        onCloseMobile={() => setIsMobileSidebarOpen(false)}
      />

      <div className="flex-1 flex flex-col min-w-0 overflow-hidden">
        <Header
          onOpenCreateOrder={() => setIsCreateOrderOpen(true)}
          onOpenCreateMO={() => setIsCreateMOOpen(true)}
          onOpenCreateIO={() => setIsCreateIOOpen(true)}
          onOpenFirebaseConfig={() => setIsFirebaseConfigOpen(true)}
          onToggleMobileSidebar={() => setIsMobileSidebarOpen((prev) => !prev)}
        />

        <main className="flex-1 overflow-y-auto bg-slate-100/70 pb-12">
          {error && (
            <div className="mx-6 mt-4 p-3 bg-rose-50 border border-rose-200 rounded-xl flex items-center justify-between text-xs text-rose-800 shadow-2xs">
              <div className="flex items-center gap-2 font-medium">
                <AlertCircle className="w-4 h-4 text-rose-600 shrink-0" />
                <span>{error}</span>
              </div>
              <button onClick={clearError} className="text-rose-500 hover:text-rose-800 p-1">
                <X className="w-4 h-4" />
              </button>
            </div>
          )}

          {isFirebaseActive && isLoading && (
            <div className="mx-6 mt-4 p-3 bg-blue-50 border border-blue-200 rounded-xl flex items-center gap-2.5 text-xs text-blue-800 font-medium">
              <Loader2 className="w-4 h-4 text-blue-600 animate-spin shrink-0" />
              <span>Đang đồng bộ dữ liệu trực tiếp từ Cloud Firestore...</span>
            </div>
          )}

          {isFirestoreEmpty && !error && (
            <div className="mx-6 mt-4 p-3.5 bg-amber-50 border border-amber-200 rounded-xl flex flex-col sm:flex-row sm:items-center justify-between gap-3 text-xs text-amber-900">
              <div>
                <div className="font-bold">Cloud Firestore đã kết nối nhưng các collection đang trống</div>
                <div className="text-[11px] text-amber-700 mt-0.5">
                  Bạn có thể tạo mới đơn hàng ngay hoặc nạp bộ dữ liệu mẫu lên Firestore để kiểm thử.
                </div>
              </div>
              <button
                disabled={isSeeding}
                onClick={() => void seedFirestoreWithMockData()}
                className="px-3.5 py-2 bg-amber-600 hover:bg-amber-700 disabled:opacity-60 text-white rounded-lg font-bold text-xs flex items-center gap-1.5 shrink-0 transition"
              >
                <UploadCloud className="w-4 h-4" />
                <span>{isSeeding ? 'Đang nạp...' : 'Nạp dữ liệu mẫu vào Firestore'}</span>
              </button>
            </div>
          )}

          {children}
        </main>
      </div>

      <CreateOrderModal
        isOpen={isCreateOrderOpen}
        onClose={() => setIsCreateOrderOpen(false)}
      />
      <CreateManufacturingOrderModal
        isOpen={isCreateMOOpen}
        onClose={() => setIsCreateMOOpen(false)}
        defaultOrderId={selectedOrderId || undefined}
      />
      <CreateInternalOrderModal
        isOpen={isCreateIOOpen}
        onClose={() => setIsCreateIOOpen(false)}
        defaultOrderId={selectedOrderId || undefined}
      />
      <FirebaseConfigModal
        isOpen={isFirebaseConfigOpen}
        onClose={() => setIsFirebaseConfigOpen(false)}
      />
    </div>
  );
};
