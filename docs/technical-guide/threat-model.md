# Modelo de amenazas y mínimo privilegio — JobRunner

## Alcance
Servicio local/remoto en red privada que acepta trabajos, los ejecuta en
procesos separados, captura su salida y persiste estado en `data/jobs.json`.
Este documento cubre RNF-16 (mínimo privilegio) y sirve de base para RNF-12,
RNF-13, RNF-15 y RNF-29.

## Activos
- Comandos, argumentos y resultados de los trabajos.
- `data/jobs.json` (historial y estados).
- `jobrunner.log` (eventos operativos).
- Procesos hijos y recursos del host (CPU, memoria, descriptores, disco).
- Disponibilidad del daemon y de la red local.

## Actores y confianza
- **Operador local**: arranca el daemon y configura `config.json`. Confiable.
- **Cliente autorizado**: usuario o equipo dentro de `allowed_ips`. Se asume
  confiable para enviar comandos, pero no para agotar recursos.
- **Cliente no autorizado**: cualquier origen fuera de la whitelist. No
  confiable.
- **Trabajo ejecutado**: código arbitrario enviado por un cliente autorizado.
  No se asume que sea benigno, pero sí que el cliente autorizado es de
  confianza para ejecutar en la cuenta del servicio.
- **Red**: LAN/VPN privada. No se contempla exposición directa a Internet.

## Fronteras de confianza
1. Cliente → daemon por TCP (`bind_ip:port`).
2. Daemon → proceso hijo mediante `fork`/`execvp`.
3. Daemon → sistema de ficheros (`config.json`, `data/`, `jobrunner.log`).
4. Proceso hijo → recursos del host y entorno heredado.

## Amenazas y mitigaciones

| # | Amenaza | Mitigación implementada | Riesgo residual |
|---|---------|-------------------------|-----------------|
| T1 | Acceso remoto no autorizado | `bind_ip` por defecto `127.0.0.1`; IP inválida aborta el arranque (no cae en `INADDR_ANY`); `allowed_ips` admite IP exacta o CIDR; rechazo registrado en bitácora | Sin autenticación por usuario; la whitelist depende de IP y de que la red sea privada |
| T2 | Inyección de comandos | No se usa shell: `execvp` recibe `argv`; petición delimitada por `\n` y campos por `\t` | Un tabulador dentro de un argumento rompe el parseo (L-004); comandos son confiables por diseño |
| T3 | Agotamiento de memoria/descriptores/clientes | Línea máxima 64 KB; comando ≤1024 bytes; ≤256 argumentos; `max_queue_size` con rechazo explícito; `RLIMIT_NOFILE=256`; backlog de 64 clientes | Sin rate limit por IP; daemon mono-hilo, un cliente lento puede retrasar a otros |
| T4 | Procesos huérfanos o zombies | `setsid` por trabajo; `PR_SET_PDEATHSIG=SIGKILL`; cancelación al grupo con SIGTERM y SIGKILL tras 3 s; reaping en el bucle | Si el daemon muere abruptamente, el `PDEATHSIG` cubre al hijo directo; descendientes que el trabajo cree después podrían sobrevivir |
| T5 | Corrupción de datos por caída | Escritura atómica `tmp + fsync + rename + fsync(dir)`; recuperación de `RUNNING` a `FAILED`; pruebas TC-007 y TC-022 | Sin copias de seguridad; escala de `jobs.json` limitada (~500 registros) |
| T6 | Fuga de secretos en bitácora | Los logs registran eventos, comandos y errores, sin credenciales del servicio | Si el cliente incluye secretos en argumentos, quedan en bitácora y en `jobs.json`; evitar secretos en comandos |
| T7 | Salida de trabajo maliciosa o enorme | Salida capturada en ficheros temporales por trabajo; no se ejecuta ni interpreta | No hay cuota de disco para la salida capturada |
| T8 | Escalada de privilegios | El servicio no requiere root ni setuid; los trabajos corren con los permisos del usuario que arranca el daemon | No hay sandbox: un cliente autorizado puede acceder a los ficheros de ese usuario |

## Mínimo privilegio
- **Sin root**: el daemon y los trabajos se ejecutan con el usuario que los
  lanza; no se usan `setuid`, capabilities ni puertos privilegiados.
- **Escucha mínima**: por defecto solo `127.0.0.1`; para uso remoto se debe
  elegir explícitamente una IP privada y una whitelist.
- **Separación de procesos**: cada trabajo vive en su propio grupo de
  procesos, aislado del daemon y de otros trabajos.
- **Presupuesto de recursos**: límites de línea, comando, argumentos, cola,
  clientes y descriptores.
- **Persistencia acotada**: el daemon solo escribe en `data_dir` y
  `log_file` configurados.

## Recomendaciones operativas
1. Ejecutar el daemon con un usuario dedicado sin privilegios.
2. Mantener `bind_ip` en loopback o en una interfaz de VPN/LAN privada.
3. Limitar `allowed_ips` a los equipos necesarios (IP exacta o CIDR).
4. No incluir secretos en los argumentos de los trabajos.
5. Supervisar el tamaño de `data/` y de los logs; `jobs.json` escala hasta
   ~500 registros según `known-issues.md`.
6. Revisar `jobrunner.log` y `HEALTH` (`recent_error=`) ante actividad
   anómala.

## Riesgos aceptados
- No hay autenticación de usuario final: la seguridad depende de la red
  privada y de `allowed_ips`.
- Los trabajos no están en sandbox: se confía en el cliente autorizado.
- La salida capturada y el historial persistido no tienen cuota ni
  retención automática.

## Trazabilidad
- RNF-12, RNF-13, RNF-15, RNF-16, RNF-29
- `src/daemon.cpp`, `src/ipc.cpp`, `src/job_runner.cpp`,
  `docs/technical-guide/known-issues.md`
