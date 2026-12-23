'use client';

import { createClient, SupabaseClient } from '@supabase/supabase-js';

// Kết nối Supabase cho trình duyệt. CHỈ dùng publishable key (sb_publishable_...);
// không bao giờ dùng secret / service_role key ở đây. Mọi quyền do RLS và hàm SQL (perm_need) kiểm ở máy chủ.
const url = process.env.NEXT_PUBLIC_SUPABASE_URL?.trim() || '';
const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY?.trim() || '';

export const isSupabaseConfigured = /^https:\/\/.+/.test(url) && key.length > 20 && !key.startsWith('sb_secret_');

export const supabase: SupabaseClient | null = isSupabaseConfigured
  ? createClient(url, key, { auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false } })
  : null;

export function getSupabase(): SupabaseClient {
  if (!supabase) {
    throw new Error('Chưa cấu hình Supabase: điền NEXT_PUBLIC_SUPABASE_URL và NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY trong .env.local rồi chạy lại npm run dev.');
  }
  return supabase;
}

// Đổi thông báo lỗi kỹ thuật (tiếng Anh) sang tiếng Việt. Lỗi do hàm SQL raise thì đã là tiếng Việt, giữ nguyên.
export function loiTiengViet(err: unknown): string {
  const raw = (err as { message?: string })?.message || String(err || '');
  const m = raw.toLowerCase();
  if (m.includes('invalid login credentials')) return 'MSNV hoặc mật khẩu không đúng.';
  if (m.includes('user is banned')) return 'Tài khoản đã bị khóa. Liên hệ quản trị viên.';
  if (m.includes('failed to fetch') || m.includes('network')) return 'Không kết nối được máy chủ. Kiểm tra mạng rồi thử lại.';
  if (m.includes('jwt expired') || m.includes('invalid jwt')) return 'Phiên đăng nhập đã hết hạn. Đăng nhập lại.';
  if (m.includes('permission denied')) return 'Bạn không có quyền thực hiện thao tác này.';
  if (m.includes('rate limit')) return 'Thao tác quá nhiều lần. Đợi một lát rồi thử lại.';
  return raw || 'Có lỗi không xác định.';
}

// Gọi hàm SQL (RPC). Lỗi ném ra Error có thông báo tiếng Việt.
export async function rpc<T = unknown>(fn: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await getSupabase().rpc(fn, args ?? {});
  if (error) throw new Error(loiTiengViet(error));
  return data as T;
}
