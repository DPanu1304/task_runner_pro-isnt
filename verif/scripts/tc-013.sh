#!/usr/bin/env bash
# TC-013: configuración del servicio y endpoint HEALTH.
# Cubre RF-14, RF-16, RNF-21.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"
DATA_DIR="$ROOT_DIR/data-test-$$"
LOG="/tmp/jobrunner-test-$$.log"

[ -f "$CONFIG" ] && cp "$CONFIG" "$ORIG_CONFIG_BACKUP"
write_config() {
    cat > "$CONFIG" <<JSON
{
  "max_workers": $1,
  "max_queue_size": $2,
  "max_timeout_sec": 0,
  "data_dir": "$DATA_DIR",
  "log_file": "$LOG",
  "bind_ip": "$3",
  "port": $4
}
JSON
}
write_config 2 3 "127.0.0.1" "$PORT"

export JOBRUNNER_HOST="127.0.0.1"
export JOBRUNNER_PORT="$PORT"

fail() { echo "FAIL: $*"; exit 1; }
ok()   { echo "OK: $*"; }

cleanup() {
    "$SERVER" shutdown >/dev/null 2>&1 || true
    pkill -9 -x server 2>/dev/null || true
    rm -rf "$DATA_DIR"
    rm -f "$CONFIG" "$LOG"
    [ -f "$ORIG_CONFIG_BACKUP" ] && mv "$ORIG_CONFIG_BACKUP" "$CONFIG"
}
trap cleanup EXIT

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"
"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
sleep 0.5

# ---------- HEALTH refleja la configuración ----------
out=$("$SERVER" health)
echo "$out" | grep -q "service=active" || fail "HEALTH no indica servicio activo: $out"
echo "$out" | grep -q "running=0" || fail "HEALTH running inicial != 0: $out"
echo "$out" | grep -q "queued=0" || fail "HEALTH queued inicial != 0: $out"
echo "$out" | grep -q "succeeded=0" || fail "HEALTH succeeded inicial != 0: $out"
echo "$out" | grep -q "failed=0" || fail "HEALTH failed inicial != 0: $out"
echo "$out" | grep -q "canceled=0" || fail "HEALTH canceled inicial != 0: $out"
echo "$out" | grep -q "max_workers=2" || fail "HEALTH no refleja max_workers=2: $out"
echo "$out" | grep -q "max_queue_size=3" || fail "HEALTH no refleja max_queue_size=3: $out"
ok "HEALTH refleja configuración y conteos iniciales"

# ---------- max_workers limita la ejecución concurrente ----------
"$SERVER" submit sleep 10 >/dev/null
"$SERVER" submit sleep 11 >/dev/null
sleep 0.3
out=$("$SERVER" health)
echo "$out" | grep -q "running=2" || fail "esperaba running=2: $out"
echo "$out" | grep -q "queued=0" || fail "esperaba queued=0: $out"
ok "max_workers=2 permite exactamente 2 trabajos RUNNING"

# ---------- max_queue_size limita la cola ----------
"$SERVER" submit sleep 12 >/dev/null
"$SERVER" submit sleep 13 >/dev/null
"$SERVER" submit sleep 14 >/dev/null
sleep 0.3
out=$("$SERVER" health)
echo "$out" | grep -q "running=2" || fail "esperaba running=2 con cola llena: $out"
echo "$out" | grep -q "queued=3" || fail "esperaba queued=3: $out"
ok "max_queue_size=3 llena la cola"

out=$("$SERVER" submit sleep 15)
echo "$out" | grep -q "ERR queue full" || fail "el 6º submit debía rechazarse: $out"
echo "$out" | grep -q "max_queue_size=3" || fail "el rechazo no reporta max_queue_size=3: $out"
echo "$out" | grep -q "running=2" || fail "el rechazo no reporta running=2: $out"
echo "$out" | grep -q "queued=3" || fail "el rechazo no reporta queued=3: $out"
ok "el rechazo por cola llena reporta la configuración efectiva"

# ---------- bind_ip inválida aborta el arranque ----------
"$SERVER" shutdown >/dev/null 2>&1
wait "$DAEMON_PID" 2>/dev/null || true

PORT=$(( 20000 + RANDOM % 10000 ))
write_config 2 3 "999.999.1.1" "$PORT"
out=$(timeout 5 "$SERVER" daemon 2>&1)
rc=$?
[ "$rc" -eq 2 ] || fail "bind_ip inválida no abortó el arranque (rc=$rc): $out"
echo "$out" | grep -q "listen" || fail "el error de bind_ip inválida no es claro: $out"
ok "bind_ip inválida falla el arranque con código 2"

echo
echo "PASS: TC-013 (RF-14, RF-16, RNF-21)"
exit 0
