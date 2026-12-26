'use client';

// MẪU IN Packing list cả chuyến cont. Thay bằng mẫu của công ty thì CHỈ sửa file này.
import React from 'react';
import { ThacoLogo } from '@/components/layout/ThacoLogo';
import { fmtDate, fmtNum } from '@/components/common/ui';
import type { Chuyen } from './ChuyenContView';

const o: React.CSSProperties = { border: '1px solid #000', padding: '4px 6px', verticalAlign: 'top' };
const phai: React.CSSProperties = { ...o, textAlign: 'right', whiteSpace: 'nowrap' };

export function MauPacking({ h }: { h: Chuyen }) {
  // đánh số kiện liền mạch trong chuyến, theo PO
  let tu = 0;
  const dong = [...h.lines]
    .sort((a, b) => a.po_no.localeCompare(b.po_no) || a.line_id - b.line_id)
    .map((l) => {
      const n = l.bo_kien ? Math.ceil(l.qty / l.bo_kien) : 0;
      const kien = n ? (n === 1 ? String(tu + 1) : `${tu + 1} – ${tu + n}`) : '';
      tu += n;
      return { ...l, n, soKien: kien };
    });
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
        overflowX: 'auto',
        ['--brand' as string]: '#0a3d78',
        ['--brand-accent' as string]: '#c8102e',
        ['--brand-sub' as string]: '#4a6688',
      }}
    >
      <ThacoLogo />
      <h1 style={{ textAlign: 'center', fontSize: 18, fontWeight: 700, margin: '12px 0 2px' }}>PACKING LIST</h1>
      <div style={{ textAlign: 'center', marginBottom: 10 }}>Chuyến {h.so}</div>
      <div>Khách hàng: <b>{h.customer}</b></div>
      <div>Nhà máy: <b>{h.plant}</b></div>
      <div>Loại cont: <b>{h.loai}ft</b> · Ngày đóng cont: <b>{fmtDate(h.ngay_dong)}</b> · ETD: <b>{fmtDate(h.etd) || '……………'}</b></div>
      <table style={{ width: '100%', borderCollapse: 'collapse', marginTop: 8 }}>
        <thead>
          <tr>
            {['STT', 'PO', 'Mã SP', 'Tên sản phẩm', 'Số lượng', 'ĐVT', 'Bộ/kiện', 'Số kiện', 'Kiện số'].map((c) => (
              <th key={c} style={{ ...o, textAlign: 'center' }}>{c}</th>
            ))}
          </tr>
        </thead>
        <tbody>
          {dong.map((l, i) => (
            <tr key={l.line_id}>
              <td style={{ ...o, textAlign: 'center' }}>{i + 1}</td>
              <td style={{ ...o, whiteSpace: 'nowrap' }}>{l.po_no}</td>
              <td style={o}>{l.sp_code}</td>
              <td style={o}>{l.name}</td>
              <td style={phai}>{fmtNum(l.qty, 2)}</td>
              <td style={o}>{l.unit}</td>
              <td style={phai}>{l.bo_kien ? fmtNum(l.bo_kien, 2) : ''}</td>
              <td style={phai}>{l.n ? fmtNum(l.n) : ''}</td>
              <td style={{ ...o, textAlign: 'center', whiteSpace: 'nowrap' }}>{l.soKien}</td>
            </tr>
          ))}
          <tr>
            <td style={{ ...o, fontWeight: 700 }} colSpan={7}>Tổng số kiện</td>
            <td style={{ ...phai, fontWeight: 700 }}>{tu ? fmtNum(tu) : ''}</td>
            <td style={o} />
          </tr>
        </tbody>
      </table>
      <div style={{ display: 'flex', justifyContent: 'space-between', marginTop: 24, textAlign: 'center', fontWeight: 700 }}>
        <div style={{ flex: 1 }}>Người lập</div>
        <div style={{ flex: 1 }}>Thủ kho</div>
        <div style={{ flex: 1 }}>Người nhận hàng</div>
      </div>
      <div style={{ height: 70 }} />
    </div>
  );
}
