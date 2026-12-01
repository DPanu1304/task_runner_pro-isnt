#!/usr/bin/env bash
# TC-023: compatibilidad de versión del protocolo (RNF-32).
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"
DATA_DIR="$ROOT_DIR/data-test-$$"
LOG="/tmp/jobrunner-test-$$.log"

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

# Envía una petición cruda (los '\t' se interpretan con printf %b).
send_req() {
    local payload="$1" out
    exec 3<>/dev/tcp/127.0.0.1/"$PORT" || return 1
    printf '%b\n' "$payload" >&3
    out=$(timeout 3 cat <&3 || true)
    exec 3<&-
    printf '%s' "$out"
}

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"
"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
sleep 0.5

# ---------- 1. Versión v1 aceptada ----------
out=$(send_req 'v1\tPING')
echo "$out" | grep -q "OK pong" || fail "v1 no fue aceptada: $out"
ok "versión v1 aceptada"

# ---------- 2. Mensaje sin prefijo: compatible como v1 ----------
out=$(send_req 'PING')
echo "$out" | grep -q "OK pong" || fail "mensaje sin versión no se aceptó como v1: $out"
ok "mensaje sin prefijo aceptado como v1 (compatibilidad)"

# ---------- 3. Versión incompatible rechazada explícitamente ----------
out=$(send_req 'v2\tPING')
echo "$out" | grep -q "ERR protocol: unsupported version 'v2'" \
    || fail "v2 no fue rechazada explícitamente: $out"
echo "$out" | grep -q "supported=1" || fail "el rechazo no indica la versión soportada: $out"
echo "$out" | grep -q "OK pong" && fail "v2 fue procesada como si fuera válida: $out"
ok "versión incompatible v2 rechazada con ERR protocol"

# ---------- 4. El cliente actual envía v1 y funciona ----------
out=$("$SERVER" submit echo protocolo)
echo "$out" | grep -q "OK id=1" || fail "el cliente con v1 no pudo enviar: $out"
sleep 0.4
out=$("$SERVER" status 1)
echo "$out" | grep -q "state=SUCCEEDED" || fail "el trabajo enviado con v1 no terminó: $out"
ok "cliente actual envía v1 y el flujo completo funciona"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-023 (RNF-32)"
exit 0
