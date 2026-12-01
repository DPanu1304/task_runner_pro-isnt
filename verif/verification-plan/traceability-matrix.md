# Matriz de Trazabilidad — JobRunner v1.0.0

Cada fila asocia un requisito con sus casos de prueba, evidencia y estado.
Leyenda: PASS verificado · PARCIAL cobertura parcial · PENDIENTE sin evidencia.

## Requisitos Funcionales

| RF    | Descripción breve                                      | TC(s)                  | Evidencia                              | Estado |
|-------|--------------------------------------------------------|------------------------|----------------------------------------|--------|
| RF-01 | Aceptar comando+args y devolver ID único               | TC-001, TC-002, TC-007 | `verif/results/20261201-032253/tc-001.log`, `verif/results/20261201-032253/tc-007.log`     | PASS     |
| RF-02 | Validar solicitudes y rechazar vacías/malformadas      | TC-001, TC-013, TC-019 | `verif/results/20261201-032253/tc-001.log`, `verif/results/20261201-032253/tc-019.log`     | PASS     |
| RF-03 | Mantener cola FIFO cuando no hay capacidad             | TC-002, TC-004, TC-007 | `verif/results/20261201-032253/tc-002.log`, `verif/results/20261201-032253/tc-004.log`     | PASS     |
| RF-04 | Ejecutar trabajos en procesos separados                | TC-002, TC-006, TC-008 | `verif/results/20261201-032253/tc-002.log`, `verif/results/20261201-032253/tc-008.log`     | PASS     |
| RF-05 | Límite configurable de trabajos simultáneos            | TC-002, TC-013         | `verif/results/20261201-032253/tc-002.log`, `verif/results/20261201-032253/tc-013.log`     | PASS     |
| RF-06 | Estados QUEUED/RUNNING/SUCCEEDED/FAILED/CANCELED       | TC-001, TC-003, TC-004 | `verif/results/20261201-032253/tc-003.log`, `verif/results/20261201-032253/tc-004.log`     | PASS     |
| RF-07 | Registrar tiempos de recepción, inicio y fin           | TC-003, TC-004, TC-007 | `verif/results/20261201-032253/tc-003.log`, `verif/results/20261201-032253/tc-007.log`     | PASS     |
| RF-08 | Consultar estado y metadatos por ID                    | TC-003, TC-004, TC-010 | `verif/results/20261201-032253/tc-004.log`, `verif/results/20261201-032253/tc-010.log`     | PASS     |
| RF-09 | Listar trabajos con filtros por estado                 | TC-004, TC-010         | `verif/results/20261201-032253/tc-004.log`, `verif/results/20261201-032253/tc-010.log`     | PASS     |
| RF-10 | Cancelar trabajos en cola y en ejecución               | TC-005, TC-021         | `verif/results/20261201-032253/tc-005.log`, `verif/results/20261201-032253/tc-021.log`     | PASS     |
| RF-11 | Capturar stdout/stderr por separado sin deadlock       | TC-006, TC-012         | `verif/results/20261201-032253/tc-006.log`, `verif/results/20261201-032253/tc-012.log`     | PASS     |
| RF-12 | Persistir metadatos y resultados mínimos               | TC-007, TC-022         | `verif/results/20261201-032253/tc-007.log`, `verif/results/20261201-032253/tc-022.log`     | PASS     |
| RF-13 | Recuperar historial y marcar interrumpidos al arrancar | TC-007, TC-022         | `verif/results/20261201-032253/tc-007.log`, `verif/results/20261201-032253/tc-022.log`     | PASS     |
| RF-14 | Bitácora de eventos y errores con timestamp e ID       | TC-009, TC-020, TC-024 | `verif/results/20261201-032253/tc-009.log`, `verif/results/20261201-032253/tc-020.log`     | PASS     |
| RF-15 | Arranque y parada controlados sin aceptar tras cierre  | TC-009                 | `verif/results/20261201-032253/tc-009.log`                   | PASS     |
| RF-16 | Configuración de datos, límites y red                  | TC-013                 | `verif/results/20261201-032253/tc-013.log`                   | PASS     |
| RF-17 | Ayuda de uso y códigos de salida del cliente           | TC-001, TC-002, TC-015 | `verif/results/20261201-032253/tc-001.log`, `verif/results/20261201-032253/tc-015.log`     | PASS     |
| RF-18 | Cliente remoto submit/status/list/cancel               | TC-010, TC-011, TC-023 | `verif/results/20261201-032253/tc-010.log`, `verif/results/20261201-032253/tc-023.log`     | PASS     |
| RF-19 | Misma semántica local y remota                         | TC-010                 | `verif/results/20261201-032253/tc-010.log`                   | PASS     |
| RF-20 | Whitelist configurable de IPs/subredes                 | TC-011, TC-013         | `verif/results/20261201-032253/tc-011.log`, `verif/results/20261201-032253/tc-013.log`     | PASS     |
| RF-21 | Delimitar mensajes, errores y tolerar I/O parcial      | TC-012, TC-019, TC-023 | `verif/results/20261201-032253/tc-012.log`, `verif/results/20261201-032253/tc-019.log`     | PASS     |
| RF-22 | Tolerar desconexiones sin terminar el servicio         | TC-019                 | `verif/results/20261201-032253/tc-019.log`                   | PASS     |
| RF-23 | Rechazar solicitudes fuera de límites y registrarlo    | TC-013, TC-016, TC-024 | `verif/results/20261201-032253/tc-013.log`, `verif/results/20261201-032253/tc-016.log`     | PASS     |
| RF-24 | Resumen de salud con estado y errores recientes        | TC-013                 | `verif/results/20261201-032253/tc-013.log`                   | PASS     |
| RF-25 | Rechazo explícito al llenarse la cola                  | TC-016                 | `verif/results/20261201-032253/tc-016.log`                   | PASS     |
| RF-26 | Cancelaciones concurrentes coherentes                  | TC-017                 | `verif/results/20261201-032253/tc-017.log`                   | PASS     |
| RF-27 | Duplicados sin estados contradictorios                 | TC-002 (escenario TC-018) | `verif/results/20261201-032253/tc-002.log`                | PASS     |
| RF-28 | Desconexión durante una solicitud con semántica clara  | TC-019                 | `verif/results/20261201-032253/tc-019.log`                   | PASS     |
| RF-29 | Detectar terminación inesperada del hijo               | TC-008, TC-020         | `verif/results/20261201-032253/tc-008.log`, `verif/results/20261201-032253/tc-020.log`     | PASS     |
| RF-30 | Escalar SIGTERM → SIGKILL cuando no termina            | TC-005, TC-021         | `verif/results/20261201-032253/tc-005.log`, `verif/results/20261201-032253/tc-021.log`     | PASS     |

