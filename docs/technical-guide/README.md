# JobRunner — Guía técnica

## Compilación

    make -C src clean
    make -C src

Requisitos: g++ ≥ 9, Linux, sin privilegios de root. Compila sin
warnings con `-Wall -Wextra -Werror -std=c++17`.

## Ejecución de pruebas

    make -C src test

Ejecuta `verif/scripts/run_tests.sh`, que corre todos los
`verif/scripts/tc-*.sh` (actualmente 23 casos: TC-001, TC-002, TC-003, TC-004, TC-005,
TC-006, TC-007, TC-008, TC-009, TC-010, TC-011, TC-012, TC-013, TC-014,
TC-015, TC-016, TC-017, TC-019, TC-020, TC-021, TC-022, TC-023 y TC-024) y deja
evidencia en `verif/results/<run-id>/`.

## Configuración — `config.json`

{
  "max_workers": 3,
  "max_queue_size": 100,
  "max_timeout_sec": 300,
  "data_dir": "./data",
  "log_file": "jobrunner.log",
  "bind_ip": "127.0.0.1",
  "port": 8080,
  "allowed_ips": ["127.0.0.1", "192.168.1.0/24"]
}

- `bind_ip`: IP donde escucha el daemon (0.0.0.0 para todas las interfaces).
  Una IP inválida aborta el arranque con error; no se cae en `INADDR_ANY`.
- `port`: puerto TCP.
- `allowed_ips`: IPs IPv4 autorizadas, por coincidencia exacta o en
  notación CIDR (por ejemplo `192.168.1.0/24`). Si la lista está vacía,
  permite todo (útil para tests).

## Arquitectura

    CLIENTE ── TCP ──► DAEMON ── fork/execvp ──► hijo
                           │
                           ├─ Cola FIFO (deque<int>)
                           ├─ Persistencia (data/jobs.json)
                           ├─ Bitácora (jobrunner.log)
                           └─ Whitelist de IPs (allowed_ips)

## Protocolo TCP

- Una línea por petición, delimitador `\n`.
- Versión: prefijo opcional `v1\t`; el cliente lo envía siempre. Otras
  versiones numéricas se rechazan con `ERR protocol: unsupported version`.
- Verbo + argumentos separados por `\t`.
- Respuesta: bloque de texto que empieza por `OK` o `ERR`.
- Tamaño máximo de línea: 64 KB.
- `SUBMIT` limita el comando a 1024 bytes y los argumentos a 256.
- Una petición por conexión: las solicitudes secuenciales (RNF-24) se
  envían en conexiones sucesivas; no se multiplexan en una sola conexión.

## Solicitudes duplicadas (ADR-0006)

Antes de crear un trabajo, `SUBMIT` busca uno activo (`QUEUED` o `RUNNING`)
con el mismo `command` y exactamente los mismos `args` (mismo orden y
contenido, sin normalizar espacios ni rutas).

- Si existe, no se crea ni encola nada y se responde:
  `OK id=<id_existente> state=<QUEUED|RUNNING> duplicate=1`.
- Si el trabajo idéntico ya terminó (`SUCCEEDED`, `FAILED`, `CANCELED`), se
  trata como nuevo: recibe otro ID y entra en la cola.
- Los duplicados no consumen un slot, por lo que no les afecta el rechazo
  por cola llena.
- El daemon es mono-hilo: la búsqueda y el alta son atómicas respecto a
  otras solicitudes.

## Persistencia atómica

1. Escribe en `data/jobs.json.tmp`.
2. `fsync(fd)`.
3. `rename(tmp, final)` (operación atómica POSIX).
4. `fsync(dir)`.

Al arrancar, los `RUNNING` huérfanos pasan a `FAILED` con
`note="interrupted by restart"`.

## Logs

Formato: `[YYYY-MM-DD HH:MM:SS.mmm] [LEVEL] [job=N] mensaje`.
Niveles: INFO, WARN, ERROR. Se abre en modo append.

## Cancelación

- `QUEUED`: pasa a `CANCELED` sin señal.
- `RUNNING`: SIGTERM al grupo de procesos del trabajo y, tras 3 s,
  SIGKILL al grupo (escalamiento).

## Watchdog (Timeout automático)

Si un trabajo excede `max_timeout_sec` (default 300s), el daemon lo
cancela automáticamente (SIGTERM y escalamiento a SIGKILL) y lo marca
como `CANCELED` con nota `timeout exceeded`. Desactivado con
`max_timeout_sec: 0`.

## Variables de entorno

- `JOBRUNNER_HOST`: IP/host del daemon (default 127.0.0.1).
- `JOBRUNNER_PORT`: puerto del daemon (default 8080).
- `JOBRUNNER_SOCKET`: ruta del socket Unix (solo modo legacy).

## Seguridad

Modelo de amenazas, supuestos de confianza y mínimo privilegio:
`docs/technical-guide/threat-model.md`.

## Análisis estático

Evaluación de herramientas adicionales y decisión de gate:
`docs/technical-guide/static-analysis.md`.

## Ver Known Issues

Ver `docs/technical-guide/known-issues.md`.
