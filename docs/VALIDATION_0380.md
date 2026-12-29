# Validación 0.38.0

Coordinación de respaldos y archivo portable del agente migrados a Rust. Se conserva ZASKIA-1/2/3 y sus límites anteriores. El temporizador y la selección de rutas/opciones permanecen en Flutter. Las solicitudes de coordinación contienen rutas y opciones; no devuelven conversaciones completas al hilo UI.

Seis nuevas pruebas ABI aprobadas: exportación/restauración real con adjuntos y vecinos; selección de ajustes con rutas locales preservadas; fallo tardío que revierte ajustes/agente/conversaciones propias; asistentes/MCP/identidades inválidas rechazados antes de cambios; conversación ilegible que preserva respaldo completo; programación sin efectos de disco. Suite ABI combinada: 127 ejecutadas, 125 aprobadas y dos omitidas por namespaces bubblewrap no disponibles.

Las seis pruebas Flutter existentes de respaldos pasaron y el analizador Dart no encontró incidencias. Se agregan dos regresiones de la fachada de ajustes: las ediciones UI posteriores prevalecen sobre la restauración en curso y un fallo libera la cola de guardado. La suite completa pasó: 129 pruebas aprobadas y una omitida de inferencia real, que se verifica por separado en CI.

Rollback en proceso y mejor esfuerzo, con error explícito si no se puede revertir; no es una transacción resistente a caída ni una defensa formal frente a procesos hostiles del mismo usuario. Los datos del agente restaurados no obtienen autoridad y las tareas que estaban activas se importan interrumpidas.
