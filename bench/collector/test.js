/* test.js - the worker's logic, tested without deploying anything.
 *
 * There is no Cloudflare account in this loop: the handler takes a request and an
 * env object, so a fake one is enough to check the parts that matter - that a wrong
 * token gets the same answer as no token, that an oversized body is rejected before
 * it is stored, that a non-submission is refused, and that a key can never be
 * steered outside its prefix by a hostile hostname.
 *
 * Run: node test.js
 */
import assert from "node:assert/strict";
import worker, { keyFor } from "./worker.js";

const TOKEN = "s3cret-token-value";
let stored = [];

function env() {
    return {
        UPLOAD_TOKEN: TOKEN,
        SUBMISSIONS: {
            async put(key, value) { stored.push({ key, value }); },
        },
    };
}

function req(path, opts = {}) {
    return new Request("https://x.workers.dev" + path, opts);
}

const good = JSON.stringify({
    submitter_host: "friend-laptop",
    arch: "aarch64",
    os: "macos",
    files: { "envreport.csv": "# arch=aarch64\n", "e11_portable.csv": "# x\n" },
});

let failures = 0;
async function check(name, fn) {
    stored = [];
    try { await fn(); console.log("  ok   " + name); }
    catch (e) { failures++; console.log("  FAIL " + name + ": " + e.message); }
}

await check("wrong path is 404", async () => {
    const r = await worker.fetch(req("/nope", { method: "POST" }), env());
    assert.equal(r.status, 404);
});

await check("GET is refused", async () => {
    const r = await worker.fetch(req("/submit"), env());
    assert.equal(r.status, 405);
});

await check("missing token is 401", async () => {
    const r = await worker.fetch(req("/submit", { method: "POST", body: good }), env());
    assert.equal(r.status, 401);
});

await check("wrong token is 401, same answer as missing", async () => {
    const a = await worker.fetch(req("/submit", {
        method: "POST", body: good, headers: { authorization: "Bearer wrong" } }), env());
    const b = await worker.fetch(req("/submit", { method: "POST", body: good }), env());
    assert.equal(a.status, 401);
    assert.equal(await a.text(), await b.text());
});

await check("a token that is a prefix of the real one is refused", async () => {
    const r = await worker.fetch(req("/submit", {
        method: "POST", body: good, headers: { authorization: "Bearer " + TOKEN.slice(0, 8) } }), env());
    assert.equal(r.status, 401);
});

await check("oversized body is 413 and nothing is stored", async () => {
    const big = "x".repeat(600 * 1024);
    const r = await worker.fetch(req("/submit", {
        method: "POST", body: big, headers: { authorization: "Bearer " + TOKEN } }), env());
    assert.equal(r.status, 413);
    assert.equal(stored.length, 0);
});

await check("invalid json is 400", async () => {
    const r = await worker.fetch(req("/submit", {
        method: "POST", body: "{not json", headers: { authorization: "Bearer " + TOKEN } }), env());
    assert.equal(r.status, 400);
});

await check("json that is not a submission is 400", async () => {
    const r = await worker.fetch(req("/submit", {
        method: "POST", body: '{"hello":"world"}', headers: { authorization: "Bearer " + TOKEN } }), env());
    assert.equal(r.status, 400);
});

await check("a good submission is stored once, under submissions/", async () => {
    const r = await worker.fetch(req("/submit", {
        method: "POST", body: good, headers: { authorization: "Bearer " + TOKEN } }), env());
    assert.equal(r.status, 200);
    assert.equal(stored.length, 1);
    assert.ok(stored[0].key.startsWith("submissions/"), stored[0].key);
    assert.equal(stored[0].value, good);
});

await check("a hostile hostname cannot escape the prefix", async () => {
    const key = keyFor({ submitter_host: "../../etc/passwd", arch: "x", os: "y" });
    assert.ok(key.startsWith("submissions/"), key);
    assert.ok(!key.includes(".."), key);
    assert.ok(!key.includes("/etc"), key);
});

console.log(failures === 0 ? "\nall checks passed" : "\n" + failures + " failed");
process.exit(failures === 0 ? 0 : 1);
