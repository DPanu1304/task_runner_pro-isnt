#!/usr/bin/env bash
# TC-019: mensajes fragmentados y desconexión durante la solicitud.
# Cubre RF-21, RF-22, RNF-24.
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

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"
"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
sleep 0.5

# ---------- 1. Petición fragmentada en varias escrituras ----------
exec 3<>/dev/tcp/127.0.0.1/"$PORT" || fail "no se pudo conectar para fragmentar"
printf 'PI' >&3
sleep 0.2
printf 'N' >&3
sleep 0.2
printf 'G\n' >&3
resp=$(timeout 3 cat <&3 || true)
exec 3<&-
echo "$resp" | grep -q "OK pong" || fail "mensaje fragmentado no se procesó: $resp"
ok "mensaje fragmentado (PI | N | G\\n) procesado correctamente"

# ---------- 2. Desconexión con solicitud parcial sin '\n' ----------
exec 3<>/dev/tcp/127.0.0.1/"$PORT" || fail "no se pudo conectar para desconectar"
printf 'SUBMIT\techo\tno-debe-ejecutarse' >&3
sleep 0.2
exec 3<&-
sleep 0.4

out=$("$SERVER" list)
echo "$out" | grep -q "count=0" || fail "la petición parcial se ejecutó: $out"
grep -q "incomplete message" "$LOG" \
    || fail "no se registró el descarte de la petición incompleta"
ok "desconexión antes de '\\n' descarta la solicitud sin efecto"

# ---------- 3. El daemon sigue operativo tras la desconexión ----------
out=$("$SERVER" submit echo despues)
echo "$out" | grep -q "OK id=1" || fail "el daemon no atendió una petición posterior: $out"
ok "daemon operativo tras la desconexión (nueva petición atendida)"

# ---------- 4. Múltiples solicitudes secuenciales (conexiones sucesivas) ----------
for i in 1 2 3; do
    exec 3<>/dev/tcp/127.0.0.1/"$PORT" || fail "conexión secuencial $i falló"
    printf 'v1\tPING\n' >&3
    resp=$(timeout 3 cat <&3 || true)
    exec 3<&-
    echo "$resp" | grep -q "OK pong" \
        || fail "solicitud secuencial $i no atendida: $resp"
done
ok "múltiples solicitudes secuenciales (3 conexiones) atendidas"

# ---------- 5. Desconexión tras enviar una solicitud completa ----------
# La petición íntegra ya está en el socket: debe procesarse aunque el cliente
# cierre sin leer la respuesta.
exec 3<>/dev/tcp/127.0.0.1/"$PORT" || fail "no se pudo conectar para desconexión completa"
printf 'v1\tSUBMIT\techo\tdesconectado\n' >&3
exec 3<&-
sleep 0.5
out=$("$SERVER" list)
echo "$out" | grep -q "id=2" || fail "la solicitud completa no se procesó: $out"
out=$("$SERVER" status 2)
echo "$out" | grep -q "state=SUCCEEDED" \
    || fail "la solicitud completa no terminó correctamente: $out"
ok "desconexión tras solicitud completa: se procesa y termina"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-019 (RF-21, RF-22, RNF-24)"
exit 0
