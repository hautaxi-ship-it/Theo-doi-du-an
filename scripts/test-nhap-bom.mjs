// Kiểm thử Mốc 3 trên Supabase THỬ NGHIỆM: đọc BOM chuẩn → ghép công đoạn → nhập vào LSX → nhập lại lần hai → báo hủy → quét bị chặn,
// giảm số lượng, nhật ký in QR. Toàn bộ chạy trong MỘT giao dịch rồi ROLLBACK: không để lại dữ liệu.
// Mật khẩu DB lấy từ SUPABASE_DB_PASSWORD trong .env.local — không in ra.
// Cách dùng: node scripts/test-nhap-bom.mjs
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';
import pg from 'pg';
import { napTs, sheetsOf } from './lib/nap-ts.mjs';
import { taoBomThu, BOM_ALIAS, EXPECT, SHEET } from './lib/bom-thu.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const XLSX = createRequire(import.meta.url)('xlsx');
const B = await napTs(join(ROOT, 'src/lib/bom/doc-bom.ts'));

function envLocal(name) {
  const text = readFileSync(join(ROOT, '.env.local'), 'utf8').replace(/^\uFEFF/, '');
  for (const raw of text.split(/\r?\n/)) {
    const m = raw.match(/^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)\s*$/);
    if (!m || m[1] !== name) continue;
    let v = m[2];
    if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) v = v.slice(1, -1);
    return v;
  }
}

let pass = 0, fail = 0;
const ok = (c, t, extra = '') => {
  c ? pass++ : fail++;
  console.log(`${c ? 'ĐẠT      ' : 'KHÔNG ĐẠT'} ${t}${extra ? ' — ' + extra : ''}`);
};
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// ---------------------------------------------------------------------------------------------------------------------
// 1. Chính file bom-mau/BOM_CHUAN.xlsx
// ---------------------------------------------------------------------------------------------------------------------
const chuan = B.bomSheets(sheetsOf(XLSX, XLSX.readFile(join(ROOT, 'bom-mau/BOM_CHUAN.xlsx'))));
ok(chuan.length >= 1 && chuan[0].name === SHEET, `BOM_CHUAN.xlsx: nhận sheet ${SHEET}`, chuan.map((s) => s.name).join(', '));
const rc = B.readBomSheet(chuan[0]);
const L = (k) => (rc.cols[k] === undefined ? '?' : B.colName(rc.cols[k]));
ok(rc.ok && rc.how === 'header', 'BOM_CHUAN.xlsx: đọc vị trí cột theo chữ ở hàng tiêu đề',
  `Mục ${L('item_no')}, Mã ${L('part_code')}, Tên ${L('part_name')}, SL/bộ ${L('sp')}, SL/ĐH ${L('qty')}, KL/ĐH ${L('kl')}, Level ${rc.levelCols.map(B.colName).join('')}`);
const blk = (re) => rc.stageCols.filter((s) => re.test(s.f)).map((s) => s.L);
const range = (a) => (a.length ? `${a[0]}–${a.at(-1)}` : '—');
ok(rc.stageCols[0]?.L === 'AY' && rc.stageCols.at(-1)?.L === 'FL', 'BOM_CHUAN.xlsx: khối công đoạn AY–FL theo tiêu đề nhà máy',
  `THCK ${range(blk(/^THCK$/))}, NMK ${range(blk(/^NMK$/))}, TBCD ${range(blk(/Chuyên Dụng/))}, Xưởng Dân dụng ${range(blk(/dân dụng/i))}`);
console.log(`          BOM_CHUAN.xlsx: ${rc.rows.length} chi tiết, ${rc.nBlank} dòng chỉ có STT (mẫu trống), ${rc.issues.length} dòng lỗi / cảnh báo`);

