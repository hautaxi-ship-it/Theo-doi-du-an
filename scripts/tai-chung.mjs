// Phần dùng chung của các bài thử tải (CHỈ Supabase thử nghiệm). Mật khẩu lấy từ .env.local — không in ra.
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import pg from 'pg';

export const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
export const env = {};
for (const l of readFileSync(join(ROOT, '.env.local'), 'utf8').replace(/^\uFEFF/, '').split(/\r?\n/)) {
  const m = l.match(/^\s*([A-Z_]+)\s*=\s*(.*)$/);
  if (m) env[m[1]] = m[2].trim().replace(/^(["'])(.*)\1$/, '$2');
}
export const ADMIN = "(select id from public.profiles where role = 'admin' and not locked and not must_change_pw and email not like '9999%' order by email limit 1)";
export async function moDb() {
  const db = new pg.Client({ host: 'aws-1-ap-northeast-2.pooler.supabase.com', port: 5432, database: 'postgres', user: 'postgres.qnsmwytsbkoufmrpyvmd', password: env.SUPABASE_DB_PASSWORD, ssl: { rejectUnauthorized: false } });
  await db.connect();
  return db;
}
/** Chạy trong một giao dịch với vai quản trị viên (đủ quyền gọi các hàm SQL) */
export async function voiQuanTri(db, fn) {
  await db.query('begin');
  try {
    await db.query(`select set_config('request.jwt.claims', json_build_object('sub', ${ADMIN}, 'role', 'authenticated')::text, true)`);
    const r = await fn();
    await db.query('commit');
    return r;
  } catch (e) {
    await db.query('rollback');
    throw e;
  }
}
/** Số dòng của mọi bảng public + tài khoản: so trước / sau để chắc chắn đã dọn sạch */
export async function demBang(db) {
  const t = (await db.query("select tablename from pg_tables where schemaname = 'public' order by 1")).rows.map((r) => r.tablename);
  const q = t.map((n) => `select '${n}' as t, count(*)::int as n from public."${n}"`).concat("select 'auth.users', count(*)::int from auth.users").join(' union all ');
  return Object.fromEntries((await db.query(q)).rows.map((r) => [r.t, r.n]));
}
export const khacBang = (a, b) => Object.keys(a).filter((k) => a[k] !== b[k]).map((k) => `${k}: ${a[k]} → ${b[k]}`);
