// Đo tốc độ màn hình Kế hoạch với dữ liệu lớn (CHỈ Supabase thử nghiệm).
//   node scripts/test-lsx-toc-do.mjs nap   : 2.000 LSX, 20.000 chi tiết, 100.000 dòng tiến độ (tháng giả 209901, không đụng bộ đếm STT)
//   node scripts/test-lsx-toc-do.mjs do    : đo thời gian các hàm mà trang gọi (đăng nhập thật, qua API)
//   node scripts/test-lsx-toc-do.mjs don   : xóa sạch và so số dòng mọi bảng với lúc trước khi nạp
import { createClient } from '@supabase/supabase-js';
import { existsSync, readFileSync, unlinkSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { ROOT, demBang, env, khacBang, moDb, voiQuanTri } from './tai-chung.mjs';

const TAG = 'TEST-TOCDO';
const EMAIL = '99991099@nhanvien.vn';
const MOC = join(ROOT, 'scripts', '.toc-do-truoc.json');
const che = process.argv[2];
const db = await moDb();
const giay = (t) => ((Date.now() - t) / 1000).toFixed(1) + ' s';

async function nap() {
  if (existsSync(MOC)) throw new Error('Đã nạp rồi: chạy "don" trước');
  writeFileSync(MOC, JSON.stringify(await demBang(db)));
  let t = Date.now();
  await voiQuanTri(db, async () => {
    await db.query('select public.nv_create($1::jsonb)', [JSON.stringify({ msnv: '99991099', full_name: 'Thử tốc độ', plant: 'TBCD', cv: 'kh' })]);
    await db.query("update public.profiles set must_change_pw = false, role = 'admin' where email = $1", [EMAIL]);
    const cus = (await db.query(`insert into public.customer (node_id, code, name) select min(id), $1, 'Khách thử tốc độ' from public.customer_node returning id`, [TAG])).rows[0].id;
    // 500 PO × 4 hạng mục; mỗi LSX nối 2 hạng mục của một PO
    await db.query(`insert into public.po (customer_id, po_no, po_date, plant)
      select $1, '${TAG}-' || lpad(g::text, 4, '0'), current_date - 30, (array['THCK','NMK','TBCD'])[1 + g % 3] from generate_series(0, 499) g`, [cus]);
    await db.query(`insert into public.po_line (po_id, seq, name, qty, unit, due)
      select p.id, n, 'Hạng mục ' || n, 100, 'cái', current_date + 10 + (p.id % 90)::int from public.po p cross join generate_series(1, 4) n where p.po_no like '${TAG}-%'`);
    await db.query(`
      create temp table tl on commit drop as
      select g, (g / 4) as pi, (g % 4) / 2 as nua, (array['THCK','NMK','TBCD'])[1 + (g / 4) % 3] as plant,
             (array['THCK','NMK','TBCD'])[1 + (g / 4) % 3] || '-SMRM-209901-' || lpad((g + 1)::text, 4, '0') || '-L' as code
        from generate_series(0, 1999) g`);
    await db.query(`insert into public.lsx_plan (code, yyyymm, seq, plant, line, kind, po, po_id, order_name, src, duyet, start_date, due_date, created_name)
      select t.code, '209901', t.g + 1, t.plant, 'SMRM', 'L', p.po_no, p.id, 'Đơn thử ' || t.g, 'PO', 'PHAT_HANH', current_date - 20, current_date + 40, 'Thử tốc độ'
        from tl t join public.po p on p.po_no = '${TAG}-' || lpad(t.pi::text, 4, '0')`);
    await db.query(`insert into public.lsx_po_line (lsx_code, line_id, qty, due)
      select t.code, l.id, 10, l.due from tl t join public.po p on p.po_no = '${TAG}-' || lpad(t.pi::text, 4, '0')
        join public.po_line l on l.po_id = p.id and (l.seq - 1) / 2 = t.nua`);
    await db.query(`insert into public.lsx_lich (lsx_code, line_id, stage, seq, start_date, end_date)
      select k.lsx_code, k.line_id, s.stage, s.n, current_date - 20 + (s.n * 8)::int, current_date - 14 + (s.n * 8)::int
        from public.lsx_po_line k join public.lsx_plan x on x.code = k.lsx_code and x.yyyymm = '209901'
        cross join unnest(array['Cắt Laser THCK','Chấn THCK','Cắt Plasma TBCD','Hàn KCT TBCD','Sơn TBCD']) with ordinality s(stage, n)`);
  });
  console.log('LSX + PO + lịch:', giay(t));
  t = Date.now();
  for (let a = 0; a < 2000; a += 200) {
    await voiQuanTri(db, () => db.query(`insert into public.items (lsx, po, po_line_id, item_no, part_code, part_name, qty_required, qty_per_product, steps)
      select x.code, x.po, k.line_id, k.rn || '.' || n, 'CT-' || k.rn || '-' || n, 'Chi tiết thử', 20, 2,
             '["Cắt Laser THCK","Chấn THCK","Cắt Plasma TBCD","Hàn KCT TBCD","Sơn TBCD"]'::jsonb
        from public.lsx_plan x
        join (select lsx_code, line_id, row_number() over (partition by lsx_code order by line_id) rn from public.lsx_po_line) k on k.lsx_code = x.code
        cross join generate_series(1, 5) n
       where x.yyyymm = '209901' and x.seq > $1 and x.seq <= $1 + 200`, [a]));
  }
  console.log('20.000 chi tiết:', giay(t));
  t = Date.now();
  for (let a = 0; a < 2000; a += 100) {
    await voiQuanTri(db, () => db.query(`insert into public.progress (item_id, stage, qty, visit)
      select i.id, s.stage, greatest(1, 18 - s.n * 3), 1 from public.items i join public.lsx_plan x on x.code = i.lsx
        cross join lateral jsonb_array_elements_text(i.steps) with ordinality s(stage, n)
       where x.yyyymm = '209901' and x.seq > $1 and x.seq <= $1 + 100`, [a]));
    if (a % 500 === 400) console.log(`  tiến độ ${(a + 100) * 50} dòng · ${giay(t)}`);
  }
  await db.query('analyze');
  console.log('100.000 dòng tiến độ:', giay(t));
  const n = (await db.query(`select (select count(*) from public.lsx_plan where yyyymm = '209901') lsx, (select count(*) from public.items where po like '${TAG}-%') ct,
    (select count(*) from public.progress p join public.items i on i.id = p.item_id where i.po like '${TAG}-%') td, pg_size_pretty(pg_database_size('postgres')) db`)).rows[0];
  console.log('đã nạp:', JSON.stringify(n));
}

async function don() {
  await db.query("set statement_timeout = '300s'"); // xóa hàng trăm nghìn dòng: vượt giới hạn mặc định
  const t = Date.now();
  const codes = (await db.query("select code from public.lsx_plan where yyyymm = '209901'")).rows.map((r) => r.code);
  const ids = (await db.query(`select id::text from public.items where po like '${TAG}-%'`)).rows.map((r) => r.id);
  for (let a = 0; a < ids.length; a += 500) {
    const lo = ids.slice(a, a + 500);
    await voiQuanTri(db, async () => {
      await db.query('delete from public.progress where item_id = any($1::uuid[])', [lo]);
      await db.query('delete from public.items where id = any($1::uuid[])', [lo]);
    });
  }
  await db.query('delete from public.sync_deleted where id::text = any($1)', [ids]).catch((e) => console.log('sync_deleted:', e.message));
  await db.query('delete from public.lsx_plan where code = any($1)', [codes]);
  for (const [b, c] of [['lsx_summary', 'lsx'], ['lsx_stage', 'lsx'], ['lsx_history', 'lsx'], ['prog_day', null]]) {
    if (c) await db.query(`delete from public.${b} where ${c} = any($1)`, [codes]).catch(() => {});
    else await db.query(`delete from public.${b} where q = 0`);
  }
  await db.query(`delete from public.po where po_no like '${TAG}-%'`);
  await db.query('delete from public.customer where code = $1', [TAG]);
  await db.query('delete from auth.users where email = $1', [EMAIL]);
  await db.query('select public.lsx_cd_lam_moi()'); // bảng tính sẵn bỏ phần của LSX đã xóa
  await db.query('vacuum analyze');
  if (existsSync(MOC)) {
    const khac = khacBang(JSON.parse(readFileSync(MOC, 'utf8')), await demBang(db)).filter((x) => !x.includes('lsx_cd_')); // lsx_cd_* chỉ là bảng tính sẵn
    console.log(khac.length ? 'CÒN KHÁC: ' + khac.join(', ') : 'ĐÃ SẠCH: số dòng mọi bảng như trước khi nạp', '·', giay(t));
    if (!khac.length) unlinkSync(MOC);
  }
}

async function doTocDo() {
  const s = createClient(env.NEXT_PUBLIC_SUPABASE_URL, env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY, { auth: { persistSession: false } });
  const r = await s.auth.signInWithPassword({ email: EMAIL, password: '99991099123' });
  if (r.error) throw new Error(r.error.message);
  const hon = JSON.parse(process.argv[3] || 'null') || [['lsx_tq', {}], ['lsx_ds', { p: {} }], ['lsx_gantt', { p: { che: 'po' } }], ['lsx_can_tai', { p_tuan: 8 }], ['lsx_bang', {}]];
  for (const [fn, a] of hon) {
    const ms = [];
    let loi = '', kb = 0;
    for (let i = 0; i < 3; i++) {
      const t = performance.now();
      const x = await s.rpc(fn, a);
      ms.push(Math.round(performance.now() - t));
      if (x.error) loi = x.error.message;
      else kb = Math.round(JSON.stringify(x.data).length / 1024);
    }
    console.log(`${(fn + ' ' + JSON.stringify(a)).padEnd(40)} ${ms.join(' / ')} ms · ${loi || kb + ' KB'}`);
  }
}

try {
  if (che === 'nap') await nap();
  else if (che === 'don') await don();
  else if (che === 'do') await doTocDo();
  else console.log('Dùng: nap | do | don');
} catch (e) {
  console.log('LỖI:', e.message);
  process.exitCode = 1;
}
await db.end();
process.exit();
