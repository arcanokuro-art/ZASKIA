# Inventario y revisión de licencias — 2026-12-03

No se ha seleccionado ni cambiado una licencia para el código propio de ZASKIA. El repositorio base no tiene LICENSE propia. Esto no se interpreta como permiso para cambiarla ni como aprobación para una distribución comercial. Se implementará código original; no se integrará Jan/Hermes como segundo motor o ejecutable.

## Referencias verificadas en revisiones exactas

Revisiones completas y textos consultados: `licenses/references/revisions.json` y archivos `*-LICENSE`.

| Componente | Licencia observada | Uso / obligaciones |
|---|---|---|
| Jan Desktop y Jan Agent (`janhq/jan`) | Apache-2.0 | Referencia, no incorporado. Jan Agent vive en `src-tauri/jan-cli` y utiliza `src-tauri/src/agent`; ambos manifiestos declaran Apache-2.0. Conservar licencia/avisos y marcar modificaciones si se reutiliza código; revisar dependencias y marcas aparte. |
| Hermes Agent | MIT | Referencia, no incorporado. Si se copia código conservar copyright y permiso. |
| Ollama | MIT | Protocolo externo y opción de instalación del usuario. Binarios descargados pueden incluir otras bibliotecas: el MIT superior no inventaría todas las dependencias. |
| llama.cpp | MIT | Linux usa revisión fijada `b1b770d90d94cad9e9ea5b993bdbc383a522fb28` (v1.0.0); build-deb ya copia LICENSE, licenses y cpp-httplib. Inventariar también binarios reales. |
| ComfyUI | GPL-3.0 | Proceso opcional instalado por el usuario; no se incorpora código GPL al núcleo nuevo. Si se redistribuye modificado o combinado evaluar alcance de GPL y fuente correspondiente; no se asume que HTTP elimina toda obligación. Dependencias Python/modelos tienen sus propias licencias. |
| llama_flutter_android 0.2.6 | MIT según paquete oficial | Ya usado en Android. Contiene llama.cpp y fuentes nativas: la licencia del wrapper no sustituye sus avisos. Su configuración CPU se modifica con script del proyecto. |
| PDFBox-Android 2.0.27.0 | Apache-2.0 | Dependencia Maven Android existente; revisar POM y avisos transitivos (PDFBox, FontBox y bibliotecas criptográficas según resolución Gradle). |
| poppler-utils | Licencias de Debian / Poppler (GPL y componentes) | Dependencia del sistema, no copiada al repositorio. Mantener documentación/licencias del paquete Debian y no atribuir la licencia de ZASKIA a Poppler. |

Fuentes primarias: https://docs.jan.ai/agent y https://docs.jan.ai/agent/quickstart; repositorios oficiales enlazados en `licenses/references/revisions.json`; https://pub.dev/packages/llama_flutter_android/versions/0.2.6 ; https://github.com/TomRoush/PdfBox-Android .

## Inventario resuelto

La base no versiona pubspec.lock. Restricciones con ^ y resoluciones transitivas pueden cambiar entre compilaciones. El flujo `Chat Agent audit and tests` captura `pubspec.lock`, `flutter pub deps --json`, un SBOM CycloneDX de paquetes Dart y los textos LICENSE/NOTICE descargados. No asigna un SPDX por adivinar el texto y marca cualquier falta de evidencia para revisión. Este SBOM de Dart no se presenta como un inventario completo de AAR, JNI, Flutter Engine, sistema operativo o entornos Python opcionales.

Se debe versionar el lock verificado de esta integración y ampliar inventario Gradle/nativo antes de considerar cerrada la auditoría de redistribución. No se añaden dependencias nuevas para el agente inicial. El desarrollo original sobre las APIs existentes puede continuar; la integración de código de terceros con obligaciones no resueltas queda excluida.

MIT/BSD suelen exigir conservación de avisos; Apache-2.0 también cubre avisos/modificaciones y patentes; LGPL puede exigir relink/fuentes de modificaciones según modo de distribución; GPL/AGPL pueden imponer copyleft y, en AGPL, condiciones de interacción por red. Estas son orientaciones de revisión, no una certificación de todas las combinaciones. No se distribuirán componentes nuevos GPL/LGPL/AGPL sin analizar la revisión y la forma de integración concreta.

Modelos: pesos, cuantizaciones, datasets y permisos comerciales se comprueban por repositorio/revisión, no por formato GGUF ni por licencia del ejecutor. No se redistribuyen pesos en esta implementación. Marca: recursos aportados por Zaskar; no se reutilizan logotipos de competidores ni Nebula.

## Evidencia obtenida en la rama de integración

El flujo de base `47211236327` terminó correctamente y produjo 80 componentes Dart/Flutter resueltos (13 dependencias directas de ejecución y 3 de desarrollo; el resto son transitivas o componentes de SDK). El lock verificado se incorpora al repositorio y los flujos lo exigen. `docs/sbom-baseline.cdx.json` preserva ese inventario; cada nueva ejecución genera su SBOM, grafo y evidencias en el artefacto `chat-agent-audit`.

Las tres carpetas de SDK `flutter_localizations`, `flutter_test` y `flutter_web_plugins` no traen LICENSE individual. No se ocultó esa falta en el SBOM: se conserva la marca de revisión y se aporta `licenses/flutter-framework-LICENSE`, de Flutter 3.32.8 / revisión `edada7c56edf4a183c1735310e123c7f923584f1`, como evidencia de la licencia del framework. El extenso aviso del motor (`sky_engine`) se conserva en el artefacto y en los avisos generados por Flutter, sin duplicarlo como código propio.

