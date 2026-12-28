# Validación 0.41.0

Persistencia de galería y transformaciones de flujos API migradas a Rust. Flutter conserva DTO y selección de rutas. Los registros se publican con temporales exclusivos y se omiten entradas corruptas/enlazadas al listar. Sustitución de marcadores conserva tipos numéricos y limita profundidad. No se ejecutaron modelos ni se generó contenido multimedia durante estas pruebas.

Compilación release y cargo check offline aprobados. Cinco pruebas ABI nuevas de galería/flujos y ocho de recursos/métricas aprobadas. Las pruebas unitarias Rust pasaron. Flutter no está instalado en el entorno reiniciado; la validación de interfaz queda a cargo de CI. El transporte multimedia y la instalación de motores siguen pendientes.
