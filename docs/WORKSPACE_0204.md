# Interfaz de trabajo 0.20.4+35

Continuación sobre 75311a5, misma rama y PR #2. No se modifica el núcleo de inferencia, los formatos persistidos, el aislamiento ni las autorizaciones.

## Componentes

- `workspace_commands.dart`: punto común de despacho para menú, atajos y navegación.
- `desktop_menus.dart`: Archivo, Edición, Ver y Ayuda. Acciones existentes de conversaciones, edición, configuración, búsqueda, paneles y pantalla completa. No se añaden entradas decorativas sin implementación.
- `work_mode_switch.dart`: selector Chat/Agente centrado en el área principal.
- `workspace_welcome.dart`: saludo y compositor juntos; la conversación activa mantiene el compositor abajo.
- `chat_screen.dart`: shell persistente y navegador interior. Las pantallas de modelos, asistentes, descargas, multimedia y configuración ya no reemplazan la navegación exterior. Los diálogos conservan sus resultados; los borradores se mantienen al regresar.
- `shell_strings.dart`: cinco traducciones secundarias para los nuevos menús; español por defecto. Sin nuevas dependencias de ejecución.

El escritorio no usa transiciones móviles entre secciones. El panel principal tiene borde y esquinas suaves. Se conservan el logotipo, avatar, icono de aplicación y colores oficiales. El selector de modelo queda junto al cuadro de escritura. El tamaño de texto elegido por el usuario no se sobrescribe.

## Controles de ventana y evidencia requerida

La prueba nativa encontró `No Overlay widget found` al pasar el cursor por los controles: el frame se construía fuera del Overlay del Navigator. El frame proporciona ahora su propio Overlay para tooltips y menús. La regresión reproduce MaterialApp.builder, mueve un puntero de tipo mouse y separa pointer-down/pointer-up por un frame antes de abrir el menú. Los encabezados de menú usan MenuAnchor con control explícito, en lugar de depender de apertura por foco. Los atajos envuelven el Overlay completo para funcionar también con un menú abierto. GTK despacha minimizar fuera del callback de puntero. La banda de redimensionado no intercepta los controles de ventana. Se mantiene arrastre, maximizar/restaurar, pantalla completa y cierre normal. Un puente GTK reconcilia el evento de liberación del puntero que el gestor de ventanas puede retener durante el arrastre/redimensionado, antes de aceptar una nueva pulsación. El botón Atrás del sistema se delega al navegador interior para conservar el comportamiento de Android. Win32 conserva su implementación separada y admite F11.

`tool/test_desktop_interactions.py` exige un gestor de ventanas real (Openbox sobre Xvfb/X11), pulsa los controles y comprueba WM_STATE/EWMH, arrastre, tamaño, pantalla completa y cierre del proceso. Un mock del canal no sustituye esta prueba. Las capturas están separadas de las pruebas de interacción.

Esta prueba no reproduce GNOME/Wayland ni el hardware del usuario. No se atribuye todo el fallo reportado a una única causa sin reproducción en ese entorno. No se certifican fluidez ni consumo de RAM en su equipo por aprobar CI. Las herramientas del agente conservan sus pruebas reales GGUF.

Las acciones remotas o exclusivas de ChatGPT no forman parte de esta interfaz local. Se toma su organización como referencia, con código y recursos de ZASKIA. macOS mantiene su decoración nativa; Android no muestra controles de escritorio.

Validación de código `830c7e13a990a64c7992e2372bbffba47cd7090a`: Linux, Android y Windows aprobados. Detalles, capturas, límites y descargas en VALIDATION_0204.md. El menú nativo crea un proyecto real y Ctrl+N crea otro; la prueba comprueba archivos `projects/<id>/project.json` y exige que exista el proyecto inicial.
