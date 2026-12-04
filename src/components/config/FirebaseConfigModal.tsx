'use client';

import React, { useState, useEffect } from 'react';
import {
  getStoredFirebaseConfig,
  saveFirebaseConfig,
  removeFirebaseConfig,
  isFirebaseConfigured,
  hasEnvFirebaseConfig,
  FirebaseConfig,
} from '@/lib/firebase';
import { useApp } from '@/context/AppContext';
import { X, Database, CheckCircle2, Sparkles, UploadCloud } from 'lucide-react';

interface FirebaseConfigModalProps {
  isOpen: boolean;
  onClose: () => void;
}

export const FirebaseConfigModal: React.FC<FirebaseConfigModalProps> = ({ isOpen, onClose }) => {
  const { isFirebaseActive, isSeeding, seedFirestoreWithMockData } = useApp();
  const [apiKey, setApiKey] = useState('');
  const [authDomain, setAuthDomain] = useState('');
  const [projectId, setProjectId] = useState('');
  const [storageBucket, setStorageBucket] = useState('');
  const [messagingSenderId, setMessagingSenderId] = useState('');
  const [appId, setAppId] = useState('');
  const [configured, setConfigured] = useState(false);
  const [usingEnv, setUsingEnv] = useState(false);

  useEffect(() => {
    if (isOpen) {
      const cfg = getStoredFirebaseConfig();
      if (cfg) {
        setApiKey(cfg.apiKey || '');
        setAuthDomain(cfg.authDomain || '');
        setProjectId(cfg.projectId || '');
        setStorageBucket(cfg.storageBucket || '');
        setMessagingSenderId(cfg.messagingSenderId || '');
        setAppId(cfg.appId || '');
      }
      setConfigured(isFirebaseConfigured());
      setUsingEnv(hasEnvFirebaseConfig());
    }
  }, [isOpen]);

  if (!isOpen) return null;

  const handleSave = (e: React.FormEvent) => {
    e.preventDefault();
    const config: FirebaseConfig = {
      apiKey: apiKey.trim(),
      authDomain: authDomain.trim(),
      projectId: projectId.trim(),
      storageBucket: storageBucket.trim(),
      messagingSenderId: messagingSenderId.trim(),
      appId: appId.trim(),
    };
    saveFirebaseConfig(config);
    onClose();
  };

  const handleReset = () => {
    if (confirm('Bạn muốn xóa cấu hình trình duyệt và quay về cấu hình mặc định?')) {
      removeFirebaseConfig();
      onClose();
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 backdrop-blur-xs p-4">
      <div className="bg-white rounded-2xl shadow-2xl max-w-xl w-full border border-slate-200 overflow-hidden animate-in fade-in zoom-in-95 duration-150">
        {/* Header */}
        <div className="bg-slate-900 text-white px-6 py-4 flex items-center justify-between">
          <div className="flex items-center gap-2.5">
            <div className="w-8 h-8 rounded-lg bg-orange-600 flex items-center justify-center">
              <Database className="w-4 h-4 text-white" />
            </div>
            <div>
              <h2 className="font-bold text-base">Cấu hình Firebase SDK & Fallback</h2>
              <p className="text-xs text-slate-400">Firebase Authentication & Cloud Firestore</p>
            </div>
          </div>
          <button onClick={onClose} className="text-slate-400 hover:text-white p-1 rounded-lg transition">
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Content */}
        <form onSubmit={handleSave} className="p-6 space-y-4 max-h-[80vh] overflow-y-auto">
          {/* Status banner */}
          <div
            className={`p-3.5 rounded-xl border flex items-start gap-3 ${
              configured
                ? 'bg-emerald-50 border-emerald-200 text-emerald-900'
                : 'bg-amber-50 border-amber-200 text-amber-900'
            }`}
          >
            {configured ? (
              <CheckCircle2 className="w-5 h-5 text-emerald-600 shrink-0 mt-0.5" />
            ) : (
              <Sparkles className="w-5 h-5 text-amber-600 shrink-0 mt-0.5" />
            )}
            <div className="text-xs flex-1">
              <div className="font-bold">
                {configured
                  ? usingEnv
                    ? 'Đang kết nối Cloud Firestore qua biến môi trường (.env.local)'
                    : 'Đang kết nối Cloud Firestore qua cấu hình trình duyệt'
                  : 'Chế độ Fallback thông minh: Mock Data & Local Storage đang kích hoạt'}
              </div>
              <p className="mt-1 text-[11px] leading-relaxed opacity-90">
                {configured
                  ? 'Dữ liệu các collection (orders, manufacturingOrders, internalOrders, materials, issues) đang đồng bộ trực tiếp với Firestore.'
                  : 'Hệ thống tự động kích hoạt bộ Mock Data chuyên sâu cho khối Cơ khí & TBCD (THCK, TBCD, NMK), cho phép kiểm thử ngay lập tức mà không cần API key. Bạn có thể điền biến môi trường NEXT_PUBLIC_FIREBASE_* trong .env.local hoặc nhập trực tiếp bên dưới.'}
              </p>

              {isFirebaseActive && (
                <button
                  type="button"
                  disabled={isSeeding}
                  onClick={async () => {
                    await seedFirestoreWithMockData();
                    onClose();
                  }}
                  className="mt-2.5 inline-flex items-center gap-1.5 px-3 py-1.5 bg-emerald-600 hover:bg-emerald-700 disabled:opacity-60 text-white rounded-lg text-[11px] font-semibold transition"
                >
                  <UploadCloud className="w-3.5 h-3.5" />
                  <span>{isSeeding ? 'Đang nạp dữ liệu mẫu...' : 'Nạp dữ liệu mẫu lên Firestore'}</span>
                </button>
              )}
            </div>
          </div>

          <div className="space-y-3">
            <div>
              <label className="text-xs text-slate-700 font-semibold block mb-1">
                API Key (NEXT_PUBLIC_FIREBASE_API_KEY)
              </label>
              <input
                type="text"
                value={apiKey}
                onChange={(e) => setApiKey(e.target.value)}
                disabled={usingEnv}
                placeholder="AIzaSy..."
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-mono disabled:bg-slate-50 focus:ring-2 focus:ring-orange-500/20 focus:border-orange-500 outline-none"
              />
            </div>

            <div className="grid grid-cols-2 gap-3">
              <div>
                <label className="text-xs text-slate-700 font-semibold block mb-1">
                  Project ID (NEXT_PUBLIC_FIREBASE_PROJECT_ID)
                </label>
                <input
                  type="text"
                  value={projectId}
                  onChange={(e) => setProjectId(e.target.value)}
                  disabled={usingEnv}
                  placeholder="thaco-mfg-tracker"
                  className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-mono disabled:bg-slate-50 focus:ring-2 focus:ring-orange-500/20 focus:border-orange-500 outline-none"
                />
              </div>

              <div>
                <label className="text-xs text-slate-700 font-semibold block mb-1">Auth Domain</label>
                <input
                  type="text"
                  value={authDomain}
                  onChange={(e) => setAuthDomain(e.target.value)}
                  disabled={usingEnv}
                  placeholder="project-id.firebaseapp.com"
                  className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-mono disabled:bg-slate-50 focus:ring-2 focus:ring-orange-500/20 focus:border-orange-500 outline-none"
                />
              </div>
            </div>

            <div className="grid grid-cols-2 gap-3">
              <div>
                <label className="text-xs text-slate-700 font-semibold block mb-1">Storage Bucket</label>
                <input
                  type="text"
                  value={storageBucket}
                  onChange={(e) => setStorageBucket(e.target.value)}
                  disabled={usingEnv}
                  placeholder="project-id.appspot.com"
                  className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-mono disabled:bg-slate-50 focus:ring-2 focus:ring-orange-500/20 focus:border-orange-500 outline-none"
                />
              </div>

              <div>
                <label className="text-xs text-slate-700 font-semibold block mb-1">Messaging Sender ID</label>
                <input
                  type="text"
                  value={messagingSenderId}
                  onChange={(e) => setMessagingSenderId(e.target.value)}
                  disabled={usingEnv}
                  placeholder="1234567890"
                  className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-mono disabled:bg-slate-50 focus:ring-2 focus:ring-orange-500/20 focus:border-orange-500 outline-none"
                />
              </div>
            </div>

            <div>
              <label className="text-xs text-slate-700 font-semibold block mb-1">App ID</label>
              <input
                type="text"
                value={appId}
                onChange={(e) => setAppId(e.target.value)}
                disabled={usingEnv}
                placeholder="1:1234567890:web:abcdef"
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-mono disabled:bg-slate-50 focus:ring-2 focus:ring-orange-500/20 focus:border-orange-500 outline-none"
              />
            </div>
          </div>

          {/* Footer buttons */}
          <div className="pt-4 border-t border-slate-200 flex items-center justify-between">
            {configured && !usingEnv ? (
              <button
                type="button"
                onClick={handleReset}
                className="px-3 py-2 text-xs font-semibold text-rose-600 hover:bg-rose-50 rounded-lg transition"
              >
                Xóa cấu hình & Dùng Mock Data
              </button>
            ) : (
              <div className="text-[11px] text-slate-400">
                {usingEnv
                  ? 'Cấu hình đang được đọc từ biến môi trường hệ thống.'
                  : 'Lưu vào trình duyệt để test kết nối Firebase thật.'}
              </div>
            )}

            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={onClose}
                className="px-4 py-2 text-xs font-semibold text-slate-600 hover:bg-slate-100 rounded-lg transition"
              >
                Đóng
              </button>
              {!usingEnv && (
                <button
                  type="submit"
                  className="px-5 py-2 text-xs font-semibold text-white bg-orange-600 hover:bg-orange-700 rounded-lg shadow-sm shadow-orange-500/30 transition"
                >
                  Lưu & Kích hoạt Firebase
                </button>
              )}
            </div>
          </div>
        </form>
      </div>
    </div>
  );
};
