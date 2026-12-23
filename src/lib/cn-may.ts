// Công nghệ máy — chuyển nguyên từ hệ thống cũ (BaoCaoTienDoSanXuat/web/modules/orders/chunk-C271BAAE.js):
//  · File thông số: sheet VATLIEU_QUYDOI (hàng 1 = nhóm vật liệu, dưới là các mác vật liệu) và KHANANG_CONGNGHE
//    (Công đoạn, Máy, Chiều dài nhỏ nhất, Chiều dài lớn nhất, Độ dày, Vật Liệu…). Lưu bằng cn_cfg_set (quyền data.cfg).
//  · Phân máy cho từng chi tiết ở từng công đoạn: đúng nhóm vật liệu, chiều dài trong khoảng, độ dày gần nhất (trong dung sai);
//    không có máy vừa chiều dài thì (nếu bật) lấy máy gần chiều dài nhất.
//  · Phiếu "QT.KTCN.KTSP/05-BM04 PHIẾU CÔNG NGHỆ MÁY": mỗi công đoạn × máy × LSX một phiếu.
import { dim2 } from '@/lib/bom/doc-bom';

export const CN_NO_MACHINE = 'Không có máy phù hợp';
export const CN_NO_MATGROUP = 'Chưa phân loại vật liệu';
export const CN_MISSING = 'Thiếu dữ liệu (Dài / Dày / Vật liệu)';
export const CN_NO_CFG = 'Chưa nạp file thông số cắt cơ';
export const CN_BAD = [CN_NO_MACHINE, CN_NO_MATGROUP, CN_MISSING, CN_NO_CFG];
export const CN_NO_STAGE = 'Chưa có công đoạn';
const VER = 2;
const LEGACY =
  'File thông số chưa có cột "Công đoạn" ở sheet KHANANG_CONGNGHE (file dạng cũ) nên không nạp. Cách sửa: chèn một cột ngay TRƯỚC cột "Máy", tiêu đề "Công đoạn", điền tên công đoạn của từng dòng máy (đúng tên ở Danh mục › Công đoạn), lưu rồi nạp lại; hoặc bấm "Tải file mẫu" để lấy mẫu mới.';

export interface CnRow { s: string; m: string; mn: number; mx: number; t: number; g: string[] }
export interface CnCfg { ver: number; tol: string; fb: number; mats: Record<string, string[]> | null; tbl: CnRow[]; skipped: string[]; fn: string; t: string }
export interface CnItem {
  id: string; lsx: string; po: string; item_no: string; part_code: string; part_name: string | null; material: string | null;
  dim_l: string | null; dim_w: string | null; dim_t: string | null; shape: string | null; dn: string | null; dt: string | null;
  mat_desc: string | null; qty: number; tech_note: string | null; order_name: string | null; steps: string[]; chain: string[];
}

export const cnEmpty = (): CnCfg => ({ ver: VER, tol: '', fb: 1, mats: null, tbl: [], skipped: [], fn: '', t: '' });
const fold = (t: unknown) => String(t ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[đĐ]/g, 'd').toLowerCase();
const sp = (t: unknown) => String(t ?? '').replace(/\s+/g, ' ').trim();
const key = (t: unknown) => fold(sp(t)).replace(/\s+/g, '');
export function cnNum(t: unknown): number | null {
  if (typeof t === 'number') return Number.isFinite(t) ? t : null;
  const n = String(t ?? '').trim().replace(/\s*mm$/i, '');
  return /^\d+([.,]\d+)?$/.test(n) ? parseFloat(n.replace(',', '.')) : null;
}
const nk = (t: unknown) => fold(sp(t)).replace(/\s+/g, ' ').trim();

