# Validación 0.33.0

Continuación de c585346 (0.32), con codec/adjuntos y reconstrucción de respaldos en Rust. Se conservan los lectores ZASKIA-1/2/3 y el JSON/gzip exportado compatible con los lectores anteriores.

## Implementación

- Compresión y serialización directamente a un temporal privado exclusivo, con límite de bytes y sincronización antes de reemplazar. No modifica el respaldo anterior si falla lectura, validación, límite, compresión o escritura previa al reemplazo.
- Límite de 64 MiB comprimidos/descomprimidos, 32 MiB de adjuntos, 20000 referencias/entradas únicas y 1000 conversaciones. El lector valida CRC y miembros gzip; no ignora documentos JSON adicionales al final.
- Rutas archivadas son claves de búsqueda, nunca destinos. Solo adjuntos referenciados se extraen a nombres generados bajo el temporal de plataforma. Se validan/presupuestan también entradas no utilizadas. Enlaces/reparse points de origen/destino/temporal se rechazan.
- Reconstrucción por conversación nativa: ID nuevo, copia de adjuntos a rutas propias, deduplicación entre referencias/mensajes/ramas, opciones conocidas y guardado atómico. Un error elimina su propia conversación; el resto de rollback sigue en la coordinación Flutter.
- El resultado por conversación solo devuelve metadatos; evita copiar de vuelta el cuerpo completo. El ABI privado admite exportación/reconstrucción y mantiene su lista estricta; la ABI general conserva 4 MB. No se habilita una herramienta del agente para invocar estas operaciones ni se importan autoridades o carpetas de trabajo.
- Flutter mantiene rutas de plataforma, programación de primer plano, exclusión/colas, elección de elementos opcionales, coordinación del rollback del conjunto y notificaciones. No se afirma transacción ante caída del proceso entre varios registros.

## Dependencias y compatibilidad

`flate2` =1.1.11 con backend Rust y `base64` =0.22.1 (ya resuelto previamente, ahora directo). Cinco paquetes nuevos fijados en ambos locks: adler2, crc32fast, flate2, miniz_oxide y simd-adler32. Rust 1.85.1 compila el conjunto. El inventario conserva avisos de 156 crates; no necesita zlib del sistema ni un SDK adicional. El lockfile Flutter se conserva.

## Validación local

127 pruebas Flutter aprobadas, una neural omitida explícitamente sin motor/pesos. Las seis pruebas integradas de respaldos vuelven a pasar tras la reconstrucción nativa y el endurecimiento final: adjuntos tras borrar originales, compatibilidad antigua, asistentes optativos, remapeo/autoridades del agente, rollback posterior y conversación ilegible sin reemplazar el respaldo.

Once fixtures por la ABI de producción comprueban todas las ubicaciones de adjuntos, claves de rutas hostiles, limpieza limitada al trabajo, CRC/JSON/formato inválidos, descompresión excesiva, 32 MiB de adjuntos, conversación grande mediante ABI privada sin ampliar la general, rechazo de enlaces, reconstrucción/opciones/rollback propio, límite del JSON serializado con preservación del destino, entradas no utilizadas/cantidad y miembros gzip concatenados.

Núcleo (20 pruebas), puente (una prueba), análisis Flutter y Clippy con advertencias como error aprobados. El inventario de licencias registra 156 crates con avisos. Las suites HTTP/TLS y ABI anteriores permanecen obligatorias en cada trabajo CI.

## Matriz de esta revisión

Se ejecutará al guardar el código. Debe aprobar APK firmado, DEB, portable Windows y macOS ARM64/Intel, con fixtures nuevos, inferencia GGUF real en escritorios, agente de archivos Linux y lectores PDF. Los resultados anteriores de 0.32 no certifican el código nuevo; se documentarán los de la revisión exacta.

## Alcance pendiente

La coordinación/publicación de descargas, herramientas/permisos/MCP, adaptadores JNI/multimedia y coordinación de operaciones de respaldo mantienen código Dart. Los servicios migrados no se sustituyen por implementaciones vacías. Pruebas físicas de 4 GB/SoC/GPU y motores externos con pesos compatibles, firma/notarización Apple final y distribución comercial siguen sin certificarse. No se fusiona main ni se empaquetan pesos de pruebas.
