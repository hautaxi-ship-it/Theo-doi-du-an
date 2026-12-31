// Nhãn QR chi tiết (0059) — chuyển nguyên từ hệ thống cũ (BaoCaoTienDoSanXuat/web/core/chunks/chunk-25CCF601.js):
//  · Nội dung QR: "LSX | Mục | Mã CT | Tên chi tiết | SL/ĐH" (ký tự | xuống dòng tab trong dữ liệu đổi thành khoảng trắng) — màn hình Quét đọc được.
//  · Cỡ nhãn mặc định 60 × 35 mm, QR 26 mm, lề 1,5 mm, 203 dpi; cài đặt chung ở app_settings 'label' (app_boot.settings.label).
//  · QR làm tròn để mỗi ô vuông là số nguyên chấm in → nét sắc, dễ quét. Chữ tự thu nhỏ cho vừa khung.
//  · SL trên mỗi nhãn mặc định = số còn chờ làm (lbl_qty); nhập SL nhỏ hơn thì tách thành nhiều nhãn; in lại được tới SL/ĐH.
import qrcode from 'qrcode-generator';
import { dim2 } from '@/lib/bom/doc-bom';

export interface LabelItem {
  id: string;
  lsx: string;
  po: string;
  item_no: string;
  part_code: string;
  part_name: string | null;
  qty: number;
  sp: number | null;
  rem: number;               // số còn in mặc định (lbl_qty của data_page)
  order_name: string | null;
  material?: string | null;
  dim_l?: string | null;
  dim_w?: string | null;
  dim_t?: string | null;
  shape?: string | null;
  dn?: string | null;
  dt?: string | null;
  tech_note?: string | null;
  receiver?: string | null;
  steps: string[];
}

export const LABEL_FIELDS = ['lsx', 'po', 'item_no', 'part_code', 'order_name', 'part_name', 'qty_per_product', 'qty_required', 'receiver', 'spec', 'tech_note'] as const;
export type LabelField = (typeof LABEL_FIELDS)[number];
export const LABEL_FIELD_NAME: Record<LabelField, string> = {
  lsx: 'LSX', po: 'PO', item_no: 'Mục', part_code: 'Mã chi tiết', order_name: 'Tên đơn hàng', part_name: 'Tên chi tiết',
  qty_per_product: 'SL/SP', qty_required: 'SL/ĐH', receiver: 'Đơn vị nhận', spec: 'Vật liệu & kích thước', tech_note: 'Ghi chú kỹ thuật',
};
const SHORT: Record<LabelField, string> = {
  lsx: 'LSX', po: 'PO', item_no: 'Mục', part_code: 'Mã', part_name: 'Tên', qty_per_product: 'SL/SP', qty_required: 'SL/ĐH',
  receiver: 'KH', spec: 'QC', tech_note: 'GC', order_name: 'ĐH',
};

