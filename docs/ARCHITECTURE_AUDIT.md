# Auditoría inicial Chat + Agente — 2026-12-03

Base: `c09e44afc6a31b90687642ca2d1b76cf95094ca3`, versión 0.19.3+30.
Ramas activas consultadas: `develop/flutter-ui-v0.1` (producto) y `main` (`0d2519fa9065d38bf6725cabbb916ac3a0c0adc5`, solo README desactualizado).
Trabajo aislado: `codex/chat-agent-integration`. No se sobrescriben los cambios locales de trabajos anteriores ni se modifica la rama base.

## Módulos y reutilización

- Flutter/Dart: ChatScreen, ProjectStore JSON por conversación, AssistantStore con tres perfiles, DocumentService con extracción local y recuperación léxica. Reutilizables; las citas muestran fragmentos, no prueban automáticamente cada afirmación del modelo.
- ModelRuntime coordina llama.cpp nativo y Ollama por HTTP; NativeTextEngine es estático. Linux inicia llama-server CPU con clave efímera en loopback; Android usa llama_flutter_android 0.2.6 con CPU ARM64. Sin aceleración GPU habilitada en la base.
- Ventanas conservadoras de contexto (`ChatContext`); los tokens estimados no son tokenización exacta. El motor rechaza generación simultánea; falta una cola común y propiedad de cancelación para agentes.
- Catálogo incremental y caché por mtime/tamaño; deduplicación canónica. Importar copia explícitamente un archivo. Cambiar modo no debe importar, copiar ni cargar otro motor.
- Hugging Face, descargas reanudables/verificadas, gestores Linux de Ollama y ComfyUI. ComfyUI instala dependencias Python dinámicas: no hay lock completo de ese entorno opcional.
- Settings JSON, diagnósticos, perfiles hardware, métricas carga/primera salida/velocidad cuando el backend la informa, benchmark optativo. Respaldos actuales cubren proyectos/adjuntos/configuración; no incluyen asistentes ni futuros archivos externos de trabajo: deuda identificada.
- Actualizaciones consultan releases; desinstalación enumera rutas administradas y usa la autorización del sistema para quitar el paquete Linux. No cambiar identificador ni firma Android.
- UI modular visual existente; mantener marca y acceso a asistentes. No hay agente real, registro de herramientas, permisos por carpeta, sandbox de terminal, MCP o calendario de tareas en 0.19.3.

## Compatibilidad comprobable

CI base Linux y Android: runs 46522604270 / 46522604278, ambos success. Linux valida instalación, arranque y GGUF real de prueba, también CPU sin AVX. Pruebas Python locales: 4 aprobadas (2026-12-03). La ejecución local de Flutter fue bloqueada automáticamente al intentar acceder a metadatos de nube; no se reintentó. Las pruebas de Flutter nuevas se ejecutan en CI aislado.

El soporte nativo existente solo admite Linux x86-64 y Android ARM64. Windows/macOS, Linux ARM64, GPU/VRAM y todos los fabricantes enumerados son objetivos, no compatibilidad certificada. Reportes manuales del usuario no sustituyen una matriz reproducible por dispositivo.

## Riesgos / plan incremental

1. Registrar dependencias resueltas y licencias exactas, conservar avisos y no elegir licencia propia.
2. Núcleo de inferencia compartido con cola y cancelación por propietario; protocolo estructurado validado antes de cualquier efecto.
3. Herramientas con límites, raíz autorizada, rechazo de enlaces/rutas fuera del espacio, confirmación puntual para escribir y registro persistente de cada acción.
4. Agente acotado y cancelable con tareas reales, verificación de archivos y recuperación explícita. No ejecutar comandos producidos como texto libre.
5. UI Chat/Agente sin segunda biblioteca ni motor. Memoria/proyectos se reutilizan sin migraciones destructivas.
6. Terminal solamente con aislamiento verificable. MCP, servicios y automatización se incorporan según permisos y soporte real; las credenciales y pruebas físicas no pueden inventarse.

Rendimiento base: existen métricas y protocolo `zaskia-text-128-v1`, pero no se midieron RAM/temperatura/tokens/s del equipo del usuario en esta auditoría. No se atribuye el registro de 155 s a una causa sin mediciones. El modelo diminuto de CI prueba integración, no calidad de un agente ni rendimiento en 4 GB.


## Resultado de la continuación

Se conserva esta auditoría como descripción de la base. La implementación posterior y sus límites están en `AGENT_DESIGN.md` e `IMPLEMENTATION_STATUS.md`. La corrección del fallo real incluye: rechazo de final sin acciones, decisiones restringidas a herramientas y versiones observadas, objetivo persistente sin repetir órdenes, errores de archivo accionables, lectura independiente posterior a escritura y estado de pruebas aislado sin interceptar HTTP real. `VALIDATION_020.md` enlaza los trabajos y las evidencias antes/después. La integración no modifica las ramas estables ni amplía permisos de carpetas o terminal.

