#!/usr/bin/env bash
# Test suite for `ai-files-models` (list models / emit LiteLLM model_list).
#
# Conventions match tests/test-config.sh: self-cleaning mktemp workspace,
# PASS/FAIL counters, exit 1 on any failure.
#
# Hermetic: NO network — a local mock HTTP server (python3 stdlib only) plays
# the proxy endpoint in three modes:
#   both   (default): 200 with x-api-key: good OR Authorization: Bearer good
#   bearer:           200 ONLY with Authorization: Bearer good (retry path)
#   page:             has_more/last_id pagination over two calls (?after=)
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$REPO_ROOT/bin/ai-files-models"

if [[ ! -x "$BIN" ]]; then
    echo "ERROR: missing executable: $BIN" >&2
    exit 2
fi
command -v python3 >/dev/null 2>&1 || { echo "ERROR: missing python3" >&2; exit 2; }

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

BASE="$(mktemp -d "${TMPDIR:-/tmp}/ai-files-models-test.XXXXXX")"
PIDS=""
cleanup() {
    # shellcheck disable=SC2086
    [[ -n "$PIDS" ]] && kill $PIDS 2>/dev/null
    rm -rf "$BASE"
}
trap cleanup EXIT

# --- mock server -----------------------------------------------------------

cat > "$BASE/mock.py" <<'PY'
import http.server
import json
import sys
from urllib.parse import parse_qs, urlsplit

MODE, PORTFILE = sys.argv[1], sys.argv[2]

M1 = {"id": "claude-opus-5-6", "name": "claude-opus-5-6", "provider": "Claude",
      "context": "1M", "inputPer1M": 30, "outputPer1M": 120,
      "cacheReadPer1M": 0.6, "modalities": ["vision"]}
M2 = {"id": "claude-haiku-5-5", "name": "claude-haiku-5-5", "provider": "Claude",
      "context": "1M", "inputPer1M": 8, "outputPer1M": 60,
      "cacheReadPer1M": 2.22, "modalities": ["vision"]}
M3 = {"id": "claude-sonnet-5-5", "provider": "Claude"}


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        # Cloudflare fronts real proxies and 403s (Error 1010) the default
        # Python-urllib User-Agent; a regression here must fail loudly.
        ua = self.headers.get("User-Agent") or ""
        if not ua or ua.startswith("Python-urllib"):
            self._send(403, {"error": {"message":
                "Error 1010: Access denied (browser signature blocked)"}})
            return
        if self.headers.get("x-api-key") == "good":
            allowed = MODE != "bearer"
        else:
            allowed = self.headers.get("Authorization") == "Bearer good"
        if not allowed:
            self._send(401, {"error": {"type": "authentication_error",
                                       "message": "invalid x-api-key"}})
            return
        after = parse_qs(urlsplit(self.path).query).get("after", [None])[0]
        if MODE == "page":
            body = ({"data": [M3], "has_more": False} if after == "m2"
                    else {"data": [M1, M2], "has_more": True, "last_id": "m2"})
        else:
            body = {"data": [M1, M2]}
        self._send(200, body)

    def _send(self, code, payload):
        data = json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *_):
        pass


srv = http.server.HTTPServer(("127.0.0.1", 0), Handler)
with open(PORTFILE, "w") as f:
    f.write(str(srv.server_port))
srv.serve_forever()
PY

start_mock() { # start_mock <mode> — sets PORT (subshell-safe: no echo)
    local portfile="$BASE/port-$1"
    python3 "$BASE/mock.py" "$1" "$portfile" &
    PIDS="$PIDS $!"
    local i
    for i in $(seq 1 50); do
        if [[ -s "$portfile" ]]; then
            PORT="$(cat "$portfile")"
            return 0
        fi
        sleep 0.1
    done
    echo "ERROR: mock server ($1) did not start" >&2
    exit 2
}

start_mock both;   URL_BOTH="$(printf 'http://127.0.0.1:%s' "$PORT")"
start_mock bearer; URL_BEARER="$(printf 'http://127.0.0.1:%s' "$PORT")"
start_mock page;   URL_PAGE="$(printf 'http://127.0.0.1:%s' "$PORT")"

# --- tests -----------------------------------------------------------------

echo "=== mdl1: --help exits 0 ==="
if "$BIN" --help >/dev/null 2>&1; then
    ok "mdl1 --help exits 0"
