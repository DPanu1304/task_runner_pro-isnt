# Matriz de Trazabilidad — JobRunner v1.0.0

Cada fila asocia un requisito con sus casos de prueba, evidencia y estado.
Leyenda: ✅ verificado · 🟡 parcial · ⏳ pendiente de evidencia.

## Requisitos Funcionales

| RF    | Descripción breve                                      | TC(s)                  | Evidencia                              | Estado |
|-------|--------------------------------------------------------|------------------------|----------------------------------------|--------|
| RF-01 | Aceptar comando+args y devolver ID único               | TC-001, TC-002, TC-007 | `<run-id>/tc-001.log`, `tc-007.log`     | ✅     |
| RF-02 | Validar solicitudes y rechazar vacías/malformadas      | TC-001, TC-013, TC-019 | `<run-id>/tc-001.log`, `tc-019.log`     | ✅     |
| RF-03 | Mantener cola FIFO cuando no hay capacidad             | TC-002, TC-004, TC-007 | `<run-id>/tc-002.log`, `tc-004.log`     | ✅     |
| RF-04 | Ejecutar trabajos en procesos separados                | TC-002, TC-006, TC-008 | `<run-id>/tc-002.log`, `tc-008.log`     | ✅     |
| RF-05 | Límite configurable de trabajos simultáneos            | TC-002, TC-013         | `<run-id>/tc-002.log`, `tc-013.log`     | ✅     |
| RF-06 | Estados QUEUED/RUNNING/SUCCEEDED/FAILED/CANCELED       | TC-001, TC-003, TC-004 | `<run-id>/tc-003.log`, `tc-004.log`     | ✅     |
| RF-07 | Registrar tiempos de recepción, inicio y fin           | TC-003, TC-004, TC-007 | `<run-id>/tc-003.log`, `tc-007.log`     | ✅     |
| RF-08 | Consultar estado y metadatos por ID                    | TC-003, TC-004, TC-010 | `<run-id>/tc-004.log`, `tc-010.log`     | ✅     |
| RF-09 | Listar trabajos con filtros por estado                 | TC-004, TC-010         | `<run-id>/tc-004.log`, `tc-010.log`     | ✅     |
| RF-10 | Cancelar trabajos en cola y en ejecución               | TC-005, TC-021         | `<run-id>/tc-005.log`, `tc-021.log`     | ✅     |
| RF-11 | Capturar stdout/stderr por separado sin deadlock       | TC-006, TC-012         | `<run-id>/tc-006.log`, `tc-012.log`     | ✅     |
| RF-12 | Persistir metadatos y resultados mínimos               | TC-007, TC-022         | `<run-id>/tc-007.log`, `tc-022.log`     | ✅     |
| RF-13 | Recuperar historial y marcar interrumpidos al arrancar | TC-007, TC-022         | `<run-id>/tc-007.log`, `tc-022.log`     | ✅     |
| RF-14 | Bitácora de eventos y errores con timestamp e ID       | TC-009, TC-020, TC-024 | `<run-id>/tc-009.log`, `tc-020.log`     | ✅     |
| RF-15 | Arranque y parada controlados sin aceptar tras cierre  | TC-009                 | `<run-id>/tc-009.log`                   | ✅     |
| RF-16 | Configuración de datos, límites y red                  | TC-013                 | `<run-id>/tc-013.log`                   | ✅     |
| RF-17 | Ayuda de uso y códigos de salida del cliente           | TC-001, TC-002, TC-015 | `<run-id>/tc-001.log`, `tc-015.log`     | ✅     |
| RF-18 | Cliente remoto submit/status/list/cancel               | TC-010, TC-011, TC-023 | `<run-id>/tc-010.log`, `tc-023.log`     | ✅     |
| RF-19 | Misma semántica local y remota                         | TC-010                 | `<run-id>/tc-010.log`                   | ✅     |
| RF-20 | Whitelist configurable de IPs/subredes                 | TC-011, TC-013         | `<run-id>/tc-011.log`, `tc-013.log`     | ✅     |
| RF-21 | Delimitar mensajes, errores y tolerar I/O parcial      | TC-012, TC-019, TC-023 | `<run-id>/tc-012.log`, `tc-019.log`     | ✅     |
| RF-22 | Tolerar desconexiones sin terminar el servicio         | TC-019                 | `<run-id>/tc-019.log`                   | ✅     |
| RF-23 | Rechazar solicitudes fuera de límites y registrarlo    | TC-013, TC-016, TC-024 | `<run-id>/tc-013.log`, `tc-016.log`     | ✅     |
| RF-24 | Resumen de salud con estado y errores recientes        | TC-013                 | `<run-id>/tc-013.log`                   | ✅     |
| RF-25 | Rechazo explícito al llenarse la cola                  | TC-016                 | `<run-id>/tc-016.log`                   | ✅     |
| RF-26 | Cancelaciones concurrentes coherentes                  | TC-017                 | `<run-id>/tc-017.log`                   | ✅     |
| RF-27 | Duplicados sin estados contradictorios                 | TC-002 (escenario TC-018) | `<run-id>/tc-002.log`                | ✅     |
| RF-28 | Desconexión durante una solicitud con semántica clara  | TC-019                 | `<run-id>/tc-019.log`                   | ✅     |
| RF-29 | Detectar terminación inesperada del hijo               | TC-008, TC-020         | `<run-id>/tc-008.log`, `tc-020.log`     | ✅     |
| RF-30 | Escalar SIGTERM → SIGKILL cuando no termina            | TC-005, TC-021         | `<run-id>/tc-005.log`, `tc-021.log`     | ✅     |

