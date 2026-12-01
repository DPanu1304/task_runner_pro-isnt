#!/usr/bin/env bash
# TC-022: interrupción abrupta durante la persistencia (atomicidad/recuperación).
# Cubre RF-12, RF-13, RNF-28, RNF-31.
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
  "max_workers": 3,
  "max_queue_size": 100,
  "max_timeout_sec": 0,
  "data_dir": "$DATA_DIR",
  "log_file": "$LOG",
  "bind_ip": "127.0.0.1",
  "port": $1
}
JSON
}
write_config "$PORT"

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

wait_daemon() {
    for _i in $(seq 1 50); do
        "$SERVER" health >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    return 1
}

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"

for round in 1 2 3; do
    [ "$round" -gt 1 ] && PORT=$(( 20000 + RANDOM % 10000 ))
    write_config "$PORT"
    export JOBRUNNER_PORT="$PORT"

    "$SERVER" daemon >/dev/null 2>&1 &
    DAEMON_PID=$!
    wait_daemon || fail "el daemon no arrancó en la ronda $round"

    # Asegurar al menos un estado persistido antes de la interrupción.
    "$SERVER" submit bash -c 'exit 0' "seed-$round" >/dev/null \
        || fail "no se pudo sembrar estado en la ronda $round"
    for _i in $(seq 1 30); do
        [ -s "$DATA_DIR/jobs.json" ] && break
        sleep 0.05
    done
    [ -s "$DATA_DIR/jobs.json" ] || fail "jobs.json no se creó en la ronda $round"

    # Escrituras continuas mientras se mata el daemon abruptamente.
    (
        for i in $(seq 1 50); do
            "$SERVER" submit bash -c 'exit 0' "flood-$round-$i" >/dev/null 2>&1 || true
        done
    ) &
    flood=$!
    sleep 0.1
    kill -9 "$DAEMON_PID" 2>/dev/null || true
    wait "$DAEMON_PID" 2>/dev/null || true
    wait "$flood" 2>/dev/null || true

    [ -s "$DATA_DIR/jobs.json" ] \
        || fail "jobs.json quedó vacío/ausente tras kill -9 (ronda $round)"

    # El repositorio debe seguir siendo cargable por el daemon.
    PORT=$(( 20000 + RANDOM % 10000 ))
    write_config "$PORT"
    export JOBRUNNER_PORT="$PORT"
    "$SERVER" daemon >/dev/null 2>&1 &
    DAEMON_PID=$!
    wait_daemon || fail "el daemon no pudo recuperar el estado en la ronda $round"

    out=$("$SERVER" list)
    echo "$out" | grep -q "OK count=" \
        || fail "LIST no responde tras recuperar persistencia (ronda $round): $out"
    count=$(echo "$out" | grep -o "count=[0-9]*" | head -1 | cut -d= -f2)
    [ "$count" -ge 1 ] || fail "no se recuperó ningún trabajo en la ronda $round"
    ok "ronda $round: kill -9 durante escrituras y recuperación con count=$count"

    # Cierre ordenado antes de la siguiente ronda.
    "$SERVER" shutdown >/dev/null 2>&1 || true
    wait "$DAEMON_PID" 2>/dev/null || true
done

# Validación final de que no queda un temporal huérfano como fuente de datos.
[ -f "$DATA_DIR/jobs.json" ] || fail "jobs.json no existe al final"
ok "jobs.json permanece utilizable tras 3 interrupciones abruptas"

echo
echo "PASS: TC-022 (RF-12, RF-13, RNF-28, RNF-31)"
exit 0
