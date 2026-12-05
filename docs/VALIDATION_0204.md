# Validación del escritorio 0.20.4+35

Código compilado y comprobado: `830c7e13a990a64c7992e2372bbffba47cd7090a`.
Los commits posteriores que incorporan esta página y evidencias no cambian el ejecutable.
Rama: `codex/zaskia-workspace-rust-windows`. PR #2 existente; sin fusión ni publicación comercial.

| Plataforma | Ejecución | Resultado y alcance |
|---|---|---|
| Linux Debian amd64 | [47573475181](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47573475181) | Aprobado: análisis sin incidencias, 105 pruebas Flutter; DEB instalado/arranque; Rust; controles nativos y menú; inferencia real GGUF y CPU sin AVX/SSE4.2; agente con archivos reales. |
| Android ARM64 | [47573475188](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47573475188) | Aprobado: análisis, pruebas Flutter, Rust ARM64, APK compilado y certificado persistente verificado. Sin prueba física nueva de tablet. |
| Windows x64 | [47573475262](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47573475262) | Aprobado: aplicación, Rust y motor CPU compilados; ejecutables arrancan. No es una prueba de inferencia GGUF ni de los controles por puntero en Windows. |

Siete pruebas Python aprobadas localmente. Rust: una prueba aprobada en los flujos correspondientes. El test GGUF se omite en la suite general sin fixture y se ejecuta por separado con pesos reales; esa ejecución también aprobó.

## Interacciones nativas reales

Openbox sobre Xvfb/X11, aplicación Debian instalada, datos privados temporales y red desactivada:

1. Pasar el cursor sobre el control y minimizar; se exige `WM_STATE Iconic`.
2. Restaurar, maximizar/restaurar mediante estado EWMH.
3. Arrastrar la ventana y comprobar cambio de posición.
4. F11 entra y sale de pantalla completa.
5. Cambiar tamaño a 1100×700.
6. Abrir Archivo y pulsar Nuevo chat; se exige un nuevo `projects/<id>/project.json` real.
7. Ctrl+N genera otra conversación real.
8. Cerrar con el botón de ventana; salida normal del proceso, sin excepción de Overlay.

Evidencia: [window-interactions-0204.json](evidence/window-interactions-0204.json).
La prueba exige un proyecto inicial; no usa archivos prefabricados para simular la creación.

## Causas encontradas y correcciones

- El frame estaba fuera del Overlay del Navigator. Un tooltip al pasar el cursor producía `No Overlay widget found`. Se aporta Overlay propio y regresión que reproduce MaterialApp.builder.
- El traspaso de captura al gestor de ventanas durante arrastre/redimensionado podía dejar una liberación de botón pendiente en Flutter. Un puente GTK por ventana reconcilia ese evento antes de una nueva pulsación; no intercepta otras aplicaciones.
- Los encabezados usan apertura explícita mediante MenuAnchor. La regresión separa pulsar/soltar por un frame y verifica elementos interactuables; los atajos envuelven también las entradas emergentes del Overlay.
- Las pantallas completas superpuestas se sustituyen por navegación interior persistente y sin transiciones móviles en escritorio. Se conserva Atrás del sistema y el borrador.
- La primera comprobación nueva de persistencia buscaba una ruta equivocada. Se corrigió contra el formato real de ProjectStore y se añadió la exigencia del proyecto inicial. Los fallos previos no se cuentan como aprobaciones.

## Agente real

[agent-native-0204.json](evidence/agent-native-0204.json): estado completed, files.write crea hello.txt con contenido exacto Hola ZASKIA; files.read lo vuelve a leer, hashes coinciden, dos permisos autorizados por el harness y el mismo modelo sigue cargado. No se cambiaron las pruebas originales ni los permisos de herramientas.

## Capturas nativas revisadas

![Oscuro](evidence/ui-0204-dark.png)
![Claro](evidence/ui-0204-light.png)
![Tablet](evidence/ui-0204-tablet.png)
![Menú real](evidence/ui-0204-file-menu.png)

Sin solapamientos observados en estas vistas. Son capturas de la aplicación instalada, no maquetas.

## Descargas de la revisión comprobada

GitHub entrega los artefactos comprimidos en ZIP y requiere iniciar sesión:

- [Linux Debian amd64 (.deb)](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47573475181/artifacts/15955815864)
- [Android ARM64 (APK firmado)](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47573475188/artifacts/15955521325)
- [Windows x64 portable](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47573475262/artifacts/15955436480)

## Límites

GNOME/Wayland, la sesión concreta del usuario y dispositivos físicos adicionales no se comprobaron. No se garantiza fluidez, ausencia de cualquier fallo ni ajuste de cualquier modelo en 4 GB por aprobar CI. macOS conserva decoración nativa; Android no muestra controles de escritorio. Los motores, almacenamiento y restricciones del agente permanecen vigentes. Las capacidades pendientes de la hoja de ruta no se declaran terminadas por este rediseño.
