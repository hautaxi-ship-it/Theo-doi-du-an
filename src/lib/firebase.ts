import { initializeApp, getApps, getApp, FirebaseApp } from 'firebase/app';
import { getAuth, Auth } from 'firebase/auth';
import { getFirestore, Firestore } from 'firebase/firestore';

export interface FirebaseConfig {
  apiKey: string;
  authDomain: string;
  projectId: string;
  storageBucket: string;
  messagingSenderId: string;
  appId: string;
}

/**
 * Danh sách tên các collection chuẩn trên Cloud Firestore
 */
export const COLLECTIONS = {
  USERS: 'users',
  ORDERS: 'orders',
  MANUFACTURING_ORDERS: 'manufacturingOrders',
  INTERNAL_ORDERS: 'internalOrders',
  MATERIALS: 'materials',
  ISSUES: 'issues',
  TECHNICAL_DOCS: 'technicalDocs',
  PURCHASE_REQUESTS: 'purchaseRequests',
  COMMUNICATIONS: 'communications',
  DELIVERY_BATCHES: 'deliveryBatches',
  AUDIT_LOGS: 'auditLogs',
} as const;

const STORAGE_KEY = 'thaco_firebase_custom_config';

/**
 * Kiểm tra cấu hình có hợp lệ (không phải chuỗi rỗng hoặc placeholder mẫu)
 */
function isValidConfigValues(cfg: Partial<FirebaseConfig> | null): cfg is FirebaseConfig {
  if (!cfg || !cfg.apiKey || !cfg.projectId) return false;
  const apiKey = cfg.apiKey.trim();
  const projectId = cfg.projectId.trim();
  if (apiKey.length < 10 || projectId.length < 2) return false;
  if (apiKey.toLowerCase().includes('your_') || projectId.toLowerCase().includes('your_')) {
    return false;
  }
  return true;
}

/**
 * Đọc cấu hình Firebase từ biến môi trường (.env.local)
 * Lưu ý: Next.js cần truy cập tĩnh process.env.NEXT_PUBLIC_* để inline vào client bundle.
 */
export function getEnvFirebaseConfig(): FirebaseConfig | null {
  const envCfg: FirebaseConfig = {
    apiKey: process.env.NEXT_PUBLIC_FIREBASE_API_KEY || '',
    authDomain: process.env.NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN || '',
    projectId: process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID || '',
    storageBucket: process.env.NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET || '',
    messagingSenderId: process.env.NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID || '',
    appId: process.env.NEXT_PUBLIC_FIREBASE_APP_ID || '',
  };

  return isValidConfigValues(envCfg) ? envCfg : null;
}

export function hasEnvFirebaseConfig(): boolean {
  return getEnvFirebaseConfig() !== null;
}

/**
 * Lấy cấu hình Firebase ưu tiên:
 * 1. Biến môi trường NEXT_PUBLIC_FIREBASE_* (nếu đã cấu hình)
 * 2. Cấu hình runtime người dùng lưu trong localStorage (nếu nhập qua Modal)
 */
export function getStoredFirebaseConfig(): FirebaseConfig | null {
  const envConfig = getEnvFirebaseConfig();
  if (envConfig) {
    return envConfig;
  }

  if (typeof window === 'undefined') return null;

  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (raw) {
      const parsed = JSON.parse(raw);
      if (isValidConfigValues(parsed)) {
        return parsed;
      }
    }
  } catch (e) {
    console.warn('Không thể đọc cấu hình Firebase từ localStorage:', e);
  }

  return null;
}

export function saveFirebaseConfig(config: FirebaseConfig): void {
  if (typeof window === 'undefined') return;
  localStorage.setItem(STORAGE_KEY, JSON.stringify(config));
  window.location.reload();
}

export function removeFirebaseConfig(): void {
  if (typeof window === 'undefined') return;
  localStorage.removeItem(STORAGE_KEY);
  window.location.reload();
}

export function isFirebaseConfigured(): boolean {
  return isValidConfigValues(getStoredFirebaseConfig());
}

let cachedApp: FirebaseApp | null = null;
let cachedAuth: Auth | null = null;
let cachedDb: Firestore | null = null;

/**
 * Khởi tạo và trả về các dịch vụ Firebase (modular SDK v9+).
 * Trả về isConfigured: false nếu chưa có config hợp lệ -> kích hoạt chế độ Fallback Mock Data.
 */
export function getFirebaseServices(): {
  app: FirebaseApp | null;
  auth: Auth | null;
  db: Firestore | null;
  isConfigured: boolean;
} {
  if (typeof window === 'undefined') {
    return { app: null, auth: null, db: null, isConfigured: false };
  }

  const config = getStoredFirebaseConfig();
  if (!isValidConfigValues(config)) {
    return { app: null, auth: null, db: null, isConfigured: false };
  }

  try {
    if (!cachedApp) {
      cachedApp = getApps().length > 0 ? getApp() : initializeApp(config);
      cachedAuth = getAuth(cachedApp);
      cachedDb = getFirestore(cachedApp);
    }
    return { app: cachedApp, auth: cachedAuth, db: cachedDb, isConfigured: true };
  } catch (err) {
    console.error('Lỗi khởi tạo Firebase Services:', err);
    return { app: null, auth: null, db: null, isConfigured: false };
  }
}

export { cachedApp as app, cachedAuth as auth, cachedDb as db };
