# Ajustes y formularios — 0.20.1+32

## Cambios solicitados

La configuración deja de ser una única lista de tarjetas grandes. En ventanas de 900 píxeles o más tiene navegación lateral, búsqueda, categoría activa y un panel de contenido con desplazamiento independiente. En anchos menores usa un selector de categoría y acceso a Ayuda sin exigir dos columnas estrechas.

Las categorías conservan las funciones existentes: General (idioma e inicio), Apariencia, Conversación y memoria, Modelos y almacenamiento, Motores y conexiones, Rendimiento y energía (perfiles y equipo), Permisos y privacidad, Respaldos y datos, Actualizaciones y Diagnóstico. La desinstalación sigue disponible dentro de Respaldos y datos. No se cambian motores ni permisos.

Se elimina Idioma de las respuestas de la interfaz, de los ajustes admitidos y del constructor de contexto del chat. Las preferencias antiguas o importadas con responseLanguage se descartan al validar; ya no fuerzan un idioma de generación. El idioma de la interfaz y sus seis opciones se conservan.

Los selectores de Ajustes tienen etiqueta y control en una fila cuando hay espacio, y se apilan al reducir el ancho o ampliar el texto. Los apartados usan encabezados y divisores, sin grandes tarjetas anidadas. Las opciones avanzadas conservan acceso a parámetros de ejecución.

## Ayuda acordada

Menú al pie del lateral (botón accesible en ventanas estrechas): Centro de ayuda, Solucionar problemas, Notas de la versión, Atajos de teclado, Informar de un error y Acerca de ZASKIA/licencias. Las instrucciones básicas son locales; las notas abren Releases. El reporte muestra primero el diagnóstico y permite exportarlo o abrir GitHub; no envía nada automáticamente y respeta el permiso de red.

No se añaden las propuestas que el usuario dejó para el futuro: asistente de comprobación del equipo, diagnóstico automático, sugerencias, búsqueda de artículos ni nuevos asistentes de configuración.

## Texto y controles

FormLabel es un componente reutilizable de distribución: la etiqueta ocupa su propia altura y deja 10 píxeles antes del control, además de separación vertical exterior. Se utiliza en Gestor de motores, Configuración de ejecución, Estudio multimedia, edición de asistentes y habilidades. Los botones agrupados tienen espacio entre filas. El tema admite varias líneas de ayuda y error. Se conservan los tamaños elegidos por el usuario, los recursos oficiales y blanco/obsidiana/cian.

## Verificación

La revisión inicial aprobó análisis Dart, 98 pruebas Flutter y 7 Python. Las regresiones prueban navegación entre categorías, ausencia del idioma de respuesta, descarte de preferencias antiguas, menú de Ayuda sin opciones futuras y anchos 360/768/1366 con texto a 1,8 en francés. En los campos de motores se mide la separación entre etiqueta y control. Se mantienen todas las pruebas existentes y la tarea nativa GGUF de escritura/lectura.

Las capturas de la app Debian instalada se generan en CI dentro de Xvfb con datos temporales y red deshabilitada. Son evidencia para revisión visual, no sustituyen aserciones semánticas ni pruebas físicas de tablet. El entorno local de trabajo impidió abrir sockets de escritorio; no se intentó eludir esa restricción. La captura de la app instalada de la revisión `133a8033f9ea5be50d40071bb89724b787806347` se revisó visualmente: categorías General y Apariencia, menú Ayuda y Gestor de motores con etiquetas separadas. Artefacto `ui-layout-evidence` 15810166828, flujo Linux 47268867824.

![Ajustes](evidence/ui-0201-settings-general.png)

![Ayuda](evidence/ui-0201-settings-help.png)

![Motores](evidence/ui-0201-engine-manager.png)

## Resultado final y descargas

Código de los instaladores: `133a8033f9ea5be50d40071bb89724b787806347`. [Auditoría 47268867513](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47268867513): análisis sin errores, 98 pruebas Flutter y 7 Python aprobadas. [Linux 47268867824](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47268867824): compilación, instalación, capturas, inferencia real y agente de archivos aprobados. [Android 47268867554](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47268867554): compilación ARM64, pruebas y firma aprobadas.

La tarea GGUF real mantuvo el mismo modelo cargado, creó y leyó hello.txt con dos permisos y contenido exacto. Evidencia: [agent-native-0201.json](evidence/agent-native-0201.json). No se cambió el fixture ni se omitió la prueba para validar esta interfaz.

[Piloto 0.20.1 con DEB y APK](https://github.com/arcanokuro-art/ZASKIA/releases/tag/v0.20.1-pilot-133a8033). DEB de 22.084.868 bytes, SHA-256 `affbd7d7858877c26ffba01253e5b36f937d8eef8f35175b475b1e6773c5f67f`; APK de 38.318.225 bytes, SHA-256 `389971443f357272d96c545285067f33403324d76088ff31c296caff15f605e1`. Se conserva la firma/identificador y se incrementa a 0.20.1+32. No se fusionó la rama ni se publicó comercialmente.

Los commits documentales posteriores no cambian estos instaladores. Las pruebas físicas en todos los dispositivos siguen pendientes; esta revisión valida la distribución observada y las regresiones descritas, sin certificar cada pantalla o combinación posible de hardware.
