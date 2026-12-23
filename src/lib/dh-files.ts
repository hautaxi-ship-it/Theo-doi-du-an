'use client';

// Hồ sơ đính kèm: tải lên bucket riêng tư "dh" (quyền do RLS kiểm), mở bằng link có hạn.
// Giới hạn (dung lượng, kiểu tệp) lấy từ app_settings 'dh_files' — chỉ cấu hình ở MỘT chỗ.
import { getSupabase, loiTiengViet, rpc } from '@/lib/supabase';

export interface FileCfg {
  max_mb: number;
  quota_mb: number;
  warn_pct: number;
  link_seconds: number;
  types: Record<string, string>;
}

const ANH_TOI_DA = 2000; // cạnh dài nhất (px) sau khi nén

/** Nén ảnh JPG / PNG trước khi tải lên; trả nguyên tệp nếu nén không nhỏ hơn hoặc trình duyệt không đọc được */
async function nenAnh(file: File): Promise<{ blob: Blob; ext: string }> {
  const ext = (file.name.split('.').pop() || '').toLowerCase();
  if (!['jpg', 'jpeg', 'png'].includes(ext)) return { blob: file, ext };
  try {
    const bmp = await createImageBitmap(file);
    const k = Math.min(1, ANH_TOI_DA / Math.max(bmp.width, bmp.height));
    const c = document.createElement('canvas');
    c.width = Math.round(bmp.width * k);
    c.height = Math.round(bmp.height * k);
    const g = c.getContext('2d')!;
    g.fillStyle = '#fff';
    g.fillRect(0, 0, c.width, c.height);
    g.drawImage(bmp, 0, 0, c.width, c.height);
    const out = await new Promise<Blob | null>((ok) => c.toBlob(ok, 'image/jpeg', 0.82));
    return out && out.size < file.size ? { blob: out, ext: 'jpg' } : { blob: file, ext };
  } catch {
    return { blob: file, ext };
  }
}

export async function taiTep(ent: 'po' | 'bg' | 'bb', entId: number, file: File): Promise<void> {
  const cfg = await rpc<FileCfg>('dh_file_cfg');
  const goc = (file.name.split('.').pop() || '').toLowerCase();
  if (!cfg.types[goc]) throw new Error(`“${file.name}”: chỉ nhận PDF, JPG, PNG, XLSX, DOCX.`);
  const { blob, ext } = await nenAnh(file);
  if (blob.size > cfg.max_mb * 1048576) throw new Error(`“${file.name}” quá ${cfg.max_mb} MB.`);
  // không dùng crypto.randomUUID: điện thoại mở qua http trong mạng nội bộ không có hàm này
  const path = `${ent}/${entId}/${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}.${ext}`;
  const sb = getSupabase();
  const { error } = await sb.storage.from('dh').upload(path, blob, { contentType: cfg.types[ext] });
  if (error) throw new Error(loiTiengViet(error));
  try {
    await rpc('dh_file_add', { p: { ent, ent_id: entId, kind: 'FILE', path, name: file.name } });
  } catch (e) {
    await sb.storage.from('dh').remove([path]);
    throw e;
  }
}

export async function moTep(path: string): Promise<void> {
  // mở cửa sổ trước để trình duyệt không chặn
  const w = window.open('', '_blank');
  try {
    const cfg = await rpc<FileCfg>('dh_file_cfg');
    const { data, error } = await getSupabase().storage.from('dh').createSignedUrl(path, cfg.link_seconds);
    if (error) throw new Error(loiTiengViet(error));
    if (w) {
      w.opener = null;
      w.location.href = data.signedUrl;
    } else window.location.href = data.signedUrl;
  } catch (e) {
    w?.close();
    throw e;
  }
}

export async function xoaHoSo(id: number): Promise<void> {
  const r = await rpc<{ path: string | null }>('dh_file_del', { p_id: id });
  if (r.path) await getSupabase().storage.from('dh').remove([r.path]);
}
