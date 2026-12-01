#!/usr/bin/env bash
# TC-027: tope de salida por trabajo (stdout/stderr).
# Cubre RNF-29, RNF-09.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"
DATA_DIR="$ROOT_DIR/data-test-$$"
LOG="/tmp/jobrunner-test-$$.log"
LIMIT=1024
DAEMON_PID=""

[ -f "$CONFIG" ] && cp "$CONFIG" "$ORIG_CONFIG_BACKUP"
cat > "$CONFIG" <<JSON
{
  "max_workers": 2,
  "max_queue_size": 10,
  "max_timeout_sec": 0,
  "max_output_bytes": $LIMIT,
  "data_dir": "$DATA_DIR",
  "log_file": "$LOG",
  "bind_ip": "127.0.0.1",
  "port": $PORT,
  "allowed_ips": ["127.0.0.1"]
}
JSON

export JOBRUNNER_HOST="127.0.0.1"
export JOBRUNNER_PORT="$PORT"

fail() { echo "FAIL: $*"; exit 1; }
ok()   { echo "OK: $*"; }

cleanup() {
    "$SERVER" shutdown >/dev/null 2>&1 || true
    [ -n "$DAEMON_PID" ] && kill -9 "$DAEMON_PID" 2>/dev/null || true
    pkill -9 -x server 2>/dev/null || true
    rm -rf "$DATA_DIR"
    rm -f "$CONFIG" "$LOG"
    [ -f "$ORIG_CONFIG_BACKUP" ] && mv "$ORIG_CONFIG_BACKUP" "$CONFIG"
}
trap cleanup EXIT

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"
"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
for _i in $(seq 1 50); do
    "$SERVER" health >/dev/null 2>&1 && break
    sleep 0.1
done

out=$("$SERVER" submit bash -c 'i=0; while [ $i -lt 500 ]; do printf "0123456789"; i=$((i+1)); done')
echo "$out" | grep -q "OK id=" || fail "submit grande falló: $out"
job_id=$(echo "$out" | sed -n 's/^OK id=\([0-9][0-9]*\).*/\1/p' | head -1)

for _i in $(seq 1 50); do
    out=$("$SERVER" status "$job_id")
    echo "$out" | grep -q "state=RUNNING" || break
    sleep 0.1
done
echo "$out" | grep -q "state=SUCCEEDED" || fail "el job grande falló: $out"
echo "$out" | grep -q "note=output truncated" \
    || fail "no se marcó la salida como truncada: $out"

stdout_payload=$(echo "$out" | awk '
    /^--stdout--$/ { inout=1; next }
    /^--stderr--$/ { inout=0; next }
    inout { print }
')
[ "${#stdout_payload}" -eq "$LIMIT" ] \
    || fail "stdout guardado=${#stdout_payload} bytes, esperaba $LIMIT"
ok "stdout truncado exactamente a $LIMIT bytes y anotado en note"

open_fds_before=$(ls "/proc/$DAEMON_PID/fd" 2>/dev/null | wc -l)
out=$("$SERVER" submit bash -c 'echo ok')
echo "$out" | grep -q "OK id=" || fail "el daemon no acepta trabajo tras truncar: $out"
sleep 0.5
open_fds_after=$(ls "/proc/$DAEMON_PID/fd" 2>/dev/null | wc -l)
[ "$open_fds_after" -le "$open_fds_before" ] \
    || fail "fuga de FDs tras truncar: antes=$open_fds_before después=$open_fds_after"
ok "el servicio sigue operativo y sin fugas de FDs"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-027 (RNF-29, RNF-09)"
exit 0
