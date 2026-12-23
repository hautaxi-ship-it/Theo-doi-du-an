'use client';

// Trang in BBGH: không có menu; bấm "In / Lưu PDF" (trình duyệt lưu ra PDF).
import React, { useEffect, useState } from 'react';
import { MauBbgh } from '@/components/don-hang/mau-bbgh';
import { useAuth } from '@/context/AuthContext';
import { rpc } from '@/lib/supabase';
import type { BbDetailData } from '@/types';

export default function Page() {
  const { loading, session } = useAuth();
  const [n, setN] = useState<BbDetailData | null>(null);
  const [err, setErr] = useState('');
  useEffect(() => {
    if (loading) return;
    if (!session) {
      window.location.replace('/login');
      return;
    }
    const id = Number(new URLSearchParams(window.location.search).get('id'));
    rpc<BbDetailData>('bbgh_get', { p_id: id })
      .then(setN)
      .catch((e) => setErr((e as Error).message));
  }, [loading, session]);
  return (
    <div style={{ background: '#fff', minHeight: '100vh', padding: 8 }}>
      <style>{'@page { size: A4; margin: 8mm } @media print { body { background: #fff !important } }'}</style>
      <div className="no-print" style={{ textAlign: 'center', padding: 8, color: '#000', fontSize: 13 }}>
        {err || (!n && 'Đang tải…')}
        {n && (
          <button type="button" onClick={() => window.print()} style={{ background: '#00529c', color: '#fff', borderRadius: 8, padding: '6px 16px', fontWeight: 700 }}>
            In / Lưu PDF
          </button>
        )}
      </div>
      {n && <MauBbgh n={n} />}
    </div>
  );
}
