# Validación 0.39.0

IO de importación/eliminación de modelos y lectura/caché de documentos trasladados a Rust. La confirmación de eliminación, selección de archivos y decodificadores PDF Android/macOS permanecen como adaptadores de interfaz/plataforma.

Clippy --all-targets con advertencias como error y compilación release aprobados. Diez pruebas ABI nuevas aprobadas: importación por streaming, magia inválida sin residuos, eliminación solo de versión confirmada, vecinos conservados, cola activa rechazada, modelo seleccionado identificado, GGUF dividido, alias de origen y carpeta imports enlazada, archivo de solo lectura eliminable por permiso de directorio, caché/invalidez, nombres elegidos, límites, páginas de plataforma/versiones y citas sin inventar fuentes. Fixtures POSIX de enlaces/permisos se omiten en Windows.

La suite ABI combinada anterior de esta revisión pasó con 136 ejecutadas, dos omitidas por namespaces bubblewrap; después se aprobó también la regresión de archivo de solo lectura. Total actual: 137 casos (las omisiones dependen de plataforma). Análisis Dart sin incidencias; suite Flutter completa aprobada: 129 pruebas y una omitida de inferencia real, incluida extracción PDF real en Linux entre las aprobadas.

El archivo confirmado se vuelve a abrir y comprobar antes de borrarlo. No se elimina su carpeta ni hermanos. Los recibos y bloqueos protegen la coordinación propia; no se afirma defensa formal frente a un proceso hostil con los mismos permisos de usuario. No se afirma inferencia universal para todos los formatos ni certificación de hardware.
