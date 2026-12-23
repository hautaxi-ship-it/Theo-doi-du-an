// Kiểm thử ĐỒNG THỜI cấp số thứ tự LSX (0025 lsx_create) trên Supabase THỬ NGHIỆM.
// Mở nhiều kết nối, gọi lsx_create song song (đóng vai quản trị viên đầu tiên, giống giao diện),
// mỗi giao dịch giữ khóa thêm một chút trước khi commit để các lệnh thật sự chen nhau.
// Kiểm: không trùng số, không lỗ hổng (đúng n0+1 … n0+N), mã UNIQUE.
// Dọn dẹp: xóa các LSX thử (PO = TEST-SONG-SONG-…) và đưa bảng đếm tháng về số cũ NẾU không ai khác tạo LSX trong lúc chạy.
// (Chỉ dữ liệu thử trên máy thử nghiệm mới được đưa bảng đếm về như cũ; dữ liệu thật thì số không bao giờ cấp lại.)
// Mật khẩu lấy từ SUPABASE_DB_PASSWORD trong .env.local — không in ra.
// Cách dùng: node scripts/test-lsx-seq.mjs [số lệnh, mặc định 50] [số kết nối, mặc định 10]
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import pg from 'pg';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const N = Number(process.argv[2] || 50);
const CONN = Number(process.argv[3] || 10);

