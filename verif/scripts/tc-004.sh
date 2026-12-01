#!/usr/bin/env bash
# TC-004: consulta (STATUS) y listado (LIST) con filtros por estado.
# Cubre RF-07, RF-08, RF-09.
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

# ---------- Preparar un trabajo en cada estado ----------
"$SERVER" submit echo hola >/dev/null                 # 1 SUCCEEDED
"$SERVER" submit bash -c 'exit 5' >/dev/null          # 2 FAILED
sleep 0.5
"$SERVER" submit sleep 30 >/dev/null                  # 3 RUNNING
"$SERVER" submit sleep 31 >/dev/null                  # 4 RUNNING
"$SERVER" submit sleep 32 >/dev/null                  # 5 QUEUED
"$SERVER" submit sleep 33 >/dev/null                  # 6 QUEUED -> CANCELED
sleep 0.4
"$SERVER" cancel 6 >/dev/null
sleep 0.3

# ---------- STATUS por trabajo ----------
out=$("$SERVER" status 1)
echo "$out" | grep -q "state=SUCCEEDED" || fail "job 1 no SUCCEEDED: $out"
echo "$out" | grep -q "exit=0" || fail "job 1 no exit=0: $out"
echo "$out" | grep -q "hola" || fail "status no devuelve stdout del job 1: $out"
ok "STATUS devuelve estado, exit code y stdout"

out=$("$SERVER" status 2)
echo "$out" | grep -q "state=FAILED" || fail "job 2 no FAILED: $out"
echo "$out" | grep -q "exit=5" || fail "job 2 no exit=5: $out"
ok "STATUS distingue FAILED y propaga exit code"

out=$("$SERVER" status 3)
echo "$out" | grep -q "state=RUNNING" || fail "job 3 no RUNNING: $out"
echo "$out" | grep -q "pid=[1-9][0-9]*" || fail "job 3 sin pid válido: $out"
ok "STATUS muestra RUNNING con pid"

out=$("$SERVER" status 5)
echo "$out" | grep -q "state=QUEUED" || fail "job 5 no QUEUED: $out"
echo "$out" | grep -q "started_at_ns=0" || fail "job 5 QUEUED no debería haber empezado: $out"
ok "STATUS muestra QUEUED sin started_at_ns"

out=$("$SERVER" status 6)
echo "$out" | grep -q "state=CANCELED" || fail "job 6 no CANCELED: $out"
echo "$out" | grep -q "note=canceled while queued" || fail "job 6 sin nota de cancelación: $out"
ok "STATUS muestra CANCELED con nota"

# ---------- Errores de consulta ----------
out=$("$SERVER" status 999)
echo "$out" | grep -q "ERR status: job 999 not found" || fail "status inexistente no da error claro: $out"
out=$("$SERVER" status abc)
echo "$out" | grep -q "ERR status: invalid job id 'abc'" || fail "status con id inválido no da error claro: $out"
ok "STATUS rechaza id inexistente y no numérico"

# ---------- LIST completo y filtrado ----------
out=$("$SERVER" list)
echo "$out" | grep -q "OK count=6" || fail "LIST no reporta 6 trabajos: $out"
for st in SUCCEEDED FAILED RUNNING QUEUED CANCELED; do
    echo "$out" | grep -q "state=$st" || fail "LIST completo no incluye $st: $out"
done
ok "LIST completo incluye todos los estados"

check_filter() {
    local filter="$1" expected="$2"
    local out n
    out=$("$SERVER" list "$filter")
    echo "$out" | grep -q "OK count=$expected" \
        || fail "LIST $filter no reporta count=$expected: $out"
    n=$(echo "$out" | grep -c "state=")
    [ "$n" -eq "$expected" ] || fail "LIST $filter devolvió $n filas, esperaba $expected"
    echo "$out" | grep -q "state=$filter" || fail "LIST $filter no contiene $filter: $out"
}
check_filter SUCCEEDED 1
check_filter FAILED 1
check_filter RUNNING 2
check_filter QUEUED 1
check_filter CANCELED 1
ok "LIST filtra por cada estado con conteos correctos"

out=$("$SERVER" list BOGUS)
echo "$out" | grep -q "ERR list: invalid state filter 'BOGUS'" \
    || fail "LIST con filtro inválido no da error claro: $out"
ok "LIST rechaza filtros de estado inválidos"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-004 (RF-07, RF-08, RF-09)"
exit 0
