'use client';

// Trang in Packing list gộp cả chuyến cont (theo PO, theo kiện). Màu ghi cố định để in ra giấy trắng.
import React, { useEffect, useState } from 'react';
import type { Chuyen } from '@/components/don-hang/ChuyenContView';
import { MauPacking } from '@/components/don-hang/mau-packing';
import { useAuth } from '@/context/AuthContext';
import { rpc } from '@/lib/supabase';

export default function Page() {
  const { loading, session } = useAuth();
  const [h, setH] = useState<Chuyen | null>(null);
  const [err, setErr] = useState('');
  useEffect(() => {
    if (loading) return;
    if (!session) {
      window.location.replace('/login');
      return;
    }
    const id = Number(new URLSearchParams(window.location.search).get('id'));
    rpc<{ ds: Chuyen[] }>('chuyen_list')
      .then((r) => {
        const c = r.ds.find((x) => x.id === id);
        if (c) setH(c);
        else setErr('Không tìm thấy chuyến cont');
      })
      .catch((e) => setErr((e as Error).message));
  }, [loading, session]);
  return (
    <div style={{ background: '#fff', minHeight: '100vh', padding: 8 }}>
      <style>{'@page { size: A4; margin: 8mm } @media print { body { background: #fff !important } }'}</style>
      <div className="no-print" style={{ textAlign: 'center', padding: 8, color: '#000', fontSize: 13 }}>
        {err || (!h && 'Đang tải…')}
        {h && (
          <button type="button" onClick={() => window.print()} style={{ background: '#00529c', color: '#fff', borderRadius: 8, padding: '6px 16px', fontWeight: 700 }}>
            In / Lưu PDF
          </button>
        )}
      </div>
      {h && <MauPacking h={h} />}
    </div>
  );
}
