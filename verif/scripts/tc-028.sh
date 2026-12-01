#!/usr/bin/env bash
# TC-028: el daemon adopta y reapea nietos huérfanos (subreaper).
# Cubre RF-29, RNF-29.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"
DATA_DIR="$ROOT_DIR/data-test-$$"
LOG="/tmp/jobrunner-test-$$.log"
DAEMON_PID=""

[ -f "$CONFIG" ] && cp "$CONFIG" "$ORIG_CONFIG_BACKUP"
cat > "$CONFIG" <<JSON
{
  "max_workers": 2,
  "max_queue_size": 10,
  "max_timeout_sec": 0,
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

grep -q "child subreaper enabled" "$LOG" \
    || fail "el daemon no activó PR_SET_CHILD_SUBREAPER"

out=$("$SERVER" submit bash -c 'sleep 2 &')
echo "$out" | grep -q "OK id=" || fail "no se pudo enviar el job padre: $out"
job_id=$(echo "$out" | sed -n 's/^OK id=\([0-9][0-9]*\).*/\1/p' | head -1)
sleep 0.5

out=$("$SERVER" status "$job_id")
echo "$out" | grep -q "state=SUCCEEDED" \
    || fail "el job padre no terminó dejando al nieto huérfano: $out"

orphan_reaped=0
for _i in $(seq 1 60); do
    if grep -q "reaped orphan child pid=" "$LOG"; then
        orphan_reaped=1
        break
    fi
    sleep 0.1
done
[ "$orphan_reaped" -eq 1 ] || fail "el daemon no reapeó al nieto huérfano"
ok "nieto huérfano adoptado y reapeado por el daemon"

for _i in $(seq 1 50); do
    [ -z "$(pgrep -P "$DAEMON_PID" 2>/dev/null)" ] && break
    sleep 0.1
done
[ -z "$(pgrep -P "$DAEMON_PID" 2>/dev/null)" ] \
    || fail "quedaron hijos/nietos bajo el daemon: $(pgrep -a -P "$DAEMON_PID")"
ok "sin procesos residuales bajo el daemon"

out=$("$SERVER" health)
echo "$out" | grep -q "service=active" || fail "el daemon no sigue activo: $out"
out=$("$SERVER" submit echo normal)
sleep 0.5
normal_id=$(echo "$out" | sed -n 's/^OK id=\([0-9][0-9]*\).*/\1/p' | head -1)
out=$("$SERVER" status "$normal_id")
echo "$out" | grep -q "state=SUCCEEDED" || fail "el servicio no ejecuta tras el reaping: $out"
ok "el servicio sigue funcionando"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-028 (RF-29, RNF-29)"
exit 0
