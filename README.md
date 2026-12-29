# ZASKIA 0.48.2

El ZIP de Windows incorpora el runtime redistribuible Visual C++ junto al ejecutable. CI comprueba arquitectura y dependencias para detectar DLL faltantes aunque estén instaladas en el constructor. [Validación 0.48.2](docs/VALIDATION_0482.md).

El cierre por fallo de la aplicación termina también los auxiliares del grupo de cada motor Linux administrado. El supervisor conserva el código de salida del motor. [Validación 0.48.1](docs/VALIDATION_0481.md).

La importación/exportación de conversaciones, lectura/escritura de archivos del selector, vista/exportación del espacio de trabajo y exportación de galería usan Rust. Las importaciones descartan rutas de adjuntos y la limpieza de resultados preserva versiones reemplazadas. [Validación 0.48](docs/VALIDATION_0480.md).

Rust prepara y ejecuta la limpieza confirmada de datos de la aplicación, verificando la identidad de rutas antes de borrar y preservando originales compartidos. [Validación 0.47](docs/VALIDATION_0470.md).

Rust valida ahora protocolos de ComfyUI y voz: nodos, respuestas, resultados compatibles y planes de solicitud. La cancelación evita la interrupción global de trabajos de otros clientes. [Validación 0.46](docs/VALIDATION_0460.md).

El gestor de motores traslada a Rust instalaciones, rollback, componentes y procesos Linux con cancelación y cierre al terminar la aplicación. Se corrige la comparación de rutas de eliminación en Windows. [Validación 0.45](docs/VALIDATION_0450.md).

El transporte multimedia JSON/binario/multipart se ejecuta en Rust, junto con métricas, galería, catálogo inicial y selección de actualizaciones. [Validación 0.44](docs/VALIDATION_0440.md).

La importación/eliminación confirmada de modelos y la lectura/caché de documentos son nativas. Rust también ejecuta el lector PDF de Linux, conserva citas y comprueba cambios de archivo. [Validación 0.39](docs/VALIDATION_0390.md).

Rust coordina ahora la exportación/restauración completa de respaldos y la reversión de sus cambios ante fallos. Flutter conserva selección de opciones/rutas y actualización de la interfaz después del resultado. [Validación 0.38](docs/VALIDATION_0380.md).

La terminal Linux aislada también se ejecuta desde Rust, con autorización explícita, límite de salida/tiempo, cancelación y sin alternativa fuera de bubblewrap. [Validación 0.37](docs/VALIDATION_0370.md).

La cola de descargas y el almacenamiento de modelos pasan a Rust: planificación, pausas/cancelación, progreso, recuperación, publicación del parcial verificado y limpieza conservadora. [Validación 0.36](docs/VALIDATION_0360.md).

Ejecutor local modular con interfaz Flutter y núcleo Rust. La versión 0.33.0 añade compresión/restauración de respaldos y reconstrucción de conversaciones/adjuntos en Rust, conservando ZASKIA-1/2/3. El transporte Ollama, controlador del agente y descargas también son nativos. Flutter conserva presentación, permisos y adaptadores de plataforma. [Validación y límites](docs/VALIDATION_0330.md).

El transporte MCP HTTP/SSE, validación de esquemas y política de herramientas pasan a Rust en 0.34. [Validación MCP](docs/VALIDATION_0340.md).

Rust también gestiona biblioteca, recuperación documental BM25, contexto y motor GGUF de escritorio. [Arquitectura y migración pendiente](docs/RUST_MIGRATION.md) · [Preparación del 1 de enero de 2027](docs/RELEASE_PLAN_2027.md). Evidencias anteriores: [0.22.0](docs/VALIDATION_0220.md) y [0.21.0](docs/VALIDATION_0210.md).

GGUF mantiene su motor integrado. EXL2/EXL3, MLX, AWQ y GPTQ pueden inspeccionarse como paquetes y conectarse mediante un motor local compatible ya iniciado. Reconocer metadatos no garantiza inferencia: no se declara soporte universal ni está terminada la migración de toda la lógica a Rust.

Interfaz modular de escritorio, menús funcionales, Chat/Agente centrado y controles de ventana verificados: [diseño y alcance](docs/WORKSPACE_0204.md) · [validación y descargas](docs/VALIDATION_0204.md).

Ajustes por categorías, Ayuda y corrección de formularios: [versión 0.20.1](docs/SETTINGS_0201.md).

Marca actual e imágenes oficiales: [identidad visual](docs/BRANDING.md).

Identidad oficial, asistentes, documentos con citas y métricas: [guía de la versión 0.19](docs/RELEASE_019.md).

