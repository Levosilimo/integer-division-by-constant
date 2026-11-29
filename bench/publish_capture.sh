#!/bin/sh
set -eu
cd "$(dirname "$0")/.." || exit 1

ACCOUNT=${SUDO_USER:-${CAPTURE_OWNER:-}}
if [ -n "$ACCOUNT" ] && [ "$ACCOUNT" != root ]; then
    home=$(getent passwd "$ACCOUNT" 2>/dev/null | cut -d: -f6 || true)
    if [ -n "${home:-}" ] && [ -d "$home" ]; then
        export HOME="$home" XDG_CONFIG_HOME="$home/.config" USER="$ACCOUNT" LOGNAME="$ACCOUNT"
        echo "   publish: acting as $ACCOUNT (HOME=$HOME)"
    fi
fi

file=${1:-}
host=${2:-$(uname -n | cut -d. -f1)}
stamp=${3:-$(date -u +%Y%m%dT%H%M%SZ)}
if [ -z "$file" ] || [ ! -f "$file" ]; then
    echo "   publish: no such capture: ${file:-<none>}" >&2
    exit 2
fi
remote_url=$(git remote get-url origin 2>/dev/null || true)
github=no
case "$remote_url" in
    https://github.com/*|git@github.com:*) github=yes ;;
esac

has_gh_helper() {
    if git config --get-urlmatch credential.helper https://github.com 2>/dev/null | grep -q 'gh auth git-credential'; then
        return 0
    fi
    git config --get-all credential.helper 2>/dev/null | grep -q 'gh auth git-credential'
}

push_once() {
    upstream=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)
    if [ -n "$upstream" ]; then
        "$@" push --quiet
    else
        branch=$(git symbolic-ref --short HEAD 2>/dev/null || echo master)
        echo "   publish: this clone tracks no upstream; pushing to origin $branch"
        "$@" push --quiet origin "$branch"
    fi
}

if [ "$github" = yes ] && ! has_gh_helper && command -v gh >/dev/null 2>&1 && \
        gh auth status -h github.com >/dev/null 2>&1; then
    if gh auth setup-git -h github.com >/dev/null 2>&1; then
        echo "   publish: configured git to use the gh CLI's credentials (no credential.helper was set for github.com)"
    fi
fi

UPLOADED=no
UPLOAD_WHY="the upload was not attempted"

upload() {
    env_file=${COLLECTOR_ENV:-${HOME:-/root}/.config/arch-bench/collector.env}
    if [ -f "$env_file" ]; then
        set -a; . "$env_file"; set +a
    fi
    if [ -z "${COLLECTOR_URL:-}" ] || [ -z "${COLLECTOR_TOKEN:-}" ]; then
        echo "   collector: no URL/token configured, skipping the duplicate upload"
        UPLOAD_WHY="no collector configured"
        return 0
    fi
    code=$(sh "$(dirname "$0")/http.sh" --post "${COLLECTOR_URL%/}/capture?name=$(basename "$file")" \
        --file "$file" --token "$COLLECTOR_TOKEN" --timeout 60 \
        --body /tmp/collector-reply.$$ 2>/dev/null || echo 000)
    case "$code" in
        200|201)
            sha=$(sed -n 's/.*"sha256": *"\([0-9a-f]*\)".*/\1/p' /tmp/collector-reply.$$ | head -1)
            local_sha=$(sha256sum "$file" | cut -d' ' -f1)
            if [ -n "$sha" ] && [ "$sha" != "$local_sha" ]; then
                echo "   collector: uploaded, but the server's sha256 ($sha) is not this file's ($local_sha)" >&2
            else
                echo "   collector: uploaded $(basename "$file") (${code})"
                UPLOADED=yes
            fi
            ;;
        409)
            echo "   collector: a different capture is already stored under this name - not overwritten" >&2
            UPLOAD_WHY="the collector already holds a different file under this name"
            ;;
        000)
            echo "   collector: unreachable (${COLLECTOR_URL})" >&2
            UPLOAD_WHY="the collector did not answer"
            ;;
        *)
            echo "   collector: refused with HTTP $code: $(head -c 200 /tmp/collector-reply.$$)" >&2
            UPLOAD_WHY="the collector refused with HTTP $code"
            ;;
    esac
    rm -f /tmp/collector-reply.$$
}

upload

if [ "${CAPTURE_GIT_PUSH:-no}" != yes ]; then
    if [ "$UPLOADED" = yes ]; then
        echo "   publish: git push is off (default) - the capture is in the collector, which is the main path"
        exit 0
    fi
    cat >&2 <<NOWHERE
   publish: NOT PUBLISHED - $UPLOAD_WHY, and git push is off (default), so this capture exists only here:
            $file
            Copy it off this machine (on a live stick it is already in refbench-results) and hand it over.
NOWHERE
    exit 3
fi

if ! git rev-parse --git-dir >/dev/null 2>&1; then
    if [ "$UPLOADED" = yes ]; then
        echo "   publish: no git checkout here (bundle mode) - the upload above is the only sink, and it succeeded"
    else
        echo "   publish: no git checkout here (bundle mode) and $UPLOAD_WHY - the capture is only at $file" >&2
        exit 3
    fi
    exit 0
fi

git add -- "$file"
if git diff --cached --quiet; then
    echo "   publish: nothing to publish (this host already pushed a capture named $(basename "$file"))"
    exit 0
fi

msg=$(mktemp)
cat > "$msg" <<EOF
capture: $host $stamp

Measurement from scripts/capture_machine.sh on $host: the machine was prepared with
scripts/prepare_machine.sh (verdict in the capture header, including perf_event_paranoid),
the first run in that state was discarded (F160), and the machine was restored afterwards.
The capture is the only file this commit touches.
EOF
git commit --quiet -F "$msg"
rm -f "$msg"

export GIT_TERMINAL_PROMPT=0
export GIT_ASKPASS=/bin/false

if command -v gh >/dev/null 2>&1 && gh auth status -h github.com >/dev/null 2>&1; then
    if push_once git -c credential.helper= -c credential.helper="!gh auth git-credential" 2>/tmp/publish-err.$$; then
        rm -f /tmp/publish-err.$$
        echo "   publish: pushed $(git rev-parse --short HEAD) with the gh CLI's credential - the commit is on GitHub"
        exit 0
    fi
    echo "   publish: the gh-credential push failed, trying the configured credentials"
fi

if push_once git 2>/tmp/publish-err.$$; then
    rm -f /tmp/publish-err.$$
    echo "   publish: pushed $(git rev-parse --short HEAD) - the commit is on GitHub, nothing else to do"
    exit 0
fi

err=$(tail -3 /tmp/publish-err.$$ 2>/dev/null || true)
rm -f /tmp/publish-err.$$

echo "   publish: the commit is local and the push failed." >&2
[ -n "$err" ] && printf '   %s\n' "$err" >&2
cat >&2 <<EOF
   finish it with either of:
     cd $(pwd) && gh auth setup-git -h github.com && git push
     cd $(pwd) && git push            # if your credentials are otherwise set up
   the capture is committed, so nothing is lost.
EOF
exit 1
