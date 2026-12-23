'use client';

import React, { useEffect, useState } from 'react';
import { Bell } from 'lucide-react';
import { rpc } from '@/lib/supabase';

interface Notice {
  id: number;
  title: string;
  body: string;
  po_id: number | null;
  at: string;
  read_at: string | null;
}

/** Thông báo đổi hạn PO cho người phụ trách LSX. Không có thông báo thì ẩn nút. */
export function Notices() {
  const [list, setList] = useState<Notice[]>([]);
  const [open, setOpen] = useState(false);
  useEffect(() => {
    rpc<Notice[]>('dh_notices')
      .then(setList)
      .catch(() => setList([]));
  }, []);
  if (!list.length) return null;
  const unread = list.filter((n) => !n.read_at).length;
  return (
    <div className="relative">
      <button
        type="button"
        className="thaco-header-control relative p-2 rounded-lg border border-slate-200 bg-slate-50 text-slate-700"
        title="Thông báo"
        onClick={() => {
          setOpen(!open);
          if (!open && unread) rpc('dh_notice_read').catch(() => {});
        }}
      >
        <Bell className="w-4 h-4" />
        {unread > 0 && <span className="absolute -top-1 -right-1 bg-rose-600 text-white text-[10px] font-bold rounded-full px-1">{unread}</span>}
      </button>
      {open && (
        <div className="absolute right-0 mt-2 w-72 max-w-[calc(100vw-1.5rem)] max-h-[70vh] overflow-y-auto bg-white rounded-xl shadow-2xl border border-slate-200 py-1 z-50">
          {list.map((n) => (
            <a key={n.id} href={n.po_id ? `/po?id=${n.po_id}` : '#'} className="block px-3 py-2 text-xs hover:bg-slate-50 border-b border-slate-100">
              <div className="font-bold text-slate-900">{n.title}</div>
              <div className="text-slate-500">{n.body}</div>
              <div className="text-[10px] text-slate-400">{new Date(n.at).toLocaleString('vi-VN')}</div>
            </a>
          ))}
        </div>
      )}
    </div>
  );
}