Inicio por tareas, navegación simplificada y Mis IA con descarga y preparación para conversar. [Guía de la experiencia sencilla](docs/SIMPLE_EXPERIENCE.md).

Guía de primer inicio, compatibilidad orientativa y gestión de motores. [Guía de inicio y alcance de las instalaciones](docs/GETTING_STARTED.md).

Descargas reanudables, configuración de ejecución, conversaciones con versiones y estudio multimedia modular. [Guía y alcance real de los motores](docs/MULTIMEDIA.md).

Compilaciones de prueba para Android ARM64, Linux Debian amd64, Windows x64 y macOS Apple Silicon/Intel. La distribución comercial y la certificación de hardware siguen pendientes.

Incluye texto GGUF por CPU y adaptadores multimedia para motores instalados por separado.


## Linux Debian

Piloto Debian 12+ amd64, paquete .deb y motor de texto GGUF por CPU incluido.
Instalación y requisitos: [guía Linux](packaging/linux/README.md).
El flujo `linux-deb.yml` compila y prueba dentro de Debian 12 y publica el instalador en Releases.

## Configuración modular (0.13.0)

- `lib/settings`: preferencias persistentes, categorías, buscador y perfiles.
- `lib/localization`: español por defecto; inglés, chino simplificado, coreano, japonés y francés.
- `lib/storage`: carpetas de modelos y respaldos locales de chats/adjuntos/ajustes.
- `lib/diagnostics`: información del equipo y registro sin contenido de conversaciones.
- `lib/updates`: consulta de Releases y descarga externa; instalación manual.
- `lib/runtime`: aplica hilos, contexto, temperatura y límite de respuesta a los motores.

Los respaldos programados funcionan mientras la app está abierta. El Modo Agente del piloto 0.20 permite herramientas acotadas con permisos explícitos;
la terminal solo se habilita con aislamiento Linux efectivo. Véase el alcance en docs/AGENT_DESIGN.md.
Las copias `.zaskia` se importan como conversaciones adicionales y conservan adjuntos.
Los modelos no se incluyen. Se limita cada respaldo a 64 MB descomprimidos y 32 MB de adjuntos.

## Hardware y rendimiento (0.14.0)

- `lib/hardware`: ABI del proceso, sensores Linux/Android y recomendaciones conservadoras.
- `lib/benchmark`: protocolo fijo, cancelación, mediciones e historial/exportación JSON.
- CPU integrada en Linux x86-64 y Android ARM64; no se declara soporte validado en otros sistemas.
- Las instalaciones nuevas adaptan hilos y contexto. Las existentes requieren aplicar la recomendación.
- Linux incorpora despacho de CPU x64/SSE4.2/AVX/AVX2 y una prueba de inferencia sin AVX bajo QEMU.
- El conteo de tokens proviene del backend cuando está disponible. Se guarda también texto Unicode
  por segundo de tiempo total, latencia al primer texto y estado de carga inicial.
- Los informes excluyen respuestas, conversaciones, memoria personal, rutas de modelos y URL de Ollama.
- La memoria disponible y sus estimaciones no garantizan que un modelo quepa; faltan pruebas físicas
  por cada fabricante. No se activa GPU/NPU en esta versión.

Android (0.14.1): `tool/android/configure_cpu.py` adapta la dependencia fijada a
ARMv8-A sin requisitos incondicionales CRC/dot-product. La configuración es
idempotente y falla si cambia la estructura del plugin. Esto no reemplaza las
pruebas físicas por fabricante, versión de Android y modelo.

## Piloto Chat + Agente (rama de integración)

La rama `codex/chat-agent-integration` añade un selector de modo en el encabezado, manteniendo la misma IA y la identidad visual. El agente puede completar tareas acotadas con archivos, pedir permisos, verificar escrituras y conservar un historial. Incluye habilidades, memoria del proyecto y un analista secuencial de solo lectura.

La terminal requiere aislamiento Linux efectivo y no tiene red. MCP empieza con un perfil local limitado; la programación de tareas funciona únicamente con la pantalla del agente abierta y activa. No se promete equivalencia de terminal en Android ni compatibilidad de cualquier modelo.

Estado, límites y evidencia: [seguimiento](docs/IMPLEMENTATION_STATUS.md), [diseño](docs/AGENT_DESIGN.md), [auditoría](docs/ARCHITECTURE_AUDIT.md) y [licencias](docs/LICENSE_AUDIT.md). El piloto se revisa en el PR #1; los instaladores son artefactos de CI de esa rama, no una publicación comercial.

Herramientas de archivos y capacidad de carpeta en Rust: [validación 0.35](docs/VALIDATION_0350.md).
