# ADR-0004: Protocolo de red y framing

## Estado
Aceptada (revisada: se alinea con la implementación real)

## Contexto
RF-18 exige un protocolo cliente-servidor remoto documentado; RF-19 exige
misma semántica local y remota; RF-21 exige framing, delimitación de
mensajes, control de errores y manejo de I/O parcial; RNF-14 soporte de
mensajes fragmentados; RNF-32 compatibilidad de versión.

La primera redacción de este ADR eligió framing por longitud + JSON-RPC,
pero la implementación, el cliente CLI y las pruebas se construyeron sobre
líneas `\n` con campos `\t`. Esta revisión decide explícitamente entre
implementar el diseño original o actualizar el ADR al protocolo real.

## Alternativas consideradas
| # | Alternativa | Pros | Contras | Riesgos |
|---|-------------|------|---------|---------|
| 1 | TCP + framing longitud-prefijo + payload JSON-RPC | Framing explícito, no depende de `\n`; versionable con campo `v`; JSON es auditable y universal. | Obliga a parser JSON y a reescribir cliente, daemon y pruebas; overhead de parseo en cada mensaje. | Migración grande con riesgo de regresión en los 12 casos de prueba actuales. |
| 2 | TCP + líneas `\n` + campos `\t` (elegida) | Implementación simple; legible y depurable con `nc`; cubre I/O parcial y fragmentación leyendo hasta `\n`; sin dependencias externas. | Un argumento con `\t` o `\n` rompe el formato; la versión viaja como prefijo textual. | Se mitiga con límite de línea de 64 KB, validación de límites, descarte de solicitudes incompletas y rechazo explícito de versiones no soportadas. |
| 3 | TCP + JSON delimitado por `\n` (NDJSON) | Trivial de parsear. | Se rompe si un string contiene `\n` sin escape; requiere disciplina de serialización. | Frágil ante clientes no conformes. |
| 4 | gRPC / Protobuf | Tipado fuerte, codegen. | Dependencia pesada (protoc, libs), overkill para el alcance. | Rompe RNF-01 (clon limpio). |
| 5 | Sockets Unix locales + TCP solo para remoto | Mejor rendimiento local. | Duplica caminos de código; RF-19 pide misma semántica. | Aumenta superficie de test. |

## Decisión
**Se adopta la alternativa 2: TCP con peticiones delimitadas por `\n` y
campos separados por `\t`.** Es el protocolo ya implementado en
`daemon.cpp`, `client.cpp` e `ipc.cpp` y cubierto por las pruebas; no se
implementará el framing por longitud ni el payload JSON-RPC del diseño
original.

Formato real:

    [vN\t]VERBO[\targ1[\targ2...]]\n

- Versión: prefijo opcional `vN\t`. El cliente envía siempre `v1`; los
  mensajes sin prefijo se aceptan como `v1` por compatibilidad. Cualquier
  otro `vN` numérico se rechaza con
  `ERR protocol: unsupported version ... (supported=1)`.
- Transporte: TCP IPv4 (`bind_ip`, `port`).
- Codificación: texto UTF-8; petición de una sola línea.
- Verbos: `PING`, `SUBMIT`, `STATUS`, `LIST`, `CANCEL`, `HEALTH`,
  `SHUTDOWN`.
- Respuesta: bloque de texto que empieza por `OK` o `ERR`; el daemon
  cierra la conexión tras responder.
- El daemon atiende una petición por conexión y cierra tras responder. Las
  solicitudes secuenciales (RNF-24) se envían en conexiones sucesivas; no
  se multiplexan varias peticiones en una misma conexión.
- `ipc::recv_line` lee hasta `\n` (o hasta el límite de 64 KB) y soporta
  mensajes fragmentados en varias escrituras TCP.
- Si la conexión se cierra antes de recibir `\n`, la solicitud parcial se
  descarta sin efecto y se registra en la bitácora.
- `SUBMIT` aplica límites de longitud de comando (1024 bytes) y número de
  argumentos (256).

## Consecuencias
* **Positivas:** Cumple RF-18, RF-19, RF-21 y RNF-14 con una
  implementación pequeña y sin dependencias; el formato es fácil de
  inspeccionar con herramientas de red. No hay migración ni regresión.
* **Negativas/Mitigaciones:** Tabuladores o saltos de línea dentro de un
  argumento rompen el parseo (limitación L-004 en `known-issues.md`). La
  compatibilidad de versión se cubre con el prefijo `vN`, rechazando de
  forma explícita las versiones distintas de `v1` (RNF-32). Al ser una
  petición por conexión, RNF-24 se cubre como solicitudes secuenciales, no
  multiplexadas.
* **Trazabilidad:** RF-18, RF-19, RF-21, RF-22, RF-23, RNF-14, RNF-24,
  RNF-32.