/** Cấu hình đã lưu: file dạng cũ (không có cột Công đoạn) thì bỏ bảng máy */
export function cnLoad(t: Partial<CnCfg> | null | undefined): { cfg: CnCfg; legacy: boolean } {
  const tbl = Array.isArray(t?.tbl) ? t!.tbl : [];
  const legacy = tbl.length > 0 && (t!.ver !== VER || tbl.some((e) => !e || typeof e.s !== 'string' || !e.s));
  const e = { ...cnEmpty(), ...(t || {}) } as CnCfg;
  return { cfg: legacy ? { ...e, ver: VER, tbl: [], skipped: [] } : { ...e, ver: VER }, legacy };
}
export const cnStages = (t: CnCfg) => Array.from(new Set((t.tbl || []).map((n) => n.s).filter(Boolean)));

/** Đọc 2 sheet của file thông số. stages = danh mục công đoạn để khớp tên. */
export function cnParse(A: unknown[][], B: unknown[][], stages: string[] | null = null): { mats: Record<string, string[]>; tbl: CnRow[]; skipped: string[]; badStages: string[] } {
  const mats: Record<string, string[]> = {};
  (A[0] || []).forEach((c, M) => {
    const S = sp(c);
    if (!S) return;
    const v = new Set<string>(), N: string[] = [];
    A.slice(1).forEach((I) => {
      const y = sp(I[M]);
      if (y && !v.has(y)) {
        v.add(y);
        N.push(y);
      }
    });
    mats[S] = N;
  });
  if (!Object.keys(mats).length) throw new Error('Sheet VATLIEU_QUYDOI không có tiêu đề nhóm vật liệu ở hàng 1.');
  const grp = new Map(Object.keys(mats).map((c) => [fold(c).replace(/\s+/g, ' ').trim(), c]));
  const r = (B[0] || []).map((c) => fold(sp(c)));
  const find = (re: RegExp) => r.findIndex((M) => re.test(M));
  const l = r.findIndex((c) => /cong doan/.test(c)), a = r.indexOf('may'), p = find(/nho nhat/), u = find(/lon nhat/), f = find(/do day/);
  const m: number[] = [];
  r.forEach((c, M) => {
    if (/vat lieu/.test(c)) m.push(M);
  });
  if (a < 0 || p < 0 || u < 0 || f < 0 || !m.length) throw new Error('Sheet KHANANG_CONGNGHE thiếu tiêu đề cột (cần: Công đoạn, Máy, chiều dài nhỏ nhất, Chiều dài lớn nhất, Độ dày, Vật Liệu).');
  if (l < 0) throw new Error(LEGACY);
  const g = stages ? new Map(stages.map((c) => [nk(c), c])) : null;
  const tbl: CnRow[] = [], skipped: string[] = [], bad = new Set<string>();
  B.slice(1).forEach((c, M) => {
    if (!c.some(($) => String($ ?? '').trim() !== '')) return;
    const S = sp(c[l]), v = g ? g.get(nk(S)) || '' : S, N = sp(c[a]);
    const I = cnNum(c[p]), y = cnNum(c[u]), G = cnNum(c[f]);
    const O: string[] = [];
    m.forEach(($) => {
      const K = grp.get(fold(sp(c[$])).replace(/\s+/g, ' ').trim());
      if (K && !O.includes(K)) O.push(K);
    });
    const w: string[] = [];
    if (S) {
      if (!v) {
        w.push(`công đoạn "${S}" không có trong danh mục công đoạn`);
        bad.add(S);
      }
    } else w.push('thiếu công đoạn');
    if (!N) w.push('thiếu tên máy');
    if (I === null) w.push('Dài nhỏ nhất không phải số');
    if (y === null) w.push('Dài lớn nhất không phải số');
    if (G === null) w.push('Độ dày không phải số');
    if (!O.length) w.push('không có nhóm vật liệu');
    if (w.length || !v || I === null || y === null || G === null) {
      skipped.push('Dòng ' + (M + 2) + (N ? ' (' + N + ')' : '') + ': ' + w.join(', '));
      return;
    }
    tbl.push({ s: v, m: N, mn: Math.min(I, y), mx: Math.max(I, y), t: G, g: O });
  });
  return { mats, tbl, skipped, badStages: Array.from(bad) };
}
/** Dữ liệu 2 sheet để tải lại file thông số */
export function cnSheets(t: CnCfg): { A: unknown[][]; B: unknown[][] } {
  const n = t.mats || {}, e = Object.keys(n), s = Math.max(0, ...e.map((a) => n[a].length));
  const A: unknown[][] = [e];
  for (let a = 0; a < s; a++) A.push(e.map((p) => n[p][a] ?? ''));
  const r = Math.max(1, ...t.tbl.map((a) => a.g.length));
  const head = ['Công đoạn', 'Máy', 'Chiều dài nhỏ nhất', 'Chiều dài lớn nhất', 'Độ dày'];
  for (let a = 0; a < r; a++) head.push('Vật Liệu');
  return { A, B: [head, ...t.tbl.map((a) => [a.s, a.m, a.mn, a.mx, a.t, ...Array.from({ length: r }, (_, u) => a.g[u] || '')])] };
}
export function cnSample(stage = 'Cắt tấm'): { A: unknown[][]; B: unknown[][] } {
  return {
    A: [['Inox', 'Sắt'], ['SUS304', 'SS400'], ['SUS201', 'SPHC']],
    B: [['Công đoạn', 'Máy', 'Chiều dài nhỏ nhất', 'Chiều dài lớn nhất', 'Độ dày', 'Vật Liệu', 'Vật Liệu'], [stage, 'Máy cắt 1', 0, 2500, 1.5, 'Inox', 'Sắt'], [stage, 'Máy cắt 2', 0, 3000, 3, 'Sắt', '']],
  };
}

