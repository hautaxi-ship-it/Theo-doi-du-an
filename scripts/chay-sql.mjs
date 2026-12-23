// Chạy lần lượt các file SQL lên Supabase THỬ NGHIỆM (ke-hoach-sx-dev) qua Session pooler.
// Mật khẩu lấy từ SUPABASE_DB_PASSWORD trong .env.local — script KHÔNG in, KHÔNG ghi log giá trị này.
// Không chạy lại file nền 01 (chỉ chạy được trên project trống).
//
// Cách dùng:  node scripts/chay-sql.mjs                 (chạy 02, 03, 0000..0023, kiem_tra)
//             node scripts/chay-sql.mjs --tu 0007       (bỏ qua các file đứng trước file có tên chứa "0007")
//             node scripts/chay-sql.mjs --chi supabase/tests/lsx_seq.sql   (chỉ chạy đúng các file chỉ định)
import { readFileSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import pg from 'pg';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const PROJECT_REF = 'qnsmwytsbkoufmrpyvmd';
const HOSTS = ['aws-1-ap-northeast-2.pooler.supabase.com', 'aws-0-ap-northeast-2.pooler.supabase.com'];

function readEnvLocal(name) {
  let text;
  try { text = readFileSync(join(ROOT, '.env.local'), 'utf8'); } catch { return undefined; }
  for (const raw of text.replace(/^\uFEFF/, '').split(/\r?\n/)) {
    const m = raw.match(/^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)\s*$/);
    if (!m || m[1] !== name) continue;
    let v = m[2];
    if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) v = v.slice(1, -1);
    return v;
  }
  return undefined;
}

function fileList() {
  const mig = readdirSync(join(ROOT, 'supabase/migrations')).filter((f) => /^\d{4}_.*\.sql$/.test(f)).sort();
  return [
    'supabase/nen/02_supabase_patch_sg_v7_1.sql',
    'supabase/nen/03_supabase_patch_sg_v8.sql',
    ...mig.map((f) => `supabase/migrations/${f}`),
    'supabase/kiem_tra.sql',
  ];
}

async function connect(password) {
  for (const host of HOSTS) {
    const client = new pg.Client({
      host, port: 5432, database: 'postgres', user: `postgres.${PROJECT_REF}`, password,
      ssl: { rejectUnauthorized: false }, connectionTimeoutMillis: 15000,
      application_name: 'chay-sql (ke-hoach-sx-dev)',
    });
    try {
      await client.connect();
      console.log(`Đã kết nối: ${host}`);
      return client;
    } catch (e) {
      console.log(`Không kết nối được ${host}: ${e.message}`);
      try { await client.end(); } catch { /* bỏ qua */ }
    }
  }
  return null;
}

function printError(file, e) {
  console.log(`\n✖ LỖI ở file: ${file}`);
  console.log(`  Thông báo : ${e.message}`);
  for (const k of ['code', 'detail', 'hint', 'where', 'position']) if (e[k]) console.log(`  ${k.padEnd(9)} : ${e[k]}`);
  const txt = `${e.message} ${e.hint || ''} ${e.detail || ''}`;
  if (/storage\.buckets|Storage/i.test(txt)) {
    console.log('\n  → Lỗi liên quan Storage: vào Supabase › project ke-hoach-sx-dev › mục Storage (thanh bên trái),');
    console.log('    mở một lần cho Storage khởi tạo, rồi chạy lại:  node scripts/chay-sql.mjs --tu ' + file.split('/').pop().slice(0, 4));
  }
}

async function main() {
  const password = readEnvLocal('SUPABASE_DB_PASSWORD');
  if (!password) {
    console.log('Thiếu biến SUPABASE_DB_PASSWORD trong .env.local (dạng SUPABASE_DB_PASSWORD=...). Dừng.');
    process.exit(2);
  }
  let files = fileList();
  const j = process.argv.indexOf('--chi');
  if (j > 0) files = process.argv.slice(j + 1).filter((f) => !f.startsWith('--'));
  const i = process.argv.indexOf('--tu');
  if (i > 0 && process.argv[i + 1]) {
    const k = files.findIndex((f) => f.includes(process.argv[i + 1]));
    if (k < 0) { console.log(`Không tìm thấy file chứa "${process.argv[i + 1]}". Dừng.`); process.exit(2); }
    files = files.slice(k);
  }

  const client = await connect(password);
  if (!client) { console.log('Không kết nối được host nào. Dừng.'); process.exit(1); }

  let notices = [];
  client.on('notice', (n) => notices.push(`${n.severity || 'NOTICE'}: ${n.message}`));

  for (const file of files) {
    const sql = readFileSync(join(ROOT, file), 'utf8');
    notices = [];
    const t0 = Date.now();
    console.log(`\n▶ ${file}`);
    try {
      const res = await client.query(sql);
      for (const n of notices) console.log(`  ${n}`);
      console.log(`  ✔ Thành công (${((Date.now() - t0) / 1000).toFixed(1)} giây)`);
      if (file.endsWith('kiem_tra.sql')) {
        const last = Array.isArray(res) ? res[res.length - 1] : res;
        const rows = last?.rows || [];
        const w = Math.min(110, Math.max(...rows.map((r) => String(r.muc).length), 10));
        console.log(`\n  ${'Mục kiểm tra'.padEnd(w)}  Kết quả`);
        for (const r of rows) console.log(`  ${String(r.muc).padEnd(w)}  ${r.ket_qua}`);
        const bad = rows.filter((r) => r.ket_qua !== 'OK');
        console.log(`\n  Tổng: ${rows.length} dòng, OK ${rows.length - bad.length}, THIẾU ${bad.length}`);
      }
    } catch (e) {
      for (const n of notices) console.log(`  ${n}`);
      printError(file, e);
      await client.end();
      process.exit(1);
    }
  }
  await client.end();
  console.log('\nXong toàn bộ.');
}

main().catch((e) => { console.log(`Lỗi không mong đợi: ${e.message}`); process.exit(1); });
