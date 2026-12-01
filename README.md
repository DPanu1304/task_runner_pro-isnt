# JobRunner

Servicio ligero para Linux que acepta, ejecuta y supervisa trabajos en
segundo plano. Ofrece cola FIFO, ejecución en procesos separados, captura de
stdout/stderr, cancelación con escalamiento, persistencia atómica y acceso
remoto por TCP en red privada.

## Estado

- Versión: **v1.0.0** (Hito Final).
- Protocolo: TCP, peticiones de una línea (`\n`) con campos separados por
  tabulador (`\t`), versión `v1`.
- Suite automatizada: **23 casos**, `PASS=23 FAIL=0` con `make -C src test`.
- Limitaciones vigentes en `docs/technical-guide/known-issues.md`.

## Stack

- C++17 con `g++ ≥ 9`.
- Linux/POSIX, sin privilegios de root.
- Compilación con `-Wall -Wextra -Werror -std=c++17`.
- Pruebas de aceptación en Bash.

## Compilación

    make -C src clean
    make -C src

Genera el binario `src/server`.

Formateo automático (requiere `clang-format`):

    make -C src format

La configuración está en `.clang-format` y `.editorconfig`.

## Configuración — `config.json`

El daemon resuelve `config.json` relativo al directorio de trabajo. Los
clientes también lo leen (y lo crean con valores por defecto) salvo que se
definan `JOBRUNNER_HOST` y `JOBRUNNER_PORT`.

    {
      "max_workers": 3,
      "max_queue_size": 100,
      "max_timeout_sec": 300,
      "data_dir": "./data",
      "log_file": "jobrunner.log",
      "bind_ip": "127.0.0.1",
      "port": 8080,
      "allowed_ips": ["127.0.0.1"]
    }

- `max_workers`: máximo de trabajos en ejecución simultánea.
- `max_queue_size`: capacidad de la cola; al llenarse se rechaza con error.
- `max_timeout_sec`: watchdog; `0` lo desactiva.
- `data_dir`: directorio de `jobs.json`.
- `log_file`: bitácora de eventos.
- `bind_ip`: interfaz de escucha; una IP inválida aborta el arranque.
- `port`: puerto TCP.
- `allowed_ips`: IPs IPv4 por coincidencia exacta o CIDR (por ejemplo
  `192.168.1.0/24`). Lista vacía permite todo (útil para pruebas).

El parser es lineal: una clave por línea, sin JSON anidado.

## Uso

### Arrancar el servicio

    ./src/server daemon

Escucha por defecto en `127.0.0.1:8080`. Para uso remoto en una LAN/VPN,
ajusta `bind_ip` y `allowed_ips`.

### Enviar y gestionar trabajos

    ./src/server submit echo hola
    ./src/server submit sleep 30
    ./src/server status 1
    ./src/server list
    ./src/server list RUNNING
    ./src/server cancel 2
    ./src/server health
    ./src/server shutdown
    ./src/server help

Variables de entorno del cliente:

- `JOBRUNNER_HOST` (default `127.0.0.1`).
- `JOBRUNNER_PORT` (default `8080`).

### Modo legacy (un trabajo síncrono)

    ./src/server echo hola

### Estados

`QUEUED`, `RUNNING`, `SUCCEEDED`, `FAILED`, `CANCELED`.

### Persistencia y recuperación

El estado se guarda de forma atómica en `data/jobs.json`. Tras un reinicio,
los trabajos que estaban `RUNNING` pasan a `FAILED` con nota
`interrupted by restart`; los `QUEUED` se conservan.

## Protocolo TCP

- Una petición por conexión; el daemon cierra tras responder.
- Línea terminada en `\n`, campos separados por `\t`.
- Prefijo de versión opcional `v1\t`; el cliente lo envía siempre. Otras
  versiones numéricas se rechazan con `ERR protocol`.
- Límite de línea: 64 KB. `SUBMIT` limita comando a 1024 bytes y argumentos a
  256. Una petición incompleta sin `\n` se descarta sin efecto.
- Verbos: `PING`, `SUBMIT`, `STATUS`, `LIST`, `CANCEL`, `HEALTH`,
  `SHUTDOWN`.

## Pruebas

    make -C src test

Ejecuta todos los `verif/scripts/tc-*.sh` (actualmente 23 casos) y deja
evidencia en `verif/results/<run-id>/`. Las pruebas son destructivas: usan
puertos aleatorios, `config.json`, `data-test-*` y matan daemons `server`.
Ejecútalas en serie, no junto a un daemon que te importe.

CI: `.github/workflows/ci.yml` compila y ejecuta la suite en GitHub Actions.

## Estructura del repositorio

- `src/` — Código fuente C++17.
- `docs/` — Guía técnica, guía de usuario, ADRs, incidentes y uso de IA.
- `verif/` — Plan de verificación, casos, scripts y evidencias.
- `project-management/` — Hitos, backlog y seguimiento.
- `config/` — Ejemplo de configuración (referencia, no usado directamente).

## Documentación

- `docs/technical-guide/README.md` — arquitectura, configuración y protocolo.
- `docs/technical-guide/known-issues.md` — limitaciones conocidas.
- `docs/technical-guide/threat-model.md` — modelo de amenazas y mínimo
  privilegio.
- `docs/technical-guide/static-analysis.md` — evaluación de análisis estático.
- `docs/user-guide/README.md` — uso paso a paso.
- `docs/decisions/` — ADRs.
- `verif/verification-plan/traceability-matrix.md` — trazabilidad RF/RNF.
- `CHECKLIST.md` — comparación requisitos vs. código y pendientes.

## Limitaciones conocidas

- Sin autenticación de usuario: la seguridad depende de `allowed_ips` y de
  usar una red privada/VPN.
- Un tabulador dentro de un argumento rompe el encoding del protocolo.
- `jobs.json` se reescribe completo en cada cambio; escala cómodamente hasta
  ~500 registros.
- Tras `kill -9` el puerto puede quedar en `TIME_WAIT` durante ~60 s.
- Una petición por conexión; las solicitudes secuenciales usan conexiones
  sucesivas.
- Los trabajos no están en sandbox: corren con los permisos del usuario del
  daemon.
