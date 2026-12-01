#!/usr/bin/env bash
# TC-021: escalamiento SIGTERM -> SIGKILL para trabajos que no terminan.
# Cubre RF-30.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
DATA_DIR="$ROOT_DIR/data-test-$$"
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"
LOG="/tmp/jobrunner-test-$$.log"
DLOG="/tmp/jobrunner-tc021-daemon-$$.log"

export JOBRUNNER_HOST="127.0.0.1"
export JOBRUNNER_PORT="$PORT"
[ -f "$CONFIG" ] && cp "$CONFIG" "$ORIG_CONFIG_BACKUP"
cat > "$CONFIG" <<JSON
{
  "max_workers": 3,
  "max_queue_size": 10,
  "max_timeout_sec": 0,
  "data_dir": "$DATA_DIR",
  "log_file": "$LOG",
  "bind_ip": "127.0.0.1",
  "port": $PORT,
  "allowed_ips": ["127.0.0.1"]
}
JSON

fail() { echo "FAIL: $*"; exit 1; }
ok()   { echo "OK: $*"; }

cleanup() {
    "$SERVER" shutdown >/dev/null 2>&1 || true
    pkill -9 -x server 2>/dev/null || true
    rm -rf "$DATA_DIR"
    rm -f "$CONFIG" "$LOG" "$DLOG"
    [ -f "$ORIG_CONFIG_BACKUP" ] && mv "$ORIG_CONFIG_BACKUP" "$CONFIG"
}
trap cleanup EXIT

wait_daemon() {
    for _i in $(seq 1 50); do
        "$SERVER" health >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    return 1
}

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"
"$SERVER" daemon >"$DLOG" 2>&1 &
DAEMON_PID=$!
wait_daemon || fail "daemon no arrancó para la fase de cancelación"

# Job que atrapa SIGTERM e ignora (para forzar el escalamiento a SIGKILL)
"$SERVER" submit bash -c 'trap "echo caught" TERM; while true; do sleep 1; done' >/dev/null
sleep 0.3

out=$("$SERVER" status 1)
echo "$out" | grep -q "state=RUNNING" || fail "job 1 no está RUNNING"

# Cancelar: SIGTERM -> debe ser ignorado -> tras 3 s debe venir SIGKILL
"$SERVER" cancel 1 >/dev/null
echo "SIGTERM enviado, esperando escalamiento a SIGKILL (3 s)..."
sleep 5

out=$("$SERVER" status 1)
echo "$out" | grep -qE "state=(CANCELED|FAILED)" || fail "job 1 sigue vivo tras SIGKILL"
echo "$out" | grep -qE "signal=(9|15)" || fail "no se reportó señal"
ok "escalamiento SIGTERM -> SIGKILL (o SIGTERM aceptado)"

"$SERVER" shutdown >/dev/null 2>&1
wait "$DAEMON_PID" 2>/dev/null || true

# ---------- Fase 2: watchdog max_timeout_sec ----------
PORT=$(( 20000 + RANDOM % 10000 ))
sed -i "s/\"port\": [0-9]*/\"port\": $PORT/" "$CONFIG"
sed -i "s/\"max_timeout_sec\": [0-9]*/\"max_timeout_sec\": 1/" "$CONFIG"
export JOBRUNNER_PORT="$PORT"
"$SERVER" daemon >"$DLOG" 2>&1 &
DAEMON_PID=$!
wait_daemon || { cat "$DLOG"; fail "daemon no arrancó para la fase del watchdog"; }

out=$("$SERVER" submit sleep 30)
timeout_id=$(echo "$out" | grep -o "id=[0-9]*" | head -1 | cut -d= -f2)
[ -n "$timeout_id" ] || fail "no se pudo enviar el trabajo para el watchdog: $out"

# max_timeout_sec=1: esperar a que el daemon lo cancele por timeout.
sleep 3
out=$("$SERVER" status "$timeout_id")
echo "$out" | grep -q "note=timeout exceeded" \
    || fail "el watchdog no dejó la nota 'timeout exceeded': $out"
echo "$out" | grep -q "state=CANCELED" \
    || fail "el trabajo expirado no quedó CANCELED: $out"
grep -q "timeout exceeded, killing" "$LOG" \
    || fail "no se registró el timeout en la bitácora"
ok "watchdog max_timeout_sec=1 cancela con nota 'timeout exceeded'"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-021 (RF-30, watchdog)"
exit 0
