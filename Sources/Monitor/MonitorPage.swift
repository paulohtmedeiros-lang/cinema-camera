// Página que o PC abre no navegador. Fica dentro do app; não precisa de internet.

enum MonitorPage {
    static let html = #"""
<!doctype html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Cinema Camera · Monitor</title>
<style>
:root { --bg:#000; --s1:#1c1c1e; --s2:#2c2c2e; --s3:#3a3a3c; --t:#fff; --t2:#8e8e93; --t3:#636366; --rec:#ff453a; --ok:#30d158; --warn:#ffd60a; --blue:#0a84ff; }
* { box-sizing:border-box; margin:0; padding:0; }
html,body { height:100%; background:var(--bg); color:var(--t); font-family: ui-rounded, "SF Pro Rounded", -apple-system, "Segoe UI", system-ui, sans-serif; }
body { display:grid; grid-template-rows:auto 1fr; }
header { display:flex; align-items:center; gap:14px; padding:12px 18px; border-bottom:1px solid #ffffff14; }
header h1 { font-size:17px; font-weight:600; }
.conn { display:flex; align-items:center; gap:8px; font-size:13px; color:var(--t2); margin-left:auto; }
.conn i { width:8px; height:8px; border-radius:50%; background:var(--t3); }
.conn.on i { background:var(--ok); }
main { display:grid; grid-template-columns: 1fr 340px; gap:14px; padding:14px; min-height:0; }
.screen { position:relative; background:#000; border-radius:16px; overflow:hidden; min-height:0; display:grid; place-items:center; border:2px solid transparent; transition:border-color .2s; }
.screen.rec { border-color:var(--rec); }
.screen img { width:100%; height:100%; object-fit:contain; display:block; }
.screen .msg { position:absolute; color:var(--t2); font-size:15px; }
.badge { position:absolute; top:12px; left:12px; display:flex; gap:6px; }
.badge span { font-size:12px; font-weight:600; background:#000a; padding:4px 8px; border-radius:6px; }
.side { display:flex; flex-direction:column; gap:12px; min-height:0; overflow:auto; }
.card { background:var(--s1); border-radius:16px; padding:16px; }
.tc { display:flex; align-items:center; gap:10px; }
.tc i { width:10px; height:10px; border-radius:50%; background:var(--s3); }
.tc b { font-size:32px; font-weight:500; font-variant-numeric:tabular-nums; letter-spacing:.01em; }
.rec .tc i { background:var(--rec); animation:blink 1s steps(2,start) infinite; }
.rec .tc b { color:var(--rec); }
.paused .tc b, .paused .tc i { color:var(--warn); background:var(--warn); }
.paused .tc b { background:none; }
@keyframes blink { to { visibility:hidden; } }
.clip { color:var(--t2); font-size:14px; margin-top:4px; }
.buttons { display:grid; grid-template-columns:1fr 1fr; gap:8px; margin-top:14px; }
button { font:inherit; border:0; border-radius:12px; padding:13px 10px; font-size:15px; font-weight:600; cursor:pointer; background:var(--s2); color:var(--t); }
button:hover { filter:brightness(1.15); }
button.recbtn { grid-column:1 / -1; background:var(--rec); color:#fff; font-size:17px; padding:15px; }
.rec button.recbtn { background:var(--t); color:#000; }
button.on { background:var(--t); color:#000; }
.vals { display:grid; grid-template-columns:1fr 1fr; gap:10px 14px; }
.vals div span { display:block; font-size:12px; color:var(--t2); }
.vals div b { font-size:19px; font-weight:600; font-variant-numeric:tabular-nums; }
.vals div b.auto { color:#ffffffb8; }
.meter h3 { font-size:12px; font-weight:500; color:var(--t2); display:flex; gap:8px; align-items:center; margin-bottom:8px; }
.meter h3 em { font-style:normal; background:var(--rec); color:#fff; font-weight:700; font-size:11px; padding:1px 5px; border-radius:4px; display:none; }
.meter.clip h3 em { display:inline; }
canvas { width:100%; height:34px; display:block; }
.scale { display:flex; justify-content:space-between; font-size:11px; color:var(--t3); margin-top:4px; }
.info { display:flex; justify-content:space-between; font-size:13px; color:var(--t2); }
.info b { color:var(--t); font-weight:600; }
@media (max-width: 860px) { main { grid-template-columns:1fr; } .screen { min-height:50vh; } }
</style>
</head>
<body>
<header>
  <h1>Cinema Camera · Monitor</h1>
  <div class="conn" id="conn"><i></i><span>Conectando...</span></div>
</header>
<main id="main">
  <div class="screen" id="screen">
    <img id="video" alt="Imagem ao vivo da câmera">
    <div class="msg" id="msg">Esperando a imagem do iPhone...</div>
    <div class="badge" id="badges"></div>
  </div>
  <aside class="side">
    <div class="card">
      <div class="tc"><i></i><b id="tc">00:00:00:00</b></div>
      <div class="clip" id="clip">—</div>
      <div class="buttons">
        <button class="recbtn" id="recbtn">Gravar</button>
        <button id="pausebtn">Pausar</button>
        <button id="audiobtn">Ouvir o som</button>
      </div>
    </div>
    <div class="card vals">
      <div><span id="k-format">Formato</span><b id="v-format">—</b></div>
      <div><span id="k-iso">ISO</span><b id="v-iso">—</b></div>
      <div><span id="k-shutter">Obturador</span><b id="v-shutter">—</b></div>
      <div><span id="k-wb">Balanço</span><b id="v-wb">—</b></div>
      <div><span>Foco</span><b id="v-focus">—</b></div>
      <div><span>Lente</span><b id="v-lens">—</b></div>
    </div>
    <div class="card meter" id="meter">
      <h3>Áudio <em>CLIP</em></h3>
      <canvas id="meters" width="600" height="68"></canvas>
      <div class="scale"><span>−60</span><span>−24</span><span>−12</span><span>−6</span><span>0 dB</span></div>
    </div>
    <div class="card info">
      <span>Bateria <b id="v-bat">—</b></span>
      <span>Livre <b id="v-free">—</b></span>
      <span>Perdidos <b id="v-drop">0</b></span>
    </div>
  </aside>
</main>
<script>
const $ = (id) => document.getElementById(id);
let last = null;

function setConn(ok) {
  $('conn').classList.toggle('on', ok);
  $('conn').querySelector('span').textContent = ok ? 'Conectado ao iPhone' : 'Sem conexão com o iPhone';
}

function val(id, text, auto, label, autoLabel) {
  $('v-' + id).textContent = text;
  $('v-' + id).classList.toggle('auto', !!auto);
  if (label) $('k-' + id).textContent = auto ? autoLabel : label;
}

function render(s) {
  last = s;
  document.body.classList.toggle('rec', s.rec === 'recording');
  document.body.classList.toggle('paused', s.rec === 'paused');
  $('screen').classList.toggle('rec', s.rec === 'recording');
  $('tc').textContent = s.tc;
  $('clip').textContent = s.clip + (s.look ? ' · ' + s.look : '');
  $('recbtn').textContent = s.rec === 'idle' ? 'Gravar' : 'Parar';
  $('pausebtn').textContent = s.rec === 'paused' ? 'Continuar' : 'Pausar';
  $('pausebtn').disabled = s.rec === 'idle';
  val('format', s.format);
  val('iso', s.iso, s.isoAuto, 'ISO', 'ISO auto');
  val('shutter', s.shutter, s.shutterAuto, 'Obturador', 'Obturador auto');
  val('wb', s.wb, s.wbAuto, 'Balanço', 'Balanço auto');
  val('focus', s.focus);
  val('lens', s.lens);
  $('v-bat').textContent = s.battery;
  $('v-free').textContent = s.free;
  $('v-drop').textContent = s.dropped;
  $('meter').classList.toggle('clip', s.clipping);
  drawMeters(s.levels, s.holds);
  const b = [];
  if (s.rec === 'recording') b.push('<span style="color:#ff453a">REC</span>');
  if (s.look) b.push('<span>' + s.look + '</span>');
  $('badges').innerHTML = b.join('');
}

function pos(db) { return Math.max(0, Math.min(1, (db + 60) / 60)); }
function drawMeters(levels, holds) {
  const c = $('meters'), x = c.getContext('2d');
  const w = c.width, h = c.height, bh = 26, gap = 16;
  x.clearRect(0, 0, w, h);
  for (let i = 0; i < 2; i++) {
    const y = i * (bh + gap);
    x.fillStyle = '#ffffff1f'; x.fillRect(0, y, w, bh);
    const d = levels[i];
    x.fillStyle = d > -6 ? '#ff453a' : d > -12 ? '#ffd60a' : '#30d158';
    x.fillRect(0, y, w * pos(d), bh);
    x.fillStyle = '#fff'; x.fillRect(Math.max(0, w * pos(holds[i]) - 3), y, 3, bh);
    x.fillStyle = '#0009';
    x.fillRect(w * 0.8, y, 2, bh); x.fillRect(w * 0.9, y, 2, bh);
  }
}

async function poll() {
  try {
    const r = await fetch('/status', { cache: 'no-store' });
    render(await r.json());
    setConn(true);
  } catch (e) { setConn(false); }
  setTimeout(poll, 250);
}

function startVideo() {
  const img = $('video');
  img.onload = () => { $('msg').style.display = 'none'; };
  img.onerror = () => { $('msg').style.display = 'block'; setTimeout(startVideo, 1500); };
  img.src = '/video?t=' + Date.now();
}

$('recbtn').onclick = () => fetch('/record', { method: 'POST' });
$('pausebtn').onclick = () => fetch('/pause', { method: 'POST' });

// som ao vivo: o iPhone manda PCM 16 bits mono; o navegador toca com pequeno atraso
let audioCtx = null, audioReader = null;
$('audiobtn').onclick = async () => {
  if (audioCtx) {
    try { audioReader && audioReader.cancel(); } catch (e) {}
    audioCtx.close(); audioCtx = null; $('audiobtn').classList.remove('on'); $('audiobtn').textContent = 'Ouvir o som';
    return;
  }
  const rate = (last && last.sampleRate) || 48000;
  audioCtx = new AudioContext({ sampleRate: rate });
  $('audiobtn').classList.add('on'); $('audiobtn').textContent = 'Parar o som';
  let next = 0, carry = null;
  try {
    const res = await fetch('/audio', { cache: 'no-store' });
    audioReader = res.body.getReader();
    while (audioCtx) {
      const { value, done } = await audioReader.read();
      if (done || !audioCtx) break;
      let bytes = value;
      if (carry) { const m = new Uint8Array(carry.length + bytes.length); m.set(carry); m.set(bytes, carry.length); bytes = m; carry = null; }
      if (bytes.length % 2) { carry = bytes.slice(bytes.length - 1); bytes = bytes.slice(0, bytes.length - 1); }
      const n = bytes.length / 2;
      if (!n) continue;
      const dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.length);
      const buf = audioCtx.createBuffer(1, n, rate);
      const ch = buf.getChannelData(0);
      for (let i = 0; i < n; i++) ch[i] = dv.getInt16(i * 2, true) / 32768;
      const src = audioCtx.createBufferSource();
      src.buffer = buf; src.connect(audioCtx.destination);
      const now = audioCtx.currentTime;
      if (next < now + 0.05 || next > now + 0.6) next = now + 0.15;
      src.start(next); next += buf.duration;
    }
  } catch (e) {}
};

poll();
startVideo();
</script>
</body>
</html>
"""#
}
