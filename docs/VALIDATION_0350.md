# Validación 0.35.0

Migración de WorkspaceAccess y herramientas list/read/write/mkdir/search al núcleo Rust. Los esquemas, textos de herramientas y aprobaciones del registro se mantienen; Flutter adapta selección de carpeta, DTO, cancelación y documentos.

La capacidad contiene la ruta canónica elegida y la identidad del directorio (dispositivo/inodo en Unix y volumen/índice de archivo en Windows). Se vuelve a comprobar durante operaciones. Las rutas absolutas, escapes, enlaces/reparse points, .git y temporales protegidos se rechazan. Las rutas públicas Windows conservan la representación compatible con los adaptadores Flutter; internamente se usa canonicalización nativa.

Lecturas de hasta 64 KiB y páginas de 4000 unidades UTF-16, sin dividir pares de caracteres. Escrituras requieren hash previo para un archivo existente, conservan respaldo, vuelven a comprobar la versión y usan temporal privado, sincronización y reemplazo antes de verificar. La exclusión de directorio dentro del proceso evita que dos escritores propios se intercalen. Los cambios ya confirmados no se revierten automáticamente por una cancelación posterior; no se afirma defensa formal ante procesos hostiles del mismo usuario.

Hasta 16 trabajos; la fachada cancela, drena y libera. Listados de 100 resultados y búsqueda de 200 archivos/40 coincidencias, profundidad acotada y 20000 entradas examinadas. Los archivos especiales se rechazan, con apertura no-follow/no bloqueante en Unix, para no quedar esperando un FIFO.

Validación local: compilación Rust 1.85.1, 24 pruebas de núcleo, Clippy --all-targets con advertencias como error y 103 pruebas ABI combinadas aprobados. Nueve fixtures nuevos comprueban datos reales: hash/respaldo/versiones y vecinos; creación sin hash y padre ausente; escapes/enlaces/protección; identidad de raíz reemplazada; límites/paginación Unicode; listado/búsqueda; respaldo ajeno no sobrescrito; FIFO rechazado; cancelación y liberación de búsqueda. El fixture FIFO se omite en Windows porque es POSIX. La suite Flutter, tarea GGUF real e instaladores se validarán en CI para esta revisión.

Persisten la coordinación de descargas/respaldos, terminal y otros adaptadores de ejecución/multimedia. Las pruebas físicas y la distribución final no se declaran completadas por esta migración.
