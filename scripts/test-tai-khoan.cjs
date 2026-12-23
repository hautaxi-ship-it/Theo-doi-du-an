// Kiểm thử luồng tài khoản MSNV (0026) trên Supabase THỬ NGHIỆM, đi đúng đường giao diện dùng:
// supabase-js + publishable key cho người dùng; pg (đóng vai quản trị viên đầu tiên) cho nv_create / nv_reset_pw / nv_set_lock / nv_update.
// Tạo tài khoản thử MSNV 99990001, chạy xong tự xóa. Mật khẩu DB lấy từ SUPABASE_DB_PASSWORD trong .env.local — không in ra.
// Chạy: node scripts/test-tai-khoan.cjs
const path = require('path');
const PROJ = path.join(__dirname, '..');
const req = (m) => require(m);
const fs = require('fs'); const pg = req('pg'); const { createClient } = req('@supabase/supabase-js');
const env = {}; for (const l of fs.readFileSync(PROJ + '/.env.local', 'utf8').split(/\r?\n/)) { const m = l.match(/^\s*([A-Z_]+)\s*=\s*(.*)$/); if (m) env[m[1]] = m[2].replace(/^(["'])(.*)\1$/, '$2'); }
const MS = '99990001', DEF = MS + '123', NEW = 'MatKhauMoi@2026', EMAIL = MS + '@nhanvien.vn';
const db = new pg.Client({ host: 'aws-1-ap-northeast-2.pooler.supabase.com', port: 5432, database: 'postgres', user: 'postgres.qnsmwytsbkoufmrpyvmd', password: env.SUPABASE_DB_PASSWORD, ssl: { rejectUnauthorized: false } });
const fresh = () => createClient(env.NEXT_PUBLIC_SUPABASE_URL, env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY, { auth: { persistSession: false } });
let pass = 0, fail = 0; const ok = (c, t, extra='') => { c ? pass++ : fail++; console.log(`${c ? 'ĐẠT     ' : 'KHÔNG ĐẠT'} ${t}${extra ? ' — ' + extra : ''}`); };
async function asAdmin(sql, args) {
  await db.query('begin');
  try {
    await db.query("select set_config('request.jwt.claims', json_build_object('sub',(select id from profiles where role='admin' and not locked order by email limit 1),'role','authenticated')::text, true)");
    const r = await db.query(sql, args); await db.query('commit'); return r.rows[0];
  } catch (e) { await db.query('rollback'); throw e; }
}
(async () => {
  await db.connect();
  await db.query("delete from auth.users where email = $1", [EMAIL]);
  try {
    const c = await asAdmin("select public.nv_create($1::jsonb) r", [JSON.stringify({ msnv: MS, full_name: 'Người Thử Nghiệm', plant: 'TBCD', cv: 'kh', io_title: 'CV_KH' })]);
    const uid = c.r.id;
    ok(c.r.msnv === MS && c.r.must_change_pw && c.r.plant === 'TBCD' && c.r.cv === 'kh', 'nv_create: MSNV, nhà máy, chức vụ, cờ đổi mật khẩu', JSON.stringify({ msnv: c.r.msnv, cv: c.r.cv_name, io: c.r.io_title }));
    try { await asAdmin("select public.nv_create($1::jsonb) r", [JSON.stringify({ msnv: 'abc12', full_name: 'X', plant: 'TBCD', cv: 'nv' })]); ok(false, 'MSNV có chữ bị chặn'); } catch (e) { ok(/chữ số/.test(e.message), 'MSNV có chữ bị chặn', e.message); }

    let s = fresh();
    let r = await s.auth.signInWithPassword({ email: EMAIL, password: DEF });
    ok(!r.error, 'Đăng nhập bằng MSNV + mật khẩu mặc định', r.error?.message);
    let p = await s.rpc('my_profile'); ok(p.data?.must_change_pw === true && p.data?.msnv === MS, 'my_profile: phải đổi mật khẩu, MSNV không có đuôi');
    let d = await s.rpc('data_page', { p_f: {}, p_after: null, p_limit: 5 }); ok(!!d.error, 'Chưa đổi mật khẩu: data_page bị chặn', d.error?.message);
    let it = await s.from('items').select('id').limit(1); ok(!it.error && it.data.length === 0, 'Chưa đổi mật khẩu: đọc bảng items trực tiếp không ra dòng nào (RLS)');
    let w = await s.rpc('pw_change', { p_old: DEF, p_new: DEF }); ok(!!w.error && /mặc định/.test(w.error.message), 'Mật khẩu mới trùng mặc định bị từ chối', w.error?.message);
    w = await s.rpc('pw_change', { p_old: 'sai', p_new: NEW }); ok(!!w.error && /không đúng/.test(w.error.message), 'Mật khẩu hiện tại sai bị từ chối', w.error?.message);
    w = await s.rpc('pw_change', { p_old: DEF, p_new: '123' }); ok(!!w.error, 'Mật khẩu quá ngắn bị từ chối', w.error?.message);
    w = await s.rpc('pw_change', { p_old: DEF, p_new: NEW }); ok(!w.error, 'Đổi mật khẩu thành công', w.error?.message);
    p = await s.rpc('my_profile'); ok(p.data?.must_change_pw === false, 'Đổi xong: cờ tắt');
    d = await s.rpc('data_page', { p_f: {}, p_after: null, p_limit: 5 }); ok(!d.error, 'Đổi xong: data_page dùng được', d.error ? d.error.message : `${d.data.total} chi tiết`);
    let cv = await s.rpc('cat_view'); ok(!cv.error, 'Đổi xong: cat_view dùng được', cv.error?.message);
    let nv = await s.rpc('nv_list'); ok(!!nv.error, 'Người dùng thường không gọi được nv_list', nv.error?.message);
    let lc = await s.rpc('lsx_create', { p: { plant: 'TBCD', line: 'SMRM', kind: 'L', po: '' } }); ok(!!lc.error, 'lsx_create thiếu PO bị chặn (không cấp số)', lc.error?.message);
    await s.auth.signOut();

    s = fresh(); r = await s.auth.signInWithPassword({ email: EMAIL, password: DEF }); ok(!!r.error, 'Mật khẩu mặc định không còn dùng được sau khi đổi');
    r = await s.auth.signInWithPassword({ email: EMAIL, password: NEW }); ok(!r.error, 'Đăng nhập bằng mật khẩu mới', r.error?.message); await s.auth.signOut();

    const rs = await asAdmin("select public.nv_reset_pw($1) r", [uid]); ok(rs.r.must_change_pw, 'nv_reset_pw: bật lại cờ đổi mật khẩu');
    s = fresh(); r = await s.auth.signInWithPassword({ email: EMAIL, password: DEF }); ok(!r.error, 'Sau đặt lại: đăng nhập bằng MSNV + 123', r.error?.message);
    p = await s.rpc('my_profile'); ok(p.data?.must_change_pw === true, 'Sau đặt lại: phải đổi mật khẩu'); await s.auth.signOut();

    const lk = await asAdmin("select public.nv_set_lock($1, true) r", [uid]); ok(lk.r.locked, 'nv_set_lock: khóa');
    s = fresh(); r = await s.auth.signInWithPassword({ email: EMAIL, password: DEF }); ok(!!r.error, 'Tài khoản khóa không đăng nhập được', r.error?.message);
    const ul = await asAdmin("select public.nv_set_lock($1, false) r", [uid]); ok(!ul.r.locked, 'nv_set_lock: mở khóa');
    s = fresh(); r = await s.auth.signInWithPassword({ email: EMAIL, password: DEF }); ok(!r.error, 'Mở khóa: đăng nhập lại được', r.error?.message); await s.auth.signOut();

    const up = await asAdmin("select public.nv_update($1, $2::jsonb) r", [uid, JSON.stringify({ full_name: 'Người Thử Nghiệm 2', plant: 'NMK', cv: 'nv', io_title: null })]);
    ok(up.r.plant === 'NMK' && up.r.cv === 'nv' && up.r.io_title === null && up.r.full_name === 'Người Thử Nghiệm 2', 'nv_update: sửa tên, nhà máy, chức vụ, chức danh IO', up.r.cv_name);
    try { await asAdmin("select public.nv_reset_pw((select id from profiles where role='admin' and not locked order by email limit 1)) r"); ok(false, 'Không tự đặt lại mật khẩu của mình'); } catch (e) { ok(/chính mình/.test(e.message), 'Không tự đặt lại mật khẩu của mình', e.message); }
  } catch (e) { fail++; console.log("LỖI DỪNG: " + e.message); } finally {
    const del = await db.query("delete from auth.users where email = $1", [EMAIL]);
    console.log(`\nDọn dẹp: xóa ${del.rowCount} tài khoản thử. Kết quả: ${pass} đạt, ${fail} không đạt.`);
    await db.end(); process.exit(fail ? 1 : 0);
  }
})().catch((e) => { console.log('Lỗi: ' + e.message); process.exit(1); });
