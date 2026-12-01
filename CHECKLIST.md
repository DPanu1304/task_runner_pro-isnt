# CHECKLIST — Comparación requisitos vs. código

**Fecha:** 2026-12-01  
**Alcance:** 6 documentos `.md` de `requerimientos/`, código de `src/`, pruebas existentes y documentación de verificación.  
**Última ejecución:** `make -C src test` → `PASS=9 FAIL=0`  
**Evidencia:** `verif/results/20261201-004125/`

> **Advertencia:** el `PASS=9` solo cubre los 9 scripts existentes. El plan de verificación exige `TC-001` a `TC-024`; faltan 15 casos. Por tanto, el resultado actual **no demuestra cumplimiento completo** de los RF/RNF.

También se hicieron dos pruebas aisladas fuera de `src/`:

- Tras reiniciar el daemon, un trabajo nuevo reutiliza el ID 1 y sobrescribe el trabajo persistido con ID 1.
- Tras `kill -9` del daemon, un proceso hijo `sleep 60` sigue vivo como huérfano.

---

## 1. Lo que ya funciona correctamente

| Área / requisito | Estado | Evidencia |
|---|---|---|
| Construcción C++17 con `-Wall -Wextra -Werror` | Funciona | `make -C src`; build OK |
| Suite automatizada con un solo comando | Funciona | `make -C src test` |
| Ejecución Linux sin root y separación modular | Funciona | `src/*.cpp`, sin privilegios |
| RF-03: cola FIFO | Funciona en sesión normal | TC-002 |
| RF-04: ejecución en procesos separados | Funciona | `fork()` + `execvp()` en `job_runner.cpp`; TC-002/006 |
| RF-05: límite configurable de concurrencia | Funciona | TC-002 |
| RF-06: estados `QUEUED`, `RUNNING`, `SUCCEEDED`, `FAILED`, `CANCELED` | Funciona | `job.h`; TC-001/002/006/021 |
| RF-09: listado y filtro por estado | Funciona | TC-002 |
| RF-10: cancelar en cola y en ejecución | Funciona en el caso normal | TC-002/021 |
| RF-11: captura separada de stdout/stderr sin deadlock | Funciona | TC-006 |
| RF-17: ayuda del cliente y códigos de salida básicos | Funciona | TC-001/002 |
| RF-19: misma semántica local/remota | Funciona: el cliente usa TCP en ambos casos | TC-010 |
| RF-25: rechazo explícito con cola llena | Funciona | TC-016 |
| RF-30: escalamiento SIGTERM → 3 s → SIGKILL | Funciona en cancelación normal | TC-021 |
| Persistencia atómica básica (`tmp + fsync + rename + fsync(dir)`) | Implementada correctamente | `persistence.cpp`; TC-007 |
| Recuperación `RUNNING → FAILED` y reencolado de `QUEUED` | Funciona parcialmente | TC-007 |
| Flujo remoto TCP básico: submit/status/list/cancel/shutdown | Funciona en loopback | TC-010 |
| Configuración básica: `data_dir`, `max_workers`, `max_queue_size`, `max_timeout_sec`, `bind_ip`, `port` | Funciona | `config.cpp`, `config.h` |
| Bitácora básica con timestamp e ID | Funciona | `log.cpp`; `jobrunner.log` |
| Estructura de repositorio exigida | Existe en su mayoría | `docs/`, `verif/`, `project-management/`, `.github/ISSUE_TEMPLATE/` |
| ADRs, changelog, incidentes y registro de IA | Existen y cubren parte del estándar | 7 ADRs, CR-001, INC-001/002, `docs/ai-usage/` |
| Etiquetas/release | Existen | `v0.1.0`, `v0.2.0`, `v1.0.0` |

---

## 2. Lo que falla o está incompleto

### 2.1 Defectos críticos

#### 1. IDs duplicados y sobrescritura tras reiniciar — RF-01, RF-12, RF-13, RNF-31

`JobRegistry::next_id_` inicia en 0 y `load_state()` no lo restaura a partir de los jobs cargados:

- `src/job_registry.h:47`
- `src/job_registry.cpp:10`
- `src/persistence.cpp:157-201`

Prueba real:

```text
Antes del reinicio: job id=1 "echo old"
Después del reinicio: submit "echo new" -> OK id=1
status 1 -> muestra la salida de "new", no de "old"
```

Consecuencia: se viola la unicidad del ID y se sobrescribe historial persistido. TC-007 no detecta este caso.

#### 2. Persistencia incompleta — RF-07, RF-11, RF-12, RF-13, RNF-06, RNF-31

`save_state()` solo guarda:

