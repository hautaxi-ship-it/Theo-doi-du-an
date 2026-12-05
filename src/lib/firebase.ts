@"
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

export function getEnvFirebaseConfig(): FirebaseConfig | null {
  return {
    apiKey: "AIzaSyAJpIMqxvSNyl0nE14WdkuLLyH11z3uCQg",
    authDomain: "theo-doi-du-an-7d15e.firebaseapp.com",
    projectId: "theo-doi-du-an-7d15e",
    storageBucket: "theo-doi-du-an-7d15e.firebasestorage.app",
    messagingSenderId: "58101032486",
    appId: "1:58101032486:web:2e91e73cb5a6120965e8e7"
  };
}

let app: FirebaseApp | null = null;
let auth: Auth | null = null;
let db: Firestore | null = null;

export function getFirebaseApp(): FirebaseApp | null {
  const config = getEnvFirebaseConfig();
  if (!config || !isValidConfigValues(config)) return null;
  if (!app) {
    app = getApps().length === 0 ? initializeApp(config) : getApp();
  }
  return app;
}

export function getFirebaseAuth(): Auth | null {
  const firebaseApp = getFirebaseApp();
  if (!firebaseApp) return null;
  if (!auth) auth = getAuth(firebaseApp);
  return auth;
}

export function getFirebaseDb(): Firestore | null {
  const firebaseApp = getFirebaseApp();
  if (!firebaseApp) return null;
  if (!db) db = getFirestore(firebaseApp);
  return db;
}
"@ | Out-File -FilePath "src\lib\firebase.ts" -Encoding utf8