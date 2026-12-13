# Validación 0.22.0+37

Código comprobado: `249444fe6ac411479fb08e42b1f0a7ae0bd938a5`. Las cuatro plataformas aprobaron. Los commits posteriores de documentación no cambian los ejecutables. PR #2 abierto, sin fusión ni publicación comercial.

| Plataforma | CI aprobado | Evidencia |
|---|---|---|
| Linux Debian amd64 | [47775869673](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47775869673) | Análisis, 106 pruebas Flutter, 29 fixtures ABI, instalación DEB, controles de ventana, GGUF real, CPU sin AVX/SSE4.2, limpieza y agente real de archivos |
| Android ARM64 | [47775869640](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47775869640) | Análisis, 106 pruebas Flutter de host, 29 fixtures ABI, Rust ARM64, APK firmado y certificado persistente verificado; sin nueva prueba física |
| Windows x64 | [47775878650](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47775878650) | Análisis, 106 pruebas Flutter, build y arranque, inferencia GGUF real, unload y cierre del motor al matar el host |
| macOS Apple Silicon | [47775869617](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47775869617) | 106 pruebas Flutter, 29 fixtures ABI, bundle ARM64, inferencia GGUF real antes de firma sandbox-inherit y cierre del motor real y wrapper al morir el host; arranque del bundle firmado ad hoc |
| macOS Intel | [47775869617](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47775869617) | Mismos controles, build x86_64 y prueba real sobre runner Intel |

La suite general omite un fixture cuando no hay pesos; Linux lo ejecuta por separado con GGUF real y aprueba. Los controles UI macOS tienen pruebas de widgets y arranque de bundle, no una prueba física de puntero ni de carga de modelo desde el selector sandboxed.

## Descargas de prueba

GitHub entrega archivos ZIP y puede exigir iniciar sesión. Retención de Actions hasta marzo de 2027 según el inventario; no son releases comerciales.

- [Linux Debian amd64](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47775869673/artifacts/16039399444)
- [Android ARM64 APK firmado](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47775869640/artifacts/16040463080)
- [Windows x64 portable](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47775878650/artifacts/16040887470)
- [macOS Apple Silicon](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47775869617/artifacts/16040539741)
- [macOS Intel](https://github.com/arcanokuro-art/ZASKIA/actions/runs/47775869617/artifacts/16041252867)

[Inventario con hashes de artefactos e informes GGUF](evidence/validation-0220.json). [Informe original de agente](evidence/agent-native-0220.json): `completed`, `files.write` y `files.read`, contenido exacto Hola ZASKIA, dos permisos y SHA-256 coincidente. Misma instancia del modelo cargada. Duración 6.478 s en CI AMD EPYC con cuatro cores utilizables y ~16 GB de RAM; no es una prueba del equipo del usuario ni mejora porcentual respecto de la versión anterior.

## Cambios

- Descubrimiento de biblioteca en Rust: raíces explícitas, nombres canónicos, deduplicación, exclusión de parciales/enlaces y límites 64 raíces / 100 000 entradas / 20 000 archivos / 64 niveles. No inspecciona tensores ni importa archivos durante un recorrido. El catálogo persistente incremental sigue vigente.
- Fragmentación y recuperación documental a Rust: BM25 local, términos Unicode/bigramas CJK, frecuencia por fragmento, hasta 64 términos de consulta, desempate estable por orden de origen y presupuesto UTF-16 sin partir caracteres. Conserva página/líneas; no prueba que toda afirmación del modelo sea cierta. Producción consulta fuera del isolate gráfico.
- Caché RAM adicional de prompts inactivos desactivada en el motor integrado (`--cache-ram 0`), con CLI verificada en la revisión fijada. Esto no desactiva el KV activo ni certifica RAM total de 4 GB.
- Matriz macOS Apple Silicon/Intel, motor CPU/Accelerate fijado, bridge Rust y controles NSWindow. App Sandbox conservado; wrapper C termina y recoge el motor al perder su pipe del host. Firma ad hoc, sin notarización/Developer ID. Prueba real de ABI antes de firmar los hijos con sandbox-inherit, arranque firmado por separado; pendiente la prueba manual completa de carga elegida desde la app sandboxed.

## Verificación local

29 fixtures ABI de producción, cinco pruebas del núcleo y una del ABI anterior, Clippy sin advertencias y siete pruebas Python existentes. No se atribuyen estos resultados a inferencia EXL2/EXL3/MLX/AWQ/GPTQ. El descubrimiento general `unittest discover -s tool` intenta además arrancar Openbox; falló por no estar instalado localmente. La prueba gráfica real se conserva en el trabajo Debian con Openbox/Xvfb.

[Microbenchmark local](evidence/rust-services-0220-local.json): revisión 6d29479, cinco repeticiones, 1024 archivos pequeños y 1024 fragmentos (~1.13 MB UTF-8). Medianas 2.05 ms de recorrido y 36.70 ms de recuperación; máximo RSS ~20.7 MB del harness completo Python+FFI. Incluye serialización y no es una comparación con Dart ni inferencia neural, prueba de calidad general o certificación de hardware de 4 GB.

## Fallos conservados / correcciones

- Imagen retirada macos-14: el trabajo no llegó a compilar. Se cambió a macos-15 ARM64, manteniendo macos-15-intel separado.
- Revisión 6d29479, Windows run 47775166869: 104 pruebas pasaron y dos detectaron el prefijo verbatim `\\?\` de canonicalize frente al contrato de rutas Dart. Se corrige solo la representación DTO; las comprobaciones del filesystem conservan la ruta canónica completa. Los asserts originales de descubrimiento y ajustes permanecen.
- Misma revisión, macOS ARM64 run 47775160081: tres pruebas detectaron que el frame no se inicializaba en macOS y una detectó rechazo del alias /var durante borrado. Se conecta NSWindow al frame existente y se fijan rutas canónicas durante la vista previa de desinstalación. La fixture usa su raíz física; se mantienen los asserts de borrado, preservación de archivos vecinos y rechazo de ancestro sustituido por enlace. No se desactiva la suite ni el App Sandbox.

## Límites abiertos

Migración total a Rust pendiente; extracción PDF Windows/macOS pendiente; inferencia real EXL2/EXL3/MLX/AWQ/GPTQ y GPU/NPU pendientes del hardware/backend/pesos; pruebas físicas Android/otros SoC pendientes; respaldo exhaustivo y revisión comercial pendientes. Las compilaciones de prueba no autorizan lanzamiento comercial. Objetivo 1 de enero de 2027 en `RELEASE_PLAN_2027.md`.
