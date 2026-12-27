# Aceptación verificable de ZASKIA

No se usa el anterior 70 % como medición de código, funcionalidades o preparación comercial. Esta lista distingue implementación, prueba automatizada y prueba física. Base verificada: VALIDATION_0240.md; continuación 0.25/0.26 en sus documentos de validación al terminar CI.

| Entregable | Estado / evidencia | Pendiente para declararlo cerrado |
|---|---|---|
| Núcleo de modelos, catálogo, ajustes, asistentes, proyectos, tareas y biblioteca del agente en Rust | Implementado; pruebas ABI, datos existentes y compilaciones CI | Lectura/importación mediante APIs de plataforma continúa en Dart |
| Cola persistente de descargas en Rust | Implementada 0.25; validación, escrituras atómicas y recuperación pausada | HTTP, reanudación/hash e IO de transferencia aún en Dart |
| Conversaciones grandes y lista fluida | Hasta 32 MiB, carga al abrir, caché de encabezados 0.26 | Prueba física de grandes bibliotecas en equipos modestos |
| Chat + Agent | GGUF y escritura/lectura real Linux comprobados en CI | FIFO migrado a Rust en 0.27; ciclo del agente, permisos/herramientas y MCP aún mantienen coordinación Dart |
| Documentos con citas | Fragmentación/BM25 Rust; PDF Android/Linux/macOS; lector Windows 0.26 | CI Windows 0.27, interacción física; OCR fuera del alcance actual |
| APK, DEB, Windows portable, macOS ARM64/Intel | Matriz de CI existente, firma Android persistente, Apple ad hoc | Nueva revisión aprobada en toda la matriz; interacción física por plataforma |
| Objetivo 4 GB | Límites explícitos, cachés acotadas, pesos descargados por separado | Medir RAM máxima/latencias con hardware real y modelo adecuado |
| EXL2/EXL3/MLX/AWQ/GPTQ | Reconocimiento y adaptadores locales externos | Inferencia con hardware/pesos compatibles; reconocer formato no prueba ejecución |
| Imagen, voz, música, video | Conexiones/preparación existentes | No declarar motores completos sin modelo, integración y prueba reales |
| Publicación comercial | No autorizada; avisos/inventarios documentados | Revisión comercial, firma/notarización Apple y aprobación del propietario |

La compilación no sustituye hardware real, autorización comercial ni migración completa. Los servicios Dart pendientes se mantienen operativos hasta trasladarlos con pruebas de paridad; no se eliminan para aumentar un porcentaje.