else
    bad "mdl1 --help exits 0"
fi

echo "=== mdl2: default listing as aligned table (both mode) ==="
# canned JSON has name==id, so the redundant name column must be suppressed
out="$("$BIN" "$URL_BOTH" good 2>"$BASE/err")"; rc=$?
if [[ $rc -eq 0 ]] \
    && grep -q "# 2 models from" <<<"$out" \
    && grep -qE '^MODEL.*inputPer1M.*cacheReadPer1M' <<<"$out" \
    && grep -qE '^claude-opus-5-6[[:space:]]' <<<"$out" \
    && grep -qE '^claude-opus-5-6[[:space:]].*30' <<<"$out" \
    && grep -q "vision" <<<"$out" \
    && ! grep -qE '(^|[[:space:]])name([[:space:]]|$)' <<<"$out"; then
    ok "mdl2 default listing renders aligned table without name column"
else
    bad "mdl2 default listing renders aligned table without name column (rc=$rc err: $(head -c 200 "$BASE/err"))"
fi

echo "=== mdl3: --litellm output (both mode) ==="
out="$("$BIN" --litellm "$URL_BOTH" good 2>"$BASE/err")"; rc=$?
if [[ $rc -eq 0 ]] \
    && grep -q "model_list:" <<<"$out" \
    && grep -q -- "- model_name: claude-opus-5-6" <<<"$out" \
    && grep -q "model: anthropic/claude-opus-5-6" <<<"$out" \
    && grep -q "api_base: $URL_BOTH" <<<"$out" \
    && grep -q "api_key: os.environ/PROXY_127_0_0_ANTHROPIC_API_KEY" <<<"$out"; then
    ok "mdl3 --litellm emits model_list with api_base and derived env var"
else
    bad "mdl3 --litellm emits model_list with api_base and derived env var (rc=$rc err: $(head -c 200 "$BASE/err"))"
fi

echo "=== mdl4: wrong key fails ==="
"$BIN" "$URL_BOTH" sk-bad >/dev/null 2>"$BASE/err"; rc=$?
if [[ $rc -ne 0 ]]; then
    ok "mdl4 wrong key exits non-zero"
else
    bad "mdl4 wrong key exits non-zero (rc=0)"
fi

echo "=== mdl5: bearer-only endpoint (401 -> Bearer retry) ==="
out="$("$BIN" "$URL_BEARER" good 2>"$BASE/err")"; rc=$?
if [[ $rc -eq 0 ]] && grep -q "# 2 models from" <<<"$out"; then
    ok "mdl5 bearer-only endpoint still lists models (retry works)"
else
    bad "mdl5 bearer-only endpoint still lists models (rc=$rc err: $(head -c 200 "$BASE/err"))"
fi

echo "=== mdl6: pagination (page mode) ==="
out="$("$BIN" "$URL_PAGE" good 2>"$BASE/err")"; rc=$?
if [[ $rc -eq 0 ]] \
    && grep -q "# 3 models from" <<<"$out" \
    && grep -q "claude-sonnet-5-5" <<<"$out"; then
    ok "mdl6 pagination collects 3 models including page 2"
else
    bad "mdl6 pagination collects 3 models including page 2 (rc=$rc err: $(head -c 200 "$BASE/err"))"
fi

echo "=== mdl7: endpoint without scheme rejected ==="
"$BIN" "api.example.com/v1" good >"$BASE/out" 2>"$BASE/err"; rc=$?
if [[ $rc -ne 0 ]] && grep -qi "scheme" "$BASE/err"; then
    ok "mdl7 missing scheme exits non-zero with clear message"
else
    bad "mdl7 missing scheme exits non-zero with clear message (rc=$rc)"
fi

echo "=== mdl8: missing key with non-tty stdin fails cleanly ==="
"$BIN" "$URL_BOTH" >/dev/null 2>"$BASE/err" </dev/null; rc=$?
if [[ $rc -ne 0 ]] && grep -q "API key" "$BASE/err"; then
    ok "mdl8 key omitted, non-tty stdin: clear error, no hang"
else
    bad "mdl8 key omitted, non-tty stdin: clear error, no hang (rc=$rc err: $(head -c 200 "$BASE/err"))"
fi

echo
echo "Passed: $PASS  Failed: $FAIL"
if [[ $FAIL -ne 0 ]]; then
    exit 1
fi
