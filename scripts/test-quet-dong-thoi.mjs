// Kiểm thử HAI NGƯỜI QUÉT CÙNG LÚC (save_scans 0029) trên Supabase THỬ NGHIỆM.
// Người 1 = quản trị viên đầu tiên; người 2 = tài khoản thử MSNV 99990002 (chức vụ Nhân viên, giao công đoạn Kho THCK, Cắt Laser THCK),
// tạo bằng nv_create rồi xóa khi xong. Mỗi lần quét là một giao dịch riêng như giao diện, giữ khóa thêm một chút để các lần quét chen nhau.
//   1. Chi tiết SL/ĐH 10: 2 người × 12 lần quét 1 cái cùng lúc → đúng 10 lần được ghi, 14 lần bị chặn "Vượt SL/ĐH", lũy kế = 10.
//   2. Chi tiết SL/ĐH 10: 2 người cùng quét 6 cái → đúng 1 người được ghi, lũy kế = 6.
//   3. Hai bước (Kho, Cắt) quét song song → mỗi bước đúng 10, không bước nào vượt SL/ĐH (không chặn nhảy cóc, như hệ thống cũ).
// Dọn dẹp: xóa tiến độ, chuyển giao, chi tiết, LSX thử, tài khoản thử; bảng đếm STT đưa về như cũ nếu không ai khác tạo LSX.
// Mật khẩu lấy từ SUPABASE_DB_PASSWORD trong .env.local — không in ra.
// Cách dùng: node scripts/test-quet-dong-thoi.mjs
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import pg from 'pg';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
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
  password, ssl: { rejectUnauthorized: false }, max: 12, connectionTimeoutMillis: 20000, application_name: 'test-quet-dong-thoi',
});
const MS = '99990002';
const EMAIL = `${MS}@nhanvien.vn`;
const PO = `TEST-QUET-${Date.now()}`;
const checks = [];
const ok = (v, t, extra = '') => { checks.push([v, t]); console.log(`  ${v ? 'ĐẠT     ' : 'KHÔNG ĐẠT'}  ${t}${extra ? ` — ${extra}` : ''}`); };

async function as(uid, sql, params = []) {
  const c = await pool.connect();
  try {
    await c.query('begin');
    await c.query("select set_config('request.jwt.claims', $1, true)", [JSON.stringify({ sub: uid, role: 'authenticated' })]);
    const r = await c.query(sql, params);
    await c.query('select pg_sleep(0.03)');            // giữ khóa thêm một chút cho lần quét khác phải chờ
    await c.query('commit');
    return r.rows[0];
  } catch (e) {
    try { await c.query('rollback'); } catch { /* bỏ qua */ }
    throw e;
  } finally { c.release(); }
}
const scan = (uid, item, stage, qty) =>
  as(uid, 'select public.save_scans($1::jsonb) as r', [JSON.stringify([{ item_id: item, stage, visit: 1, qty }])]);
const cum = async (item, stage) => Number((await pool.query('select public.v81_cum($1, $2, 1) as q', [item, stage])).rows[0].q);
const raw = async (item, stage) => Number((await pool.query(
  'select coalesce(sum(qty), 0) as q from public.progress where item_id = $1 and stage = $2', [item, stage])).rows[0].q);

