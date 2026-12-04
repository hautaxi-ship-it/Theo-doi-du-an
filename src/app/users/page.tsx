'use client';

import React, { useState, useEffect, useMemo } from 'react';
import { useRouter } from 'next/navigation';
import { useAuth } from '@/context/AuthContext';
import { useApp } from '@/context/AppContext';
import { Sidebar } from '@/components/layout/Sidebar';
import { Header } from '@/components/layout/Header';
import { CreateOrderModal } from '@/components/orders/CreateOrderModal';
import { CreateManufacturingOrderModal } from '@/components/orders/CreateManufacturingOrderModal';
import { CreateInternalOrderModal } from '@/components/orders/CreateInternalOrderModal';
import { FirebaseConfigModal } from '@/components/config/FirebaseConfigModal';
import { COLLECTIONS, getFirebaseServices } from '@/lib/firebase';
import {
  subscribeCollection,
  saveDocument,
  updateFirestoreDocument,
  generateFirestoreId,
} from '@/lib/firestore-service';
import { Factory, SystemUserRole, SYSTEM_USER_ROLES, UserProfile } from '@/types';
import { formatDateVN, cn } from '@/lib/utils';
import {
  Users,
  UserPlus,
  Search,
  ShieldAlert,
  ShieldCheck,
  CheckCircle2,
  XCircle,
  Loader2,
  AlertCircle,
  X,
  Info,
  ArrowLeft,
  Copy,
  Check,
  Building2,
  Eye,
  EyeOff,
} from 'lucide-react';

const DEMO_USERS_KEY = 'thaco_demo_users_list';

const INITIAL_DEMO_USERS: UserProfile[] = [
  {
    id: 'demo-admin-thaco',
    uid: 'demo-admin-thaco',
    email: 'admin@thaco-industries.vn',
    displayName: 'Quản trị viên Hệ thống (Demo)',
    role: 'ADMIN',
    isActive: true,
    createdAt: '2026-08-01T08:00:00Z',
  },
  {
    id: 'demo-kh-01',
    uid: 'demo-kh-01',
    email: 'trong.tran@thaco-industries.vn',
    displayName: 'Trần Đình Trọng',
    role: 'KE_HOACH',
    isActive: true,
    createdAt: '2026-08-10T08:30:00Z',
  },
  {
    id: 'demo-thck-01',
    uid: 'demo-thck-01',
    email: 'thanh.pham@thaco-industries.vn',
    displayName: 'Phạm Đức Thành',
    role: 'NHA_MAY_THCK',
    factory: 'THCK',
    isActive: true,
    createdAt: '2026-08-15T09:00:00Z',
  },
  {
    id: 'demo-tbcd-01',
    uid: 'demo-tbcd-01',
    email: 'hai.nguyen@thaco-industries.vn',
    displayName: 'Nguyễn Văn Hải',
    role: 'NHA_MAY_TBCD',
    factory: 'TBCD',
    isActive: true,
    createdAt: '2026-08-18T09:15:00Z',
  },
  {
    id: 'demo-nmk-01',
    uid: 'demo-nmk-01',
    email: 'son.hoang@thaco-industries.vn',
    displayName: 'Hoàng Văn Sơn',
    role: 'NHA_MAY_NMK',
    factory: 'NMK',
    isActive: true,
    createdAt: '2026-08-20T10:00:00Z',
  },
];

