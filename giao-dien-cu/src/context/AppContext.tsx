'use client';

import React, { createContext, useContext, useState, useEffect, useCallback, useMemo } from 'react';
import {
  CustomerOrder,
  ManufacturingOrder,
  InternalOrder,
  TechnicalDocument,
  MaterialItem,
  PurchaseRequest,
  Issue,
  CustomerCommunication,
  DeliveryBatch,
  AuditLogEntry,
  UserRole,
  MOAdjustmentRequest,
  MOAdjustmentChanges,
  MOMigrationPreviewItem,
  SystemMigrationRecord,
  MOPreparationProgress,
  MOExecutionProgress,
  MOMilestoneKey,
  MO_MILESTONE_LABELS,
  MOAttachment,
  MOMilestoneMeta,
  MOProgressHistoryEntry,
  MOMaterialFeedbackItem,
  WarehouseStockItem,
  WarehouseThresholdConfig,
  ProcessStage,
} from '@/types';
import { DEFAULT_PROCESS_STAGES, mergeProcessStages } from '@/lib/process-stages';
import {
  INITIAL_ORDERS,
  INITIAL_MANUFACTURING_ORDERS,
  INITIAL_INTERNAL_ORDERS,
  INITIAL_TECHNICAL_DOCS,
  INITIAL_MATERIALS,
  INITIAL_PURCHASE_REQUESTS,
  INITIAL_ISSUES,
  INITIAL_COMMUNICATIONS,
  INITIAL_DELIVERY_BATCHES,
  INITIAL_AUDIT_LOGS,
  INITIAL_MATERIAL_FEEDBACKS,
} from '@/lib/mock-data';
import { COLLECTIONS, getFirebaseServices } from '@/lib/firebase';
import { useAuth } from '@/context/AuthContext';
import {
  generateNextMOCode,
  calculatePOProgressFromMOs,
  getMOProgressSnapshot,
  getMOProgressPermissions,
  clampProgressValue,
  calculateOverallMOProgress,
} from '@/lib/mo-utils';
import {
  DEFAULT_THRESHOLD_CONFIG,
  ImportedConfirmationRow,
  calculateMaterialFeedbackPercent,
  isWarehouseItemLowStock,
} from '@/lib/warehouse-utils';
import { getTodayISO } from '@/lib/delay-utils';
import {
  subscribeCollection,
  saveDocument,
  updateFirestoreDocument,
  deleteFirestoreDocument,
  generateFirestoreId,
  seedMockDataToFirestore,
  sanitizeForFirestore,
} from '@/lib/firestore-service';
import { Firestore, doc, writeBatch } from 'firebase/firestore';
import { ref, uploadBytes, getDownloadURL, deleteObject } from 'firebase/storage';

interface AppContextType {
  orders: CustomerOrder[];
  manufacturingOrders: ManufacturingOrder[];
  internalOrders: InternalOrder[];
  technicalDocs: TechnicalDocument[];
  materials: MaterialItem[];
  purchaseRequests: PurchaseRequest[];
  issues: Issue[];
  communications: CustomerCommunication[];
  deliveryBatches: DeliveryBatch[];
  auditLogs: AuditLogEntry[];
  moAdjustments: MOAdjustmentRequest[];
  moCodeMigrationRecord: SystemMigrationRecord | null;
  materialFeedbacks: MOMaterialFeedbackItem[];
  warehouseStock: WarehouseStockItem[];
  warehouseLoading: boolean;
  warehouseError: string | null;
  warehouseLastSync: string | null;
  warehouseThresholds: WarehouseThresholdConfig;
  warehouseAlertCount: number;
  currentRole: UserRole;
  setCurrentRole: (role: UserRole) => void;
  selectedOrderId: string | null;
  setSelectedOrderId: (id: string | null) => void;
  selectedMOId: string | null;
  setSelectedMOId: (id: string | null) => void;
  activeView: 'dashboard' | 'orders' | 'order-detail' | 'manufacturing' | 'mo-detail' | 'internal-orders' | 'materials' | 'issues';
  setActiveView: (view: 'dashboard' | 'orders' | 'order-detail' | 'manufacturing' | 'mo-detail' | 'internal-orders' | 'materials' | 'issues') => void;
  manufacturingSubTab: 'list' | 'adjustments';
  setManufacturingSubTab: (tab: 'list' | 'adjustments') => void;
  selectedDetailTab: string;
  setSelectedDetailTab: (tab: string) => void;
  searchQuery: string;
  setSearchQuery: (query: string) => void;

  // Trạng thái Firebase & Loading/Error
  isFirebaseActive: boolean;
  isLoading: boolean;
  isSeeding: boolean;
  isFirestoreEmpty: boolean;
  error: string | null;
  clearError: () => void;
  seedFirestoreWithMockData: () => Promise<void>;

  // Actions (hỗ trợ cả Firestore thật và Mock Data fallback)
  addOrder: (order: Partial<CustomerOrder>) => Promise<CustomerOrder>;
  updateOrder: (id: string, updates: Partial<CustomerOrder>) => Promise<void>;
  deleteOrder: (id: string) => Promise<void>;

  addManufacturingOrder: (mo: Partial<ManufacturingOrder>) => Promise<ManufacturingOrder>;
  updateManufacturingOrder: (id: string, updates: Partial<ManufacturingOrder>) => Promise<void>;
  updateMODetailedProgress: (
    moId: string,
    updates: {
      milestoneKey?: MOMilestoneKey;
      note?: string;
      preparationProgress?: Partial<MOPreparationProgress>;
      executionProgress?: Partial<MOExecutionProgress>;
    }
  ) => Promise<{ success: boolean; error?: string }>;
  uploadMOMilestoneAttachment: (
    moId: string,
    milestoneKey: MOMilestoneKey,
    file: File,
    note?: string
  ) => Promise<{ success: boolean; error?: string; attachment?: MOAttachment }>;
  removeMOMilestoneAttachment: (
    moId: string,
    milestoneKey: MOMilestoneKey,
    attachmentId: string
  ) => Promise<{ success: boolean; error?: string }>;
  deleteManufacturingOrder: (id: string) => Promise<void>;

  requestMOAdjustment: (
    moId: string,
    proposedChanges: MOAdjustmentChanges,
    reason: string
  ) => Promise<{ success: boolean; error?: string; data?: MOAdjustmentRequest }>;
  approveMOAdjustment: (
    requestId: string,
    reviewNote?: string
  ) => Promise<{ success: boolean; error?: string }>;
  rejectMOAdjustment: (
    requestId: string,
    reviewNote: string
  ) => Promise<{ success: boolean; error?: string }>;
  migrateLegacyMOCodes: (
    planItems: MOMigrationPreviewItem[]
  ) => Promise<{ success: boolean; error?: string; count?: number }>;

  addInternalOrder: (io: Partial<InternalOrder>) => Promise<{ success: boolean; error?: string; data?: InternalOrder }>;
  updateInternalOrder: (id: string, updates: Partial<InternalOrder>) => Promise<void>;
  deliverInternalOrder: (id: string) => Promise<void>;
  issueInternalInvoice: (id: string, amount?: number) => Promise<{ success: boolean; error?: string }>;
  deleteInternalOrder: (id: string) => Promise<void>;

  addTechnicalDoc: (doc: Partial<TechnicalDocument>) => Promise<void>;
  updateTechnicalDoc: (id: string, updates: Partial<TechnicalDocument>) => Promise<void>;

  addMaterialItem: (item: Partial<MaterialItem>) => Promise<void>;
  updateMaterialItem: (id: string, updates: Partial<MaterialItem>) => Promise<void>;

  saveMaterialFeedbackItem: (
    item: Partial<MOMaterialFeedbackItem> & { moId: string }
  ) => Promise<{ success: boolean; error?: string }>;
  saveMaterialFeedbackBatch: (
    moId: string,
    items: Array<Partial<MOMaterialFeedbackItem>>
  ) => Promise<{ success: boolean; savedCount: number; error?: string }>;
  deleteMaterialFeedbackItem: (id: string) => Promise<void>;
  importMaterialFeedbackConfirmations: (
    moId: string,
    rows: ImportedConfirmationRow[]
  ) => Promise<{ updatedCount: number }>;

  refreshWarehouseStock: () => Promise<void>;
  updateWarehouseThresholds: (updates: Partial<WarehouseThresholdConfig>) => Promise<void>;

  // Bảng ánh xạ công đoạn (bảng mặc định trong code + phần ADMIN đã sửa/thêm)
  processStages: ProcessStage[];
  processStageOverrides: ProcessStage[];
  saveProcessStage: (stage: ProcessStage) => Promise<{ success: boolean; error?: string }>;
  resetProcessStage: (id: string) => Promise<{ success: boolean; error?: string }>;

  addPurchaseRequest: (pr: Partial<PurchaseRequest>) => Promise<void>;
  updatePurchaseRequest: (id: string, updates: Partial<PurchaseRequest>) => Promise<void>;

  addIssue: (issue: Partial<Issue>) => Promise<void>;
  updateIssue: (id: string, updates: Partial<Issue>) => Promise<void>;

  addCommunication: (comm: Partial<CustomerCommunication>) => Promise<void>;
  addDeliveryBatch: (batch: Partial<DeliveryBatch>) => Promise<void>;
  updateDeliveryBatch: (id: string, updates: Partial<DeliveryBatch>) => Promise<void>;

  resetToDefaultData: () => Promise<void>;
}

const AppContext = createContext<AppContextType | undefined>(undefined);

const STORAGE_PREFIX = 'thaco_mfg_v1_';