- `id`
- `command`
- `state`
- `exit_code`
- `term_signal`
- `note`

Ver `src/persistence.cpp:112-117`.

No guarda:

- argumentos del comando (`args`);
- `received_at_ns`, `started_at_ns`, `finished_at_ns`;
- `pid`;
- stdout/stderr capturados;
- orden FIFO de la cola.

Además, la cola se reconstruye al cargar en el orden en que aparecen los objetos en un `unordered_map`, por lo que puede cambiar el orden FIFO tras reiniciar. TC-007 solo comprueba estados y `note`, no metadatos, salida ni orden.

#### 3. Semántica de solicitudes duplicadas no implementada — RF-27

El ADR-0006 define idempotencia temporal: si ya existe un trabajo activo con el mismo comando y argumentos, debe devolverse el mismo ID. El código no hace esa búsqueda:

- `src/daemon.cpp:87-126` crea siempre un trabajo nuevo.
- ADR documentado en `docs/decisions/0006-solicitudes-duplicadas.md`.

Prueba real:

```text
submit sleep 10 -> id=2
submit sleep 10 -> id=3
```

Consecuencia: RF-27 queda documentado en papel, pero no implementado. TC-018 no existe.

#### 4. Procesos huérfanos al morir o cerrar el daemon — RNF-25, RNF-30, RF-29, RNF-09

El daemon hace `fork()` sin `setsid()`, sin grupo de procesos propio y sin `PR_SET_PDEATHSIG`:

- `src/job_runner.cpp:72`
- `src/daemon.cpp:311-317`

Prueba real:

```text
submit sleep 60 -> pid=26290
kill -9 al daemon
ps -p 26290 -> el proceso sleep 60 sigue vivo, reparentado
```

Además, el cierre ordenado espera como máximo 30 × 100 ms = 3 s, justo el mismo umbral que usa el escalamiento a SIGKILL; puede salir antes de confirmar la muerte de hijos que ignoran SIGTERM.

#### 5. Validación y límites de red insuficientes — RNF-14, RNF-29, RF-21, RF-23, RNF-08

`ipc::recv_line()` lee byte a byte sin límite de tamaño:

- `src/ipc.cpp:65-83`

No hay:

- máximo de línea de 64 KB, aunque `docs/technical-guide/README.md` lo afirma;
- máximo de comando o número de argumentos en el daemon;
- límite de clientes concurrentes;
- límite de memoria, descriptores o cola de conexiones;
- registro en bitácora del rechazo por cola llena (`daemon.cpp:97-99` responde, pero no llama a `logger`).

Consecuencia: una línea arbitrariamente grande puede consumir memoria; RF-23 pide registrar los rechazos y no se cumple del todo.

#### 6. Whitelist limitada y prueba de denegación no válida — RF-20, RNF-12, RNF-13

- Solo compara IPs IPv4 exactas: `src/daemon.cpp:291-297`.
- No soporta CIDR/subredes, aunque RF-20 habla de “redes o direcciones” y RNF-13 de subredes privadas.
- `allowed_ips` vacío permite todo.
- Si `bind_ip` es inválida, `listen_tcp()` cae en `INADDR_ANY`, es decir, escucha en todas las interfaces: `src/ipc.cpp:95-100`. Esto es peligroso para RNF-12.
- TC-011 no demuestra realmente que la whitelist rechace un cliente: intenta conectar a `127.0.0.2`, pero el daemon está bindeado a `127.0.0.1`, así que falla por el bind, no necesariamente por la lista de IPs.

#### 7. Protocolo documentado distinto al implementado y sin versión — RF-18, RF-21, RNF-32, RNF-24

ADR-0004 decide:

> TCP + framing de longitud + payload JSON-RPC con campo `"v": 1`.

El código real usa:

> líneas separadas por `\n`, argumentos separados por `\t`, respuestas `OK`/`ERR`.

Ver `src/client.cpp:45-67` y `src/daemon.cpp:77-203`.

Consecuencias:

- RNF-32 no se cumple: no hay versión de protocolo ni rechazo explícito de mensajes incompatibles.
- La documentación técnica y el ADR contradicen el código.
- RNF-24 pide “múltiples solicitudes secuenciales”; el daemon atiende una petición por conexión. No está claro si eso satisface el requisito o no; falta decisión y prueba.

#### 8. Desconexiones, cancelaciones concurrentes y solicitudes duplicadas sin pruebas — RF-22, RF-26, RF-27, RF-28, RF-29

