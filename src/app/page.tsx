'use client';

import { useEffect } from 'react';
import { useRouter } from 'next/navigation';
import { AppShell } from '@/components/layout/AppShell';
import { Card, Loading, PageHeader } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { tenNguoiDung } from '@/lib/msnv';

// Trang gốc: mở chức năng đầu tiên người dùng có quyền (AppShell lo đăng nhập / đổi mật khẩu)
function Home() {
  const router = useRouter();
  const { ready, can, profile } = useAuth();
  const target = !ready ? null : can('data.x') ? '/lenh' : can('cat.x') ? '/danh-muc' : '';

  useEffect(() => {
    if (target) router.replace(target);
  }, [target, router]);

  if (target === null || target) return <Loading text="Đang mở phần mềm…" />;
  return (
    <div className="max-w-xl">
      <PageHeader title="Xin chào" subtitle={profile ? tenNguoiDung(profile.msnv, profile.full_name) : undefined} />
      <Card className="p-5 text-xs text-slate-600 leading-relaxed">
        Chức vụ của bạn chưa có quyền xem các màn hình đang có (Lệnh &amp; In QR, Danh mục sản xuất). Chức năng quét QR nhập tiến độ sẽ có ở Mốc 2. Cần thêm
        quyền thì nhờ quản trị viên.
      </Card>
    </div>
  );
}

export default function Page() {
  return (
    <AppShell>
      <Home />
    </AppShell>
  );
}
