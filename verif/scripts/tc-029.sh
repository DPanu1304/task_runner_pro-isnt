#!/usr/bin/env bash
# TC-029: validación de configuración y valores fuera de rango.
# Cubre RF-25, RNF-13, RNF-32.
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

write_config() {
    local port="$1" bind="$2" workers="$3" queue="$4"
    cat > "$CONFIG" <<JSON
{
  "max_workers": $workers,
  "max_queue_size": $queue,
  "max_timeout_sec": -5,
  "max_output_bytes": 0,
  "data_dir": "$DATA_DIR",
  "log_file": "$LOG",
  "bind_ip": "$bind",
  "port": $port,
  "allowed_ips": ["127.0.0.1"]
}
JSON
}

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"

write_config "$PORT" "127.0.0.1" 0 0
export JOBRUNNER_HOST="127.0.0.1"
export JOBRUNNER_PORT="$PORT"
"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
for _i in $(seq 1 50); do
    "$SERVER" health >/dev/null 2>&1 && break
    sleep 0.1
done

out=$("$SERVER" health)
echo "$out" | grep -q "service=active" || fail "no arrancó con valores a 0: $out"
echo "$out" | grep -q "max_workers=1" \
    || fail "max_workers=0 no se normalizó a 1: $out"
echo "$out" | grep -q "max_queue_size=1" \
    || fail "max_queue_size=0 no se normalizó a 1: $out"
ok "max_workers=0 y max_queue_size=0 se normalizan a 1"

"$SERVER" submit sleep 600 >/dev/null
"$SERVER" submit sleep 601 >/dev/null
out=$("$SERVER" submit sleep 602)
echo "$out" | grep -q "ERR queue full" \
    || fail "con max_queue_size normalizado a 1 no rechazó: $out"
ok "el límite normalizado se aplica de verdad"

"$SERVER" shutdown >/dev/null 2>&1
wait "$DAEMON_PID" 2>/dev/null || true
DAEMON_PID=""

write_config 70000 "127.0.0.1" 1 1
out=$(timeout 5 "$SERVER" daemon 2>&1)
rc=$?
[ "$rc" -ne 0 ] || fail "el daemon aceptó port=70000"
echo "$out" | grep -q "port inválido" \
    || fail "no se diagnosticó el puerto inválido: $out"
ok "port=70000 rechazado al arrancar"

write_config "$PORT" "999.999.999.999" 1 1
out=$(timeout 5 "$SERVER" daemon 2>&1)
rc=$?
[ "$rc" -ne 0 ] || fail "el daemon aceptó un bind_ip inválido"
echo "$out" | grep -q "listen" \
    || fail "no se diagnosticó el bind_ip inválido: $out"
ok "bind_ip inválido rechazado al arrancar"

echo
echo "PASS: TC-029 (RF-25, RNF-13, RNF-32)"
exit 0