- No existe `TC-017` (cancelaciones concurrentes).
- No existe `TC-018` (duplicados).
- No existe `TC-019` (desconexión durante solicitud).
- No existe `TC-020` (terminación inesperada del hijo).
- Si el cliente se desconecta antes de enviar `\n`, `recv_line()` devuelve una solicitud parcial y el daemon puede procesarla igualmente. No hay semántica documentada de aceptada/rechazada/sin efecto.
- Aunque el daemon es mono-hilo y probablemente mantiene estados coherentes ante cancelaciones concurrentes, no hay prueba que lo demuestre.

#### 9. Salud y observabilidad incompletas — RF-14, RF-24, RNF-21, RNF-22

`HEALTH` solo devuelve `running`, `queued`, `max_workers` y `max_queue_size`:

- `src/daemon.cpp:187-195`

Falta:

- estado explícito del servicio (“activo”);
- errores recientes, que RF-24 exige;
- conteos por estado;
- último error o diagnóstico.

La bitácora no registra de forma sistemática:

- finalización de trabajos;
- cambios a `FAILED`/`SUCCEEDED`/`CANCELED` por reaping;
- señales inesperadas;
- rechazos por cola llena.

Sí registra submit, cancelación, timeout, acceso denegado y shutdown. RF-14/RNF-22 quedan parciales.

#### 10. Watchdog implementado pero sin prueba automatizada

`check_timeouts()` existe en `src/daemon.cpp:205-219` y `max_timeout_sec` se configura, pero no hay caso de prueba que demuestre el timeout ni su nota `timeout exceeded`.

#### 11. Requisitos de rendimiento, escala y seguridad sin evidencia

- RNF-05: no se mide “status < 1 s con 100 trabajos”.
- RNF-06: no se prueban 500 registros; además el bug de IDs y la persistencia incompleta comprometen la integridad de esos registros.
- RNF-09: no hay TC-008 de aislamiento de fallo.
- RNF-16: no encontré modelo de amenazas ni documento de mínimo privilegio.
- RNF-33: no hay TC-024 de estrés/liberación de recursos.
- RNF-26: no hay evidencia de operación entre dos equipos en LAN/VPN real; TC-010 usa loopback.

### 2.2 Requisitos funcionales con brecha

| RF | Estado | Qué falta |
|---|---|---|
| RF-01 | Parcial | ID único solo dentro de una sesión; se reutiliza tras reinicio |
| RF-02 | Parcial | Valida comando vacío/inexistente, pero no longitudes ni formato de red |
| RF-07 | Parcial | Tiempos existen en memoria, pero no se muestran en `status` ni se persisten |
| RF-08 | Parcial | `status` no muestra timestamps; salida solo disponible tras terminar |
| RF-10 | Parcial | Cancelación normal funciona; concurrencia y resultado exacto no están cubiertos |
| RF-12 | Parcial | Persiste solo estado mínimo, no resultados ni metadatos completos |
| RF-13 | Parcial | Recupera estados, pero rompe IDs y orden FIFO |
| RF-14 | Parcial | No registra finalización, errores de reaping ni rechazos |
| RF-15 | Parcial | Cierre normal funciona; no garantiza muerte de hijos que ignoran SIGTERM |
| RF-16 | Parcial | Configuración existe, pero el parser es frágil y el bind inválido cae en `INADDR_ANY` |
| RF-18 | Parcial | Flujo TCP funciona; protocolo documentado no coincide con el implementado |
| RF-20 | Parcial | Solo IPs exactas, sin CIDR; prueba de denegación no concluyente |
| RF-21 | Parcial | Maneja I/O parcial, pero no hay límite de trama ni versión |
| RF-22 | No probado | Desconexión durante solicitud sin semántica/prueba |
| RF-23 | Parcial | Rechaza cola llena, pero no otros límites y no registra el rechazo |
| RF-24 | Parcial | Health no incluye errores recientes |
| RF-26 | No probado | Sin TC-017 |
| RF-27 | Falta | ADR-0006 no implementado |
| RF-28 | Falta/No probado | Sin TC-019 ni comportamiento documentado |
| RF-29 | Parcial | Detecta señal y hace reaping, pero no siempre deja diagnóstico/nota ni prueba específica |
| RF-30 | Funciona con borde | TC-021 pasa; el cierre del daemon puede no completar el escalamiento |

### 2.3 Requisitos no funcionales con brecha

