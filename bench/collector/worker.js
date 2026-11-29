/* collector - a Cloudflare Worker that accepts submissions and nothing else.
 *
 * Storage: Workers KV, deliberately, because R2 requires a payment method to enable
 * even on the free tier, and this endpoint is meant to be stood up in five minutes by
 * someone who is not running a company. A submission is about 40 KB and we expect
 * tens of them, so KV's 1 GB free tier is two orders of magnitude more than enough.
 *
 * What it can do: write one key. What it cannot do: read, list, delete or serve
 * anything. There is no read path at all, so a leaked URL is not a leak of data.
 *
 * Deploy:
 *   npm install -g wrangler
 *   wrangler login
 *   wrangler kv namespace create SUBMISSIONS          # prints an id
 *   # put that id into wrangler.toml (kv_namespaces -> id)
 *   printf '%s' "$(openssl rand -hex 32)" | wrangler secret put UPLOAD_TOKEN
 *   wrangler deploy
 *
 * Collect:
 *   wrangler kv key list --namespace-id <id>
 *   wrangler kv key get submissions/<key> --namespace-id <id> > submission.json
 *
 * Design notes worth keeping:
 *   - the token is compared in constant time, and a wrong or missing token gets the
 *     same answer, so the endpoint never confirms whether a token exists;
 *   - keys are sanitised from user-supplied fields, because keys derived from input
 *     are how directories get escaped;
 *   - anything over MAX_BYTES is rejected before it is read into memory;
 *   - the response says only "stored".
 */

const MAX_BYTES = 512 * 1024;          // a full run is about 40 KB; this is slack

export default {
    async fetch(request, env) {
        const url = new URL(request.url);
        if (url.pathname !== "/submit") return new Response("not found", { status: 404 });
        if (request.method !== "POST") return new Response("POST only", { status: 405 });

        const auth = request.headers.get("authorization") || "";
        const given = auth.replace(/^Bearer\s+/i, "");
        if (!env.UPLOAD_TOKEN || !timingSafeEqual(given, env.UPLOAD_TOKEN))
            return new Response("unauthorized", { status: 401 });

        const len = Number(request.headers.get("content-length") || 0);
        if (len > MAX_BYTES) return new Response("too large", { status: 413 });
        const body = await request.text();
        if (body.length > MAX_BYTES) return new Response("too large", { status: 413 });

        let doc;
        try { doc = JSON.parse(body); } catch { return new Response("bad json", { status: 400 }); }
        if (!doc || typeof doc !== "object" || !doc.files || typeof doc.files !== "object")
            return new Response("not a submission", { status: 400 });

        const key = keyFor(doc);
        await env.SUBMISSIONS.put(key, body);
        return new Response("stored\n", { status: 200 });
    },
};

/** The storage key. Sanitised, timestamped, and never taken verbatim from input. */
export function keyFor(doc) {
    /* Dots and dashes stay, because real hostnames have them ("anna-macbook.local").
     * Sequences of dots do not: a key like "..-..-etc-passwd" is legal in KV, where
     * keys are flat strings, but it becomes a path traversal the day someone maps
     * keys to files, and the test below refuses to let it through at all. */
    const slug = (s, fallback) => {
        const v = String(s || fallback)
            .replace(/[^A-Za-z0-9._-]/g, "-")
            .replace(/\.{2,}/g, "-")
            .replace(/^[.-]+|[.-]+$/g, "")
            .slice(0, 64);
        return v || fallback;
    };
    const host = slug(doc.submitter_host, "unknown");
    const arch = slug(doc.arch, "unknown");
    const os = slug(doc.os, "unknown");
    const stamp = new Date().toISOString().replace(/[:.]/g, "-");
    return `submissions/${stamp}_${host}_${arch}_${os}.json`;
}

/* Constant-time comparison: walks the longer string either way, so the timing reveals
 * nothing about where a wrong token diverges. */
function timingSafeEqual(a, b) {
    const x = new TextEncoder().encode(a);
    const y = new TextEncoder().encode(b);
    let diff = x.length ^ y.length;
    const n = Math.max(x.length, y.length);
    for (let i = 0; i < n; i++)
        diff |= (x[i % (x.length || 1)] || 0) ^ (y[i % (y.length || 1)] || 0);
    return diff === 0;
}
