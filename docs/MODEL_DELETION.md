# ZASKIA 0.19.3 — eliminación de modelos locales

Mis IA y la biblioteca completa permiten eliminar un archivo local con confirmación de ruta y tamaño. Solo se elimina ese archivo; no se borran directorios ni conversaciones. Si está seleccionado se descarga de memoria y se limpia la selección. Los registros de descarga asociados se retiran para permitir descargar de nuevo. Se rechazan descargas activas y generaciones en curso.

El escaneo deduplica rutas canónicas para carpetas superpuestas y alias. Archivos distintos se conservan aunque tengan el mismo nombre interno; las tarjetas muestran el nombre real del archivo. No se deduplica por nombre ni tamaño, porque pueden ser modelos diferentes.

Pruebas: confirmación y cancelación con archivos temporales, conservación de vecinos, retirada del registro de descarga y catálogo con alias de ruta.
