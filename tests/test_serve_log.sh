#!/bin/sh
# A request's text is the user's content and must not reach the server log, in the plain and
# in the streaming endpoint.
# Usage: tests/test_serve_log.sh [model_dir] [port]
# Exit: 0 ok, 1 fail, 77 skip (model or binary missing).
MODEL_DIR="${1:-qwen3-tts-0.6b}"
PORT="${2:-8872}"
BIN="${BIN:-./qwen_tts}"
[ -f "$MODEL_DIR/config.json" ] || { echo "serve-log SKIP: no model at $MODEL_DIR"; exit 77; }
[ -x "$BIN" ] || { echo "serve-log SKIP: no binary $BIN"; exit 77; }

LOG=$(mktemp "${TMPDIR:-/tmp}/qwen_tts_log.XXXXXX") || exit 1
"$BIN" -d "$MODEL_DIR" --serve "$PORT" > "$LOG" 2>&1 &
SRV_PID=$!
trap 'kill "$SRV_PID" 2>/dev/null; rm -f "$LOG"' EXIT
for i in $(seq 1 600); do
    curl -sf "http://127.0.0.1:$PORT/v1/health" >/dev/null 2>&1 && break
    kill -0 "$SRV_PID" 2>/dev/null || { echo "serve-log FAIL: server died"; tail -5 "$LOG"; exit 1; }
    sleep 0.5
done
rc=0
for path in tts tts/stream; do
    code=$(curl -s -o /dev/null -w '%{http_code}' -X POST "http://127.0.0.1:$PORT/v1/$path" \
           -H 'Content-Type: application/json' -d '{"text":"Marmalade.","seed":42}')
    [ "$code" = 200 ] || { echo "serve-log FAIL: /v1/$path answered $code"; rc=1; }
done
if grep -q "Marmalade" "$LOG"; then
    echo "serve-log FAIL: request text in the log:"; grep "Marmalade" "$LOG"; rc=1
fi
[ "$(grep -c "10 bytes of text" "$LOG")" = 2 ] || { echo "serve-log FAIL: request lines missing"; rc=1; }
[ $rc = 0 ] && echo "serve-log PASS"
exit $rc
