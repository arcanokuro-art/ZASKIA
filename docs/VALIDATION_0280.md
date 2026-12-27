# Validación 0.28.0

Continuación de la rama `codex/zaskia-workspace-rust-windows`. La base remota 0.27 (`8d45dbf2e4530278832f45d4703650a2ba5ee97c`) registra Android, Debian, Windows y macOS ARM64/Intel aprobados; esos resultados no certifican los cambios nuevos de 0.28.

## Cambios comprobables

- Política de descarga en `native/core/src/transfer.rs`, utilizada por `ResumableTransfer` mediante la ABI real. Valida tamaños enteros, SHA-256 y rangos HTTP antes de escribir. HTTP/TLS, cálculo del hash y streams de disco permanecen en Dart.
- Rechazo de rangos invertidos, finales/longitudes/totales incompatibles, compresión incompatible y SHA-256 mal formado. Un hash válido en mayúsculas se normaliza. Las cabeceras inválidas conservan el parcial existente.
- Escritura mediante `IOSink.addStream`, con control de flujo y propagación de errores de disco; los bloques que exceden el total se rechazan antes de entregarlos al sink.
- La pausa durante la comprobación de espacio evita abrir o truncar el parcial. Una transferencia no permite sustituir su cliente con una segunda ejecución simultánea. El cálculo de espacio evita sumar la reserva a un tamaño cercano al máximo entero.
- Una descarga vacía crea el archivo. Un parcial más grande que el tamaño esperado se descarta y vuelve a descargarse, incluido el caso de tamaño cero.

## Evidencia local

Se instaló Rust 1.85.1 y se reconstruyó la biblioteca de producción `zaskia_search`. Pasaron ocho pruebas del núcleo, una del puente y Clippy con advertencias tratadas como error. Pasaron 53 fixtures Python de la ABI, incluida comparación exacta de tamaños superiores a 2^53. El inventario de licencias conserva las 27 dependencias resueltas anteriores; no se añadieron dependencias Rust.

Un harness Dart 3.8.1 ejecutó el adaptador de producción con servidores HTTP locales reales y la biblioteca Rust recién compilada: reanudación, SHA en mayúsculas, rangos inválidos sin modificación del parcial, reinicio cuando se ignora Range, pausa/reanudación, borrado por hash incorrecto y archivo vacío. Pasaron además las nueve pruebas del módulo de transferencia en un harness independiente; las pruebas de cola y la suite Flutter completa se verifican por separado.

El análisis Flutter terminó sin incidencias. La suite completa aprobó 119 pruebas y omitió explícitamente una prueba neural porque este entorno no contiene los pesos/motor requeridos. Se usó el código oficial de Flutter 3.32.8 y Dart 3.8.1, sin cambios al lockfile de la revisión. El mirror local llegó a resolver http/http_parser más nuevos: la ejecución local inicial no se presenta como certificación de todos los paquetes fijados. La validación posterior 0.29 comprueba las versiones originales y sus archivos contra el lockfile; CI usa --enforce-lockfile. La matriz de compilación de esta revisión se registrará cuando termine; los instaladores 0.27 no contienen estos cambios.

## Límites

Esta etapa no termina la migración completa: transporte de descargas y hash, ciclo/herramientas/permisos/MCP del agente y adaptadores Android/Ollama conservan Dart. Tampoco prueba dispositivos físicos de 4 GB, GPU/NPU, inferencia de formatos externos, todos los motores multimedia, firma/notarización Apple o distribución comercial. La reanudación solicita todo el resto; intervalos cortos y multipart se rechazan. La fecha objetivo no sustituye esas verificaciones.