interface Idx { map: Map<string, string>; tbl: CnRow[]; by: Map<string, CnRow[]> }
function index(t: CnCfg): Idx {
  const map = new Map<string, string>();
  if (t.mats) Object.keys(t.mats).forEach((o) => (t.mats![o] || []).forEach((r) => {
    const i = key(r);
    if (i && !map.has(i)) map.set(i, o);
  }));
  const tbl = Array.isArray(t.tbl) ? t.tbl : [];
  const by = new Map<string, CnRow[]>();
  tbl.forEach((o) => {
    if (!by.has(o.s)) by.set(o.s, []);
    by.get(o.s)!.push(o);
  });
  return { map, tbl, by };
}
/** Máy cho một chi tiết ở công đoạn s */
function machineOf(t: CnItem, n: CnCfg, e: Idx, s?: string): string {
  const o = s === undefined ? e.tbl : e.by.get(s) || [];
  if (!o.length || !e.map.size) return CN_NO_CFG;
  const r = sp(t.material), i = cnNum(t.dim_l), l = cnNum(t.dim_t);
  if (!r || i === null || l === null) return CN_MISSING;
  const a = e.map.get(key(r));
  if (!a) return CN_NO_MATGROUP;
  let p: number | null = n.tol === '' || n.tol == null ? null : parseFloat(String(n.tol));
  if (p !== null && isNaN(p)) p = null;
  let u = Infinity, f: string[] = [];
  o.forEach((m) => {
    if (!m.g.includes(a) || i < m.mn || i > m.mx) return;
    const g = Math.abs(l - m.t);
    if (p !== null && g > p + 1e-9) return;
    if (g < u - 1e-9) {
      u = g;
      f = [];
    }
    if (Math.abs(g - u) <= 1e-9) f.push(m.m);
  });
  if (!f.length && n.fb) {
    const m = o.filter((g) => g.g.includes(a) && (p === null || Math.abs(l - g.t) <= p + 1e-9));
    if (m.length) {
      const g = Math.min(...m.map((c) => Math.abs(l - c.t)));
      const d = m.filter((c) => Math.abs(Math.abs(l - c.t) - g) <= 1e-9);
      const h = (c: CnRow) => (i < c.mn ? c.mn - i : i > c.mx ? i - c.mx : 0);
      const C = Math.min(...d.map(h));
      d.forEach((c) => {
        if (Math.abs(h(c) - C) <= 1e-9) f.push(c.m);
      });
    }
  }
  return f.length ? Array.from(new Set(f)).join(' / ') : CN_NO_MACHINE;
}
function machineCmp(t: Idx) {
  const pos = (e: string) => {
    const s = e.split(' / ')[0], o = t.tbl.findIndex((r) => r.m === s);
    return o < 0 ? 1e9 : o;
  };
  return (e: string, s: string) => {
    const o = CN_BAD.includes(e), r = CN_BAD.includes(s);
    return o !== r ? (o ? 1 : -1) : o ? CN_BAD.indexOf(e) - CN_BAD.indexOf(s) : pos(e) - pos(s) || e.localeCompare(s, 'vi', { numeric: true });
  };
}