function envLocal(name) {
  const text = readFileSync(join(ROOT, '.env.local'), 'utf8').replace(/^\uFEFF/, '');
  for (const raw of text.split(/\r?\n/)) {
    const m = raw.match(/^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)\s*$/);
    if (m && m[1] === name) return m[2].replace(/^(["'])(.*)\1$/, '$2');
  }
  return undefined;
}

const password = envLocal('SUPABASE_DB_PASSWORD');
if (!password) { console.log('Thiếu SUPABASE_DB_PASSWORD trong .env.local. Dừng.'); process.exit(2); }
const pool = new pg.Pool({
  host: 'aws-1-ap-northeast-2.pooler.supabase.com', port: 5432, database: 'postgres', user: 'postgres.qnsmwytsbkoufmrpyvmd',
  password, ssl: { rejectUnauthorized: false }, max: CONN, connectionTimeoutMillis: 20000, application_name: 'test-lsx-seq',
});

const PO = `TEST-SONG-SONG-${Date.now()}`;
const KINDS = ['L', 'M'];
const COMBOS = [['TBCD', 'SMRM'], ['THCK', 'CKXD'], ['NMK', 'MOLD'], ['TBCD', 'TBNN'], ['THCK', 'THUG']];

async function main() {
  const admin = (await pool.query(
    "select id from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1")).rows[0]?.id;
  if (!admin) throw new Error('Cần một quản trị viên đang hoạt động');
  const claims = JSON.stringify({ sub: admin, role: 'authenticated' });
  const ym = (await pool.query('select public.lsx_ym() as ym')).rows[0].ym;
  const n0 = Number((await pool.query('select last from public.lsx_seq where yyyymm = $1', [ym])).rows[0]?.last || 0);
  console.log(`Tháng ${ym}: số đã cấp trước khi thử = ${n0}. Gọi ${N} lệnh lsx_create song song qua ${CONN} kết nối…`);

  // LSX nguồn PO phải chọn hạng mục của PO đã nhập (0032): tạo khách + PO thử, xóa ở bước dọn dẹp
  const cus = (await pool.query(`insert into public.customer (node_id, code, name)
    select min(id), $1, 'Khách thử song song' from public.customer_node returning id`, [PO])).rows[0].id;
  const poid = (await pool.query(`insert into public.po (customer_id, po_no, po_date, plant)
    values ($1, $2, current_date, 'TBCD') returning id`, [cus, PO])).rows[0].id;
  const lid = (await pool.query(`insert into public.po_line (po_id, seq, name, qty, unit, due)
    values ($1, 1, 'Hạng mục thử', 1000000, 'cái', current_date + 90) returning id`, [poid])).rows[0].id;

  const one = async (i) => {
    const c = await pool.connect();
    try {
      await c.query('begin');
      await c.query("select set_config('request.jwt.claims', $1, true)", [claims]);
      const [plant, line] = COMBOS[i % COMBOS.length];
      const r = await c.query('select public.lsx_create($1::jsonb) as r',
        [JSON.stringify({ plant, line, kind: KINDS[i % 2], po: PO, note: 'kiểm thử song song', lines: [{ line_id: lid, qty: 1 }] })]);
      await c.query('select pg_sleep(0.02)');          // giữ khóa thêm một chút cho các lệnh khác phải chờ
      await c.query('commit');
      return r.rows[0].r;
    } catch (e) {
      try { await c.query('rollback'); } catch { /* bỏ qua */ }
      throw e;
    } finally { c.release(); }
  };

  const t0 = Date.now();
  const settled = await Promise.allSettled(Array.from({ length: N }, (_, i) => one(i)));
  const ok = settled.filter((s) => s.status === 'fulfilled').map((s) => s.value);
  const bad = settled.filter((s) => s.status === 'rejected');
  console.log(`Xong sau ${((Date.now() - t0) / 1000).toFixed(1)} giây: ${ok.length} thành công, ${bad.length} lỗi.`);
  for (const b of bad.slice(0, 5)) console.log(`  Lỗi: ${b.reason?.message}`);

  const seqs = ok.map((r) => Number(r.seq)).sort((a, b) => a - b);
  const codes = new Set(ok.map((r) => r.code));
  const dup = seqs.filter((s, i) => i > 0 && s === seqs[i - 1]);
  const expected = Array.from({ length: N }, (_, i) => n0 + 1 + i);
  const gaps = expected.filter((s) => !seqs.includes(s));
  const last = Number((await pool.query('select last from public.lsx_seq where yyyymm = $1', [ym])).rows[0]?.last || 0);
  const inDb = Number((await pool.query('select count(*)::int as n from public.lsx_plan where po = $1', [PO])).rows[0].n);

  const checks = [
    ['Mọi lệnh đều thành công', bad.length === 0],
    ['Không trùng số thứ tự', dup.length === 0],
    ['Không trùng mã LSX', codes.size === ok.length],
    [`Không lỗ hổng: đủ ${n0 + 1} … ${n0 + N}`, gaps.length === 0 && seqs.length === N],
    [`Bảng đếm = ${n0 + N}`, last === n0 + N],
    [`Đủ ${N} dòng lsx_plan trong cơ sở dữ liệu`, inDb === N],
  ];
  console.log('\nKết quả:');
  for (const [t, v] of checks) console.log(`  ${v ? 'ĐẠT     ' : 'KHÔNG ĐẠT'}  ${t}`);
  if (dup.length) console.log(`  Số trùng: ${dup.join(', ')}`);
  if (gaps.length) console.log(`  Số thiếu: ${gaps.slice(0, 20).join(', ')}`);
  console.log(`  Ví dụ: ${ok.slice(0, 3).map((r) => r.code).join(', ')}`);

  // Dọn dẹp
  const c = await pool.connect();
  try {
    await c.query('begin');
    const del = await c.query('delete from public.lsx_plan where po = $1', [PO]);
    await c.query("delete from public.dh_log where ent = 'po' and ent_id = $1", [poid]);
    await c.query('delete from public.po where id = $1', [poid]);
    await c.query('delete from public.customer where id = $1', [cus]);
    const rw = await c.query('update public.lsx_seq set last = $2, updated_at = now() where yyyymm = $1 and last = $3', [ym, n0, n0 + N]);
    if (n0 === 0 && rw.rowCount === 1) await c.query('delete from public.lsx_seq where yyyymm = $1 and last = 0', [ym]);
    await c.query('commit');
    console.log(`\nDọn dẹp: xóa ${del.rowCount} LSX thử; bảng đếm ${rw.rowCount === 1 ? `đưa về ${n0}` : 'GIỮ NGUYÊN (có người khác tạo LSX trong lúc thử)'}.`);
  } catch (e) {
    await c.query('rollback'); console.log(`Dọn dẹp lỗi: ${e.message}`);
  } finally { c.release(); }

  await pool.end();
  process.exit(checks.every(([, v]) => v) ? 0 : 1);
}

main().catch(async (e) => { console.log(`Lỗi: ${e.message}`); try { await pool.end(); } catch { /* bỏ qua */ } process.exit(1); });