## Evolución Rust 0.21.0

En la revisión verificada `2ba8d048ea70b676bb0fb54c0b43b51c61d2d863` se traslada a `native/core` inspección/modelos, compatibilidad/memoria, contexto, búsqueda, validación de protocolo/argumentos y propiedad del proceso/streaming llama.cpp de escritorio. Flutter mantiene la presentación mediante el puente ABI. La gestión de documentos, proyectos, descargas, configuración, coordinación y ciclo del agente todavía se migra por etapas; el transporte JNI Android conserva su adaptador existente. Se mantiene la arquitectura modular y no se amplían permisos de herramientas. `RUST_MIGRATION.md` detalla los formatos reconocidos frente a la inferencia pendiente y `VALIDATION_0210.md` registra compilaciones Android/Linux/Windows, inferencia GGUF real y tarea real de archivos del agente. No se declara compatibilidad universal ni mejora de rendimiento sin medir.

## Evolución Rust 0.22.0

Se añaden módulos Rust `library` (descubrimiento canónico acotado de archivos, sin seguir enlaces) y `documents` (fragmentación, términos Unicode, ranking BM25 y presupuesto de fragmentos). Las rutas de producción de recuperación usan el puente en isolate. La extracción PDF, catálogo persistente, importaciones y otras fachadas siguen explícitamente en Dart; no se declara migración total. El ranking no ejecuta documentos ni concede permisos y conserva ubicaciones para las citas. El motor de escritorio limita la caché RAM adicional de prompts inactivos a cero manteniendo el KV del slot activo. macOS añade glue Swift/NSWindow y un wrapper original C para vida del proceso, sin ampliar las herramientas del agente. Ver `RELEASE_PLAN_2027.md` y la validación de esta revisión.

## Evolución Rust 0.23.0

Preferencias y asistentes pasan a módulos Rust separados (`preferences`, `assistants`, `persistence`), con DTO/fachadas de Flutter y colas existentes. JSON compatible; nuevos registros privados con temporales exclusivos y reemplazo en la misma carpeta. No se exponen estas operaciones al registro de herramientas del agente ni se amplían permisos. Los respaldos ZASKIA-2 incorporan asistentes optativos al restaurar y conservan lectura ZASKIA-1. `VALIDATION_0230.md` distingue persistencia migrada de compresión/copia/coordinación todavía Dart, y el alcance exacto del respaldo frente a carpetas externas, motores e historial de tareas.

## Continuación 0.24.0 — almacenamiento del espacio de trabajo

`records.rs` mueve CRUD de proyectos, copia de adjuntos y persistencia/recuperación de tareas a Rust; `agent_library.rs` mueve validación, persistencia, importación de habilidades y selección de programación de primer plano. Los DTO, colas y notificaciones permanecen en Dart; las operaciones de disco se invocan mediante isolate. Son operaciones privadas de la app y no herramientas otorgadas al modelo. Conservan JSON existentes, validan identificadores y rechazan directorios/archivos de registros enlazados. La raíz explícita es almacenamiento confiado de la aplicación; no se afirma resistencia a un proceso malicioso del mismo usuario que cambie enlaces concurrentemente.

Límites: proyecto individual 4.000.000 bytes y lista 64 MiB; recorrido hasta 20.000 entradas. Historial: tarea hasta 2 MiB, inspección de los 1.000 JSON más recientes y 25 resultados por proyecto; exportación privada hasta 32 MiB. Los registros corruptos se conservan y se omiten al listar. Una tarea `running`/`approval` se marca interrumpida al recuperarse; ninguna operación ejecuta herramientas o recupera autorizaciones. Las habilidades importadas continúan desactivadas.

PDF macOS utiliza PDFKit mediante el canal nativo existente; el código compartido Swift se prueba con un PDF real y se compila dentro del runner. Máximo 10 MiB, 100 páginas y un millón de unidades UTF-16. Fragmentación/recuperación/citas siguen en Rust. No incorpora OCR ni elimina App Sandbox.

ZASKIA-3 agrega metadatos del agente y hasta los 1.000 registros de historial más recientes al respaldo acotado de 64 MiB. MCP se excluye; la restauración es optativa. Rust valida, remapea a conversaciones nuevas y fusiona sin sobrescribir memoria/habilidades existentes. Las habilidades y programaciones importadas quedan desactivadas; tareas activas se recuperan interrumpidas, y sus carpetas se vacían para impedir reutilizar rutas/autoridad anteriores. La interfaz no ofrece abrir/exportar archivos de registros archivados sin carpeta. El historial no contiene los archivos de las carpetas de trabajo: los resultados se conservan como evidencia histórica, no se certifican en el destino. Historial/programación de proyectos ya eliminados sin conversación correspondiente se omiten; `standalone` se conserva.