export interface CnFilter { stg: Set<string>; stp: Set<number> }
export const CN_NO_FILTER: CnFilter = { stg: new Set(), stp: new Set() };
const sorted = (t: Iterable<number>) => Array.from(t).sort((n, e) => n - e);
const chainOf = (t: CnItem) => (t.chain && t.chain.length ? t.chain : t.steps || []);
const chainText = (t: CnItem) => chainOf(t).join(' › ');
const base = (t: string) => String(t).replace(/ \(lần \d+\)$/, '');
function stagesOf(t: CnItem, n: CnFilter): string[] {
  const e: string[] = [];
  const add = (r: string) => {
    if (r && !e.includes(r)) e.push(r);
  };
  const o = sorted(n.stp);
  if (o.length) {
    const r = chainOf(t);
    o.forEach((i) => {
      if (i > r.length) return;
      const l = base(r[i - 1]);
      if (!n.stg.size || n.stg.has(l)) add(l);
    });
  } else (t.steps || []).forEach((r) => (!n.stg.size || n.stg.has(r) ? add(r) : undefined));
  return e;
}

export interface CnGroup { key: string; s: string; m: string; cfg: boolean; items: CnItem[] }
export interface CnGroups { keys: string[]; by: Map<string, CnGroup>; stages: { s: string; cfg: boolean; keys: string[] }[]; unm: Map<string, number> }
export const cnGroupLabel = (t: { cfg: boolean; m: string; s: string }) => (t.cfg ? t.m : t.s + ' (không phân máy)');
const COLL = new Intl.Collator('vi', { numeric: true, sensitivity: 'base' });

/** Nhóm chi tiết theo công đoạn × máy. order = thứ tự công đoạn trong danh mục. */
export function cnGroup(t: CnItem[], n: CnCfg, e: CnFilter = CN_NO_FILTER, order: string[] = []): CnGroups {
  const o = index(n), by = new Map<string, CnGroup>(), unm = new Map<string, number>(), seen = new Set<string>();
  const add = (g: string, d: string, h: boolean, C: CnItem) => {
    const c = g + '¦' + d;
    if (!by.has(c)) by.set(c, { key: c, s: g, m: d, cfg: h, items: [] });
    by.get(c)!.items.push(C);
  };
  t.forEach((g) => {
    const d = stagesOf(g, e);
    if (!d.length && !e.stg.size && !e.stp.size) add(CN_NO_STAGE, '', false, g);
    d.forEach((h) => {
      if (!o.by.has(h)) return add(h, '', false, g);
      const C = machineOf(g, n, o, h);
      add(h, C, true, g);
      if (C === CN_NO_MATGROUP && !seen.has(g.id)) {
        seen.add(g.id);
        const c = sp(g.material);
        unm.set(c, (unm.get(c) || 0) + 1);
      }
    });
  });
  const p = (g: string) => (g === CN_NO_STAGE ? 2e9 : order.indexOf(g) < 0 ? 1e9 : order.indexOf(g));
  const u = Array.from(new Set(Array.from(by.values()).map((g) => g.s))).sort((g, d) => p(g) - p(d) || COLL.compare(g, d));
  const f = machineCmp(o);
  const stages = u.map((g) => {
    const d = Array.from(by.values()).filter((h) => h.s === g);
    return { s: g, cfg: d[0].cfg, keys: d.sort((h, C) => f(h.m, C.m)).map((h) => h.key) };
  });
  return { keys: stages.flatMap((g) => g.keys), by, stages, unm };
}

