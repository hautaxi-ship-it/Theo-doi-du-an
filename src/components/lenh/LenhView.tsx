'use client';

import React, { useState } from 'react';
import { useAuth } from '@/context/AuthContext';
import { PageHeader, Tabs } from '@/components/common/ui';
import { DanhSachLenh } from './DanhSachLenh';
import { TaoLsx } from './TaoLsx';
import { DeXuatLsx } from './DeXuatLsx';
import { NhapBom } from './NhapBom';
import { CongNgheMay } from './CongNgheMay';

// Màn hình Lệnh (Mốc 3): danh sách LSX + chi tiết (in QR, báo hủy, giảm số lượng, nhật ký), tạo LSX theo 3 nguồn,
// đề xuất LSX chờ TP KH duyệt, nhập BOM từ Excel, công nghệ máy. Quyền thật kiểm ở máy chủ; can() chỉ ẩn nút.
type Tab = 'ds' | 'tao' | 'dx' | 'bom' | 'cn';

export function LenhView() {
  const { can } = useAuth();
  const [tab, setTab] = useState<Tab>('ds');
  const [ver, setVer] = useState(0);            // tăng khi tạo LSX / nhập BOM để danh sách tải lại
  const [focus, setFocus] = useState<string | null>(null);
  const tabs: { id: Tab; label: string }[] = [
    { id: 'ds', label: 'Danh sách & In QR' },
    ...(can('data.t') ? [{ id: 'tao' as Tab, label: 'Tạo LSX' }] : []),
    { id: 'dx', label: 'Đề xuất LSX (chỉ đạo BLĐ)' },
    ...(can('data.t') ? [{ id: 'bom' as Tab, label: 'Nhập BOM' }] : []),
    ...(can('data.cn') ? [{ id: 'cn' as Tab, label: 'Công nghệ máy' }] : []),
  ];
  const done = (code?: string) => {
    setVer((v) => v + 1);
    if (code) setFocus(code);
  };
  return (
    <div className="space-y-4">
      <PageHeader
        title="Lệnh & In QR"
        subtitle="Tạo LSX theo nguồn phát sinh, nhập BOM, in nhãn QR, báo hủy / giảm số lượng chi tiết, phiếu công nghệ máy."
      />
      <Tabs tabs={tabs} value={tab} onChange={setTab} />
      {tab === 'ds' && <DanhSachLenh ver={ver} focus={focus} onFocusUsed={() => setFocus(null)} />}
      {tab === 'tao' && (
        <TaoLsx
          onCreated={(code) => {
            done(code);
          }}
          onBom={(code) => {
            done(code);
            setTab('bom');
          }}
          onProposal={() => setTab('dx')}
          focus={focus}
        />
      )}
      {tab === 'dx' && <DeXuatLsx onApproved={(code) => done(code)} />}
      {tab === 'bom' && (
        <NhapBom
          initialLsx={focus}
          onDone={(code) => {
            done(code);
            setTab('ds');
          }}
        />
      )}
      {tab === 'cn' && <CongNgheMay />}
    </div>
  );
}
