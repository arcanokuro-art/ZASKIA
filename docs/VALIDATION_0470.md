# Validación 0.47.0

Rust prepara el plan de eliminación y ejecuta la limpieza que el usuario confirma. Conserva los patrones de carpetas de modelos administrados y respaldos propios, descarta enlaces y deduplica destinos contenidos. Registra identidad de cada carpeta o archivo y de sus antecesores; verifica todo el plan antes de comenzar y cada destino de nuevo antes de borrarlo. No promete una transacción global ni resistencia absoluta frente a otro proceso hostil que cambie rutas simultáneamente.

Cinco pruebas con directorios temporales cubren originales compartidos y vecinos preservados, rechazo de raíz/HOME/enlaces, enlaces internos que no se siguen, antecesores y destinos reemplazados, respaldo modificado, deduplicación y reintento. No se desinstaló ningún paquete real. Flutter conserva la confirmación, las rutas privadas de plataforma y la solicitud al gestor del sistema; en Linux la autorización del paquete sigue precediendo al borrado.

Se mantiene la limpieza de temporales de persistencia exclusivamente para archivos creados por la operación. El gestor también cancela y libera un arranque que termine después de cerrar su vista/instancia. Los controladores Flutter y las compilaciones se verifican mediante CI. Partes de importación/exportación permanecen en revisión.
