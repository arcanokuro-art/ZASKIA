# Validación 0.32.0

Continuación de 0.31, incluida la corrección de checkout del fixture dorado en 8494126. El controlador del agente y las descargas siguen en Rust; esta etapa traslada Ollama y sus opciones de ejecución.

## Implementación

- Cliente HTTP/HTTPS, lectura JSON/NDJSON, validación y cancelación en `ollama.rs`. La fachada no posee sockets ni interpreta líneas. La autorización de red existente se comprueba antes de conectar.
- Se conservan endpoints de Ollama configurados por el usuario, también LAN/DNS/HTTPS; el adaptador OpenAI local mantiene su restricción loopback separada.
- TLS verificado, sin proxy implícito, redirecciones ni credenciales en URL. Errores nativos sin contenido privado del backend. No existe opción de desactivar certificados.
- Hasta 16 trabajos, cola de 4 MB/256 paquetes y líneas de 1 MiB. La cola aplica presión sin descartar datos. Límite de 4 MB para JSON no streaming. Se conserva el orden de las propiedades de gramática y UTF-8 entre fragmentos.
- Plazo absoluto de petición también durante presión de cola; cancelación interrumpe cabeceras/cuerpo/espera. La fachada cancela, drena y libera el trabajo al salir del stream, incluyendo errores del consumidor.
- Chat/generación requieren un paquete `done`. Una respuesta truncada no se presenta como ejecución completa. El progreso de descarga de Ollama no exige ese campo de chat.
- `runtime.read/save` valida y guarda estado privado mediante temporales exclusivos, sincronización y reemplazo atómico. No persiste claves API ni permisos. Las opciones antiguas ausentes/nulas mantienen sus defaults.
- No se añaden dependencias, SDKs, motores o pesos. Se reutiliza el runtime HTTP nativo acotado de 0.30.

## Pruebas locales

127 pruebas Flutter aprobadas, una neural omitida explícitamente por falta de pesos/motor. Incluyen las pruebas anteriores y chat truncado/cancelación de Ollama con reutilización de la instancia. Análisis sin incidencias.

Diez regresiones de la ABI de producción con sockets y archivos reales: JSON y orden de gramática, Unicode fragmentado/CRLF/EOF, JSON inválido y errores del backend, EOF parcial y línea excesiva, error HTTP y redirección rechazada, cancelación antes de cabeceras, cola bajo presión con 450 paquetes sin pérdida, plazo absoluto ante salida continua, progreso de pull sin `done`, TLS no confiable y configuración inválida, estado privado atómico y conservación de datos tras fallo.

Se ejecutan también las 13 regresiones de descargas, 55 fixtures ABI anteriores, 20 pruebas del núcleo Rust y Clippy con advertencias como error. Los fixtures HTTP representan el protocolo y sus errores; no certifican un servidor Ollama externo con pesos reales. La inferencia GGUF de escritorio se comprueba por separado en CI.

## CI y alcance pendiente

La nueva matriz ejecuta esta suite por la ABI de cada escritorio y del host Android, además del motor real GGUF, agente Linux, lectores PDF y empaquetado. Los resultados se registrarán para la revisión exacta al terminar. Un éxito anterior de 0.31 no certifica esta revisión.

Continúan en Dart la orquestación/publicación de descargas, compresión/coordinación de respaldos, herramientas/permisos/MCP y algunos adaptadores de plataforma/JNI. Siguen pendientes pruebas físicas de RAM/rendimiento, motores externos con hardware/pesos compatibles, aceleración GPU/NPU, motores multimedia completos y firma/distribución comercial final. No se fusiona main ni se publica una versión comercial.