export interface CnCol { k: string; t: string; w: number; sort?: false; num?: true }
export const CN_COLS: CnCol[] = [
  { k: 'stt', t: 'STT', w: 36, sort: false }, { k: 'item_no', t: 'Mục', w: 44 }, { k: 'part_code', t: 'Mã CT', w: 90 }, { k: 'part_name', t: 'Tên chi tiết', w: 175 },
  { k: 'material', t: 'Vật liệu', w: 100 }, { k: 'dim_l', t: 'Dài', w: 54, num: true }, { k: 'dim_w', t: 'Rộng', w: 54, num: true }, { k: 'dim_t', t: 'Dày', w: 46, num: true },
  { k: 'shape', t: 'Hình/Hộp', w: 70 }, { k: 'dn', t: 'Dn', w: 46 }, { k: 'dt', t: 'Dt', w: 46 }, { k: 'mat_desc', t: 'Mô tả kỹ thuật vật tư', w: 130 },
  { k: 'qty', t: 'SL/ĐH', w: 54, num: true }, { k: 'chain', t: 'Công đoạn (toàn chuỗi)', w: 170 }, { k: 'tech_note', t: 'Ghi chú kỹ thuật', w: 130 },
];
const COL = Object.fromEntries(CN_COLS.map((t) => [t.k, t]));
export interface CnSort { k: string; dir: 1 | -1 }
function sortVal(t: CnItem, n: string): string | number | null {
  if (COL[n].num) return cnNum((t as unknown as Record<string, unknown>)[n]);
  const e = String((n === 'chain' ? chainText(t) : (t as unknown as Record<string, unknown>)[n]) ?? '').trim();
  return e === '' ? null : e;
}
export function cnSortRows(t: CnItem[], n: CnSort[]): CnItem[] {
  const e = t.map((s) => ({ it: s, k: n.map((o) => sortVal(s, o.k)) }));
  e.sort((s, o) => {
    for (let r = 0; r < n.length; r++) {
      const i = s.k[r], l = o.k[r], a = i == null, p = l == null;
      if (a || p) {
        if (a && p) continue;
        return a ? 1 : -1;
      }
      const u = COL[n[r].k].num ? (i as number) - (l as number) : COLL.compare(String(i), String(l));
      if (u) return n[r].dir * u;
    }
    return 0;
  });
  return e.map((s) => s.it);
}
/** Bấm tiêu đề cột: thêm sắp xếp tăng → giảm → bỏ */
export function cnToggleSort(t: CnSort[], n: string): CnSort[] {
  if (COL[n].sort === false) return [...t];
  const s = t.findIndex((r) => r.k === n), o = t.map((r) => ({ ...r }));
  if (s >= 0) {
    if (o[s].dir === 1) o[s].dir = -1;
    else o.splice(s, 1);
    return o;
  }
  return [...o, { k: n, dir: 1 }];
}
export function cnSortText(t: CnSort[]): string {
  return t.length ? t.map((n) => COL[n.k].t + (COL[n.k].num ? (n.dir > 0 ? ' ↑' : ' ↓') : n.dir > 0 ? ' A→Z' : ' Z→A')).join(' · ') : 'theo Mục';
}
/** Lọc chi tiết theo công đoạn / số bước */
export function cnFilterItems(t: CnItem[], n: CnFilter): CnItem[] {
  const e = sorted(n.stp);
  return t.filter((s) => {
    if (e.length) {
      const o = chainOf(s);
      return e.some((r) => r <= o.length && (!n.stg.size || n.stg.has(base(o[r - 1]))));
    }
    return n.stg.size ? (s.steps || []).some((o) => n.stg.has(o)) : true;
  });
}
export function cnFilterText(t: CnFilter): string {
  const n = Array.from(t.stg).join(', '), e = sorted(t.stp).map((s) => 'Bước ' + s).join(', ');
  return t.stg.size && !t.stp.size ? 'Công đoạn: ' + n : t.stg.size && t.stp.size ? 'Công đoạn ' + n + ' ở ' + e : t.stp.size ? 'Có ' + e : '';
}
/** Gợi ý chọn công đoạn (theo vị trí trung bình trong chuỗi) */
export function cnStageOptions(t: CnItem[]): { v: string; l: string; h: string }[] {
  const n = new Map<string, { n: number; p: number }>();
  t.forEach((e) => {
    const s = new Set<string>();
    (e.steps || []).forEach((o, r) => {
      if (s.has(o)) return;
      s.add(o);
      const i = n.get(o) || { n: 0, p: 0 };
      i.n++;
      i.p += r;
      n.set(o, i);
    });
  });
  return Array.from(n.entries()).sort((e, s) => e[1].p / e[1].n - s[1].p / s[1].n || e[0].localeCompare(s[0], 'vi')).map(([e, s]) => ({ v: e, l: e, h: s.n + ' chi tiết' }));
}
export function cnStepOptions(t: CnItem[]): { v: string; l: string; h: string }[] {
  let n = 0;
  const e: number[] = [], s: Record<string, number>[] = [];
  t.forEach((r) => {
    const i = chainOf(r);
    if (i.length > n) n = i.length;
    i.forEach((l, a) => {
      e[a] = (e[a] || 0) + 1;
      const p = (s[a] = s[a] || {}), u = base(l);
      p[u] = (p[u] || 0) + 1;
    });
  });
  const o: { v: string; l: string; h: string }[] = [];
  for (let r = 0; r < n; r++) {
    const i = s[r] || {};
    const l = Object.keys(i).sort((a, p) => i[p] - i[a]).slice(0, 3).join(', ');
    o.push({ v: String(r + 1), l: 'Bước ' + (r + 1), h: (e[r] || 0) + ' chi tiết · ' + l });
  }
  return o;
}
export const cnMachine = (t: { cfg: boolean; m: string }) => (t.cfg && t.m ? t.m : '—');

