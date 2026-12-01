#!/usr/bin/env bash
# TC-009: cierre controlado del daemon y de sus procesos hijos.
# Cubre RF-15, RNF-25, RNF-30, RNF-31.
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

# Job 1 ignora SIGTERM; job 2 lo acepta; job 3 queda en cola.
"$SERVER" submit bash -c 'trap "" TERM; while true; do sleep 1; done' >/dev/null
"$SERVER" submit sleep 30 >/dev/null
"$SERVER" submit sleep 31 >/dev/null
sleep 0.5

out=$("$SERVER" status 1)
echo "$out" | grep -q "state=RUNNING" || fail "job 1 no está RUNNING: $out"
pid1=$(echo "$out" | sed -n 's/.* pid=\([0-9][0-9]*\).*/\1/p' | head -1)
out=$("$SERVER" status 2)
echo "$out" | grep -q "state=RUNNING" || fail "job 2 no está RUNNING: $out"
pid2=$(echo "$out" | sed -n 's/.* pid=\([0-9][0-9]*\).*/\1/p' | head -1)
out=$("$SERVER" status 3)
echo "$out" | grep -q "state=QUEUED" || fail "job 3 no está QUEUED: $out"
[ -n "$pid1" ] && [ -n "$pid2" ] || fail "no se obtuvieron los PIDs de los hijos"
ok "estado previo: 2 RUNNING y 1 QUEUED"

# ---------- Cierre controlado ----------
start_ms=$(date +%s%N)
out=$("$SERVER" shutdown)
echo "$out" | grep -q "OK shutting down" || fail "SHUTDOWN no respondió OK: $out"

for _i in $(seq 1 100); do
    kill -0 "$DAEMON_PID" 2>/dev/null || break
    sleep 0.1
done
kill -0 "$DAEMON_PID" 2>/dev/null && fail "el daemon no terminó tras SHUTDOWN"
wait "$DAEMON_PID"
rc=$?
elapsed_ms=$(( ( $(date +%s%N) - start_ms ) / 1000000 ))
[ "$rc" -eq 0 ] || fail "el daemon terminó con código $rc"
ok "el daemon termina con código 0 (${elapsed_ms} ms)"

# ---------- Hijos reapeados, incluido el que ignora SIGTERM ----------
for p in "$pid1" "$pid2"; do
    for _i in $(seq 1 20); do
        kill -0 "$p" 2>/dev/null || break
        sleep 0.1
    done
    kill -0 "$p" 2>/dev/null && fail "el hijo $p sigue vivo tras el cierre"
done
ok "todos los hijos fueron terminados y reapeados"

# ---------- Puerto liberado y sin temporales ----------
if command -v ss >/dev/null 2>&1; then
    ss -ltn 2>/dev/null | grep -q ":$PORT " && fail "el puerto $PORT sigue escuchando"
fi
[ ! -e "$DATA_DIR/jobs.json.tmp" ] || fail "quedó jobs.json.tmp tras el cierre"
ok "puerto liberado y sin ficheros temporales de persistencia"

# ---------- Estado persistido coherente ----------
[ -f "$DATA_DIR/jobs.json" ] || fail "no se persistió jobs.json al cerrar"
canceled=$(grep -c '"state": "CANCELED"' "$DATA_DIR/jobs.json" || true)
queued=$(grep -c '"state": "QUEUED"' "$DATA_DIR/jobs.json" || true)
[ "$canceled" -ge 2 ] || fail "esperaba >=2 CANCELED persistidos, hay $canceled"
[ "$queued" -ge 1 ] || fail "esperaba >=1 QUEUED persistido, hay $queued"
grep -q "daemon stopping" "$LOG" || fail "no se registró 'daemon stopping'"
ok "estado persistido coherente (RUNNING->CANCELED, QUEUED conservado)"

echo
echo "PASS: TC-009 (RF-15, RNF-25, RNF-30, RNF-31)"
exit 0
