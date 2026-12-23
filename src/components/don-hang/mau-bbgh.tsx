'use client';

// MẪU IN biên bản giao hàng khách. Thay bằng mẫu của công ty thì CHỈ sửa file này.
// Màu ghi cố định (không theo giao diện) để in ra giấy trắng.
import React from 'react';
import { ThacoLogo } from '@/components/layout/ThacoLogo';
import { fmtDate, fmtNum } from '@/components/common/ui';
import type { BbDetailData } from '@/types';

const PLANT_NAME: Record<string, string> = { THCK: 'Nhà máy THCK', NMK: 'Nhà máy NMK', TBCD: 'Nhà máy Thiết bị chuyên dụng (TBCD)' };
const o: React.CSSProperties = { border: '1px solid #000', padding: '4px 6px', verticalAlign: 'top' };
const dong = (k: string, v: React.ReactNode) => (
  <div style={{ display: 'flex', gap: 6 }}>
    <span style={{ minWidth: 130 }}>{k}:</span>
    <b style={{ flex: 1 }}>{v || '……………………………………'}</b>
  </div>
);

export function MauBbgh({ n }: { n: BbDetailData }) {
  const d = n.deliver_date.split('-');
  return (
    <div
      style={{
        background: '#fff',
        color: '#000',
        width: '190mm',
        maxWidth: '100%',
        margin: '0 auto',
        padding: '8mm',
        fontSize: 13,
        lineHeight: 1.5,
        fontFamily: '"Times New Roman", serif',
        ['--brand' as string]: '#0a3d78',
        ['--brand-accent' as string]: '#c8102e',
        ['--brand-sub' as string]: '#4a6688',
      }}
    >
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 12 }}>
        <ThacoLogo />
        <div style={{ textAlign: 'right' }}>
          <div>
            Số: <b>{n.doc_no}</b>
          </div>
          <div>
            Ngày {d[2]} tháng {d[1]} năm {d[0]}
          </div>
        </div>
      </div>
      <h1 style={{ textAlign: 'center', fontSize: 18, fontWeight: 700, margin: '14px 0 2px' }}>BIÊN BẢN GIAO HÀNG</h1>
      <div style={{ textAlign: 'center', marginBottom: 10 }}>
        Theo PO số <b>{n.po_no}</b> · Đợt {n.batch_no} (hạn {fmtDate(n.batch_due)})
      </div>
      {n.status !== 'DA_DUYET' && <div style={{ textAlign: 'center', color: '#c8102e', fontWeight: 700 }}>BẢN CHƯA DUYỆT — không dùng để giao nhận</div>}

      <div style={{ marginBottom: 8 }}>
        <div style={{ fontWeight: 700 }}>BÊN GIAO</div>
        {dong('Đơn vị', `THACO ID TECH & AUTO – ${PLANT_NAME[n.plant] || n.plant}`)}
        {dong('Người lập', n.created_name)}
      </div>
      <div style={{ marginBottom: 8 }}>
        <div style={{ fontWeight: 700 }}>BÊN NHẬN</div>
        {dong('Đơn vị', n.customer.name)}
        {dong('Địa chỉ', n.customer.address)}
        {dong('Mã số thuế', n.customer.tax_code)}
        {dong('Người nhận', n.receiver)}
        {dong('Địa điểm giao', n.place)}
      </div>
      <div style={{ marginBottom: 8 }}>
        {dong('Biển số xe', n.truck_no)}
        {dong('Tài xế', n.driver)}
      </div>

      <table style={{ width: '100%', borderCollapse: 'collapse' }}>
        <thead>
          <tr>
            {['STT', 'Tên hàng', 'Mã', 'ĐVT', 'SL theo PO', 'Đã giao trước', 'Giao lần này', 'Còn lại'].map((h) => (
              <th key={h} style={{ ...o, fontWeight: 700 }}>
                {h}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {n.lines.map((l, i) => (
            <tr key={l.line_id}>
              <td style={{ ...o, textAlign: 'center' }}>{i + 1}</td>
              <td style={o}>{l.name}</td>
              <td style={o}>{l.code}</td>
              <td style={{ ...o, textAlign: 'center' }}>{l.unit}</td>
              <td style={{ ...o, textAlign: 'right' }}>{fmtNum(l.po_qty, 2)}</td>
              <td style={{ ...o, textAlign: 'right' }}>{fmtNum(l.before, 2)}</td>
              <td style={{ ...o, textAlign: 'right', fontWeight: 700 }}>{fmtNum(l.qty, 2)}</td>
              <td style={{ ...o, textAlign: 'right' }}>{fmtNum(l.po_qty - l.before - l.qty, 2)}</td>
            </tr>
          ))}
        </tbody>
      </table>
      {n.note && <div style={{ marginTop: 8 }}>Ghi chú: {n.note}</div>}

      <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', textAlign: 'center', marginTop: 18, breakInside: 'avoid' }}>
        {[
          ['BÊN GIAO', n.created_name],
          ['BÊN NHẬN', n.receiver],
          ['DUYỆT', n.approved_name],
        ].map(([k, v]) => (
          <div key={k as string}>
            <div style={{ fontWeight: 700 }}>{k}</div>
            <div style={{ fontStyle: 'italic', fontSize: 11 }}>(Ký, ghi rõ họ tên)</div>
            <div style={{ height: 70 }} />
            <div>{v}</div>
          </div>
        ))}
      </div>
    </div>
  );
}