| RNF | Estado | Qué falta |
|---|---|---|
| RNF-05 | No verificado | Sin medición de latencia con 100 trabajos |
| RNF-06 | No verificado | Sin prueba de 500 registros; persistencia incompleta |
| RNF-08 | Parcial | Solicitudes inválidas no tumban el servicio; desconexión no probada |
| RNF-09 | Parcial | Sin TC-008; orfandad de hijos |
| RNF-12 | Parcial | Default es loopback, pero bind inválido cae en `INADDR_ANY` |
| RNF-13 | Parcial | Sin soporte CIDR; lista vacía permite todo |
| RNF-14 | No cumple | No valida longitudes/formato de todos los mensajes |
| RNF-15 | Parcial | Logs no muestran secretos, pero no hay análisis/evidencia formal |
| RNF-16 | No cumple | Falta modelo de amenazas y documento de mínimo privilegio |
| RNF-18 | Parcial | Documentación contradice código/ADRs |
| RNF-21 | Parcial | Mensajes correctos pero poco accionables en varios errores |
| RNF-24 | Parcial | Fragmentación de una línea OK; sin prueba real y una petición por conexión |
| RNF-25 | Parcial | Cierre no garantiza esperar/matar a todos los hijos |
| RNF-26 | No verificado | Solo loopback, no LAN/VPN real |
| RNF-27 | No verificado | Sin prueba de concurrencia |
| RNF-28 | Implementado, no probado | Falta TC-022 de interrupción durante persistencia |
| RNF-29 | Parcial | Solo backpressure de cola; sin límites de memoria/fds/clientes |
| RNF-30 | No cumple | Proceso huérfano confirmado tras `kill -9` |
| RNF-31 | Parcial | `RUNNING → FAILED` OK; IDs, orden y metadatos no |
| RNF-32 | No cumple | Sin versión de protocolo ni rechazo incompatible |
| RNF-33 | No verificado | Sin prueba de estrés/liberación de recursos |
| RNF-34 | Parcial | Hay ADRs, pero decisiones como duplicados no están implementadas/probadas |

### 2.4 Estándares de repositorio y verificación

- **Faltan casos de prueba exigidos:** `TC-003`, `TC-004`, `TC-005`, `TC-008`, `TC-009`, `TC-013`, `TC-014`, `TC-015`, `TC-017`, `TC-018`, `TC-019`, `TC-020`, `TC-022`, `TC-023`, `TC-024`.
- **Solo existen 6 documentos de caso** en `verif/test-cases/`, aunque hay 9 scripts.
- **La matriz de trazabilidad está sobredeclarada:** agrupa RNF-01..34 en bloques y los marca todos como ✅ sin evidencia individual. Además referencia el run-id `20261116-215124`, que no existe en `verif/results/`.
- **Documentación desactualizada/inconsistente:**
  - `README.md` sigue describiendo Hito 0 y socket Unix.
  - `project-management/milestones.md` marca Hitos 3–5 como pendientes.
  - ADR-0004 describe un protocolo que no es el implementado.
  - `docs/decisions/0006-solicitudes-duplicadas.md` tiene el título “ADR-0002” por error de numeración.
- **No hay configuración de formateo automático ni análisis estático** más allá de `-Werror`.
- **No hay workflow CI**; solo plantilla de issue.
- Lo positivo: existen ADRs (más de 5), tag `v1.0.0`, release notes, CR-001, incidentes y registro de IA con casos aceptado/modificado/rechazado.

---

## 3. Puntos pendientes en orden de prioridad

### Prioridad P0 — Integridad de datos e IDs (bloqueante)

- [x] Restaurar `next_id_` al cargar: `next_id_ = max(id)` de los jobs persistidos.
- [x] Persistir `args`, `received_at_ns`, `started_at_ns`, `finished_at_ns` y `pid`.
- [x] Persistir stdout/stderr capturados para que `status` conserve la salida tras reiniciar.
- [x] Persistir y restaurar el orden FIFO de los trabajos `QUEUED`.
- [x] Añadir regresión: reiniciar con IDs distintos de 1 y verificar que no se reutilizan ni se sobrescriben.
- [x] Añadir regresión: reiniciar y verificar que se conservan argumentos, timestamps y salida.
- [x] Corregir TC-007 para cubrir IDs, metadatos, salida y orden FIFO tras reinicio.

### Prioridad P1 — Semántica de solicitudes duplicadas

- [x] Implementar ADR-0006 o modificar formalmente el ADR si se decide otra semántica.
- [x] Comparar comando + argumentos en trabajos `QUEUED`/`RUNNING` y devolver el ID existente.
- [x] Documentar la respuesta y la semántica exacta de duplicados.
- [x] Añadir `TC-018` para solicitudes duplicadas.

### Prioridad P2 — Ciclo de vida de procesos y cierre