export interface CnJob { s: string; m: string; cfg: boolean; lsx: string; rows: CnItem[] }
/** Các phiếu: mỗi công đoạn × máy × LSX (bỏ các nhóm đã ẩn) */
export function cnJobs(t: CnGroups, hidden: Set<string>, sort: CnSort[]): CnJob[] {
  const s: CnJob[] = [];
  t.keys.forEach((o) => {
    if (hidden.has(o)) return;
    const r = t.by.get(o)!, i = new Map<string, CnItem[]>();
    r.items.forEach((l) => {
      if (!i.has(l.lsx)) i.set(l.lsx, []);
      i.get(l.lsx)!.push(l);
    });
    Array.from(i.keys()).sort(COLL.compare).forEach((l) => s.push({ s: r.s, m: r.m, cfg: r.cfg, lsx: l, rows: cnSortRows(i.get(l)!, sort) }));
  });
  return s;
}
const DIMS = ['dim_l', 'dim_w', 'dim_t', 'shape', 'dn', 'dt'];
export function cnCell(t: CnItem, n: string, e: number): string {
  if (n === 'stt') return String(e + 1);
  if (n === 'chain') return chainText(t);
  const s = (t as unknown as Record<string, unknown>)[n];
  return s == null ? '' : DIMS.includes(n) ? dim2(s) : String(s);
}
const noFilter = (t: string) => t || 'không lọc (mọi công đoạn trong chuỗi)';
/** Các dòng đầu phiếu (cho Excel) */
export function cnHeadLines(j: CnJob, sortText: string, flt: string): string[] {
  const a = j.rows[0];
  return [
    'TÊN ĐƠN HÀNG: ' + (a?.order_name || ''),
    'LỆNH SẢN XUẤT: ' + j.lsx + (a?.po ? ' · PO: ' + a.po : ''),
    'CÔNG ĐOẠN: ' + j.s + ' · MÁY: ' + cnMachine(j) + ' · ' + j.rows.length + ' chi tiết',
    'Sắp xếp: ' + sortText + ' · Lọc: ' + noFilter(flt),
  ];
}
/** Tên sheet Excel (≤ 31 ký tự, không trùng) */
export function cnSheetName(stage: string, machine: string, used: Set<string>): string {
  const s = (a: string) => String(a).replace(/[\\/?*[\]:]/g, ' ').replace(/\s+/g, ' ').trim();
  const o = s(machine).slice(0, 14);
  let r = (s(stage).slice(0, 30 - o.length) + '-' + o).slice(0, 31) || 'Phieu';
  const i = r;
  let l = 1;
  while (used.has(r.toLowerCase())) {
    const a = '~' + ++l;
    r = i.slice(0, 31 - a.length) + a;
  }
  used.add(r.toLowerCase());
  return r;
}
const esc = (t: unknown) => String(t ?? '').replace(/[&<>"']/g, (n) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[n] as string);
/** Trang in các phiếu (A4 ngang / dọc) */
export function cnPrintHtml(jobs: CnJob[], sortText: string, flt: string, portrait: boolean, cols: CnCol[] = CN_COLS): string {
  const o = cols.reduce((l, a) => l + a.w, 0);
  const css = `@page{size:A4 ${portrait ? 'portrait' : 'landscape'};margin:8mm}*{box-sizing:border-box}body,table,th,td{font-family:"Times New Roman",Times,"Liberation Serif",serif}body{margin:0;font:12px/1.3 "Times New Roman",Times,"Liberation Serif",serif;color:#000}section{page-break-after:always}section:last-child{page-break-after:auto}table{width:100%;border-collapse:collapse;table-layout:fixed}th,td{border:1px solid #000;padding:3px 4px;word-wrap:break-word;overflow-wrap:anywhere;vertical-align:top}th{background:#eee;font-weight:700}thead{display:table-header-group}tr{page-break-inside:avoid}th.ttl{background:#fff;text-align:left;border:0;padding:0 0 6px}.fm{font-size:10px;text-align:right}.t1{font-size:16px;font-weight:800;text-align:center;margin:2px 0 6px}.bx{display:flex;flex-wrap:wrap;gap:4px 18px;font-weight:400}.mc{font-weight:800;font-size:13px}.sd{font-weight:400;font-size:9.5px;color:#333;margin-top:3px}td.r{text-align:right}`;
  const one = (l: CnJob) => {
    const a = l.rows[0];
    const head =
      `<tr><th class="ttl" colspan="${cols.length}"><div class="fm">QT.KTCN.KTSP/05-BM04</div><div class="t1">PHIẾU CÔNG NGHỆ MÁY</div><div class="bx"><span>TÊN ĐƠN HÀNG: <b>${esc(a?.order_name)}</b></span><span>LỆNH SẢN XUẤT: <b>${esc(l.lsx)}</b>${a?.po ? ' · PO: ' + esc(a.po) : ''}</span><span class="mc">CÔNG ĐOẠN: ${esc(l.s)}</span><span class="mc">MÁY: ${esc(cnMachine(l))}</span><span>${l.rows.length} chi tiết</span></div><div class="sd">Sắp xếp: ${esc(sortText)} · Lọc: ${esc(noFilter(flt))}</div></th></tr><tr>` +
      cols.map((f) => `<th>${esc(f.t)}</th>`).join('') + '</tr>';
    const body = l.rows.map((f, m) => '<tr>' + cols.map((g) => `<td${g.num ? ' class="r"' : ''}>${esc(cnCell(f, g.k, m))}</td>`).join('') + '</tr>').join('');
    return `<section><table><colgroup>${cols.map((f) => `<col style="width:${((f.w / o) * 100).toFixed(2)}%">`).join('')}</colgroup><thead>${head}</thead><tbody>${body}</tbody></table></section>`;
  };
  return `<!doctype html><html lang="vi"><head><meta charset="utf-8"><title>In công nghệ máy</title><style>${css}</style></head><body>${jobs.map(one).join('')}</body></html>`;
}
