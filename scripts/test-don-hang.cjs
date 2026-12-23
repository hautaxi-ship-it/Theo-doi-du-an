// Kiểm thử Quản trị đơn hàng (0032) đi ĐÚNG đường giao diện: supabase-js + publishable key, đăng nhập thật, Storage thật.
// Tạo 3 tài khoản thử MSNV 9999002x, khách + PO thử, tải 1 tệp; chạy xong tự xóa. Mật khẩu DB lấy từ .env.local — không in ra.
// Chạy: node scripts/test-don-hang.cjs   (cần seed hoặc không đều được)
const fs = require('fs');
const path = require('path');
const pg = require('pg');
const { createClient } = require('@supabase/supabase-js');
const env = {};
for (const l of fs.readFileSync(path.join(__dirname, '..', '.env.local'), 'utf8').split(/\r?\n/)) {
  const m = l.match(/^\s*([A-Z_]+)\s*=\s*(.*)$/);
  if (m) env[m[1]] = m[2].replace(/^(["'])(.*)\1$/, '$2');
}
const db = new pg.Client({ host: 'aws-1-ap-northeast-2.pooler.supabase.com', port: 5432, database: 'postgres', user: 'postgres.qnsmwytsbkoufmrpyvmd', password: env.SUPABASE_DB_PASSWORD, ssl: { rejectUnauthorized: false } });
const USERS = [['99990021', 'khdh'], ['99990022', 'cu'], ['99990023', 'nv'], ['99990024', 'nv']];
const PW = 'ThuNghiem@2026';
let pass = 0, fail = 0;
const ok = (c, t, extra = '') => { c ? pass++ : fail++; console.log(`${c ? 'ĐẠT     ' : 'KHÔNG ĐẠT'} ${t}${extra ? ' — ' + extra : ''}`); };
const ADMIN = "(select id from public.profiles where role='admin' and not locked and email not like '9999%' order by email limit 1)";

async function dang_nhap(ms) {
  const s = createClient(env.NEXT_PUBLIC_SUPABASE_URL, env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY, { auth: { persistSession: false } });
  let r = await s.auth.signInWithPassword({ email: `${ms}@nhanvien.vn`, password: ms + '123' });
  if (r.error) throw new Error('đăng nhập ' + ms + ': ' + r.error.message);
  r = await s.rpc('pw_change', { p_old: ms + '123', p_new: PW });
  if (r.error) throw new Error('đổi mật khẩu ' + ms + ': ' + r.error.message);
  return s;
}

(async () => {
  await db.connect();
  const emails = USERS.map(([m]) => `${m}@nhanvien.vn`);
  await db.query('delete from auth.users where email = any($1)', [emails]);
  let po, cus, pth, khdh;
  try {
    for (const [ms, cv] of USERS) {
      await db.query('begin');
      await db.query(`select set_config('request.jwt.claims', json_build_object('sub', ${ADMIN}, 'role', 'authenticated')::text, true)`);
      await db.query('select public.nv_create($1::jsonb)', [JSON.stringify({ msnv: ms, full_name: 'Thử ' + ms, plant: 'TBCD', cv })]);
      await db.query('commit');
    }
    await db.query("update public.profiles set role = 'admin' where email = '99990024@nhanvien.vn'");
    khdh = await dang_nhap('99990021');
    const qt = await dang_nhap('99990024');
    const cu = await dang_nhap('99990022');
    const nv = await dang_nhap('99990023');

    const node = (await db.query('select min(id) as id from public.customer_node')).rows[0].id;
    let r = await khdh.rpc('kh_save', { p: { node_id: Number(node), code: 'TEST-E2E', name: 'Khách thử E2E' } });
    if (r.error) throw new Error(r.error.message);
    cus = r.data.id;
    r = await khdh.rpc('po_save', { p: { customer_id: cus, po_no: 'TEST-E2E-PO', po_date: '2026-12-01', plant: 'TBCD', lines: [{ name: 'Hạng mục', qty: '2', unit: 'cái', price_usd: '7654321', due: '2027-03-01' }] } });
    ok(!r.error, 'CV kế hoạch đơn hàng tạo PO', r.error?.message);
    po = r.data.id;
    const g = await khdh.rpc('po_get', { p_id: po });
    ok(g.data?.value_usd === 15308642, 'Có po.gia: thấy giá trị');
    for (const fn of [['po_get', { p_id: po }], ['po_list', { p: {} }], ['kh_tree', {}], ['dh_tong_quan', {}], ['giao_hang_list', {}]]) {
      const x = await cu.rpc(fn[0], fn[1]);
      ok(!x.error && !/7654321|15308642/.test(JSON.stringify(x.data)), `Không có po.gia: ${fn[0]} không trả số tiền`, x.error?.message);
    }
    let t = await cu.from('po_line').select('price_usd');
    ok(!!t.error, 'Không đọc thẳng được bảng po_line', t.error?.message);

    pth = `po/${po}/e2e-${Date.now()}.pdf`;
    const pdf = new Blob(['%PDF-1.4\n%thu\n'], { type: 'application/pdf' });
    let u = await cu.storage.from('dh').upload(pth, pdf, { contentType: 'application/pdf' });
    ok(!!u.error, 'NV cung ứng (không sửa PO) không tải được tệp vào PO', u.error?.message);
    u = await khdh.storage.from('dh').upload(pth, pdf, { contentType: 'application/pdf' });
    ok(!u.error, 'CV đơn hàng tải tệp lên', u.error?.message);
    r = await khdh.rpc('dh_file_add', { p: { ent: 'po', ent_id: po, kind: 'FILE', path: pth, name: 'po.pdf' } });
    ok(!r.error, 'Ghi nhận hồ sơ', r.error?.message);
    u = await khdh.storage.from('dh').upload(`po/${po}/e2e-loai-sai.txt`, new Blob(['x'], { type: 'text/plain' }), { contentType: 'text/plain' });
    ok(!!u.error, 'Kiểu tệp ngoài danh sách bị chặn', u.error?.message);
    u = await khdh.storage.from('dh').upload(`po/${po}/e2e-qua-lon.pdf`, new Blob([Buffer.alloc(11 * 1048576)], { type: 'application/pdf' }), { contentType: 'application/pdf' });
    ok(!!u.error, 'Tệp quá 10 MB bị chặn', u.error?.message);

    let l = await cu.storage.from('dh').createSignedUrl(pth, 60);
    ok(!l.error && (await fetch(l.data.signedUrl)).status === 200, 'Người có quyền xem PO mở được tệp bằng link có hạn', l.error?.message);
    l = await nv.storage.from('dh').createSignedUrl(pth, 60);
    ok(!!l.error, 'Người không có quyền xem PO không tạo được link', l.error?.message);
    const dl = await nv.storage.from('dh').download(pth);
    ok(!!dl.error, 'Người không có quyền xem PO không tải được tệp', dl.error?.message);
    const pub = await fetch(`${env.NEXT_PUBLIC_SUPABASE_URL}/storage/v1/object/public/dh/${pth}`);
    ok(pub.status >= 400, 'Không có đường dẫn công khai', String(pub.status));

    r = await khdh.rpc('dh_file_del', { p_id: (await khdh.rpc('po_get', { p_id: po })).data.files[0].id });
    const rm = await khdh.storage.from('dh').remove([r.data?.path]);
    ok(!r.error && !rm.error && rm.data.length === 1, 'Xóa hồ sơ xóa cả tệp', r.error?.message || rm.error?.message);

    // tệp mồ côi sau khi PO bị xóa (đường đi của “Xóa toàn bộ dữ liệu demo”): chỉ quản trị viên dọn được
    const mo = `po/${po}/e2e-mo-coi-${Date.now()}.pdf`;
    await khdh.storage.from('dh').upload(mo, pdf, { contentType: 'application/pdf' });
    await db.query('delete from public.po where id = $1', [po]);
    const k = await khdh.storage.from('dh').remove([mo]);
    ok((k.data?.length || 0) === 0, 'PO đã xóa: người thường không xóa được tệp mồ côi');
    const a = await qt.storage.from('dh').remove([mo]);
    ok(!a.error && a.data.length === 1, 'PO đã xóa: quản trị viên dọn được tệp', a.error?.message);
  } catch (e) {
    fail++;
    console.log('LỖI DỪNG: ' + e.message);
    try { await db.query('rollback'); } catch { /* bỏ qua */ }
  } finally {
    if (pth && khdh) await khdh.storage.from('dh').remove([pth]);
    if (po) {
      await db.query("delete from public.dh_file where ent = 'po' and ent_id = $1", [po]);
      await db.query("delete from public.dh_log where ent = 'po' and ent_id = $1", [po]);
      await db.query('delete from public.po where id = $1', [po]);
    }
    if (cus) {
      await db.query("delete from public.dh_log where ent = 'kh_cus' and ent_id = $1", [cus]);
      await db.query('delete from public.customer where id = $1', [cus]);
    }
    const del = await db.query('delete from auth.users where email = any($1)', [emails]);
    console.log(`\nDọn dẹp: xóa ${del.rowCount} tài khoản thử. Kết quả: ${pass} đạt, ${fail} không đạt.`);
    await db.end();
    process.exit(fail ? 1 : 0);
  }
})().catch((e) => { console.log('Lỗi: ' + e.message); process.exit(1); });
