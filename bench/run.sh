#!/usr/bin/env bash
# Phase 0 benchmark harness.
# Usage: ./run.sh <server-binary-path> <label>
# Starts the server, uploads the 4GB test file, samples server RSS throughout,
# reports peak RSS + verifies bytes-written == bytes-sent.
set -euo pipefail

BIN="$1"; LABEL="$2"
PORT="${PORT:-8080}"
SRC="${SRC:-/tmp/bench-src-4g.bin}"
OUT="/tmp/bench-out-${LABEL}.bin"
rm -f "$OUT"

# 1. ensure 4GB source exists
if [ ! -f "$SRC" ]; then
  echo "generating 4GB source at $SRC ..."
  mkfile 4g "$SRC"
fi
SRC_SIZE=$(stat -f%z "$SRC")
echo "[$LABEL] source size: $SRC_SIZE bytes"

# 2. start server
OUT_PATH="$OUT" PORT="$PORT" "$BIN" & SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
sleep 1.5

BASE_RSS=$(ps -o rss= -p $SRV | tr -d ' ')
echo "[$LABEL] baseline RSS: $((BASE_RSS/1024)) MB (pid $SRV)"

# 3. RSS sampler in background → peak to a file
PEAK_FILE="/tmp/bench-peak-${LABEL}.txt"; echo 0 > "$PEAK_FILE"
( peak=0
  while kill -0 $SRV 2>/dev/null; do
    r=$(ps -o rss= -p $SRV 2>/dev/null | tr -d ' ' || echo 0)
    [ -n "$r" ] && [ "$r" -gt "$peak" ] && { peak=$r; echo "$peak" > "$PEAK_FILE"; }
    sleep 0.2
  done ) & SAMPLER=$!

# 4. upload
echo "[$LABEL] uploading ..."
T0=$(date +%s)
# -T streams the file from disk (no client-side buffering); PUT /upload
HTTP=$(curl -s -o /dev/null -w '%{http_code}' -T "$SRC" \
  "http://127.0.0.1:${PORT}/upload")
T1=$(date +%s)

sleep 0.5
PEAK_RSS=$(cat "$PEAK_FILE")
OUT_SIZE=$(stat -f%z "$OUT" 2>/dev/null || echo 0)

echo "----------------------------------------"
echo "[$LABEL] RESULT"
echo "  http status   : $HTTP"
echo "  bytes sent    : $SRC_SIZE"
echo "  bytes written : $OUT_SIZE"
echo "  integrity     : $([ "$SRC_SIZE" = "$OUT_SIZE" ] && echo OK || echo MISMATCH)"
echo "  baseline RSS  : $((BASE_RSS/1024)) MB"
echo "  PEAK RSS      : $((PEAK_RSS/1024)) MB"
echo "  duration      : $((T1-T0)) s"
echo "  verdict       : $([ "$PEAK_RSS" -lt 524288 ] && echo 'STREAMS (peak <512MB)' || echo 'BUFFERS (peak >=512MB)')"
echo "----------------------------------------"

kill $SAMPLER 2>/dev/null || true
kill $SRV 2>/dev/null || true
rm -f "$OUT"
