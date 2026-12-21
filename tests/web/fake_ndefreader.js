// Plays Web NFC of a phone with one writable tag, for tests in a browser without NFC. It follows the W3C draft where
// GMNFC.js uses it: records in the draft's own form, promises, abort signals, NotSupportedError on a locked tag.
(function () {
  "use strict";
  let live = null, locked = false;
  let content = [{ recordType: "text", lang: "en", encoding: "utf-8", data: "a fake tag" }];
  // a poster holds a message: browsers give back its bytes. Links and texts are enough here
  const inside = (list) => list.flatMap((r, i) => {
    const text = r.recordType === "text", p = [...(text ? [r.lang.length, ...bytes(r.lang)] : [0]), ...bytes(r.data)];
    return [0x11 | (i ? 0 : 0x80) | (i === list.length - 1 ? 0x40 : 0), 1, p.length, text ? 0x54 : 0x55, ...p];
  });
  const bytes = (d) => d === undefined ? undefined : d.records ? new Uint8Array(inside(d.records)) : typeof d === "string" ? new TextEncoder().encode(d) : new Uint8Array(d);
  const view = (r) => { const b = bytes(r.data); return { ...r, data: b && new DataView(b.buffer, b.byteOffset, b.byteLength) }; };
  const wait = (signal, f) => new Promise((ok, no) => {
    if (signal && signal.aborted) return no(new DOMException("aborted", "AbortError"));
    const t = setTimeout(() => { try { ok(f()); } catch (e) { no(e); } }, 30);
    if (signal) signal.addEventListener("abort", () => { clearTimeout(t); no(new DOMException("aborted", "AbortError")); });
  });
  class NDEFReader {
    scan(o) {
      if (live) return Promise.reject(new DOMException("a scan runs already", "InvalidStateError"));
      live = this;
      if (o && o.signal) o.signal.addEventListener("abort", () => { live = null; });
      return wait(o && o.signal, () => { setTimeout(() => { if (live) this.onreading({ serialNumber: "04:a1:b2:c3:d4:e5:f6", message: { records: content.map(view) } }); }, 50); });
    }
    write(m, o) {
      return wait(o && o.signal, () => {
        if (locked) throw new DOMException("read-only", "NotSupportedError");
        for (const r of m.records) if (!r.recordType) throw new TypeError("a record without a type");
        content = m.records.length ? m.records : [{ recordType: "empty" }];
        window.__fakeContent = content;
      });
    }
    makeReadOnly(o) { return wait(o && o.signal, () => { locked = true; }); }
  }
  window.NDEFReader = NDEFReader;
})();
