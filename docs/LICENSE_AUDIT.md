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
