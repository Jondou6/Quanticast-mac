'use strict';
const $ = s => document.getElementById(s), ALL = { origins: ['<all_urls>'] }, tell = async (k, v = {}) => { const r = await chrome.runtime.sendMessage({ k, ...v }); if (r?.error) throw new Error(r.error); }, fail = t => { $('err').textContent = t; $('err').hidden = false; };
async function draw() { const g = (await chrome.storage.session.get('guide')).guide; $('idle').hidden = !!g?.on; $('live').hidden = !g?.on; if (g?.on) { $('n').textContent = g.paused ? `Paused at ${g.n}` : `${g.n} ${g.n === 1 ? 'step' : 'steps'}`; $('pause').textContent = g.paused ? 'Resume' : 'Pause'; $('undo').disabled = !g.n; } }
$('snap').onclick = () => tell('snap').then(close, () => fail('Safari doesn\'t allow a picture of this page. Choose Record the screen, then Snap, to capture a window instead.'));
const SAFARI = location.protocol === 'safari-web-extension:'; if (SAFARI) $('record').textContent = 'Record with the app';
$('record').onclick = () => tell('open', { hash: 'record' }).then(close); $('stop').onclick = () => tell('stop').then(close); $('pause').onclick = () => tell('pause'); $('undo').onclick = () => tell('undo');
$('guide').onclick = async () => { chrome.runtime.sendMessage({ k: 'want' }); const had = await chrome.permissions.contains(ALL); if (await chrome.permissions.request(ALL)) { if (had) await tell('start'); close(); } else fail('QuantiClip needs that permission to see clicks and take the pictures.'); };
chrome.storage.onChanged.addListener((c, area) => { if (area === 'session') draw(); }); draw();
