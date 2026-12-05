'use client';

import React, { useState, useEffect } from 'react';
import {
  getStoredFirebaseConfig,
  saveFirebaseConfig,
  removeFirebaseConfig,
  isFirebaseConfigured,
  hasEnvFirebaseConfig,
  hasCustomLocalConfig,
  getActiveConfigSource,
  FirebaseConfig,
} from '@/lib/firebase';
import { useApp } from '@/context/AppContext';
import { X, Database, CheckCircle2, Sparkles, UploadCloud, ClipboardPaste } from 'lucide-react';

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
  const [rawSnippet, setRawSnippet] = useState('');
  const [showSnippetBox, setShowSnippetBox] = useState(false);
  const [configured, setConfigured] = useState(false);
  const [configSource, setConfigSource] = useState<'localStorage' | 'env' | 'none'>('none');
  const [hasCustom, setHasCustom] = useState(false);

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
      setConfigSource(getActiveConfigSource());
      setHasCustom(hasCustomLocalConfig());
      setShowSnippetBox(false);
      setRawSnippet('');
    }
  }, [isOpen]);

  if (!isOpen) return null;

  const handleParseSnippet = () => {
    const extract = (key: string) => {
      const regex = new RegExp(`${key}\\s*:\\s*["']([^"']+)["']`);
      const match = rawSnippet.match(regex);
      return match ? match[1].trim() : '';
    };
    const parsedApiKey = extract('apiKey');
    const parsedAuthDomain = extract('authDomain');
    const parsedProjectId = extract('projectId');
    const parsedStorageBucket = extract('storageBucket');
    const parsedMessagingSenderId = extract('messagingSenderId');
    const parsedAppId = extract('appId');

    if (parsedApiKey) setApiKey(parsedApiKey);
    if (parsedAuthDomain) setAuthDomain(parsedAuthDomain);
    if (parsedProjectId) setProjectId(parsedProjectId);
    if (parsedStorageBucket) setStorageBucket(parsedStorageBucket);
    if (parsedMessagingSenderId) setMessagingSenderId(parsedMessagingSenderId);
    if (parsedAppId) setAppId(parsedAppId);
    setShowSnippetBox(false);
  };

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
    const hasEnv = hasEnvFirebaseConfig();
    const msg = hasEnv
      ? 'Xóa cấu hình trình duyệt và quay về dùng biến môi trường (.env.local)?'
      : 'Bạn muốn xóa cấu hình trình duyệt và quay về chế độ Mock Data Offline?';
    if (confirm(msg)) {
      removeFirebaseConfig();
      onClose();
    }
  };

  const maskedKey =
    apiKey && apiKey.length > 12
      ? `${apiKey.slice(0, 8)}...${apiKey.slice(-4)} (${apiKey.length} ký tự)`
      : apiKey || 'Chưa có';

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
                {configSource === 'localStorage'
                  ? 'Đang dùng cấu hình lưu trong trình duyệt (localStorage)'
                  : configSource === 'env'
                  ? 'Đang dùng cấu hình từ biến môi trường (.env.local)'
                  : 'Chế độ Fallback thông minh: Mock Data & Local Storage đang kích hoạt'}
              </div>
              {configured && (
                <div className="text-[11px] font-mono text-emerald-800 mt-1">
                  API Key hiện tại: {maskedKey}
                </div>
              )}
              <p className="mt-1 text-[11px] leading-relaxed opacity-90">
                {configured
                  ? 'Bạn có thể chỉnh sửa trực tiếp các thông số bên dưới nếu cần ghi đè API Key mới.'
                  : 'Hệ thống tự động kích hoạt Mock Data cho khối Cơ khí & TBCD (THCK, TBCD, NMK). Điền biến môi trường NEXT_PUBLIC_FIREBASE_* trong .env.local hoặc nhập thông số bên dưới để kết nối Firebase thật.'}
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

          {/* Quick paste snippet helper */}
          <div className="flex items-center justify-between">
            <span className="text-xs font-bold text-slate-700">Thông số Firebase Web App</span>
            <button
              type="button"
              onClick={() => setShowSnippetBox(!showSnippetBox)}
              className="text-xs text-blue-600 hover:text-blue-800 font-semibold inline-flex items-center gap-1"
            >
              <ClipboardPaste className="w-3.5 h-3.5" />
              <span>{showSnippetBox ? 'Ẩn ô dán nhanh' : 'Dán nhanh firebaseConfig'}</span>
            </button>
          </div>

          {showSnippetBox && (
            <div className="p-3 bg-slate-50 border border-slate-200 rounded-xl space-y-2">
              <textarea
                rows={4}
                value={rawSnippet}
                onChange={(e) => setRawSnippet(e.target.value)}
                placeholder={'Dán đoạn const firebaseConfig = { apiKey: "...", authDomain: "...", ... } từ Firebase Console vào đây'}
                className="w-full p-2 border border-slate-300 rounded-lg text-[11px] font-mono outline-none focus:border-blue-500"
              />
              <div className="flex justify-end">
                <button
                  type="button"
                  onClick={handleParseSnippet}
                  className="px-3 py-1 bg-slate-900 text-white rounded-lg text-xs font-semibold hover:bg-slate-800"
                >
                  Tự động điền các trường
                </button>
              </div>
            </div>
          )}

          <div className="space-y-3">
            <div>
              <label className="text-xs text-slate-700 font-semibold block mb-1">
                API Key (NEXT_PUBLIC_FIREBASE_API_KEY)
              </label>
              <input
                type="text"
                value={apiKey}
                onChange={(e) => setApiKey(e.target.value)}
                placeholder="AIzaSy..."
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-mono focus:ring-2 focus:ring-orange-500/20 focus:border-orange-500 outline-none"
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
                  placeholder="theo-doi-du-an-7d15e"
                  className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-mono focus:ring-2 focus:ring-orange-500/20 focus:border-orange-500 outline-none"
                />
              </div>

              <div>
                <label className="text-xs text-slate-700 font-semibold block mb-1">Auth Domain</label>
                <input
                  type="text"
                  value={authDomain}
                  onChange={(e) => setAuthDomain(e.target.value)}
                  placeholder="project-id.firebaseapp.com"
                  className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-mono focus:ring-2 focus:ring-orange-500/20 focus:border-orange-500 outline-none"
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
                  placeholder="project-id.firebasestorage.app"
                  className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-mono focus:ring-2 focus:ring-orange-500/20 focus:border-orange-500 outline-none"
                />
              </div>

              <div>
                <label className="text-xs text-slate-700 font-semibold block mb-1">Messaging Sender ID</label>
                <input
                  type="text"
                  value={messagingSenderId}
                  onChange={(e) => setMessagingSenderId(e.target.value)}
                  placeholder="1234567890"
                  className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-mono focus:ring-2 focus:ring-orange-500/20 focus:border-orange-500 outline-none"
                />
              </div>
            </div>

            <div>
              <label className="text-xs text-slate-700 font-semibold block mb-1">App ID</label>
              <input
                type="text"
                value={appId}
                onChange={(e) => setAppId(e.target.value)}
                placeholder="1:1234567890:web:abcdef"
                className="w-full py-2 px-3 border border-slate-200 rounded-lg text-xs font-mono focus:ring-2 focus:ring-orange-500/20 focus:border-orange-500 outline-none"
              />
            </div>
          </div>

          {/* Footer buttons */}
          <div className="pt-4 border-t border-slate-200 flex items-center justify-between">
            {hasCustom ? (
              <button
                type="button"
                onClick={handleReset}
                className="px-3 py-2 text-xs font-semibold text-rose-600 hover:bg-rose-50 rounded-lg transition"
              >
                Xóa cấu hình trình duyệt
              </button>
            ) : (
              <div className="text-[11px] text-slate-400">
                Lưu vào trình duyệt để áp dụng hoặc ghi đè cấu hình.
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
              <button
                type="submit"
                className="px-5 py-2 text-xs font-semibold text-white bg-orange-600 hover:bg-orange-700 rounded-lg shadow-sm shadow-orange-500/30 transition"
              >
                Lưu &amp; Áp dụng Firebase
              </button>
            </div>
          </div>
        </form>
      </div>
    </div>
  );
};
