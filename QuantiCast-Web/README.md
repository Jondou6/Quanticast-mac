# QuantiClip on the web (formerly QuantiCast)

One source, five editions. `python3 build.py` (needs fonttools, brotli, Pillow) writes:

- `out/QuantiClip.html`: one file, opens by double-click in Chrome
- `out/site`: for a web server. Publishing notes and headers are in `sitenotes`
- `out/edge` and `out/safari`: the same extension for Edge and Safari. Safari's goes inside the Mac and iPhone apps: copy it to `Support/Safari/Resources` in the quanticast-mac repository
- `out/extension`: for Chrome. Load with chrome://extensions, Developer mode, Load unpacked

Files: `src.html` is the app, `mp4.js` the repair and lossless trimming, `ext` what only the extension has
(`sw.js` gathers guide steps, `content.js` names what was clicked, `ripple.js` highlights clicks).

## Tests

`node test/trim.js` trims the short recordings in `test/recordings` (Chrome VP9 + Opus, Chrome H.264 + Opus with the sound
track first, H.264 + AAC) at several points and checks each copy keeps its sound track, with every sound frame in the file.

## Phones and tablets

The web page doesn't record on a phone or tablet: those browsers can't record the screen, and a long recording is too big to
keep on one. It says so at the top and points to Chrome on a computer or the Windows and Mac apps. Snap still works with a
picture you open or paste, and Save goes through Share (Save to Files, Photos) on a phone.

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
