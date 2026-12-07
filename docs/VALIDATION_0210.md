# Validación del piloto Rust 0.21.0+36

Código compilado y comprobado: `2ba8d048ea70b676bb0fb54c0b43b51c61d2d863`.
Rama existente: `codex/zaskia-workspace-rust-windows`. PR #2; no fusionado ni publicado comercialmente.

## Estado de esta revisión

| Plataforma | Ejecución | Estado |
|---|---|---|
| Linux Debian amd64 | [47757087908](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47757087908) | Aprobado: análisis, 106 pruebas Flutter, Rust, DEB instalado, controles nativos, GGUF real, CPU sin AVX/SSE4.2, limpieza de procesos y agente con escritura/lectura reales |
| Android ARM64 | [47757087891](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47757087891) | Aprobado: análisis, 106 pruebas Flutter de host, Rust ARM64, APK compilado, biblioteca empaquetada y certificado persistente verificado. Sin prueba física nueva |
| Windows x64 | [47757087964](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47757087964) | Aprobado: análisis, 106 pruebas Flutter, Rust, aplicación/motor CPU, arranque e inferencia GGUF real. Job Object y prueba de muerte del host aprobados. Sin prueba física nueva de controles por puntero |

Los commits posteriores que solo guardan documentación y evidencias no cambian el ejecutable. La suite general omite el fixture neural cuando no hay pesos; Linux lo ejecuta por separado y aprueba la tarea real. Ninguna de las tres ejecuciones creó una publicación comercial.

## Descargas

Los artefactos se descargan como ZIP desde GitHub y contienen el paquete/aplicación de esta misma revisión; pueden requerir iniciar sesión y caducan según la retención de Actions.

- [Linux Debian amd64 (.deb y SHA-256)](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47757087908/artifacts/16032272729)
- [Android ARM64 (APK firmado)](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47757087891/artifacts/16033275857)
- [Windows x64 portable](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47757087964/artifacts/16033535727)

## Evidencia real

- [Informe completo del agente](evidence/agent-native-0210.json): estado completed; files.write y files.read ejecutados con dos aprobaciones del harness y contenido exacto Hola ZASKIA; SHA-256 coincidente `250218f962e5a20f4ed4b7a1d82554f9f926a4f463a0d8d4cbcce9699ea2de6d`; mismo modelo todavía cargado.
- [GGUF y ciclo de vida Rust en Linux](evidence/rust-provider-0210-linux.json): inferencia mediante API local y proceso creado por Rust, descarga de memoria, muerte del host y recogida del proceso huérfano.
- [GGUF y ciclo de vida Rust en Windows](evidence/rust-provider-0210-windows.json): inferencia real con Qwen de prueba, cierre explícito y cierre del motor al matar el host que posee el Job Object.
- [Inventario de ejecuciones y artefactos](evidence/validation-0210.json), [auditoría Linux](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47757087908/artifacts/16032732111), [auditoría Android](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47757087891/artifacts/16033580021) y [evidencia Windows](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47757087964/artifacts/16033506569).

El agente tardó 4.624 s en esta tarea pequeña sobre el equipo virtual de CI (AMD EPYC, 4 procesadores utilizables y unos 16 GB de RAM). Es evidencia de funcionamiento, no una comparación de rendimiento con la laptop del usuario ni una certificación de 4 GB.

## Comprobaciones locales

- Cinco pruebas del núcleo Rust y una del ABI anterior, conservado para compatibilidad.
- Clippy sin advertencias para el núcleo/puente. Comprobación de tipos del núcleo contra `x86_64-pc-windows-msvc`; esto no sustituye ejecutar Windows.
- Veinticuatro fixtures de la ABI real: metadatos GGUF y paquetes, shards ausentes y rutas de unidad/enlaces, límites, contexto Unicode, protocolo del agente, rangos enteros exactos, HTTP/SSE fragmentado, cancelación, redirecciones, permisos y claves solamente en memoria. Son pruebas de protocolo/archivos; no son inferencia GPU.
- Siete pruebas Python existentes aprobadas.
- Inventario de 27 crates externos resueltos, con copias y hashes de sus textos de licencia, además de LICENSE-MIT, LICENSE-APACHE y COPYRIGHT de Rust std/toolchain y registro de rustc 1.85.1. No equivale a una certificación legal del producto.

