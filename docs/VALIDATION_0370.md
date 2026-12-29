# Validación 0.37.0

Migración de SandboxedTerminal a un trabajador Rust dueño del proceso. Se conservan su esquema de herramienta, aprobación requerida y perfil Linux sin red. Las plataformas no compatibles y un bubblewrap ausente devuelven no disponible; jamás ejecutan el programa pedido fuera del aislamiento.

Validación local: Clippy --all-targets con advertencias como error, compilación release y análisis Dart sin incidencias. Las 23 pruebas Flutter enfocadas de descargas, extensiones del agente y configuración pasaron. Cinco pruebas ABI nuevas: tres aprobadas de política/entorno/carpeta/autorización/argumentos/bubblewrap ausente, dos omitidas porque este kernel no permite namespaces bubblewrap. Los fixtures omitidos ejecutan entorno real, salida excesiva y cancelación solo cuando el sondeo real es satisfactorio. No se contabilizan como aprobados.

La suite Flutter completa pasó: 127 pruebas aprobadas y una omitida de inferencia con pesos reales, reservada a CI. Se agrega la suite ABI a todas las plataformas de CI. La prueba de inferencia con pesos reales sigue siendo una comprobación independiente en CI; no se simula en el host local. La coordinación global de respaldos y servicios multimedia/mantenimiento siguen pendientes de migración.
