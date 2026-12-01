#!/usr/bin/env bash
# TC-005: cancelación de trabajos en cola y en ejecución.
# Cubre RF-10, RF-30.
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
  "max_workers": 1,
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

# ---------- Preparar RUNNING (1) y QUEUED (2) ----------
"$SERVER" submit sleep 30 >/dev/null
"$SERVER" submit bash -c 'echo NO-DEBE-EJECUTARSE' >/dev/null
sleep 0.3

out=$("$SERVER" status 1)
echo "$out" | grep -q "state=RUNNING" || fail "job 1 no está RUNNING: $out"
out=$("$SERVER" status 2)
echo "$out" | grep -q "state=QUEUED" || fail "job 2 no está QUEUED: $out"
ok "estado inicial: 1 RUNNING y 2 QUEUED"

# ---------- Cancelar en cola ----------
out=$("$SERVER" cancel 2)
echo "$out" | grep -q "OK cancel requested (QUEUED)" \
    || fail "cancelación en cola no respondió lo esperado: $out"
out=$("$SERVER" status 2)
echo "$out" | grep -q "state=CANCELED" || fail "job 2 no quedó CANCELED: $out"
echo "$out" | grep -q "note=canceled while queued" \
    || fail "job 2 sin nota 'canceled while queued': $out"
echo "$out" | grep -q "started_at_ns=0" || fail "job 2 cancelado en cola no debe empezar: $out"
echo "$out" | grep -q "NO-DEBE-EJECUTARSE" && fail "job 2 cancelado en cola se ejecutó: $out"
ok "cancelación en cola: CANCELED sin ejecutar"

# ---------- Cancelar en ejecución ----------
out=$("$SERVER" cancel 1)
echo "$out" | grep -q "OK cancel requested (RUNNING)" \
    || fail "cancelación en ejecución no respondió lo esperado: $out"

for _i in $(seq 1 50); do
    out=$("$SERVER" status 1)
    echo "$out" | grep -q "state=RUNNING" || break
    sleep 0.1
done
echo "$out" | grep -q "state=CANCELED" || fail "job 1 no quedó CANCELED: $out"
echo "$out" | grep -qE "signal=(15|9)" || fail "job 1 no reporta señal de cancelación: $out"
echo "$out" | grep -q "finished_at_ns=0" && fail "job 1 cancelado no tiene finished_at_ns: $out"
ok "cancelación en ejecución: CANCELED con señal"

# ---------- Cancelar un trabajo ya terminal ----------
out=$("$SERVER" cancel 2)
echo "$out" | grep -q "already terminal" \
    || fail "cancelar un trabajo terminal no da error claro: $out"
ok "cancelar trabajo ya terminal se rechaza"

# ---------- Errores de cancelación ----------
out=$("$SERVER" cancel 99)
echo "$out" | grep -q "ERR cancel: job 99 not found" \
    || fail "cancelar job inexistente no da error claro: $out"
out=$("$SERVER" cancel abc)
echo "$out" | grep -q "ERR cancel: invalid job id 'abc'" \
    || fail "cancelar con id inválido no da error claro: $out"
ok "CANCEL rechaza id inexistente y no numérico"

# ---------- El worker queda libre tras cancelar ----------
out=$("$SERVER" submit echo despues)
echo "$out" | grep -q "OK id=3" || fail "no se pudo enviar tras liberar worker: $out"
sleep 0.5
out=$("$SERVER" status 3)
echo "$out" | grep -q "state=SUCCEEDED" || fail "job 3 no terminó tras liberar worker: $out"
ok "worker liberado tras cancelar el trabajo en ejecución"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-005 (RF-10, RF-30)"
exit 0