let ym; let n0; let lsx; let u2;
async function main() {
  const admin = (await pool.query(
    "select id from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1")).rows[0]?.id;
  if (!admin) throw new Error('Cần một quản trị viên đang hoạt động');
  await pool.query('delete from auth.users where email = $1', [EMAIL]);
  ym = (await pool.query('select public.lsx_ym() as ym')).rows[0].ym;
  n0 = Number((await pool.query('select last from public.lsx_seq where yyyymm = $1', [ym])).rows[0]?.last || 0);

  // Chuẩn bị: người 2, LSX, 3 chi tiết
  u2 = (await as(admin, 'select public.nv_create($1::jsonb) as r',
    [JSON.stringify({ msnv: MS, full_name: 'Người quét thử', plant: 'THCK', cv: 'nv' })])).r.id;
  await pool.query("update public.profiles set must_change_pw = false, stages = array['Kho THCK', 'Cắt Laser THCK'] where id = $1", [u2]);
  lsx = (await as(admin, 'select public.lsx_issue($1::jsonb, null, auth.uid(), public.cfg_me()) as r', [JSON.stringify({ plant: 'THCK', line: 'CKXD', kind: 'L', po: PO })])).r.code;
  await pool.query("update public.lsx_plan set duyet = 'PHAT_HANH' where code = $1", [lsx]); // từ 0040 LSX nháp không quét được
  const mk = async (no) => (await pool.query(
    `insert into public.items (lsx, po, item_no, part_code, part_name, qty_required, steps, delivery_date)
     values ($1, $2, $3, $4, 'Chi tiết quét đồng thời', 10, '["Kho THCK","Cắt Laser THCK","Chấn THCK"]'::jsonb, current_date + 7) returning id`,
    [lsx, PO, String(no), `TQDT-${no}`])).rows[0].id;
  const [i1, i2, i3] = [await mk(1), await mk(2), await mk(3)];
  console.log(`Người 1 = quản trị viên, người 2 = MSNV ${MS}. LSX thử ${lsx}.\n`);

  // 1. 24 lần quét 1 cái cùng lúc
  console.log('1. Hai người × 12 lần quét 1 cái cùng lúc vào chi tiết SL/ĐH 10 (Kho THCK)');
  const s1 = await Promise.allSettled(Array.from({ length: 24 }, (_, k) => scan(k % 2 ? u2 : admin, i1, 'Kho THCK', 1)));
  const good1 = s1.filter((x) => x.status === 'fulfilled').length;
  const over1 = s1.filter((x) => x.status === 'rejected' && /Vượt SL\/ĐH/.test(x.reason?.message)).length;
  const other1 = s1.filter((x) => x.status === 'rejected' && !/Vượt SL\/ĐH/.test(x.reason?.message));
  ok(good1 === 10, 'đúng 10 lần được ghi', `${good1}`);
  ok(over1 === 14 && other1.length === 0, '14 lần còn lại bị chặn "Vượt SL/ĐH"', other1[0]?.reason?.message || `${over1}`);
  ok(await raw(i1, 'Kho THCK') === 10 && await cum(i1, 'Kho THCK') === 10, 'lũy kế Kho THCK = 10 (bảng tiến độ và bảng cộng sẵn khớp nhau)');
  const byUser = (await pool.query('select user_id, sum(qty)::int as q from public.progress where item_id = $1 group by 1', [i1])).rows;
  ok(byUser.length === 2, 'cả hai người đều có lần được ghi', byUser.map((r) => `${r.user_id === admin ? 'QTV' : MS}: ${r.q}`).join(', '));

  // 2. Cùng quét 6 cái
  console.log('\n2. Hai người cùng lúc quét 6 cái vào chi tiết SL/ĐH 10');
  const s2 = await Promise.allSettled([scan(admin, i2, 'Kho THCK', 6), scan(u2, i2, 'Kho THCK', 6)]);
  ok(s2.filter((x) => x.status === 'fulfilled').length === 1, 'đúng 1 người được ghi, người kia bị chặn',
    s2.filter((x) => x.status === 'rejected').map((x) => x.reason?.message.slice(0, 60)).join(''));
  ok(await raw(i2, 'Kho THCK') === 6, 'lũy kế = 6, không phải 12');

  // 3. Bước trước và bước sau cùng lúc (không chặn nhảy cóc — như hệ thống cũ): mỗi bước chặn vượt SL/ĐH riêng
  console.log('\n3. Kho THCK và Cắt Laser THCK cùng nhận 7 lần quét 2 cái song song (SL/ĐH 10)');
  const jobs = [];
  for (let k = 0; k < 7; k++) {
    jobs.push(scan(admin, i3, 'Kho THCK', 2));
    jobs.push(scan(u2, i3, 'Cắt Laser THCK', 2));
  }
  const s3 = await Promise.allSettled(jobs);
  const bad3 = s3.filter((x) => x.status === 'rejected' && !/Vượt SL\/ĐH/.test(x.reason?.message));
  const kho = await raw(i3, 'Kho THCK'); const cat = await raw(i3, 'Cắt Laser THCK');
  ok(bad3.length === 0, 'chỉ bị chặn vì vượt SL/ĐH, không lỗi khác', bad3[0]?.reason?.message || '');
  ok(kho === 10 && cat === 10, `mỗi bước đúng 10 (Kho ${kho}, Cắt ${cat})`);
  ok(await cum(i3, 'Kho THCK') === 10 && await cum(i3, 'Cắt Laser THCK') === 10, 'bảng cộng sẵn khớp');
}

async function cleanup() {
  const c = await pool.connect();
  try {
    await c.query('begin');
    if (lsx) {
      await c.query('delete from public.bb_scan where pid in (select p.id from public.progress p join public.items i on i.id = p.item_id where i.lsx = $1)', [lsx]);
      await c.query('delete from public.handover where item_id in (select id from public.items where lsx = $1)', [lsx]);
      await c.query('delete from public.progress where item_id in (select id from public.items where lsx = $1)', [lsx]);
      await c.query('delete from public.items where lsx = $1', [lsx]);
      await c.query('delete from public.lsx_summary where lsx = $1', [lsx]);
      await c.query('delete from public.lsx_plan where code = $1', [lsx]);
      const rw = await c.query('update public.lsx_seq set last = $2, updated_at = now() where yyyymm = $1 and last = $3', [ym, n0, n0 + 1]);
      if (n0 === 0 && rw.rowCount === 1) await c.query('delete from public.lsx_seq where yyyymm = $1 and last = 0', [ym]);
    }
    const du = await c.query('delete from auth.users where email = $1', [EMAIL]);
    await c.query('commit');
    console.log(`\nDọn dẹp: xóa LSX thử ${lsx || '—'} và ${du.rowCount} tài khoản thử; bảng đếm STT đưa về ${n0}.`);
  } catch (e) {
    await c.query('rollback'); console.log(`Dọn dẹp lỗi: ${e.message}`);
  } finally { c.release(); }
}

main()
  .catch((e) => { ok(false, `Lỗi: ${e.message}`); })
  .finally(async () => {
    await cleanup();
    await pool.end();
    const bad = checks.filter(([v]) => !v).length;
    console.log(`Kết quả: ${checks.length - bad} đạt, ${bad} không đạt.`);
    process.exit(bad ? 1 : 0);
  });