## Fallos investigados, sin omitir pruebas

1. `2344c29`: una lectura interrumpida del socket podía tratarse como desconexión. El transporte reintenta `Interrupted` respetando plazo/cancelación. La integración posterior registró 15 lecturas interrumpidas en Linux y terminó correctamente; Windows registró cero. No se sustituyó la conexión real Dart/Rust por un mock.
2. `22ec498`: GGUF real y gestión de proceso aprobaron, pero el agente respondió `answer_only` sin crear el archivo. Se identificó el reordenamiento de propiedades del esquema por serde_json. La regresión demuestra que el binario anterior enviaba `arguments, reason, tool, type`; se preserva el orden original del esquema que se convierte en gramática. La tarea real sigue siendo obligatoria.
3. La suite completa en Windows reveló supuestos POSIX en fixtures: barras, nombres 8.3 frente a rutas canónicas y basename. Se corrigieron esas expectativas, manteniendo los asserts de borrado/cancelación y preservación de archivos vecinos/enlaces. La limpieza real de `.part` administrados se normaliza con el contexto de rutas de Windows.
4. La preparación asíncrona de dos fixtures `testWidgets` dejó I/O real fuera de `tester.runAsync`. Se resolvieron las rutas sincrónicamente, como el resto de ese fixture, conservando todos los asserts. No se omiten los dos casos.
5. `36a26cb`: la inferencia real y el cierre del motor aprobaron, pero `pgrep` detectó un zombi tras matar deliberadamente su host en el contenedor. El harness actúa como subreaper de su propio árbol y recoge el motor con `waitpid`. Se conserva el rechazo estricto de cualquier `llama-server` restante. No se cambia la política del agente ni se oculta un proceso vivo.

## Alcance funcional y límites

Se conserva Flutter para la interfaz. Rust posee ahora inspección, compatibilidad/memoria, contexto, búsqueda, validación de decisiones/argumentos y proceso/streaming de GGUF de escritorio. El objetivo de mover toda la lógica a Rust aún no está cerrado: coordinación, persistencia, descargas, servicios de documentos/asistentes, ciclo/herramientas del agente y el transporte JNI Android todavía tienen código Dart. El detalle está en [RUST_MIGRATION.md](RUST_MIGRATION.md).

EXL2, EXL3, MLX, AWQ y GPTQ tienen reconocimiento acotado de paquetes y conexión de texto con motores locales ya iniciados. No se empaquetan sus motores ni se afirma inferencia comprobada con esos pesos. Faltan pruebas con backend, modelo, plataforma y hardware compatibles; no hay GPU de esos motores ni equipo MLX certificado en este entorno. Los formatos futuros/desconocidos, modelos de imagen/audio/vídeo y toda arquitectura nueva requieren adaptadores específicos.

El servidor externo administra la carga y memoria de sus modelos. ZASKIA no los descarga, cambia por ruta arbitraria o instala código al conectar; únicamente solicita un identificador anunciado por el servidor. Cerrar la conexión no garantiza que todo servidor externo detenga inmediatamente su cálculo. No hay credenciales persistidas por el nuevo adaptador. Los permisos/aislamiento del agente anterior y sus verificaciones de escritura/lectura se conservan.

Los backends pesados siguen siendo opcionales. La compilación/prueba con un modelo pequeño no certifica rendimiento ni ejecución de cualquier modelo en 4 GB. Android necesita comprobación física adicional. No se atribuye una mejora de velocidad porcentual a Rust sin una comparación equivalente.
