// Đo thời gian tải 4 trang Kế hoạch (tải từ đầu). Cần: đã chạy `test-lsx-toc-do.mjs nap`, và bản build đang chạy ở cổng 3100
//   NEXT_DIST_DIR=.next-kiem-tra npm run build && NEXT_DIST_DIR=.next-kiem-tra npx next start -p 3100
import fs from 'fs'; import { spawn } from 'child_process'; import { tmpdir } from 'os';
const DIR = tmpdir().replace(/\\/g, '/') + '/do-lsx-';
const B = 'http://localhost:3100', port = 9334, profile = DIR + 'edge';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
fs.rmSync(profile, { recursive: true, force: true });
const edge = spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', ['--headless=new', `--remote-debugging-port=${port}`, `--user-data-dir=${profile}`, '--no-first-run', '--disable-gpu', '--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows', 'about:blank'], { stdio: 'ignore' });
for (let i = 0; i < 60; i++) { await sleep(300); try { await fetch(`http://127.0.0.1:${port}/json/version`); break; } catch {} }
const loiTrang = new Set();
async function moTab() {
  const tab = await (await fetch(`http://127.0.0.1:${port}/json/new?about:blank`, { method: 'PUT' })).json();
  const ws = new WebSocket(tab.webSocketDebuggerUrl); await new Promise((r, j) => { ws.onopen = r; ws.onerror = j; });
  let seq = 0; const wait = new Map(); const req = new Map();
  ws.onmessage = (e) => {
    const m = JSON.parse(e.data);
    if (m.id) return wait.get(m.id)?.(m);
    const p = m.params;
    if (m.method === 'Network.requestWillBeSent') { const f = p.request.url.match(/rest\/v1\/rpc\/(\w+)/); if (f && p.request.method === 'POST') req.set(p.requestId, { fn: f[1], xong: false, st: 0, bd: Date.now(), kt: 0 }); }
    if (m.method === 'Network.responseReceived' && req.has(p.requestId)) req.get(p.requestId).st = p.response.status;
    if ((m.method === 'Network.loadingFinished' || m.method === 'Network.loadingFailed') && req.has(p.requestId)) { req.get(p.requestId).xong = true; req.get(p.requestId).kt = Date.now(); }
    if (m.method === 'Runtime.exceptionThrown') loiTrang.add(p.exceptionDetails.exception?.description?.slice(0, 200));
  };
  const send = (method, params = {}) => new Promise((r, j) => { const id = ++seq; const h = setTimeout(() => j(new Error('CDP quá 90 giây ' + method)), 90000); wait.set(id, (m) => { clearTimeout(h); wait.delete(id); m.error ? j(new Error(m.error.message)) : r(m.result); }); ws.send(JSON.stringify({ id, method, params })); });
  await send('Page.enable'); await send('Runtime.enable'); await send('Network.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: 1366, height: 768, deviceScaleFactor: 1, mobile: false });
  const ev = async (x) => (await send('Runtime.evaluate', { expression: x, returnByValue: true, awaitPromise: true })).result.value;
  const dong = async () => { ws.close(); await fetch(`http://127.0.0.1:${port}/json/close/${tab.id}`).catch(() => {}); };
  return { send, ev, req, dong };
}
try {
  {
    const t = await moTab();
    await t.send('Page.navigate', { url: B + '/login' }); await sleep(2500);
    const go = async (sel, v) => { await t.ev(`document.querySelector(${JSON.stringify(sel)}).focus()`); await t.send('Input.insertText', { text: v }); };
    await go('input:not([type=password])', '99991099'); await go('input[type=password]', '99991099123');
    await t.ev(`document.querySelector('form').requestSubmit()`);
    for (let i = 0; i < 100 && (await t.ev('location.pathname')) === '/login'; i++) await sleep(500);
    console.log('đăng nhập →', await t.ev('location.pathname'));
    await t.dong();
  }
  const trang = [['Tổng quan kế hoạch', '/ke-hoach', ['lsx_tq', 'lsx_can_tai']], ['Lệnh sản xuất', '/ke-hoach/lsx', ['lsx_ds']], ['Gantt', '/ke-hoach/gantt', ['lsx_gantt']], ['Cân tải', '/ke-hoach/can-tai', ['lsx_can_tai']]];
  for (const [ten, url, can] of trang) {
    const lan = []; const ghi = new Set();
    for (let i = 0; i < 3; i++) {
      await sleep(10000); // chờ truy vấn lần trước kết thúc (máy chủ giới hạn 8 giây)
      const t = await moTab();
      try {
        const t0 = Date.now();
        await t.send('Page.navigate', { url: B + url });
        while (!can.every((f) => [...t.req.values()].some((r) => r.fn === f && r.xong))) {
          await sleep(100);
          if (Date.now() - t0 > 60000) { ghi.add('dữ liệu không về sau 60 s'); break; }
        }
        await t.ev('new Promise(r=>setTimeout(()=>setTimeout(()=>r(1),0),100))');
        lan.push(((Date.now() - t0) / 1000).toFixed(1));
        for (const r of t.req.values()) if (r.st >= 400 && can.concat('app_boot').includes(r.fn)) ghi.add(`LỖI ${r.fn} (quá giờ)`);
        if (i === 2) console.log('   mốc (giây):', [...t.req.values()].filter((r) => r.kt && (can.includes(r.fn) || r.fn === 'my_profile' || r.fn === 'app_boot')).map((r) => r.fn + ' ' + ((r.bd - t0) / 1000).toFixed(1) + '→' + ((r.kt - t0) / 1000).toFixed(1)).join(' · '));
        if (i === 2) { await t.send('Page.bringToFront'); const s = await t.send('Page.captureScreenshot', { format: 'jpeg', quality: 60 }); fs.writeFileSync(`${DIR}${process.argv[2] || 'do'}-${url.replace(/\//g, '_')}.jpg`, Buffer.from(s.data, 'base64')); }
      } catch (e) { ghi.add(e.message); lan.push('—'); }
      await t.dong();
    }
    console.log(`${ten.padEnd(22)} ${lan.join(' / ')} s  ${[...ghi].join('; ')}`);
  }
  console.log('Lỗi console:', loiTrang.size ? [...loiTrang].slice(0, 3) : 'không có');
} catch (e) { console.log('LỖI KỊCH BẢN', e.message); }
finally { edge.kill(); process.exit(0); }
