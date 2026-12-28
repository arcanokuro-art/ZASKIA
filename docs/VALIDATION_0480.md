# Validación 0.48.0

Rust ejecuta importación/Markdown de conversaciones, lectura/escritura de archivos elegidos, vista/exportación de archivos de tareas dentro de la capacidad del espacio de trabajo y exportación de galería mediante copia de flujo. Conserva JSON portátil, descarta rutas y permisos de adjuntos importados y rechaza tamaños/tipos incorrectos. La galería exporta archivos regulares, omite parciales/enlaces y elimina solo su directorio nuevo si falla. El intercambio en memoria se limita a 16 MiB por archivo; la vista de texto del agente conserva 64 KiB. La copia de galería evita cargar los binarios completos en memoria.

El sobre privado de 64 MiB admite únicamente operaciones adicionales enumeradas de intercambio de texto/binarios y conversación; no amplía el sobre general de decisiones del agente. La API de archivos elegidos es interna a la interfaz y no se registra como herramienta del agente.

La preparación de flujos, semillas, comprobación de imagen requerida e identificadores de cliente son nativos. Rust también prepara instantáneas/valida identificadores de tareas y elimina únicamente sus respaldos al borrar el registro. Se rechazan enlaces a carpetas de respaldo y se conserva el registro ante ese error. El espacio privado y su nombre estable se crean en Rust.

La limpieza de resultados descargados compara identidad del padre y versión del archivo (identidad, tamaño y modificación) y conserva archivos reemplazados o modificados. La fecha de modificación se captura para archivos cerrados; no se altera la representación de checkpoints de transferencias en curso. No se promete exclusión frente a un proceso hostil que cambie rutas simultáneamente.

Las pruebas usan Unicode, binarios ficticios, límites, enlaces, adjuntos con rutas ajenas, conexiones de grafos, raíces de espacio de trabajo, archivos reemplazados y vecinos preservados. No generan imágenes/audio ni ejecutan modelos. Flutter conserva los selectores móviles con bytes, presentación y confirmación. Las compilaciones e inferencia real de esta revisión se comprueban en CI; los resultados de una revisión anterior no certifican esta.
