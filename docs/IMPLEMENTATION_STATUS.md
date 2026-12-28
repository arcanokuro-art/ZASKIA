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

## Continuación 0.25.0 verificada

Catálogo persistente y persistencia/validación de cola se trasladan a Rust. Lectura bajo demanda para historiales de hasta 32 MiB mediante un ABI privado acotado; el ABI general del agente mantiene su límite. Los respaldos preservan el archivo anterior cuando encuentran una conversación ilegible. Se corrigen inicialización simultánea y guardados fallidos de la cola. La revisión 4cc4ba1 aprobó Android, Debian, Windows y macOS ARM64/Intel: 114 pruebas Flutter y 49 fixtures ABI por trabajo, más GGUF real en escritorios y agente de archivos real Linux. Evidencia en VALIDATION_0250.md. HTTP/reanudación/hash e IO de transferencia siguen en Dart.

## Continuación 0.26.0 incorporada y verificada en 0.27

PDF Windows usa un proceso Rust separado, con límites de recursos, texto español/cita de página y rechazo de entradas inválidas/excesivas. Se añade caché acotada de encabezados de conversación, invalidada por escrituras y cambios externos; la apertura completa vuelve a verificar el bloqueo. El ZIP incluye lector e inventario/avisos. Las comprobaciones de esta etapa se ejecutaron con el conjunto 0.27, no se atribuye una ejecución independiente de CI a 0.26.

## Continuación 0.27.0 verificada

La propiedad FIFO compartida entre Chat y Agente pasa a Rust. La fachada Dart conecta stream, cancelación y contador visible; cancelar una espera no detiene al propietario y cancelar al propietario conserva su turno hasta terminar el transporte. Tickets/grupos acotados y liberaciones idempotentes.

Código de aplicación 1c1185796b5b8b7629454d8164cd046431d4da2b, verificado en a70381ea6b8142fc70ffff8f556ba0e5c191b4ce (dos ajustes posteriores de CI/checkout, sin cambios en fuente productiva). Android, Debian, Windows y macOS Intel/Apple Silicon aprobaron: 114 pruebas Flutter y 52 fixtures ABI por trabajo; GGUF real y limpieza de procesos en escritorios; agente Linux creó/leyó hello.txt con hashes coincidentes. PDF Windows se probó otra vez con los binarios empaquetados; PDFKit real en macOS. Apple Silicon se reintentó después de una cancelación de GitHub sin pasos ejecutados.

Descargas, procedencia y límites en VALIDATION_0270.md. Quedan pendientes partes del ciclo/herramientas/permisos/MCP del agente, transporte HTTP de descargas, JNI/Ollama y otros adaptadores descritos en RUST_MIGRATION.md. No se declara completa la migración, pruebas físicas de 4 GB/GPU/formatos externos, firma Apple final o publicación comercial. El anterior 70 % no era una medición verificable.


## Continuación 0.28.0 — descargas

Se traslada a Rust la política de tamaño, hash y rangos HTTP. El transporte y la escritura permanecen en Dart, con control de flujo, pausa antes de abrir el parcial y rechazo de operaciones simultáneas. Análisis sin incidencias, 119 pruebas Flutter aprobadas y una neural omitida por ausencia de pesos/motor locales; 53 fixtures ABI. Matriz de compilación iniciada sobre fe80ea4; no se confunde con la base 0.27. Evidencia y límites en VALIDATION_0280.md.

## Continuación 0.29.0 — verificación y presupuestos

Rust calcula las obligaciones de lectura tras escritura, la lista de hashes observados en orden de inserción, el presupuesto compartido y el tamaño del siguiente paso. El bucle Flutter conserva efectos, permisos, temporizadores y notificaciones. Un fallo nativo al registrar un resultado aborta la ejecución. No se transmiten cuerpos de archivos a este registro. Se rechazan cargos negativos y desbordamientos. La validación de la revisión se mantiene en VALIDATION_0290.md; no se declaran terminados los motores multimedia, hardware físico, formatos externos ni toda la migración.


