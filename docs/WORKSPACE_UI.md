# Interfaz de escritorio: navegación y ventana

Continúa 8c3490fb en la misma rama, sin reescribir motores, almacenamiento ni permisos.
Referencia visual aportada por el usuario: distribución de la aplicación ChatGPT;
implementación original Flutter, sin copiar sus recursos ni código.

- `lib/shell/workspace_rail.dart`: destinos principales con etiquetas accesibles.
- `lib/chat/chat_navigation.dart`: historial y carpetas con desplazamiento independiente.
- `lib/shell/desktop_frame.dart`: controles de ventana, arrastre y doble clic para maximizar.
- `tool/configure_desktop_frame.py` y `configure_windows_frame.py`: canales GTK/Win32
  aplicados al generar los runners. Sin nuevas dependencias de ejecución.
- Inicio simplificado; los accesos multimedia permanecen y explican sus requisitos mediante tooltip.
- Selector explícito Chat/Agente; en ventanas pequeñas utiliza iconos con tooltip.
- Android conserva la ventana del sistema y el menú temporal; macOS conserva decoración nativa.
- Español predeterminado y los seis idiomas permanecen. Colores oficiales y avatar conservados.

La inicialización de los controles se confirma antes de mostrar la barra Flutter.
Un runner sin canal conserva su decoración nativa. Cerrar usa el evento normal del sistema.
Las comprobaciones reales GGUF y de tarea de archivos continúan en CI;
la tarea de archivos y capturas se habilitan también en esta rama.

No se certifica rendimiento en dispositivos de 4 GB por un cambio visual.
Validación de compilación y pruebas: consultar los jobs de la revisión concreta.
No se ha fusionado ni publicado una versión comercial.
