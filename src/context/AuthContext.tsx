'use client';

import React, { createContext, useContext, useState, useEffect, useCallback } from 'react';
import {
  User,
  GoogleAuthProvider,
  onAuthStateChanged,
  signInWithEmailAndPassword,
  createUserWithEmailAndPassword,
  signInWithPopup,
  signOut,
  updateProfile,
} from 'firebase/auth';
import {
  collection,
  doc,
  getDoc,
  getDocs,
  setDoc,
  deleteDoc,
  onSnapshot,
  query,
  where,
  limit,
} from 'firebase/firestore';
import { FirebaseError } from 'firebase/app';
import { COLLECTIONS, getFirebaseServices } from '@/lib/firebase';
import { sanitizeForFirestore } from '@/lib/firestore-service';
import { SystemUserRole, SYSTEM_USER_ROLES, UserProfile, getSystemRoleMeta } from '@/types';

export interface AppUser {
  uid: string;
  email: string | null;
  displayName: string | null;
  photoURL: string | null;
  providerId: string;
  isDemoUser?: boolean;
}

interface AuthContextType {
  currentUser: AppUser | null;
  userProfile: UserProfile | null;
  firebaseUser: User | null;
  loading: boolean;
  authError: string | null;
  isFirebaseAuthConfigured: boolean;
  isAdmin: boolean;
  canManageUsers: boolean;
  clearAuthError: () => void;
  signInWithEmail: (email: string, password: string) => Promise<boolean>;
  signUpWithEmail: (email: string, password: string, fullName: string) => Promise<boolean>;
  signInWithGoogle: () => Promise<boolean>;
  signInDemoFallback: (email?: string, fullName?: string, role?: SystemUserRole) => void;
  logout: () => Promise<void>;
}

const AuthContext = createContext<AuthContextType | undefined>(undefined);

const DEMO_SESSION_KEY = 'thaco_demo_auth_session';

/**
 * Chuyển đổi mã lỗi Firebase Auth sang thông báo tiếng Việt thân thiện
 */
export function mapFirebaseAuthError(error: unknown): string {
  if (error instanceof FirebaseError) {
    if (error.code.includes('api-key-not-valid')) {
      return 'API Key Firebase không hợp lệ hoặc đang bị giới hạn (auth/api-key-not-valid). Vui lòng kiểm tra lại API Key trong Firebase Console → Project Settings, hoặc kiểm tra Google Cloud Console → Credentials (bật Identity Toolkit API / kiểm tra HTTP referrer).';
    }
    switch (error.code) {
      case 'auth/configuration-not-found':
        return 'Firebase Authentication chưa được kích hoạt cho project này. Vào Firebase Console → Build → Authentication → Get started để bật.';
      case 'auth/invalid-credential':
      case 'auth/user-not-found':
      case 'auth/wrong-password':
        return 'Email hoặc mật khẩu không chính xác. Vui lòng kiểm tra lại.';
      case 'auth/email-already-in-use':
        return 'Email này đã được đăng ký tài khoản trên hệ thống.';
      case 'auth/invalid-email':
        return 'Định dạng địa chỉ Email không hợp lệ.';
      case 'auth/weak-password':
        return 'Mật khẩu quá yếu. Vui lòng nhập mật khẩu tối thiểu 6 ký tự.';
      case 'auth/too-many-requests':
        return 'Quá nhiều lần thử thất bại. Vui lòng đợi ít phút rồi thử lại.';
      case 'auth/popup-closed-by-user':
        return 'Bạn đã đóng cửa sổ đăng nhập Google trước khi hoàn tất.';
      case 'auth/popup-blocked':
        return 'Trình duyệt đang chặn cửa sổ bật lên (popup). Vui lòng cho phép popup để đăng nhập Google.';
      case 'auth/operation-not-allowed':
        return 'Phương thức đăng nhập này chưa được bật trong Firebase Console (Authentication → Sign-in method).';
      case 'auth/unauthorized-domain':
        return 'Tên miền hiện tại chưa được cấp phép trong Firebase Console (Authorized domains).';
      case 'auth/network-request-failed':
        return 'Lỗi kết nối mạng. Vui lòng kiểm tra đường truyền Internet.';
      default:
        return `Lỗi xác thực (${error.code}): ${error.message}`;
    }
  }
  if (error instanceof Error) {
    return error.message;
  }
  return 'Đã xảy ra lỗi không xác định trong quá trình xác thực.';
}

