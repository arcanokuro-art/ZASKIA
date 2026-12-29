# Validación 0.29.0

Continuación de 0.28 (`fe80ea4a4d2d313431e9da49b054af9400429038`) en la rama existente y PR #2. Sin fusión ni publicación comercial.

## Implementación

`agent_state.rs` decide las obligaciones de lectura independiente de cada escritura, los hashes observados que pueden usarse para reemplazar archivos y el orden de esos hashes en la gramática. Solo una lectura de la misma ruta con el mismo hash resuelve una escritura; otra escritura invalida la versión observada. La fachada pasa ruta/hash/verificación, sin contenido de archivos. Los DTO de cada tarea permanecen independientes y no agregan permisos ni herramientas.

Rust calcula también los cargos del presupuesto compartido y el máximo de salida de cada paso según contexto, presupuesto de tarea y presupuesto del analista. Rechaza cargos negativos y desbordamientos enteros. El objeto compartido Dart mantiene el DTO visible para padre y analista secuencial. Un fallo de la ABI al actualizar obligaciones aborta la tarea, en lugar de continuar hasta un final con efectos sin verificar.

## Validación local

Rust 1.85.1: 12 pruebas de núcleo aprobadas, biblioteca de producción reconstruida y Clippy sin advertencias. ABI de producción: 55 fixtures aprobados. Las 24 pruebas Flutter específicas de agente pasaron en el tramo inicial; se vuelve a ejecutar la suite completa tras incorporar el cálculo del paso a Rust. Análisis Flutter sin incidencias.

La suite completa aprobó 120 pruebas y omitió explícitamente una neural por ausencia de pesos/motor locales. Se usó Flutter 3.32.8/Dart 3.8.1, con las versiones originales del lockfile; los archivos de http 1.6.0 y http_parser 4.1.2 coinciden con sus SHA-256 fijados. El análisis pasó sin incidencias y pubspec.lock se conserva idéntico. La matriz de compilación de esta revisión está pendiente de CI; los resultados de 0.27/0.28 no la certifican.

## Alcance pendiente

El bucle de agente, ejecución y aprobación de herramientas, MCP, terminal, temporizadores y adaptadores Android/Ollama conservan implementación Dart/plataforma. HTTP/hash/IO de descarga tampoco están totalmente migrados. No se declara ejecución universal de formatos, motores multimedia completos, GPU/NPU, rendimiento físico de 4 GB ni firma/notarización/distribución comercial final. No se añadieron dependencias Rust.
