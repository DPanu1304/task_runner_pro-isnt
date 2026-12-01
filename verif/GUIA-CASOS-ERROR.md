# Guía de casos de error

## Preparación

```bash
make -C src
```

Cada caso se ejecuta con:

```bash
bash verif/scripts/tc-XXX.sh "$PWD"
```

Los tests son destructivos: reescriben `config.json`, crean `data-test-*`,
usan puertos aleatorios y matan procesos `server`. Ejecutarlos de uno en uno.

Todos los casos a la vez:

```bash
make -C src test
```

La evidencia queda en `verif/results/<run-id>/`. La última línea debe ser
`PASS=<n> FAIL=0`.

Demostración rápida de zombie + cola llena:

```bash
bash verif/scripts/demo-casos-error.sh "$PWD"
```

---

## 1. Cola llena (`tc-016.sh`)

**Qué demuestra:** con `max_workers=1` y `max_queue_size=2`, el sistema
acepta 1 trabajo en ejecución y 2 en cola; el siguiente se rechaza en vez
de crecer sin límite.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-016.sh "$PWD"
```

**Qué mirar:** la respuesta del cuarto `submit` es
`ERR queue full (max_queue_size=2, running=1, queued=2); action: retry later...`.
Después de cancelar el trabajo en ejecución, vuelve a aceptar.

---

## 2. Proceso zombie (`tc-025.sh`)

**Qué demuestra:** se crea un proceso zombie real con el helper
`verif/helpers/zombie-maker.cpp`; el daemon sigue operativo y, al cancelar
el trabajo, no queda ningún zombie ni proceso residual.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-025.sh "$PWD"
```

**Qué mirar:** el test muestra el PID del hijo zombie y su estado `Z`;
después de `cancel`, ese PID desaparece y no quedan hijos bajo el daemon.

---

## 3. Nietos huérfanos / subreaper (`tc-028.sh`)

**Qué demuestra:** si un trabajo termina dejando un proceso hijo vivo, el
daemon lo adopta (`PR_SET_CHILD_SUBREAPER`) y lo reapea cuando termina.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-028.sh "$PWD"
```

**Qué mirar:** la bitácora contiene `child subreaper enabled` y
`reaped orphan child pid=...`; al final no quedan procesos bajo el daemon.

---

## 4. Límite de salida (`tc-027.sh`)

**Qué demuestra:** un trabajo que imprime más de `max_output_bytes` no llena
la memoria del daemon; la salida se trunca y queda anotada.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-027.sh "$PWD"
```

**Qué mirar:** con `max_output_bytes=1024`, el `status` guarda exactamente
1024 bytes de stdout, muestra `note=output truncated` y no se fugan
descriptores.

---

## 5. `jobs.json` corrupto (`tc-026.sh`)

**Qué demuestra:** si el estado persistido está corrupto, el daemon no lo
ignora en silencio: lo aparta como `jobs.json.corrupt`, lo registra y arranca
con un estado limpio.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-026.sh "$PWD"
```

**Qué mirar:** existe `data_dir/jobs.json.corrupt`, la bitácora recoge
`corrupt state file moved` y se puede enviar un trabajo nuevo que termina
en `SUCCEEDED`.

---

## 6. Configuración fuera de rango (`tc-029.sh`)

**Qué demuestra:** los valores seguros se normalizan y los inválidos se
rechazan al arrancar con un diagnóstico claro.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-029.sh "$PWD"
```

**Qué mirar:** `max_workers=0` y `max_queue_size=0` aparecen como `1` en
`HEALTH`; `port=70000` falla con `port inválido`; un `bind_ip` que no es IP
falla con un error de `listen`.

---

## 7. Fallo de persistencia (`tc-030.sh`)

**Qué demuestra:** si `data_dir` no es un directorio escribible, el daemon
no se cae: sigue atendiendo y ejecutando trabajos, aunque registre el fallo.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-030.sh "$PWD"
```

**Qué mirar:** el daemon arranca, stderr contiene `[persist]`, un trabajo
`echo` termina en `SUCCEEDED` y `HEALTH` sigue activo.

---

## 8. Timeout y escalado a SIGKILL (`tc-021.sh`)

**Qué demuestra:** un trabajo que ignora `SIGTERM` recibe `SIGKILL` tras
el periodo de gracia; también se prueba el watchdog `max_timeout_sec`.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-021.sh "$PWD"
```

**Qué mirar:** el trabajo queda `CANCELED`/`FAILED` con señal, y el que
expira por timeout lleva `note=timeout exceeded`.

---

## 9. Terminación inesperada (`tc-020.sh`)

**Qué demuestra:** si un trabajo muere por una señal no solicitada, queda
`FAILED` con la señal registrada, no como cancelación normal.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-020.sh "$PWD"
```

**Qué mirar:** `state=FAILED`, `signal=9` y `exit=-1`; el daemon sigue
activo y sin trabajos `RUNNING` fantasma.

---

## 10. Comando inexistente (`tc-008.sh`)

**Qué demuestra:** un fallo de `execvp` no tumba al daemon ni afecta a otros
trabajos.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-008.sh "$PWD"
```

**Qué mirar:** el trabajo con comando inexistente queda `FAILED exit=127`;
el trabajo sano sigue ejecutándose y termina bien.

---

## 11. IP no autorizada (`tc-011.sh`)

**Qué demuestra:** la whitelist `allowed_ips` deniega conexiones desde una
IP no incluida.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-011.sh "$PWD"
```

**Qué mirar:** `127.0.0.1` y el rango CIDR permitido responden; una IP fuera
de la lista recibe `ERR access denied` y queda en la bitácora.

---

## 12. Mensajes fragmentados o incompletos (`tc-019.sh`)

**Qué demuestra:** el protocolo tolera peticiones fragmentadas y descarta
peticiones sin `\n` sin ejecutarlas.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-019.sh "$PWD"
```

**Qué mirar:** `PING` enviado en tres trozos funciona; un `SUBMIT` sin
salto de línea no se ejecuta y el daemon sigue atendiendo.

---

## 13. Versión de protocolo (`tc-023.sh`)

**Qué demuestra:** la versión `v1` se acepta y una versión incompatible se
rechaza con un error claro.

**Cómo ejecutarlo:**

```bash
bash verif/scripts/tc-023.sh "$PWD"
```

**Qué mirar:** `v1` y el mensaje sin prefijo funcionan; `v2` devuelve
`ERR protocol: unsupported version 'v2' (supported=1)`.

---

## 14. Todo junto

```bash
make -C src test
```

Ejecuta los 29 tests, incluidos todos los anteriores, y deja la evidencia en
`verif/results/<run-id>/`. Resultado esperado: `PASS=29 FAIL=0`.
