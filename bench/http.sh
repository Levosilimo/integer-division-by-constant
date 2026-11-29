#!/bin/sh
set -u

method=""; url=""; file=""; token=""; timeout=15; body="/dev/null"
while [ $# -gt 0 ]; do
    case "$1" in
        --get)     method=GET;  url=${2:?--get needs a URL}; shift ;;
        --post)    method=POST; url=${2:?--post needs a URL}; shift ;;
        --file)    file=${2:?--file needs a path}; shift ;;
        --token)   token=${2:-}; shift ;;
        --timeout) timeout=${2:-15}; shift ;;
        --body)    body=${2:-/dev/null}; shift ;;
        --client)  FORCE_CLIENT=${2:-}; shift ;;
        -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "http.sh: unknown argument $1" >&2; exit 2 ;;
    esac
    shift
done
[ -n "$method" ] && [ -n "$url" ] || { echo "http.sh: need --get URL or --post URL" >&2; exit 2; }
[ "$method" = POST ] && [ -z "$file" ] && { echo "http.sh: --post needs --file" >&2; exit 2; }

pick_client() {
    [ -n "${FORCE_CLIENT:-}" ] && { echo "$FORCE_CLIENT"; return; }
    for c in curl wget python3; do command -v "$c" >/dev/null 2>&1 && { echo "$c"; return; }; done
    echo none
}

client=$(pick_client)

why_curl() {
    case "$1" in
        6)  echo "http.sh: the name did not resolve (DNS)" >&2 ;;
        7)  echo "http.sh: could not connect (no route, or nothing listening)" >&2 ;;
        28) echo "http.sh: timed out after ${timeout}s" >&2 ;;
        35) echo "http.sh: TLS handshake failed" >&2 ;;
        5|60) echo "http.sh: the certificate did not verify" >&2 ;;
        0)  : ;;
        *)  echo "http.sh: curl exited $1" >&2 ;;
    esac
}

do_curl() {
    if [ "$method" = POST ]; then
        code=$(curl -s -m "$timeout" -o "$body" -w '%{http_code}' \
            -X POST "$url" ${token:+-H "Authorization: Bearer $token"} --data-binary "@$file")
        rc=$?
    else
        code=$(curl -s -m "$timeout" -o "$body" -w '%{http_code}' \
            ${token:+-H "Authorization: Bearer $token"} "$url")
        rc=$?
    fi
    [ "$rc" -ne 0 ] && { why_curl "$rc"; echo 000; return; }
    echo "${code:-000}"
}

do_wget() {
    hdr=$(mktemp)
    if [ "$method" = POST ]; then
        wget -q -S -T "$timeout" --method=POST -O "$body" \
            ${token:+--header="Authorization: Bearer $token"} --body-file="$file" "$url" 2>"$hdr" || true
    else
        wget -q -S -T "$timeout" -O "$body" \
            ${token:+--header="Authorization: Bearer $token"} "$url" 2>"$hdr" || true
    fi
    code=$(grep -o 'HTTP/[0-9.]* [0-9][0-9][0-9]' "$hdr" 2>/dev/null | tail -1 | awk '{print $2}')
    rm -f "$hdr"
    echo "${code:-000}"
}

do_python() {
    python3 - "$method" "$url" "$file" "$token" "$timeout" "$body" <<'PY'
import sys, urllib.request, urllib.error
method, url, path, token, timeout, body_path = sys.argv[1:7]
data = None
if method == "POST":
    with open(path, "rb") as f:
        data = f.read()
req = urllib.request.Request(url, data=data, method=method)
req.add_header("User-Agent", "refbench-http/1.0")
if token:
    req.add_header("Authorization", "Bearer " + token)
try:
    with urllib.request.urlopen(req, timeout=float(timeout)) as r:
        code, payload = r.status, r.read()
except urllib.error.HTTPError as e:
    code, payload = e.code, e.read()
except Exception:
    print("000"); sys.exit(0)
try:
    with open(body_path, "wb") as f:
        f.write(payload or b"")
except Exception:
    pass
print(code)
PY
}

case "$client" in
    curl)    do_curl ;;
    wget)    do_wget ;;
    python3) do_python ;;
    *)       echo "000"; exit 0 ;;
esac