La restauración usa un sello de concurrencia no criptográfico y comparación bajo mutex antes de guardar/revertir la biblioteca. Si otra edición aparece entre lectura y escritura se rechaza el cambio; no se sobrescribe esa edición al intentar revertir. Un fallo posterior elimina las tareas y conversaciones creadas por la importación y revierte biblioteca/ajustes cuando siguen siendo su propia revisión. No es una transacción ACID ante cierre del proceso o fallo de disco; los errores de reversión se informan. Las carpetas vacías creadas pueden permanecer. Se conserva importación de ZASKIA-1/2 y no se restauran automáticamente horarios de respaldo.

Cierre de validación 0.24.0: las cuatro plataformas y macOS en ambas arquitecturas aprobaron (`9ec020c`); Windows se volvió a verificar con todos los casos de enlaces activos en `faf8a96`, sin cambios en código de producción. Evidencias, límites y diferencia entre pruebas de host, inferencia real y hardware físico en VALIDATION_0240.md. Los registros de proyecto individuales tienen límite 4.000.000 bytes y la lista completa 64 MiB; los archivos fuera de límites se conservan y no se convierten destructivamente, pero pueden quedar fuera de la lista. El soporte de historias mayores y la paginación del contenido completo no se declaran terminados.

## Continuación 0.25.0 — catálogo, cola e historial grande

Persistencia/validación de catálogo y cola en `private_storage.rs`, con los mismos crates existentes. Catálogo descartable 8 MiB/20.000 entradas; cola 8 MiB/2.000 registros. Se conserva formato JSON anterior, lectura parcial de registros válidos y datos rechazados en futuras escrituras. La cola recuperada permanece pausada. Se valida identidad HF/revisión/nombres portables y checksums declarados; el transporte HTTPS y la transferencia reanudable aún permanecen en Dart. La fachada comparte una única inicialización, espera antes de añadir trabajo y retira una entrada si no pudo persistirla. Pausa global evita iniciar una adición que estaba pendiente y los errores asíncronos se presentan en la pantalla de descargas.

El catálogo consulta stat/deduplicación en Rust. Reutiliza GGUF sin cambios de tamaño/mtime; los paquetes externos se reinspeccionan una vez por raíz para detectar cambios de configuración u otros shards. No se leen los pesos al sondear. Flutter conserva DTO, notificaciones y orden de inspección incremental.

Proyectos: lectura individual hasta 32 MiB; lista de metadatos sin contenido para la interfaz, con apertura bajo demanda y verificación del bloqueo sobre el objeto cargado. Los registros ilegibles permanecen como filas de metadatos y no se borran. Un respaldo con conversaciones ilegibles se rechaza antes de reemplazar el archivo anterior. La lista de contenido completo mantiene límite agregado de 64 MiB. El nuevo símbolo privado `zaskia_storage_call` acepta hasta 64 MiB solo para guardado de proyectos/catálogo/cola y sondeo del catálogo; el ABI general conserva 4.000.000 bytes, igual que los límites de herramientas/agente. No es una ampliación de permisos ni una API accesible al modelo.

## Continuación 0.26.0

PDF Windows: Flutter selecciona un archivo; el ABI privado `documents.pdf` inicia un decodificador Rust separado, sin shell ni entorno heredado, con presupuesto de proceso 256 MiB, entrada 10 MiB, descompresión por flujo 8 MiB, salida 8 MiB, texto 1 millón de unidades UTF-16 y 100 páginas. El host asigna un JobObject limitado antes de liberar la señal de inicio; el worker comprueba ese presupuesto. Un pipe de propietario, cierre del job y plazos de 30/31 segundos recogen al hijo. El mutex permite un solo PDF simultáneo. Esto limita recursos; no se presenta como sandbox de capacidades completo. No ejecuta scripts, red, OCR ni extrae adjuntos. Android conserva PDFBox, macOS PDFKit y Linux pdftotext.

La lista de proyectos cachea solamente encabezados válidos durante 30 segundos con huella tamaño/mtime, máximo 2048 entradas / 8 MiB de JSON / 64 KiB por encabezado. Save/configure/remove invalidan su entrada. La apertura siempre vuelve a leer y validar el archivo completo y revalida el bloqueo; la caché no autoriza acceso. Las pruebas ABI comprueban ausencia de lectura del cuerpo en la lista caliente, invalidación y cambio externo. El borrado global usa resúmenes para incluir registros dañados en la acción confirmada por el usuario.

## Continuación 0.27.0

Cola compartida Chat/Agent en `broker.rs`, separada por instancia de runtime. Enqueue/wait/cancel/release son operaciones privadas de coordinación, con tickets aleatorios, límites de 128 grupos / 1024 turnos y limpieza cuando un grupo queda vacío. Cancelar el propietario marca el ticket pero no promueve al siguiente hasta release; cancelar un ticket en espera no toca al propietario. Condvar evita espera activa, la fachada usa un isolate para esperar y conserva las APIs de transporte de plataforma. Las herramientas/permisos del agente no cambian.
