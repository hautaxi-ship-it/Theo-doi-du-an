'use client';

import { AppShell } from '@/components/layout/AppShell';
import { DoiMatKhauForm } from '@/components/auth/DoiMatKhauForm';
import { Card, PageHeader } from '@/components/common/ui';
import { useAuth } from '@/context/AuthContext';
import { tenNguoiDung } from '@/lib/msnv';

function Content() {
  const { profile } = useAuth();
  return (
    <div className="max-w-md">
      <PageHeader title="Đổi mật khẩu" subtitle={profile ? tenNguoiDung(profile.msnv, profile.full_name) : undefined} />
      <Card className="p-5">
        <DoiMatKhauForm />
      </Card>
    </div>
  );
}

export default function Page() {
  return (
    <AppShell>
      <Content />
    </AppShell>
  );
}
