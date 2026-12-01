#!/usr/bin/env bash
# Demostración manual de dos casos de error: proceso zombie y cola llena.
# No forma parte de la suite automática (no empieza por tc-).
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"
DATA_DIR="$ROOT_DIR/data-demo-$$"
LOG="/tmp/jobrunner-demo-$$.log"
ZOMBIE_BIN="$DATA_DIR/zombie-maker"
DAEMON_PID=""

[ -f "$CONFIG" ] && cp "$CONFIG" "$ORIG_CONFIG_BACKUP"
mkdir -p "$DATA_DIR"
cat > "$CONFIG" <<JSON
{
  "max_workers": 1,
  "max_queue_size": 2,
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

cleanup() {
    "$SERVER" shutdown >/dev/null 2>&1 || true
    [ -n "$DAEMON_PID" ] && kill -9 "$DAEMON_PID" 2>/dev/null || true
    pkill -9 -x server 2>/dev/null || true
    rm -rf "$DATA_DIR"
    rm -f "$CONFIG" "$LOG"
    [ -f "$ORIG_CONFIG_BACKUP" ] && mv "$ORIG_CONFIG_BACKUP" "$CONFIG"
}
trap cleanup EXIT

step() { echo; echo "=== $* ==="; }
job_field() { echo "$1" | sed -n "s/.* $2=\\([0-9][0-9]*\\).*/\\1/p" | head -1; }
submit_id() { echo "$1" | sed -n 's/^OK id=\([0-9][0-9]*\).*/\1/p' | head -1; }

cd "$ROOT_DIR" || exit 1
"${CXX:-g++}" -O2 -o "$ZOMBIE_BIN" \
    "$ROOT_DIR/verif/helpers/zombie-maker.cpp" || exit 1

"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
for _i in $(seq 1 50); do
    "$SERVER" health >/dev/null 2>&1 && break
    sleep 0.1
done

step "Daemon arrancado (pid $DAEMON_PID)"
"$SERVER" health

step "CASO 1: crear un zombie a propósito"
out=$("$SERVER" submit "$ZOMBIE_BIN" 120)
echo "$out"
job_id=$(submit_id "$out")
sleep 0.3
out=$("$SERVER" status "$job_id")
echo "$out"
job_pid=$(job_field "$out" pid)
echo
echo "Árbol de procesos del job (el hijo con estado Z es el zombie):"
ps -o pid,ppid,stat,cmd --ppid "$job_pid"
echo
echo "El daemon no debe romperse:"
"$SERVER" health

step "CASO 1: cancelar el job y comprobar que no queda zombie"
"$SERVER" cancel "$job_id"
sleep 2
"$SERVER" status "$job_id"
echo
echo "Hijos bajo el daemon (debe estar vacío):"
pgrep -a -P "$DAEMON_PID" || echo "(ninguno)"

step "CASO 2: llenar la cola (max_workers=1, max_queue_size=2)"
"$SERVER" submit sleep 600
"$SERVER" submit sleep 601
"$SERVER" submit sleep 602
echo
echo "Estado del servicio con 1 RUNNING + 2 QUEUED:"
"$SERVER" health
echo
echo "El cuarto trabajo debe rechazarse con ERR queue full:"
"$SERVER" submit sleep 603

step "CASO 2: liberar un hueco y volver a enviar"
"$SERVER" cancel 2
sleep 1.5
"$SERVER" submit sleep 604
"$SERVER" health

step "Demostración terminada"
