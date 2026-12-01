#!/usr/bin/env bash
# TC-014: construcción desde un clon limpio (solo ficheros versionados).
# Cubre RNF-01, RNF-02.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
CLONE_DIR="$(mktemp -d /tmp/jobrunner-clone-XXXXXX)"

fail() { echo "FAIL: $*"; exit 1; }
ok()   { echo "OK: $*"; }

cleanup() { rm -rf "$CLONE_DIR"; }
trap cleanup EXIT

command -v git >/dev/null 2>&1 || fail "git no está disponible para simular el clon"
git -C "$ROOT_DIR" rev-parse --git-dir >/dev/null 2>&1 \
    || fail "$ROOT_DIR no es un repositorio git"

# Exportar exclusivamente el árbol versionado (sin binarios, .o, config, data).
git -C "$ROOT_DIR" archive --format=tar HEAD | tar -x -C "$CLONE_DIR" \
    || fail "no se pudo exportar el árbol versionado"

[ -f "$CLONE_DIR/src/server.cpp" ] || fail "el clon no contiene src/server.cpp"
[ ! -e "$CLONE_DIR/src/server" ] || fail "el clon no debe contener el binario compilado"
[ ! -e "$CLONE_DIR/config.json" ] || fail "el clon no debe contener config.json"
[ ! -d "$CLONE_DIR/data" ] || fail "el clon no debe contener data/"
ok "clon limpio sin artefactos generados"

# Compilar desde cero.
build_log="$CLONE_DIR/build.log"
if ! make -C "$CLONE_DIR/src" >"$build_log" 2>&1; then
    cat "$build_log"
    fail "la construcción desde clon limpio falló"
fi
[ -x "$CLONE_DIR/src/server" ] || fail "no se generó el ejecutable src/server"
ok "make -C src compila desde clon limpio"

# Smoke test del binario en modo legacy, sin depender de config.json.
out=$(cd "$CLONE_DIR" && ./src/server echo hola 2>&1)
rc=$?
[ "$rc" -eq 0 ] || fail "el binario del clon falló en modo legacy (rc=$rc): $out"
echo "$out" | grep -q "hola" || fail "el modo legacy no ejecutó el comando: $out"
echo "$out" | grep -q "state     : SUCCEEDED" \
    || fail "el modo legacy no reportó SUCCEEDED: $out"
ok "el binario construido ejecuta un trabajo en modo legacy"

echo
echo "PASS: TC-014 (RNF-01, RNF-02)"
exit 0
