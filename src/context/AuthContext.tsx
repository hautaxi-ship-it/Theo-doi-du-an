'use client';

import React, { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import type { Session } from '@supabase/supabase-js';
import { isSupabaseConfigured, loiTiengViet, rpc, supabase } from '@/lib/supabase';
import { laMsnvHopLe, msnvToEmail } from '@/lib/msnv';
import type { AppBoot, MyProfile } from '@/types';
import { useTheme } from '@/context/ThemeContext';

interface AuthContextValue {
  /** Đang kiểm tra phiên / tải hồ sơ */
  loading: boolean;
  session: Session | null;
  profile: MyProfile | null;
  boot: AppBoot | null;
  /** Lỗi khi tải hồ sơ (ví dụ tài khoản bị khóa) */
  authError: string | null;
  isAdmin: boolean;
  /** Đã đăng nhập, không khóa, đã đổi mật khẩu */
  ready: boolean;
  mustChangePassword: boolean;
  configured: boolean;
  can: (right: string) => boolean;
  login: (msnv: string, password: string) => Promise<void>;
  logout: () => Promise<void>;
  changePassword: (oldPassword: string, newPassword: string) => Promise<void>;
  refresh: () => Promise<void>;
}

const AuthContext = createContext<AuthContextValue | null>(null);

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [session, setSession] = useState<Session | null>(null);
  const [sessionChecked, setSessionChecked] = useState(false);
  const [profile, setProfile] = useState<MyProfile | null>(null);
  const [boot, setBoot] = useState<AppBoot | null>(null);
  const [profileLoading, setProfileLoading] = useState(false);
  const [authError, setAuthError] = useState<string | null>(null);
  const loadedFor = useRef<string | null>(null);

  // Theo dõi phiên. Không gọi hàm Supabase khác ngay trong callback (tránh treo) — hồ sơ tải ở effect bên dưới.
  useEffect(() => {
    if (!supabase) {
      setSessionChecked(true);
      return;
    }
    let alive = true;
    supabase.auth.getSession().then(({ data }) => {
      if (!alive) return;
      setSession(data.session);
      setSessionChecked(true);
    });
    const { data: sub } = supabase.auth.onAuthStateChange((_event, s) => {
      setSession(s);
      if (!s) {
        loadedFor.current = null;
        setProfile(null);
        setBoot(null);
      }
    });
    return () => {
      alive = false;
      sub.subscription.unsubscribe();
    };
  }, []);

  const loadProfile = useCallback(async () => {
    if (!supabase) return;
    setProfileLoading(true);
    try {
      const p = await rpc<MyProfile>('my_profile');
      if (p.locked) {
        await supabase.auth.signOut();
        setProfile(null);
        setBoot(null);
        setAuthError('Tài khoản đã bị khóa. Liên hệ quản trị viên.');
        return;
      }
      setProfile(p);
      setAuthError(null);
      if (!p.must_change_pw) {
        const b = await rpc<AppBoot>('app_boot');
        setBoot(b);
      } else {
        setBoot(null);
      }
    } catch (e) {
      setAuthError(loiTiengViet(e));
      setProfile(null);
      setBoot(null);
    } finally {
      setProfileLoading(false);
    }
  }, []);

  const uid = session?.user?.id ?? null;
  // Giao diện lưu theo từng người dùng trên máy này
  const { bindUser } = useTheme();
  useEffect(() => {
    bindUser(uid);
  }, [uid, bindUser]);
  useEffect(() => {
    if (!uid) return;
    if (loadedFor.current === uid) return;
    loadedFor.current = uid;
    void loadProfile();
  }, [uid, loadProfile]);

  const login = useCallback(async (msnv: string, password: string) => {
    if (!supabase) throw new Error('Chưa cấu hình kết nối Supabase (.env.local).');
    const ms = msnv.trim();
    if (!laMsnvHopLe(ms)) throw new Error('MSNV chỉ gồm chữ số (ví dụ 205316).');
    if (!password) throw new Error('Chưa nhập mật khẩu.');
    setAuthError(null);
    const { error } = await supabase.auth.signInWithPassword({ email: msnvToEmail(ms), password });
    if (error) throw new Error(loiTiengViet(error));
  }, []);

  const logout = useCallback(async () => {
    loadedFor.current = null;
    setProfile(null);
    setBoot(null);
    if (supabase) await supabase.auth.signOut();
  }, []);

  const changePassword = useCallback(
    async (oldPassword: string, newPassword: string) => {
      await rpc('pw_change', { p_old: oldPassword, p_new: newPassword });
      await loadProfile();
    },
    [loadProfile]
  );

  const value = useMemo<AuthContextValue>(() => {
    const rights = new Set(profile?.rights || []);
    const isAdmin = profile?.role === 'admin';
    return {
      loading: !sessionChecked || (!!uid && (profileLoading || (!profile && !authError))),
      session,
      profile,
      boot,
      authError,
      isAdmin,
      ready: !!profile && !profile.locked && !profile.must_change_pw,
      mustChangePassword: !!profile?.must_change_pw,
      configured: isSupabaseConfigured,
      can: (r: string) => isAdmin || rights.has(r),
      login,
      logout,
      changePassword,
      refresh: loadProfile,
    };
  }, [sessionChecked, uid, profileLoading, profile, authError, session, boot, login, logout, changePassword, loadProfile]);

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
};

export function useAuth(): AuthContextValue {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error('useAuth phải nằm trong AuthProvider');
  return ctx;
}
