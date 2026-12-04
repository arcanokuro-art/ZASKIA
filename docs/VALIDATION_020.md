# Verificación del piloto 0.20.0+31

## Fallo original y causa fundamental

Revisión original: `4db9202fe5b9e4b3af0ade310876cfd6f57103f8`. El flujo Linux [47219347509](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47219347509) compiló, instaló y ejecutó inferencia GGUF simple, pero falló en la tarea real del agente. El artefacto `15781507548` mostró una decisión `final` con respuesta «{», sin ninguna llamada de herramienta. El ejecutor aceptaba cualquier respuesta no vacía como tarea completada. Por eso no existía `hello.txt`: los permisos y la herramienta de escritura nunca llegaron a ejecutarse. Evidencia conservada: [agent-native-before.json](evidence/agent-native-before.json).

La limpieza falló por separado al guardar la selección del motor mediante `path_provider`, sin binding inicializado y sin un archivo de estado temporal. Se añadió persistencia inyectable al harness real, que no necesita binding de interfaz; la prueba unitaria exige que las preferencias y el estado del motor permanezcan separados.

Una ejecución intermedia (47226270131) detectó que inicializar `TestWidgetsFlutterBinding` interceptaba el HTTP real de loopback y hacía fallar la carga después de 180 segundos. Se retiró ese binding; no se sustituyó el cliente HTTP por un mock. El estado inyectado evita la dependencia de plugins durante la limpieza.

## Cambios verificados por regresiones

El esquema de decisión enumera herramientas reales con sus argumentos completos y limita los hashes de reemplazo a versiones observadas mediante lectura. Los hashes inventados se rechazan; un archivo nuevo no admite expectedSha256. Se rechazan finales sin contenido significativo; las respuestas sin resultados de herramientas quedan como `answer_only`. No se interpretan como acciones realizadas. Una escritura obliga a una lectura independiente con el mismo SHA-256 antes de aceptar finalización. Errores de herramientas, verificaciones negativas y procesos fallidos no aportan evidencia de éxito.

La cancelación al ocultar/pausar la aplicación cierra permisos pendientes y revoca el token. Una aprobación tardía no puede restablecer el estado activo ni autorizar efectos. La prueba comprueba el estado persistido, la ausencia del archivo, el cierre del diálogo y el estado visible al regresar. El harness respeta el reloj virtual, la secuencia de estados de Flutter y los elementos construidos de forma diferida; no espera a que una animación indeterminada termine.

La prueba real mantiene el mismo Qwen 0.5B, revisión, checksum, objetivo, permisos y comprobaciones de archivo. El modelo genera las decisiones y las herramientas reales crean/leen el archivo. No se crea el resultado desde la prueba ni se sustituye esa integración por una simulación.

## Resultados de la revisión corregida

Código validado: `1ccfe267c707e8a4edb829b4f09b14cecdbfc4de`.

- [Auditoría 47261010015](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47261010015): análisis Dart sin errores, **93 pruebas Flutter y 7 Python aprobadas**. La integración nativa está omitida únicamente en esta suite general y se ejecutó expresamente en Linux; esa omisión no se cuenta como aprobación.
- [Linux 47261010062](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47261010062): compilación release, instalación DEB, arranque, dependencias enlazadas, inferencia GGUF simple, CPU de referencia y limpieza, inventario nativo y tarea real de archivo aprobados. Publicación piloto completada tras aprobar Android y auditoría de la misma revisión.
- [Android 47261010057](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47261010057): análisis, pruebas, compilación release ARM64, verificación de firma, inventario nativo y artefacto APK aprobados.

El artefacto `agent-native-evidence` **15806297039** contiene la prueba positiva con el mismo Qwen 0.5B original, no otro modelo. Tres decisiones reales: `files.write` → `files.read` → `final`; dos permisos aprobados; 11 bytes con contenido exacto `Hola ZASKIA`; SHA-256 de escritura y lectura `250218f962e5a20f4ed4b7a1d82554f9f926a4f463a0d8d4cbcce9699ea2de6d`. La prueba mantiene sus aserciones originales de archivo y aprobaciones. Evidencia versionada: [agent-native-after.json](evidence/agent-native-after.json).

Consulta inicial de Chat: 8,080 s en CI, con 7,761 s de carga y primera salida a 7,925 s. Ciclo de Agente: 5,381 s, conservando el mismo modelo cargado. Hardware de ese ensayo: Linux x86-64, AMD EPYC 9V74, cuatro núcleos disponibles, aproximadamente 16 GB de RAM. No son mediciones del equipo del usuario ni una certificación de 4 GB. La frase final del modelo es poco clara; los resultados de archivos son comprobables por separado. El ensayo certifica la integración de esta tarea, no la calidad general del modelo.

El `.deb` obtenido del artefacto `ZASKIA-Debian-amd64` 15806164335 se descargó y se verificó de nuevo: 22.008.116 bytes; SHA-256 `666f7a3856ad10cfd0bf4c70ef6feb7dc154cce3c417f03be3c0afa2303bf676`. Paquete `zaskia`, versión `0.20.0`, arquitectura `amd64`.

## Alcance de la evidencia

Las regresiones cubren decisiones estructuradas, FIFO, cancelación, límites de rutas y enlaces, permisos, versiones y respaldos, recuperación de tareas, habilidades desactivadas al importar, memoria, agenda visible, analista de solo lectura, MCP JSON/SSE, terminal sin alternativa no aislada, traducciones y UI de 360/1024 píxeles. El hardware de CI no certifica rendimiento ni memoria en dispositivos físicos de 4 GB.

El fixture de integración está fijado por revisión y SHA-256 y no se distribuye en los instaladores. La prueba exige que el mismo modelo siga cargado entre Chat y Agente. No certifica todos los modelos.

No se ejecutó Flutter localmente después de que la revisión automática bloqueara su arranque por un intento de acceso a metadatos de nube. Las validaciones Flutter se realizan en GitHub Actions; las siete pruebas Python se ejecutaron también localmente.

Las nuevas plataformas, firma/notarización de escritorio, dispositivos físicos, credenciales de servicios y auditoría completa de dependencias opcionales permanecen pendientes en IMPLEMENTATION_STATUS.md. La distribución piloto requiere todas las puertas de CI de la misma revisión. No se fusiona la rama ni se publica una versión comercial.


## Piloto publicado para revisión

[ZASKIA 0.20.0 — piloto Chat + Agente](https://github.com/arcanokuro-art/ZASKIA/releases/tag/v0.20.0-pilot-1ccfe267), prerelease no comercial de la revisión de código indicada. No se fusionó el PR. La versión estable anterior permanece intacta y el sufijo piloto no se ofrece como actualización estable.

- APK ARM64: 38.121.617 bytes; SHA-256 `a3f9377eea14b5b129ee7279757e46287159cecabf32b428e4baf33db7ba9c46`.
- DEB amd64: 22.008.116 bytes; SHA-256 `666f7a3856ad10cfd0bf4c70ef6feb7dc154cce3c417f03be3c0afa2303bf676`.
- Ambos checksums publicados en `SHA256SUMS.txt`; el publicador comprueba los digest de los assets antes de hacer visible el piloto.

Los cambios documentales posteriores no cambian los binarios; sus revisiones se distinguen expresamente de la revisión de código validada. La matriz de funciones pendientes permanece en IMPLEMENTATION_STATUS.md.
