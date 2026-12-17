// Gathers a guide's steps while the person clicks through web pages. Safari may stop and restart this at any time,
// so everything that matters is in the database or in session storage.
'use strict';
const PAGE = 'app.html', SITES = ['http://*/*', 'https://*/*'];
const db = () => new Promise((ok, no) => { const r = indexedDB.open('quanticast', 2); r.onupgradeneeded = () => { for (const [n, k] of [['recs', 'id'], ['parts', ['id', 'n']], ['steps', 'id'], ['shots', 'id']]) if (!r.result.objectStoreNames.contains(n)) r.result.createObjectStore(n, { keyPath: k }); }; r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); });
const tx = async (store, f) => { const d = await db(); try { return await new Promise((ok, no) => { const t = d.transaction(store, 'readwrite'), q = f(t.objectStore(store)); t.oncomplete = () => ok(q?.result); t.onerror = t.onabort = () => no(t.error); }); } finally { d.close(); } };
const state = async () => (await chrome.storage.session.get('guide')).guide ?? { on: false };
async function setState(g) { await chrome.storage.session.set({ guide: g }); await chrome.action.setBadgeBackgroundColor?.({ color: g.paused ? '#6a6a70' : '#d6302a' }); await chrome.action.setBadgeTextColor?.({ color: '#ffffff' }); await chrome.action.setBadgeText({ text: g.on ? g.paused ? 'II' : String(g.n) : '' }); }
let line = Promise.resolve(); const inTurn = f => (line = line.then(f, f)); // one thing at a time, so steps keep their order
const wait = ms => new Promise(r => setTimeout(r, ms));

async function openPage(hash) { const here = chrome.runtime.getURL(PAGE), t = (await chrome.tabs.query({}).catch(() => [])).find(t => t.url?.startsWith(here)); if (t) { await chrome.tabs.update(t.id, { active: true }); await chrome.windows?.update(t.windowId, { focused: true }).catch(() => { }); // iPhones have no windows
    return true; } await chrome.tabs.create({ url: PAGE + '#' + hash }); return false; }
async function listen(id, file, on, frames) {
  await chrome.scripting.unregisterContentScripts({ ids: [id] }).catch(() => { }); const tabs = await chrome.tabs.query({ url: SITES }).catch(() => []);
  if (!on) { for (const t of tabs) chrome.tabs.sendMessage(t.id, { off: id }).catch(() => { }); return; }
  await chrome.scripting.registerContentScripts([{ id, js: [file], matches: SITES, allFrames: frames, runAt: 'document_start', persistAcrossSessions: false }]);
  const put = (t, o) => chrome.scripting.executeScript({ target: { tabId: t.id, allFrames: frames }, files: [file], ...o });
  for (const t of tabs) if (!t.discarded) (async () => put(t, { injectImmediately: true }))().catch(() => put(t)).catch(() => { }); // pages Safari protects refuse, which is fine
}
async function start() { if ((await state()).on) return; await tx('steps', s => s.clear()); await setState({ on: true, paused: false, n: 0, site: '' }); await listen('guide', 'content.js', true, true); }
async function stop() { const g = await state(); if (!g.on) return; await listen('guide', 'content.js', false); await inTurn(() => { }); const n = (await state()).n; await setState({ on: false, n, empty: !n }); await openPage('guide'); }
async function undo() { const g = await state(); if (!g.on || !g.n) return; const k = await tx('steps', s => s.getAllKeys()); await tx('steps', s => s.delete(k.at(-1))); await setState({ ...g, n: k.length - 1, site: '' }); }

