# Seguimiento Chat + Agente — piloto 0.20.0+31

Base estable preservada: 0.19.3+30 (`c09e44afc6a31b90687642ca2d1b76cf95094ca3`). Rama de integración: `codex/chat-agent-integration`. PR de revisión: https://github.com/arcanokuro-art/ZASKIA/pull/1 . No se ha fusionado ni publicado una versión comercial.

| Fase | Implementado en el piloto | Alcance pendiente / límite |
|---|---|---|
| 0 Auditoría | Ambas ramas, módulos, dependencias fijadas, 80 componentes Dart/SDK, licencias de referencias con revisiones, SBOM y recopilación nativa | Revisión exhaustiva Maven/JNI y de cada instalación Python opcional; decisiones de licencia propia no autorizadas |
| 1 Inferencia | Motor compartido, FIFO, cancelación por propietario, streaming/contexto existentes, JSON con esquema en Linux/Ollama, protocolo compacto | Android valida decisiones sin gramática forzada; llamadas `tool_calls` nativas de proveedores no implementadas |
| 2 Chat | Conversaciones, asistentes, documentos, multimedia y parámetros conservados; memoria de proyecto compartida | No se afirma compatibilidad semántica de todos los modelos; mejoras generales de Chat fuera del cambio no inventadas |
| 3 Herramientas | Registro, validación, permisos, riesgo/plataformas, límites, cancelación; archivos, documentos, terminal y perfil MCP | Subconjunto estricto de JSON Schema; rechaza esquemas que no sabe validar |
| 4 Agente | Ciclo real de decisiones/herramientas/resultados; corrección de errores; límites; historial; retomar explícitamente | No es autonomía ilimitada ni garantía de resolución semántica de cualquier objetivo |
| 5 Seguridad | Raíz de carpeta, rechazo de escapes/enlaces, permiso para escrituras, hash previo, respaldo, verificación, cancelación, registro | No se certifica defensa formal ante procesos hostiles simultáneos con el mismo usuario; operaciones ya confirmadas no se deshacen automáticamente |
| 6 Espacios | Leer/listar/buscar/crear carpetas/escribir; PDF/texto con fuentes; exportar archivos, tarea y memoria | Texto acotado a 64 KiB por herramienta de archivo; no hay eliminación arbitraria ni suite universal de formatos de oficina |
| 7 Programación | Edición de texto y ejecución autorizada de herramientas de programación/Git dentro de sandbox Linux sin red | Sin terminal Android/Windows/macOS; GitHub autenticado y gestión de credenciales pendientes |
| 8 Memoria | Memoria personal existente, memoria de proyecto editable/compartida, historial local recuperable, exportación/eliminación | Sin índice semántico vectorial; el respaldo clásico no incluye automáticamente toda carpeta externa ni todos los nuevos espacios |
| 9 MCP | Perfil local HTTP 2025-11-25, JSON/SSE, sesión, descubrimiento, llamadas, validación y permisos | Sin OAuth/credenciales, stdio, MCP 2026-07-28, paginación/reanudación completas, sampling o elicitation |
| 10 Habilidades | Crear/editar/activar/desactivar/importar/exportar; importadas desactivadas; no amplían permisos | Procedimientos textuales, no plugins ejecutables ni tienda de extensiones |
| 11 Subagentes | Analista opcional, secuencial, un nivel, solo lectura, mismo motor/budget/raíz y cancelación vinculada | No paralelismo, nuevos modelos ni especialistas multimedia simulados |
| 12 Automatización | Programación única/recurrente por proyecto, sin recuperar en bucle intervalos perdidos | Solo ruta visible y app activa; sin servicio en segundo plano o notificaciones con app cerrada |
| 13 Hardware | Conserva Linux x86-64 y Android ARM64; protocolo compacto y límites para recursos modestos | No certifica 4 GB para cualquier modelo, GPU, Windows/macOS nativos ni la lista completa de SoC; requieren desarrollo y pruebas físicas |
| 14 Distribución | Flujos aislados de compilación, pruebas, firma Android existente, DEB y artefactos; prueba real GGUF aprobada (escritura y lectura con el mismo modelo) | APK ARM64 y DEB amd64 aprobados y piloto no comercial publicado; evidencia en VALIDATION_020.md. Pruebas físicas y nuevas plataformas pendientes |

## Verificación