export default function UsersManagementPage() {
  const router = useRouter();
  const { currentUser, userProfile, loading: authLoading, isAdmin, isFirebaseAuthConfigured } = useAuth();
  const { selectedOrderId } = useApp();

  // Shell Modals
  const [isCreateOrderOpen, setIsCreateOrderOpen] = useState(false);
  const [isCreateMOOpen, setIsCreateMOOpen] = useState(false);
  const [isCreateIOOpen, setIsCreateIOOpen] = useState(false);
  const [isFirebaseConfigOpen, setIsFirebaseConfigOpen] = useState(false);

  // Users state
  const [users, setUsers] = useState<UserProfile[]>([]);
  const [usersLoading, setUsersLoading] = useState<boolean>(true);
  const [usersError, setUsersError] = useState<string | null>(null);

  // Filters
  const [search, setSearch] = useState('');
  const [roleFilter, setRoleFilter] = useState<string>('ALL');
  const [statusFilter, setStatusFilter] = useState<string>('ALL');

  // Create User Modal state
  const [isAddUserOpen, setIsAddUserOpen] = useState(false);
  const [newEmail, setNewEmail] = useState('');
  const [newTempPassword, setNewTempPassword] = useState('');
  const [showTempPassword, setShowTempPassword] = useState(false);
  const [newDisplayName, setNewDisplayName] = useState('');
  const [newRole, setNewRole] = useState<SystemUserRole>('KE_HOACH');
  const [newFactory, setNewFactory] = useState<Factory | ''>('');
  const [formError, setFormError] = useState<string | null>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);

  // Thông báo hướng dẫn tạo Firebase Auth user sau khi tạo document Firestore thành công
  const [createdProvisionInfo, setCreatedProvisionInfo] = useState<{
    email: string;
    tempPassword: string;
    displayName: string;
    role: SystemUserRole;
  } | null>(null);
  const [copiedField, setCopiedField] = useState<'email' | 'password' | null>(null);

  // Bảo vệ route: chuyển về /login nếu chưa đăng nhập
  useEffect(() => {
    if (!authLoading && !currentUser) {
      router.replace('/login');
    }
  }, [authLoading, currentUser, router]);

  // Tải danh sách người dùng từ Firestore `users` (hoặc localStorage nếu ở chế độ Demo)
  useEffect(() => {
    if (authLoading || !currentUser || !isAdmin) {
      setUsersLoading(false);
      return;
    }

    const { db, isConfigured } = getFirebaseServices();
    if (!isConfigured || !db) {
      // Fallback localStorage cho chế độ Demo
      if (typeof window !== 'undefined') {
        try {
          const raw = localStorage.getItem(DEMO_USERS_KEY);
          if (raw) {
            setUsers(JSON.parse(raw) as UserProfile[]);
          } else {
            localStorage.setItem(DEMO_USERS_KEY, JSON.stringify(INITIAL_DEMO_USERS));
            setUsers(INITIAL_DEMO_USERS);
          }
        } catch {
          setUsers(INITIAL_DEMO_USERS);
        }
      }
      setUsersLoading(false);
      return;
    }

    setUsersLoading(true);
    setUsersError(null);
    const unsub = subscribeCollection<UserProfile>(
      db,
      COLLECTIONS.USERS,
      (items) => {
        setUsers(items);
        setUsersLoading(false);
      },
      (err) => {
        setUsersError(`Không thể tải danh sách người dùng từ Firestore: ${err.message}`);
        setUsersLoading(false);
      }
    );

    return () => unsub();
  }, [authLoading, currentUser, isAdmin]);

  const persistDemoUsers = (list: UserProfile[]) => {
    if (typeof window !== 'undefined') {
      localStorage.setItem(DEMO_USERS_KEY, JSON.stringify(list));
    }
  };

  // Tự động điền nhà máy khi chọn role thuộc nhà máy
  const handleSelectNewRole = (role: SystemUserRole) => {
    setNewRole(role);
    const defaultF = SYSTEM_USER_ROLES[role].defaultFactory;
    setNewFactory(defaultF || '');
  };

  /**
   * Tạo hồ sơ người dùng mới trong collection `users`.
   * Ghi chú: Để tạo tài khoản đăng nhập Firebase Auth thật cho user khác mà không làm đăng xuất Admin hiện tại,
   * cần triển khai qua Firebase Cloud Function sử dụng Firebase Admin SDK (`admin.auth().createUser(...)`).
   * Ở client hiện tại, hệ thống tạo sẵn document phân quyền trong Firestore `users` (đồng bộ theo email khi user đăng nhập)
   * và hiển thị hướng dẫn để Admin tạo Auth user tương ứng trên Firebase Console.
   */
  const handleCreateUser = async (e: React.FormEvent) => {
    e.preventDefault();
    setFormError(null);

    const normalizedEmail = newEmail.trim().toLowerCase();
    if (!normalizedEmail || !normalizedEmail.includes('@')) {
      setFormError('Vui lòng nhập địa chỉ Email hợp lệ.');
      return;
    }
    if (!newTempPassword || newTempPassword.length < 6) {
      setFormError('Mật khẩu tạm phải có tối thiểu 6 ký tự.');
      return;
    }
    if (!newDisplayName.trim()) {
      setFormError('Vui lòng nhập Tên hiển thị của người dùng.');
      return;
    }
    if (users.some((u) => u.email.toLowerCase() === normalizedEmail)) {
      setFormError(`Email "${normalizedEmail}" đã tồn tại trong danh sách người dùng.`);
      return;
    }

    setIsSubmitting(true);
    try {
      const now = new Date().toISOString();
      const { db, isConfigured } = getFirebaseServices();
      const docId =
        isConfigured && db ? generateFirestoreId(db, COLLECTIONS.USERS) : `usr-${Date.now()}`;

      const newUserDoc: UserProfile = {
        id: docId,
        // Khi user đăng nhập lần đầu bằng Firebase Auth, AuthContext sẽ tự động liên kết email này với uid thật
        uid: docId,
        email: normalizedEmail,
        displayName: newDisplayName.trim(),
        role: newRole,
        factory: newFactory || SYSTEM_USER_ROLES[newRole].defaultFactory || undefined,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      };

      if (isConfigured && db) {
        await saveDocument(db, COLLECTIONS.USERS, newUserDoc);
      } else {
        const updated = [newUserDoc, ...users];
        setUsers(updated);
        persistDemoUsers(updated);
      }

      setCreatedProvisionInfo({
        email: normalizedEmail,
        tempPassword: newTempPassword,
        displayName: newDisplayName.trim(),
        role: newRole,
      });

      setNewEmail('');
      setNewTempPassword('');
      setNewDisplayName('');
      setNewRole('KE_HOACH');
      setNewFactory('');
      setIsAddUserOpen(false);
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'Không thể tạo người dùng mới.';
      setFormError(`Lỗi khi lưu vào Firestore: ${msg}`);
    } finally {
      setIsSubmitting(false);
    }
  };

  /**
   * Cập nhật vai trò (role) và nhà máy tương ứng của người dùng
   */
  const handleRoleChange = async (user: UserProfile, updatedRole: SystemUserRole) => {
    const resolvedFactory = SYSTEM_USER_ROLES[updatedRole].defaultFactory;
    const updates: Partial<UserProfile> = {
      role: updatedRole,
      factory: resolvedFactory,
      updatedAt: new Date().toISOString(),
    };

    const { db, isConfigured } = getFirebaseServices();
    if (isConfigured && db) {
      try {
        await updateFirestoreDocument(db, COLLECTIONS.USERS, user.id, {
          role: updatedRole,
          factory: resolvedFactory ?? null,
        });
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi cập nhật vai trò';
        setUsersError(`Không thể cập nhật vai trò: ${msg}`);
      }
    } else {
      const updatedList = users.map((u) => (u.id === user.id ? { ...u, ...updates } : u));
      setUsers(updatedList);
      persistDemoUsers(updatedList);
    }
  };

  /**
   * Bật / tắt trạng thái hoạt động (isActive) của người dùng
   */
  const handleToggleActive = async (user: UserProfile) => {
    if (user.uid === currentUser?.uid) {
      setUsersError('Không thể tự khóa tài khoản Admin đang đăng nhập.');
      return;
    }

    const nextActive = !user.isActive;
    const { db, isConfigured } = getFirebaseServices();
    if (isConfigured && db) {
      try {
        await updateFirestoreDocument(db, COLLECTIONS.USERS, user.id, { isActive: nextActive });
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi cập nhật trạng thái';
        setUsersError(`Không thể cập nhật trạng thái: ${msg}`);
      }
    } else {
      const updatedList = users.map((u) =>
        u.id === user.id ? { ...u, isActive: nextActive, updatedAt: new Date().toISOString() } : u
      );
      setUsers(updatedList);
      persistDemoUsers(updatedList);
    }
  };

  const filteredUsers = useMemo(() => {
    return users.filter((u) => {
      if (roleFilter !== 'ALL' && u.role !== roleFilter) return false;
      if (statusFilter === 'ACTIVE' && !u.isActive) return false;
      if (statusFilter === 'INACTIVE' && u.isActive) return false;
      if (search.trim()) {
        const q = search.trim().toLowerCase();
        const match =
          u.displayName.toLowerCase().includes(q) ||
          u.email.toLowerCase().includes(q) ||
          (u.factory && u.factory.toLowerCase().includes(q));
        if (!match) return false;
      }
      return true;
    });
  }, [users, roleFilter, statusFilter, search]);

  const handleCopy = async (text: string, field: 'email' | 'password') => {
    try {
      await navigator.clipboard.writeText(text);
      setCopiedField(field);
      setTimeout(() => setCopiedField(null), 1800);
    } catch {
      // ignore clipboard errors
    }
  };

  // Trạng thái đang kiểm tra phiên đăng nhập
  if (authLoading || !currentUser) {
    return (
      <div className="min-h-screen bg-slate-100 flex flex-col items-center justify-center p-4">
        <Loader2 className="w-8 h-8 text-blue-600 animate-spin mb-3" />
        <p className="text-xs font-semibold text-slate-600">Đang xác thực quyền truy cập...</p>
      </div>
    );
  }

  return (
    <div className="flex h-screen bg-slate-100 overflow-hidden font-sans">
      <Sidebar onOpenFirebaseConfig={() => setIsFirebaseConfigOpen(true)} />

      <div className="flex-1 flex flex-col min-w-0 overflow-hidden">
        <Header
          onOpenCreateOrder={() => setIsCreateOrderOpen(true)}
          onOpenCreateMO={() => setIsCreateMOOpen(true)}
          onOpenCreateIO={() => setIsCreateIOOpen(true)}
          onOpenFirebaseConfig={() => setIsFirebaseConfigOpen(true)}
        />

        <main className="flex-1 overflow-y-auto bg-slate-100/70 pb-12">
          {/* Bảo vệ route: Chỉ ADMIN mới được truy cập */}
          {!isAdmin ? (
            <div className="p-8 max-w-xl mx-auto mt-12">
              <div className="bg-white rounded-2xl border border-rose-200 shadow-sm p-8 text-center space-y-4">
                <div className="w-14 h-14 rounded-2xl bg-rose-50 text-rose-600 flex items-center justify-center mx-auto border border-rose-200">
                  <ShieldAlert className="w-7 h-7" />
                </div>
                <div className="space-y-1.5">
                  <h1 className="text-lg font-black text-slate-900">
                    Không có quyền truy cập (403)
                  </h1>
                  <p className="text-xs text-slate-600 leading-relaxed">
                    Trang <b>Quản lý người dùng</b> chỉ dành cho tài khoản có vai trò{' '}
                    <span className="font-bold text-rose-700">ADMIN</span>. Tài khoản hiện tại của bạn (
                    <b>{userProfile?.email || currentUser.email}</b>) đang có vai trò{' '}
                    <span className="font-bold">
                      {userProfile?.role ? SYSTEM_USER_ROLES[userProfile.role].label : 'Người xem'}
                    </span>
                    .
                  </p>
                </div>
                <button
                  onClick={() => router.replace('/')}
                  className="inline-flex items-center gap-2 px-5 py-2.5 bg-slate-900 hover:bg-slate-800 text-white rounded-xl text-xs font-bold transition"
                >
                  <ArrowLeft className="w-4 h-4" />
                  <span>Quay về Dashboard chính</span>
                </button>
              </div>
            </div>
          ) : (
            <div className="p-6 space-y-5 max-w-7xl mx-auto">
              {/* Top Header */}
              <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
                <div>
                  <h1 className="text-xl font-black text-slate-900 tracking-tight flex items-center gap-2">
                    <Users className="w-5 h-5 text-blue-600" />
                    Quản Lý Người Dùng &amp; Phân Quyền Hệ Thống
                  </h1>
                  <p className="text-xs text-slate-500 mt-0.5">
                    Quản trị tài khoản trong collection <code className="font-mono bg-slate-200/70 px-1 rounded">users</code> • Phân quyền ADMIN, Kế hoạch, 3 Nhà máy và Viewer
                  </p>
                </div>

                <button
                  onClick={() => {
                    setFormError(null);
                    setIsAddUserOpen(true);
                  }}
                  className="px-4 py-2 bg-blue-600 hover:bg-blue-700 text-white rounded-xl text-xs font-bold shadow-sm shadow-blue-500/30 transition flex items-center gap-2 shrink-0"
                >
                  <UserPlus className="w-4 h-4" />
                  <span>Tạo người dùng mới</span>
                </button>
              </div>

              {/* Error Banner */}
              {usersError && (
                <div className="p-3 bg-rose-50 border border-rose-200 rounded-xl flex items-center justify-between text-xs text-rose-800">
                  <div className="flex items-center gap-2 font-medium">
                    <AlertCircle className="w-4 h-4 text-rose-600 shrink-0" />
                    <span>{usersError}</span>
                  </div>
                  <button onClick={() => setUsersError(null)} className="text-rose-500 hover:text-rose-800 p-1">
                    <X className="w-4 h-4" />
                  </button>
                </div>
              )}

              {/* Hướng dẫn tạo Auth user sau khi tạo document Firestore */}
              {createdProvisionInfo && (
                <div className="p-4 bg-emerald-50 border border-emerald-200 rounded-2xl text-xs text-emerald-950 space-y-2.5 shadow-2xs">
                  <div className="flex items-start justify-between gap-3">
                    <div className="flex items-start gap-2.5">
                      <CheckCircle2 className="w-5 h-5 text-emerald-600 shrink-0 mt-0.5" />
                      <div>
                        <div className="font-bold text-sm">
                          Đã tạo hồ sơ người dùng &ldquo;{createdProvisionInfo.displayName}&rdquo; (
                          {SYSTEM_USER_ROLES[createdProvisionInfo.role].label}) trên{' '}
                          {isFirebaseAuthConfigured ? 'Firestore' : 'Local Demo Store'}!
                        </div>
                        <p className="text-[11px] text-emerald-800 mt-1 leading-relaxed">
                          <b>Lưu ý bảo mật Firebase:</b> Client SDK không thể tự tạo Firebase Auth user cho người khác mà không làm mất phiên Admin hiện tại (trong production nên gọi <b>Cloud Function + Firebase Admin SDK</b>). Để người dùng này đăng nhập được bằng Email/Mật khẩu ngay, Admin hãy vào{' '}
                          <b>Firebase Console → Authentication → Users → Add user</b> và nhập thông tin dưới đây:
                        </p>
                      </div>
                    </div>
                    <button
                      onClick={() => setCreatedProvisionInfo(null)}
                      className="text-emerald-600 hover:text-emerald-900 p-1"
                    >
                      <X className="w-4 h-4" />
                    </button>
                  </div>

                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5 pl-7">
                    <div className="bg-white border border-emerald-200 rounded-lg px-3 py-2 flex items-center justify-between">
                      <div>
                        <span className="text-[10px] text-slate-400 block uppercase font-bold">Email đăng nhập</span>
                        <span className="font-mono font-bold text-slate-900">{createdProvisionInfo.email}</span>
                      </div>
                      <button
                        onClick={() => void handleCopy(createdProvisionInfo.email, 'email')}
                        className="p-1.5 text-slate-500 hover:text-emerald-700 hover:bg-emerald-50 rounded"
                        title="Sao chép Email"
                      >
                        {copiedField === 'email' ? <Check className="w-3.5 h-3.5 text-emerald-600" /> : <Copy className="w-3.5 h-3.5" />}
                      </button>
                    </div>
                    <div className="bg-white border border-emerald-200 rounded-lg px-3 py-2 flex items-center justify-between">
                      <div>
                        <span className="text-[10px] text-slate-400 block uppercase font-bold">Mật khẩu tạm</span>
                        <span className="font-mono font-bold text-slate-900">{createdProvisionInfo.tempPassword}</span>
                      </div>
                      <button
                        onClick={() => void handleCopy(createdProvisionInfo.tempPassword, 'password')}
                        className="p-1.5 text-slate-500 hover:text-emerald-700 hover:bg-emerald-50 rounded"
                        title="Sao chép Mật khẩu tạm"
                      >
                        {copiedField === 'password' ? <Check className="w-3.5 h-3.5 text-emerald-600" /> : <Copy className="w-3.5 h-3.5" />}
                      </button>
                    </div>
                  </div>
                </div>
              )}

              {/* KPI Cards */}
              <div className="grid grid-cols-1 sm:grid-cols-4 gap-4">
                <div className="bg-white p-4 rounded-xl border border-slate-200 shadow-2xs">
                  <div className="text-xs text-slate-500 font-semibold">Tổng người dùng</div>
                  <div className="text-2xl font-black text-slate-900 mt-1">{users.length}</div>
                </div>
                <div className="bg-white p-4 rounded-xl border border-slate-200 shadow-2xs">
                  <div className="text-xs text-slate-500 font-semibold">Đang hoạt động (Active)</div>
                  <div className="text-2xl font-black text-emerald-600 mt-1">
                    {users.filter((u) => u.isActive).length}
                  </div>
                </div>
                <div className="bg-white p-4 rounded-xl border border-slate-200 shadow-2xs">
                  <div className="text-xs text-slate-500 font-semibold">Quản trị viên (ADMIN)</div>
                  <div className="text-2xl font-black text-rose-600 mt-1">
                    {users.filter((u) => u.role === 'ADMIN').length}
                  </div>
                </div>
                <div className="bg-white p-4 rounded-xl border border-slate-200 shadow-2xs">
                  <div className="text-xs text-slate-500 font-semibold">Tài khoản 3 Nhà máy</div>
                  <div className="text-2xl font-black text-blue-700 mt-1">
                    {users.filter((u) => u.role.startsWith('NHA_MAY_')).length}
                  </div>
                </div>
              </div>

              {/* Filter Toolbar */}
              <div className="bg-white rounded-2xl border border-slate-200 p-4 shadow-xs flex flex-wrap items-center justify-between gap-3">
                <div className="flex flex-wrap items-center gap-2.5">
                  <select
                    value={roleFilter}
                    onChange={(e) => setRoleFilter(e.target.value)}
                    className="py-1.5 px-3 bg-slate-50 border border-slate-200 rounded-lg text-xs font-semibold text-slate-700 outline-none"
                  >
                    <option value="ALL">Tất cả vai trò</option>
                    {(Object.keys(SYSTEM_USER_ROLES) as SystemUserRole[]).map((r) => (
                      <option key={r} value={r}>
                        {SYSTEM_USER_ROLES[r].label}
                      </option>
                    ))}
                  </select>

                  <select
                    value={statusFilter}
                    onChange={(e) => setStatusFilter(e.target.value)}
                    className="py-1.5 px-3 bg-slate-50 border border-slate-200 rounded-lg text-xs font-semibold text-slate-700 outline-none"
                  >
                    <option value="ALL">Tất cả trạng thái</option>
                    <option value="ACTIVE">Đang hoạt động</option>
                    <option value="INACTIVE">Đã khóa (Inactive)</option>
                  </select>
                </div>

                <div className="relative">
                  <Search className="w-3.5 h-3.5 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
                  <input
                    type="text"
                    placeholder="Tìm theo tên, email, nhà máy..."
                    value={search}
                    onChange={(e) => setSearch(e.target.value)}
                    className="pl-8 pr-3 py-1.5 bg-slate-50 border border-slate-200 rounded-lg text-xs w-64 focus:ring-2 focus:ring-blue-500/20 outline-none"
                  />
                </div>
              </div>

              {/* Users Table */}
              <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
                {usersLoading ? (
                  <div className="p-12 flex flex-col items-center justify-center text-slate-500 text-xs">
                    <Loader2 className="w-6 h-6 animate-spin text-blue-600 mb-2" />
                    <span>Đang tải danh sách người dùng từ Firestore...</span>
                  </div>
                ) : (
                  <div className="overflow-x-auto">
                    <table className="w-full text-left text-xs border-collapse">
                      <thead>
                        <tr className="bg-slate-100/80 text-slate-600 font-bold border-b border-slate-200 text-[11px] uppercase tracking-wider">
                          <th className="py-3 px-4">Người dùng &amp; Email</th>
                          <th className="py-3 px-3">Vai trò phân quyền (Role)</th>
                          <th className="py-3 px-3">Đơn vị / Nhà máy</th>
                          <th className="py-3 px-3">Ngày tạo</th>
                          <th className="py-3 px-3 text-center">Trạng thái</th>
                          <th className="py-3 px-4 text-right">Thao tác</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100 text-slate-700">
                        {filteredUsers.map((u) => {
                          const isSelf = u.uid === currentUser.uid;
                          const roleMeta = SYSTEM_USER_ROLES[u.role] || SYSTEM_USER_ROLES.VIEWER;

                          return (
                            <tr key={u.id} className="hover:bg-slate-50 transition">
                              <td className="py-3 px-4">
                                <div className="flex items-center gap-3">
                                  <div className="w-8 h-8 rounded-full bg-slate-800 text-white font-bold text-xs flex items-center justify-center shrink-0">
                                    {(u.displayName || u.email || 'U').charAt(0).toUpperCase()}
                                  </div>
                                  <div>
                                    <div className="font-bold text-slate-900 flex items-center gap-1.5">
                                      <span>{u.displayName}</span>
                                      {isSelf && (
                                        <span className="text-[10px] bg-blue-100 text-blue-700 px-1.5 py-0.2 rounded font-bold">
                                          Bạn
                                        </span>
                                      )}
                                    </div>
                                    <div className="text-[11px] text-slate-500 font-mono">{u.email}</div>
                                  </div>
                                </div>
                              </td>

                              <td className="py-3 px-3">
                                <select
                                  value={u.role}
                                  disabled={isSelf}
                                  onChange={(e) => void handleRoleChange(u, e.target.value as SystemUserRole)}
                                  className={cn(
                                    'py-1.5 px-2.5 rounded-lg border text-xs font-bold outline-none transition',
                                    roleMeta.badgeClass,
                                    isSelf && 'opacity-75 cursor-not-allowed'
                                  )}
                                  title={isSelf ? 'Không thể tự đổi vai trò của chính mình' : 'Chọn vai trò mới'}
                                >
                                  {(Object.keys(SYSTEM_USER_ROLES) as SystemUserRole[]).map((r) => (
                                    <option key={r} value={r} className="bg-white text-slate-900">
                                      {SYSTEM_USER_ROLES[r].label}
                                    </option>
                                  ))}
                                </select>
                              </td>

                              <td className="py-3 px-3 whitespace-nowrap">
                                {u.factory ? (
                                  <span className="inline-flex items-center gap-1 text-xs font-bold px-2 py-0.5 rounded bg-slate-100 text-slate-800 border border-slate-200">
                                    <Building2 className="w-3 h-3 text-slate-500" />
                                    {u.factory}
                                  </span>
                                ) : (
                                  <span className="text-[11px] text-slate-400">Khối / Toàn hệ thống</span>
                                )}
                              </td>

                              <td className="py-3 px-3 whitespace-nowrap text-slate-500 font-medium">
                                {formatDateVN(u.createdAt)}
                              </td>

                              <td className="py-3 px-3 text-center whitespace-nowrap">
                                <span
                                  className={cn(
                                    'inline-flex items-center gap-1 text-[11px] font-bold px-2.5 py-0.5 rounded-full border',
                                    u.isActive
                                      ? 'bg-emerald-100 text-emerald-800 border-emerald-300'
                                      : 'bg-rose-100 text-rose-800 border-rose-300'
                                  )}
                                >
                                  {u.isActive ? (
                                    <>
                                      <CheckCircle2 className="w-3 h-3" />
                                      <span>Hoạt động</span>
                                    </>
                                  ) : (
                                    <>
                                      <XCircle className="w-3 h-3" />
                                      <span>Đã khóa</span>
                                    </>
                                  )}
                                </span>
                              </td>

                              <td className="py-3 px-4 text-right whitespace-nowrap">
                                <button
                                  type="button"
                                  disabled={isSelf}
                                  onClick={() => void handleToggleActive(u)}
                                  className={cn(
                                    'px-3 py-1.5 rounded-lg text-xs font-semibold border transition',
                                    isSelf
                                      ? 'bg-slate-50 text-slate-400 border-slate-200 cursor-not-allowed'
                                      : u.isActive
                                      ? 'bg-white text-rose-600 border-rose-200 hover:bg-rose-50'
                                      : 'bg-emerald-600 text-white border-emerald-600 hover:bg-emerald-700'
                                  )}
                                >
                                  {u.isActive ? 'Khóa tài khoản' : 'Kích hoạt lại'}
                                </button>
                              </td>
                            </tr>
                          );
                        })}

                        {filteredUsers.length === 0 && (
                          <tr>
                            <td colSpan={6} className="py-10 text-center text-slate-400 text-xs">
                              Không tìm thấy người dùng nào phù hợp với điều kiện lọc.
                            </td>
                          </tr>
                        )}
                      </tbody>
                    </table>
                  </div>
                )}
              </div>
            </div>
          )}
        </main>
      </div>

      {/* Modal Tạo Người Dùng Mới */}
      {isAddUserOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 backdrop-blur-xs p-4">
          <div className="bg-white rounded-2xl shadow-2xl max-w-lg w-full border border-slate-200 overflow-hidden animate-in fade-in zoom-in-95 duration-150">
            <div className="bg-slate-900 text-white px-6 py-4 flex items-center justify-between">
              <div className="flex items-center gap-2.5">
                <div className="w-8 h-8 rounded-lg bg-blue-600 flex items-center justify-center">
                  <UserPlus className="w-4 h-4 text-white" />
                </div>
                <div>
                  <h2 className="font-bold text-base">Tạo Người Dùng Mới</h2>
                  <p className="text-xs text-slate-400">Phân quyền vào collection `users` trên Firestore</p>
                </div>
              </div>
              <button
                onClick={() => setIsAddUserOpen(false)}
                className="text-slate-400 hover:text-white p-1 rounded-lg transition"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <form onSubmit={handleCreateUser} className="p-6 space-y-4 max-h-[80vh] overflow-y-auto">
              <div className="p-3 bg-blue-50 border border-blue-200 rounded-xl text-[11px] text-blue-900 flex items-start gap-2 leading-relaxed">
                <Info className="w-4 h-4 text-blue-600 shrink-0 mt-0.5" />
                <span>
                  Thao tác này tạo hồ sơ phân quyền trong Firestore <code className="font-mono font-bold">users</code>. Trong kiến trúc thực tế, việc khởi tạo Firebase Auth user nên dùng <b>Cloud Function (Admin SDK)</b>; tạm thời sau khi lưu, bạn có thể tạo Auth user tương ứng trên Firebase Console bằng Email &amp; Mật khẩu tạm này.
                </span>
              </div>

              {formError && (
                <div className="p-3 bg-rose-50 border border-rose-200 rounded-lg text-xs text-rose-700 flex items-center gap-2">
                  <AlertCircle className="w-4 h-4 shrink-0" />
                  <span>{formError}</span>
                </div>
              )}

              <div>
                <label className="text-xs text-slate-700 font-semibold block mb-1">
                  Họ và tên người dùng <span className="text-rose-500">*</span>
                </label>
                <input
                  type="text"
                  required
                  value={newDisplayName}
                  onChange={(e) => setNewDisplayName(e.target.value)}
                  placeholder="VD: Nguyễn Văn An"
                  className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
                />
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label className="text-xs text-slate-700 font-semibold block mb-1">
                    Email đăng nhập <span className="text-rose-500">*</span>
                  </label>
                  <input
                    type="email"
                    required
                    value={newEmail}
                    onChange={(e) => setNewEmail(e.target.value)}
                    placeholder="an.nguyen@thaco.com.vn"
                    className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
                  />
                </div>

                <div>
                  <label className="text-xs text-slate-700 font-semibold block mb-1">
                    Mật khẩu tạm <span className="text-rose-500">*</span>
                  </label>
                  <div className="relative">
                    <input
                      type={showTempPassword ? 'text' : 'password'}
                      required
                      value={newTempPassword}
                      onChange={(e) => setNewTempPassword(e.target.value)}
                      placeholder="Tối thiểu 6 ký tự"
                      className="w-full py-2 pl-3 pr-9 border border-slate-200 rounded-lg text-xs font-medium focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
                    />
                    <button
                      type="button"
                      onClick={() => setShowTempPassword(!showTempPassword)}
                      className="absolute right-2.5 top-1/2 -translate-y-1/2 text-slate-400 hover:text-slate-600"
                    >
                      {showTempPassword ? <EyeOff className="w-3.5 h-3.5" /> : <Eye className="w-3.5 h-3.5" />}
                    </button>
                  </div>
                </div>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label className="text-xs text-slate-700 font-semibold block mb-1">
                    Vai trò (Role) <span className="text-rose-500">*</span>
                  </label>
                  <select
                    value={newRole}
                    onChange={(e) => handleSelectNewRole(e.target.value as SystemUserRole)}
                    className="w-full py-2 px-3 bg-white border border-slate-200 rounded-lg text-xs font-bold text-slate-800 focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
                  >
                    {(Object.keys(SYSTEM_USER_ROLES) as SystemUserRole[]).map((r) => (
                      <option key={r} value={r}>
                        {SYSTEM_USER_ROLES[r].label}
                      </option>
                    ))}
                  </select>
                </div>

                <div>
                  <label className="text-xs text-slate-700 font-semibold block mb-1">
                    Nhà máy trực thuộc (Nếu có)
                  </label>
                  <select
                    value={newFactory}
                    onChange={(e) => setNewFactory(e.target.value as Factory | '')}
                    className="w-full py-2 px-3 bg-white border border-slate-200 rounded-lg text-xs font-medium text-slate-800 focus:ring-2 focus:ring-blue-500/20 focus:border-blue-500 outline-none"
                  >
                    <option value="">-- Không gắn nhà máy cụ thể --</option>
                    <option value="THCK">Tổ hợp Cơ khí (THCK)</option>
                    <option value="TBCD">Thiết bị Chuyên dụng (TBCD)</option>
                    <option value="NMK">Nhà máy Khuôn (NMK)</option>
                  </select>
                </div>
              </div>

              <div className="text-[11px] text-slate-500 bg-slate-50 p-2.5 rounded-lg border border-slate-200">
                <b>Quyền hạn của vai trò này:</b> {SYSTEM_USER_ROLES[newRole].description}
              </div>

              <div className="pt-3 border-t border-slate-200 flex items-center justify-end gap-2.5">
                <button
                  type="button"
                  onClick={() => setIsAddUserOpen(false)}
                  className="px-4 py-2 text-xs font-semibold text-slate-600 hover:bg-slate-100 rounded-lg transition"
                >
                  Hủy
                </button>
                <button
                  type="submit"
                  disabled={isSubmitting}
                  className="px-5 py-2 text-xs font-semibold text-white bg-blue-600 hover:bg-blue-700 disabled:opacity-60 rounded-lg shadow-sm shadow-blue-500/30 transition flex items-center gap-1.5"
                >
                  {isSubmitting && <Loader2 className="w-3.5 h-3.5 animate-spin" />}
                  <span>{isSubmitting ? 'Đang lưu...' : 'Tạo người dùng'}</span>
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Shared Shell Modals */}
      <CreateOrderModal isOpen={isCreateOrderOpen} onClose={() => setIsCreateOrderOpen(false)} />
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
      <FirebaseConfigModal isOpen={isFirebaseConfigOpen} onClose={() => setIsFirebaseConfigOpen(false)} />
    </div>
  );
}