/** Cài đặt nhãn như lưu trong app_settings 'label' (chuỗi, giống hệ thống cũ) */
export interface LabelCfgRaw {
  lw: string; lh: string; lq: string; lp: string; ldpi: string; llay: string; lfs: string; lfg: string; lcode: string; lbh: string;
  fl: LabelField[]; ord: LabelField[]; on: boolean;
}
export const LABEL_DEFAULT: LabelCfgRaw = {
  lw: '60', lh: '35', lq: '26', lp: '1.5', ldpi: '203', llay: 'auto', lfs: '', lfg: '', lcode: 'qr', lbh: '12',
  fl: ['lsx', 'po', 'part_code', 'qty_required'], ord: [...LABEL_FIELDS], on: true,
};
export function labelCfgRaw(v: unknown): LabelCfgRaw {
  const e = (v && typeof v === 'object' ? v : {}) as Record<string, unknown>;
  const n: LabelCfgRaw = { ...LABEL_DEFAULT, fl: LABEL_DEFAULT.fl.slice(), ord: LABEL_DEFAULT.ord.slice() };
  for (const k of ['lw', 'lh', 'lq', 'lp', 'ldpi', 'llay', 'lfs', 'lfg', 'lcode', 'lbh'] as const) if (e[k] != null) n[k] = String(e[k]);
  const okF = (x: unknown): x is LabelField => (LABEL_FIELDS as readonly string[]).includes(String(x));
  if (Array.isArray(e.fl)) n.fl = e.fl.filter(okF);
  if (Array.isArray(e.ord)) {
    const r = e.ord.filter(okF);
    n.ord = [...r, ...LABEL_FIELDS.filter((s) => !r.includes(s))];
  }
  if (typeof e.on === 'boolean') n.on = e.on;
  return n;
}
export interface LabelCfg {
  w: number; h: number; q: number; pad: number; dpi: number; lay: string; fs: number; fg: number; code: 'qr' | 'bar'; bh: number; stg: boolean; fl: LabelField[];
}
export function labelCfg(t: LabelCfgRaw): LabelCfg {
  return {
    w: +t.lw, h: +t.lh, q: +t.lq, pad: +t.lp, dpi: +t.ldpi, lay: t.llay, fs: +t.lfs || 0, fg: +t.lfg || 0,
    code: t.lcode === 'bar' ? 'bar' : 'qr', bh: +t.lbh || 12, stg: t.on, fl: t.ord.filter((e) => t.fl.includes(e)),
  };
}

const clean = (t: unknown) => String(t ?? '').replace(/[|\r\n\t]+/g, ' ').replace(/\s+/g, ' ').trim();
const numS = (t: unknown) => {
  const e = Number(t);
  return t !== '' && t != null && Number.isFinite(e) ? String(e) : clean(t);
};
export const QR_PARTS = ['LSX', 'Mục', 'Mã CT', 'Tên chi tiết', 'SL/ĐH'];
/** Nội dung QR — đúng định dạng màn hình Quét đọc */
export const qrPayload = (t: Pick<LabelItem, 'lsx' | 'item_no' | 'part_code' | 'part_name' | 'qty'>) =>
  [clean(t.lsx), clean(t.item_no), clean(t.part_code), clean(t.part_name), numS(t.qty)].join(' | ');
/** Nội dung barcode Code 128 (ngắn) */
export const barPayload = (t: Pick<LabelItem, 'lsx' | 'item_no' | 'part_code' | 'id'>) => {
  const e = [t.lsx, t.item_no, t.part_code].map(clean).join('|');
  return /^[\x20-\x7e]{5,48}$/.test(e) ? e : String(t.id ?? '').replace(/-/g, '').slice(0, 12).toLowerCase();
};

