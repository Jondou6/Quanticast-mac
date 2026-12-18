// In web pages, only while recording with "Highlight clicks" on: a ring where the pointer was pressed.
(() => {
  if (globalThis.__quanticastRing) return; globalThis.__quanticastRing = true;
  const ring = e => {
    if (!e.isTrusted || !document.documentElement) return; const h = document.createElement('div'); h.style.cssText = `all:initial;position:fixed;left:${e.clientX - 24}px;top:${e.clientY - 24}px;width:48px;height:48px;pointer-events:none;z-index:2147483647`; const r = h.attachShadow({ mode: 'closed' }).appendChild(document.createElement('div')); r.style.cssText = 'box-sizing:border-box;width:48px;height:48px;border-radius:50%;border:4px solid #ff7a00;background:#ff7a0040;box-shadow:0 0 0 1.5px #ffffffcc';
    document.documentElement.append(h); r.animate([{ transform: 'scale(.45)', opacity: 1 }, { transform: 'scale(1)', opacity: 1, offset: .4 }, { transform: 'scale(1.1)', opacity: 0 }], { duration: 520, easing: 'ease-out', fill: 'forwards' }).onfinish = () => h.remove();
  };
  addEventListener('mousedown', ring, { capture: true, passive: true });
  chrome.runtime.onMessage.addListener(function f(m) { if (m.off === 'ripple') { removeEventListener('mousedown', ring, { capture: true }); globalThis.__quanticastRing = false; chrome.runtime.onMessage.removeListener(f); } });
})();
