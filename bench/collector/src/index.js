/**
 * arch-bench-collector - where a capture lands when the machine that took it holds no repository credential.
 *
 * The contract is deliberately small, because it has to be implemented by a shell script on a borrowed machine and
 * read by a Python script on ours:
 *
 *   POST /capture?name=<file>_refbench.csv     Authorization: Bearer <token>     body: the CSV, verbatim
 *       201 {"name","bytes","sha256","host","cpu_brand","machine_prep","pmu","rows"}
 *       400 a body that is not a capture, or a name that is not a capture name
 *       409 the same name already stored with a different body (a capture is never overwritten silently)
 *       200 the same name and the same bytes: idempotent, so a retried upload is not an error
 *
 *   GET  /captures                              Authorization: Bearer <token>
 *       200 [{"name","bytes","sha256","host","cpu_brand","machine_prep","pmu","rows","uploaded"}]
 *
 *   GET  /capture/<name>                        Authorization: Bearer <token>
 *       200 the CSV, byte for byte
 *
 *   GET  /health                                 no token
 *       200 {"ok":true,"captures":<n>}
 *
 * Three of the refusals are the same ones the capturing script makes, restated here because a capture can reach this
 * endpoint from a machine whose client is an older version: a body without a `# machine_prep=` line is a file nobody
 * can say what clock it was taken on, one whose `# pmu=` is not `cycles` is a TSC-timed file that reads like a
 * cycle-timed one, and a name that is not `<host>_<stamp>_refbench.csv` cannot be filed next to the others.
 *
 * Nothing here parses cycles. The collector stores what it is given and says what it saw in the header; the gates that
 * decide whether a number is true live in the repository, and a copy of them here would be a second place to be wrong.
 */

const NAME = /^[A-Za-z0-9._-]{1,120}_refbench\.csv$/;
const MAX_BYTES = 1 << 20; // a capture is ~8 KiB; anything near a megabyte is not one

async function sha256(bytes) {
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** The header fields a capture carries, and the count of measured rows. */
function describe(text) {
  // `hostname` and not `host`: the capture writes `# hostname=<uname -n>`, and a reader keyed on `host` stored an
  // empty string for every capture it ever accepted, which is what the listing then showed.
  const out = { host: "", hostname: "", cpu_brand: "", machine_prep: "", pmu: "", rows: 0 };
  for (const line of text.split("\n")) {
    // A measured row is `<block>,<field>,...`; a header line starts with `#` and is read below. The letter-named
    // blocks this used to count (I, J, L, K) are the format the core printed before its blocks were named for the
    // question they ask, and after that every capture was refused as "only 0 measured rows".
    if (line && !line.startsWith("#")) out.rows++;
    if (!line.startsWith("#")) continue;
    const m = /^#\s*([a-z_]+)=(.*)$/.exec(line);
    if (!m) continue;
    if (m[1] in out) out[m[1]] = m[2].trim();
  }
  if (!out.host && out.hostname) out.host = out.hostname;
  return out;
}

function json(body, status = 200) {
  return new Response(JSON.stringify(body, null, 2) + "\n", {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

function authorized(request, env) {
  const header = request.headers.get("authorization") || "";
  const token = header.replace(/^Bearer\s+/i, "");
  if (!env.COLLECTOR_TOKEN) return false;
  // constant-time compare is not available for strings here, and it does not need to be: the token is 32 bytes of
  // randomness and the endpoint is rate-limited by Cloudflare long before a timing attack is interesting.
  return token.length === env.COLLECTOR_TOKEN.length && token === env.COLLECTOR_TOKEN;
}

async function upload(request, env, url) {
  const name = url.searchParams.get("name") || "";
  if (!NAME.test(name)) {
    return json({ error: "name must be <host>_<stamp>_refbench.csv" }, 400);
  }
  const buf = await request.arrayBuffer();
  if (buf.byteLength === 0) return json({ error: "empty body" }, 400);
  if (buf.byteLength > MAX_BYTES) return json({ error: `body is larger than ${MAX_BYTES} bytes` }, 413);
  const bytes = new Uint8Array(buf);
  const text = new TextDecoder().decode(bytes);
  const seen = describe(text);
  if (!text.startsWith("#")) return json({ error: "not a capture: it does not start with a # header" }, 400);
  if (!seen.machine_prep || seen.machine_prep.includes("not-prepared")) {
    return json({ error: "no machine_prep verdict: the file does not say what clock it was taken on" }, 400);
  }
  if (!seen.pmu.startsWith("cycles")) {
    return json({ error: `pmu=${seen.pmu || "missing"}: the counters did not open, so this is not a cycle count` }, 400);
  }
  if (seen.rows < 10) return json({ error: `only ${seen.rows} measured rows` }, 400);

  const hash = await sha256(bytes);
  const existing = await env.CAPTURES.getWithMetadata(name, { type: "arrayBuffer" });
  if (existing.value) {
    const same = (await sha256(new Uint8Array(existing.value))) === hash;
    if (same) return json({ name, bytes: bytes.byteLength, sha256: hash, ...seen, duplicate: true }, 200);
    return json({ error: "a different capture is already stored under this name", stored: existing.metadata }, 409);
  }
  const uploaded = new Date().toISOString();
  await env.CAPTURES.put(name, bytes, {
    metadata: { ...seen, bytes: bytes.byteLength, sha256: hash, uploaded },
  });
  return json({ name, bytes: bytes.byteLength, sha256: hash, ...seen, uploaded }, 201);
}

async function list(env) {
  const out = [];
  let cursor;
  do {
    const page = await env.CAPTURES.list({ cursor, limit: 1000 });
    for (const key of page.keys) out.push({ name: key.name, ...(key.metadata || {}) });
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);
  out.sort((a, b) => String(b.uploaded).localeCompare(String(a.uploaded)));
  return json(out);
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";

    if (path === "/health") {
      const page = await env.CAPTURES.list({ limit: 1 });
      return json({ ok: true, captures: page.list_complete ? page.keys.length : "many" });
    }
    if (!authorized(request, env)) {
      return json({ error: "unauthorized: send Authorization: Bearer <token>" }, 401);
    }
    if (path === "/capture" && request.method === "POST") return upload(request, env, url);
    if (path === "/captures" && request.method === "GET") return list(env);
    const m = /^\/capture\/([^/]+)$/.exec(path);
    if (m && request.method === "GET") {
      const name = decodeURIComponent(m[1]);
      if (!NAME.test(name)) return json({ error: "not a capture name" }, 400);
      const got = await env.CAPTURES.getWithMetadata(name, { type: "arrayBuffer" });
      if (!got.value) return json({ error: "no such capture" }, 404);
      return new Response(got.value, {
        headers: {
          "content-type": "text/csv; charset=utf-8",
          "content-disposition": `attachment; filename="${name}"`,
          "x-sha256": got.metadata?.sha256 || "",
          "cache-control": "no-store",
        },
      });
    }
    return json({ error: "not found", paths: ["POST /capture?name=", "GET /captures", "GET /capture/<name>", "GET /health"] }, 404);
  },
};
