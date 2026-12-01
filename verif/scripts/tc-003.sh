#!/usr/bin/env bash
# TC-003: estados y tiempos (received/started/finished).
# Cubre RF-06, RF-07, RF-08.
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

field() {
    echo "$1" | sed -n "s/.*[ ]$2=\([0-9][0-9]*\).*/\1/p" | head -1
}

check_times() {
    local out="$1" rec st fin
    rec=$(field "$out" received_at_ns)
    st=$(field  "$out" started_at_ns)
    fin=$(field "$out" finished_at_ns)
    [ -n "$rec" ] && [ -n "$st" ] && [ -n "$fin" ] || fail "faltan timestamps: $out"
    [ "$rec" -gt 0 ] || fail "received_at_ns no es > 0: $out"
    [ "$st" -ge "$rec" ] || fail "started_at_ns < received_at_ns: $out"
    [ "$fin" -ge "$st" ] || fail "finished_at_ns < started_at_ns: $out"
}

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"
"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
sleep 0.5

# Job 1 ocupa el único worker; job 2 queda QUEUED.
"$SERVER" submit sleep 3 >/dev/null
sleep 0.3
out=$("$SERVER" status 1)
echo "$out" | grep -q "state=RUNNING" || fail "job 1 no está RUNNING: $out"
rec=$(field "$out" received_at_ns)
st=$(field "$out" started_at_ns)
fin=$(field "$out" finished_at_ns)
[ "$rec" -gt 0 ] && [ "$st" -ge "$rec" ] || fail "timestamps RUNNING incorrectos: $out"
[ "$fin" -eq 0 ] || fail "job RUNNING no debe tener finished_at_ns: $out"
ok "RUNNING: received/started presentes y finished=0"

"$SERVER" submit sleep 1 >/dev/null
out=$("$SERVER" status 2)
echo "$out" | grep -q "state=QUEUED" || fail "job 2 no está QUEUED: $out"
rec=$(field "$out" received_at_ns)
st=$(field "$out" started_at_ns)
fin=$(field "$out" finished_at_ns)
[ "$rec" -gt 0 ] && [ "$st" -eq 0 ] && [ "$fin" -eq 0 ] \
    || fail "timestamps QUEUED incorrectos: $out"
ok "QUEUED: solo received_at_ns está fijado"

# Esperar a que ambos terminen: 3 s + 1 s.
sleep 4.5
out=$("$SERVER" status 1)
echo "$out" | grep -q "state=SUCCEEDED" || fail "job 1 no terminó SUCCEEDED: $out"
check_times "$out"
out=$("$SERVER" status 2)
echo "$out" | grep -q "state=SUCCEEDED" || fail "job 2 no terminó SUCCEEDED: $out"
check_times "$out"
ok "SUCCEEDED: received <= started <= finished"

# Job con código de salida distinto de cero.
"$SERVER" submit bash -c 'exit 7' >/dev/null
sleep 0.5
out=$("$SERVER" status 3)
echo "$out" | grep -q "state=FAILED" || fail "job 3 no terminó FAILED: $out"
echo "$out" | grep -q "exit=7" || fail "job 3 no conserva exit=7: $out"
check_times "$out"
ok "FAILED: estado y tiempos disponibles"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-003 (RF-06, RF-07, RF-08)"
exit 0
