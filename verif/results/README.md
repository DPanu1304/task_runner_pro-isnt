# Evidencia de ejecuciones

Cada subdirectorio `<run-id>` contiene la evidencia de una ejecución formal.

## Convención de `run-id`
`YYYYMMDD-HHMMSS` en UTC.

## Contenido obligatorio de cada `<run-id>/`
- `README.md` — commit (`git rev-parse HEAD`), tag, entorno (distro, kernel,
  g++ --version), config usada, comando exacto, resumen PASS/FAIL.
- `build.log` — salida de `make clean && make 2>&1`.
- `tc-XXX.log` — stdout+stderr de cada test ejecutado.

## Cómo versionar
Por defecto `verif/results/*` está en `.gitignore`. Para versionar un run:
    git add -f verif/results/<run-id>/
    git commit -m "verif: evidencia <run-id> (<scope>)"

## Reglas
- Nunca editar logs para ocultar fallas.
- Un run que contiene FAIL se conserva igual; se documenta el defecto.