// ---------------------------------------------------------------------------------------------------------------------
// 2. BOM thử (cùng sheet mẫu, điền 10 dòng)
// ---------------------------------------------------------------------------------------------------------------------
const thu = B.readBomSheet(B.bomSheets(sheetsOf(XLSX, taoBomThu(XLSX, join(ROOT, 'bom-mau/BOM_CHUAN.xlsx'))))[0]);
ok(thu.rows.length === 10 && thu.order_name === 'Thùng tải thử Mốc 3', 'BOM thử: đọc 10 dòng chi tiết và tên đơn hàng ở hàng 1', `${thu.rows.length} dòng`);
const r30 = thu.rows.find((r) => r.part_code === 'KT-30');
ok(r30 && Object.values(r30.cells).includes('2,4'), 'BOM thử: ô “2,4” được giữ nguyên để tách 2 lần qua công đoạn');
const r10 = thu.rows.find((r) => r.part_code === 'KT-10');
ok(r10 && r10.parent_no === '1' && r10.lvl === 2, 'BOM thử: Level cột E → cấp 2, cụm cha là Mục 1', `cha ${r10?.parent_no}, cấp ${r10?.lvl}`);

const pw = envLocal('SUPABASE_DB_PASSWORD');
if (!pw) {
  console.log('Thiếu SUPABASE_DB_PASSWORD trong .env.local. Dừng.');
  process.exit(2);
}
const db = new pg.Client({ host: 'aws-1-ap-northeast-2.pooler.supabase.com', port: 5432, database: 'postgres', user: 'postgres.qnsmwytsbkoufmrpyvmd', password: pw, ssl: { rejectUnauthorized: false } });
await db.connect();
const q1 = async (sql, args) => (await db.query(sql, args)).rows[0];
const rpc = async (fn, args = {}) => {
  const keys = Object.keys(args);
  const sql = `select public.${fn}(${keys.map((k, i) => `${k} => $${i + 1}`).join(', ')}) as r`;
  return (await db.query(sql, keys.map((k) => (typeof args[k] === 'object' && args[k] !== null && !Array.isArray(args[k]) ? JSON.stringify(args[k]) : Array.isArray(args[k]) && typeof args[k][0] === 'object' ? JSON.stringify(args[k]) : args[k])))).rows[0].r;
};
const loi = async (p, re, label) => {
  await db.query('savepoint t');
  try {
    await p();
    await db.query('release savepoint t');
    ok(false, label, 'lẽ ra phải bị chặn');
  } catch (e) {
    await db.query('rollback to savepoint t');
    ok(re.test(e.message), label, e.message);
  }
};

