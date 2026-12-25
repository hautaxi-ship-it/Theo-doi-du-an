// Thử CHỊU TẢI + ĐỒNG THỜI khi lập / sửa / trình LSX, đi đúng đường giao diện (supabase-js, đăng nhập thật).
//   Phần 1: 30 phiên song song, mỗi phiên tạo 10 LSX (5 cùng PO + cùng hạng mục, 5 ở PO riêng).
//   Phần 2: 30 phiên cùng tăng SL trên một hạng mục, rồi cùng trình duyệt.
//   Phần 3: 15 cặp LSX đã phát hành, hai người cùng tăng SL trên một hạng mục (mỗi người riêng thì chưa vượt).
// Chạy: node scripts/test-lsx-tai.mjs   (CHỈ Supabase thử nghiệm; tự dọn sạch)
import { createClient } from '@supabase/supabase-js';
import { ADMIN, demBang, env, khacBang, moDb, voiQuanTri } from './tai-chung.mjs';

const PHIEN = Number(process.argv[2] || 30);
const MOI = 10;
const TAG = 'TEST-TAI';
const db = await moDb();
const emails = Array.from({ length: PHIEN }, (_, i) => `${99991001 + i}@nhanvien.vn`);
const ngu = (ms) => new Promise((r) => setTimeout(r, ms));
const kq = [];
const dat = (ten, ok, them = '') => { kq.push(ok); console.log(`${ok ? 'ĐẠT      ' : 'KHÔNG ĐẠT'} ${ten}${them ? ' — ' + them : ''}`); };

async function donDep(ym, n0) {
  const pos = (await db.query('select id from public.po where po_no like $1', [`${TAG}%`])).rows.map((r) => r.id);
  const codes = (await db.query('select code from public.lsx_plan where po like $1', [`${TAG}%`])).rows.map((r) => r.code);
  await db.query('delete from public.lsx_plan where code = any($1)', [codes]);
  for (const t of ['lsx_summary', 'lsx_stage', 'lsx_dot_line']) {
    await db.query(`delete from public.${t} where ${t === 'lsx_summary' || t === 'lsx_stage' ? 'lsx' : 'lsx_code'} = any($1)`, [codes]).catch(() => {});
  }
  await db.query("delete from public.dh_log where ent = 'po' and ent_id = any($1)", [pos]);
  await db.query('delete from public.po where id = any($1)', [pos]);
  await db.query('delete from public.customer where code = $1', [TAG]);
  await db.query('delete from auth.users where email = any($1)', [emails]);
  if (n0 !== null) await db.query('update public.lsx_seq set last = $2 where yyyymm = $1 and not exists (select 1 from public.lsx_plan where yyyymm = $1 and seq > $2)', [ym, n0]);
}

