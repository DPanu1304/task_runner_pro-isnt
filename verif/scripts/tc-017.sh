#!/usr/bin/env bash
# TC-017: cancelaciones concurrentes sobre el mismo trabajo.
# Cubre RF-26, RNF-27.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"
DATA_DIR="$ROOT_DIR/data-test-$$"
LOG="/tmp/jobrunner-test-$$.log"
OUT_DIR="/tmp/jobrunner-tc017-$$"

[ -f "$CONFIG" ] && cp "$CONFIG" "$ORIG_CONFIG_BACKUP"
mkdir -p "$OUT_DIR"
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
    rm -rf "$DATA_DIR" "$OUT_DIR"
    rm -f "$CONFIG" "$LOG"
    [ -f "$ORIG_CONFIG_BACKUP" ] && mv "$ORIG_CONFIG_BACKUP" "$CONFIG"
}
trap cleanup EXIT

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"
"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
sleep 0.5

# Job 1 en ejecución (ignora SIGTERM) y job 2 en cola.
"$SERVER" submit bash -c 'trap "" TERM; while true; do sleep 1; done' >/dev/null
"$SERVER" submit sleep 30 >/dev/null
sleep 0.3
out=$("$SERVER" status 1)
echo "$out" | grep -q "state=RUNNING" || fail "job 1 no está RUNNING: $out"
out=$("$SERVER" status 2)
echo "$out" | grep -q "state=QUEUED" || fail "job 2 no está QUEUED: $out"

# Lanzar cancelaciones concurrentes sobre ambos trabajos.
pids=()
for i in $(seq 1 5); do
    "$SERVER" cancel 1 >"$OUT_DIR/job1_$i.out" 2>&1 &
    pids+=($!)
done
for i in $(seq 1 5); do
    "$SERVER" cancel 2 >"$OUT_DIR/job2_$i.out" 2>&1 &
    pids+=($!)
done
for p in "${pids[@]}"; do wait "$p"; done

# Cada respuesta debe ser OK o un ERR comprensible; nunca vacía/silenciosa.
for f in "$OUT_DIR"/*.out; do
    [ -s "$f" ] || fail "respuesta de cancelación vacía: $f"
    grep -qE '^(OK|ERR) ' "$f" || fail "respuesta no comprensible en $f: $(cat "$f")"
done
ok "todas las respuestas concurrentes son OK/ERR comprensibles"

# Job 1: al menos una cancelación aceptada; el resto puede ver estado terminal.
ok1=0; err1=0
for f in "$OUT_DIR"/job1_*.out; do
    if grep -q "OK cancel requested (RUNNING)" "$f"; then
        ok1=$((ok1 + 1))
    elif grep -q "ERR cancel: job 1 is already terminal" "$f"; then
        err1=$((err1 + 1))
    else
        fail "respuesta inesperada para job 1: $(cat "$f")"
    fi
done
[ "$ok1" -ge 1 ] || fail "ninguna cancelación de job 1 fue aceptada"
[ $((ok1 + err1)) -eq 5 ] || fail "se esperaban 5 respuestas para job 1"
ok "job 1: $ok1 aceptadas y $err1 ya-terminales (coherente)"

# Job 2: exactamente una cancelación en cola aceptada; el resto ya terminal.
ok2=0; err2=0
for f in "$OUT_DIR"/job2_*.out; do
    if grep -q "OK cancel requested (QUEUED)" "$f"; then
        ok2=$((ok2 + 1))
    elif grep -q "ERR cancel: job 2 is already terminal" "$f"; then
        err2=$((err2 + 1))
    else
        fail "respuesta inesperada para job 2: $(cat "$f")"
    fi
done
[ "$ok2" -eq 1 ] || fail "se esperaba exactamente 1 cancelación aceptada para job 2, hubo $ok2"
[ $((ok2 + err2)) -eq 5 ] || fail "se esperaban 5 respuestas para job 2"
ok "job 2: 1 aceptada y $err2 ya-terminales"

# Estado final coherente, sin transiciones imposibles.
for _i in $(seq 1 80); do
    out=$("$SERVER" status 1)
    echo "$out" | grep -q "state=RUNNING" || break
    sleep 0.1
done
echo "$out" | grep -q "state=CANCELED" || fail "job 1 no quedó CANCELED: $out"
echo "$out" | grep -qE "signal=(15|9)" || fail "job 1 sin señal de cancelación: $out"
out=$("$SERVER" status 2)
echo "$out" | grep -q "state=CANCELED" || fail "job 2 no quedó CANCELED: $out"
echo "$out" | grep -q "note=canceled while queued" || fail "job 2 sin nota de cola: $out"
ok "estado final coherente: job 1 y job 2 CANCELED"

out=$("$SERVER" health)
echo "$out" | grep -q "service=active" || fail "el daemon no sigue activo: $out"
echo "$out" | grep -q "running=0" || fail "quedó un trabajo RUNNING fantasma: $out"
ok "daemon activo y sin trabajos RUNNING tras las cancelaciones"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-017 (RF-26, RNF-27)"
exit 0
