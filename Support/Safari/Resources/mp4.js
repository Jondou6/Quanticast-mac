// Chrome records MP4 in pieces, which survives a crash but seeks badly in many players. This turns the pieces into an
// ordinary MP4, whole or trimmed, without touching the picture or sound: the result only points at parts of the original.
const Mp4 = (() => {
  const str = (d, p) => String.fromCharCode(d.getUint8(p), d.getUint8(p + 1), d.getUint8(p + 2), d.getUint8(p + 3));
  const u64 = (d, p) => d.getUint32(p) * 4294967296 + d.getUint32(p + 4);
  function* kids(d, from, to) { for (let p = from; p + 8 <= to;) { let n = d.getUint32(p), h = 8; if (n === 1) { n = u64(d, p + 8); h = 16; } if (n === 0) n = to - p; if (n < h || p + n > to) return; yield { t: str(d, p + 4), p, b: p + h, e: p + n }; p += n; } }
  const kid = (d, x, t) => { for (const k of kids(d, x.b, x.e)) if (k.t === t) return k; };
  const path = (d, x, ...t) => t.reduce((a, k) => a && kid(d, a, k), x);

  async function open(blob) {
    const tracks = new Map(); let moov = null, at = 0, moof = null, moofAt = 0; const view = async (a, b) => new DataView(await blob.slice(a, b).arrayBuffer());
    while (at + 8 <= blob.size) {
      const h = await view(at, Math.min(at + 16, blob.size)); let n = h.getUint32(0), hd = 8; const t = str(h, 4); if (n === 1 && h.byteLength >= 16) { n = u64(h, 8); hd = 16; } if (n === 0) n = blob.size - at; if (n < hd) break;
      if (t === 'moov') {
        if (at + n > blob.size) break; moov = await view(at, at + n); const root = { b: hd, e: n };
        for (const k of kids(moov, hd, n)) if (k.t === 'trak') {
          const tk = kid(moov, k, 'tkhd'), md = path(moov, k, 'mdia', 'mdhd'), id = moov.getUint32(tk.b + (moov.getUint8(tk.b) ? 20 : 12)), scale = moov.getUint32(md.b + (moov.getUint8(md.b) ? 20 : 12)), hdl = path(moov, k, 'mdia', 'hdlr');
          tracks.set(id, { id, scale, trak: k, video: str(moov, hdl.b + 8) === 'vide', next: 0, off: [], size: [], time: [], cts: [], sync: [], end: 0, def: [0, 0, 0] });
        }
        const ex = kid(moov, root, 'mvex'); if (ex) for (const k of kids(moov, ex.b, ex.e)) if (k.t === 'trex') { const q = tracks.get(moov.getUint32(k.b + 4)); if (q) q.def = [moov.getUint32(k.b + 12), moov.getUint32(k.b + 16), moov.getUint32(k.b + 20)]; }
      } else if (t === 'moof' && moov) {
        if (at + n > blob.size) break; moof = await view(at, at + n); moofAt = at; let follow = 0;
        for (const tf of kids(moof, hd, n)) if (tf.t === 'traf') {
          const d = moof, hh = kid(d, tf, 'tfhd'), fl = d.getUint32(hh.b) & 0xffffff, tr = tracks.get(d.getUint32(hh.b + 4)); if (!tr) continue; let p = hh.b + 8, base = moofAt, [dur, size, flags] = tr.def;
          if (fl & 1) { base = u64(d, p); p += 8; } if (fl & 2) p += 4; if (fl & 8) { dur = d.getUint32(p); p += 4; } if (fl & 16) { size = d.getUint32(p); p += 4; } if (fl & 32) { flags = d.getUint32(p); p += 4; }
          const dt = kid(d, tf, 'tfdt'); let time = dt ? (d.getUint8(dt.b) ? u64(d, dt.b + 4) : d.getUint32(dt.b + 4)) : tr.next;
          for (const r of kids(d, tf.b, tf.e)) if (r.t === 'trun') {
            const v = d.getUint8(r.b), f = d.getUint32(r.b) & 0xffffff, c = d.getUint32(r.b + 4); let q = r.b + 8, o = follow || base, first = null; if (f & 1) { o = base + d.getInt32(q); q += 4; } if (f & 4) { first = d.getUint32(q); q += 4; }
            for (let i = 0; i < c; i++) {
              let du = dur, sz = size, fg = i === 0 && first !== null ? first : flags, ct = 0; if (f & 0x100) { du = d.getUint32(q); q += 4; } if (f & 0x200) { sz = d.getUint32(q); q += 4; } if (f & 0x400) { fg = d.getUint32(q); q += 4; } if (f & 0x800) { ct = v ? d.getInt32(q) : d.getUint32(q); q += 4; }
              if (o + sz > blob.size) break; // cut off here
              tr.off.push(o); tr.size.push(sz); tr.time.push(time); tr.cts.push(ct); tr.sync.push(!(fg & 0x10000)); o += sz; time += du; tr.end = time;
            }
            follow = o;
          } tr.next = time;
        }
      }
      at += n;
    }
    const all = [...tracks.values()].filter(t => t.off.length); if (!moov || !all.length) return null;
    const zero = Math.min(...all.map(t => t.time[0] / t.scale)), seconds = Math.max(...all.map(t => t.end / t.scale)) - zero, v = all.find(t => t.video);
    return { blob, moov, all, zero, seconds, keys: v ? v.time.filter((_, i) => v.sync[i]).map(t => t / v.scale - zero) : [0] };
  }

  const num = (...v) => { const d = new DataView(new ArrayBuffer(v.length * 4)); v.forEach((x, i) => d.setUint32(i * 4, x >>> 0)); return new Uint8Array(d.buffer); };
  const join = parts => { const o = new Uint8Array(parts.reduce((n, p) => n + p.length, 0)); let a = 0; for (const p of parts) { o.set(p, a); a += p.length; } return o; };
  const box = (t, ...parts) => { const b = join(parts); return join([num(b.length + 8), Uint8Array.from(t, c => c.charCodeAt(0)), b]); };
  const runs = a => { const r = []; for (const x of a) { const l = r[r.length - 1]; if (l && l[1] === x) l[0]++; else r.push([1, x]); } return r; };
  const list = (t, rows, v = 0) => box(t, num(v << 24, rows.length), nums(rows.flat(), 0, rows.length * (rows[0]?.length || 0)));

  /// An ordinary MP4 from `from` to `to` seconds. The start moves back to the nearest full picture.
  function make(m, from = 0, to = Infinity) {
    const start = [...m.keys].reverse().find(k => k <= from + 0.001) ?? m.keys[0] ?? 0, whole = from <= 0 && to >= m.seconds - 0.001, t0 = whole ? m.zero : m.zero + start, t1 = whole ? Infinity : m.zero + to, d = m.moov, MS = 1000;
    const parts = []; let picked = [];
    for (const t of m.all) { const a = t.time.findIndex(x => x / t.scale >= t0 - 1e-6), z = t.time.findIndex(x => x / t.scale >= t1 - 1e-6), b = z < 0 ? t.time.length : z; if (a >= 0 && b > a) picked.push({ t, a, b, chunks: [], end: b < t.time.length ? t.time[b] : t.end }); }
    // Data stays in its original order, so sound and picture remain side by side.
    const spans = []; for (const p of picked) { let i = p.a; while (i < p.b) { let j = i + 1, e = p.t.off[i] + p.t.size[i]; while (j < p.b && p.t.off[j] === e) { e += p.t.size[j]; j++; } spans.push({ p, n: j - i, o: p.t.off[i], e }); i = j; } } spans.sort((x, y) => x.o - y.o);
    let bytes = 0; for (const s of spans) { s.p.chunks.push({ at: bytes, n: s.n }); const l = parts[parts.length - 1]; if (l && l[1] === s.o) l[1] = s.e; else parts.push([s.o, s.e]); bytes += s.e - s.o; }
    const raw = k => new Uint8Array(d.buffer, d.byteOffset + k.p, k.e - k.p), big = bytes > 4e9, long = Math.max(...picked.map(p => p.end / p.t.scale - t0));
    const setTime = (k, v1, v0, n) => { const c = raw(k).slice(), w = new DataView(c.buffer); if (w.getUint8(8)) { w.setUint32(v1, Math.floor(n / 4294967296)); w.setUint32(v1 + 4, n >>> 0); } else w.setUint32(v0, Math.min(n, 0xffffffff)); return c; };
    const trak = (p, base) => {
      const { t, a, b } = p, time = t.time.slice(a, b), md = kid(d, t.trak, 'mdia'), mi = kid(d, md, 'minf'), sb = kid(d, mi, 'stbl'), len = p.end - time[0], gap = Math.round((time[0] / t.scale - t0) * MS), dur = Math.round(len / t.scale * MS), cts = t.cts.slice(a, b), sync = t.sync.slice(a, b);
      const st = [raw(kid(d, sb, 'stsd')), list('stts', runs(time.map((x, i) => (i + 1 < time.length ? time[i + 1] : p.end) - x)))];
      if (cts.some(x => x)) st.push(list('ctts', runs(cts), 1)); if (sync.some(x => !x)) st.push(list('stss', sync.flatMap((s, i) => s ? [[i + 1]] : [])));
      const sc = []; p.chunks.forEach((c, i) => { if (!sc.length || sc[sc.length - 1][1] !== c.n) sc.push([i + 1, c.n, 1]); }); st.push(list('stsc', sc), box('stsz', num(0, 0, b - a), num(...[])), big ? box('co64', num(0, p.chunks.length), big64(p.chunks.map(c => c.at + base))) : list('stco', p.chunks.map(c => [c.at + base])));
      st[st.length - 2] = box('stsz', num(0, 0, b - a), nums(t.size, a, b));
      const inner = (x, swap) => join([...kids(d, x.b, x.e)].map(k => swap(k) ?? raw(k)));
      const edits = gap > 0 ? [[gap, 0xffffffff, 0x10000], [dur, 0, 0x10000]] : [[dur, 0, 0x10000]], first = Math.min(...cts.slice(0, 8).map((c, i) => c + time[i] - time[0])); edits[edits.length - 1][1] = Math.max(0, first);
      return box('trak', join([...kids(d, t.trak.b, t.trak.e)].flatMap(k => k.t === 'edts' ? [] : k.t === 'tkhd' ? [setTime(k, 36, 28, dur + Math.max(0, gap)), box('edts', list('elst', edits))] : k.t !== 'mdia' ? [raw(k)] :
        [box('mdia', inner(md, q => q.t === 'mdhd' ? setTime(q, 32, 24, len) : q.t === 'minf' ? box('minf', inner(mi, r => r.t === 'stbl' ? box('stbl', ...st) : undefined)) : undefined))])));
    };
    const root = [...kids(d, 8, d.byteLength)], ftyp = box('ftyp', Uint8Array.from('isom', c => c.charCodeAt(0)), num(512), Uint8Array.from('isomiso2avc1mp41', c => c.charCodeAt(0)));
    const build = base => { const mv = root.find(k => k.t === 'mvhd'), c = setTime(mv, 32, 24, 0), w = new DataView(c.buffer); w.setUint32(w.getUint8(8) ? 28 : 20, MS); const c2 = setLong(c, Math.round(long * MS)); return box('moov', c2, ...picked.map(p => trak(p, base))); };
    const size = build(0).length, head = big ? 16 : 8, moov = build(ftyp.length + size + head), mdat = big ? join([num(1), Uint8Array.from('mdat', c => c.charCodeAt(0)), num(Math.floor((bytes + 16) / 4294967296), (bytes + 16) >>> 0)]) : join([num(bytes + 8), Uint8Array.from('mdat', c => c.charCodeAt(0))]);
    return { blob: new Blob([ftyp, moov, mdat, ...parts.map(([a, b]) => m.blob.slice(a, b))], { type: 'video/mp4' }), seconds: long, start: whole ? 0 : start };
  }
  const nums = (arr, a, b) => { const d = new DataView(new ArrayBuffer((b - a) * 4)); for (let i = a; i < b; i++) d.setUint32((i - a) * 4, arr[i]); return new Uint8Array(d.buffer); };
  const big64 = v => { const d = new DataView(new ArrayBuffer(v.length * 8)); v.forEach((x, i) => { d.setUint32(i * 8, Math.floor(x / 4294967296)); d.setUint32(i * 8 + 4, x >>> 0); }); return new Uint8Array(d.buffer); };
  const setLong = (c, n) => { const w = new DataView(c.buffer); if (w.getUint8(8)) { w.setUint32(32, Math.floor(n / 4294967296)); w.setUint32(36, n >>> 0); } else w.setUint32(24, n); return c; };
  return { open, make };
})();