// ---- pictures. Safari allows two a second, so one is taken early, while the pointer rests on something that can be clicked
let early = null, lastShot = 0; const geo = new Map();
async function picture(win, tries = 3) { for (; ;) try { lastShot = Date.now(); const d = await chrome.tabs.captureVisibleTab(win, { format: 'png' }), b = atob(d.slice(d.indexOf(',') + 1)), u = new Uint8Array(b.length); for (let i = 0; i < b.length; i++) u[i] = b.charCodeAt(i); return new Blob([u], { type: 'image/png' }); } catch (e) { if (--tries <= 0) throw e; await wait(550); } }
async function rest(m, tab) { if (!tab.active || (!m.now && Date.now() - lastShot < 600) || (await state()).paused) return; const at = Date.now(), blob = picture(tab.windowId, 1); blob.catch(() => { }); early = { tab: tab.id, key: m.key, at, blob }; }
async function inFrame(m, tab, from) { // without pointer movement to go by, as on an iPhone: ask the page where its frames are
  const [q] = await chrome.scripting.executeScript({ target: { tabId: tab.id, frameIds: [0] }, func: () => ({ w: innerWidth, h: innerHeight, l: [...document.querySelectorAll('iframe,frame')].map(f => { const r = f.getBoundingClientRect(); return { src: f.src, x: r.x + f.clientLeft, y: r.y + f.clientTop, w: f.clientWidth, h: f.clientHeight }; }).filter(r => r.w > 1 && r.h > 1) }) }).catch(() => []), r = q?.result; if (!r) return null; const same = r.l.filter(f => f.src === from.url), f = same.length === 1 ? same[0] : r.l.length === 1 ? r.l[0] : null; return f && [(f.x + m.x * f.w / m.w) / r.w, (f.y + m.y * f.h / m.h) / r.h];
}
async function place(m, tab, from) { // where in the picture, from 0 to 1. Inside a frame, worked out from the pointer's place on the screen
  if (m.top) return [m.x / m.w, m.y / m.h]; const g = geo.get(tab.id); if (!g) return inFrame(m, tab, from); const z = await Promise.resolve(chrome.tabs.getZoom?.(tab.id)).catch(() => 1) || 1, p = [(m.sx - g.sx + g.x * z) / (g.w * z), (m.sy - g.sy + g.y * z) / (g.h * z)]; return p.every(v => v >= 0 && v <= 1) ? p : null;
}
function click(m, tab, from) {
  const use = early && early.tab === tab.id && early.key === m.key && m.still && Date.now() - early.at < 4000 ? early.blob : null; early = null; const shot = (use ?? Promise.reject()).catch(() => picture(tab.windowId)); shot.catch(() => { });
  return inTurn(async () => {
    const g = await state(); if (!g.on || g.paused) return; const site = new URL(tab.url).hostname.replace(/^www\./, ''), what = m.what || 'the spot marked in the picture', verb = m.right ? 'right-click ' : 'click ', text = site !== g.site ? `On ${site}, ${verb}${what}` : verb[0].toUpperCase() + verb.slice(1) + what;
    await tx('steps', s => s.put({ id: Date.now(), blob: null, text, at: null })).catch(() => { }); const id = (await tx('steps', s => s.getAllKeys())).at(-1);
    try { const blob = await shot, at = await place(m, tab, from); await tx('steps', s => s.put({ id, blob, text, at, what })); } catch { await tx('steps', s => s.delete(id)); return; }
    await setState({ ...(await state()), n: (await tx('steps', s => s.getAllKeys())).length, site });
  });
}
const revise = f => inTurn(async () => { const g = await state(); if (!g.on || g.paused) return; const l = await tx('steps', s => s.getAll()), s = l.at(-1); if (!s) return; const t = f(s); if (t) await tx('steps', q => q.put({ ...s, text: t })); });

// ---- a screenshot of the page in front
async function snap() { const [t] = await chrome.tabs.query({ active: true, lastFocusedWindow: true }); const blob = await picture(t.windowId, 1); await tx('shots', s => s.put({ id: Date.now(), blob })); if (await openPage('snap')) chrome.runtime.sendMessage({ k: 'shot' }).catch(() => { }); }

const run = {
  start, stop, undo: () => inTurn(undo), snap, pause: async () => { const g = await state(); if (g.on) await setState({ ...g, paused: !g.paused }); }, want: () => chrome.storage.session.set({ want: Date.now() }), open: m => openPage(m.hash),
  ripple: async m => { if (!m.on || await chrome.permissions.contains({ origins: ['<all_urls>'] })) await listen('ripple', 'ripple.js', m.on, true); },
  click, rest, geo: (m, tab) => { geo.set(tab.id, m); }, double: () => revise(s => s.text.replace(/^Click |, click /, x => x.startsWith(',') ? ', double-click ' : 'Double-click ')),
  choose: m => revise(s => s.what === m.what ? s.text.replace(/^Click .*|, click .*/, x => (x[0] === ',' ? ', choose ' : 'Choose ') + m.text) : null)
};
chrome.runtime.onMessage.addListener((m, from, reply) => {
  const f = Object.hasOwn(run, m.k) && run[m.k]; if (!f) return; const page = ['click', 'rest', 'geo', 'double', 'choose'].includes(m.k); if (page !== !!(from.tab && !from.url?.startsWith(chrome.runtime.getURL('')))) return; // web pages only ever report clicks
  Promise.resolve(f(m, from.tab, from)).then(() => reply({ ok: true }), e => reply({ error: e.message })); return true;
});
chrome.commands.onCommand.addListener(async c => { if (c === 'snap') return snap().catch(() => openPage('snap')); if ((await state()).on) return stop(); if (await chrome.permissions.contains({ origins: ['<all_urls>'] })) await start(); else openPage('guide'); });
chrome.permissions.onAdded.addListener(async () => { const { want } = await chrome.storage.session.get('want'); await chrome.storage.session.remove('want'); if (want && Date.now() - want < 120000) await start(); }); // Safari's question closes the little window that asked
chrome.permissions.onRemoved.addListener(async () => { if ((await state()).on && !await chrome.permissions.contains({ origins: ['<all_urls>'] })) await stop(); });
