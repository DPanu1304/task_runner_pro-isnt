# Análisis estático adicional — evaluación

## Objetivo
Evaluar herramientas de análisis estático más allá de las opciones actuales
del compilador, sin sustituir el gate existente
`-Wall -Wextra -Werror -std=c++17`.

## Situación actual
- El build ya falla ante warnings con `-Werror`.
- Existe `.clang-format` para formateo, pero no se ejecuta automáticamente en
  el build.
- No hay `compile_commands.json`. La CI (`.github/workflows/ci.yml`) ejecuta
  build y pruebas, pero no analizadores adicionales.

## Herramientas evaluadas

### g++ `-fanalyzer` (GCC 15.2)
- **Disponibilidad:** incluido en el compilador del entorno.
- **Prueba realizada:** compilación de todos los `src/*.cpp` con
  `-fanalyzer -O0 -Wall -Wextra -Werror`.
- **Resultado:** el analizador emite diagnósticos en cabeceras de la
  libstdc++ (`std::deque`, asignadores, `std::vector`) bajo `-Werror`, sin
  señalar código propio en esta pasada.
- **Valor:** puede ayudar en revisiones puntuales, pero como gate automático
  requiere filtrar/suprimir falsos positivos de la biblioteca estándar.
- **Decisión:** no integrarlo en `make test`; queda como herramienta manual
  opcional con triaje.

### clang-tidy
- **Disponibilidad:** no instalado en el entorno actual.
- **Valor esperado:** reglas de modernización, `bugprone-*`, `cppcoreguidelines-*`
  y chequeos de rendimiento.
- **Requisito:** `clang-tidy` y `compile_commands.json`
  (`CMAKE_EXPORT_COMPILE_COMMANDS` o `bear -- make`).
- **Decisión:** recomendado para CI o equipo con clang instalado; no se añade
  como dependencia obligatoria porque rompería RNF-01 (build sin dependencias
  extra).

### cppcheck
- **Disponibilidad:** no instalado en el entorno actual.
- **Valor esperado:** análisis ligero de errores comunes, variables no usadas,
  fugas y ramas muertas, sin compilar.
- **Decisión:** candidato de bajo coste para una futura tarea CI; no se añade
  como requisito del build.

### Sanitizers (ASan/UBSan)
- **Disponibilidad:** soportados por g++, pero no configurados en el
  Makefile.
- **Valor esperado:** detección de accesos inválidos, fugas y comportamiento
  indefinido durante la suite de pruebas.
- **Decisión:** recomendable como build separado (`-fsanitize=address,undefined`)
  que ejecute `run_tests.sh`; no forma parte del gate actual para no alterar
  el binario de producción ni el tiempo de las 23 pruebas.

## Conclusión
El gate actual (`-Wall -Wextra -Werror`) sigue siendo la protección
obligatoria y suficiente para el alcance. No se integra un analizador
adicional en `make test` porque:
1. `clang-tidy` y `cppcheck` no están disponibles en el entorno.
2. `g++ -fanalyzer` produce falsos positivos en la biblioteca estándar con
   `-Werror`.
3. Añadir dependencias nuevas rompería el clon limpio sin herramientas extra.

Recomendación para el futuro: añadir `cppcheck --enable=warning,style`,
`clang-tidy` y una pasada de sanitizers a la CI cuando las herramientas estén
disponibles en el runner. Cualquier hallazgo deberá documentarse como incidente
o cambio con su prueba asociada.

## Trazabilidad
- RNF-01 (build sin dependencias extra)
- RNF-17 (modularidad), RNF-18 (decisiones documentadas), RNF-19 (warnings)
- `CHECKLIST.md` prioridad P7
