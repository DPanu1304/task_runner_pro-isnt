#!/usr/bin/env bash
# TC-025: creación deliberada de un proceso zombie y reaping por el daemon.
# Cubre RF-29, RNF-09, RNF-25.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"
DATA_DIR="$ROOT_DIR/data-test-$$"
LOG="/tmp/jobrunner-test-$$.log"
ZOMBIE_BIN="$DATA_DIR/zombie-maker"
DAEMON_PID=""

[ -f "$CONFIG" ] && cp "$CONFIG" "$ORIG_CONFIG_BACKUP"
mkdir -p "$DATA_DIR"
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
    [ -n "$DAEMON_PID" ] && kill -9 "$DAEMON_PID" 2>/dev/null || true
    pkill -9 -x server 2>/dev/null || true
    rm -rf "$DATA_DIR"
    rm -f "$CONFIG" "$LOG"
    [ -f "$ORIG_CONFIG_BACKUP" ] && mv "$ORIG_CONFIG_BACKUP" "$CONFIG"
}
trap cleanup EXIT

children_of() { pgrep -P "$1" 2>/dev/null || true; }
zombie_child_of() {
    ps -o pid=,stat= --ppid "$1" 2>/dev/null \
        | awk '$2 ~ /^Z/ {print $1; exit}'
}

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"

"${CXX:-g++}" -O2 -o "$ZOMBIE_BIN" \
    "$ROOT_DIR/verif/helpers/zombie-maker.cpp" \
    || fail "no se pudo compilar el helper zombie-maker"

"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
for _i in $(seq 1 50); do
    "$SERVER" health >/dev/null 2>&1 && break
    sleep 0.1
done
out=$("$SERVER" health)
echo "$out" | grep -q "service=active" || fail "el daemon no arrancó: $out"

# ---------- 1. Trabajos normales: el daemon reapea a sus hijos ----------
for _i in $(seq 1 20); do
    "$SERVER" submit true >/dev/null || fail "submit normal falló"
done
for _i in $(seq 1 100); do
    out=$("$SERVER" health)
    running=$(echo "$out" | grep -o 'running=[0-9]*' | head -1 | cut -d= -f2)
    queued=$(echo "$out"  | grep -o 'queued=[0-9]*'  | head -1 | cut -d= -f2)
    succeeded=$(echo "$out" | grep -o 'succeeded=[0-9]*' | head -1 | cut -d= -f2)
    [ "${running:-1}" -eq 0 ] && [ "${queued:-1}" -eq 0 ] \
        && [ "${succeeded:-0}" -ge 20 ] && break
    sleep 0.1
done
[ "${succeeded:-0}" -ge 20 ] || fail "no terminaron los 20 trabajos: $out"

for _i in $(seq 1 50); do
    [ -z "$(children_of "$DAEMON_PID")" ] && break
    sleep 0.1
done
[ -z "$(children_of "$DAEMON_PID")" ] \
    || fail "el daemon dejó hijos/zombies: $(children_of "$DAEMON_PID")"
ok "20 trabajos terminados y reapeados (sin hijos bajo el daemon)"

# ---------- 2. Crear un zombie a propósito ----------
out=$("$SERVER" submit "$ZOMBIE_BIN" 120)
echo "$out" | grep -q "state=RUNNING" || fail "el job zombie no arrancó: $out"
job_id=$(echo "$out" | sed -n 's/^OK id=\([0-9][0-9]*\).*/\1/p' | head -1)
[ -n "$job_id" ] || fail "no se obtuvo el id del job zombie: $out"

sleep 0.3
out=$("$SERVER" status "$job_id")
job_pid=$(echo "$out" | sed -n 's/.* pid=\([0-9][0-9]*\).*/\1/p' | head -1)
[ -n "$job_pid" ] || fail "no se obtuvo el pid del job zombie: $out"

zpid=""
for _i in $(seq 1 50); do
    zpid=$(zombie_child_of "$job_pid")
    [ -n "$zpid" ] && break
    sleep 0.1
done
[ -n "$zpid" ] || fail "no se creó el zombie esperado (hijos: $(ps -o pid=,ppid=,stat= --ppid "$job_pid"))"
ok "zombie creado a propósito: PID $zpid, PPID $job_pid, estado Z"

out=$("$SERVER" health)
echo "$out" | grep -q "running=1" || fail "el daemon perdió el job zombie: $out"
echo "$out" | grep -q "service=active" || fail "el daemon no sigue activo con el zombie: $out"
ok "el daemon sigue operativo con el zombie presente"

# ---------- 3. Cancelar el job: el grupo muere y el zombie se limpia ----------
out=$("$SERVER" cancel "$job_id")
echo "$out" | grep -q "OK cancel requested" || fail "no se pudo cancelar: $out"

for _i in $(seq 1 100); do
    out=$("$SERVER" status "$job_id")
    echo "$out" | grep -qE "state=(CANCELED|FAILED)" && break
    sleep 0.1
done
echo "$out" | grep -qE "state=(CANCELED|FAILED)" \
    || fail "el job zombie no terminó tras cancelar: $out"
ok "job zombie cancelado y reapeado (state terminal)"

for _i in $(seq 1 100); do
    ps -p "$zpid" >/dev/null 2>&1 || break
    state=$(ps -o stat= -p "$zpid" 2>/dev/null | tr -d '[:space:]')
    [ -z "$state" ] && break
    [ "${state#Z}" = "$state" ] && break
    sleep 0.1
done
ps -p "$zpid" >/dev/null 2>&1 \
    && fail "el zombie $zpid sigue existiendo tras cancelar el job"
ok "el zombie $zpid desapareció tras el reaping"

for _i in $(seq 1 50); do
    kill -0 "$job_pid" 2>/dev/null || break
    sleep 0.1
done
kill -0 "$job_pid" 2>/dev/null && fail "el proceso del job $job_pid sigue vivo"
ok "el proceso del job $job_pid ya no existe"

# ---------- 4. Sin residuos y servicio operativo ----------
for _i in $(seq 1 50); do
    [ -z "$(children_of "$DAEMON_PID")" ] && break
    sleep 0.1
done
[ -z "$(children_of "$DAEMON_PID")" ] \
    || fail "quedaron hijos/zombies bajo el daemon: $(children_of "$DAEMON_PID")"
ok "sin hijos ni zombies bajo el daemon"

out=$("$SERVER" submit echo despues-del-zombie)
echo "$out" | grep -q "OK id=" || fail "el daemon no acepta trabajo tras el zombie: $out"
sleep 0.5
after_id=$(echo "$out" | sed -n 's/^OK id=\([0-9][0-9]*\).*/\1/p' | head -1)
out=$("$SERVER" status "$after_id")
echo "$out" | grep -q "state=SUCCEEDED" || fail "el trabajo posterior no terminó: $out"
ok "el servicio sigue operativo tras limpiar el zombie"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-025 (RF-29, RNF-09, RNF-25)"
exit 0
