#!/usr/bin/env bash
# TC-024: liberación de recursos bajo carga (procesos, FDs, temporales).
# Cubre RNF-29, RNF-33.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"
PORT=$(( 20000 + RANDOM % 10000 ))
CONFIG="$ROOT_DIR/config.json"
ORIG_CONFIG_BACKUP="$CONFIG.bak.$$"
DATA_DIR="$ROOT_DIR/data-test-$$"
LOG="/tmp/jobrunner-test-$$.log"
NJOBS=100

[ -f "$CONFIG" ] && cp "$CONFIG" "$ORIG_CONFIG_BACKUP"
cat > "$CONFIG" <<JSON
{
  "max_workers": 4,
  "max_queue_size": 200,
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

fd_count() { ls "/proc/$1/fd" 2>/dev/null | wc -l; }
socket_count() { ls -l "/proc/$1/fd" 2>/dev/null | grep -c 'socket:'; }
rss_kb() { awk '/VmRSS/ {print $2}' "/proc/$1/status" 2>/dev/null; }
child_count() { pgrep -P "$1" 2>/dev/null | wc -l; }
tmp_count() { find /tmp -maxdepth 1 -type f -name 'jobrunner-??????' 2>/dev/null | wc -l; }

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"
"$SERVER" daemon >/dev/null 2>&1 &
DAEMON_PID=$!
sleep 0.5

out=$("$SERVER" health)
echo "$out" | grep -q "service=active" || fail "el daemon no arrancó: $out"

fd_before=$(fd_count "$DAEMON_PID")
sock_before=$(socket_count "$DAEMON_PID")
rss_before=$(rss_kb "$DAEMON_PID")
tmp_before=$(tmp_count)
[ -n "$rss_before" ] || fail "no se pudo leer VmRSS del daemon"
ok "línea base: FDs=$fd_before, sockets=$sock_before, RSS=${rss_before}KB, temporales=$tmp_before"

# ---------- Carga: 100 trabajos ----------
for i in $(seq 1 "$NJOBS"); do
    "$SERVER" submit echo "job-$i" >/dev/null || fail "submit $i falló"
done

# Esperar a que todos terminen y se liberen los recursos.
for _i in $(seq 1 300); do
    out=$("$SERVER" health)
    running=$(echo "$out" | grep -o 'running=[0-9]*' | head -1 | cut -d= -f2)
    queued=$(echo "$out" | grep -o 'queued=[0-9]*' | head -1 | cut -d= -f2)
    succeeded=$(echo "$out" | grep -o 'succeeded=[0-9]*' | head -1 | cut -d= -f2)
    [ "${running:-1}" -eq 0 ] && [ "${queued:-1}" -eq 0 ] \
        && [ "${succeeded:-0}" -ge "$NJOBS" ] && break
    sleep 0.1
done
[ "${running:-1}" -eq 0 ] || fail "quedaron trabajos RUNNING bajo carga: $out"
[ "${queued:-1}" -eq 0 ] || fail "quedaron trabajos QUEUED bajo carga: $out"
[ "${succeeded:-0}" -ge "$NJOBS" ] \
    || fail "solo $succeeded/$NJOBS trabajos terminaron: $out"
ok "$succeeded trabajos completados; running=0 queued=0"

# ---------- Recursos liberados ----------
for _i in $(seq 1 50); do
    [ "$(child_count "$DAEMON_PID")" -eq 0 ] && break
    sleep 0.1
done
[ "$(child_count "$DAEMON_PID")" -eq 0 ] \
    || fail "quedaron hijos/zombies bajo el daemon: $(pgrep -P "$DAEMON_PID")"

fd_after=$(fd_count "$DAEMON_PID")
sock_after=$(socket_count "$DAEMON_PID")
rss_after=$(rss_kb "$DAEMON_PID")
tmp_after=$(tmp_count)
[ "$fd_after" -le "$fd_before" ] \
    || fail "fuga de descriptores: antes=$fd_before después=$fd_after"
[ "$sock_after" -eq "$sock_before" ] \
    || fail "fuga de sockets: antes=$sock_before después=$sock_after"
[ "$rss_after" -le $((rss_before + 32768)) ] \
    || fail "crecimiento de memoria excesivo: antes=${rss_before}KB después=${rss_after}KB"
[ "$tmp_after" -eq "$tmp_before" ] \
    || fail "fuga de temporales: antes=$tmp_before después=$tmp_after"
[ ! -e "$DATA_DIR/jobs.json.tmp" ] || fail "quedó jobs.json.tmp tras la carga"
ok "sin hijos, FDs ${fd_after}<=${fd_before}, sockets ${sock_after}=${sock_before}, RSS ${rss_after}KB (<= ${rss_before}+32MB) y sin temporales"

# ---------- El servicio sigue operativo ----------
out=$("$SERVER" submit echo after)
echo "$out" | grep -q "OK id=$((NJOBS + 1))" || fail "el daemon no acepta trabajo tras la carga: $out"
sleep 0.4
out=$("$SERVER" status $((NJOBS + 1)))
echo "$out" | grep -q "state=SUCCEEDED" || fail "el trabajo posterior no terminó: $out"
ok "el servicio sigue operativo tras la carga"

"$SERVER" shutdown >/dev/null 2>&1

echo
echo "PASS: TC-024 (RNF-29, RNF-33)"
exit 0