interface Code { svg: string; size: number; h?: number; md: number; N: number; dot: number; bar?: boolean }
function qrSvg(text: string, mm: number, dpi: number): Code {
  const r = qrcode(0, 'M');
  r.addData(unescape(encodeURIComponent(text)));
  r.make();
  const s = r.getModuleCount(), q = 2, N = s + 2 * q, dot = 25.4 / dpi;
  const md = Math.max(1, Math.floor(mm / N / dot + 1e-6));
  let d = '';
  for (let y = 0; y < s; y++) {
    let x = 0;
    while (x < s) {
      if (r.isDark(y, x)) {
        let g = x;
        while (g < s && r.isDark(y, g)) g++;
        d += `M${x + q} ${y + q}h${g - x}v1h${x - g}z`;
        x = g;
      } else x++;
    }
  }
  return {
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${N} ${N}" preserveAspectRatio="none" shape-rendering="crispEdges"><path d="${d}" fill="#000"/></svg>`,
    size: N * md * dot, md, N, dot,
  };
}
const C128 = '212222,222122,222221,121223,121322,131222,122213,122312,132212,221213,221312,231212,112232,122132,122231,113222,123122,123221,223211,221132,221231,213212,223112,312131,311222,321122,321221,312212,322112,322211,212123,212321,232121,111323,131123,131321,112313,132113,132311,211313,231113,231311,112133,112331,132131,113123,113321,133121,313121,211331,231131,213113,213311,213131,311123,311321,331121,312113,312311,332111,314111,221411,431111,111224,111422,121124,121421,141122,141221,112214,112412,122114,122411,142112,142211,241211,221114,413111,241112,134111,111242,121142,121241,114212,124112,124211,411212,421112,421211,212141,214121,412121,111143,111341,131141,114113,114311,411113,411311,113141,114131,311141,411131,211412,211214,211232,2331112'.split(',');
function barSvg(text: string, w: number, h: number, dpi: number): Code {
  const r = [104];
  let s = 104;
  for (let b = 0; b < text.length; b++) {
    const m = text.charCodeAt(b) - 32;
    r.push(m);
    s += m * (b + 1);
  }
  r.push(s % 103, 106);
  const pat = r.map((b) => C128[b]).join('');
  const tot = Array.from(pat).reduce((b, m) => b + +m, 0), qz = 10, N = tot + 2 * qz, dot = 25.4 / dpi;
  const md = Math.max(1, Math.floor(w / N / dot + 1e-6)), size = N * md * dot;
  let d = '', g = qz;
  Array.from(pat).forEach((b, m) => {
    const f = +b;
    if (m % 2 === 0) d += `M${g} 0h${f}v1h${-f}z`;
    g += f;
  });
  return {
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${N} 1" preserveAspectRatio="none" shape-rendering="crispEdges"><path d="${d}" fill="#000"/></svg>`,
    size, h, md, N, dot, bar: true,
  };
}

const stripH = (t: LabelCfg) => (t.stg ? Math.min(7, Math.max(4.5, (t.h - 2 * t.pad) * 0.2)) : 0);
interface Geo { lay: 'h' | 'v'; qx: number; qy: number; tx: number; ty: number; tw: number; th: number; c2?: boolean; sh: number; sx: number; sy: number; sw: number }
function geometry(t: LabelCfg, e: number, n: number): Geo {
  const r = stripH(t), s = t.w - 2 * t.pad, i = t.h - 2 * t.pad - (r ? r + 1.5 : 0);
  let h = t.lay;
  const strip = { sh: r, sx: t.pad, sy: t.h - t.pad - r, sw: s };
  if (t.code === 'bar') {
    return { lay: 'v', qx: t.pad + (s - e) / 2, qy: t.pad, tx: t.pad, ty: t.pad + n + 1.5, tw: s, th: Math.max(0, i - n - 1.5), c2: t.fl.length >= 4, ...strip };
  }
  if (h === 'auto') h = s - e - 1.5 >= 16 || i - e - 1.5 < 8 ? 'h' : 'v';
  return h === 'h'
    ? { lay: 'h', qx: t.pad, qy: t.pad + (i - e) / 2, tx: t.pad + e + 1.5, ty: t.pad, tw: Math.max(0, s - e - 1.5), th: i, ...strip }
    : { lay: 'v', qx: t.pad + (s - e) / 2, qy: t.pad, tx: t.pad, ty: t.pad + e + 1.5, tw: s, th: Math.max(0, i - e - 1.5), ...strip };
}

export const labelRem = (t: LabelItem) => t.rem || t.qty;
/** SL trên mỗi nhãn: 1 … SL/ĐH (in lại được quá số còn lại) */
export const labelPer = (t: LabelItem, e: unknown) => {
  const n = Math.floor(Number(e));
  return Math.max(1, Math.min(t.qty, n > 0 ? n : labelRem(t)));
};
/** Tách số cần in thành từng nhãn */
export function labelSplit(t: LabelItem, e: unknown): number[] {
  const n = labelRem(t), o = labelPer(t, e);
  if (o >= n) return [o];
  const r: number[] = [];
  for (let s = n; s > 0; s -= o) r.push(Math.min(o, s));
  return r;
}