## Requisitos No Funcionales

| RNF     | Descripción breve                                        | TC(s)/Evidencia                          | Estado |
|---------|----------------------------------------------------------|------------------------------------------|--------|
| RNF-01  | Compilar y ejecutar en Linux                             | TC-014: `verif/results/20261201-032253/tc-014.log`            | PASS     |
| RNF-02  | Construcción reproducible desde clon limpio              | TC-014: `verif/results/20261201-032253/tc-014.log`            | PASS     |
| RNF-03  | Operación sin privilegios de root                        | verif/results/20261201-032253/tc-014.log (build/run sin root)              | PASS     |
| RNF-04  | Mantener al menos 3 trabajos con límite 3                | verif/results/20261201-032253/tc-002.log, verif/results/20261201-032253/tc-013.log                           | PASS     |
| RNF-05  | Status < 1 s con 100 trabajos                            | Pendiente de medición                    | PENDIENTE     |
| RNF-06  | Soportar al menos 500 registros sin pérdida              | Pendiente de prueba de escala            | PENDIENTE     |
| RNF-07  | No lanzar más procesos que el límite de concurrencia     | verif/results/20261201-032253/tc-002.log, verif/results/20261201-032253/tc-013.log                           | PASS     |
| RNF-08  | Solicitud inválida o desconexión no tumba el servicio    | verif/results/20261201-032253/tc-008.log, verif/results/20261201-032253/tc-019.log                           | PASS     |
| RNF-09  | Fallo de un trabajo no afecta a otros                    | verif/results/20261201-032253/tc-008.log, verif/results/20261201-032253/tc-020.log                           | PASS     |
| RNF-10  | No reportar RUNNING tras reinicio sin proceso            | verif/results/20261201-032253/tc-007.log, verif/results/20261201-032253/tc-022.log                           | PASS     |
| RNF-11  | Evitar persistencia parcial/inutilizable                 | verif/results/20261201-032253/tc-007.log, verif/results/20261201-032253/tc-022.log                           | PASS     |
| RNF-12  | No escuchar en interfaces públicas por defecto           | verif/results/20261201-032253/tc-011.log, verif/results/20261201-032253/tc-013.log                           | PASS     |
| RNF-13  | Restringir acceso a localhost/subredes privadas          | verif/results/20261201-032253/tc-011.log                                   | PASS     |
| RNF-14  | Validar longitudes y formato de todos los mensajes       | verif/results/20261201-032253/tc-012.log, verif/results/20261201-032253/tc-019.log (parcial)                 | PARCIAL     |
| RNF-15  | Logs sin secretos ni contenido sensible                  | Revisión de `jobrunner.log` (parcial)    | PARCIAL     |
| RNF-16  | Mínimo privilegio y modelo de amenazas documentado       | Pendiente de documento                   | PENDIENTE     |
| RNF-17  | Código modular por responsabilidades                     | verif/results/20261201-032253/tc-015.log, `src/*.cpp`                      | PASS     |
| RNF-18  | Documentar interfaces y decisiones relevantes            | verif/results/20261201-032253/tc-015.log, `docs/decisions/`                | PASS     |
| RNF-19  | Compilar sin advertencias nuevas con `-Werror`           | verif/results/20261201-032253/tc-014.log, `verif/results/20261201-032253/build.log`                      | PASS     |
| RNF-20  | Pruebas automatizadas con un único comando               | verif/results/20261201-032253/tc-015.log, `make -C src test`               | PASS     |
| RNF-21  | Errores con operación, causa y acción                    | verif/results/20261201-032253/tc-004.log, verif/results/20261201-032253/tc-005.log, verif/results/20261201-032253/tc-013.log                   | PASS     |
| RNF-22  | Bitácora correlacionable con cada trabajo                | verif/results/20261201-032253/tc-009.log, verif/results/20261201-032253/tc-020.log (parcial)                 | PARCIAL     |
| RNF-23  | Guía de usuario para instalar/iniciar/enviar/consultar   | verif/results/20261201-032253/tc-015.log                                   | PASS     |
| RNF-24  | Mensajes fragmentados y solicitudes secuenciales         | verif/results/20261201-032253/tc-019.log                                   | PASS     |
| RNF-25  | Liberar sockets y procesos hijos al cerrar               | verif/results/20261201-032253/tc-009.log                                   | PASS     |
| RNF-26  | Demostración remota en LAN/VPN real                      | No verificada (solo loopback)            | PENDIENTE     |
| RNF-27  | Transiciones consistentes ante concurrencia              | verif/results/20261201-032253/tc-017.log                                   | PASS     |
| RNF-28  | Persistencia atómica o recuperable                       | verif/results/20261201-032253/tc-022.log                                   | PASS     |
| RNF-29  | Backpressure/rechazo por cola, memoria, FDs o clientes   | verif/results/20261201-032253/tc-013.log, verif/results/20261201-032253/tc-016.log, verif/results/20261201-032253/tc-024.log                   | PASS     |
| RNF-30  | Sin procesos huérfanos tras cierre o falla               | verif/results/20261201-032253/tc-007.log, verif/results/20261201-032253/tc-009.log, verif/results/20261201-032253/tc-020.log                   | PASS     |
| RNF-31  | Recuperación distingue pendientes/terminados/interrumpidos | verif/results/20261201-032253/tc-007.log, verif/results/20261201-032253/tc-022.log                         | PASS     |
| RNF-32  | Versión de protocolo y rechazo de incompatibles          | verif/results/20261201-032253/tc-023.log                                   | PASS     |
| RNF-33  | Pruebas de estrés y liberación de recursos               | verif/results/20261201-032253/tc-024.log                                   | PASS     |
| RNF-34  | Decisiones con análisis de riesgo y prueba asociada      | ADRs + verif/results/20261201-032253/tc-015.log (parcial)                  | PARCIAL     |