- Base: CI `47211236327`, 69 pruebas Flutter y 4 Python aprobadas.
- Primera integración de archivos/cola/UI: CI `47213254584`, sin errores.
- Habilidades/MCP/planificador/analista inicial: CI `47215923211`, sin errores.
- Cierre de interfaz: se detectó un temporizador pendiente y se corrigió con cancelación del proceso de sondeo y pruebas de ciclo de vida.
- Revisión de código `1ccfe267c707e8a4edb829b4f09b14cecdbfc4de`: 93 pruebas Flutter y 7 Python; tarea real GGUF de archivo aprobada con dos permisos y hashes coincidentes.
- Última revisión: consultar `docs/VALIDATION_020.md` y los artefactos de CI antes de instalar.

Las filas describen un piloto funcional en evolución, no afirman que estén terminadas todas las capacidades del documento maestro. Los bloqueos físicos (nuevas plataformas/SoC), credenciales y decisiones de redistribución no se sustituyen por resultados inventados.

## Continuación solicitada tras la interrupción

Se comprobó que el último commit remoto era `4db9202fe5b9e4b3af0ade310876cfd6f57103f8`, sin commits posteriores al retomar. La inferencia simple había funcionado; la tarea real de archivo no. Se corrigió la aceptación de finalización sin acciones, se reforzó el esquema de decisión, se aisló la persistencia sin un binding de widgets que intercepte el HTTP nativo y se corrigió la cancelación de permisos al pausar. La prueba de archivos con GGUF permanece como puerta obligatoria de publicación.

Una ejecución nativa pendiente o fallida no se cuenta como aprobada. La publicación no comercial usa un tag piloto de revisión y requiere que los controles de la misma revisión terminen correctamente. Los bloqueos y fases pendientes de la tabla anterior siguen vigentes; esta continuación no declara terminada toda la hoja de ruta.


## Ajustes 0.20.1

La reorganización de configuración, Ayuda y formularios se registra en SETTINGS_0201.md. No amplía el alcance de las fases de agente, MCP, hardware o respaldo de esta tabla. El idioma de las respuestas se elimina de la UI y de las preferencias admitidas; los seis idiomas de interfaz se conservan.


## Interfaz de escritorio 0.20.4

La rama `codex/zaskia-workspace-rust-windows` conserva la integración anterior y añade navegación persistente, menús de escritorio y controles GTK/Win32. La validación reproducible de esta interfaz está en `VALIDATION_0204.md`; el diseño, módulos y límites en `WORKSPACE_0204.md`. Este cambio no declara cerradas las fases pendientes de hardware, MCP, memoria o distribución comercial de la tabla histórica. Windows se compila y prueba al arrancar; las interacciones de ventana y la tarea GGUF real se comprobaron en Linux X11. GNOME/Wayland y hardware físico adicional siguen pendientes de comprobación.

## Migración Rust / multiformato 0.21.0 (primer tramo verificado)

Se inicia desde la rama existente de 0.20.4. `RUST_MIGRATION.md` distingue los servicios trasladados, formatos reconocidos, transporte local y ejecución comprobada. Flutter se conserva como destino de presentación. La coordinación, agente, almacenamiento y servicios Dart que todavía no se han migrado se enumeran explícitamente; el primer tramo no equivale a «todo el núcleo en Rust». La hoja de ruta anterior y sus permisos siguen vigentes. No se declara soporte universal ni inferencia GPU/MLX sin hardware y pruebas reales.

Validación de `2ba8d04`: Android, Debian y Windows aprobados; GGUF real en ambos escritorios, agente Linux con archivo real y 106 pruebas Flutter en cada flujo. Descargas, informes y límites en `VALIDATION_0210.md`. El nuevo adaptador no valida por sí solo inferencia EXL2/EXL3/MLX/AWQ/GPTQ ni completa toda la migración.

## Migración 0.22.0 / preparación enero 2027

La segunda etapa traslada a Rust el recorrido de biblioteca y la fragmentación/recuperación documental con BM25 y términos multilingües. macOS entra en la matriz de compilación (Apple Silicon/Intel), con motor CPU fijado, sandbox, controles NSWindow y cierre de proceso mediante pipe privado. La caché RAM adicional de prompts inactivos se desactiva para evitar el máximo predeterminado de 8 GiB; la memoria de modelo/contexto permanece. Pruebas locales: 29 fixtures ABI y siete Python existentes, más núcleo/Clippy; esto no sustituye las compilaciones/inferencia nativa de esta revisión. Android, Debian, Windows y macOS ARM64/Intel aprobaron en `249444f`; GGUF real en escritorios y agente de archivos Linux. Consultar `VALIDATION_0220.md` para resultados finales, artefactos y límites. `RELEASE_PLAN_2027.md` registra el objetivo 2027-01-01 y las puertas pendientes, sin autorización de fusión/publicación comercial ni declaración de migración completa.

