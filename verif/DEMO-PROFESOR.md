# Demostración rápida de casos de error

Preparación (una vez):

```bash
make -C src
```

Demostración automática de zombie y cola llena:

```bash
bash verif/scripts/demo-casos-error.sh "$PWD"
```

| Caso de error | Comando | Qué se ve |
|---|---|---|
| Cola llena | `bash verif/scripts/tc-016.sh "$PWD"` | 1 RUNNING + 2 QUEUED; el 4º submit devuelve `ERR queue full (max_queue_size=2, running=1, queued=2)`. |
| Proceso zombie | `bash verif/scripts/tc-025.sh "$PWD"` | Se crea un hijo en estado `Z`; al cancelar el job desaparece y no quedan zombies. |
| Nietos huérfanos | `bash verif/scripts/tc-028.sh "$PWD"` | El daemon adopta y reapea al nieto huérfano de un trabajo. |
| Salida ilimitada | `bash verif/scripts/tc-027.sh "$PWD"` | Un job que imprime 5000 bytes guarda solo 1024 y anota `output truncated`. |
| `jobs.json` corrupto | `bash verif/scripts/tc-026.sh "$PWD"` | El estado inválido se aparta como `jobs.json.corrupt` y el daemon arranca limpio. |
| Config fuera de rango | `bash verif/scripts/tc-029.sh "$PWD"` | `max_workers=0` y `max_queue_size=0` se normalizan; `port=70000` y `bind_ip` inválido se rechazan. |
| Fallo de persistencia | `bash verif/scripts/tc-030.sh "$PWD"` | Si `data_dir` no es escribible, el daemon sigue ejecutando trabajos. |
| Timeout y SIGKILL | `bash verif/scripts/tc-021.sh "$PWD"` | Un job que ignora SIGTERM recibe SIGKILL; el watchdog cancela por timeout. |
| Señal inesperada | `bash verif/scripts/tc-020.sh "$PWD"` | Un job que muere por SIGKILL queda `FAILED signal=9` sin ser `CANCELED`. |
| Comando inexistente | `bash verif/scripts/tc-008.sh "$PWD"` | Un `execvp` fallido queda `FAILED exit=127` y el daemon sigue vivo. |
| IP no autorizada | `bash verif/scripts/tc-011.sh "$PWD"` | Una IP fuera de `allowed_ips` recibe `ERR access denied`. |
| Mensaje incompleto | `bash verif/scripts/tc-019.sh "$PWD"` | Una petición sin `\n` o fragmentada se descarta o se procesa correctamente. |
| Versión de protocolo | `bash verif/scripts/tc-023.sh "$PWD"` | `v2` se rechaza con `ERR protocol: unsupported version`. |

Todos los casos juntos:

```bash
make -C src test
```

Los tests reescriben `config.json`, crean `data-test-*` y matan procesos
`server`; ejecutarlos de uno en uno y no junto a un daemon que importe.
