# QuantiCast on the web

One source, five editions. `python3 build.py` (needs fonttools, brotli, Pillow) writes:

- `out/QuantiCast.html`: one file, opens by double-click in Chrome
- `out/site`: for a web server. Publishing notes and headers are in `sitenotes`
- `out/edge` and `out/safari`: the same extension for Edge and Safari. Safari's goes inside the Mac and iPhone apps: copy it to `Support/Safari/Resources` in the quanticast-mac repository
- `out/extension`: for Chrome. Load with chrome://extensions, Developer mode, Load unpacked

Files: `src.html` is the app, `mp4.js` the repair and lossless trimming, `ext` what only the extension has
(`sw.js` gathers guide steps, `content.js` names what was clicked, `ripple.js` highlights clicks).

## Chrome Web Store: what the form asks

- Single purpose: record the screen, take screenshots, and turn clicks into step-by-step guides.
- activeTab: take a picture of the page when the person asks. scripting: notice clicks while a guide is being made, and
  highlight clicks while recording. storage, unlimitedStorage: keep recordings and guides in the browser.
- Access to all sites is optional. It is asked for only when someone starts a guide or turns on click highlighting.
- Data: nothing is collected or sent. No remote code. A privacy policy page is still required.
- Still needed: store screenshots, and the version in `ext/manifest.json` raised for every upload.

## Tested and not tested

Tested in Chrome for Testing 158: tab recording with sound and a test microphone, pause, trim, crash recovery, a tab changing size,
markup, guides from clicks (including frames from another site, dropdowns, double-clicks), PDF, Word and web page export.
Not tested: H.264 recording in ordinary Chrome (the test browser lacks it; trimming was checked on a separate H.264 file),
whole-screen and window sharing, a real GoToMeeting call, Brave, Edge itself (its edition was run in Chrome for Testing), Safari itself
(its edition was run in Apple's web engine on macOS 15), and Chrome's own permission question for all sites.
