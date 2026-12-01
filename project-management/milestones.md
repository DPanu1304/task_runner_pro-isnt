# Hitos — JobRunner

| Hito | Nombre                                             | Estado      | Gate |
|------|----------------------------------------------------|-------------|------|
| 0    | Inicio y línea base                                | ✅ Cerrado  | G0   |
| 1    | Núcleo local (submit/status/list/cancel/exit code) | ✅ Cerrado  | G1   |
| 2    | Cola + límite + persistencia + recuperación        | ✅ Cerrado  | G2   |
| 3    | Protocolo TCP + cliente remoto + whitelist         | ✅ Cerrado  | G3   |
| 4    | Resiliencia (señales, duplicados)                  | ✅ Cerrado  | G4   |
| 5    | Documentación final y auditoría                    | ✅ Cerrado  | G5   |

## Historial de releases a main

| Fecha      | Hito | Tag sugerido | Evidencia |
|------------|------|--------------|-----------|
| 2026-10-30 | 1    | v0.1.0       | no conservada |
| 2026-10-30 | 2    | v0.2.0       | no conservada |
| 2026-12-01 | Final | v1.0.0      | verif/results/20261201-033942/ |

## Estado actual
Hito Final cerrado: producto v1.0.0 sobre TCP, con whitelist/CIDR,
persistencia atómica, cancelación escalonada, watchdog, protocolo versionado y
documentación de verificación. `make -C src test` → PASS=23 FAIL=0.
