# Aceptación verificable de ZASKIA

No se usa el anterior 70 % como medición de código, funcionalidades o preparación comercial. Esta lista distingue implementación, prueba automatizada y prueba física. Base verificada: VALIDATION_0240.md; continuación verificada en VALIDATION_0250.md y VALIDATION_0270.md.

| Entregable | Estado / evidencia | Pendiente para declararlo cerrado |
|---|---|---|
| Núcleo de modelos, catálogo, ajustes, asistentes, proyectos, tareas y biblioteca del agente en Rust | Implementado; pruebas ABI, datos existentes y compilaciones CI | Lectura/importación mediante APIs de plataforma continúa en Dart |
| Cola persistente de descargas en Rust | Implementada 0.25; validación, escrituras atómicas y recuperación pausada | HTTP/HTTPS, reanudación, SHA y escritura en Rust 0.30; coordinación/publicación y pruebas físicas pendientes |
| Respaldos portátiles | ZASKIA-1/2/3, codec/adjuntos y reconstrucción por conversación Rust 0.33; rollback integrado | Coordinación entre registros/notificaciones en Flutter; no se afirma transacción ante caída del proceso |
| Conversaciones grandes y lista fluida | Hasta 32 MiB, carga al abrir, caché de encabezados 0.26 | Prueba física de grandes bibliotecas en equipos modestos |
| Chat + Agent | GGUF y escritura/lectura real Linux comprobados en CI | Controlador, protocolo, contexto, verificación y presupuestos en Rust (0.31); efectos/permisos de herramientas, MCP y adaptadores continúan en Dart |
| Documentos con citas | Fragmentación/BM25 Rust; PDF Android/Linux/macOS; lector Windows 0.26 | Windows 0.27 aprobado con PDF real; interacción física pendiente, OCR fuera del alcance actual |
| APK, DEB, Windows portable, macOS ARM64/Intel | 0.27 aprobado en toda la matriz, firma Android persistente, Apple ad hoc | Interacción física por plataforma; firma Apple de distribución final |
| Objetivo 4 GB | Límites explícitos, cachés acotadas, pesos descargados por separado | Medir RAM máxima/latencias con hardware real y modelo adecuado |
| EXL2/EXL3/MLX/AWQ/GPTQ | Reconocimiento y adaptadores locales externos | Inferencia con hardware/pesos compatibles; reconocer formato no prueba ejecución |
| Imagen, voz, música, video | Conexiones/preparación existentes | No declarar motores completos sin modelo, integración y prueba reales |
| Publicación comercial | No autorizada; avisos/inventarios documentados | Revisión comercial, firma/notarización Apple y aprobación del propietario |

La compilación no sustituye hardware real, autorización comercial ni migración completa. Los servicios Dart pendientes se mantienen operativos hasta trasladarlos con pruebas de paridad; no se eliminan para aumentar un porcentaje.