Los nuevos flujos recopilan hashes de bibliotecas realmente empaquetadas, metadatos del entorno Debian y el grafo Gradle `releaseRuntimeClasspath` de Android. Estos inventarios amplían la trazabilidad; no equivalen a una certificación legal de cada licencia transitiva Maven/JNI. La distribución comercial, los pesos de cada modelo y las marcas siguen requiriendo la revisión correspondiente de sus revisiones reales.

El modelo de prueba de CI es `Qwen/Qwen2.5-0.5B-Instruct-GGUF`, revisión `9217f5db79a29953eb74d5343926648285ec7e67`, archivo `qwen2.5-0.5b-instruct-q4_k_m.gguf`. El metadato oficial de esa revisión declara `apache-2.0`. Se comprueban tamaño y SHA-256 mediante el objeto LFS, se registra la evidencia y no se incluyen los pesos en APK o DEB. Esta licencia no se generaliza a otros modelos Qwen ni a todas sus variantes.

La terminal invoca bubblewrap y prlimit como herramientas del sistema, sin copiar su código al núcleo Dart. Sus paquetes, licencias y avisos se mantienen mediante Debian; no se declara que la licencia MIT de llama.cpp cubra estas herramientas. El perfil MCP se implementa directamente en Dart a partir de la especificación citada, sin incorporar SDKs de terceros.

## Primer tramo Rust 0.21.0

Se añaden serde 1.0.219, serde_json 1.0.140, getrandom 0.2.16 y windows-sys 0.59.0 (solo Windows) para el contrato JSON y metadatos del núcleo, con locks Rust versionados. Se genera inventario y copia de LICENSE/NOTICE de cada crate resuelto mediante `tool/audit/rust_inventory.py`; no se atribuye al conjunto una licencia propia. Los motores ExLlama/MLX/vLLM/TabbyAPI son aplicaciones externas: no se incorpora ni empaqueta su código. TabbyAPI declara AGPL-3.0 y no se presenta como una biblioteca MIT incluida en ZASKIA. La revisión legal comercial completa y el soporte de cada peso siguen pendientes.

La distribución Rust aporta código estándar enlazado que no aparece como crate en cargo metadata. El empaquetado conserva también sus LICENSE-MIT, LICENSE-APACHE y COPYRIGHT del sysroot, registra rustc -vV y falla si falta alguno; esta evidencia se distribuye en las mismas tres ubicaciones de rust-licenses de Android, Debian y Windows.

## Ampliación 0.22.0

La búsqueda documental/BM25 y el descubrimiento se implementan originalmente, sin nuevos crates ni pesos. macOS compila la misma revisión fijada de llama.cpp con bibliotecas del sistema Apple (Accelerate); incluye avisos llama.cpp, carpeta licenses y cpp-httplib, más inventario/avisos Rust. Windows amplía también esos avisos. Swift y el wrapper C de ciclo de vida son código original de integración. La firma ad hoc del piloto macOS no sustituye Developer ID, notarización ni revisión comercial; no se añaden SDKs QNN, motores GPL/AGPL o pesos nuevos. Las referencias de investigación no implican incorporación de su código.

## Ampliación 0.23.0

Implementación original de ajustes, asistentes y persistencia con los mismos crates fijados (sin nuevas dependencias o pesos). Se conserva inventario/avisos Rust y de plataforma ya empaquetados. No modifica licencia propia, firma de distribución Apple ni las obligaciones pendientes para publicación comercial.

## Ampliación 0.24.0

Persistencia de proyectos/tareas/biblioteca implementada originalmente con los mismos crates fijados. El adaptador PDF macOS utiliza PDFKit del sistema mediante código Swift original; no se empaqueta otra biblioteca PDF ni se añaden pesos. Las licencias y firmas comerciales pendientes conservan su estado.

## Continuación 0.25.0

Catálogo, cola e historial grande usan implementación original y el grafo Rust anterior, sin nuevos crates ni pesos. La extracción PDF Windows está en desarrollo separado y no se considera incorporada en esta revisión.

## Lector PDF separado 0.26.0

Windows incorpora lopdf 0.48.0, MIT, sin características predeterminadas (sin Rayon ni incrustación de fuentes). El ejecutable separado requiere Rust 1.88; el núcleo conserva 1.85.1. Su Cargo.lock y el inventario del cierre real de dependencias para x86_64-pc-windows-msvc incluyen 62 crates transitivos/de compilación y avisos originales con hashes. La selección se obtiene de cargo metadata --filter-platform, no de excluir licencias por su texto. El auditor predeterminado del núcleo sigue inventariando todos sus paquetes resueltos.

La distribución de alloc-stdlib 0.2.4 no contiene LICENSE. Se recuperó el aviso BSD-3-Clause de la revisión exacta ae42d22078b98549e987d2f03d12df7b984fde47 de dropbox/rust-alloc-no-stdlib. La excepción documentada exige coincidencia de repositorio, .cargo_vcs_info, versión y SHA-256; cualquier otro aviso ausente sigue fallando. Los avisos del toolchain 1.88 se conservan en su nuevo formato, incluidos los avisos de terceros de su distribución; su inclusión no atribuye esas licencias a todo ZASKIA. El flujo Windows incorpora el inventario/avisos al ZIP y vuelve a probar el lector empaquetado con PDF real. No se incluyen pesos, OCR, fuentes nuevas ni motores externos. La revisión comercial global conserva los pendientes anteriores.
