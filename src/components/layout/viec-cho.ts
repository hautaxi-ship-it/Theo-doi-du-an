'use client';

// Số việc đang chờ người đăng nhập, khóa theo '<phân hệ>/<mục>' của menu. Máy chủ đã lọc theo quyền và phạm vi.
import { useEffect, useState } from 'react';
import { useAuth } from '@/context/AuthContext';
import { rpc } from '@/lib/supabase';
import type { BbRow, CgListIn } from '@/types';

export function useViecCho() {
  const { can, profile } = useAuth();
  const [so, setSo] = useState<Record<string, number>>({});
  const bbgh = can('bbgh.x');
  const quet = can('scan.x');
  const lsx = can('lsx.x');
  useEffect(() => {
    if (!profile) return;
    let huy = false;
    const dat = (k: string, n: number) => !huy && setSo((s) => ({ ...s, [k]: n }));
    if (bbgh)
      rpc<BbRow[]>('bbgh_list')
        // cùng điều kiện với tab "Việc của tôi" của trang Biên bản giao hàng
        .then((ds) => dat('don-hang/bbgh', ds.filter((n) => n.can_check || n.can_approve || (n.mine && (n.status === 'TRA_LAI' || n.status === 'NHAP'))).length))
        .catch(() => {});
    if (quet)
      rpc<CgListIn>('cg_list', { p_view: 'in', p_limit: 1 })
        .then((r) => dat('tien-do/chuyen-giao', r.total_rows || 0))
        .catch(() => {});
    if (lsx)
      rpc<{ de_xuat: number; dung_huy: number }>('lsx_cho')
        .then((r) => {
          dat('ke-hoach/de-xuat', r.de_xuat);
          dat('ke-hoach/dung-huy', r.dung_huy);
        })
        .catch(() => {});
    return () => {
      huy = true;
    };
  }, [profile?.id, bbgh, quet, lsx]); // eslint-disable-line react-hooks/exhaustive-deps
  return so;
}