- [x] Crear un grupo de procesos por trabajo (`setsid`/`setpgid`).
- [x] Cancelar el grupo completo de procesos, no solo el PID del hijo directo.
- [x] Añadir `PR_SET_PDEATHSIG` o mecanismo equivalente para evitar huérfanos tras caída del daemon.
- [x] Extender el cierre ordenado hasta confirmar reaping o superar el deadline real de escalamiento.
- [x] Añadir `TC-020` para terminación inesperada del hijo.
- [x] Añadir prueba de no-orfandad después de `kill -9` del daemon.
- [ ] Verificar que el cierre no deja sockets, ficheros temporales ni procesos.

### Prioridad P3 — Endurecimiento de red y validación

- [ ] Imponer límite máximo de línea de red (por ejemplo, 64 KB).
- [ ] Imponer límite máximo de comando y de número de argumentos en el daemon.
- [ ] Imponer límite de clientes concurrentes y de descriptores abiertos.
- [ ] Rechazar mensajes malformados con error claro, operación, causa y acción sugerida.
- [ ] Registrar en bitácora los rechazos por límites, incluido `queue full`.
- [ ] Validar `bind_ip` y fallar el arranque si es inválida, en lugar de usar `INADDR_ANY`.
- [ ] Documentar explícitamente la limitación de `allowed_ips` a IPs exactas o implementar CIDR.
- [ ] Añadir soporte CIDR si se quiere cumplir RNF-13 para subredes privadas.
- [ ] Reescribir TC-011 para probar denegación real desde una IP no permitida.
- [ ] Añadir pruebas de verdad para mensajes fragmentados y desconexión (`TC-019`).

### Prioridad P4 — Protocolo y compatibilidad

- [ ] Decidir entre implementar ADR-0004 o actualizarlo para reflejar el protocolo real `\n` + `\t`.
- [ ] Añadir versión de protocolo y rechazo explícito de incompatibilidades (RNF-32).
- [ ] Aclarar y probar el soporte de múltiples solicitudes secuenciales (RNF-24).
- [ ] Actualizar `docs/technical-guide/README.md` y ADR-0004 para que coincidan con el código.
- [ ] Añadir `TC-023` de compatibilidad de protocolo.

### Prioridad P5 — Observabilidad, salud y errores

- [ ] Registrar finalización de trabajos y transiciones a `SUCCEEDED`/`FAILED`/`CANCELED`.
- [ ] Registrar señales inesperadas y errores de spawn/kill.
- [ ] Registrar rechazos por límites y desconexiones.
- [ ] Ampliar `HEALTH` con errores recientes y conteos por estado (RF-24).
- [ ] Mejorar mensajes de error con operación, causa y acción sugerida (RNF-21).
- [ ] Añadir prueba del watchdog `max_timeout_sec` y su nota `timeout exceeded`.

### Prioridad P6 — Verificación faltante

- [ ] Añadir `TC-003`: estados y tiempos.
- [ ] Añadir `TC-004`: consulta y listado.
- [ ] Añadir `TC-005`: cancelación en cola y ejecución.
- [ ] Añadir `TC-008`: aislamiento de fallo.
- [ ] Añadir `TC-009`: cierre controlado.
- [ ] Añadir `TC-013`: configuración y salud.
- [ ] Añadir `TC-014`: construcción desde clon limpio.
- [ ] Añadir `TC-015`: usabilidad documental.
- [ ] Añadir `TC-017`: cancelaciones concurrentes.
- [ ] Añadir `TC-019`: desconexión durante solicitud.
- [ ] Añadir `TC-022`: interrupción durante persistencia.
- [ ] Añadir `TC-024`: liberación de recursos bajo carga.
- [ ] Completar los documentos de caso que faltan en `verif/test-cases/`.

### Prioridad P7 — Trazabilidad y documentación

- [ ] Rehacer la matriz con una fila por RF y una por RNF.
- [ ] Usar evidencia actual y estado real PASS/FAIL en la matriz.
- [ ] Eliminar referencias a run-ids inexistentes.
- [ ] Medir RNF-05 con 100 trabajos.
- [ ] Medir RNF-06 con 500 registros.
- [ ] Añadir documento de modelo de amenazas y mínimo privilegio (RNF-16).
- [ ] Añadir prueba de estrés y liberación de memoria/procesos/ficheros/sockets (RNF-33).
- [ ] Actualizar `README.md` al estado real del producto.
- [ ] Actualizar `project-management/milestones.md`.
- [ ] Corregir la numeración de `docs/decisions/0006-solicitudes-duplicadas.md`.
- [ ] Añadir configuración de formateo automático.
- [ ] Evaluar análisis estático adicional.
- [ ] Añadir workflow CI o documentar formalmente su ausencia.
