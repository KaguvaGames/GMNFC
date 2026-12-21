// Tests GMNFC.js without a browser:  node tests/web/test_js.mjs
import fs from "node:fs";
import vm from "node:vm";
const here = (p) => new URL(p, import.meta.url);
let passed = 0, failed = 0;
const check = (name, ok, detail = "") => { if (ok) passed++; else { failed++; console.log("FAIL", name, detail); } };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
globalThis.window = globalThis; globalThis.top = globalThis; globalThis.isSecureContext = true;
const js = fs.readFileSync(here("../../source/GMNFC_gml/extensions/GMNFC/GMNFC.js"), "utf8");
vm.runInThisContext(js);
let i = JSON.parse(__nfc_web_info());
check("no Web NFC", !i.supported && i.message.includes("Chrome on Android"), i.message);
vm.runInThisContext(fs.readFileSync(here("fake_ndefreader.js"), "utf8"));
i = JSON.parse(__nfc_web_info());
check("Web NFC", i.supported && i.enabled && i.needs_press && i.can_make_read_only && !i.can_verify);
globalThis.isSecureContext = false;
check("no https", JSON.parse(__nfc_web_info()).message.includes("https"));
globalThis.isSecureContext = true;
globalThis.top = {};
check("in a frame", JSON.parse(__nfc_web_info()).message.includes("frame"));
globalThis.top = globalThis;

const take = async () => { for (let k = 0; k < 200; k++) { const t = __nfc_web_take(); if (t) return JSON.parse(t); await sleep(5); } return { what: "(nothing)" }; };
const b64 = (hex) => Buffer.from(hex, "hex").toString("base64"), hex = (b) => Buffer.from(b, "base64").toString("hex");
const long = "c5000000012c" + "09".repeat(300);
const poster = "d1022c5370" + "9101155504" + Buffer.from("kaguva.com/abcdefghi").toString("hex") + "51010f5402" + Buffer.from("enA title here").toString("hex");
const messages = { text: "d101105402656e48656c6c6f2c20576f726c6421", "utf-16 text": "d101095482656efeff00e90041", link: "d1010455" + "04612e62", "short start of a link": "d101045501" + "612e62", data: "d407036b2e636f6d3a610102ff",
  mime: "d20302612f626869", app: "d40f07616e64726f69642e636f6d3a706b67636f6d2e612e62", two: "91010455046" + "12e62" + "5101045402646578", empty: "d00000", long, poster };
let n = 0;
for (const [name, m] of Object.entries(messages)) {
  __nfc_web_start();
  const t = await take();
  check(name + ": a tag", t.what === "tag" && t.uid === "04a1b2c3d4e5f6" && t.has_data, JSON.stringify(t));
  __nfc_web_request(++n, "write", t.tag, b64(m));
  const a = await take();
  check(name + ": written", a.what === "answer" && a.number === n && a.error === 0, JSON.stringify(a));
  __nfc_web_stop();
  __nfc_web_start();
  const r = await take(), back = hex(r.data);
  __nfc_web_stop();
  // a browser gives a link back whole, without the short start
  const want = name === "link" ? "d1010c5500" + Buffer.from("https://a.b").toString("hex") : name === "short start of a link" ? "d1010f5500" + Buffer.from("http://www.a.b").toString("hex")
    : name === "two" ? "91010c5500" + Buffer.from("https://a.b").toString("hex") + "5101045402646578" : m;
  if (name === "poster") check(name + ": back", back.includes(Buffer.from("https://kaguva.com/abcdefghi").toString("hex")) && back.includes(Buffer.from("A title here").toString("hex")), back);
  else check(name + ": back", back === want, `${back} instead of ${want}`);
}
__nfc_web_start();
let t = await take();
__nfc_web_request(50, "read", t.tag, "");
check("reading again", (await take()).error === -1);
__nfc_web_request(51, "write", t.tag + 5, b64("d00000"));
check("another tag", (await take()).error === -8);
__nfc_web_request(52, "write", t.tag, b64("d1010158" + "00"));
check("a record that browsers refuse", (await take()).error === -14);
__nfc_web_request(53, "write", t.tag, b64("d00000"));
__nfc_web_stop();
await sleep(120);
check("nothing comes after stop", __nfc_web_take() === "");
__nfc_web_request(54, "write", t.tag, b64("d00000"));
await sleep(60);
check("no answer without a scan", __nfc_web_take() === "");
__nfc_web_start();
t = await take();
__nfc_web_request(55, "lock", t.tag, "");
check("lock", (await take()).error === 0);
__nfc_web_request(56, "write", t.tag, b64("d00000"));
check("write after the lock", (await take()).error === -11);
__nfc_web_stop();
const real = window.NDEFReader.prototype.scan;
for (const [name, want] of [["NotAllowedError", -4], ["NotReadableError", -3], ["NotSupportedError", -1], ["InvalidStateError", -5]]) {
  window.NDEFReader.prototype.scan = () => Promise.reject(new DOMException("no", name));
  __nfc_web_start();
  const e = await take();
  check("scan: " + name, e.what === "stopped" && e.error === want, JSON.stringify(e));
}
window.NDEFReader.prototype.scan = real;
__nfc_web_start(); __nfc_web_stop(); __nfc_web_start();
check("stop and start at once", (await take()).what === "tag");
__nfc_web_stop();
console.log(`${passed} passed, ${failed} failed\nRESULT=${failed ? "FAIL" : "PASS"}`);
process.exit(failed ? 1 : 0);
