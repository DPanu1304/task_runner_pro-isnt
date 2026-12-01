#!/usr/bin/env bash
# TC-015: usabilidad de la documentación y de la ayuda CLI.
# Cubre RNF-17, RNF-18, RNF-19.
set -uo pipefail

ROOT_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER="$ROOT_DIR/src/server"

fail() { echo "FAIL: $*"; exit 1; }
ok()   { echo "OK: $*"; }

cd "$ROOT_DIR" || fail "no puedo entrar a ROOT_DIR"

# ---------- Documentos esenciales presentes ----------
for f in \
    README.md \
    RELEASE_NOTES.md \
    docs/technical-guide/README.md \
    docs/technical-guide/known-issues.md \
    docs/user-guide/README.md \
    verif/scripts/run_tests.sh; do
    [ -f "$f" ] || fail "falta documento esencial: $f"
done
ok "documentos esenciales presentes"

adr_count=$(find docs/decisions -maxdepth 1 -name '*.md' | wc -l)
[ "$adr_count" -ge 5 ] || fail "se esperaban >=5 ADRs, hay $adr_count"
ok "hay $adr_count ADRs"

# ---------- Guía técnica utilizable ----------
tech=docs/technical-guide/README.md
for token in "make -C src" "make -C src test" "config.json" "Protocolo TCP" \
             "known-issues.md"; do
    grep -qF "$token" "$tech" || fail "la guía técnica no menciona: $token"
done
ok "la guía técnica explica compilación, pruebas, config y protocolo"

# ---------- Guía de usuario utilizable ----------
user=docs/user-guide/README.md
for token in "daemon" "submit" "status" "list" "cancel" "shutdown" \
             "max_workers" "max_queue_size" "max_timeout_sec" "allowed_ips" \
             "QUEUED" "RUNNING" "SUCCEEDED" "FAILED" "CANCELED"; do
    grep -qF "$token" "$user" || fail "la guía de usuario no menciona: $token"
done
ok "la guía de usuario cubre comandos, estados y configuración"

# ---------- Referencias locales de la guía técnica ----------
[ -f docs/technical-guide/known-issues.md ] \
    || fail "la guía técnica referencia known-issues.md, que no existe"
ok "las referencias locales principales existen"

# ---------- Ayuda CLI completa ----------
out=$("$SERVER" help 2>&1)
rc=$?
[ "$rc" -eq 0 ] || fail "server help terminó con código $rc: $out"
for token in daemon submit status list cancel health shutdown; do
    echo "$out" | grep -q "server $token" || fail "la ayuda CLI no documenta '$token': $out"
done
ok "la ayuda CLI documenta todos los comandos"

# ---------- Casos de prueba documentados ----------
[ -d verif/test-cases ] || fail "no existe verif/test-cases/"
case_docs=$(find verif/test-cases -maxdepth 1 -name 'TC-*.md' | wc -l)
[ "$case_docs" -ge 6 ] || fail "se esperaban >=6 documentos de caso, hay $case_docs"
ok "hay $case_docs documentos de caso en verif/test-cases"

echo
echo "PASS: TC-015 (RNF-17, RNF-18, RNF-19)"
exit 0
