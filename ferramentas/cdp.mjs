// Chrome sem janela controlado pelo protocolo de depuração (só para testes e ícones).
import { spawn } from 'node:child_process';
const CHROME = 'C:/Program Files/Google/Chrome/Application/chrome.exe';
export const espera = (ms) => new Promise((r) => setTimeout(r, ms));
export async function abrirChrome(extra = []) {
  const porta = 9400 + Math.floor(Math.random() * 200);
  const proc = spawn(CHROME, ['--headless=new', '--hide-scrollbars', '--enable-unsafe-swiftshader', `--remote-debugging-port=${porta}`, `--user-data-dir=C:/Users/paulo_dqqgqds/AppData/Local/Temp/cc-teste-${Date.now()}`, '--no-first-run', ...extra, 'about:blank'], { stdio: 'ignore' });
  let alvo;
  for (let i = 0; i < 80 && !alvo; i++) { try { alvo = await (await fetch(`http://127.0.0.1:${porta}/json/new?about:blank`, { method: 'PUT' })).json(); } catch { await espera(250); } }
  const ws = new WebSocket(alvo.webSocketDebuggerUrl);
  let id = 0; const pend = new Map(); const ouvintes = [];
  ws.onmessage = (m) => { const d = JSON.parse(m.data); if (d.id && pend.has(d.id)) { pend.get(d.id)(d); pend.delete(d.id); } else if (d.method) ouvintes.forEach((f) => f(d)); };
  await new Promise((r) => (ws.onopen = r));
  const envia = (method, params = {}) => new Promise((r) => { const i = ++id; pend.set(i, r); ws.send(JSON.stringify({ id: i, method, params })); });
  const avalia = async (expr) => { const r = await envia('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true }); if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description || r.result.exceptionDetails.text); return r.result?.result?.value; };
  return { envia, avalia, ouvir: (f) => ouvintes.push(f), fechar: () => { ws.close(); proc.kill(); } };
}
