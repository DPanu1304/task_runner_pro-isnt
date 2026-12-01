# RNF-05 — Latencia de consulta de estado con 100 trabajos

## Objetivo
Verificar que `status` responde en menos de 1 segundo con 100 registros de
trabajos almacenados.

## Entorno
- Fecha: 2026-12-01.
- Linux, binario `src/server` compilado con `-O2` y flags del Makefile.
- Daemon en loopback (`127.0.0.1`), `max_workers=4`, `max_queue_size=200`.
- `data_dir` temporal, `max_timeout_sec=0`.

## Metodología
1. Arrancar el daemon con una configuración temporal.
2. Enviar 100 trabajos `echo rnf05-<n>` con argumentos distintos.
3. Esperar a que `HEALTH` reporte `running=0`, `queued=0` y
   `succeeded=100`.
4. Medir 20 consultas `server status 1` consecutivas como ida y vuelta
   completa del cliente (incluye arranque del proceso cliente, conexión TCP
   y respuesta).
5. Calcular mínimo, media y máximo en milisegundos.

## Resultados
- Muestras (ms): `4 4 4 4 4 4 4 4 4 4 4 4 4 4 4 4 4 4 4 4`.
- Mínimo: 4 ms.
- Media: 4.0 ms.
- Máximo: 4 ms.
- Umbral RNF-05: 1000 ms.
- Resultado: **PASS**.

## Conclusión
Con 100 trabajos persistidos, la consulta de estado queda muy por debajo del
umbral de 1 segundo en el entorno de prueba (loopback). La medición cubre el
peor caso de proceso cliente nuevo por consulta, no solo el procesamiento
interno del daemon.

## Trazabilidad
- RNF-05
- `handle_request` (`STATUS`), `JobRegistry::find`
