# Preparación del 1 de enero de 2027

Fecha objetivo indicada por el propietario: **2027-01-01**. No equivale a autorización para fusionar, publicar comercialmente o afirmar compatibilidad sin evidencia.

## Etapa 0.22.0

- Migrar a Rust el descubrimiento de archivos de modelos, sin enlaces simbólicos, con deduplicación canónica y límites de recorrido. Flutter conserva selección de carpetas, importación/copia y catálogo persistente incremental.
- Migrar fragmentación y recuperación documental a Rust; BM25 local con términos Unicode y bigramas CJK, citas con ubicaciones originales, desempate estable y presupuesto UTF-16 sin cortar caracteres. La ruta de producción usa isolate para recuperar; no usa embeddings ni red ni pesos adicionales.
- Conservar extracción PDF Android/Linux y las autorizaciones de lectura previas. PDF Windows/macOS sigue pendiente. Las citas son fragmentos recuperados; no certifican cada afirmación generada.
- Compilar macOS Apple Silicon e Intel con Flutter y Rust, motor CPU fijado y Accelerate. No habilitar Metal/MLX ni inferencia multimodal sin probar. El wrapper original C conserva un pipe privado del host, mata y recoge su motor al perder al padre. No interpreta comandos ni modifica los permisos del agente.
- El piloto macOS conserva App Sandbox, acceso a archivos seleccionados y conexión loopback. Binarios de motor heredan el sandbox; no hay terminal macOS. Firma ad hoc de desarrollo, sin Developer ID ni notarización; no se presenta como distribución final autorizada por Apple. La prueba de ABI real se hace antes de añadir la firma de herencia del sandbox porque el harness Python no es un padre sandboxed; el arranque del bundle firmado se comprueba aparte. Falta prueba interactiva de modelo elegido desde la app sandboxed.

## Puertas antes del lanzamiento

| Área | Condición verificable |
|---|---|
| Datos y estabilidad | Migraciones no destructivas, respaldo/restauración de asistentes/proyectos y cancelación sin corrupción |
| Inferencia | GGUF real y agente con escritura/lectura; estados/errores claros; limpieza del motor tras cancelar/cerrar |
| Plataformas | APK firmado persistente, DEB probado, portable Windows, bundle macOS por arquitectura; registrar hardware y límites |
| Memoria | Medir RAM máxima y rendimiento con un modelo que quepa en equipos de 4 GB; no usar 4 GB para cualquier modelo |
| Experiencia | Prueba manual de interfaz, ajustes, textos y controles de ventana en los equipos objetivo |
| Nuevos motores | EXL2/EXL3/MLX/AWQ/GPTQ: validar con pesos y hardware compatibles, o identificar claramente la conexión externa pendiente |
| Licencias/distribución | Resolver revisión comercial de fuentes, dependencias y pesos, más identidad/firma/notarización Apple cuando corresponda |

La migración pendiente incluye orquestación/publicación de descargas, ejecución/adaptadores de herramientas y permisos, MCP, coordinación de respaldos y transporte JNI de Android. Compresión, codec/adjuntos y reconstrucción del respaldo usan Rust desde 0.33. Ollama y su configuración usan Rust desde 0.32. Catálogo, persistencia/configuración, asistentes, documentos y controlador del agente ya cuentan con servicios Rust; el estado actualizado está en RUST_MIGRATION.md. Rust es el núcleo elegido y Flutter conserva presentación e integración de plataforma. C/C++ del motor existente permanece.

## Investigación técnica: 7 de diciembre de 2026

Se revisaron fuentes oficiales; las ramas móviles se documentan como referencias y no se incorporan automáticamente. No se sustituyó el motor fijado ni se copió código de estos proyectos.

- llama.cpp: [servidor actual](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md), [generación especulativa](https://github.com/ggml-org/llama.cpp/blob/master/docs/speculative.md), y servidor de la revisión fijada `b1b770d90d94cad9e9ea5b993bdbc383a522fb28`. Caché de prompt ya habilitada por defecto en esa revisión: no atribuirla a esta migración. Se desactiva explícitamente la caché RAM adicional de prompts inactivos (`--cache-ram 0`), cuyo máximo predeterminado es 8192 MiB en la revisión fijada. Esto conserva la reutilización KV del slot activo y evita esa caché adicional; no elimina la memoria de pesos ni del contexto. KV cuantizada y generación especulativa requieren comparar calidad, latencia, RAM y compatibilidad; cargar un modelo draft opcional no es requisito de un equipo de 4 GB. No activar parámetros nuevos por copiar la documentación de master sobre un binario distinto.
- MLX LM: [servidor y KV cuantizada](https://github.com/ml-explore/mlx-lm/blob/main/mlx_lm/SERVER.md), [cambios publicados](https://github.com/ml-explore/mlx-lm/releases). La documentación advierte de seguridad básica del servidor y de costes de memoria del prefill cuantizado. Mantener conexión loopback y no iniciar descargas/código remoto; integración real MLX pendiente del entorno compatible. No ajustar sysctl ni límites de memoria del sistema del usuario.
- Flutter: [empaquetado macOS](https://docs.flutter.dev/deployment/macos). Separar bundle de pruebas firmado ad hoc de distribución final con credenciales y validación Apple.

Mejoras incorporadas tras el análisis: recuperación local acotada en Rust con soporte Unicode, índices léxicos de frecuencias por fragmento y selección por relevancia, recorrido de biblioteca fuera del isolate gráfico y nueva matriz de compilación macOS. Las optimizaciones GPU/especulativas quedan fuera del piloto hasta tener mediciones; no se inventan resultados de rendimiento.

También se consultaron [proveedores de ejecución ONNX Runtime](https://onnxruntime.ai/docs/execution-providers/) y [QNN para Qualcomm](https://onnxruntime.ai/docs/execution-providers/QNN-ExecutionProvider). Son candidatos específicos por hardware, no un motor para cualquier formato. No se integran SDKs ni binarios adicionales sin modelo, dispositivo y revisión de dependencias compatibles. Se observó actividad upstream para Vulkan Android; no se incorpora un PR abierto ni se exige Termux al usuario.

## Continuación 0.23.0 — 13 de diciembre

Se trasladan ajustes y biblioteca de asistentes a Rust y se incorporan asistentes a los respaldos con restauración optativa/no destructiva, compatibilidad de lectura con ZASKIA-1 y controles ante fallos. Se mantiene el objetivo del 1 de enero; las puertas de dispositivos físicos, RAM, motores externos, licencias y firma/notarización siguen sin darse por cerradas. Los resultados exactos están en VALIDATION_0230.md.

## Continuación 0.24.0 — 26 de diciembre

Se trasladan persistencia de proyectos/adjuntos/tareas y biblioteca del agente a Rust. El respaldo ZASKIA-3 conserva habilidades, memoria, programación e historial con importación optativa, desactivación y remapeo; no transporta autoridades, conexiones MCP ni archivos de carpetas de trabajo. macOS incorpora PDFKit con prueba real del decodificador compartido; las cifras definitivas se documentan al terminar CI en VALIDATION_0240.md. El resto de la migración se enumera actualizado en RUST_MIGRATION.md. Las puertas físicas de RAM, dispositivos/GPU/motores externos y firma/distribución comercial siguen abiertas: no se prometen como terminadas por aprobar una compilación.
