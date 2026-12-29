# Piloto 0.23.0+38 — ajustes, asistentes y respaldos

Código comprobado: `f3207ca9d4fcf04c32a7bb755ea18392c5526247`. Base preservada: `1208a527e40cc12c129cf06f0cd68d16e20d5285` (0.22.0). Misma rama y PR #2, sin fusión ni publicación comercial.

## Descargas de prueba

- [Android ARM64 APK firmado](https://github.com/arcanokuro-art/ZASKIA/actions/runs/49078124804/artifacts/16660963390)
- [Linux Debian amd64](https://github.com/arcanokuro-art/ZASKIA/actions/runs/49078124810/artifacts/16661267107)
- [Windows x64 portable](https://github.com/arcanokuro-art/ZASKIA/actions/runs/49078130303/artifacts/16660774095)
- [macOS Apple Silicon](https://github.com/arcanokuro-art/ZASKIA/actions/runs/49078124818/artifacts/16661816401)
- [macOS Intel](https://github.com/arcanokuro-art/ZASKIA/actions/runs/49078124818/artifacts/16662060955)

Las cuatro plataformas y ambas arquitecturas macOS aprobaron. Los artefactos están ligados al código comprobado indicado arriba.

## Matriz de validación

| Plataforma | Ejecución | Verificación |
|---|---|---|
| Linux Debian amd64 | [49078124810](https://github.com/arcanokuro-art/ZASKIA/actions/runs/49078124810) | Análisis, 108 pruebas Flutter, 33 fixtures ABI, instalación, controles nativos, GGUF real, CPU sin AVX/SSE4.2, limpieza de procesos y agente de archivos |
| Android ARM64 | [49078124804](https://github.com/arcanokuro-art/ZASKIA/actions/runs/49078124804) | Análisis, 108 pruebas Flutter de host, 33 fixtures ABI, Rust ARM64, APK y firma persistente verificada; sin nueva prueba física |
| Windows x64 | [49078130303](https://github.com/arcanokuro-art/ZASKIA/actions/runs/49078130303) | Análisis, 108 pruebas Flutter, build/arranque, GGUF real y cierre del motor al morir el host |
| macOS Apple Silicon e Intel | [49078124818](https://github.com/arcanokuro-art/ZASKIA/actions/runs/49078124818) | Por arquitectura: 108 pruebas Flutter, 33 fixtures ABI, build, GGUF real antes de firma sandbox-inherit, limpieza del motor/wrapper y arranque de bundle firmado ad hoc |

La suite general omite el fixture neural sin pesos; Linux lo ejecuta por separado y aprueba. No se omiten los casos nuevos de respaldos ni se sustituyen por simulaciones. La prueba macOS de ABI antes de firma y el arranque del bundle firmado son controles separados; la carga interactiva desde la app sandboxed sigue sin prueba manual nueva.

[Inventario y hashes](evidence/validation-0230.json) · [Informe original del agente](evidence/agent-native-0230.json). El agente creó y leyó `hello.txt` con contenido exacto Hola ZASKIA, dos permisos y SHA-256 coincidente, manteniendo el mismo modelo cargado. La tarea duró 4.443 s en CI AMD EPYC con cuatro cores utilizables y ~16 GB de RAM; no es una comparación de rendimiento con la laptop del usuario ni certificación de 4 GB.

Los commits posteriores de documentación no modifican los ejecutables. Los ZIP de Actions pueden requerir iniciar sesión y caducan según la retención registrada; no se ha creado un release comercial.

## Cambios verificables

- `preferences.rs`: valores predeterminados, normalización de tipos/rangos, selección de idioma/tema, perfiles y lectura/guardado de ajustes. JSON existente conservado, campos desconocidos descartados como antes. `AppSettings` mantiene notificaciones de Flutter y la cola/fachada.
- `assistants.rs`: presets existentes, validación, lectura/guardado y fusión no destructiva. Colisiones de ID generan sufijos y restauraciones idénticas se deduplican. Las conversaciones conservan su snapshot de instrucciones y no se reasigna su asistente automáticamente.
- `persistence.rs`: archivos JSON privados, máximo 4 000 000 bytes por registro y ABI; temporales aleatorios exclusivos, flush/sync y rename en la misma carpeta. Permisos 0600 para nuevos archivos en Unix. Un fallo antes de commit conserva el anterior y elimina el temporal. Rechaza enlaces en el archivo final. No es un almacén de credenciales ni una prueba formal contra procesos hostiles simultáneos del mismo usuario. No se registran estas operaciones como herramientas del agente.
- Respaldo gzip `ZASKIA-2`: asistentes, ajustes, conversaciones y adjuntos incluidos. Lectura `ZASKIA-1` conservada. La UI permite optar por importar asistentes y ajustes de forma independiente; importar no sobrescribe perfiles existentes ni activa permisos/automatizaciones. Los archivos de respaldo siguen siendo datos sensibles sin cifrado.
- El temporal del respaldo usa carpeta aleatoria en lugar de sobrescribir un nombre predecible `destino.tmp`. La vista previa de desinstalación reconoce temporales de respaldo interrumpidos con el patrón propio y solo contenido archive, conservando carpetas con archivos ajenos. Una restauración fallida elimina las conversaciones que acaba de crear; si se intentaron aplicar ajustes, intenta devolver el snapshot previo. Un error del filesystem durante rollback sigue siendo un bloqueo real y no una garantía ACID.

La lectura de respaldos usa buffers de bytes compactos y la exportación cuenta los bytes reales de los adjuntos por bloques, conservando los límites de 64/32 MiB incluso si un archivo crece durante la lectura. No se atribuye una reducción porcentual de RAM sin medir.

## Pruebas

Local: 33 fixtures sobre la ABI real de producción y siete Python existentes aprobados; Clippy sin advertencias. Los nuevos casos comprueban ajustes antiguos, rangos/tipos, persistencia, conservación ante fallo, rechazo de enlace final, fusión y deduplicación de asistentes. Flutter añade restauración optativa de asistentes tras borrar el original, colisiones, archivos antiguos, archivo vecino preservado, archivo inválido sin efectos y fallo real de persistencia con rollback y posterior restauración exitosa. No sustituye inferencia por fixtures. Además, [500 entradas con semilla fija](evidence/preferences-0230-local.json) comprobaron invariantes de tipos/rangos y límites UTF-16 sobre la ABI de producción; se registra el hash de la biblioteca local. Ese experimento no es una prueba de paridad exhaustiva con Dart ni inferencia neural.

## Límites

El respaldo NO es copia integral del equipo: no incluye pesos de modelos, motores, carpetas de trabajo externas, catálogo completo de habilidades/MCP/calendarios o historial independiente de tareas del agente. No restaura rutas de dispositivo ni programación de respaldos desde ajustes. La compresión, copia de adjuntos y coordinación del respaldo todavía son Dart.

La migración total sigue pendiente: proyectos, descargas, catálogo persistente, coordinación/ciclo/herramientas del agente y transporte JNI Android, entre otros. PDF Windows/macOS, inferencia real EXL2/EXL3/MLX/AWQ/GPTQ, pruebas físicas y certificación de 4 GB siguen abiertos. macOS conserva firma ad hoc y sandbox; Developer ID/notarización y revisión comercial no se inventan. Fecha objetivo 2027-01-01 según `RELEASE_PLAN_2027.md`.
