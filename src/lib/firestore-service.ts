import {
  Firestore,
  collection,
  doc,
  setDoc,
  updateDoc,
  deleteDoc,
  getDocs,
  onSnapshot,
  writeBatch,
  Unsubscribe,
} from 'firebase/firestore';
import { COLLECTIONS } from './firebase';

/**
 * Loại bỏ đệ quy các trường có giá trị undefined trước khi ghi vào Firestore
 * vì Cloud Firestore không chấp nhận giá trị `undefined`.
 */
export function sanitizeForFirestore<T>(data: T): T {
  if (Array.isArray(data)) {
    return data.map((item) => sanitizeForFirestore(item)) as unknown as T;
  }
  if (data !== null && typeof data === 'object') {
    const cleaned: Record<string, unknown> = {};
    for (const [key, value] of Object.entries(data as Record<string, unknown>)) {
      if (value !== undefined) {
        cleaned[key] = sanitizeForFirestore(value);
      }
    }
    return cleaned as T;
  }
  return data;
}

/**
 * Sinh ID mới từ Firestore collection reference
 */
export function generateFirestoreId(db: Firestore, collectionName: string): string {
  return doc(collection(db, collectionName)).id;
}

/**
 * Ghi mới hoặc ghi đè 1 document theo ID đã biết (đảm bảo trường `id` đồng bộ với doc.id)
 */
export async function saveDocument<T extends { id: string }>(
  db: Firestore,
  collectionName: string,
  data: T
): Promise<void> {
  const now = new Date().toISOString();
  const payload = sanitizeForFirestore({
    ...data,
    createdAt: (data as Record<string, unknown>).createdAt || now,
    updatedAt: (data as Record<string, unknown>).updatedAt || now,
  });
  await setDoc(doc(db, collectionName, data.id), payload);
}

/**
 * Cập nhật một phần document trên Firestore và tự động cập nhật `updatedAt`
 */
export async function updateFirestoreDocument(
  db: Firestore,
  collectionName: string,
  id: string,
  updates: Record<string, unknown>
): Promise<void> {
  const payload = sanitizeForFirestore({
    ...updates,
    updatedAt: new Date().toISOString(),
  });
  await updateDoc(doc(db, collectionName, id), payload);
}

/**
 * Xóa document khỏi Firestore
 */
export async function deleteFirestoreDocument(
  db: Firestore,
  collectionName: string,
  id: string
): Promise<void> {
  await deleteDoc(doc(db, collectionName, id));
}

/**
 * Lắng nghe dữ liệu real-time của 1 collection từ Firestore.
 * Tự động sắp xếp theo `createdAt` giảm dần (mới nhất lên đầu) nếu có.
 */
export function subscribeCollection<T extends { id: string; createdAt?: string }>(
  db: Firestore,
  collectionName: string,
  onData: (items: T[]) => void,
  onError: (err: Error) => void
): Unsubscribe {
  const colRef = collection(db, collectionName);
  return onSnapshot(
    colRef,
    (snapshot) => {
      const items = snapshot.docs.map((d) => ({
        ...(d.data() as T),
        id: d.id,
      }));
      // Sắp xếp client-side để tránh lỗi thiếu composite index hoặc document cũ chưa có createdAt
      items.sort((a, b) => {
        const timeA = a.createdAt ? new Date(a.createdAt).getTime() : 0;
        const timeB = b.createdAt ? new Date(b.createdAt).getTime() : 0;
        return timeB - timeA;
      });
      onData(items);
    },
    (err) => {
      console.error(`Lỗi Firestore listener [${collectionName}]:`, err);
      onError(err);
    }
  );
}

/**
 * Kiểm tra xem 5 collection chính trên Firestore đã có dữ liệu hay chưa
 */
export async function checkFirestoreHasData(db: Firestore): Promise<boolean> {
  const coreCollections = [
    COLLECTIONS.ORDERS,
    COLLECTIONS.MANUFACTURING_ORDERS,
    COLLECTIONS.INTERNAL_ORDERS,
    COLLECTIONS.MATERIALS,
    COLLECTIONS.ISSUES,
  ];
  for (const colName of coreCollections) {
    const snap = await getDocs(collection(db, colName));
    if (!snap.empty) return true;
  }
  return false;
}

/**
 * Nạp toàn bộ dữ liệu mẫu (Mock Data) vào Firestore bằng WriteBatch.
 * Chia batch theo giới hạn 450 operations/batch để an toàn với giới hạn 500 của Firestore.
 */
export async function seedMockDataToFirestore(
  db: Firestore,
  collectionsData: Array<{ name: string; items: Array<{ id: string; [key: string]: unknown }> }>
): Promise<void> {
  const now = new Date().toISOString();
  const operations: Array<{ colName: string; item: { id: string; [key: string]: unknown } }> = [];

  for (const col of collectionsData) {
    for (const item of col.items) {
      operations.push({
        colName: col.name,
        item: sanitizeForFirestore({
          ...item,
          createdAt: item.createdAt || now,
          updatedAt: item.updatedAt || now,
        }),
      });
    }
  }

  const BATCH_LIMIT = 450;
  for (let i = 0; i < operations.length; i += BATCH_LIMIT) {
    const chunk = operations.slice(i, i + BATCH_LIMIT);
    const batch = writeBatch(db);
    for (const op of chunk) {
      const ref = doc(db, op.colName, op.item.id);
      batch.set(ref, op.item);
    }
    await batch.commit();
  }
}
