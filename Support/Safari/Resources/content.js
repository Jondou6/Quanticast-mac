// In web pages, only while a guide is being made. Reports what was clicked, by its label. Never what was typed.
(() => {
  if (globalThis.__quanticast) return; globalThis.__quanticast = true;
  const CAN = 'a[href],button,input,select,textarea,summary,label,option,[role=button],[role=link],[role=menuitem],[role=menuitemcheckbox],[role=menuitemradio],[role=tab],[role=checkbox],[role=radio],[role=switch],[role=option],[role=combobox],[role=textbox],[role=searchbox],[role=treeitem],[contenteditable=""],[contenteditable=true]', top = window === window.top;
  const clean = (s, n = 70) => { s = (s || '').replace(/[\s\u0000-\u001f\u00a0]+/g, ' ').trim(); return [...s].length > n ? [...s].slice(0, n - 1).join('') + '…' : s; }, send = m => { try { chrome.runtime.sendMessage(m).catch(() => { }); } catch { off(); } };
  const up = e => e.parentElement || (e.getRootNode() instanceof ShadowRoot ? e.getRootNode().host : null), climb = (e, s) => { for (; e; e = up(e)) if (e.matches(s)) return e; return null; };
  const kind = e => { const r = e.getAttribute('role'), t = e.localName, y = t === 'input' ? e.type : ''; if (['button', 'link', 'tab', 'checkbox', 'switch'].includes(r)) return r; if (r === 'radio') return 'option'; if (r && /menuitem|option|treeitem/.test(r)) return ''; if (r === 'combobox' && t !== 'input') return 'list'; if (t === 'a') return 'link'; if (t === 'button' || t === 'summary' || /^(submit|button|reset|image|file|color)$/.test(y)) return 'button'; if (y === 'checkbox') return 'checkbox'; if (y === 'radio') return 'option'; if (y === 'range') return 'slider'; if (t === 'select') return 'list'; if (t === 'option') return ''; return 'box'; };
  const byId = (e, a) => clean((e.getAttribute(a) || '').split(/\s+/).map(i => i && e.getRootNode().getElementById?.(i)?.textContent || '').join(' '));
  function label(e) {
    const t = e.localName, field = t === 'textarea' || t === 'select' || t === 'input' && !/^(submit|button|reset|image)$/.test(e.type), typed = e.isContentEditable || /^(textbox|searchbox|combobox)$/.test(e.getAttribute('role') || '');
    const l = byId(e, 'aria-labelledby') || clean(e.getAttribute('aria-label')); if (l) return l; if (t === 'input' && !field) return clean(e.value || e.alt || (e.type === 'submit' ? 'Submit' : ''));
    if (field) { for (const x of e.labels || []) { const c = x.cloneNode(true); c.querySelectorAll('input,select,textarea,script,style').forEach(q => q.remove()); const s = clean(c.textContent).replace(/\s*[:*]+$/, ''); if (s) return s; } return clean(e.getAttribute('placeholder')) || clean(e.title); } // never its contents
    if (typed) return clean(e.getAttribute('placeholder') || e.getAttribute('data-placeholder') || e.title); return clean(e.innerText) || clean(e.title) || clean(e.querySelector('img[alt]')?.alt) || clean(e.querySelector('svg title')?.textContent);
  }
  const quote = (n, k) => k ? `the “${n}” ${k}` : `“${n}”`;
  function words(e) {
    let c = climb(e, CAN); if (c?.localName === 'label') c = c.control || null; if (c) { if (c.localName === 'option') c = c.closest('select') || c; const n = label(c), k = kind(c); if (n) return quote(n, k); if (k === 'box') return 'in the text box'; return null; }
    const own = e.matches('img') ? clean(e.alt) : e.childElementCount < 3 && (e.innerText || '').length <= 60 ? clean(e.innerText) : ''; return own ? quote(own, '') : null;
  }
  const target = ev => { const e = ev.composedPath()[0]; return e instanceof Element ? e : e?.parentElement; };
  let key = 0, over = null, timer = 0, still = false, offset = '';
  const spoil = () => { still = false; };
  function move(ev) {
    if (!ev.isTrusted) return; if (top) { const o = [ev.screenX - ev.clientX, ev.screenY - ev.clientY, innerWidth, innerHeight].map(Math.round).join(); if (o !== offset) { offset = o; send({ k: 'geo', sx: ev.screenX, sy: ev.screenY, x: ev.clientX, y: ev.clientY, w: innerWidth, h: innerHeight }); } }
    const e = target(ev), c = e && climb(e, CAN); if (c === over) return; over = c; still = false; clearTimeout(timer); if (c) timer = setTimeout(() => { key = Math.random(); still = true; send({ k: 'rest', key }); }, 140);
  }
  // A finger gives no warning, so the picture is taken as it lands, before it lifts and the page reacts
  function touch(ev) { if (!ev.isTrusted || ev.touches.length !== 1) return; clearTimeout(timer); over = null; key = Math.random(); still = true; send({ k: 'rest', key, now: true }); }
  function down(ev) {
    if (!ev.isTrusted || ev.button === 1 || ev.button > 2) return; const e = target(ev); if (!e) return; clearTimeout(timer); if (ev.detail > 1 && ev.button === 0) return ev.detail === 2 ? send({ k: 'double' }) : undefined;
    send({ k: 'click', key, still, right: ev.button === 2, what: words(e), top, x: ev.clientX, y: ev.clientY, w: innerWidth, h: innerHeight, sx: ev.screenX, sy: ev.screenY }); still = false; over = null;
  }
  function chose(ev) { const e = ev.composedPath()[0]; if (!ev.isTrusted || e?.localName !== 'select' || e.multiple) return; const n = label(e), o = clean(e.selectedOptions[0]?.textContent); if (o) send({ k: 'choose', what: n ? quote(n, 'list') : null, text: `“${o}”` + (n ? ` from the “${n}” list` : '') }); }
  const on = [['mousemove', move], ['mousedown', down], ['change', chose], ['scroll', spoil], ['wheel', spoil], ['keydown', spoil], ['resize', spoil], ['touchstart', touch], ['touchmove', spoil]];
  for (const [t, f] of on) addEventListener(t, f, { capture: true, passive: true });
  function off() { for (const [t, f] of on) removeEventListener(t, f, { capture: true }); clearTimeout(timer); globalThis.__quanticast = false; }
  chrome.runtime.onMessage.addListener(function h(m, from, reply) { if (m.ask === 'frames' && top) { reply({ w: innerWidth, h: innerHeight, l: [...document.querySelectorAll('iframe,frame')].map(f => { const r = f.getBoundingClientRect(); return { src: f.src, x: r.x + f.clientLeft, y: r.y + f.clientTop, w: f.clientWidth, h: f.clientHeight }; }).filter(r => r.w > 1 && r.h > 1) }); return; } if (m.off === 'guide') { off(); chrome.runtime.onMessage.removeListener(h); } });
})();