## Requisitos No Funcionales

| RNF     | Descripción breve                                        | TC(s)/Evidencia                          | Estado |
|---------|----------------------------------------------------------|------------------------------------------|--------|
| RNF-01  | Compilar y ejecutar en Linux                             | TC-014: `<run-id>/tc-014.log`            | ✅     |
| RNF-02  | Construcción reproducible desde clon limpio              | TC-014: `<run-id>/tc-014.log`            | ✅     |
| RNF-03  | Operación sin privilegios de root                        | TC-014 (build/run sin root)              | ✅     |
| RNF-04  | Mantener al menos 3 trabajos con límite 3                | TC-002, TC-013                           | ✅     |
| RNF-05  | Status < 1 s con 100 trabajos                            | Pendiente de medición                    | ⏳     |
| RNF-06  | Soportar al menos 500 registros sin pérdida              | Pendiente de prueba de escala            | ⏳     |
| RNF-07  | No lanzar más procesos que el límite de concurrencia     | TC-002, TC-013                           | ✅     |
| RNF-08  | Solicitud inválida o desconexión no tumba el servicio    | TC-008, TC-019                           | ✅     |
| RNF-09  | Fallo de un trabajo no afecta a otros                    | TC-008, TC-020                           | ✅     |
| RNF-10  | No reportar RUNNING tras reinicio sin proceso            | TC-007, TC-022                           | ✅     |
| RNF-11  | Evitar persistencia parcial/inutilizable                 | TC-007, TC-022                           | ✅     |
| RNF-12  | No escuchar en interfaces públicas por defecto           | TC-011, TC-013                           | ✅     |
| RNF-13  | Restringir acceso a localhost/subredes privadas          | TC-011                                   | ✅     |
| RNF-14  | Validar longitudes y formato de todos los mensajes       | TC-012, TC-019 (parcial)                 | 🟡     |
| RNF-15  | Logs sin secretos ni contenido sensible                  | Revisión de `jobrunner.log` (parcial)    | 🟡     |
| RNF-16  | Mínimo privilegio y modelo de amenazas documentado       | Pendiente de documento                   | ⏳     |
| RNF-17  | Código modular por responsabilidades                     | TC-015, `src/*.cpp`                      | ✅     |
| RNF-18  | Documentar interfaces y decisiones relevantes            | TC-015, `docs/decisions/`                | ✅     |
| RNF-19  | Compilar sin advertencias nuevas con `-Werror`           | TC-014, `build.log`                      | ✅     |
| RNF-20  | Pruebas automatizadas con un único comando               | TC-015, `make -C src test`               | ✅     |
| RNF-21  | Errores con operación, causa y acción                    | TC-004, TC-005, TC-013                   | ✅     |
| RNF-22  | Bitácora correlacionable con cada trabajo                | TC-009, TC-020 (parcial)                 | 🟡     |
| RNF-23  | Guía de usuario para instalar/iniciar/enviar/consultar   | TC-015                                   | ✅     |
| RNF-24  | Mensajes fragmentados y solicitudes secuenciales         | TC-019                                   | ✅     |
| RNF-25  | Liberar sockets y procesos hijos al cerrar               | TC-009                                   | ✅     |
| RNF-26  | Demostración remota en LAN/VPN real                      | No verificada (solo loopback)            | ⏳     |
| RNF-27  | Transiciones consistentes ante concurrencia              | TC-017                                   | ✅     |
| RNF-28  | Persistencia atómica o recuperable                       | TC-022                                   | ✅     |
| RNF-29  | Backpressure/rechazo por cola, memoria, FDs o clientes   | TC-013, TC-016, TC-024                   | ✅     |
| RNF-30  | Sin procesos huérfanos tras cierre o falla               | TC-007, TC-009, TC-020                   | ✅     |
| RNF-31  | Recuperación distingue pendientes/terminados/interrumpidos | TC-007, TC-022                         | ✅     |
| RNF-32  | Versión de protocolo y rechazo de incompatibles          | TC-023                                   | ✅     |
| RNF-33  | Pruebas de estrés y liberación de recursos               | TC-024                                   | ✅     |
| RNF-34  | Decisiones con análisis de riesgo y prueba asociada      | ADRs + TC-015 (parcial)                  | 🟡     |
