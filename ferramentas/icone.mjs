// Gera o ícone 1024×1024 do app (fundo preto, anel claro, ponto vermelho).
import fs from 'node:fs';
import { abrirChrome, espera } from './cdp.mjs';
const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
<defs><radialGradient id="g" cx="50%" cy="38%" r="75%"><stop offset="0" stop-color="#2a2a2c"/><stop offset="1" stop-color="#0b0b0c"/></radialGradient></defs>
<rect width="1024" height="1024" fill="url(#g)"/>
<circle cx="512" cy="512" r="268" fill="none" stroke="#f2f2f0" stroke-width="30"/>
<circle cx="512" cy="512" r="196" fill="#151516"/>
<circle cx="512" cy="512" r="92" fill="#ff453a"/>
</svg>`;
const c = await abrirChrome();
await c.envia('Emulation.setDeviceMetricsOverride', { width: 1024, height: 1024, deviceScaleFactor: 1, mobile: false });
await c.envia('Page.navigate', { url: 'data:text/html,' + encodeURIComponent(`<style>*{margin:0}svg{display:block;width:1024px;height:1024px}</style>${svg}`) });
await espera(600);
const f = await c.envia('Page.captureScreenshot', { format: 'png' });
fs.writeFileSync(new URL('../Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png', import.meta.url), Buffer.from(f.result.data, 'base64'));
c.fechar();
console.log('ícone ok');
