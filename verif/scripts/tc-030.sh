#!/usr/bin/env bash
# TC-030: el daemon sigue operando si no puede persistir el estado.
# Cubre RF-12, RNF-28.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"
DATA_FILE="$ROOT_DIR/data-not-a-dir-$$"
LOG="/tmp/jobrunner-test-$$.log"
DLOG="/tmp/jobrunner-tc030-daemon-$$.log"
DAEMON_PID=""

[ -f "$CONFIG" ] && cp "$CONFIG" "$ORIG_CONFIG_BACKUP"
printf 'no soy un directorio\n' > "$DATA_FILE"
cat > "$CONFIG" <<JSON
{
  "max_workers": 2,
  "max_queue_size": 10,
  "max_timeout_sec": 0,
  "data_dir": "$DATA_FILE",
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
    rm -f "$DATA_FILE" "$CONFIG" "$LOG" "$DLOG"
    [ -f "$ORIG_CONFIG_BACKUP" ] && mv "$ORIG_CONFIG_BACKUP" "$CONFIG"
}
trap cleanup EXIT

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"
"$SERVER" daemon >"$DLOG" 2>&1 &
DAEMON_PID=$!
for _i in $(seq 1 50); do
    "$SERVER" health >/dev/null 2>&1 && break
    sleep 0.1
done

out=$("$SERVER" health)
echo "$out" | grep -q "service=active" \
    || fail "el daemon no arranca si data_dir no es un directorio: $out"
ok "el daemon arranca aunque data_dir sea un fichero"

grep -q "\[persist\]" "$DLOG" \
    || fail "no se registró el fallo de persistencia en stderr"
ok "el fallo de persistencia queda registrado"

out=$("$SERVER" submit echo sin-persistencia)
echo "$out" | grep -q "OK id=" || fail "el daemon no acepta trabajos: $out"
job_id=$(echo "$out" | sed -n 's/^OK id=\([0-9][0-9]*\).*/\1/p' | head -1)
for _i in $(seq 1 50); do
    out=$("$SERVER" status "$job_id")
    echo "$out" | grep -q "state=SUCCEEDED" && break
    sleep 0.1
done
echo "$out" | grep -q "state=SUCCEEDED" \
    || fail "el trabajo no terminó pese al fallo de persistencia: $out"
ok "los trabajos se ejecutan aunque no se pueda persistir"

out=$("$SERVER" health)
echo "$out" | grep -q "service=active" || fail "el daemon dejó de responder: $out"
echo "$out" | grep -q "running=0" || fail "quedó un trabajo RUNNING fantasma: $out"
ok "el servicio sigue sano tras el fallo de persistencia"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-030 (RF-12, RNF-28)"
exit 0
