import { initializeApp, getApps, getApp, FirebaseApp } from 'firebase/app';
import { getAuth, Auth } from 'firebase/auth';
import { getFirestore, Firestore } from 'firebase/firestore';
import { getStorage, FirebaseStorage } from 'firebase/storage';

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
  MO_ADJUSTMENTS: 'moAdjustmentRequests',
  SYSTEM_MIGRATIONS: 'systemMigrations',
  MATERIAL_FEEDBACKS: 'materialFeedbacks',
  WAREHOUSE_SETTINGS: 'warehouseSettings',
  // Mô hình LSX chung + BOM
  PROCESS_STAGES: 'processStages',
  BOM_VERSIONS: 'bomVersions',
  BOM_STEP_PROGRESS: 'bomStepProgress',
  MATERIAL_SUPPLY_SLIPS: 'materialSupplySlips',
} as const;

const STORAGE_KEY = 'thaco_firebase_custom_config';

/**
 * Làm sạch giá trị cấu hình (loại bỏ khoảng trắng, dấu ngoặc kép/đơn dư, dấu phẩy cuối dòng khi copy/paste)
 */
function cleanConfigValue(val?: string): string {
  if (!val) return '';
  return val
    .trim()
    .replace(/,$/, '')
    .trim()
    .replace(/^["']|["']$/g, '')
    .trim();
}

/**
 * Kiểm tra cấu hình có hợp lệ (không phải chuỗi rỗng hoặc placeholder mẫu)
 */
function isValidConfigValues(cfg: Partial<FirebaseConfig> | null): cfg is FirebaseConfig {
  if (!cfg || !cfg.apiKey || !cfg.projectId) return false;
  const apiKey = cleanConfigValue(cfg.apiKey);
  const projectId = cleanConfigValue(cfg.projectId);
  if (apiKey.length < 20 || projectId.length < 2) return false;

  const lowerKey = apiKey.toLowerCase();
  const lowerProj = projectId.toLowerCase();
  const invalidMarkers = ['your_', 'your-', 'placeholder', 'example', 'xxx', '...'];
  if (invalidMarkers.some((m) => lowerKey.includes(m) || lowerProj.includes(m))) {
    return false;
  }
  return true;
}

function sanitizeConfig(cfg: Partial<FirebaseConfig>): FirebaseConfig {
  return {
    apiKey: cleanConfigValue(cfg.apiKey),
    authDomain: cleanConfigValue(cfg.authDomain),
    projectId: cleanConfigValue(cfg.projectId),
    storageBucket: cleanConfigValue(cfg.storageBucket),
    messagingSenderId: cleanConfigValue(cfg.messagingSenderId),
    appId: cleanConfigValue(cfg.appId),
  };
}

/**
 * Đọc cấu hình Firebase từ biến môi trường (.env.local / Vercel Environment Variables)
 */
export function getEnvFirebaseConfig(): FirebaseConfig | null {
  const envCfg = sanitizeConfig({
    apiKey: process.env.NEXT_PUBLIC_FIREBASE_API_KEY,
    authDomain: process.env.NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN,
    projectId: process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID,
    storageBucket: process.env.NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET,
    messagingSenderId: process.env.NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID,
    appId: process.env.NEXT_PUBLIC_FIREBASE_APP_ID,
  });

  return isValidConfigValues(envCfg) ? envCfg : null;
}

export function hasEnvFirebaseConfig(): boolean {
  return getEnvFirebaseConfig() !== null;
}

export function hasCustomLocalConfig(): boolean {
  if (typeof window === 'undefined') return false;
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return false;
    const parsed = sanitizeConfig(JSON.parse(raw));
    return isValidConfigValues(parsed);
  } catch {
    return false;
  }
}

export function getActiveConfigSource(): 'localStorage' | 'env' | 'none' {
  if (hasCustomLocalConfig()) return 'localStorage';
  if (hasEnvFirebaseConfig()) return 'env';
  return 'none';
}

/**
 * Lấy cấu hình Firebase ưu tiên:
 * 1. Cấu hình runtime lưu trong localStorage (nếu người dùng nhập/ghi đè qua Modal)
 * 2. Biến môi trường NEXT_PUBLIC_FIREBASE_* (.env.local / Vercel)
 */
export function getStoredFirebaseConfig(): FirebaseConfig | null {
  if (typeof window !== 'undefined') {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (raw) {
        const parsed = sanitizeConfig(JSON.parse(raw));
        if (isValidConfigValues(parsed)) {
          return parsed;
        }
      }
    } catch (e) {
      console.warn('Không thể đọc cấu hình Firebase từ localStorage:', e);
    }
  }

  return getEnvFirebaseConfig();
}

export function saveFirebaseConfig(config: FirebaseConfig): void {
  if (typeof window === 'undefined') return;
  localStorage.setItem(STORAGE_KEY, JSON.stringify(sanitizeConfig(config)));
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
let cachedStorage: FirebaseStorage | null = null;

/**
 * Khởi tạo và trả về toàn bộ dịch vụ Firebase (modular SDK v9+).
 * Trả về isConfigured: false nếu chưa có config hợp lệ -> kích hoạt Fallback Mock Data.
 */
export function getFirebaseServices(): {
  app: FirebaseApp | null;
  auth: Auth | null;
  db: Firestore | null;
  storage: FirebaseStorage | null;
  isConfigured: boolean;
} {
  if (typeof window === 'undefined') {
    return { app: null, auth: null, db: null, storage: null, isConfigured: false };
  }

  const config = getStoredFirebaseConfig();
  if (!isValidConfigValues(config)) {
    return { app: null, auth: null, db: null, storage: null, isConfigured: false };
  }

  try {
    if (!cachedApp) {
      cachedApp = getApps().length > 0 ? getApp() : initializeApp(config);
      cachedAuth = getAuth(cachedApp);
      cachedDb = getFirestore(cachedApp);
      cachedStorage = getStorage(cachedApp);
    }
    return {
      app: cachedApp,
      auth: cachedAuth,
      db: cachedDb,
      storage: cachedStorage,
      isConfigured: true,
    };
  } catch (err) {
    console.error('Lỗi khởi tạo Firebase Services:', err);
    return { app: null, auth: null, db: null, storage: null, isConfigured: false };
  }
}

export function getFirebaseApp(): FirebaseApp | null {
  return getFirebaseServices().app;
}

export function getFirebaseAuth(): Auth | null {
  return getFirebaseServices().auth;
}

export function getFirebaseDb(): Firestore | null {
  return getFirebaseServices().db;
}

export function getFirebaseStorage(): FirebaseStorage | null {
  return getFirebaseServices().storage;
}

export { cachedApp as app, cachedAuth as auth, cachedDb as db };
