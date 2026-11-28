# Desinstalación — 0.17.1

Ajustes → Desinstalación abre una vista previa de las rutas y exige aceptar la pérdida permanente de datos. No se ejecuta la desinstalación al abrir la pantalla.

Debian: pkexec solicita autorización y dpkg --purge zaskia retira los archivos del paquete. Si la autorización o dpkg fallan, no comienza la limpieza. Después se detienen descargas, respaldos y motores administrados, se descarga el modelo y se eliminan las rutas del usuario. El cierre evita recrearlas. pkexec se declara como dependencia. Solo se limpia al usuario que inició la aplicación; otros usuarios tienen que limpiar sus propios datos.

Android: se detienen tareas y se borran las rutas indicadas antes de abrir la confirmación del desinstalador del sistema. Cancelar esa confirmación NO recupera los datos. La aplicación se cierra para evitar reescrituras. La compilación desactiva allowBackup. La desinstalación no puede realizarse silenciosamente.

La limpieza abarca el soporte y caché privados (y temporales privados en Android), motores administrados y los subdirectorios reconocidos de descargas/importaciones en las ubicaciones de modelos configuradas. Se incluyen los respaldos automáticos ZASKIA-<fecha>.zaskia de la carpeta de respaldos configurada. No se borra /tmp en Linux ni la raíz de una carpeta de modelos compartida. No se siguen enlaces simbólicos. Los fallos de borrado se muestran; no se afirma éxito completo ante un error.

No existe una garantía de borrar toda huella en el sistema: quedan fuera respaldos/exportaciones que el usuario guardó por separado, instaladores descargados, servicios independientes, datos de otros usuarios y copias del sistema o nube. Se indica expresamente en pantalla. No se hace borrado seguro forense de bloques SSD.

Pruebas: datos privados, caché, descargas parciales e importaciones, preservación de originales compartidos, enlaces simbólicos, rechazo de raíz, reintento y cambio de ancestro. No ejecutan dpkg ni desinstalan la aplicación del equipo de desarrollo. La confirmación real de Android y PolicyKit requiere comprobación manual en el dispositivo final.

Desde esta versión las cachés de pip, Hugging Face y Torch de los motores administrados se dirigen al almacenamiento de ZASKIA. Cachés compartidas creadas por versiones anteriores no se borran indiscriminadamente porque pueden pertenecer también a otros programas.