const esc = (t: unknown) => String(t ?? '').replace(/[&<>"']/g, (e) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[e] as string);
const NF = new Intl.NumberFormat('vi-VN');
const fmt = (t: number) => NF.format(t);
const str = (t: unknown) => (t == null ? '' : String(t).trim());
const SPEC: [keyof LabelItem, string][] = [['material', 'Vật liệu'], ['dim_l', 'Dài'], ['dim_w', 'Rộng'], ['dim_t', 'Dày'], ['shape', 'Hình/Hộp'], ['dn', 'Dn'], ['dt', 'DT']];
const hasSpec = (t: LabelItem) => SPEC.some(([e]) => str(t[e]));
const dims = (t: LabelItem) => [t.dim_l, t.dim_w, t.dim_t].map(dim2).filter(Boolean).join('×');
const specText = (t: LabelItem) =>
  [str(t.material), dims(t), dim2(t.shape), str(t.dn) && 'Dn ' + dim2(t.dn), str(t.dt) && 'DT ' + dim2(t.dt)].filter(Boolean).join(' · ');

function labelHtml(t: LabelItem, e: LabelCfg, n: Code, o: Geo, fs: number, a: number | null, recv: (x: string | null | undefined) => string) {
  const h = e.stg ? t.steps : [];
  const line = (k: LabelField) => {
    if (k === 'tech_note' || k === 'order_name') return str(t[k]) ? `<div>${SHORT[k]}: <b>${esc(t[k])}</b></div>` : '';
    if (k === 'spec') return hasSpec(t) ? `<div>${SHORT[k]}: <b>${esc(specText(t))}</b></div>` : '';
    const d = k === 'qty_required' ? `${fmt(a ?? t.qty)}/${fmt(t.qty)}` : esc(k === 'qty_per_product' ? t.sp || 1 : k === 'receiver' ? recv(t.receiver) : (t as unknown as Record<string, unknown>)[k]);
    return `<div>${SHORT[k]}: <b>${d}</b></div>`;
  };
  return (
    `<div class="lbl" style="width:${e.w}mm;height:${e.h}mm"><span class="qr" style="left:${o.qx}mm;top:${o.qy}mm;width:${n.size}mm;height:${n.h || n.size}mm">${n.svg}</span>` +
    `<div class="tx${o.c2 ? ' c2' : ''}" style="left:${o.tx}mm;top:${o.ty}mm;width:${o.tw}mm;height:${o.th}mm;font-size:${fs}pt"><div class="in">${e.fl.map(line).join('')}</div></div>` +
    (o.sh
      ? `<div class="sg" style="left:${o.sx}mm;top:${o.sy}mm;width:${o.sw}mm;height:${o.sh}mm">${
          h.length ? `<span class="sgt">CĐ:&nbsp;<b>${h.map((x, d) => `<span class="st">${esc(x)}${d < h.length - 1 ? '&nbsp;→' : ''}</span>`).join(' ')}</b></span>` : ''
        }</div>`
      : '') +
    '</div>'
  );
}
function fitStrips(t: HTMLElement, e: LabelCfg) {
  let n = 0;
  t.querySelectorAll<HTMLElement>('.sg').forEach((o) => {
    const r = o.querySelector<HTMLElement>('.sgt');
    if (!r) return;
    const ok = () => r.scrollWidth <= o.clientWidth + 1 && r.offsetHeight <= o.clientHeight + 1;
    let i = e.fg || 12;
    r.style.fontSize = i + 'pt';
    if (!e.fg) while (!ok() && i > 4) {
      i -= 0.25;
      r.style.fontSize = i + 'pt';
    }
    if (!ok()) n++;
  });
  return n;
}
const fits = (t: HTMLElement) => t.scrollHeight <= t.clientHeight + 1 && t.scrollWidth <= t.clientWidth + 1;

/** CSS nhãn — dùng cho cả khung xem trước và trang in */
export const LABEL_CSS =
  '.lbl{position:relative;overflow:hidden;background:#fff;color:#000;box-sizing:border-box;font-family:Arial,Helvetica,sans-serif;break-inside:avoid;page-break-after:always}' +
  '.lbl:last-child{page-break-after:auto}.lbl .qr{position:absolute;display:block}.lbl .qr svg{width:100%;height:100%;display:block}' +
  '.lbl .tx{position:absolute;overflow:hidden;line-height:1.15;display:flex;align-items:center}.lbl .tx .in{width:100%;word-break:break-word}' +
  '.lbl .tx.c2 .in{display:grid;grid-template-columns:1fr 1fr;column-gap:1mm}.lbl .tx b{font-weight:700}' +
  '.lbl .sg{position:absolute;overflow:hidden;border-top:0.2mm solid #000;display:flex;align-items:center;white-space:nowrap}.lbl .sgt{line-height:1.1}' +
  '.measuring .lbl{outline:1px dashed #94a3b8;margin:0 0 2mm}';

export interface LabelWarn { m: string; e?: boolean }
export interface LabelBuild { err?: string; W: LabelWarn[]; n: number; html: string; cfg?: LabelCfg; plan: { i: LabelItem; a: number }[] }

/**
 * Dựng nhãn vào khung đo (box, phần tử đã gắn vào trang) — trả về HTML các nhãn, số nhãn và cảnh báo (giống hệt hệ thống cũ).
 * per: id → SL trên mỗi nhãn người dùng nhập.
 */
export function buildLabels(box: HTMLElement, items: LabelItem[], n: LabelCfg, per: Record<string, unknown>, recv: (x: string | null | undefined) => string): LabelBuild {
  const W: LabelWarn[] = [];
  const empty = { W, n: 0, html: '', plan: [] };
  if (!items.length) return { ...empty, err: 'Chọn ít nhất 1 mục để in' };
  if (!(n.w > 0 && n.h > 0 && n.q > 0) || n.pad < 0 || 2 * n.pad >= Math.min(n.w, n.h)) {
    return { ...empty, err: 'Kích thước nhãn, QR và lề chưa hợp lệ. Kiểm tra lại Rộng, Cao, QR và Lề trong Cài đặt nhãn.' };
  }
  const h = n.w - 2 * n.pad, c = n.h - 2 * n.pad - (stripH(n) ? stripH(n) + 1.5 : 0), bar = n.code === 'bar';
  const d = bar ? h : Math.min(n.q, h, c), bw = bar ? Math.max(3, Math.min(n.bh, c * 0.6)) : 0;
  if (bar && n.bh > c * 0.6 + 0.01) W.push({ m: `Chiều cao barcode ${n.bh} mm quá lớn so với nhãn, đã thu còn ${bw.toFixed(1)} mm để chừa chỗ cho chữ.` });
  if (!bar && n.q > d + 0.01) W.push({ m: `QR ${n.q} mm lớn hơn vùng in (${h.toFixed(1)}×${c.toFixed(1)} mm), đã tự thu nhỏ.` });
  const plan = items.flatMap((l) => labelSplit(l, per[l.id]).map((x) => ({ i: l, a: x })));
  if (plan.length > 1000) return { ...empty, err: `Sẽ sinh ${fmt(plan.length)} nhãn, quá nhiều. Hãy tăng số lượng trên mỗi nhãn.` };
  const over = items.filter((l) => l.rem > 0 && labelPer(l, per[l.id]) > l.rem).length;
  if (over) W.push({ m: `${over} dòng có SL trên nhãn lớn hơn số còn lại (in lại nhãn). Kiểm tra trước khi in.` });
  const zero = items.filter((l) => !l.rem).length;
  if (zero) W.push({ m: `${zero} dòng đã hoàn thành hoặc không còn số lượng chờ làm ở bước của bạn, nhãn in đủ SL/ĐH.` });
  const codes = new Map(items.map((l) => [l.id, bar ? barSvg(barPayload(l), d, bw, n.dpi) : qrSvg(qrPayload(l), d, n.dpi)]));
  const m = codes.get(items[0].id) as Code;
  const f = geometry(n, m.size, bar ? bw : m.size);
  if (bar) {
    if (m.md < 2) W.push({ e: true, m: `Vạch hẹp của barcode chỉ ${m.md} chấm (${(m.md * m.dot).toFixed(2)} mm), khó quét. Hãy tăng độ rộng nhãn hoặc giảm lề.` });
    if (new Set(items.map(barPayload)).size < items.length) W.push({ e: true, m: 'Có chi tiết trùng mã barcode rút gọn, hãy dùng QR.' });
  } else if (Math.abs(m.size - d) > 0.3) {
    W.push({ m: `QR được làm tròn còn ${m.size.toFixed(2)} mm để mỗi ô vuông là ${m.md} chấm in nguyên (${n.dpi} dpi), nét QR sắc và dễ quét.` });
  }
  if (!bar && m.md < 3) W.push({ e: true, m: `Mỗi ô QR chỉ ${m.md} chấm (${(m.md * m.dot).toFixed(2)} mm), máy quét khó đọc. Hãy tăng kích thước QR hoặc giảm lề.` });
  if (f.tw < 10 && n.fl.length + (n.stg ? 1 : 0) > 0) W.push({ m: `Vùng chữ chỉ rộng ${f.tw.toFixed(1)} mm, chữ có thể rất nhỏ. Thử bố cục “QR trên, chữ dưới” hoặc nhãn rộng hơn.` });
  box.classList.add('measuring');
  const lenOf = (l: LabelItem, x: LabelField) =>
    String((x === 'qty_required' ? l.qty : x === 'qty_per_product' ? l.sp : x === 'spec' ? '' : (l as unknown as Record<string, unknown>)[x]) ?? '');
  const C = (l: LabelItem) => n.fl.reduce((x, B) => x + lenOf(l, B).length, 0);
  const longest = items.slice().sort((l, x) => C(x) - C(l)).slice(0, 5);
  let fs = n.fs || 11, fit = false;
  for (; fs >= 4; fs -= 0.25) {
    box.innerHTML = longest.map((l) => labelHtml(l, n, codes.get(l.id) as Code, f, fs, l.qty, recv)).join('');
    if (Array.from(box.querySelectorAll<HTMLElement>('.tx')).every(fits)) {
      fit = true;
      break;
    }
    if (n.fs) break;
  }
  if (!fit && !n.fs) {
    fs = 4;
    W.push({ e: true, m: 'Chữ không vừa nhãn ngay cả ở cỡ 4 pt. Hãy bớt nội dung hiển thị hoặc tăng kích thước nhãn.' });
  }
  box.innerHTML = plan.map((l) => labelHtml(l.i, n, codes.get(l.i.id) as Code, f, fs, l.a, recv)).join('');
  const D = Array.from(box.querySelectorAll<HTMLElement>('.tx')).filter((l) => !fits(l)).length;
  const H = fitStrips(box, n);
  if (D) W.push({ e: true, m: `${D} nhãn có chữ nội dung bị tràn khung${n.fs ? ' (đang đặt cỡ chữ cố định, hãy giảm cỡ hoặc để trống để tự động)' : ''}.` });
  if (H) W.push({ e: true, m: `${H} nhãn có dòng công đoạn không vừa khung đáy${n.fg ? ' (hãy giảm cỡ chữ công đoạn)' : ''}.` });
  const html = box.innerHTML;
  return { cfg: n, W, n: plan.length, html, plan };
}

/** Mở cửa sổ in: mỗi trang đúng một nhãn (@page = cỡ nhãn, không lề) */
export function printLabels(html: string, cfg: LabelCfg): boolean {
  const w = window.open('', '_blank', 'width=900,height=700');
  if (!w) return false;
  w.document.write(
    `<!doctype html><html lang="vi"><head><meta charset="utf-8"><title>In nhãn QR</title><style>@page{size:${cfg.w}mm ${cfg.h}mm;margin:0}html,body{margin:0;padding:0}${LABEL_CSS}.lbl{outline:none!important;margin:0!important}</style></head><body>${html}</body></html>`,
  );
  w.document.close();
  w.focus();
  setTimeout(() => {
    w.print();
  }, 300);
  return true;
}
