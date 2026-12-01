# RNF-06 — Escala con 500 registros de trabajos

## Objetivo
Verificar que el servicio soporta al menos 500 registros de trabajos sin
pérdida de datos ni estados inconsistentes.

## Entorno
- Fecha: 2026-12-01.
- Linux, binario `src/server` compilado con `-O2`.
- Daemon en loopback (`127.0.0.1`), `max_workers=8`,
  `max_queue_size=600`, `max_timeout_sec=0`.
- `data_dir` temporal.

## Metodología
1. Arrancar el daemon con configuración temporal.
2. Enviar 500 trabajos `echo rnf06-<n>` con argumentos distintos (IDs 1..500).
3. Esperar a que `HEALTH` reporte `running=0`, `queued=0` y
   `succeeded=500`.
4. Comprobar `list` (`count=500`) y validar `data/jobs.json`:
   IDs únicos 1..500, todos en estado `SUCCEEDED`.
5. Cerrar y reiniciar el daemon sobre el mismo `data_dir`.
6. Comprobar que `HEALTH` sigue reportando `succeeded=500` y que `list`
   mantiene `count=500`.

## Resultados
- Trabajos enviados: 500.
- Tiempo de los 500 `submit`: 1004 ms.
- Tamaño final de `jobs.json`: 167268 bytes.
- `HEALTH` tras completar: `succeeded=500`, `running=0`, `queued=0`.
- `LIST`: `count=500`.
- Validación JSON: 500 registros, IDs únicos 1..500, todos `SUCCEEDED`.
- Tras reinicio: `succeeded=500` y `LIST count=500`.
- Resultado: **PASS**.

## Conclusión
El servicio conserva 500 registros completos, sin pérdida ni duplicación de
IDs, y los recupera íntegros tras reiniciar. El tamaño de `jobs.json`
(163 KB) es coherente con el modelo de persistencia completa por escritura
documentado como limitación de escala en `known-issues.md`.

## Trazabilidad
- RNF-06
- `JobRegistry`, `persistence.cpp`, `load_state`
