# Validación 0.34.0

Migración del transporte MCP y de su protocolo a Rust. Se mantiene el perfil existente de loopback HTTP MCP 2025-11-25, sin añadir credenciales, OAuth, procesos stdio ni capacidades de solicitudes originadas por el servidor.

Rust valida destinos sin normalizar alias numéricos hacia permisos implícitos, protocolo/capacidades, catálogos (12 entradas), nombres y subconjunto de esquemas. Posee HTTP/SSE, cabeceras de sesión ASCII, parseo JSON-RPC, coincidencia de ID, límites de respuesta y cancelación. No sigue redirecciones ni usa proxy. Comprueba autorización de red antes de conectar. Las herramientas MCP conservan riesgo external y aprobación obligatoria; readOnlyHint no concede permiso.

Hasta 16 trabajos, 64 KiB recibidos y 512 bytes de sesión. Un plazo absoluto de 45 segundos abarca la solicitud. Flutter conserva DTO, callbacks de interfaz y adaptación de registros; al salir cancela, drena y libera el trabajo. Una respuesta SSE válida puede terminar sin esperar EOF. La cancelación local no prueba que el servidor haya revertido un efecto ya ejecutado.

Validación local: compilación Rust 1.85.1, 24 pruebas de núcleo y Clippy --all-targets con advertencias como error aprobados. 94 pruebas por la ABI de producción aprobaron juntas: fixtures anteriores y cinco pruebas HTTP/SSE MCP (incluyen sesión, eventos vacíos/solicitudes del servidor ignorados, coincidencia de ID, exceso de cuerpo, autorización de red y cancelación antes de cabeceras). No hay dependencias nuevas. La suite Flutter e instaladores de esta revisión se comprobarán en CI; no se atribuyen los resultados anteriores a este código nuevo.

Persisten las migraciones de coordinación de descargas/respaldos, ejecución de herramientas/raíz de carpeta y adaptadores JNI/multimedia. No se declara terminada la migración completa ni certificadas las pruebas físicas de 4 GB, GPU, motores externos o distribución final Apple.
