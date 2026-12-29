# Validación 0.36.0

Controlador de descargas y almacenamiento de modelos migrados a Rust. Sin cambios en el formato persistido ni en la interfaz pública de DownloadManager. La fachada conserva notificaciones, ciclo de vida y selección de rutas de plataforma.

Validación local: Rust 1.85.1, 24 pruebas unitarias del núcleo, Clippy --all-targets con advertencias como error. Las 103 pruebas ABI anteriores y 13 nuevas del controlador/almacenamiento pasaron (116 en total). Casos nuevos: concurrencia/red/colisiones; orden pausa-cancelación; finalización/error/generaciones; velocidad y reloj; URL/metadatos/escapes; recuperación y eliminación limitada al parcial; publicación real después de HTTP/SHA y rechazo de sustitución; tamaño/raíz ausente; patrones de limpieza y finales preservados; raíces superpuestas; enlaces omitidos; escritor activo preservado. Fixtures POSIX de symlink/flock se omiten en Windows.

El recibo de publicación no transporta contenido del modelo. La comprobación no vuelve a calcular el hash de pesos enormes: enlaza la verificación del descriptor abierto con su identidad/tamaño actual, dentro de la exclusión de escritores propios. No se afirma resistencia formal a procesos hostiles del mismo usuario. La apertura Unix es no-follow/no bloqueante para rechazar archivos especiales sin quedar esperando FIFO.

Se agregan ambas suites al CI Linux, Windows, Android y macOS. La validación Flutter y los paquetes de esta revisión deben comprobarse en CI; no se presentan como ya aprobados aquí. Las instalaciones/motores reales y la distribución comercial conservan sus comprobaciones independientes.