try {
  await db.query('begin');
  const adm = await q1("select id from public.profiles where role = 'admin' and not locked and not must_change_pw order by email limit 1");
  await db.query("select set_config('request.jwt.claims', json_build_object('sub', $1::uuid, 'role', 'authenticated')::text, true)", [adm.id]);

  // LSX thử + tên tương đương công đoạn (người nhập xác nhận một lần, lần sau tự nhận)
  const lsx = await rpc('lsx_create', { p: { plant: 'TBCD', line: 'THUG', kind: 'L', po: 'TEST-BOM-PO', order_name: 'Thùng tải thử Mốc 3' } });
  const code = lsx.code;
  await rpc('stage_alias_add', { p_rows: BOM_ALIAS });

  // Ghép công đoạn
  const m = await rpc('bom_stage_match', { p_cols: B.stageColsToMatch(thu) });
  const picks = {};
  for (const c of m.cols) picks[c.key] = { stage: c.stage, plant: c.stage_plant ?? c.plant, kind: c.stage_kind ?? null };
  const pk = (L) => `${L} → ${picks[L]?.stage ?? '(chưa ghép)'}`;
  ok(picks.CR?.stage === 'Kho THCK' && picks.EY?.stage === 'Kho TBDD' && picks.DO?.stage === 'Kho TBCD' && picks.DE?.stage === 'Kho NMK',
    'Ghép công đoạn: Kho của từng nhà máy (cùng chữ “Kho” ở NMK nhận theo nhà máy hàng 4)', [pk('CR'), pk('DE'), pk('DO'), pk('EY')].join('; '));
  ok(picks.AZ?.stage === 'Cắt Laser THCK' && picks.FK?.stage === 'Mạ kẽm nhúng nóng' && picks.ES?.stage === 'Hàn Dân dụng',
    'Ghép công đoạn: THCK, bước bên ngoài (NCC), Xưởng Dân dụng', [pk('AZ'), pk('FK'), pk('ES')].join('; '));
  const bn = m.cols.find((c) => c.key === 'BN');
  ok(bn && !bn.stage && bn.why === 'none', 'Cột “Đúc nhôm” (chưa có trong danh mục) cần người dùng xác nhận', `why=${bn?.why}`);
  const ff = m.cols.find((c) => c.key === 'FF');
  ok(ff && ff.why === 'noplant', 'Cột “Part list” không phải nhà máy → không phải công đoạn', `why=${ff?.why}`);

  // Kiểm từng dòng
  const chk = B.checkBomRows(thu, picks);
  const errOf = (code0, name) => chk.find((x) => (code0 ? x.raw.part_code === code0 : x.raw.part_name === name))?.errors.join(' | ') || '';
  ok(/thiếu mã chi tiết/.test(errOf('', 'Chi tiết thiếu mã')), 'Lỗi dòng: thiếu mã', errOf('', 'Chi tiết thiếu mã'));
  ok(/số lượng sai/.test(errOf('KT-70')), 'Lỗi dòng: số lượng sai', errOf('KT-70'));
  ok(/công đoạn “Đúc nhôm” \(cột BN/.test(errOf('KT-80')), 'Lỗi dòng: công đoạn không có trong danh mục', errOf('KT-80'));
  ok(/thứ tự bước trùng/.test(errOf('KT-90')), 'Lỗi dòng: thứ tự bước trùng', errOf('KT-90'));
  const good = chk.filter((x) => x.row).map((x) => x.row);
  ok(good.length === 6, 'Xem trước: 6 dòng hợp lệ, 4 dòng lỗi', `${good.length} hợp lệ, ${chk.length - good.length} lỗi` + chk.filter((x) => !x.row && /^KT-[0-6]0$/.test(x.raw.part_code)).map((x) => ` [${x.raw.part_code}: ${x.errors.join('; ')}]`).join(''));
  const t10 = chk.find((x) => x.raw.part_code === 'KT-10');
  ok(t10.transfers.includes('Kho THCK → Kho TBCD'), 'Điểm bàn giao giữa nhà máy: cặp Kho THCK → Kho TBCD', t10.transfers.join('; '));

  // Ghi khi còn dòng lỗi: máy chủ chặn
  const all = chk.map((x) => x.row || { __row: x.raw.row, item_no: x.raw.item_no, part_code: x.raw.part_code, qty_required: 1, steps: [] });
  await loi(() => rpc('lsx_bom_import', { p_lsx: code, p_rows: all, p_mode: 'write', p_meta: {} }), /Dòng \d+/, 'Máy chủ chặn ghi khi còn dòng lỗi');

  // Kiểm (check) rồi ghi các dòng hợp lệ (người dùng chọn bỏ qua dòng lỗi)
  const c1 = await rpc('lsx_bom_import', { p_lsx: code, p_rows: good, p_mode: 'check', p_meta: {} });
  ok(c1.n_new === 6 && c1.errors.length === 0 && !c1.dup, 'Kiểm trên máy chủ: 6 chi tiết mới, không lỗi', JSON.stringify({ n_new: c1.n_new, err: c1.errors.length }));
  const meta = { file: 'BOM_THU_MOC3.xlsx', sheet: thu.sheet, ver_rev: thu.ver_rev, ver_issue: thu.ver_issue, n_rows: thu.rows.length, n_skip: chk.length - good.length, order_name: thu.order_name };
  const w1 = await rpc('lsx_bom_import', { p_lsx: code, p_rows: good, p_mode: 'write', p_meta: meta });
  ok(w1.inserted === 6, 'Ghi BOM: 6 chi tiết', JSON.stringify(w1));
  const items = (await db.query('select i.part_code, i.steps, i.lvl, p.item_no as par, i.po, i.bom_origin from public.items i left join public.items p on p.id = i.parent_id where i.lsx = $1', [code])).rows;
  const by = Object.fromEntries(items.map((x) => [x.part_code, x]));
  for (const [k, exp] of Object.entries(EXPECT)) {
    const label = { 'KT-10': '(THCK → TBCD)', 'KT-20': '(NMK → TBCD)', 'KT-40': '(THCK → mạ kẽm ngoài → TBCD)', 'KT-30': '(ô “2,4”: Chấn 2 lần)', 'KT-50': '(THCK → Xưởng Dân dụng)', 'KT-00': '(cụm cha)' }[k];
    ok(same(by[k]?.steps, exp), `Trình tự ${k} ${label}`, (by[k]?.steps || []).join(' → '));
  }
  ok(by['KT-10']?.par === '1' && by['KT-10']?.lvl === 2 && by['KT-00']?.lvl === 1, 'Giữ cấp cụm: KT-10 thuộc cụm Mục 1 (KT-00), cấp 2', `cha Mục ${by['KT-10']?.par}`);
  ok(by['KT-10']?.po === 'TEST-BOM-PO', 'PO của chi tiết lấy theo LSX đã tạo');
  ok(same(by['KT-10']?.bom_origin?.gc, ['THCK']) && same(by['KT-20']?.bom_origin?.gc, ['NMK']),
    'Nguồn gốc: “TCT THCK” = THCK, “NM Khuôn” = NMK', JSON.stringify({ kt10: by['KT-10']?.bom_origin?.gc, kt20: by['KT-20']?.bom_origin?.gc }));
  const bi = await rpc('lsx_bom_info', { p_codes: [code] });
  ok(bi[code]?.ver_rev === '00' && bi[code]?.ver_issue === '01' && bi[code]?.n_items === 6, 'Phiên bản BOM: lần sửa đổi 00, lần ban hành 01, 6 chi tiết');

  // Tự bù theo cụm cha hoạt động: cụm KT-00 báo 1 bộ ở bước đầu → KT-10 (4/2 = 2 cái/bộ) tính ít nhất 2
  await rpc('save_scans', { p_rows: [{ item_id: (await q1('select id from public.items where lsx = $1 and part_code = $2', [code, 'KT-00'])).id, stage: 'Hàn KCT TBCD', visit: 1, qty: 1 }] });
  await db.query("select set_config('app.ho_skip', '', true)");
  const kt10id = (await q1('select id from public.items where lsx = $1 and part_code = $2', [code, 'KT-10'])).id;
  const ec = await q1("select public.ecum_step($1, 'Cắt Laser THCK', 1) as e", [kt10id]);
  ok(Number(ec.e) === 2, 'Cụm cha báo 1 bộ → chi tiết con KT-10 tự tính 2 ở bước đầu (ecum_pf)', `lũy kế hiệu lực ${ec.e}`);

  // Nhập lại lần hai: không tạo trùng
  const c2 = await rpc('lsx_bom_import', { p_lsx: code, p_rows: good, p_mode: 'check', p_meta: {} });
  ok(c2.dup && c2.dup.n === 6, 'Nhập lại lần hai — bước kiểm báo LSX đã có 6 chi tiết', JSON.stringify(c2.dup && { n: c2.dup.n }));
  await loi(() => rpc('lsx_bom_import', { p_lsx: code, p_rows: good, p_mode: 'write', p_meta: meta }), /không nhập trùng/, 'Nhập lại lần hai — ghi bị từ chối');
  const n2 = await q1('select count(*)::int as n from public.items where lsx = $1', [code]);
  ok(n2.n === 6, 'Sau lần nhập thứ hai vẫn đúng 6 chi tiết (không trùng)', `${n2.n} chi tiết`);

  // Báo hủy rồi quét bị chặn
  const kt20 = (await q1('select id from public.items where lsx = $1 and part_code = $2', [code, 'KT-20'])).id;
  await loi(() => rpc('item_cancel', { p_ids: [kt20], p_lsx: null, p_reason: 'x', p_apply: true }), /lý do/, 'Báo hủy bắt buộc lý do');
  const hc = await rpc('item_cancel', { p_ids: [kt20], p_lsx: null, p_reason: 'Khách bỏ chốt kingpin', p_apply: true });
  ok(hc.applied && hc.n === 1, 'Báo hủy KT-20', JSON.stringify({ n: hc.n }));
  await loi(() => rpc('save_scans', { p_rows: [{ item_id: kt20, stage: 'Tiện NMK', visit: 1, qty: 1 }] }), /hủy/i, 'Quét chi tiết đã hủy bị chặn');
  const sl = await rpc('scan_lookup', { p_code: `${code} | 3 | KT-20 | Chốt kingpin | 2`, p_stage: 'Tiện NMK' });
  ok(sl && sl.ok === false && /hủy/i.test(JSON.stringify(sl)), 'Màn hình Quét báo chi tiết đã hủy', (sl?.msg || sl?.err || JSON.stringify(sl)).slice(0, 140));
  const kt00 = (await q1('select id from public.items where lsx = $1 and part_code = $2', [code, 'KT-00'])).id;
  const hb = await rpc('item_cancel', { p_ids: [kt00], p_lsx: null, p_reason: 'Thử hủy chi tiết đã có sản lượng', p_apply: true });
  ok(!hb.n && JSON.stringify(hb).includes('prog'), 'Không hủy được chi tiết đã có sản lượng (KT-00 đã quét 1)', JSON.stringify(hb.why ?? hb).slice(0, 120));
  const hist = await rpc('item_hist', { p_item: kt20 });
  ok(hist.st === 'off' || /off|hủy|cancel/i.test(JSON.stringify(hist.log)), 'Nhật ký báo hủy có lần hủy', JSON.stringify(hist.log?.map((x) => x.a)));
  const rs = await rpc('item_restore', { p_ids: [kt20], p_reason: 'Khách giữ lại' });
  ok(rs.n === 1, 'Khôi phục chi tiết đã hủy');

  // Giảm số lượng
  await rpc('save_scans', { p_rows: [{ item_id: kt10id, stage: 'Cắt Laser THCK', visit: 1, qty: 3 }] });
  await db.query("select set_config('app.ho_skip', '', true)");
  await loi(() => rpc('item_qty_set', { p_id: kt10id, p_qty: 2, p_reason: 'Khách giảm số lượng' }), /số đã làm/, 'Giảm SL/ĐH dưới số đã làm bị chặn');
  await loi(() => rpc('item_qty_set', { p_id: kt10id, p_qty: 5, p_reason: 'Tăng thử' }), /Chỉ giảm/, 'Tăng SL/ĐH bằng chức năng giảm bị chặn');
  const qs = await rpc('item_qty_set', { p_id: kt10id, p_qty: 3, p_reason: 'Khách giảm còn 3' });
  ok(Number(qs.new_qty) === 3 && Number(qs.old_qty) === 4, 'Giảm SL/ĐH KT-10 từ 4 còn 3', JSON.stringify(qs));
  const h2 = await rpc('item_hist', { p_item: kt10id });
  ok(h2.qty_log?.length === 1 && h2.qty_log[0].reason === 'Khách giảm còn 3', 'Nhật ký giảm số lượng');
  await loi(() => rpc('save_scans', { p_rows: [{ item_id: kt10id, stage: 'Cắt Laser THCK', visit: 1, qty: 1 }] }), /vượt|SL\/ĐH/i, 'Sau khi giảm, quét vượt SL/ĐH mới bị chặn');

  // In QR / in lại
  const p1 = await rpc('qr_log_add', { p_rows: [{ id: kt10id, n: 1, per: 3 }] });
  const p2 = await rpc('qr_log_add', { p_rows: [{ id: kt10id, n: 2, per: 2 }] });
  ok(p1.reprint === 0 && p2.reprint === 1, 'Nhật ký in QR: lần 2 ghi là in lại');
  const g = await rpc('qr_log_get', { p_ids: [kt10id] });
  ok(g[kt10id]?.n === 2 && g[kt10id]?.labels === 3, 'Số lần in / số nhãn đã in', JSON.stringify(g[kt10id] && { n: g[kt10id].n, labels: g[kt10id].labels }));
} catch (e) {
  fail++;
  console.log('LỖI không mong đợi:', e.message, e.where || '');
} finally {
  await db.query('rollback').catch(() => {});
  await db.end();
}
console.log(`\nTổng: ${pass} đạt, ${fail} không đạt (đã ROLLBACK, không để lại dữ liệu)`);
process.exit(fail ? 1 : 0);