## Corrección 0.29.1 — limpieza de transferencia fallida

Una prueba adicional con respuesta chunked mayor que el rango detectó que el segundo cierre del sink podía sustituir el error de tamaño por FileSystemException: File closed. Se preserva la excepción primaria durante limpieza; las escrituras exitosas siguen esperando el cierre y propagando errores de disco. Se añaden regresiones para exceso de cuerpo sin modificación del parcial y destino no escribible. Análisis sin incidencias y 122 pruebas Flutter aprobadas; una neural omitida explícitamente sin pesos/motor. Detalles y compilaciones en VALIDATION_0291.md.


La revisión 0.29.1 (3abb715) aprobó Android, Debian, Windows y macOS Apple Silicon/Intel. Se comprobaron GGUF real en escritorios, agente Linux con archivos y lectores PDF Windows/macOS. Paquetes y procedencia en VALIDATION_0291.md y evidence/validation-0291.json. Se mantienen abiertos los pendientes físicos, de motores y de migración completa.


## Continuación 0.30.0 — transporte de descargas

HTTP/HTTPS, rangos, disco, hash y cancelación pasan a Rust. Se mantienen permisos de red existentes y fachadas de progreso. Hay bloqueos de archivo, validación TLS y comprobación periódica de espacio; una excepción del callback espera al escritor antes de devolver el control. Local: 13 regresiones por ABI, 123 pruebas Flutter con una neural omitida sin pesos y 55 fixtures ABI previos. Compilaciones e inferencia HTTPS real de esta revisión en curso; detalles y límites en VALIDATION_0300.md.


## Continuación 0.31.0 — controlador Rust del agente

El bucle de decisiones, protocolo, construcción de contexto/gramática, fases, plazo, límites, parseo, evidencia y observaciones se trasladan a Rust. Flutter conduce inferencia y herramientas, persiste intención antes de efectos y conserva aprobación/cancelación. Sesiones limitadas y liberadas siempre; presupuesto compartido con analista secuencial. Se añaden pruebas nativas de fase/errores/plazo/presupuesto, paridad exacta del prompt y regresiones Flutter de denegación y recuperación. Se corrige detección de ediciones de parciales con igual tamaño/mtime y se respetan los bloqueos obligatorios de Windows en el harness. Pruebas y estado CI en VALIDATION_0310.md.


## Continuación 0.32.0 — transporte Ollama y estado privado

Rust gestiona HTTP/TLS, JSON/NDJSON, límites de memoria, plazo absoluto, cancelación y persistencia atómica de opciones de ejecución. Flutter conserva integración de plataforma, autorización de red y la fachada. Se añaden diez regresiones HTTP/TLS/estado y dos pruebas Flutter de chat truncado y cancelación antes de cabeceras con reutilización posterior. Local: 127 pruebas Flutter, una neural omitida explícitamente sin motor/pesos; análisis sin incidencias. CI y procedencia se registran en VALIDATION_0320.md. No se declara validado un Ollama externo real con pesos por usar un servidor HTTP controlado en fixtures.


## Continuación 0.33.0 — archivo de respaldo y reconstrucción en Rust

Rust comprime/descomprime con límites y CRC, lee/extrae adjuntos referenciados a temporales privados y reconstruye conversaciones con rutas propias, deduplicación local y opciones filtradas. Se conservan formatos anteriores y rollback entre conversaciones/agente/asistentes. La fachada mantiene selección, programación y coordinación/notificaciones. Once fixtures ABI añaden corrupción, límites de bytes/cantidad, rutas hostiles como claves, limpieza, adjuntos no utilizados, reconstrucción y preservación del respaldo anterior. Se comprobaron las seis pruebas integradas de respaldo, suite Flutter de 127 con una neural omitida sin pesos, análisis/Clippy y avisos de 156 crates. Estado CI y alcance en VALIDATION_0330.md.