const ym = (await db.query('select public.lsx_ym() y')).rows[0].y;
await donDep(ym, null);
const truoc = await demBang(db);
const n0 = Number((await db.query('select last from public.lsx_seq where yyyymm = $1', [ym])).rows[0]?.last || 0);
try {
  for (const [i, e] of emails.entries()) {
    await voiQuanTri(db, () => db.query('select public.nv_create($1::jsonb)', [JSON.stringify({ msnv: e.split('@')[0], full_name: 'Thử tải ' + (i + 1), plant: 'TBCD', cv: 'kh' })]));
  }
  await db.query('update public.profiles set must_change_pw = false where email = any($1)', [emails]);
  const cus = (await db.query(`insert into public.customer (node_id, code, name) select min(id), $1, 'Khách thử tải' from public.customer_node returning id`, [TAG])).rows[0].id;
  const taoPo = async (no, dong) => {
    const po = (await db.query(`insert into public.po (customer_id, po_no, po_date, plant) values ($1, $2, current_date, 'TBCD') returning id`, [cus, no])).rows[0].id;
    const ids = [];
    for (const [k, q] of dong.entries()) {
      ids.push(Number((await db.query(`insert into public.po_line (po_id, seq, name, qty, unit, due) values ($1, $2, $3, $4, 'cái', current_date + 90) returning id`, [po, k + 1, `${no} HM${k + 1}`, q])).rows[0].id));
    }
    return ids;
  };
  // chung: 30 × 5 LSX × SL 5 = 750 trên hạng mục 500 → đúng 50 LSX vượt
  const chung = await taoPo(`${TAG}-CHUNG`, [500, 500]);
  const rieng = [];
  for (let i = 0; i < PHIEN; i++) rieng.push((await taoPo(`${TAG}-R${i}`, [1000]))[0]);
  // phần 2: mỗi phiên một LSX SL 5 (tổng 150 / 200), cùng tăng lên 10 (300 / 200)
  const sua = (await taoPo(`${TAG}-SUA`, [200]))[0];

  console.log(`Đăng nhập ${PHIEN} phiên…`);
  const phien = [];
  for (let i = 0; i < PHIEN; i += 10) {
    phien.push(...(await Promise.all(emails.slice(i, i + 10).map(async (e) => {
      const s = createClient(env.NEXT_PUBLIC_SUPABASE_URL, env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY, { auth: { persistSession: false, autoRefreshToken: false } });
      for (let lan = 0; ; lan++) {
        const r = await s.auth.signInWithPassword({ email: e, password: e.split('@')[0] + '123' });
        if (!r.error) return s;
        if (lan >= 8) throw new Error('đăng nhập ' + e + ': ' + r.error.message);
        await ngu(5000);
      }
    }))));
  }

  const loi = [];
  const goi = []; // thời gian từng lần gọi máy chủ
  const moiLsx = []; // thời gian để có được một LSX (kể cả lần bị đòi lý do)
  let biDoi = 0;
  const rpc = async (s, fn, args) => {
    const t = performance.now();
    const r = await s.rpc(fn, args);
    goi.push({ fn, ms: performance.now() - t });
    return r;
  };
  /** gọi như người dùng: chưa ghi lý do; máy chủ đòi thì bổ sung rồi gửi lại */
  const coLyDo = async (s, fn, args) => {
    let r = await rpc(s, fn, args);
    if (r.error && /lý do/i.test(r.error.message)) {
      biDoi++;
      r = await rpc(s, fn, { ...args, p: { ...args.p, vuot_ly_do: 'HAO_HUT', vuot_ghi_chu: 'thử tải' } });
    }
    if (r.error) loi.push(`${fn}: ${r.error.message}`);
    return r.data;
  };
  const lsx = (lines) => ({ src: 'PO', plant: 'TBCD', line: 'SMRM', kind: 'L', stages: ['Cắt Plasma TBCD', 'Hàn KCT TBCD', 'Sơn TBCD'], lines });

  console.log(`Phần 1: ${PHIEN} phiên × ${MOI} LSX…`);
  let t0 = performance.now();
  await Promise.all(phien.map(async (s, i) => {
    for (let k = 0; k < MOI; k++) {
      const lines = k % 2 === 0
        ? (i % 2 ? [chung[1], chung[0]] : chung).map((id) => ({ line_id: id, qty: 5 })) // nửa số phiên gửi ngược thứ tự để thử khóa chéo
        : [{ line_id: rieng[i], qty: 5 }];
      const t = performance.now();
      const d = await coLyDo(s, 'lsx_tao', { p: lsx(lines) });
      if (d) moiLsx.push(performance.now() - t);
    }
  }));
  const tong1 = (performance.now() - t0) / 1000;

  const tk = (a) => ({ tb: Math.round(a.reduce((x, y) => x + y, 0) / (a.length || 1)), p95: Math.round([...a].sort((x, y) => x - y)[Math.floor(a.length * 0.95)] || 0), max: Math.round(Math.max(0, ...a)) });
  const gui = tk(goi.filter((g) => g.fn === 'lsx_tao').map((g) => g.ms));
  const moi = tk(moiLsx);
  console.log(`  xong sau ${tong1.toFixed(1)} s; bị đòi lý do ${biDoi} lần`);
  console.log(`  thời gian mỗi lần gọi lsx_tao (ms): trung bình ${gui.tb} · p95 ${gui.p95} · chậm nhất ${gui.max}`);
  console.log(`  thời gian để tạo xong một LSX (ms):  trung bình ${moi.tb} · p95 ${moi.p95} · chậm nhất ${moi.max}`);

  const ds = (await db.query(`select code, seq, yyyymm, vuot_ly_do, vuot_ghi_chu, exists (select 1 from public.lsx_vuot(code) v where v.vuot > 0) as vuot
     from public.lsx_plan where po like $1 order by seq`, [`${TAG}%`])).rows;
  dat(`Tạo đủ ${PHIEN * MOI} LSX`, ds.length === PHIEN * MOI, `${ds.length}`);
  dat('Không trùng mã', new Set(ds.map((r) => r.code)).size === ds.length);
  dat(`STT liên tục ${n0 + 1} … ${n0 + PHIEN * MOI}`, ds.every((r, i) => r.seq === n0 + 1 + i));
  const sl = (await db.query(`select l.name, l.qty::float as po, coalesce(sum(k.qty), 0)::float as lap from public.po_line l join public.po p on p.id = l.po_id
     left join public.lsx_po_line k on k.line_id = l.id where p.po_no like $1 and p.po_no <> $2 group by l.id, l.name, l.qty`, [`${TAG}%`, `${TAG}-SUA`])).rows;
  const sai = sl.filter((r) => r.lap !== (r.name.includes('CHUNG') ? PHIEN * 25 : 25));
  dat('Tổng phân bổ đúng từng hạng mục', sai.length === 0, sl.filter((r) => r.name.includes('CHUNG')).map((r) => `${r.name.replace(TAG + '-', '')}: ${r.lap}/${r.po}`).join(', '));
  const vuot = ds.filter((r) => r.vuot);
  const thieu = vuot.filter((r) => !r.vuot_ly_do || !r.vuot_ghi_chu);
  const mongDoi = (PHIEN * 25 - 500) / 5;
  dat('Mọi LSX vượt SL đều có lý do', thieu.length === 0, `${vuot.length} LSX vượt, ${thieu.length} thiếu lý do`);
  dat(`Đúng ${mongDoi} LSX bị cờ vượt`, vuot.length === mongDoi, `${vuot.length}`);

  console.log('Phần 2: cùng tăng SL trên một hạng mục, rồi cùng trình duyệt…');
  const cua = [];
  for (const s of phien) cua.push((await s.rpc('lsx_tao', { p: lsx([{ line_id: sua, qty: 5 }]) })).data?.code);
  biDoi = 0;
  t0 = performance.now();
  await Promise.all(phien.map((s, i) => coLyDo(s, 'lsx_ke_hoach_put', { p_code: cua[i], p: { lines: [{ line_id: sua, qty: 10 }] } })));
  await Promise.all(phien.map((s, i) => coLyDo(s, 'lsx_trinh', { p_code: cua[i] })));
  console.log(`  xong sau ${((performance.now() - t0) / 1000).toFixed(1)} s; bị đòi lý do ${biDoi} lần`);
  for (const fn of ['lsx_ke_hoach_put', 'lsx_trinh']) {
    const x = tk(goi.filter((g) => g.fn === fn).map((g) => g.ms));
    console.log(`  ${fn} (ms): trung bình ${x.tb} · chậm nhất ${x.max}`);
  }
  const p2 = (await db.query(`select code, duyet, vuot_ly_do, exists (select 1 from public.lsx_vuot(code) v where v.vuot > 0) as vuot from public.lsx_plan where code = any($1)`, [cua])).rows;
  const v2 = p2.filter((r) => r.vuot);
  dat('Sửa đồng thời: mọi LSX vượt đều có lý do', v2.every((r) => r.vuot_ly_do), `${v2.length} vượt, ${v2.filter((r) => !r.vuot_ly_do).length} thiếu lý do`);
  dat(`Sửa đồng thời: đúng ${(PHIEN * 10 - 200) / 10} LSX mang cờ vượt`, v2.length === (PHIEN * 10 - 200) / 10, `${v2.length}`);
  // người sửa sau phải thấy người sửa trước: từ lần tăng thứ 11 trở đi là vượt
  dat(`Sửa đồng thời: đúng ${PHIEN - 10} lần bị đòi lý do`, biDoi === PHIEN - 10, `${biDoi}`);
  dat('Trình duyệt đủ', p2.filter((r) => r.duyet === 'CHO_DUYET').length === PHIEN);
  console.log('Phần 3: hai người cùng tăng hai LSX đã phát hành trên một hạng mục…');
  const CAP = Math.floor(PHIEN / 2);
  const dong3 = [];
  for (let c = 0; c < CAP; c++) dong3.push((await taoPo(`${TAG}-CAP${c}`, [10]))[0]);
  const ph = [];
  for (let i = 0; i < CAP * 2; i++) {
    const code = (await phien[i].rpc('lsx_tao', { p: lsx([{ line_id: dong3[i >> 1], qty: 4 }]) })).data?.code;
    await phien[i].rpc('lsx_trinh', { p_code: code });
    await voiQuanTri(db, () => db.query('select public.lsx_duyet($1, true)', [code]));
    ph.push(code);
  }
  await Promise.all(ph.map((code, i) => coLyDo(phien[i], 'lsx_ke_hoach_put', { p_code: code, p: { lines: [{ line_id: dong3[i >> 1], qty: 6 }] } })));
  const p3 = (await db.query(`select k.line_id, count(*) filter (where x.duyet = 'CHO_DUYET' and x.vuot_ly_do is not null)::int as cho, count(*) filter (where x.duyet = 'PHAT_HANH')::int as ph, sum(k.qty)::float as tong
     from public.lsx_plan x join public.lsx_po_line k on k.lsx_code = x.code where x.code = any($1) group by 1`, [ph])).rows;
  const lot = p3.filter((r) => r.tong > 10 && r.cho === 0);
  dat('LSX đã phát hành: không cặp nào vượt SL mà thiếu duyệt', lot.length === 0, `${lot.length}/${CAP} cặp lọt`);
  dat('Mỗi cặp: một LSX giữ phát hành, một LSX về chờ duyệt có lý do', p3.every((r) => r.cho === 1 && r.ph === 1), `${p3.filter((r) => r.cho === 1 && r.ph === 1).length}/${CAP}`);

  const khoa = loi.filter((x) => /deadlock/i.test(x));
  dat('Không lỗi deadlock', khoa.length === 0, `${khoa.length}`);
  dat('Không lỗi nào khác (kể cả quá giờ)', loi.length === 0, loi.length ? [...new Set(loi)].slice(0, 3).join(' | ') : '');
} catch (e) {
  console.log('LỖI KỊCH BẢN:', e.message);
  kq.push(false);
} finally {
  await donDep(ym, n0);
  const khac = khacBang(truoc, await demBang(db));
  dat('Dọn sạch: số dòng mọi bảng như trước khi thử', khac.length === 0, khac.join(', '));
  await db.end();
  process.exit(kq.every(Boolean) ? 0 : 1);
}
