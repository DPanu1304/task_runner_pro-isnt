#!/usr/bin/env bash
# TC-026: recuperación ante jobs.json corrupto.
# Cubre RF-13, RNF-28.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"
DATA_DIR="$ROOT_DIR/data-test-$$"
LOG="/tmp/jobrunner-test-$$.log"
DAEMON_PID=""

[ -f "$CONFIG" ] && cp "$CONFIG" "$ORIG_CONFIG_BACKUP"
mkdir -p "$DATA_DIR"
printf 'esto no es json\n{ "id": roto\n' > "$DATA_DIR/jobs.json"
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
    [ -n "$DAEMON_PID" ] && kill -9 "$DAEMON_PID" 2>/dev/null || true
    pkill -9 -x server 2>/dev/null || true
    rm -rf "$DATA_DIR"
    rm -f "$CONFIG" "$LOG"
    [ -f "$ORIG_CONFIG_BACKUP" ] && mv "$ORIG_CONFIG_BACKUP" "$CONFIG"
}
trap cleanup EXIT

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"
"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
for _i in $(seq 1 50); do
    "$SERVER" health >/dev/null 2>&1 && break
    sleep 0.1
done

out=$("$SERVER" health)
echo "$out" | grep -q "service=active" || fail "el daemon no arrancó: $out"
ok "el daemon arranca pese al jobs.json corrupto"

[ -f "$DATA_DIR/jobs.json.corrupt" ] \
    || fail "no se guardó una copia jobs.json.corrupt"
grep -q "corrupt state file moved" "$LOG" \
    || fail "no se registró el cuarentena del estado corrupto"
ok "jobs.json corrupto apartado como jobs.json.corrupt"

[ -f "$DATA_DIR/jobs.json" ] || fail "no se creó un jobs.json nuevo"
grep -q '"id"' "$DATA_DIR/jobs.json" && fail "el estado corrupto se reutilizó"
ok "estado nuevo y limpio tras la recuperación"

out=$("$SERVER" submit echo tras-corrupcion)
echo "$out" | grep -q "OK id=" || fail "el daemon no acepta trabajo: $out"
job_id=$(echo "$out" | sed -n 's/^OK id=\([0-9][0-9]*\).*/\1/p' | head -1)
sleep 0.5
out=$("$SERVER" status "$job_id")
echo "$out" | grep -q "state=SUCCEEDED" || fail "el trabajo no terminó: $out"
ok "el servicio funciona normalmente tras recuperar el estado"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-026 (RF-13, RNF-28)"
exit 0