export const AppProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const { currentUser, userProfile, canManageUsers, loading: authLoading } = useAuth();
  const [isFirebaseActive, setIsFirebaseActive] = useState<boolean>(false);
  const [firestoreDb, setFirestoreDb] = useState<Firestore | null>(null);
  const [isLoading, setIsLoading] = useState<boolean>(true);
  const [isSeeding, setIsSeeding] = useState<boolean>(false);
  const [error, setError] = useState<string | null>(null);

  const [currentRole, setCurrentRole] = useState<UserRole>('KE_HOACH_KHOI');
  const [selectedOrderId, setSelectedOrderId] = useState<string | null>(null);
  const [selectedMOId, setSelectedMOId] = useState<string | null>(null);
  const [activeView, setActiveView] = useState<
    'dashboard' | 'orders' | 'order-detail' | 'manufacturing' | 'mo-detail' | 'internal-orders' | 'materials' | 'issues'
  >('dashboard');
  const [manufacturingSubTab, setManufacturingSubTab] = useState<'list' | 'adjustments'>('list');
  const [selectedDetailTab, setSelectedDetailTab] = useState<string>('overview');
  const [searchQuery, setSearchQuery] = useState<string>('');

  // Domain states (mặc định là Mock Data khi chưa kết nối Firestore)
  const [orders, setOrders] = useState<CustomerOrder[]>(INITIAL_ORDERS);
  const [manufacturingOrders, setManufacturingOrders] = useState<ManufacturingOrder[]>(INITIAL_MANUFACTURING_ORDERS);
  const [internalOrders, setInternalOrders] = useState<InternalOrder[]>(INITIAL_INTERNAL_ORDERS);
  const [technicalDocs, setTechnicalDocs] = useState<TechnicalDocument[]>(INITIAL_TECHNICAL_DOCS);
  const [materials, setMaterials] = useState<MaterialItem[]>(INITIAL_MATERIALS);
  const [purchaseRequests, setPurchaseRequests] = useState<PurchaseRequest[]>(INITIAL_PURCHASE_REQUESTS);
  const [issues, setIssues] = useState<Issue[]>(INITIAL_ISSUES);
  const [communications, setCommunications] = useState<CustomerCommunication[]>(INITIAL_COMMUNICATIONS);
  const [deliveryBatches, setDeliveryBatches] = useState<DeliveryBatch[]>(INITIAL_DELIVERY_BATCHES);
  const [auditLogs, setAuditLogs] = useState<AuditLogEntry[]>(INITIAL_AUDIT_LOGS);
  const [moAdjustments, setMoAdjustments] = useState<MOAdjustmentRequest[]>([]);
  const [moCodeMigrationRecord, setMoCodeMigrationRecord] = useState<SystemMigrationRecord | null>(null);
  const [materialFeedbacks, setMaterialFeedbacks] = useState<MOMaterialFeedbackItem[]>(INITIAL_MATERIAL_FEEDBACKS);
  const [warehouseStock, setWarehouseStock] = useState<WarehouseStockItem[]>([]);
  const [warehouseLoading, setWarehouseLoading] = useState<boolean>(false);
  const [warehouseError, setWarehouseError] = useState<string | null>(null);
  const [warehouseLastSync, setWarehouseLastSync] = useState<string | null>(null);
  const [warehouseThresholds, setWarehouseThresholds] = useState<WarehouseThresholdConfig>(DEFAULT_THRESHOLD_CONFIG);
  // Chỉ lưu các mã ADMIN đã sửa/thêm; bảng mặc định luôn lấy từ code (không tự ghi lên Firestore)
  const [processStageOverrides, setProcessStageOverrides] = useState<ProcessStage[]>([]);
  const processStages = useMemo(
    () => mergeProcessStages(DEFAULT_PROCESS_STAGES, processStageOverrides),
    [processStageOverrides]
  );

  const clearError = useCallback(() => setError(null), []);

  // Kiểm tra xem 5 collection chính trên Firestore có đang rỗng hoàn toàn không
  const isFirestoreEmpty =
    isFirebaseActive &&
    !isLoading &&
    orders.length === 0 &&
    manufacturingOrders.length === 0 &&
    internalOrders.length === 0 &&
    materials.length === 0 &&
    issues.length === 0;

  // Lưu tạm xuống localStorage khi ở chế độ Mock Data offline
  const persistLocal = (key: string, data: unknown) => {
    if (typeof window !== 'undefined') {
      try {
        localStorage.setItem(STORAGE_PREFIX + key, JSON.stringify(data));
      } catch (e) {
        console.error('Lỗi lưu localStorage:', e);
      }
    }
  };

  const loadLocalMockData = useCallback(() => {
    if (typeof window === 'undefined') return;
    try {
      const storedOrders = localStorage.getItem(STORAGE_PREFIX + 'orders');
      if (storedOrders) setOrders(JSON.parse(storedOrders));

      const storedMO = localStorage.getItem(STORAGE_PREFIX + 'mo');
      if (storedMO) setManufacturingOrders(JSON.parse(storedMO));

      const storedIO = localStorage.getItem(STORAGE_PREFIX + 'io');
      if (storedIO) setInternalOrders(JSON.parse(storedIO));

      const storedDocs = localStorage.getItem(STORAGE_PREFIX + 'docs');
      if (storedDocs) setTechnicalDocs(JSON.parse(storedDocs));

      const storedMats = localStorage.getItem(STORAGE_PREFIX + 'mats');
      if (storedMats) setMaterials(JSON.parse(storedMats));

      const storedPR = localStorage.getItem(STORAGE_PREFIX + 'pr');
      if (storedPR) setPurchaseRequests(JSON.parse(storedPR));

      const storedIssues = localStorage.getItem(STORAGE_PREFIX + 'issues');
      if (storedIssues) setIssues(JSON.parse(storedIssues));

      const storedComm = localStorage.getItem(STORAGE_PREFIX + 'comm');
      if (storedComm) setCommunications(JSON.parse(storedComm));

      const storedDel = localStorage.getItem(STORAGE_PREFIX + 'del');
      if (storedDel) setDeliveryBatches(JSON.parse(storedDel));

      const storedLogs = localStorage.getItem(STORAGE_PREFIX + 'logs');
      if (storedLogs) setAuditLogs(JSON.parse(storedLogs));

      const storedAdjustments = localStorage.getItem(STORAGE_PREFIX + 'mo_adjustments');
      if (storedAdjustments) setMoAdjustments(JSON.parse(storedAdjustments));

      const storedMig = localStorage.getItem(STORAGE_PREFIX + 'mo_migration_v2');
      if (storedMig) setMoCodeMigrationRecord(JSON.parse(storedMig));

      const storedFeedbacks = localStorage.getItem(STORAGE_PREFIX + 'mo_material_feedbacks');
      if (storedFeedbacks) setMaterialFeedbacks(JSON.parse(storedFeedbacks));

      const storedThresholds = localStorage.getItem(STORAGE_PREFIX + 'warehouse_thresholds');
      if (storedThresholds) setWarehouseThresholds(JSON.parse(storedThresholds));

      const storedStages = localStorage.getItem(STORAGE_PREFIX + 'process_stages');
      if (storedStages) setProcessStageOverrides(JSON.parse(storedStages));

      const storedWarehouseCache = localStorage.getItem(STORAGE_PREFIX + 'warehouse_cache');
      if (storedWarehouseCache) {
        const parsed = JSON.parse(storedWarehouseCache);
        if (Array.isArray(parsed?.items)) setWarehouseStock(parsed.items);
        if (parsed?.fetchedAt) setWarehouseLastSync(parsed.fetchedAt);
      }
    } catch (e) {
      console.error('Lỗi đọc dữ liệu localStorage:', e);
    }
  }, []);

  /**
   * Khởi tạo kết nối Firebase Firestore hoặc fallback về Mock Data khi chưa cấu hình.
   * Chỉ lắng nghe dữ liệu từ Firestore sau khi người dùng đã đăng nhập (currentUser != null)
   * để đảm bảo tuân thủ Firestore Security Rules (request.auth != null).
   */
  useEffect(() => {
    const { db, isConfigured } = getFirebaseServices();

    if (!isConfigured || !db) {
      // Chế độ Fallback: Sử dụng Mock Data + localStorage
      setIsFirebaseActive(false);
      setFirestoreDb(null);
      loadLocalMockData();
      setIsLoading(false);
      return;
    }

    // Chế độ Live Firestore: đợi Auth kiểm tra phiên xong và có currentUser mới subscribe
    setIsFirebaseActive(true);
    setFirestoreDb(db);

    if (authLoading) {
      setIsLoading(true);
      return;
    }

    if (!currentUser) {
      // Chưa đăng nhập: không mở listener Firestore để tránh lỗi Missing/insufficient permissions
      setIsLoading(false);
      setError(null);
      return;
    }

    setIsLoading(true);
    setError(null);

    // Xóa state mock ban đầu để ưu tiên hiển thị dữ liệu thực từ Firestore
    // Theo dõi 5 collection chính để tắt trạng thái loading khi tất cả đã phản hồi
    const loadedFlags = {
      orders: false,
      mo: false,
      io: false,
      materials: false,
      issues: false,
    };

    const markLoaded = (key: keyof typeof loadedFlags) => {
      loadedFlags[key] = true;
      if (
        loadedFlags.orders &&
        loadedFlags.mo &&
        loadedFlags.io &&
        loadedFlags.materials &&
        loadedFlags.issues
      ) {
        setIsLoading(false);
      }
    };

    const handleFirestoreError = (err: Error) => {
      setError(`Lỗi đồng bộ Firestore: ${err.message}. Vui lòng kiểm tra cấu hình hoặc Firestore Security Rules.`);
      setIsLoading(false);
    };

    const unsubs = [
      subscribeCollection<CustomerOrder>(
        db,
        COLLECTIONS.ORDERS,
        (items) => {
          setOrders(items);
          markLoaded('orders');
        },
        handleFirestoreError
      ),
      subscribeCollection<ManufacturingOrder>(
        db,
        COLLECTIONS.MANUFACTURING_ORDERS,
        (items) => {
          setManufacturingOrders(items);
          markLoaded('mo');
        },
        handleFirestoreError
      ),
      subscribeCollection<InternalOrder>(
        db,
        COLLECTIONS.INTERNAL_ORDERS,
        (items) => {
          setInternalOrders(items);
          markLoaded('io');
        },
        handleFirestoreError
      ),
      subscribeCollection<MaterialItem>(
        db,
        COLLECTIONS.MATERIALS,
        (items) => {
          setMaterials(items);
          markLoaded('materials');
        },
        handleFirestoreError
      ),
      subscribeCollection<Issue>(
        db,
        COLLECTIONS.ISSUES,
        (items) => {
          setIssues(items);
          markLoaded('issues');
        },
        handleFirestoreError
      ),
      subscribeCollection<TechnicalDocument>(
        db,
        COLLECTIONS.TECHNICAL_DOCS,
        (items) => setTechnicalDocs(items),
        handleFirestoreError
      ),
      subscribeCollection<PurchaseRequest>(
        db,
        COLLECTIONS.PURCHASE_REQUESTS,
        (items) => setPurchaseRequests(items),
        handleFirestoreError
      ),
      subscribeCollection<CustomerCommunication>(
        db,
        COLLECTIONS.COMMUNICATIONS,
        (items) => setCommunications(items),
        handleFirestoreError
      ),
      subscribeCollection<DeliveryBatch>(
        db,
        COLLECTIONS.DELIVERY_BATCHES,
        (items) => setDeliveryBatches(items),
        handleFirestoreError
      ),
      subscribeCollection<AuditLogEntry>(
        db,
        COLLECTIONS.AUDIT_LOGS,
        (items) => setAuditLogs(items),
        handleFirestoreError
      ),
      subscribeCollection<MOAdjustmentRequest>(
        db,
        COLLECTIONS.MO_ADJUSTMENTS,
        (items) => setMoAdjustments(items),
        handleFirestoreError
      ),
      subscribeCollection<SystemMigrationRecord>(
        db,
        COLLECTIONS.SYSTEM_MIGRATIONS,
        (items) => {
          const rec = items.find((item) => item.id === 'mo-code-v2') || null;
          setMoCodeMigrationRecord(rec);
        },
        handleFirestoreError
      ),
      subscribeCollection<MOMaterialFeedbackItem>(
        db,
        COLLECTIONS.MATERIAL_FEEDBACKS,
        (items) => setMaterialFeedbacks(items),
        handleFirestoreError
      ),
      subscribeCollection<WarehouseThresholdConfig>(
        db,
        COLLECTIONS.WAREHOUSE_SETTINGS,
        (items) => {
          const cfg = items.find((item) => item.id === 'thresholds');
          if (cfg) {
            setWarehouseThresholds({
              id: 'thresholds',
              defaultMinQty: typeof cfg.defaultMinQty === 'number' ? cfg.defaultMinQty : 10,
              perMaterialMinQty: cfg.perMaterialMinQty || {},
              updatedBy: cfg.updatedBy,
              updatedAt: cfg.updatedAt,
            });
          }
        },
        handleFirestoreError
      ),
      subscribeCollection<ProcessStage>(
        db,
        COLLECTIONS.PROCESS_STAGES,
        (items) => setProcessStageOverrides(items),
        handleFirestoreError
      ),
    ];

    return () => {
      unsubs.forEach((unsub) => unsub());
    };
  }, [loadLocalMockData, authLoading, currentUser]);

  /**
   * Đọc dữ liệu tồn kho (chỉ đọc) từ Google Sheet qua /api/warehouse/sheet
   */
  const refreshWarehouseStock = useCallback(async () => {
    setWarehouseLoading(true);
    setWarehouseError(null);
    try {
      const res = await fetch('/api/warehouse/sheet', { cache: 'no-store' });
      const data = await res.json();
      if (!res.ok || !data?.success) {
        setWarehouseError(data?.error || 'Không thể tải dữ liệu tồn kho từ Google Sheet.');
        return;
      }
      const nextItems = Array.isArray(data.items) ? (data.items as WarehouseStockItem[]) : [];
      const syncTime = data.fetchedAt || new Date().toISOString();
      setWarehouseStock(nextItems);
      setWarehouseLastSync(syncTime);
      if (typeof window !== 'undefined') {
        try {
          localStorage.setItem(
            STORAGE_PREFIX + 'warehouse_cache',
            JSON.stringify({ items: nextItems, fetchedAt: syncTime })
          );
        } catch {
          // ignore quota error
        }
      }
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'Lỗi kết nối API kho';
      setWarehouseError(`Không kết nối được Google Sheet: ${msg}`);
    } finally {
      setWarehouseLoading(false);
    }
  }, []);

  useEffect(() => {
    if (authLoading || !currentUser) return;
    // Khôi phục cache trước nếu có và đồng bộ dữ liệu Google Sheet nền
    if (typeof window !== 'undefined' && warehouseStock.length === 0) {
      try {
        const cached = localStorage.getItem(STORAGE_PREFIX + 'warehouse_cache');
        if (cached) {
          const parsed = JSON.parse(cached);
          if (Array.isArray(parsed?.items)) setWarehouseStock(parsed.items);
          if (parsed?.fetchedAt) setWarehouseLastSync(parsed.fetchedAt);
        }
      } catch {
        // ignore
      }
    }
    void refreshWarehouseStock();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [authLoading, currentUser]);

  const warehouseAlertCount = warehouseStock.filter((item) =>
    isWarehouseItemLowStock(item, warehouseThresholds)
  ).length;

  /**
   * Nạp toàn bộ bộ dữ liệu mẫu (Mock Data) lên các collection Firestore
   */
  const seedFirestoreWithMockData = useCallback(async () => {
    if (!firestoreDb) return;
    setIsSeeding(true);
    setError(null);
    try {
      await seedMockDataToFirestore(firestoreDb, [
        { name: COLLECTIONS.ORDERS, items: INITIAL_ORDERS as unknown as Array<{ id: string; [key: string]: unknown }> },
        { name: COLLECTIONS.MANUFACTURING_ORDERS, items: INITIAL_MANUFACTURING_ORDERS as unknown as Array<{ id: string; [key: string]: unknown }> },
        { name: COLLECTIONS.INTERNAL_ORDERS, items: INITIAL_INTERNAL_ORDERS as unknown as Array<{ id: string; [key: string]: unknown }> },
        { name: COLLECTIONS.MATERIALS, items: INITIAL_MATERIALS as unknown as Array<{ id: string; [key: string]: unknown }> },
        { name: COLLECTIONS.ISSUES, items: INITIAL_ISSUES as unknown as Array<{ id: string; [key: string]: unknown }> },
        { name: COLLECTIONS.TECHNICAL_DOCS, items: INITIAL_TECHNICAL_DOCS as unknown as Array<{ id: string; [key: string]: unknown }> },
        { name: COLLECTIONS.PURCHASE_REQUESTS, items: INITIAL_PURCHASE_REQUESTS as unknown as Array<{ id: string; [key: string]: unknown }> },
        { name: COLLECTIONS.COMMUNICATIONS, items: INITIAL_COMMUNICATIONS as unknown as Array<{ id: string; [key: string]: unknown }> },
        { name: COLLECTIONS.DELIVERY_BATCHES, items: INITIAL_DELIVERY_BATCHES as unknown as Array<{ id: string; [key: string]: unknown }> },
        { name: COLLECTIONS.AUDIT_LOGS, items: INITIAL_AUDIT_LOGS as unknown as Array<{ id: string; [key: string]: unknown }> },
        { name: COLLECTIONS.MATERIAL_FEEDBACKS, items: INITIAL_MATERIAL_FEEDBACKS as unknown as Array<{ id: string; [key: string]: unknown }> },
      ]);
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'Không thể nạp dữ liệu mẫu lên Firestore';
      setError(`Lỗi nạp dữ liệu mẫu vào Firestore: ${msg}`);
    } finally {
      setIsSeeding(false);
    }
  }, [firestoreDb]);

  const addAuditLog = async (
    orderId: string,
    action: string,
    fieldChanged?: string,
    oldValue?: string,
    newValue?: string
  ) => {
    const now = new Date().toISOString();
    const newId = firestoreDb ? generateFirestoreId(firestoreDb, COLLECTIONS.AUDIT_LOGS) : 'log-' + Date.now();
    const newLog: AuditLogEntry = {
      id: newId,
      orderId,
      timestamp: new Date().toLocaleString('vi-VN'),
      userName:
        currentUser?.displayName ||
        currentUser?.email ||
        (currentRole === 'KE_HOACH_KHOI' ? 'Quản trị Kế hoạch Khối' : `Kỹ sư phụ trách (${currentRole})`),
      userRole: currentRole,
      action,
      fieldChanged,
      oldValue,
      newValue,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.AUDIT_LOGS, {
          ...newLog,
          createdAt: now,
          updatedAt: now,
        } as AuditLogEntry & { createdAt: string; updatedAt: string });
      } catch (err) {
        console.warn('Không thể ghi audit log lên Firestore:', err);
      }
    } else {
      setAuditLogs((prev) => {
        const updated = [newLog, ...prev];
        persistLocal('logs', updated);
        return updated;
      });
    }
  };

  // ==================== ORDERS (PO) ====================
  const addOrder = async (orderData: Partial<CustomerOrder>): Promise<CustomerOrder> => {
    const now = new Date().toISOString();
    const newId = firestoreDb && isFirebaseActive
      ? generateFirestoreId(firestoreDb, COLLECTIONS.ORDERS)
      : 'ord-' + Date.now();

    const newOrder: CustomerOrder = {
      id: newId,
      orderCode: orderData.orderCode || `PO-${Date.now().toString().slice(-4)}`,
      customerName: orderData.customerName || 'Khách hàng mới',
      customerCode: orderData.customerCode,
      projectName: orderData.projectName || 'Dự án mới',
      orderType: orderData.orderType || 'XUAT_KHAU',
      market: orderData.market,
      region: orderData.region,
      poDate: orderData.poDate || now.split('T')[0],
      deliveryDeadline: orderData.deliveryDeadline || now.split('T')[0],
      status: orderData.status || 'TIEP_NHAN_PO',
      progressPercent: orderData.progressPercent || 0,
      primaryFactory: orderData.primaryFactory || 'THCK',
      participatingFactories: orderData.participatingFactories || [orderData.primaryFactory || 'THCK'],
      manager: orderData.manager || 'Cán bộ Kế hoạch',
      totalQuantity: Number(orderData.totalQuantity) || 1,
      unit: orderData.unit || 'Bộ',
      totalValue: Number(orderData.totalValue) || 0,
      currency: 'VND',
      priority: orderData.priority || 'BINH_THUONG',
      notes: orderData.notes || '',
      createdAt: now,
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.ORDERS, newOrder);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu đơn hàng';
        setError(`Không thể lưu đơn hàng lên Firestore: ${msg}`);
        throw err;
      }
    } else {
      setOrders((prev) => {
        const updated = [newOrder, ...prev];
        persistLocal('orders', updated);
        return updated;
      });
    }

    await addAuditLog(newOrder.id, `Tạo mới đơn hàng khách: ${newOrder.orderCode}`);
    return newOrder;
  };

  const updateOrder = async (id: string, rawUpdates: Partial<CustomerOrder>) => {
    const existing = orders.find((o) => o.id === id);
    const updates: Partial<CustomerOrder> = { ...rawUpdates };

    // Ghi ngày giao thực tế khi PO chuyển sang Hoàn thành (dùng cho tỷ lệ đúng hạn)
    if (
      updates.status === 'HOAN_THANH' &&
      existing?.status !== 'HOAN_THANH' &&
      !updates.actualDeliveryDate
    ) {
      updates.actualDeliveryDate = getTodayISO();
    }

    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(firestoreDb, COLLECTIONS.ORDERS, id, updates as Record<string, unknown>);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi cập nhật đơn hàng';
        setError(`Không thể cập nhật đơn hàng trên Firestore: ${msg}`);
        return;
      }
    } else {
      setOrders((prev) => {
        const updated = prev.map((ord) =>
          ord.id === id ? { ...ord, ...updates, updatedAt: new Date().toISOString() } : ord
        );
        persistLocal('orders', updated);
        return updated;
      });
    }

    if (existing) {
      if (updates.status && updates.status !== existing.status) {
        await addAuditLog(id, 'Thay đổi trạng thái đơn hàng', 'status', existing.status, updates.status);
      }
      if (updates.progressPercent !== undefined && updates.progressPercent !== existing.progressPercent) {
        await addAuditLog(
          id,
          'Cập nhật tiến độ đơn hàng',
          'progressPercent',
          `${existing.progressPercent}%`,
          `${updates.progressPercent}%`
        );
      }
    }
  };

  const deleteOrder = async (id: string) => {
    if (firestoreDb && isFirebaseActive) {
      try {
        await deleteFirestoreDocument(firestoreDb, COLLECTIONS.ORDERS, id);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi xóa đơn hàng';
        setError(`Không thể xóa đơn hàng trên Firestore: ${msg}`);
      }
    } else {
      setOrders((prev) => {
        const updated = prev.filter((o) => o.id !== id);
        persistLocal('orders', updated);
        return updated;
      });
    }
  };

  // ==================== MANUFACTURING ORDERS (MO) ====================
  /**
   * Đồng bộ % tiến độ của Đơn hàng khách (PO) CHỈ TỪ các LSX loại L (Hàng loạt)
   */
  const syncPOProgressFromMOs = async (poId: string, nextMOs: ManufacturingOrder[]) => {
    if (!poId) return;
    const computedProgress = calculatePOProgressFromMOs(poId, nextMOs);
    if (computedProgress === null) return;

    const targetOrder = orders.find((o) => o.id === poId);
    if (targetOrder && targetOrder.progressPercent === computedProgress) return;

    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(firestoreDb, COLLECTIONS.ORDERS, poId, {
          progressPercent: computedProgress,
        });
      } catch (err) {
        console.warn('Không thể đồng bộ tiến độ PO từ LSX loại L:', err);
      }
    } else {
      setOrders((prev) => {
        const updated = prev.map((ord) =>
          ord.id === poId
            ? { ...ord, progressPercent: computedProgress, updatedAt: new Date().toISOString() }
            : ord
        );
        persistLocal('orders', updated);
        return updated;
      });
    }
  };

  const addManufacturingOrder = async (moData: Partial<ManufacturingOrder>): Promise<ManufacturingOrder> => {
    const resolvedPoId = (moData.poId || moData.orderId || selectedOrderId || '').trim();
    if (!resolvedPoId) {
      throw new Error('Mỗi Lệnh sản xuất (LSX) bắt buộc phải liên kết với một Đơn hàng khách hàng (PO).');
    }

    const factory = moData.factory || 'THCK';
    const productLineCode = moData.productLineCode || moData.productLine || 'CHAS';
    const moType = moData.moType || moData.type || 'L';
    const defectReason = (moData.defectReason || moData.reason || '').trim();

    if (moType === 'F') {
      if (!defectReason) {
        throw new Error('LSX loại F (Lỗi) bắt buộc phải nhập Nguyên nhân lỗi.');
      }
      if (!moData.responsibleFactory) {
        throw new Error('LSX loại F (Lỗi) bắt buộc phải chọn Nhà máy chịu trách nhiệm.');
      }
    }

    const now = new Date().toISOString();
    const startDate = moData.startDate || now.split('T')[0];
    const generated = generateNextMOCode({
      factory,
      productLineCode,
      moType,
      startDate,
      existingMOs: manufacturingOrders,
    });

    const parentOrder = orders.find((o) => o.id === resolvedPoId);
    const newId =
      firestoreDb && isFirebaseActive
        ? generateFirestoreId(firestoreDb, COLLECTIONS.MANUFACTURING_ORDERS)
        : 'mo-' + Date.now();

    const newMO: ManufacturingOrder = {
      id: newId,
      poId: resolvedPoId,
      orderId: resolvedPoId,
      orderCode: moData.orderCode || parentOrder?.orderCode || '',
      moCode: generated.moCode,
      factory,
      productLineCode,
      productLine: productLineCode,
      moType,
      type: moType,
      yearMonth: generated.yearMonth,
      sequenceNumber: generated.sequenceNumber,
      defectReason: moType === 'F' ? defectReason : undefined,
      reason: moType === 'F' ? defectReason : undefined,
      responsibleFactory: moType === 'F' ? moData.responsibleFactory : undefined,
      productPartName: moData.productPartName || 'Gia công chi tiết',
      quantity: Number(moData.quantity) || 1,
      unit: moData.unit || 'Chi tiết',
      startDate,
      targetEndDate: moData.targetEndDate || now.split('T')[0],
      progressPercent: 0,
      preparationProgress: {
        technicalDocsProgress: clampProgressValue(moData.preparationProgress?.technicalDocsProgress),
        materialFeedbackProgress: clampProgressValue(moData.preparationProgress?.materialFeedbackProgress),
      },
      executionProgress: {
        materialArrivalProgress: clampProgressValue(moData.executionProgress?.materialArrivalProgress),
        productionStartProgress: clampProgressValue(moData.executionProgress?.productionStartProgress),
        productionProgress: clampProgressValue(moData.executionProgress?.productionProgress),
      },
      overallProgress: 0,
      status: moData.status || 'CHUA_BAT_DAU',
      leadEngineer: moData.leadEngineer || 'Kỹ sư phân xưởng',
      workstation: moData.workstation || '',
      notes: moData.notes || '',
      createdAt: now,
      updatedAt: now,
    };

    const nextMOs = [newMO, ...manufacturingOrders];

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.MANUFACTURING_ORDERS, newMO);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu lệnh sản xuất';
        setError(`Không thể lưu Lệnh sản xuất lên Firestore: ${msg}`);
        throw err;
      }
    } else {
      setManufacturingOrders(() => {
        persistLocal('mo', nextMOs);
        return nextMOs;
      });
    }

    // Chỉ tính tiến độ PO từ các LSX loại L (Hàng loạt)
    if (newMO.moType === 'L') {
      await syncPOProgressFromMOs(resolvedPoId, nextMOs);
    }

    await addAuditLog(
      resolvedPoId,
      `Phát hành Lệnh sản xuất ${newMO.moCode} (Loại ${newMO.moType}) cho nhà máy ${newMO.factory}`
    );

    return newMO;
  };

  const updateManufacturingOrder = async (id: string, updates: Partial<ManufacturingOrder>) => {
    const existing = manufacturingOrders.find((m) => m.id === id);
    if (!existing) return;

    const normalizedUpdates: Partial<ManufacturingOrder> = { ...updates };
    if (normalizedUpdates.status === 'HOAN_THANH' && normalizedUpdates.progressPercent === undefined) {
      normalizedUpdates.progressPercent = 100;
    } else if (normalizedUpdates.status === 'CHUA_BAT_DAU' && normalizedUpdates.progressPercent === undefined) {
      normalizedUpdates.progressPercent = 0;
    }
    if (
      normalizedUpdates.status === 'HOAN_THANH' &&
      existing.status !== 'HOAN_THANH' &&
      !normalizedUpdates.actualEndDate
    ) {
      normalizedUpdates.actualEndDate = getTodayISO();
    }

    const nextMOs = manufacturingOrders.map((m) =>
      m.id === id ? { ...m, ...normalizedUpdates, updatedAt: new Date().toISOString() } : m
    );

    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(
          firestoreDb,
          COLLECTIONS.MANUFACTURING_ORDERS,
          id,
          normalizedUpdates as Record<string, unknown>
        );
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi cập nhật LSX';
        setError(`Không thể cập nhật Lệnh sản xuất trên Firestore: ${msg}`);
        return;
      }
    } else {
      setManufacturingOrders(() => {
        persistLocal('mo', nextMOs);
        return nextMOs;
      });
    }

    // Đồng bộ tiến độ PO cha nếu LSX là loại L (hoặc vừa chuyển sang/từ loại L)
    const poId = existing.poId || existing.orderId;
    if (poId && (existing.moType === 'L' || normalizedUpdates.moType === 'L')) {
      await syncPOProgressFromMOs(poId, nextMOs);
    }

    if (normalizedUpdates.status && normalizedUpdates.status !== existing.status) {
      await addAuditLog(
        poId,
        `Cập nhật trạng thái LSX ${existing.moCode}`,
        'status',
        existing.status,
        normalizedUpdates.status
      );
    }
  };

  const updateMODetailedProgress = async (
    moId: string,
    updates: {
      milestoneKey?: MOMilestoneKey;
      note?: string;
      preparationProgress?: Partial<MOPreparationProgress>;
      executionProgress?: Partial<MOExecutionProgress>;
    }
  ): Promise<{ success: boolean; error?: string }> => {
    const existing = manufacturingOrders.find((m) => m.id === moId);
    if (!existing) {
      return { success: false, error: 'Không tìm thấy Lệnh sản xuất.' };
    }

    const perms = getMOProgressPermissions(existing, internalOrders, userProfile);
    if (perms.roleDeniedReason) {
      return { success: false, error: perms.roleDeniedReason };
    }

    if (updates.note !== undefined && updates.note.length > 500) {
      return { success: false, error: 'Ghi chú cho mốc tiến độ không được vượt quá 500 ký tự.' };
    }

    const currentSnapshot = getMOProgressSnapshot(existing);
    const nextPrep: MOPreparationProgress = {
      technicalDocsProgress:
        updates.preparationProgress?.technicalDocsProgress !== undefined
          ? clampProgressValue(updates.preparationProgress.technicalDocsProgress)
          : currentSnapshot.preparationProgress.technicalDocsProgress,
      materialFeedbackProgress:
        updates.preparationProgress?.materialFeedbackProgress !== undefined
          ? clampProgressValue(updates.preparationProgress.materialFeedbackProgress)
          : currentSnapshot.preparationProgress.materialFeedbackProgress,
    };

    const isPrepComplete =
      nextPrep.technicalDocsProgress >= 100 && nextPrep.materialFeedbackProgress >= 100;

    const hasExecUpdate =
      updates.executionProgress !== undefined &&
      Object.values(updates.executionProgress).some((v) => v !== undefined);

    if (hasExecUpdate && !isPrepComplete) {
      return {
        success: false,
        error:
          'Chỉ cho phép cập nhật Tiến độ thực hiện khi Tiến độ chuẩn bị (Hồ sơ sản xuất & Phản hồi vật tư) đạt 100%.',
      };
    }

    const nextExec: MOExecutionProgress = {
      materialArrivalProgress:
        updates.executionProgress?.materialArrivalProgress !== undefined
          ? clampProgressValue(updates.executionProgress.materialArrivalProgress)
          : currentSnapshot.executionProgress.materialArrivalProgress,
      productionStartProgress:
        updates.executionProgress?.productionStartProgress !== undefined
          ? clampProgressValue(updates.executionProgress.productionStartProgress)
          : currentSnapshot.executionProgress.productionStartProgress,
      productionProgress:
        updates.executionProgress?.productionProgress !== undefined
          ? clampProgressValue(updates.executionProgress.productionProgress)
          : currentSnapshot.executionProgress.productionProgress,
    };

    const nextOverall = calculateOverallMOProgress(nextPrep, nextExec);
    const roundedOverall = Math.round(nextOverall);

    let nextStatus = existing.status;
    if (isPrepComplete && nextExec.productionProgress >= 100) {
      nextStatus = 'HOAN_THANH';
    } else if (nextExec.productionStartProgress > 0 || nextExec.productionProgress > 0) {
      if (existing.status === 'CHUA_BAT_DAU' || existing.status === 'HOAN_THANH') {
        nextStatus = 'DANG_GIAO_CONG';
      }
    } else if (existing.status === 'HOAN_THANH' && roundedOverall < 100) {
      nextStatus = 'CHUA_BAT_DAU';
    }

    // Xác định mốc đang cập nhật để lưu note + lịch sử cập nhật chi tiết
    const resolvedMilestoneKey: MOMilestoneKey =
      updates.milestoneKey ||
      (updates.preparationProgress?.technicalDocsProgress !== undefined
        ? 'technicalDocsProgress'
        : updates.preparationProgress?.materialFeedbackProgress !== undefined
        ? 'materialFeedbackProgress'
        : updates.executionProgress?.materialArrivalProgress !== undefined
        ? 'materialArrivalProgress'
        : updates.executionProgress?.productionStartProgress !== undefined
        ? 'productionStartProgress'
        : 'productionProgress');

    const getOldVal = (key: MOMilestoneKey): number => {
      if (key === 'technicalDocsProgress') return currentSnapshot.preparationProgress.technicalDocsProgress;
      if (key === 'materialFeedbackProgress') return currentSnapshot.preparationProgress.materialFeedbackProgress;
      if (key === 'materialArrivalProgress') return currentSnapshot.executionProgress.materialArrivalProgress;
      if (key === 'productionStartProgress') return currentSnapshot.executionProgress.productionStartProgress;
      return currentSnapshot.executionProgress.productionProgress;
    };

    const getNewVal = (key: MOMilestoneKey): number => {
      if (key === 'technicalDocsProgress') return nextPrep.technicalDocsProgress;
      if (key === 'materialFeedbackProgress') return nextPrep.materialFeedbackProgress;
      if (key === 'materialArrivalProgress') return nextExec.materialArrivalProgress;
      if (key === 'productionStartProgress') return nextExec.productionStartProgress;
      return nextExec.productionProgress;
    };

    const oldMilestoneVal = getOldVal(resolvedMilestoneKey);
    const newMilestoneVal = getNewVal(resolvedMilestoneKey);
    const cleanNote = updates.note !== undefined ? updates.note.trim().slice(0, 500) : undefined;

    const existingDetails = existing.milestoneDetails || {};
    const prevMeta: MOMilestoneMeta = existingDetails[resolvedMilestoneKey] || {};
    const nextMilestoneDetails: Partial<Record<MOMilestoneKey, MOMilestoneMeta>> = {
      ...existingDetails,
      [resolvedMilestoneKey]: {
        ...prevMeta,
        note: cleanNote !== undefined ? cleanNote : prevMeta.note,
      },
    };

    const now = new Date().toISOString();
    const historyEntry: MOProgressHistoryEntry = {
      id: `mph-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
      milestoneKey: resolvedMilestoneKey,
      milestoneLabel: MO_MILESTONE_LABELS[resolvedMilestoneKey],
      oldValue: oldMilestoneVal,
      newValue: newMilestoneVal,
      note: cleanNote !== undefined ? cleanNote : prevMeta.note,
      actionType: 'PROGRESS_UPDATE',
      updatedByUid: currentUser?.uid || 'local-user',
      updatedByName: currentUser?.displayName || currentUser?.email || 'Người dùng',
      updatedByRole: userProfile?.role || currentRole,
      updatedAt: now,
    };

    const nextHistory = [historyEntry, ...(existing.progressHistory || [])];

    const normalizedUpdates: Partial<ManufacturingOrder> = {
      preparationProgress: nextPrep,
      executionProgress: nextExec,
      milestoneDetails: nextMilestoneDetails,
      progressHistory: nextHistory,
      overallProgress: nextOverall,
      progressPercent: roundedOverall,
      status: nextStatus,
    };
    if (nextStatus === 'HOAN_THANH' && existing.status !== 'HOAN_THANH') {
      normalizedUpdates.actualEndDate = getTodayISO();
    }

    const nextMOs = manufacturingOrders.map((m) =>
      m.id === moId ? { ...m, ...normalizedUpdates, updatedAt: now } : m
    );

    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(
          firestoreDb,
          COLLECTIONS.MANUFACTURING_ORDERS,
          moId,
          normalizedUpdates as Record<string, unknown>
        );
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi cập nhật tiến độ LSX';
        setError(`Không thể lưu tiến độ chi tiết LSX lên Firestore: ${msg}`);
        return { success: false, error: msg };
      }
    } else {
      setManufacturingOrders(() => {
        persistLocal('mo', nextMOs);
        return nextMOs;
      });
    }

    const poId = existing.poId || existing.orderId;
    if (poId && existing.moType === 'L') {
      await syncPOProgressFromMOs(poId, nextMOs);
    }

    await addAuditLog(
      poId,
      `Cập nhật ${MO_MILESTONE_LABELS[resolvedMilestoneKey]} LSX ${existing.moCode}${
        cleanNote ? ` (Ghi chú: ${cleanNote})` : ''
      }`,
      resolvedMilestoneKey,
      `${oldMilestoneVal}%`,
      `${newMilestoneVal}%`
    );

    return { success: true };
  };

  const canEditSpecificMilestone = (
    mo: ManufacturingOrder,
    milestoneKey: MOMilestoneKey
  ): { allowed: boolean; reason?: string } => {
    const perms = getMOProgressPermissions(mo, internalOrders, userProfile);
    if (milestoneKey === 'technicalDocsProgress') {
      return perms.canEditTechDocs
        ? { allowed: true }
        : { allowed: false, reason: perms.roleDeniedReason || 'Không có quyền cập nhật mốc này.' };
    }
    if (milestoneKey === 'materialFeedbackProgress') {
      return perms.canEditMaterialFeedback
        ? { allowed: true }
        : { allowed: false, reason: perms.roleDeniedReason || 'Không có quyền cập nhật mốc này.' };
    }
    return perms.canEditExecution
      ? { allowed: true }
      : { allowed: false, reason: perms.executionBlockedReason || 'Chưa đủ điều kiện cập nhật mốc thực hiện.' };
  };

  const readFileAsDataUrl = (file: File): Promise<string> =>
    new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(typeof reader.result === 'string' ? reader.result : '');
      reader.onerror = () => reject(new Error('Không thể đọc tệp đính kèm.'));
      reader.readAsDataURL(file);
    });

  const uploadMOMilestoneAttachment = async (
    moId: string,
    milestoneKey: MOMilestoneKey,
    file: File,
    note?: string
  ): Promise<{ success: boolean; error?: string; attachment?: MOAttachment }> => {
    const existing = manufacturingOrders.find((m) => m.id === moId);
    if (!existing) {
      return { success: false, error: 'Không tìm thấy Lệnh sản xuất.' };
    }

    const permCheck = canEditSpecificMilestone(existing, milestoneKey);
    if (!permCheck.allowed) {
      return { success: false, error: permCheck.reason || 'Bạn không có quyền đính kèm file cho mốc này.' };
    }

    const allowedExtensions = ['.pdf', '.xls', '.xlsx', '.csv', '.png', '.jpg', '.jpeg', '.webp', '.gif'];
    const lowerName = file.name.toLowerCase();
    const isValidExt = allowedExtensions.some((ext) => lowerName.endsWith(ext));
    if (!isValidExt) {
      return {
        success: false,
        error: 'Chỉ hỗ trợ đính kèm file PDF, Excel (.xls, .xlsx, .csv) hoặc hình ảnh (.png, .jpg, .webp).',
      };
    }

    if (file.size > 15 * 1024 * 1024) {
      return { success: false, error: 'Kích thước file tối đa là 15MB.' };
    }

    const now = new Date().toISOString();
    const safeName = file.name.replace(/[^a-zA-Z0-9._-]/g, '_');
    const storagePath = `mo-progress/${moId}/${milestoneKey}/${Date.now()}_${safeName}`;
    let fileUrl = '';

    const { storage } = getFirebaseServices();
    if (storage && firestoreDb && isFirebaseActive) {
      try {
        const storageRef = ref(storage, storagePath);
        await uploadBytes(storageRef, file, { contentType: file.type || undefined });
        fileUrl = await getDownloadURL(storageRef);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi tải file lên Firebase Storage';
        setError(`Không thể upload file lên Firebase Storage: ${msg}`);
        return { success: false, error: msg };
      }
    } else {
      try {
        fileUrl = file.size <= 1.5 * 1024 * 1024 ? await readFileAsDataUrl(file) : URL.createObjectURL(file);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi đọc file đính kèm';
        return { success: false, error: msg };
      }
    }

    const attachment: MOAttachment = {
      id: `att-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
      fileName: file.name,
      url: fileUrl,
      storagePath: storage && isFirebaseActive ? storagePath : undefined,
      fileType: file.type || undefined,
      fileSize: file.size,
      uploadedByUid: currentUser?.uid || 'local-user',
      uploadedByName: currentUser?.displayName || currentUser?.email || 'Người dùng',
      uploadedAt: now,
    };

    const existingDetails = existing.milestoneDetails || {};
    const prevMeta: MOMilestoneMeta = existingDetails[milestoneKey] || {};
    const cleanNote = note !== undefined ? note.trim().slice(0, 500) : prevMeta.note;

    const nextMilestoneDetails: Partial<Record<MOMilestoneKey, MOMilestoneMeta>> = {
      ...existingDetails,
      [milestoneKey]: {
        note: cleanNote,
        attachments: [attachment, ...(prevMeta.attachments || [])],
      },
    };

    const snapshot = getMOProgressSnapshot(existing);
    const currentVal =
      milestoneKey === 'technicalDocsProgress'
        ? snapshot.preparationProgress.technicalDocsProgress
        : milestoneKey === 'materialFeedbackProgress'
        ? snapshot.preparationProgress.materialFeedbackProgress
        : milestoneKey === 'materialArrivalProgress'
        ? snapshot.executionProgress.materialArrivalProgress
        : milestoneKey === 'productionStartProgress'
        ? snapshot.executionProgress.productionStartProgress
        : snapshot.executionProgress.productionProgress;

    const historyEntry: MOProgressHistoryEntry = {
      id: `mph-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
      milestoneKey,
      milestoneLabel: MO_MILESTONE_LABELS[milestoneKey],
      oldValue: currentVal,
      newValue: currentVal,
      note: cleanNote,
      actionType: 'ATTACHMENT_ADDED',
      attachmentName: file.name,
      updatedByUid: currentUser?.uid || 'local-user',
      updatedByName: currentUser?.displayName || currentUser?.email || 'Người dùng',
      updatedByRole: userProfile?.role || currentRole,
      updatedAt: now,
    };

    const nextHistory = [historyEntry, ...(existing.progressHistory || [])];
    const updatesPayload: Partial<ManufacturingOrder> = {
      milestoneDetails: nextMilestoneDetails,
      progressHistory: nextHistory,
    };

    const nextMOs = manufacturingOrders.map((m) =>
      m.id === moId ? { ...m, ...updatesPayload, updatedAt: now } : m
    );

    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(
          firestoreDb,
          COLLECTIONS.MANUFACTURING_ORDERS,
          moId,
          updatesPayload as Record<string, unknown>
        );
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu thông tin file lên Firestore';
        setError(`Không thể lưu thông tin đính kèm lên Firestore: ${msg}`);
        return { success: false, error: msg };
      }
    } else {
      setManufacturingOrders(() => {
        persistLocal('mo', nextMOs);
        return nextMOs;
      });
    }

    const poId = existing.poId || existing.orderId;
    await addAuditLog(
      poId,
      `Đính kèm file "${file.name}" vào ${MO_MILESTONE_LABELS[milestoneKey]} (${existing.moCode})`,
      milestoneKey,
      '',
      file.name
    );

    return { success: true, attachment };
  };

  const removeMOMilestoneAttachment = async (
    moId: string,
    milestoneKey: MOMilestoneKey,
    attachmentId: string
  ): Promise<{ success: boolean; error?: string }> => {
    const existing = manufacturingOrders.find((m) => m.id === moId);
    if (!existing) {
      return { success: false, error: 'Không tìm thấy Lệnh sản xuất.' };
    }

    const permCheck = canEditSpecificMilestone(existing, milestoneKey);
    if (!permCheck.allowed) {
      return { success: false, error: permCheck.reason || 'Bạn không có quyền xóa file đính kèm ở mốc này.' };
    }

    const existingDetails = existing.milestoneDetails || {};
    const prevMeta: MOMilestoneMeta = existingDetails[milestoneKey] || {};
    const targetAtt = (prevMeta.attachments || []).find((a) => a.id === attachmentId);
    if (!targetAtt) {
      return { success: false, error: 'Không tìm thấy file đính kèm.' };
    }

    const { storage } = getFirebaseServices();
    if (storage && targetAtt.storagePath && isFirebaseActive) {
      try {
        await deleteObject(ref(storage, targetAtt.storagePath));
      } catch (err) {
        console.warn('Không thể xóa file khỏi Firebase Storage (tiếp tục xóa metadata):', err);
      }
    }

    const now = new Date().toISOString();
    const nextMilestoneDetails: Partial<Record<MOMilestoneKey, MOMilestoneMeta>> = {
      ...existingDetails,
      [milestoneKey]: {
        ...prevMeta,
        attachments: (prevMeta.attachments || []).filter((a) => a.id !== attachmentId),
      },
    };

    const snapshot = getMOProgressSnapshot(existing);
    const currentVal =
      milestoneKey === 'technicalDocsProgress'
        ? snapshot.preparationProgress.technicalDocsProgress
        : milestoneKey === 'materialFeedbackProgress'
        ? snapshot.preparationProgress.materialFeedbackProgress
        : milestoneKey === 'materialArrivalProgress'
        ? snapshot.executionProgress.materialArrivalProgress
        : milestoneKey === 'productionStartProgress'
        ? snapshot.executionProgress.productionStartProgress
        : snapshot.executionProgress.productionProgress;

    const historyEntry: MOProgressHistoryEntry = {
      id: `mph-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
      milestoneKey,
      milestoneLabel: MO_MILESTONE_LABELS[milestoneKey],
      oldValue: currentVal,
      newValue: currentVal,
      note: prevMeta.note,
      actionType: 'ATTACHMENT_REMOVED',
      attachmentName: targetAtt.fileName,
      updatedByUid: currentUser?.uid || 'local-user',
      updatedByName: currentUser?.displayName || currentUser?.email || 'Người dùng',
      updatedByRole: userProfile?.role || currentRole,
      updatedAt: now,
    };

    const nextHistory = [historyEntry, ...(existing.progressHistory || [])];
    const updatesPayload: Partial<ManufacturingOrder> = {
      milestoneDetails: nextMilestoneDetails,
      progressHistory: nextHistory,
    };

    const nextMOs = manufacturingOrders.map((m) =>
      m.id === moId ? { ...m, ...updatesPayload, updatedAt: now } : m
    );

    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(
          firestoreDb,
          COLLECTIONS.MANUFACTURING_ORDERS,
          moId,
          updatesPayload as Record<string, unknown>
        );
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi xóa file đính kèm trên Firestore';
        setError(`Không thể cập nhật thông tin đính kèm trên Firestore: ${msg}`);
        return { success: false, error: msg };
      }
    } else {
      setManufacturingOrders(() => {
        persistLocal('mo', nextMOs);
        return nextMOs;
      });
    }

    return { success: true };
  };

  const deleteManufacturingOrder = async (id: string) => {
    const existing = manufacturingOrders.find((m) => m.id === id);
    const nextMOs = manufacturingOrders.filter((m) => m.id !== id);

    if (firestoreDb && isFirebaseActive) {
      try {
        await deleteFirestoreDocument(firestoreDb, COLLECTIONS.MANUFACTURING_ORDERS, id);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi xóa LSX';
        setError(`Không thể xóa Lệnh sản xuất trên Firestore: ${msg}`);
        return;
      }
    } else {
      setManufacturingOrders(() => {
        persistLocal('mo', nextMOs);
        return nextMOs;
      });
    }

    if (existing && existing.moType === 'L') {
      const poId = existing.poId || existing.orderId;
      await syncPOProgressFromMOs(poId, nextMOs);
    }
  };

  // ==================== MO ADJUSTMENT APPROVAL WORKFLOW ====================
  const MO_ADJ_FIELD_LABELS: Record<keyof MOAdjustmentChanges, string> = {
    quantity: 'Số lượng',
    startDate: 'Ngày bắt đầu',
    targetEndDate: 'Hạn hoàn thành',
    productPartName: 'Chi tiết / Kết cấu',
    workstation: 'Xưởng / Chuyền',
    leadEngineer: 'Kỹ sư phụ trách',
    notes: 'Ghi chú',
  };

  const formatMOChangesSummary = (
    before: MOAdjustmentChanges,
    proposed: MOAdjustmentChanges
  ): string => {
    const parts: string[] = [];
    (Object.keys(proposed) as Array<keyof MOAdjustmentChanges>).forEach((key) => {
      if (proposed[key] !== undefined && proposed[key] !== before[key]) {
        parts.push(`${MO_ADJ_FIELD_LABELS[key]}: "${before[key] ?? ''}" → "${proposed[key]}"`);
      }
    });
    return parts.join('; ');
  };

  const requestMOAdjustment = async (
    moId: string,
    proposedChanges: MOAdjustmentChanges,
    reason: string
  ): Promise<{ success: boolean; error?: string; data?: MOAdjustmentRequest }> => {
    const targetMO = manufacturingOrders.find((m) => m.id === moId);
    if (!targetMO) {
      return { success: false, error: 'Không tìm thấy Lệnh sản xuất cần điều chỉnh.' };
    }

    const cleanReason = reason.trim();
    if (!cleanReason) {
      return { success: false, error: 'Vui lòng nhập lý do yêu cầu điều chỉnh LSX.' };
    }

    const beforeSnapshot: MOAdjustmentChanges = {
      quantity: targetMO.quantity,
      startDate: targetMO.startDate,
      targetEndDate: targetMO.targetEndDate,
      productPartName: targetMO.productPartName,
      workstation: targetMO.workstation || '',
      leadEngineer: targetMO.leadEngineer,
      notes: targetMO.notes || '',
    };

    const filteredProposed: MOAdjustmentChanges = {};
    (Object.keys(proposedChanges) as Array<keyof MOAdjustmentChanges>).forEach((key) => {
      const nextVal = proposedChanges[key];
      if (nextVal !== undefined && nextVal !== beforeSnapshot[key]) {
        (filteredProposed as Record<string, unknown>)[key] = nextVal;
      }
    });

    if (Object.keys(filteredProposed).length === 0) {
      return { success: false, error: 'Vui lòng thay đổi ít nhất một thông tin của LSX trước khi gửi yêu cầu.' };
    }

    const now = new Date().toISOString();
    const newId =
      firestoreDb && isFirebaseActive
        ? generateFirestoreId(firestoreDb, COLLECTIONS.MO_ADJUSTMENTS)
        : `mo-adj-${Date.now()}`;

    const newReq: MOAdjustmentRequest = {
      id: newId,
      moId: targetMO.id,
      moCode: targetMO.moCode,
      poId: targetMO.poId || targetMO.orderId,
      orderCode: targetMO.orderCode,
      factory: targetMO.factory,
      status: 'CHO_DUYET',
      reason: cleanReason,
      beforeSnapshot,
      proposedChanges: filteredProposed,
      requestedByUid: currentUser?.uid || 'local-user',
      requestedByName: currentUser?.displayName || currentUser?.email || 'Chuyên viên',
      requestedByRole: userProfile?.role || currentRole,
      requestedAt: now,
      createdAt: now,
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.MO_ADJUSTMENTS, newReq);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi gửi yêu cầu điều chỉnh LSX';
        setError(`Không thể gửi yêu cầu điều chỉnh LSX lên Firestore: ${msg}`);
        return { success: false, error: msg };
      }
    } else {
      setMoAdjustments((prev) => {
        const updated = [newReq, ...prev];
        persistLocal('mo_adjustments', updated);
        return updated;
      });
    }

    const summary = formatMOChangesSummary(beforeSnapshot, filteredProposed);
    await addAuditLog(
      newReq.poId,
      `Gửi yêu cầu điều chỉnh LSX ${targetMO.moCode}`,
      'moAdjustmentRequests',
      cleanReason,
      summary
    );

    return { success: true, data: newReq };
  };

  const approveMOAdjustment = async (
    requestId: string,
    reviewNote?: string
  ): Promise<{ success: boolean; error?: string }> => {
    const canApprove =
      userProfile?.role === 'ADMIN' ||
      userProfile?.role === 'KE_HOACH_KHOI' ||
      (!userProfile && currentRole === 'KE_HOACH_KHOI');
    if (!canApprove) {
      return {
        success: false,
        error: 'Chỉ quản lý có quyền ADMIN hoặc KE_HOACH_KHOI mới được phê duyệt điều chỉnh LSX.',
      };
    }

    const req = moAdjustments.find((r) => r.id === requestId);
    if (!req) {
      return { success: false, error: 'Không tìm thấy yêu cầu điều chỉnh.' };
    }
    if (req.status !== 'CHO_DUYET') {
      return { success: false, error: 'Yêu cầu này đã được xử lý trước đó.' };
    }

    const targetMO = manufacturingOrders.find((m) => m.id === req.moId);
    if (!targetMO) {
      return { success: false, error: 'Không tìm thấy LSX gốc để áp dụng điều chỉnh.' };
    }

    // Áp dụng các thay đổi vào LSX gốc
    await updateManufacturingOrder(targetMO.id, {
      ...req.proposedChanges,
    });

    const now = new Date().toISOString();
    const reviewerUpdates: Partial<MOAdjustmentRequest> = {
      status: 'DA_DUYET',
      reviewedByUid: currentUser?.uid || 'local-manager',
      reviewedByName: currentUser?.displayName || currentUser?.email || 'Quản lý',
      reviewedByRole: userProfile?.role || currentRole,
      reviewedAt: now,
      reviewNote: reviewNote?.trim() || 'Đã phê duyệt áp dụng điều chỉnh',
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(
          firestoreDb,
          COLLECTIONS.MO_ADJUSTMENTS,
          requestId,
          reviewerUpdates as Record<string, unknown>
        );
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi cập nhật trạng thái duyệt';
        setError(`Không thể lưu trạng thái phê duyệt trên Firestore: ${msg}`);
        return { success: false, error: msg };
      }
    } else {
      setMoAdjustments((prev) => {
        const updated = prev.map((r) => (r.id === requestId ? { ...r, ...reviewerUpdates } : r));
        persistLocal('mo_adjustments', updated);
        return updated;
      });
    }

    const summary = formatMOChangesSummary(req.beforeSnapshot, req.proposedChanges);
    await addAuditLog(
      req.poId,
      `Phê duyệt điều chỉnh LSX ${req.moCode} (Đề xuất bởi ${req.requestedByName})`,
      'moAdjustmentRequests',
      req.reason,
      summary
    );

    return { success: true };
  };

  const rejectMOAdjustment = async (
    requestId: string,
    reviewNote: string
  ): Promise<{ success: boolean; error?: string }> => {
    const canApprove =
      userProfile?.role === 'ADMIN' ||
      userProfile?.role === 'KE_HOACH_KHOI' ||
      (!userProfile && currentRole === 'KE_HOACH_KHOI');
    if (!canApprove) {
      return {
        success: false,
        error: 'Chỉ quản lý có quyền ADMIN hoặc KE_HOACH_KHOI mới được từ chối yêu cầu điều chỉnh LSX.',
      };
    }

    const req = moAdjustments.find((r) => r.id === requestId);
    if (!req) {
      return { success: false, error: 'Không tìm thấy yêu cầu điều chỉnh.' };
    }
    if (req.status !== 'CHO_DUYET') {
      return { success: false, error: 'Yêu cầu này đã được xử lý trước đó.' };
    }

    const cleanNote = reviewNote.trim() || 'Từ chối điều chỉnh';
    const now = new Date().toISOString();
    const reviewerUpdates: Partial<MOAdjustmentRequest> = {
      status: 'TU_CHOI',
      reviewedByUid: currentUser?.uid || 'local-manager',
      reviewedByName: currentUser?.displayName || currentUser?.email || 'Quản lý',
      reviewedByRole: userProfile?.role || currentRole,
      reviewedAt: now,
      reviewNote: cleanNote,
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(
          firestoreDb,
          COLLECTIONS.MO_ADJUSTMENTS,
          requestId,
          reviewerUpdates as Record<string, unknown>
        );
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi từ chối yêu cầu điều chỉnh';
        setError(`Không thể lưu trạng thái từ chối trên Firestore: ${msg}`);
        return { success: false, error: msg };
      }
    } else {
      setMoAdjustments((prev) => {
        const updated = prev.map((r) => (r.id === requestId ? { ...r, ...reviewerUpdates } : r));
        persistLocal('mo_adjustments', updated);
        return updated;
      });
    }

    await addAuditLog(
      req.poId,
      `Từ chối điều chỉnh LSX ${req.moCode} (Đề xuất bởi ${req.requestedByName})`,
      'moAdjustmentRequests',
      req.reason,
      cleanNote
    );

    return { success: true };
  };

  // ==================== ONE-TIME LEGACY MO CODE MIGRATION ====================
  const migrateLegacyMOCodes = async (
    planItems: MOMigrationPreviewItem[]
  ): Promise<{ success: boolean; error?: string; count?: number }> => {
    if (!canManageUsers && userProfile) {
      return {
        success: false,
        error: 'Chỉ quản trị viên (ADMIN) hoặc Kế hoạch Khối (KE_HOACH_KHOI) mới được thực hiện chuyển đổi.',
      };
    }

    if (moCodeMigrationRecord?.executed) {
      return {
        success: false,
        error: `Chức năng chuyển đổi mã LSX chỉ chạy một lần và đã được thực hiện vào ${new Date(
          moCodeMigrationRecord.executedAt
        ).toLocaleString('vi-VN')}.`,
      };
    }

    if (planItems.length === 0) {
      return { success: false, error: 'Không có LSX nào cần chuyển đổi sang định dạng mới.' };
    }

    const now = new Date().toISOString();
    const mapByMoId = new Map(planItems.map((item) => [item.moId, item]));
    const migrationRecord: SystemMigrationRecord = {
      id: 'mo-code-v2',
      executed: true,
      executedAt: now,
      executedByUid: currentUser?.uid || 'local-admin',
      executedByName: currentUser?.displayName || currentUser?.email || 'Quản trị viên',
      migratedCount: planItems.length,
      mappings: planItems.map((item) => ({
        moId: item.moId,
        oldMoCode: item.oldMoCode,
        newMoCode: item.newMoCode,
      })),
      createdAt: now,
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        const ops: Array<{ ref: ReturnType<typeof doc>; data: Record<string, unknown> }> = [];

        for (const item of planItems) {
          ops.push({
            ref: doc(firestoreDb, COLLECTIONS.MANUFACTURING_ORDERS, item.moId),
            data: sanitizeForFirestore({
              moCode: item.newMoCode,
              legacyMoCode: item.oldMoCode,
              factory: item.factory,
              productLineCode: item.productLineCode,
              productLine: item.productLineCode,
              yearMonth: item.yearMonth,
              sequenceNumber: item.sequenceNumber,
              moType: item.moType,
              type: item.moType,
              poId: item.poId,
              orderId: item.poId,
              updatedAt: now,
            }),
          });
        }

        // Đồng bộ moCode trên các IO và Yêu cầu điều chỉnh liên quan (giữ nguyên các trường khác)
        for (const io of internalOrders) {
          const matched = io.manufacturingOrderId ? mapByMoId.get(io.manufacturingOrderId) : undefined;
          if (matched) {
            ops.push({
              ref: doc(firestoreDb, COLLECTIONS.INTERNAL_ORDERS, io.id),
              data: sanitizeForFirestore({ moCode: matched.newMoCode, updatedAt: now }),
            });
          }
        }

        for (const adj of moAdjustments) {
          const matched = mapByMoId.get(adj.moId);
          if (matched) {
            ops.push({
              ref: doc(firestoreDb, COLLECTIONS.MO_ADJUSTMENTS, adj.id),
              data: sanitizeForFirestore({ moCode: matched.newMoCode, updatedAt: now }),
            });
          }
        }

        ops.push({
          ref: doc(firestoreDb, COLLECTIONS.SYSTEM_MIGRATIONS, 'mo-code-v2'),
          data: sanitizeForFirestore(migrationRecord as unknown as Record<string, unknown>),
        });

        for (let i = 0; i < ops.length; i += 450) {
          const batch = writeBatch(firestoreDb);
          const chunk = ops.slice(i, i + 450);
          chunk.forEach((op) => {
            if (op.ref.parent.id === COLLECTIONS.SYSTEM_MIGRATIONS) {
              batch.set(op.ref, op.data);
            } else {
              batch.update(op.ref, op.data);
            }
          });
          await batch.commit();
        }
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi ghi Firestore khi chuyển đổi mã LSX';
        setError(`Không thể hoàn tất chuyển đổi mã LSX trên Firestore: ${msg}`);
        return { success: false, error: msg };
      }
    } else {
      setManufacturingOrders((prev) => {
        const updated = prev.map((mo) => {
          const item = mapByMoId.get(mo.id);
          if (!item) return mo;
          return {
            ...mo,
            moCode: item.newMoCode,
            legacyMoCode: item.oldMoCode,
            factory: item.factory,
            productLineCode: item.productLineCode,
            productLine: item.productLineCode,
            yearMonth: item.yearMonth,
            sequenceNumber: item.sequenceNumber,
            moType: item.moType,
            type: item.moType,
            poId: item.poId,
            orderId: item.poId,
            updatedAt: now,
          };
        });
        persistLocal('mo', updated);
        return updated;
      });

      setInternalOrders((prev) => {
        const updated = prev.map((io) => {
          const matched = io.manufacturingOrderId ? mapByMoId.get(io.manufacturingOrderId) : undefined;
          return matched ? { ...io, moCode: matched.newMoCode, updatedAt: now } : io;
        });
        persistLocal('io', updated);
        return updated;
      });

      setMoAdjustments((prev) => {
        const updated = prev.map((adj) => {
          const matched = mapByMoId.get(adj.moId);
          return matched ? { ...adj, moCode: matched.newMoCode, updatedAt: now } : adj;
        });
        persistLocal('mo_adjustments', updated);
        return updated;
      });

      setMoCodeMigrationRecord(migrationRecord);
      persistLocal('mo_migration_v2', migrationRecord);
    }

    await addAuditLog(
      planItems[0]?.poId || 'SYSTEM',
      `Chuyển đổi ${planItems.length} mã LSX cũ sang quy tắc chuẩn mới`,
      'moCode',
      planItems.map((p) => p.oldMoCode).slice(0, 3).join(', '),
      planItems.map((p) => p.newMoCode).slice(0, 3).join(', ')
    );

    return { success: true, count: planItems.length };
  };

  // ==================== INTERNAL ORDERS (IO) ====================
  // QUY ĐỊNH NGHIÊM NGẶT: Bắt buộc phải liên kết với Đơn hàng khách (PO) hoặc Lệnh sản xuất (MO)
  const addInternalOrder = async (
    ioData: Partial<InternalOrder>
  ): Promise<{ success: boolean; error?: string; data?: InternalOrder }> => {
    let resolvedOrderId = ioData.customerOrderId || '';
    let resolvedOrderCode = ioData.customerOrderCode || '';

    // Nếu người dùng chọn MO mà chưa truyền customerOrderId, tự động suy ra PO cha từ MO
    if (!resolvedOrderId && ioData.manufacturingOrderId) {
      const parentMO = manufacturingOrders.find((m) => m.id === ioData.manufacturingOrderId);
      if (parentMO) {
        resolvedOrderId = parentMO.poId || parentMO.orderId;
        resolvedOrderCode = parentMO.orderCode;
      }
    }

    if (!resolvedOrderId && !ioData.manufacturingOrderId) {
      return {
        success: false,
        error:
          'Quy định nghiêm ngặt: Mọi Đơn hàng nội bộ bắt buộc phải liên kết với một Đơn hàng khách hàng gốc (PO) hoặc Lệnh sản xuất (MO)!',
      };
    }

    if (ioData.sourceFactory === ioData.targetFactory) {
      return {
        success: false,
        error: 'Nhà máy yêu cầu và Nhà máy thực hiện không được trùng nhau trong Đơn hàng nội bộ!',
      };
    }

    const now = new Date().toISOString();
    const newId = firestoreDb && isFirebaseActive
      ? generateFirestoreId(firestoreDb, COLLECTIONS.INTERNAL_ORDERS)
      : 'io-' + Date.now();

    const newIO: InternalOrder = {
      id: newId,
      ioCode: ioData.ioCode || `IO-${Date.now().toString().slice(-4)}`,
      sourceFactory: ioData.sourceFactory || 'TBCD',
      targetFactory: ioData.targetFactory || 'THCK',
      customerOrderId: resolvedOrderId,
      customerOrderCode: resolvedOrderCode,
      manufacturingOrderId: ioData.manufacturingOrderId,
      moCode: ioData.moCode,
      itemDescription: ioData.itemDescription || 'Chi tiết gia công nội bộ',
      quantity: Number(ioData.quantity) || 1,
      unit: ioData.unit || 'Bộ',
      requestDate: ioData.requestDate || now.split('T')[0],
      requiredDate: ioData.requiredDate || now.split('T')[0],
      committedDate: ioData.committedDate || ioData.requiredDate || now.split('T')[0],
      status: ioData.status || 'CHO_TIEP_NHAN',
      progressPercent: Number(ioData.progressPercent) || 0,
      urgencyLevel: ioData.urgencyLevel || 'BINH_THUONG',
      impactOnCustomerOrder: ioData.impactOnCustomerOrder || 'Gia công phối hợp trong chuỗi sản xuất',
      contactPerson: ioData.contactPerson || 'Cán bộ điều độ',
      invoiceStatus: 'CHUA_XUAT_HD',
      createdAt: now,
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.INTERNAL_ORDERS, newIO);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu đơn nội bộ';
        setError(`Không thể lưu Đơn hàng nội bộ lên Firestore: ${msg}`);
        return { success: false, error: `Lỗi Firestore: ${msg}` };
      }
    } else {
      setInternalOrders((prev) => {
        const updated = [newIO, ...prev];
        persistLocal('io', updated);
        return updated;
      });
    }

    if (newIO.customerOrderId) {
      await addAuditLog(
        newIO.customerOrderId,
        `Khởi tạo Đơn hàng nội bộ ${newIO.ioCode}: ${newIO.sourceFactory} yêu cầu ${newIO.targetFactory} gia công`
      );
    }

    return { success: true, data: newIO };
  };

  const updateInternalOrder = async (id: string, updates: Partial<InternalOrder>) => {
    const existing = internalOrders.find((i) => i.id === id);
    const normalizedUpdates: Partial<InternalOrder> = { ...updates };

    if (
      (normalizedUpdates.status === 'DA_GIAO_SANG_NM' || normalizedUpdates.status === 'NGHIEM_THU_DAT') &&
      normalizedUpdates.progressPercent === undefined
    ) {
      normalizedUpdates.progressPercent = 100;
      if (!existing?.actualDate && !normalizedUpdates.actualDate) {
        normalizedUpdates.actualDate = new Date().toISOString().split('T')[0];
      }
    }

    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(
          firestoreDb,
          COLLECTIONS.INTERNAL_ORDERS,
          id,
          normalizedUpdates as Record<string, unknown>
        );
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi cập nhật đơn nội bộ';
        setError(`Không thể cập nhật Đơn hàng nội bộ trên Firestore: ${msg}`);
        return;
      }
    } else {
      setInternalOrders((prev) => {
        const updated = prev.map((io) =>
          io.id === id ? { ...io, ...normalizedUpdates, updatedAt: new Date().toISOString() } : io
        );
        persistLocal('io', updated);
        return updated;
      });
    }

    if (existing && normalizedUpdates.status && normalizedUpdates.status !== existing.status) {
      await addAuditLog(
        existing.customerOrderId,
        `Đơn nội bộ ${existing.ioCode} chuyển trạng thái sang ${normalizedUpdates.status}`
      );
    }
  };

  /**
   * Nhà máy B xác nhận hoàn thành & giao hàng nội bộ cho Nhà máy A dựa trên IO
   */
  const deliverInternalOrder = async (id: string) => {
    const io = internalOrders.find((i) => i.id === id);
    if (!io) return;

    const today = new Date().toISOString().split('T')[0];
    await updateInternalOrder(id, {
      status: 'DA_GIAO_SANG_NM',
      progressPercent: 100,
      actualDate: io.actualDate || today,
    });

    await addAuditLog(
      io.customerOrderId,
      `Nhà máy ${io.targetFactory} hoàn thành & giao hàng IO ${io.ioCode} cho Nhà máy ${io.sourceFactory}`
    );
  };

  /**
   * Xuất hóa đơn nội bộ giữa Nhà máy B -> Nhà máy A dựa trên IO đã hoàn thành/giao hàng
   * (Tuyệt đối không dùng tiến độ LSX để xuất hóa đơn nội bộ)
   */
  const issueInternalInvoice = async (
    id: string,
    amount?: number
  ): Promise<{ success: boolean; error?: string }> => {
    const io = internalOrders.find((i) => i.id === id);
    if (!io) {
      return { success: false, error: 'Không tìm thấy Đơn hàng nội bộ.' };
    }

    const isCompletedOrDelivered =
      io.status === 'DA_GIAO_SANG_NM' || io.status === 'NGHIEM_THU_DAT' || io.progressPercent >= 100;

    if (!isCompletedOrDelivered) {
      return {
        success: false,
        error: 'Chỉ có thể xuất hóa đơn nội bộ sau khi Nhà máy thực hiện hoàn thành / giao hàng Đơn nội bộ (IO)!',
      };
    }

    const now = new Date();
    const ym = `${now.getFullYear()}${String(now.getMonth() + 1).padStart(2, '0')}`;
    const invoiceNumber = `HDNB-${ym}-${Date.now().toString().slice(-4)}`;
    const invoicedAt = now.toISOString().split('T')[0];

    await updateInternalOrder(id, {
      invoiceStatus: 'DA_XUAT_HD_NOI_BO',
      invoiceNumber,
      invoicedAt,
      invoicedAmount: amount !== undefined ? Number(amount) : io.invoicedAmount,
    });

    await addAuditLog(
      io.customerOrderId,
      `Xuất hóa đơn nội bộ ${invoiceNumber} từ ${io.targetFactory} cho ${io.sourceFactory} (theo IO ${io.ioCode})`
    );

    return { success: true };
  };

  const deleteInternalOrder = async (id: string) => {
    if (firestoreDb && isFirebaseActive) {
      try {
        await deleteFirestoreDocument(firestoreDb, COLLECTIONS.INTERNAL_ORDERS, id);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi xóa đơn nội bộ';
        setError(`Không thể xóa Đơn hàng nội bộ trên Firestore: ${msg}`);
      }
    } else {
      setInternalOrders((prev) => {
        const updated = prev.filter((i) => i.id !== id);
        persistLocal('io', updated);
        return updated;
      });
    }
  };

  // ==================== TECHNICAL DOCS ====================
  const addTechnicalDoc = async (docData: Partial<TechnicalDocument>) => {
    const now = new Date().toISOString();
    const newId = firestoreDb && isFirebaseActive
      ? generateFirestoreId(firestoreDb, COLLECTIONS.TECHNICAL_DOCS)
      : 'doc-' + Date.now();

    const newDoc: TechnicalDocument = {
      id: newId,
      orderId: docData.orderId || selectedOrderId || '',
      docCode: docData.docCode || `DWG-${Date.now().toString().slice(-4)}`,
      title: docData.title || 'Hồ sơ kỹ thuật',
      category: docData.category || 'BAN_VE',
      version: docData.version || 'v1.0',
      status: docData.status || 'CHO_DUYET',
      approver: docData.approver,
      approvedDate: docData.status === 'DA_PHE_DUYET' ? now.split('T')[0] : undefined,
      fileName: docData.fileName || 'tai_lieu_ky_thuat.pdf',
      changeLog: docData.changeLog || 'Tạo mới hồ sơ kỹ thuật',
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.TECHNICAL_DOCS, {
          ...newDoc,
          createdAt: now,
        } as TechnicalDocument & { createdAt: string });
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu tài liệu';
        setError(`Không thể lưu hồ sơ kỹ thuật lên Firestore: ${msg}`);
        return;
      }
    } else {
      setTechnicalDocs((prev) => {
        const updated = [newDoc, ...prev];
        persistLocal('docs', updated);
        return updated;
      });
    }

    if (newDoc.orderId) {
      await addAuditLog(newDoc.orderId, `Thêm tài liệu kỹ thuật ${newDoc.docCode} (phiên bản ${newDoc.version})`);
    }
  };

  const updateTechnicalDoc = async (id: string, updates: Partial<TechnicalDocument>) => {
    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(
          firestoreDb,
          COLLECTIONS.TECHNICAL_DOCS,
          id,
          updates as Record<string, unknown>
        );
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi cập nhật tài liệu';
        setError(`Không thể cập nhật hồ sơ kỹ thuật trên Firestore: ${msg}`);
      }
    } else {
      setTechnicalDocs((prev) => {
        const updated = prev.map((d) =>
          d.id === id ? { ...d, ...updates, updatedAt: new Date().toISOString() } : d
        );
        persistLocal('docs', updated);
        return updated;
      });
    }
  };

  // ==================== MATERIALS ====================
  const addMaterialItem = async (itemData: Partial<MaterialItem>) => {
    const now = new Date().toISOString();
    const req = Number(itemData.requiredQty) || 0;
    const avail = Number(itemData.availableStock) || 0;
    const arr = Number(itemData.arrivedQty) || 0;
    const short = Math.max(0, req - (avail + arr));
    const newId = firestoreDb && isFirebaseActive
      ? generateFirestoreId(firestoreDb, COLLECTIONS.MATERIALS)
      : 'mat-' + Date.now();

    const newItem: MaterialItem = {
      id: newId,
      orderId: itemData.orderId || selectedOrderId || '',
      materialCode: itemData.materialCode || `VT-${Date.now().toString().slice(-4)}`,
      materialName: itemData.materialName || 'Vật tư mới',
      specifications: itemData.specifications || '',
      unit: itemData.unit || 'Kg',
      requiredQty: req,
      availableStock: avail,
      requestedQty: Number(itemData.requestedQty) || 0,
      arrivedQty: arr,
      shortageQty: short,
      status: short > 0 ? (itemData.requestedQty ? 'CHO_HANG_VE' : 'CANH_BAO_THIEU') : 'DU_VAT_TU',
      supplier: itemData.supplier,
      expectedDate: itemData.expectedDate,
      createdAt: now,
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.MATERIALS, newItem);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu vật tư';
        setError(`Không thể lưu vật tư lên Firestore: ${msg}`);
        return;
      }
    } else {
      setMaterials((prev) => {
        const updated = [newItem, ...prev];
        persistLocal('mats', updated);
        return updated;
      });
    }

    if (newItem.orderId) {
      await addAuditLog(newItem.orderId, `Đăng ký danh mục vật tư: ${newItem.materialName} (${newItem.materialCode})`);
    }
  };

  const updateMaterialItem = async (id: string, updates: Partial<MaterialItem>) => {
    const existing = materials.find((m) => m.id === id);
    if (!existing) return;

    const merged = { ...existing, ...updates };
    merged.shortageQty = Math.max(0, merged.requiredQty - (merged.availableStock + merged.arrivedQty));
    if (merged.shortageQty === 0) {
      merged.status = 'DU_VAT_TU';
    } else if (merged.requestedQty >= merged.shortageQty) {
      merged.status = 'CHO_HANG_VE';
    } else {
      merged.status = 'CANH_BAO_THIEU';
    }
    merged.updatedAt = new Date().toISOString();

    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(firestoreDb, COLLECTIONS.MATERIALS, id, {
          ...updates,
          shortageQty: merged.shortageQty,
          status: merged.status,
        });
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi cập nhật vật tư';
        setError(`Không thể cập nhật vật tư trên Firestore: ${msg}`);
      }
    } else {
      setMaterials((prev) => {
        const updated = prev.map((m) => (m.id === id ? merged : m));
        persistLocal('mats', updated);
        return updated;
      });
    }
  };

  // ==================== MO MATERIAL FEEDBACK & WAREHOUSE THRESHOLDS ====================
  const syncMaterialFeedbackProgressForMO = async (
    moId: string,
    nextFeedbackList: MOMaterialFeedbackItem[]
  ) => {
    const moItems = nextFeedbackList.filter((f) => f.moId === moId);
    const percent = calculateMaterialFeedbackPercent(moItems);
    await updateMODetailedProgress(moId, {
      milestoneKey: 'materialFeedbackProgress',
      preparationProgress: { materialFeedbackProgress: percent },
      note: `Tự động đồng bộ từ ${moItems.length} dòng Phản hồi vật tư (${percent}%)`,
    });
  };

  const buildMaterialFeedbackPayload = (
    targetMO: ManufacturingOrder,
    itemData: Partial<MOMaterialFeedbackItem>,
    existing: MOMaterialFeedbackItem | undefined,
    now: string,
    idxOffset = 0
  ): MOMaterialFeedbackItem => {
    const id = existing
      ? existing.id
      : firestoreDb && isFirebaseActive
      ? generateFirestoreId(firestoreDb, COLLECTIONS.MATERIAL_FEEDBACKS)
      : `fb-${Date.now()}-${idxOffset}-${Math.random().toString(36).slice(2, 5)}`;

    return {
      id,
      moId: targetMO.id,
      moCode: targetMO.moCode,
      poId: targetMO.poId || targetMO.orderId,
      orderCode: targetMO.orderCode,
      materialCode: (itemData.materialCode ?? existing?.materialCode ?? '').trim(),
      materialName: (itemData.materialName ?? existing?.materialName ?? '').trim(),
      specification: (itemData.specification ?? existing?.specification ?? '').trim(),
      materialGrade: itemData.materialGrade ?? existing?.materialGrade ?? '',
      thickness: itemData.thickness !== undefined ? itemData.thickness : existing?.thickness ?? null,
      unit: (itemData.unit ?? existing?.unit ?? 'Tấm').trim(),
      requiredQty: Number(itemData.requiredQty ?? existing?.requiredQty ?? 1),
      status: itemData.status ?? existing?.status ?? 'THIEU',
      proposedSubstitute:
        itemData.proposedSubstitute !== undefined
          ? itemData.proposedSubstitute
          : existing?.proposedSubstitute,
      confirmationStatus:
        itemData.confirmationStatus ?? existing?.confirmationStatus ?? 'CHO_XAC_NHAN',
      confirmedBy: itemData.confirmedBy ?? existing?.confirmedBy,
      confirmedAt: itemData.confirmedAt ?? existing?.confirmedAt,
      confirmationNote: itemData.confirmationNote ?? existing?.confirmationNote,
      note: itemData.note ?? existing?.note ?? '',
      updatedByName: currentUser?.displayName || currentUser?.email || 'Người dùng',
      updatedAt: now,
      createdAt: existing?.createdAt || now,
    };
  };

  const saveMaterialFeedbackItem = async (
    itemData: Partial<MOMaterialFeedbackItem> & { moId: string }
  ): Promise<{ success: boolean; error?: string }> => {
    const targetMO = manufacturingOrders.find((m) => m.id === itemData.moId);
    if (!targetMO) {
      return { success: false, error: 'Không tìm thấy Lệnh sản xuất.' };
    }

    const perms = getMOProgressPermissions(targetMO, internalOrders, userProfile);
    if (!perms.canEditMaterialFeedback) {
      return {
        success: false,
        error: perms.roleDeniedReason || 'Bạn không có quyền cập nhật Phản hồi vật tư cho LSX này.',
      };
    }

    const now = new Date().toISOString();
    const existing = itemData.id ? materialFeedbacks.find((f) => f.id === itemData.id) : undefined;
    const payload = buildMaterialFeedbackPayload(targetMO, itemData, existing, now);

    const nextList = existing
      ? materialFeedbacks.map((f) => (f.id === payload.id ? payload : f))
      : [payload, ...materialFeedbacks];

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.MATERIAL_FEEDBACKS, payload);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu Phản hồi vật tư';
        setError(`Không thể lưu Phản hồi vật tư lên Firestore: ${msg}`);
        return { success: false, error: msg };
      }
    } else {
      setMaterialFeedbacks(() => {
        persistLocal('mo_material_feedbacks', nextList);
        return nextList;
      });
    }

    await syncMaterialFeedbackProgressForMO(targetMO.id, nextList);
    return { success: true };
  };

  const saveMaterialFeedbackBatch = async (
    moId: string,
    itemsToSave: Array<Partial<MOMaterialFeedbackItem>>
  ): Promise<{ success: boolean; savedCount: number; error?: string }> => {
    if (itemsToSave.length === 0) return { success: true, savedCount: 0 };

    const targetMO = manufacturingOrders.find((m) => m.id === moId);
    if (!targetMO) {
      return { success: false, savedCount: 0, error: 'Không tìm thấy Lệnh sản xuất.' };
    }

    const perms = getMOProgressPermissions(targetMO, internalOrders, userProfile);
    if (!perms.canEditMaterialFeedback) {
      return {
        success: false,
        savedCount: 0,
        error: perms.roleDeniedReason || 'Bạn không có quyền cập nhật Phản hồi vật tư cho LSX này.',
      };
    }

    const now = new Date().toISOString();
    let workingList = [...materialFeedbacks];
    const payloads: MOMaterialFeedbackItem[] = [];

    itemsToSave.forEach((itemData, idx) => {
      const codeUpper = (itemData.materialCode || '').trim().toUpperCase();
      const existing = workingList.find(
        (f) =>
          f.moId === moId &&
          ((itemData.id && f.id === itemData.id) ||
            (codeUpper && f.materialCode.trim().toUpperCase() === codeUpper))
      );

      const payload = buildMaterialFeedbackPayload(targetMO, itemData, existing, now, idx);
      payloads.push(payload);

      if (existing) {
        workingList = workingList.map((f) => (f.id === payload.id ? payload : f));
      } else {
        workingList = [payload, ...workingList];
      }
    });

    if (firestoreDb && isFirebaseActive) {
      try {
        await Promise.all(
          payloads.map((payload) => saveDocument(firestoreDb, COLLECTIONS.MATERIAL_FEEDBACKS, payload))
        );
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu danh sách BOM vào Firestore';
        setError(`Không thể lưu danh sách Phản hồi vật tư lên Firestore: ${msg}`);
        return { success: false, savedCount: 0, error: msg };
      }
    } else {
      setMaterialFeedbacks(() => {
        persistLocal('mo_material_feedbacks', workingList);
        return workingList;
      });
    }

    await syncMaterialFeedbackProgressForMO(targetMO.id, workingList);
    return { success: true, savedCount: payloads.length };
  };

  const deleteMaterialFeedbackItem = async (id: string) => {
    const existing = materialFeedbacks.find((f) => f.id === id);
    if (!existing) return;

    const nextList = materialFeedbacks.filter((f) => f.id !== id);
    if (firestoreDb && isFirebaseActive) {
      try {
        await deleteFirestoreDocument(firestoreDb, COLLECTIONS.MATERIAL_FEEDBACKS, id);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi xóa dòng phản hồi';
        setError(`Không thể xóa dòng Phản hồi vật tư trên Firestore: ${msg}`);
        return;
      }
    } else {
      setMaterialFeedbacks(() => {
        persistLocal('mo_material_feedbacks', nextList);
        return nextList;
      });
    }

    await syncMaterialFeedbackProgressForMO(existing.moId, nextList);
  };

  const importMaterialFeedbackConfirmations = async (
    moId: string,
    rows: ImportedConfirmationRow[]
  ): Promise<{ updatedCount: number }> => {
    const now = new Date().toISOString();
    let updatedCount = 0;

    const nextList = materialFeedbacks.map((item) => {
      if (item.moId !== moId) return item;
      const matched = rows.find(
        (r) =>
          (r.rowId && r.rowId === item.id) ||
          (r.materialCode && r.materialCode.toUpperCase() === item.materialCode.toUpperCase())
      );
      if (!matched) return item;
      updatedCount += 1;
      return {
        ...item,
        confirmationStatus: matched.confirmationStatus,
        confirmedBy: matched.confirmedBy || item.confirmedBy || 'Khách hàng / Kỹ thuật',
        confirmedAt: now,
        confirmationNote: matched.confirmationNote ?? item.confirmationNote,
        updatedByName: currentUser?.displayName || currentUser?.email || 'Import Excel',
        updatedAt: now,
      };
    });

    if (updatedCount > 0) {
      if (firestoreDb && isFirebaseActive) {
        const modifiedItems = nextList.filter(
          (item, idx) => item.moId === moId && item !== materialFeedbacks[idx]
        );
        for (const mod of modifiedItems) {
          await saveDocument(firestoreDb, COLLECTIONS.MATERIAL_FEEDBACKS, mod);
        }
      } else {
        setMaterialFeedbacks(() => {
          persistLocal('mo_material_feedbacks', nextList);
          return nextList;
        });
      }
      await syncMaterialFeedbackProgressForMO(moId, nextList);
    }

    return { updatedCount };
  };

  const updateWarehouseThresholds = async (updates: Partial<WarehouseThresholdConfig>) => {
    const now = new Date().toISOString();
    const nextConfig: WarehouseThresholdConfig = {
      id: 'thresholds',
      defaultMinQty:
        typeof updates.defaultMinQty === 'number'
          ? Math.max(0, updates.defaultMinQty)
          : warehouseThresholds.defaultMinQty,
      perMaterialMinQty: updates.perMaterialMinQty ?? warehouseThresholds.perMaterialMinQty,
      updatedBy: currentUser?.displayName || currentUser?.email || 'Người dùng',
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.WAREHOUSE_SETTINGS, nextConfig);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu ngưỡng tồn kho';
        setError(`Không thể lưu ngưỡng tồn kho lên Firestore: ${msg}`);
        return;
      }
    } else {
      setWarehouseThresholds(nextConfig);
      persistLocal('warehouse_thresholds', nextConfig);
    }
  };

  // ==================== BẢNG ÁNH XẠ CÔNG ĐOẠN ====================
  /** Lưu (thêm/sửa) một mã công đoạn. Chỉ ADMIN; ở Firestore còn được rules kiểm tra lại. */
  const saveProcessStage = async (stage: ProcessStage): Promise<{ success: boolean; error?: string }> => {
    if (userProfile?.role !== 'ADMIN') {
      return { success: false, error: 'Chỉ ADMIN được sửa bảng ánh xạ công đoạn.' };
    }
    const code = stage.code.trim().toUpperCase();
    if (!/^[A-Z0-9]+\.[A-Z0-9_]+$/.test(code)) {
      return { success: false, error: 'Mã công đoạn phải có dạng NHOM.TEN_CONG_DOAN (VD: THCK.LASER).' };
    }
    const next: ProcessStage = {
      ...stage,
      id: code,
      code,
      name: stage.name.trim() || code,
      aliases: Array.from(new Set(stage.aliases.map((a) => a.trim()).filter(Boolean))),
      updatedBy: currentUser?.displayName || currentUser?.email || 'ADMIN',
      updatedAt: new Date().toISOString(),
    };
    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.PROCESS_STAGES, next);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu mã công đoạn';
        return { success: false, error: `Không thể lưu lên Firestore: ${msg}` };
      }
    } else {
      setProcessStageOverrides((prev) => {
        const updated = [...prev.filter((s) => s.id !== next.id), next];
        persistLocal('process_stages', updated);
        return updated;
      });
    }
    return { success: true };
  };

  /** Bỏ phần đã sửa của một mã (mã mặc định trở về như trong code; mã ADMIN tự thêm thì bị xóa) */
  const resetProcessStage = async (id: string): Promise<{ success: boolean; error?: string }> => {
    if (userProfile?.role !== 'ADMIN') {
      return { success: false, error: 'Chỉ ADMIN được sửa bảng ánh xạ công đoạn.' };
    }
    if (firestoreDb && isFirebaseActive) {
      try {
        await deleteFirestoreDocument(firestoreDb, COLLECTIONS.PROCESS_STAGES, id);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi xóa mã công đoạn';
        return { success: false, error: `Không thể cập nhật Firestore: ${msg}` };
      }
    } else {
      setProcessStageOverrides((prev) => {
        const updated = prev.filter((s) => s.id !== id);
        persistLocal('process_stages', updated);
        return updated;
      });
    }
    return { success: true };
  };

  // ==================== PURCHASE REQUESTS (PR) ====================
  const addPurchaseRequest = async (prData: Partial<PurchaseRequest>) => {
    const now = new Date().toISOString();
    const newId = firestoreDb && isFirebaseActive
      ? generateFirestoreId(firestoreDb, COLLECTIONS.PURCHASE_REQUESTS)
      : 'pr-' + Date.now();

    const newPR: PurchaseRequest = {
      id: newId,
      orderId: prData.orderId || selectedOrderId || '',
      prCode: prData.prCode || `PR-${Date.now().toString().slice(-4)}`,
      requestDate: prData.requestDate || now.split('T')[0],
      itemsSummary: prData.itemsSummary || 'Đề nghị mua vật tư',
      factory: prData.factory || 'THCK',
      requester: prData.requester || 'Cán bộ vật tư',
      expectedArrivalDate: prData.expectedArrivalDate || now.split('T')[0],
      supplier: prData.supplier || 'Nhà cung ứng',
      status: prData.status || 'CHO_DUYET',
      totalCostEstimate: Number(prData.totalCostEstimate) || 0,
      createdAt: now,
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.PURCHASE_REQUESTS, newPR);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu đề nghị mua';
        setError(`Không thể lưu đề nghị mua (PR) lên Firestore: ${msg}`);
        return;
      }
    } else {
      setPurchaseRequests((prev) => {
        const updated = [newPR, ...prev];
        persistLocal('pr', updated);
        return updated;
      });
    }

    if (newPR.orderId) {
      await addAuditLog(newPR.orderId, `Lập đề nghị mua vật tư ${newPR.prCode} cho nhà máy ${newPR.factory}`);
    }
  };

  const updatePurchaseRequest = async (id: string, updates: Partial<PurchaseRequest>) => {
    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(
          firestoreDb,
          COLLECTIONS.PURCHASE_REQUESTS,
          id,
          updates as Record<string, unknown>
        );
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi cập nhật PR';
        setError(`Không thể cập nhật đề nghị mua trên Firestore: ${msg}`);
      }
    } else {
      setPurchaseRequests((prev) => {
        const updated = prev.map((pr) =>
          pr.id === id ? { ...pr, ...updates, updatedAt: new Date().toISOString() } : pr
        );
        persistLocal('pr', updated);
        return updated;
      });
    }
  };

  // ==================== ISSUES ====================
  const addIssue = async (issueData: Partial<Issue>) => {
    const now = new Date().toISOString();
    const newId = firestoreDb && isFirebaseActive
      ? generateFirestoreId(firestoreDb, COLLECTIONS.ISSUES)
      : 'iss-' + Date.now();

    const newIssue: Issue = {
      id: newId,
      orderId: issueData.orderId || selectedOrderId || '',
      orderCode: issueData.orderCode || '',
      issueCode: issueData.issueCode || `ISS-${Date.now().toString().slice(-4)}`,
      title: issueData.title || 'Bất cập phát sinh',
      description: issueData.description || '',
      severity: issueData.severity || 'TRUNG_BINH',
      category: issueData.category || 'LOI_GIA_CONG',
      relatedFactory: issueData.relatedFactory,
      assignee: issueData.assignee || 'Cán bộ phụ trách',
      solutionPlan: issueData.solutionPlan || '',
      reportedDate: issueData.reportedDate || now.split('T')[0],
      status: issueData.status || 'MOI_GHI_NHAN',
      delayDaysImpact: Number(issueData.delayDaysImpact) || 0,
      createdAt: now,
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.ISSUES, newIssue);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu bất cập';
        setError(`Không thể lưu bất cập lên Firestore: ${msg}`);
        throw err;
      }
    } else {
      setIssues((prev) => {
        const updated = [newIssue, ...prev];
        persistLocal('issues', updated);
        return updated;
      });
    }

    if (newIssue.orderId) {
      await addAuditLog(
        newIssue.orderId,
        `Ghi nhận bất cập [${newIssue.severity}]: ${newIssue.title} (ảnh hưởng ${newIssue.delayDaysImpact} ngày)`
      );
    }
  };

  const updateIssue = async (id: string, updates: Partial<Issue>) => {
    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(firestoreDb, COLLECTIONS.ISSUES, id, updates as Record<string, unknown>);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi cập nhật bất cập';
        setError(`Không thể cập nhật bất cập trên Firestore: ${msg}`);
      }
    } else {
      setIssues((prev) => {
        const updated = prev.map((iss) =>
          iss.id === id ? { ...iss, ...updates, updatedAt: new Date().toISOString() } : iss
        );
        persistLocal('issues', updated);
        return updated;
      });
    }
  };

  // ==================== COMMUNICATIONS & DELIVERIES ====================
  const addCommunication = async (commData: Partial<CustomerCommunication>) => {
    const now = new Date().toISOString();
    const newId = firestoreDb && isFirebaseActive
      ? generateFirestoreId(firestoreDb, COLLECTIONS.COMMUNICATIONS)
      : 'comm-' + Date.now();

    const newComm: CustomerCommunication = {
      id: newId,
      orderId: commData.orderId || selectedOrderId || '',
      datetime: commData.datetime || new Date().toLocaleString('vi-VN'),
      channel: commData.channel || 'EMAIL',
      contactPerson: commData.contactPerson || 'Đại diện khách hàng',
      ourRepresentative: commData.ourRepresentative || 'Đại diện THACO',
      subject: commData.subject || 'Trao đổi tiến độ',
      summary: commData.summary || '',
      actionItems: commData.actionItems,
      createdAt: now,
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.COMMUNICATIONS, newComm);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu trao đổi';
        setError(`Không thể lưu lịch sử trao đổi lên Firestore: ${msg}`);
        return;
      }
    } else {
      setCommunications((prev) => {
        const updated = [newComm, ...prev];
        persistLocal('comm', updated);
        return updated;
      });
    }

    if (newComm.orderId) {
      await addAuditLog(newComm.orderId, `Ghi nhận phiên trao đổi với khách: ${newComm.subject}`);
    }
  };

  const addDeliveryBatch = async (batchData: Partial<DeliveryBatch>) => {
    const now = new Date().toISOString();
    const newId = firestoreDb && isFirebaseActive
      ? generateFirestoreId(firestoreDb, COLLECTIONS.DELIVERY_BATCHES)
      : 'del-' + Date.now();

    const newBatch: DeliveryBatch = {
      id: newId,
      orderId: batchData.orderId || selectedOrderId || '',
      batchNumber: Number(batchData.batchNumber) || 1,
      plannedDate: batchData.plannedDate || now.split('T')[0],
      quantity: Number(batchData.quantity) || 1,
      destination: batchData.destination || 'Kho khách hàng',
      status: batchData.status || 'KE_HOACH',
      trackingNumber: batchData.trackingNumber,
      createdAt: now,
      updatedAt: now,
    };

    if (firestoreDb && isFirebaseActive) {
      try {
        await saveDocument(firestoreDb, COLLECTIONS.DELIVERY_BATCHES, newBatch);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi lưu đợt giao';
        setError(`Không thể lưu kế hoạch giao hàng lên Firestore: ${msg}`);
      }
    } else {
      setDeliveryBatches((prev) => {
        const updated = [...prev, newBatch];
        persistLocal('del', updated);
        return updated;
      });
    }
  };

  const updateDeliveryBatch = async (id: string, updates: Partial<DeliveryBatch>) => {
    if (firestoreDb && isFirebaseActive) {
      try {
        await updateFirestoreDocument(
          firestoreDb,
          COLLECTIONS.DELIVERY_BATCHES,
          id,
          updates as Record<string, unknown>
        );
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Lỗi cập nhật đợt giao';
        setError(`Không thể cập nhật kế hoạch giao hàng trên Firestore: ${msg}`);
      }
    } else {
      setDeliveryBatches((prev) => {
        const updated = prev.map((b) =>
          b.id === id ? { ...b, ...updates, updatedAt: new Date().toISOString() } : b
        );
        persistLocal('del', updated);
        return updated;
      });
    }
  };

  // Khôi phục dữ liệu mẫu (hỗ trợ cả Firestore và Mock Data offline)
  const resetToDefaultData = async () => {
    if (firestoreDb && isFirebaseActive) {
      await seedFirestoreWithMockData();
      return;
    }

    if (typeof window !== 'undefined') {
      const keys = ['orders', 'mo', 'io', 'docs', 'mats', 'pr', 'issues', 'comm', 'del', 'logs', 'mo_adjustments', 'mo_migration_v2'];
      keys.forEach((k) => localStorage.removeItem(STORAGE_PREFIX + k));
    }
    setOrders(INITIAL_ORDERS);
    setManufacturingOrders(INITIAL_MANUFACTURING_ORDERS);
    setInternalOrders(INITIAL_INTERNAL_ORDERS);
    setTechnicalDocs(INITIAL_TECHNICAL_DOCS);
    setMaterials(INITIAL_MATERIALS);
    setPurchaseRequests(INITIAL_PURCHASE_REQUESTS);
    setIssues(INITIAL_ISSUES);
    setCommunications(INITIAL_COMMUNICATIONS);
    setDeliveryBatches(INITIAL_DELIVERY_BATCHES);
    setAuditLogs(INITIAL_AUDIT_LOGS);
    setMoAdjustments([]);
    setMoCodeMigrationRecord(null);
  };

  return (
    <AppContext.Provider
      value={{
        orders,
        manufacturingOrders,
        internalOrders,
        technicalDocs,
        materials,
        purchaseRequests,
        issues,
        communications,
        deliveryBatches,
        auditLogs,
        moAdjustments,
        moCodeMigrationRecord,
        materialFeedbacks,
        warehouseStock,
        warehouseLoading,
        warehouseError,
        warehouseLastSync,
        warehouseThresholds,
        warehouseAlertCount,
        currentRole,
        setCurrentRole,
        selectedOrderId,
        setSelectedOrderId,
        selectedMOId,
        setSelectedMOId,
        activeView,
        setActiveView,
        manufacturingSubTab,
        setManufacturingSubTab,
        selectedDetailTab,
        setSelectedDetailTab,
        searchQuery,
        setSearchQuery,
        isFirebaseActive,
        isLoading,
        isSeeding,
        isFirestoreEmpty,
        error,
        clearError,
        seedFirestoreWithMockData,
        addOrder,
        updateOrder,
        deleteOrder,
        addManufacturingOrder,
        updateManufacturingOrder,
        updateMODetailedProgress,
        uploadMOMilestoneAttachment,
        removeMOMilestoneAttachment,
        deleteManufacturingOrder,
        requestMOAdjustment,
        approveMOAdjustment,
        rejectMOAdjustment,
        migrateLegacyMOCodes,
        addInternalOrder,
        updateInternalOrder,
        deliverInternalOrder,
        issueInternalInvoice,
        deleteInternalOrder,
        addTechnicalDoc,
        updateTechnicalDoc,
        addMaterialItem,
        updateMaterialItem,
        saveMaterialFeedbackItem,
        saveMaterialFeedbackBatch,
        deleteMaterialFeedbackItem,
        importMaterialFeedbackConfirmations,
        refreshWarehouseStock,
        updateWarehouseThresholds,
        processStages,
        processStageOverrides,
        saveProcessStage,
        resetProcessStage,
        addPurchaseRequest,
        updatePurchaseRequest,
        addIssue,
        updateIssue,
        addCommunication,
        addDeliveryBatch,
        updateDeliveryBatch,
        resetToDefaultData,
      }}
    >
      {children}
    </AppContext.Provider>
  );
};

export const useApp = () => {
  const context = useContext(AppContext);
  if (!context) {
    throw new Error('useApp must be used within an AppProvider');
  }
  return context;
};
