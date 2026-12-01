#!/usr/bin/env bash
# TC-020: terminación inesperada del hijo por señal no solicitada.
# Cubre RF-29, RNF-09.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
DATA_DIR="$ROOT_DIR/data-test-$$"
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"

export JOBRUNNER_HOST="127.0.0.1"
export JOBRUNNER_PORT="$PORT"
[ -f "$CONFIG" ] && cp "$CONFIG" "$ORIG_CONFIG_BACKUP"
cat > "$CONFIG" <<JSON
{
  "max_workers": 3,
  "max_queue_size": 10,
  "max_timeout_sec": 0,
  "data_dir": "$DATA_DIR",
  "log_file": "/tmp/jobrunner-test-$$.log",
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
    rm -f "$CONFIG"
    [ -f "$ORIG_CONFIG_BACKUP" ] && mv "$ORIG_CONFIG_BACKUP" "$CONFIG"
}
trap cleanup EXIT

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"
"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
sleep 0.5

# El hijo se envía SIGKILL a sí mismo sin que medie una cancelación.
out=$("$SERVER" submit bash -c 'kill -KILL $$')
echo "$out" | grep -q "OK id=1" || fail "submit no devolvió id=1: $out"

# Esperar a que el daemon haga reaping del hijo terminado de forma inesperada.
for _i in $(seq 1 50); do
    out=$("$SERVER" status 1)
    echo "$out" | grep -q "state=RUNNING" || break
    sleep 0.1
done

out=$("$SERVER" status 1)
echo "$out" | grep -q "state=FAILED"   || fail "el hijo terminado por señal no quedó FAILED: $out"
echo "$out" | grep -q "state=CANCELED" && fail "no hubo cancelación, no debe ser CANCELED: $out"
echo "$out" | grep -q "signal=9"       || fail "no se registró la señal inesperada (9): $out"
echo "$out" | grep -q "exit=-1"        || fail "no se registró exit=-1 para terminación por señal: $out"
ok "terminación inesperada por SIGKILL -> FAILED signal=9"

# El daemon debe seguir operativo tras la muerte anómala del hijo.
out=$("$SERVER" health)
echo "$out" | grep -q "OK"          || fail "daemon no responde tras la muerte del hijo: $out"
echo "$out" | grep -q "running=0"   || fail "quedó un trabajo RUNNING fantasma: $out"
ok "daemon operativo y sin RUNNING fantasma"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-020 (RF-29, RNF-09)"
exit 0
