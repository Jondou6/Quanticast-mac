// node test/trim.js — trims real Chrome recordings with mp4.js and checks that the sound comes through.
// The recordings are short MediaRecorder MP4s, made the way QuantiClip records (2 second pieces): VP9 + Opus,
// H.264 + Opus with the sound track first, and H.264 + AAC.
'use strict';
const fs = require('fs'), path = require('path'), vm = require('vm');
const here = __dirname, ctx = { Blob, DataView, Uint8Array, ArrayBuffer, Math, String, Map, Infinity };
vm.createContext(ctx); vm.runInContext(fs.readFileSync(path.join(here, '..', 'mp4.js'), 'utf8') + '\nthis.Mp4 = Mp4;', ctx);

const str = (d, p) => String.fromCharCode(d[p], d[p + 1], d[p + 2], d[p + 3]), u32 = (d, p) => ((d[p] << 24) | (d[p + 1] << 16) | (d[p + 2] << 8) | d[p + 3]) >>> 0;
function* kids(d, a, b) { while (a + 8 <= b) { const n = u32(d, a); if (n < 8 || a + n > b) return; yield { t: str(d, a + 4), b: a + 8, e: a + n }; a += n; } }
const kid = (d, x, ...t) => t.reduce((k, n) => k && [...kids(d, k.b, k.e)].find(c => c.t === n), x);

/// What a player sees in a finished file: each track's kind, samples and length, and whether every sample is in the file.
function tracks(d) {
  const moov = [...kids(d, 0, d.length)].find(k => k.t === 'moov'), mvhd = kid(d, moov, 'mvhd'), ms = u32(d, mvhd.b + (d[mvhd.b] ? 20 : 12));
  return [...kids(d, moov.b, moov.e)].filter(k => k.t === 'trak').map(k => {
    const md = kid(d, k, 'mdia'), sb = kid(d, md, 'minf', 'stbl'), hd = kid(d, md, 'mdhd'), scale = u32(d, hd.b + (d[hd.b] ? 20 : 12)), kind = str(d, kid(d, md, 'hdlr').b + 8);
    const sz = kid(d, sb, 'stsz'), n = u32(d, sz.b + 8), sizes = Array.from({ length: n }, (_, i) => u32(d, sz.b + 12 + 4 * i));
    const st = kid(d, sb, 'stts'); let time = 0; for (let i = 0; i < u32(d, st.b + 4); i++) time += u32(d, st.b + 8 + 8 * i) * u32(d, st.b + 12 + 8 * i);
    const sc = kid(d, sb, 'stsc'), co = kid(d, sb, 'stco'), rows = Array.from({ length: u32(d, sc.b + 4) }, (_, i) => [u32(d, sc.b + 8 + 12 * i), u32(d, sc.b + 12 + 12 * i)]);
    let s = 0, inside = true; for (let c = 0; c < u32(d, co.b + 4); c++) { const per = rows.filter(r => r[0] <= c + 1).at(-1)[1]; let o = u32(d, co.b + 8 + 4 * c); for (let j = 0; j < per && s < n; j++) { if (o + sizes[s] > d.length) inside = false; o += sizes[s++]; } }
    const edits = kid(d, k, 'edts', 'elst'), gap = edits && u32(d, edits.b + 12) === 0xffffffff ? u32(d, edits.b + 8) / ms : 0;
    return { kind, samples: n, seconds: time / scale, start: gap, all: s === n && inside };
  });
}

let failed = 0; const check = (ok, what) => { console.log((ok ? '  ok   ' : '  FAIL ') + what); if (!ok) failed++; };
(async () => {
  const dir = path.join(here, 'recordings');
  for (const f of fs.readdirSync(dir).filter(f => f.endsWith('.mp4')).sort()) {
    console.log(f); const m = await ctx.Mp4.open(new Blob([fs.readFileSync(path.join(dir, f))])); check(!!m, 'opens');
    const len = m.seconds, cuts = [[0, len], [0, len / 2], [len / 3, len - 0.4], [m.keys.at(-1) ?? 0, len], [len * 0.45, len * 0.55]];
    for (const [a, b] of cuts) {
      const out = ctx.Mp4.make(m, a, b), d = new Uint8Array(await out.blob.arrayBuffer()), t = tracks(d), v = t.find(x => x.kind === 'vide'), s = t.find(x => x.kind === 'soun'), want = b - out.start, span = `${a.toFixed(2)}–${b.toFixed(2)} s`;
      check(!!v && !!s, `${span}: picture and sound tracks kept`);
      if (!v || !s) continue;
      check(s.samples > 0 && v.samples > 0 && s.all && v.all, `${span}: ${v.samples} pictures, ${s.samples} sound frames, every one in the file`);
      check(Math.abs(s.start + s.seconds - want) < 0.15 && v.start + v.seconds < want + 0.15, `${span}: sound ${s.seconds.toFixed(2)} s for about ${want.toFixed(2)} s wanted (picture ${v.seconds.toFixed(2)} s)`); // in one recording the picture starts late, so it can be shorter
    }
  }
  console.log(failed ? `${failed} failed` : 'all passed'); process.exit(failed ? 1 : 0);
})();
