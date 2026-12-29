# Avisos de terceros de ZASKIA

ZASKIA utiliza Flutter/Dart, plugins de Flutter, llama.cpp, llama_flutter_android y PDFBox-Android. Las licencias de terceros no cambian la licencia del código propio de Zaskar Startup.

- Flutter y Dart: conservar licencias y avisos de las revisiones compiladas. Flutter incorpora un LicenseRegistry accesible mediante la página de licencias de Flutter.
- Los paquetes Dart resueltos y sus textos LICENSE/NOTICE se inventarían por CI mediante `tool/audit/inventory.py`. Consultar `docs/LICENSE_AUDIT.md` para alcance y exclusiones.
- Linux incluye llama.cpp `b1b770d90d94cad9e9ea5b993bdbc383a522fb28`, MIT, y sus avisos de terceros en `/usr/share/doc/zaskia/third-party-licenses`. La dependencia poppler-utils conserva sus avisos de Debian.
- Android utiliza llama_flutter_android 0.2.6 y PDFBox-Android 2.0.27.0; conservar avisos propios y transitivos en el artefacto.
- Jan, Hermes, Ollama y ComfyUI se estudian como referencias o se conectan como procesos opcionales; no se ha copiado su código al agente nuevo. Sus licencias de referencia y revisiones están en `licenses/references/`.
- Los modelos se descargan aparte y se rigen por las licencias de sus propietarios. Los recursos visuales oficiales fueron proporcionados por Zaskar Startup.

Este archivo no es una declaración de auditoría completa ni concede derechos sobre marcas, modelos o software de terceros.

## Núcleo Rust (piloto 0.21.0)

El núcleo añade serde, serde_json, getrandom y, solamente en Windows, windows-sys; las revisiones exactas y dependencias transitivas se fijan en Cargo.lock. La compilación recopila los textos LICENSE/NOTICE originales y hashes en `rust-licenses/inventory.json`. En Debian se conservan en `/usr/share/doc/zaskia/rust-licenses`, en el ZIP Windows en `rust-licenses` y en Android en los assets `rust-licenses`. Se incluyen los avisos originales de todas las dependencias resueltas, también las de compilación. Los motores ExLlama/MLX/vLLM/TabbyAPI no forman parte del paquete y no quedan cubiertos por estos avisos.

El directorio `rust-licenses/rust-toolchain` conserva también LICENSE-MIT, LICENSE-APACHE y COPYRIGHT de la distribución Rust usada para compilar la biblioteca estándar enlazada. El inventario registra la versión exacta de rustc y los hashes de esos avisos.

## Lector PDF Windows 0.26.0

El ejecutable separado `zaskia-pdf.exe` incorpora lopdf 0.48.0 (MIT) y dependencias fijadas en `native/pdf_worker/Cargo.lock`. El paquete conserva los avisos originales y hashes del grafo compilado para Windows, incluidos los de compilación, en `pdf-rust-licenses/inventory.json`. No se activan las características opcionales de incrustación de fuentes. `alloc-stdlib` 0.2.4 declara BSD-3-Clause pero su archivo publicado omite el aviso: se aporta el LICENSE original de Dropbox de su revisión exacta, con procedencia y hash en `licenses/rust-overrides/manifest.json`. Rust 1.88 usa COPYRIGHT.html/COPYRIGHT-library.html y la carpeta licenses: se conservan completos. La biblioteca principal continúa en Rust 1.85.1; Android no incorpora este lector adicional.


## Bibliotecas Visual C++ de Windows

El paquete portable incorpora las DLL x64 redistribuibles del runtime Visual C++ procedentes del directorio Redist de Visual Studio del constructor. Son componentes de Microsoft, sujetos a sus términos, y no a la licencia de ZASKIA. El paquete incluye MICROSOFT-VISUAL-CPP-NOTICE.txt con sus versiones y avisos de copyright originales. La auditoría de CI registra nombres, tamaños y hashes en windows-runtime.json. Referencias: https://learn.microsoft.com/cpp/windows/redistributing-visual-cpp-files y https://visualstudio.microsoft.com/license-terms/.
