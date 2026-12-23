'use client';

import React, { useCallback, useEffect, useRef, useState } from 'react';
import jsQR from 'jsqr';
import { Camera, CameraOff, RefreshCw } from 'lucide-react';
import { btnSecondary } from '@/components/common/ui';
import { cn } from '@/lib/utils';

// Đọc QR bằng camera (điện thoại: camera sau; máy tính: webcam) bằng jsQR — chạy được cả trên Chrome Windows,
// nơi BarcodeDetector không có. Camera chỉ mở được trên HTTPS hoặc localhost (giới hạn của trình duyệt).
// Cùng một mã đọc lại liên tục thì chỉ báo một lần trong 3 giây.

interface Props {
  onCode: (text: string) => void;
  paused?: boolean;
  className?: string;
}

function lyDoKhongMoDuoc(e: unknown): string {
  const name = (e as { name?: string })?.name || '';
  if (typeof window !== 'undefined' && !window.isSecureContext) {
    return 'Trình duyệt chỉ cho mở camera trên trang HTTPS hoặc localhost. Trên điện thoại hãy mở địa chỉ HTTPS của phần mềm, hoặc gõ / dán mã vào ô bên dưới.';
  }
  if (name === 'NotAllowedError' || name === 'SecurityError') return 'Bạn chưa cho phép dùng camera. Bấm biểu tượng ổ khóa trên thanh địa chỉ → cho phép Camera, rồi bấm "Mở camera".';
  if (name === 'NotFoundError' || name === 'OverconstrainedError') return 'Không tìm thấy camera trên thiết bị này. Gõ / dán mã vào ô bên dưới.';
  if (name === 'NotReadableError') return 'Camera đang được ứng dụng khác dùng. Đóng ứng dụng đó rồi thử lại.';
  return 'Không mở được camera. Gõ / dán mã vào ô bên dưới.';
}

export function QrScanner({ onCode, paused = false, className }: Props) {
  const videoRef = useRef<HTMLVideoElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const streamRef = useRef<MediaStream | null>(null);
  const rafRef = useRef<number>(0);
  const lastRef = useRef<{ text: string; at: number }>({ text: '', at: 0 });
  const pausedRef = useRef(paused);
  const onCodeRef = useRef(onCode);
  const [on, setOn] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [cams, setCams] = useState<MediaDeviceInfo[]>([]);
  const [camIdx, setCamIdx] = useState(0);

  pausedRef.current = paused;
  onCodeRef.current = onCode;

  const stop = useCallback(() => {
    cancelAnimationFrame(rafRef.current);
    streamRef.current?.getTracks().forEach((t) => t.stop());
    streamRef.current = null;
    if (videoRef.current) videoRef.current.srcObject = null;
    setOn(false);
  }, []);

  const tick = useCallback(() => {
    const v = videoRef.current;
    const c = canvasRef.current;
    if (v && c && v.readyState >= 2 && !pausedRef.current) {
      const w = v.videoWidth;
      const h = v.videoHeight;
      if (w && h) {
        // Thu nhỏ khung để đọc nhanh trên điện thoại yếu
        const s = Math.min(1, 720 / Math.max(w, h));
        c.width = Math.round(w * s);
        c.height = Math.round(h * s);
        const ctx = c.getContext('2d', { willReadFrequently: true });
        if (ctx) {
          ctx.drawImage(v, 0, 0, c.width, c.height);
          const img = ctx.getImageData(0, 0, c.width, c.height);
          const r = jsQR(img.data, img.width, img.height, { inversionAttempts: 'dontInvert' });
          const text = r?.data?.trim();
          if (text) {
            const now = Date.now();
            if (text !== lastRef.current.text || now - lastRef.current.at > 3000) {
              lastRef.current = { text, at: now };
              try {
                navigator.vibrate?.(80);
              } catch {
                /* bỏ qua */
              }
              onCodeRef.current(text);
            }
          }
        }
      }
    }
    rafRef.current = requestAnimationFrame(tick);
  }, []);

  const start = useCallback(
    async (idx: number) => {
      setErr(null);
      stop();
      try {
        if (!navigator.mediaDevices?.getUserMedia) throw Object.assign(new Error('no media'), { name: 'NotFoundError' });
        const list = (await navigator.mediaDevices.enumerateDevices()).filter((d) => d.kind === 'videoinput');
        const dev = list[idx];
        const stream = await navigator.mediaDevices.getUserMedia({
          video: dev?.deviceId && list.length > 1 && idx > 0
            ? { deviceId: { exact: dev.deviceId } }
            : { facingMode: { ideal: 'environment' }, width: { ideal: 1280 }, height: { ideal: 720 } },
          audio: false,
        });
        streamRef.current = stream;
        // Sau khi được cấp quyền mới có tên camera
        setCams((await navigator.mediaDevices.enumerateDevices()).filter((d) => d.kind === 'videoinput'));
        const v = videoRef.current;
        if (v) {
          v.srcObject = stream;
          v.setAttribute('playsinline', 'true');
          await v.play();
        }
        setOn(true);
        rafRef.current = requestAnimationFrame(tick);
      } catch (e) {
        setErr(lyDoKhongMoDuoc(e));
        stop();
      }
    },
    [stop, tick]
  );

  useEffect(() => () => stop(), [stop]);

  return (
    <div className={cn('space-y-2', className)}>
      <div className="relative bg-slate-900 rounded-xl overflow-hidden aspect-video max-h-72 flex items-center justify-center">
        <video ref={videoRef} className={cn('w-full h-full object-cover', !on && 'hidden')} muted playsInline />
        <canvas ref={canvasRef} className="hidden" />
        {on && (
          <div className="pointer-events-none absolute inset-0 flex items-center justify-center">
            <div className={cn('w-44 h-44 border-2 rounded-xl', paused ? 'border-slate-400/60' : 'border-emerald-400/80')} />
          </div>
        )}
        {on && paused && (
          <div className="absolute bottom-2 left-2 right-2 text-center text-[11px] text-white bg-black/50 rounded px-2 py-1">
            Tạm dừng đọc — ghi nhận hoặc bỏ qua chi tiết đang mở để quét tiếp
          </div>
        )}
        {!on && (
          <div className="text-center text-slate-400 text-xs px-4">
            <CameraOff className="w-6 h-6 mx-auto mb-2 opacity-60" />
            Camera đang tắt
          </div>
        )}
      </div>
      <div className="flex flex-wrap gap-2">
        {!on ? (
          <button type="button" className={btnSecondary} onClick={() => start(camIdx)}>
            <Camera className="w-3.5 h-3.5" /> Mở camera
          </button>
        ) : (
          <button type="button" className={btnSecondary} onClick={stop}>
            <CameraOff className="w-3.5 h-3.5" /> Tắt camera
          </button>
        )}
        {on && cams.length > 1 && (
          <button
            type="button"
            className={btnSecondary}
            onClick={() => {
              const n = (camIdx + 1) % cams.length;
              setCamIdx(n);
              start(n);
            }}
          >
            <RefreshCw className="w-3.5 h-3.5" /> Đổi camera
          </button>
        )}
      </div>
      {err && <div className="text-[11px] text-amber-800 bg-amber-50 border border-amber-200 rounded-lg px-3 py-2 leading-relaxed">{err}</div>}
    </div>
  );
}