function toAppUser(user: User): AppUser {
  return {
    uid: user.uid,
    email: user.email,
    displayName: user.displayName || user.email?.split('@')[0] || 'Người dùng',
    photoURL: user.photoURL,
    providerId: user.providerData[0]?.providerId || 'firebase',
    isDemoUser: false,
  };
}

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [currentUser, setCurrentUser] = useState<AppUser | null>(null);
  const [userProfile, setUserProfile] = useState<UserProfile | null>(null);
  const [firebaseUser, setFirebaseUser] = useState<User | null>(null);
  const [loading, setLoading] = useState<boolean>(true);
  const [authError, setAuthError] = useState<string | null>(null);
  const [isFirebaseAuthConfigured, setIsFirebaseAuthConfigured] = useState<boolean>(false);

  const clearAuthError = useCallback(() => setAuthError(null), []);

  /**
   * Đồng bộ hoặc khởi tạo document trong collection `users` trên Firestore cho user vừa đăng nhập.
   * - Nếu đã có `users/{uid}` -> sử dụng profile đó.
   * - Nếu chưa có `users/{uid}` nhưng có bản ghi tạo sẵn bởi Admin theo email -> liên kết vào `uid` thật.
   * - Nếu collection `users` đang trống hoàn toàn -> tự động gán user đầu tiên làm `ADMIN`.
   * - Ngược lại -> tạo mới với vai trò mặc định `VIEWER`.
   */
  const ensureFirestoreUserProfile = useCallback(async (user: User): Promise<UserProfile | null> => {
    const { db } = getFirebaseServices();
    if (!db) return null;

    const userDocRef = doc(db, COLLECTIONS.USERS, user.uid);
    const snap = await getDoc(userDocRef);

    if (snap.exists()) {
      return { ...(snap.data() as UserProfile), id: snap.id };
    }

    const now = new Date().toISOString();
    const userEmail = (user.email || '').toLowerCase();
    let assignedRole: SystemUserRole = 'VIEWER';
    let assignedFactory = SYSTEM_USER_ROLES.VIEWER.defaultFactory;
    let isActive = true;
    let displayName = user.displayName || user.email?.split('@')[0] || 'Người dùng';

    try {
      // Kiểm tra xem Admin đã tạo sẵn document theo email trước khi user đăng nhập lần đầu chưa
      if (userEmail) {
        const emailQ = query(
          collection(db, COLLECTIONS.USERS),
          where('email', '==', userEmail),
          limit(1)
        );
        const emailSnap = await getDocs(emailQ);

        if (!emailSnap.empty) {
          const preDoc = emailSnap.docs[0];
          const preData = preDoc.data() as Partial<UserProfile>;
          const rawRole = preData.role as string | undefined;
          assignedRole =
            rawRole === 'KE_HOACH'
              ? 'KE_HOACH_KHOI'
              : rawRole && rawRole in SYSTEM_USER_ROLES
              ? (rawRole as SystemUserRole)
              : 'VIEWER';
          assignedFactory = preData.factory || getSystemRoleMeta(assignedRole).defaultFactory;
          isActive = preData.isActive !== undefined ? preData.isActive : true;
          displayName = preData.displayName || displayName;

          // Xóa bản ghi tạm (id != uid) sau khi hợp nhất về đúng uid
          if (preDoc.id !== user.uid) {
            await deleteDoc(preDoc.ref).catch(() => undefined);
          }
        } else {
          // Nếu collection `users` đang rỗng, user đầu tiên đăng nhập sẽ tự động làm ADMIN
          const anyUserSnap = await getDocs(query(collection(db, COLLECTIONS.USERS), limit(1)));
          if (anyUserSnap.empty) {
            assignedRole = 'ADMIN';
            assignedFactory = undefined;
          }
        }
      }
    } catch (lookupErr) {
      // Trường hợp Security Rules không cho query cả collection users với user chưa có doc
      console.warn('Không thể kiểm tra pre-provisioned user, tạo profile mặc định:', lookupErr);
    }

    const newProfile: UserProfile = {
      id: user.uid,
      uid: user.uid,
      email: userEmail || user.email || '',
      displayName,
      role: assignedRole,
      factory: assignedFactory,
      isActive,
      createdAt: now,
      updatedAt: now,
    };

    await setDoc(userDocRef, sanitizeForFirestore(newProfile));
    return newProfile;
  }, []);

  useEffect(() => {
    const { auth, db, isConfigured } = getFirebaseServices();

    if (!isConfigured || !auth || !db) {
      // Chế độ Fallback (chưa cấu hình Firebase): kiểm tra phiên đăng nhập demo trong localStorage
      setIsFirebaseAuthConfigured(false);
      if (typeof window !== 'undefined') {
        try {
          const raw = localStorage.getItem(DEMO_SESSION_KEY);
          if (raw) {
            const parsed = JSON.parse(raw) as { user: AppUser; profile: UserProfile };
            if (parsed.user && parsed.profile) {
              setCurrentUser(parsed.user);
              setUserProfile(parsed.profile);
            } else {
              // Tương thích format cũ nếu có
              const legacyUser = JSON.parse(raw) as AppUser;
              setCurrentUser(legacyUser);
              setUserProfile({
                id: legacyUser.uid,
                uid: legacyUser.uid,
                email: legacyUser.email || 'admin@thaco-industries.vn',
                displayName: legacyUser.displayName || 'Quản trị viên (Demo)',
                role: 'ADMIN',
                isActive: true,
                createdAt: new Date().toISOString(),
              });
            }
          } else {
            setCurrentUser(null);
            setUserProfile(null);
          }
        } catch {
          setCurrentUser(null);
          setUserProfile(null);
        }
      }
      setLoading(false);
      return;
    }

    // Chế độ Firebase Auth thật: lắng nghe trạng thái đăng nhập + đồng bộ profile Firestore
    setIsFirebaseAuthConfigured(true);
    let unsubProfile: (() => void) | null = null;

    const unsubscribeAuth = onAuthStateChanged(
      auth,
      async (user) => {
        if (unsubProfile) {
          unsubProfile();
          unsubProfile = null;
        }

        if (!user) {
          setFirebaseUser(null);
          setCurrentUser(null);
          setUserProfile(null);
          setLoading(false);
          return;
        }

        try {
          const profile = await ensureFirestoreUserProfile(user);
          if (profile && profile.isActive === false) {
            setAuthError('Tài khoản của bạn đã bị khóa (Inactive). Vui lòng liên hệ Quản trị viên.');
            await signOut(auth);
            setFirebaseUser(null);
            setCurrentUser(null);
            setUserProfile(null);
            setLoading(false);
            return;
          }

          setFirebaseUser(user);
          setCurrentUser(toAppUser(user));
          setUserProfile(profile);

          // Lắng nghe thay đổi role / isActive real-time của chính user đang đăng nhập
          unsubProfile = onSnapshot(
            doc(db, COLLECTIONS.USERS, user.uid),
            async (docSnap) => {
              if (docSnap.exists()) {
                const updated = { ...(docSnap.data() as UserProfile), id: docSnap.id };
                if (updated.isActive === false) {
                  setAuthError('Tài khoản của bạn vừa bị Quản trị viên vô hiệu hóa.');
                  await signOut(auth);
                  return;
                }
                setUserProfile(updated);
              }
            },
            (err) => {
              console.warn('Lỗi lắng nghe profile người dùng:', err);
            }
          );
        } catch (err) {
          console.error('Lỗi đồng bộ hồ sơ người dùng từ Firestore:', err);
          setAuthError(mapFirebaseAuthError(err));
          setFirebaseUser(user);
          setCurrentUser(toAppUser(user));
        } finally {
          setLoading(false);
        }
      },
      (err) => {
        console.error('Lỗi lắng nghe Firebase Auth:', err);
        setAuthError(mapFirebaseAuthError(err));
        setLoading(false);
      }
    );

    return () => {
      unsubscribeAuth();
      if (unsubProfile) unsubProfile();
    };
  }, [ensureFirestoreUserProfile]);

  /**
   * Đăng nhập bằng Email & Mật khẩu (Firebase Auth modular SDK)
   */
  const signInWithEmail = useCallback(async (email: string, password: string): Promise<boolean> => {
    setAuthError(null);
    const { auth, isConfigured } = getFirebaseServices();

    if (!isConfigured || !auth) {
      setAuthError('Chưa cấu hình Firebase API Key. Hãy cấu hình Firebase hoặc sử dụng chế độ Demo Offline.');
      return false;
    }

    try {
      const cred = await signInWithEmailAndPassword(auth, email.trim(), password);
      const profile = await ensureFirestoreUserProfile(cred.user);
      if (profile && profile.isActive === false) {
        await signOut(auth);
        setAuthError('Tài khoản của bạn đang bị vô hiệu hóa. Vui lòng liên hệ Quản trị viên.');
        return false;
      }
      setFirebaseUser(cred.user);
      setCurrentUser(toAppUser(cred.user));
      setUserProfile(profile);
      return true;
    } catch (err) {
      setAuthError(mapFirebaseAuthError(err));
      return false;
    }
  }, [ensureFirestoreUserProfile]);

  /**
   * Đăng ký tài khoản mới bằng Email & Mật khẩu
   */
  const signUpWithEmail = useCallback(
    async (email: string, password: string, fullName: string): Promise<boolean> => {
      setAuthError(null);
      const { auth, isConfigured } = getFirebaseServices();

      if (!isConfigured || !auth) {
        setAuthError('Chưa cấu hình Firebase API Key. Vui lòng cấu hình Firebase trước khi đăng ký tài khoản thật.');
        return false;
      }

      try {
        const cred = await createUserWithEmailAndPassword(auth, email.trim(), password);
        if (fullName.trim()) {
          await updateProfile(cred.user, { displayName: fullName.trim() });
        }
        const profile = await ensureFirestoreUserProfile(cred.user);
        setFirebaseUser(cred.user);
        setCurrentUser({
          ...toAppUser(cred.user),
          displayName: fullName.trim() || cred.user.email?.split('@')[0] || 'Người dùng mới',
        });
        setUserProfile(profile);
        return true;
      } catch (err) {
        setAuthError(mapFirebaseAuthError(err));
        return false;
      }
    },
    [ensureFirestoreUserProfile]
  );

  /**
   * Đăng nhập bằng tài khoản Google (Popup)
   */
  const signInWithGoogle = useCallback(async (): Promise<boolean> => {
    setAuthError(null);
    const { auth, isConfigured } = getFirebaseServices();

    if (!isConfigured || !auth) {
      setAuthError('Chưa cấu hình Firebase API Key. Vui lòng cấu hình Firebase để dùng Google Sign-in.');
      return false;
    }

    try {
      const provider = new GoogleAuthProvider();
      provider.setCustomParameters({ prompt: 'select_account' });
      const cred = await signInWithPopup(auth, provider);
      const profile = await ensureFirestoreUserProfile(cred.user);
      if (profile && profile.isActive === false) {
        await signOut(auth);
        setAuthError('Tài khoản của bạn đang bị vô hiệu hóa. Vui lòng liên hệ Quản trị viên.');
        return false;
      }
      setFirebaseUser(cred.user);
      setCurrentUser(toAppUser(cred.user));
      setUserProfile(profile);
      return true;
    } catch (err) {
      setAuthError(mapFirebaseAuthError(err));
      return false;
    }
  }, [ensureFirestoreUserProfile]);

  /**
   * Đăng nhập phiên Demo cục bộ (chỉ dùng khi chưa cấu hình Firebase)
   */
  const signInDemoFallback = useCallback(
    (email?: string, fullName?: string, role: SystemUserRole = 'ADMIN') => {
      const resolvedEmail = email?.trim() || 'admin@thaco-industries.vn';
      const resolvedName = fullName?.trim() || 'Quản trị viên Hệ thống (Demo)';
      const demoUser: AppUser = {
        uid: 'demo-admin-thaco',
        email: resolvedEmail,
        displayName: resolvedName,
        photoURL: null,
        providerId: 'demo-local',
        isDemoUser: true,
      };
      const demoProfile: UserProfile = {
        id: demoUser.uid,
        uid: demoUser.uid,
        email: resolvedEmail,
        displayName: resolvedName,
        role,
        factory: SYSTEM_USER_ROLES[role].defaultFactory,
        isActive: true,
        createdAt: new Date().toISOString(),
      };
      if (typeof window !== 'undefined') {
        localStorage.setItem(DEMO_SESSION_KEY, JSON.stringify({ user: demoUser, profile: demoProfile }));
      }
      setCurrentUser(demoUser);
      setUserProfile(demoProfile);
      setAuthError(null);
    },
    []
  );

  /**
   * Đăng xuất khỏi hệ thống
   */
  const logout = useCallback(async () => {
    setAuthError(null);
    const { auth, isConfigured } = getFirebaseServices();

    if (typeof window !== 'undefined') {
      localStorage.removeItem(DEMO_SESSION_KEY);
    }

    if (isConfigured && auth) {
      try {
        await signOut(auth);
      } catch (err) {
        setAuthError(mapFirebaseAuthError(err));
      }
    }

    setFirebaseUser(null);
    setCurrentUser(null);
    setUserProfile(null);
  }, []);

  const isAdmin = userProfile?.role === 'ADMIN';
  const canManageUsers =
    userProfile?.role === 'ADMIN' || userProfile?.role === 'KE_HOACH_KHOI';

  return (
    <AuthContext.Provider
      value={{
        currentUser,
        userProfile,
        firebaseUser,
        loading,
        authError,
        isFirebaseAuthConfigured,
        isAdmin,
        canManageUsers,
        clearAuthError,
        signInWithEmail,
        signUpWithEmail,
        signInWithGoogle,
        signInDemoFallback,
        logout,
      }}
    >
      {children}
    </AuthContext.Provider>
  );
};

export const useAuth = () => {
  const context = useContext(AuthContext);
  if (!context) {
    throw new Error('useAuth phải được sử dụng bên trong AuthProvider');
  }
  return context;
};
