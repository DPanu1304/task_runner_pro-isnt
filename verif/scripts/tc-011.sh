#!/usr/bin/env bash
# TC-011: whitelist de IPs con denegación real desde una IP no permitida.
# Cubre RF-20, RNF-13.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"
DATA_DIR="$ROOT_DIR/data-test-$$"
LOG="/tmp/jobrunner-test-$$.log"

[ -f "$CONFIG" ] && cp "$CONFIG" "$ORIG_CONFIG_BACKUP"
# 127.0.0.1 (exacta) y 127.0.0.2/31 (CIDR, cubre .2 y .3) están permitidas.
# 127.0.0.4 no lo está y debe ser rechazada por la whitelist, no por el bind.
cat > "$CONFIG" <<JSON
{
  "max_workers": 3,
  "max_queue_size": 10,
  "max_timeout_sec": 0,
  "data_dir": "$DATA_DIR",
  "log_file": "$LOG",
  "bind_ip": "127.0.0.1",
  "port": $PORT,
  "allowed_ips": ["127.0.0.1", "127.0.0.2/31"]
}
JSON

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

# Envía una petición fijando la IP origen del cliente (loopback).
ping_from() {
    printf 'PING\n' | timeout 3 nc -w 2 -s "$1" 127.0.0.1 "$PORT" 2>/dev/null || true
}

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"
"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
sleep 0.5

# ---------- 1. IP exacta autorizada ----------
out=$(ping_from 127.0.0.1)
echo "$out" | grep -q "OK pong" || fail "IP exacta autorizada 127.0.0.1 rechazada: $out"
ok "IP exacta autorizada (127.0.0.1) aceptada"

# ---------- 2. IP dentro del CIDR autorizado ----------
out=$(ping_from 127.0.0.2)
echo "$out" | grep -q "OK pong" || fail "IP 127.0.0.2 dentro de 127.0.0.2/31 rechazada: $out"
ok "IP dentro del CIDR (127.0.0.2/31) aceptada"

# ---------- 3. IP no autorizada: denegación real ----------
out=$(ping_from 127.0.0.4)
echo "$out" | grep -q "OK pong" && fail "IP no autorizada 127.0.0.4 fue aceptada: $out"
sleep 0.2
grep -q "acceso denegado desde 127.0.0.4" "$LOG" \
    || fail "no hay registro de denegación para 127.0.0.4 en la bitácora"
ok "IP no autorizada (127.0.0.4) rechazada y registrada"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-011 (RF-20, RNF-13)"
exit 0
