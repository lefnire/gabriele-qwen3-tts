#!/bin/sh
# Transcript cloning: a request that starts from the kept decoder state must return the same
# bytes as the one that decoded the reference, plain and streamed, and must not decode it again.
# Usage: tests/test_clone_prime_cache.sh [Base model_dir] [port]
# Exit: 0 ok, 1 fail, 77 skip (model or binary missing).
MODEL_DIR="${1:-qwen3-tts-0.6b-base}"
PORT="${2:-8873}"
BIN="${BIN:-./qwen_tts}"
HERE=$(dirname "$0")
[ -f "$MODEL_DIR/config.json" ] || { echo "clone-prime-cache SKIP: no model at $MODEL_DIR"; exit 77; }
[ -x "$BIN" ] || { echo "clone-prime-cache SKIP: no binary $BIN"; exit 77; }

T=$(mktemp -d "${TMPDIR:-/tmp}/qwen_tts_prime.XXXXXX") || exit 1
SRV_PID=
trap '[ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; rm -rf "$T"' EXIT
"$BIN" -d "$MODEL_DIR" --ref-audio "$HERE/golden/golden_17b_en.wav" \
    --ref-text "The quick brown fox jumps over the lazy dog on a sunny afternoon." \
    --save-voice "$T/voice.qvoice" > "$T/bake" 2>&1 || { echo "clone-prime-cache FAIL: no voice file"; tail -5 "$T/bake"; exit 1; }
# The warm-up at start would decode the reference before the first request does.
QWEN_NO_PREWARM=1 QWEN_SD_PHASE=1 "$BIN" -d "$MODEL_DIR" --load-voice "$T/voice.qvoice" --serve "$PORT" > "$T/log" 2>&1 &
SRV_PID=$!
for i in $(seq 1 600); do
    curl -sf "http://127.0.0.1:$PORT/v1/health" >/dev/null 2>&1 && break
    kill -0 "$SRV_PID" 2>/dev/null || { echo "clone-prime-cache FAIL: server died"; tail -5 "$T/log"; exit 1; }
    sleep 0.5
done

# decoded: speech-decoder frames so far
decoded() { sed -n 's/^\[SDPHASE\].* frames=\([0-9]*\) .*/\1/p' "$T/log" | awk '{n += $1} END {print n + 0}'; }
rc=0
req() {   # name endpoint -> frames this request decoded
    before=$(decoded)
    code=$(curl -s -o "$T/$1" -w '%{http_code}' -X POST "http://127.0.0.1:$PORT/v1/$2" \
           -H 'Content-Type: application/json' -d '{"text":"Not yet.","language":"English","seed":42}')
    [ "$code" = 200 ] || { echo "clone-prime-cache FAIL: /v1/$2 answered $code"; exit 1; }
    echo $(( $(decoded) - before ))
}
a=$(req plain1 tts) && b=$(req plain2 tts) && c=$(req stream1 tts/stream) && d=$(req stream2 tts/stream) || exit 1
echo "frames decoded per request: $a (decodes the reference), $b, $c, $d"
[ "$b" -gt 0 ] && [ "$a" -gt "$b" ] && [ "$c" = "$b" ] && [ "$d" = "$b" ] || {
    echo "clone-prime-cache FAIL: the reference is decoded more than once"; rc=1; }
cmp "$T/plain1" "$T/plain2" || { echo "clone-prime-cache FAIL: plain replies differ"; rc=1; }
cmp "$T/stream1" "$T/stream2" || { echo "clone-prime-cache FAIL: streamed replies differ"; rc=1; }
[ $rc = 0 ] && echo "clone-prime-cache PASS"
exit $rc
