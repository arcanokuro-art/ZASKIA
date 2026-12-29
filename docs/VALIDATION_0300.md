# Validación 0.30.0

Continuación de la rama `codex/zaskia-workspace-rust-windows`, sobre la revisión 0.29.1 comprobada. Esta etapa traslada el recorrido de transferencia a Rust; no declara terminado el proyecto completo.

## Implementación

- `download_transport.rs` posee HTTP/HTTPS (Reqwest/Rustls), rangos, respuesta, archivo, SHA-256 y cancelación. Flutter solo inicia/cancela/libera y muestra metadatos. El archivo no cruza la ABI.
- Bloques de escritura/hash de 64 KiB, comprobación de espacio antes de abrir/truncar y cada 8 MiB. Se conserva la reserva de espacio también para respuestas sin longitud conocida; es una comprobación de disponibilidad, no una reserva exclusiva frente a otros procesos.
- Runtime compartido con dos hilos de red y hasta cuatro bloqueantes; hasta 16 trabajos con liberación explícita. El archivo y su bloqueo se cierran antes de publicar un resultado terminal. Los callbacks que fallan cancelan y esperan la liberación del escritor.
- Se rechazan symlinks/reparse points; se usan bloqueos del sistema para cubrir enlaces duros. Tamaño, modificación e identidad permiten detectar un parcial editado/reemplazado durante la espera HTTP. Un cuerpo excesivo revierte lo escrito por esa respuesta; una interrupción conserva el prefijo válido para reanudar.
- Certificados verificados con Rustls/WebPKI, hasta diez redirecciones y rechazo de HTTPS a HTTP. Las opciones de la petición no pueden desactivar la validación de certificados. No se activa descompresión automática ni proxy implícito.

## Pruebas locales

13 pruebas HTTP/TLS/archivos reales por la ABI de producción: rangos y hash/magic, reinicio, chunked, disco insuficiente, exceso de cuerpo incluso tras alcanzar el tamaño esperado, cancelación antes de cabeceras y durante cuerpo, único escritor/caminos enlazados, edición/reemplazo durante cabeceras, metadatos inválidos, hash/magic corruptos, archivo vacío, redirecciones y rechazo TLS.

La suite Flutter aprobó 123 pruebas (una neural omitida explícitamente sin pesos/motor); las 55 pruebas ABI anteriores siguen aprobadas. Análisis sin incidencias y Clippy con advertencias tratadas como error. El lockfile Flutter y sus versiones se conservaron; las dependencias Rust se fijaron y resolvieron para Rust 1.85. El inventario comprobó 151 crates resueltos y sus avisos. r-efi conserva el aviso/licencias de AUTHORS, idéntico al crate y al commit upstream fijado; .gitattributes preserva sus bytes también en Windows.

## Verificación de plataformas en curso

La matriz incorporará estas pruebas HTTP/TLS por ABI. Android configura CC/AR del NDK para Ring. El fixture GGUF de escritorio se descargará por el transporte Rust y se comprobará de nuevo en disco con un hash independiente. La prueba GGUF inicializa el runtime de descargas en el mismo proceso antes de arrancar el motor. Estos resultados se registrarán al terminar CI; las compilaciones anteriores no certifican esta revisión.

macOS podrá reutilizar el servidor CPU de fuente fijada por sistema/arquitectura y flags. El wrapper propio se recompila siempre; los avisos se recogen de una descarga de fuente cuyo commit se verifica, y las pruebas GGUF/firma/arranque se ejecutan también con caché. La caché se guarda después de aprobar esas comprobaciones.

## Pendientes

`DownloadManager` mantiene coordinación/publicación; el bucle y herramientas/permisos/MCP del agente, transportes Android/Ollama y compresión/coordinación del respaldo siguen sus implementaciones existentes. No se certifican dispositivos físicos de 4 GB, todos los formatos, GPU/NPU, motores multimedia completos, firma/notarización Apple ni distribución comercial. No se incluyen pesos del fixture en los paquetes.


## Resultado CI de esta revisión

Android (52185570597) y Debian (52185570617) aprobaron para d74f0ec. Windows (52185570581) detectó dos diferencias reales: la detección por metadatos no observó una edición de igual tamaño y el harness intentó leer un archivo bajo un bloqueo exclusivo obligatorio. Se corrigen en 0.31 con comparación de contenido antes de escribir y comprobación del archivo tras cancelar/liberar. No se registra 0.30 como una matriz aprobada; el resultado de macOS se conserva en el historial del flujo.
