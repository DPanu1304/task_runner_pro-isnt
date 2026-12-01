#!/usr/bin/env bash
# TC-008: aislamiento de fallos de trabajos respecto al daemon y otros jobs.
# Cubre RNF-09, RF-04, RF-29.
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

# Job sano de larga duración que no debe verse afectado por los fallos.
"$SERVER" submit sleep 4 >/dev/null

# Fallos de distinta naturaleza en procesos separados.
"$SERVER" submit bash -c 'kill -KILL -$$' >/dev/null        # 2: señal de grupo
"$SERVER" submit comando-que-no-existe >/dev/null           # 3: exec inexistente
"$SERVER" submit bash -c 'exit 42' >/dev/null               # 4: exit code != 0
sleep 1

# El job sano sigue en ejecución pese a los fallos.
out=$("$SERVER" status 1)
echo "$out" | grep -q "state=RUNNING" || fail "el job sano no siguió RUNNING: $out"
ok "un job sano sigue RUNNING mientras otros fallan"

out=$("$SERVER" status 2)
echo "$out" | grep -q "state=FAILED" || fail "job 2 (señal) no quedó FAILED: $out"
echo "$out" | grep -q "signal=9" || fail "job 2 no reporta SIGKILL: $out"

out=$("$SERVER" status 3)
echo "$out" | grep -q "state=FAILED" || fail "job 3 (exec inexistente) no quedó FAILED: $out"
echo "$out" | grep -q "exit=127" || fail "job 3 no reporta exit=127: $out"

out=$("$SERVER" status 4)
echo "$out" | grep -q "state=FAILED" || fail "job 4 (exit 42) no quedó FAILED: $out"
echo "$out" | grep -q "exit=42" || fail "job 4 no reporta exit=42: $out"
ok "los trabajos que fallan quedan FAILED con su diagnóstico"

# El daemon sigue respondiendo y el job sano termina correctamente.
out=$("$SERVER" health)
echo "$out" | grep -q "service=active" || fail "el daemon no sigue activo: $out"
echo "$out" | grep -q "failed=3" || fail "HEALTH no contabiliza 3 fallos: $out"
ok "el daemon sigue activo y contabiliza los fallos"

sleep 3.5
out=$("$SERVER" status 1)
echo "$out" | grep -q "state=SUCCEEDED" || fail "el job sano no terminó SUCCEEDED: $out"
ok "el job sano termina correctamente tras los fallos"

# Se puede seguir aceptando y ejecutando trabajo nuevo.
out=$("$SERVER" submit echo sano)
echo "$out" | grep -q "OK id=5" || fail "el daemon no acepta trabajo nuevo: $out"
sleep 0.5
out=$("$SERVER" status 5)
echo "$out" | grep -q "state=SUCCEEDED" || fail "el trabajo nuevo no se ejecutó: $out"
ok "el daemon sigue aceptando y ejecutando trabajo nuevo"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-008 (RNF-09, RF-04, RF-29)"
exit 0