## Migración 0.23.0

Ajustes y asistentes: valores predeterminados, validación, perfiles, lectura, persistencia y fusión migrados a Rust; presentación/notificaciones y colas conservadas. Respaldo ZASKIA-2 incluye asistentes y permite restaurarlos sin sobrescribir los existentes, leyendo también ZASKIA-1. Validación de `f3207ca`: Android, Debian, Windows y macOS ARM64/Intel aprobados, 108 pruebas Flutter por trabajo, 33 fixtures ABI en Linux/Android/macOS, inferencia GGUF real en escritorio y agente de archivos Linux. Pruebas, descargas y alcance parcial del respaldo en `VALIDATION_0230.md`. No se declara cerrada la migración completa ni las pruebas físicas, GPU, formatos externos o distribución comercial.

## Continuación 0.24.0 verificada

Proyectos y adjuntos, historial de tareas y biblioteca del agente pasan a Rust. Se conserva recuperación de tareas interrumpidas sin ejecución automática, permisos por herramienta y habilidades importadas desactivadas. Se añade extracción PDFKit macOS con prueba de PDF real usando el helper de producción. Android, Debian, Windows y macOS ARM64/Intel aprobaron para el código `9ec020c`; Windows volvió a aprobar en `faf8a96` con tres comprobaciones de enlaces activadas. Se amplía el respaldo a ZASKIA-3: biblioteca e historial del agente con restauración opcional, IDs nuevos, proyectos remapeados y habilidades/programaciones desactivadas. MCP y carpetas/permisos originales no se importan. Se conservan lectores ZASKIA-1/2. Por trabajo: 110 pruebas Flutter; 44 fixtures ABI, GGUF real en escritorios y agente de archivos Linux comprobados. Descargas y alcance exacto en VALIDATION_0240.md. La migración sigue parcial: descargas/catálogo persistente, orquestación del agente y transportes Android/Ollama, entre otros, conservan Dart. No se declara soporte universal, GPU, prueba física en 4 GB ni distribución comercial final.

## Continuación 0.25.0 (validación en curso)

Catálogo persistente y persistencia/validación de cola se trasladan a Rust. Se añade lectura bajo demanda para historiales de hasta 32 MiB y un ABI privado de almacenamiento acotado, conservando el límite del ABI del agente. Los respaldos no sobrescriben el archivo anterior si una conversación es ilegible. Se corrigen inicialización simultánea y persistencia fallida en la cola. Local: cinco pruebas de núcleo y 49 fixtures ABI aprobados; Flutter y compilaciones de esta revisión pendientes de CI. El transporte HTTPS/reanudación, coordinación del agente y otros servicios aún no están totalmente migrados. No se asigna un nuevo porcentaje sin una lista de aceptación medible.

## Continuación 0.26.0 (validación en curso)

Se implementa PDF Windows con proceso Rust separado y límites de recursos, prueba real de texto español/cita en página 2, rechazo de archivo inválido, entrada excesiva y expansión comprimida; el ZIP incorporará el lector y sus avisos. Se añade caché acotada de encabezados de conversación, con lectura completa/verificación de bloqueo al abrir. Local: cinco pruebas Rust, 50 fixtures ABI y extracción PDF real aprobadas. La comprobación Windows nativa, compilaciones y pruebas Flutter de 0.26 siguen pendientes de CI. Esto no cierra toda la migración ni las puertas físicas/comerciales.

## Continuación 0.27.0 (validación en curso)

La propiedad FIFO entre Chat y Agente pasa a Rust; la fachada Dart conecta stream, cancelación y contador visible. Se comprueban cancelación en espera, propietario cancelado que retiene el turno hasta terminar, aislamiento de scopes y liberaciones antiguas idempotentes. Cinco pruebas de núcleo y 52 fixtures ABI pasaron localmente; Flutter, PDF Windows empaquetado y matriz de compilación 0.27 pendientes de CI. La revisión 0.25 (`4cc4ba1`) ya aprobó Android, Debian, Windows y macOS ARM64/Intel: 114 pruebas Flutter por trabajo, 49 fixtures ABI y agente de archivos real Linux. El documento de aceptación registra los trabajos/hardware todavía pendientes, sin porcentajes inventados.
