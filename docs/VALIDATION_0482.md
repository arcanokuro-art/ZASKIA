# Validación 0.48.2

La inspección del ZIP Windows 0.48.1 detectó dependencias de MSVCP140.dll, VCRUNTIME140.dll y VCRUNTIME140_1.dll que no estaban en el paquete. El constructor las tenía instaladas, por lo que la prueba de arranque no detectaba esa ausencia.

El paquete incluye ahora las DLL de la carpeta x64 redistribuible CRT de Visual Studio, con versión, copyright y SHA-256 registrados en windows-runtime.json y un aviso de Microsoft junto al ejecutable. No copia las bibliotecas del sistema Windows. La integración sigue requiriendo una versión de Windows compatible con Flutter.

El validador PE comprueba los componentes requeridos del paquete, arquitectura x64 e importaciones CRT transitivas. Cinco pruebas cubren dependencias del sistema, runtime ausente, dependencias transitivas, arquitectura incorrecta y cabeceras truncadas/no mapeadas. El validador falla con el ZIP anterior por las tres DLL ausentes; el lector PE también se contrastó con sus ocho binarios reales. CI debe validar el paquete corregido antes de entregarlo. También inspecciona los módulos del proceso abierto para comprobar que los tres runtime se cargaron desde la carpeta portable y no desde una instalación global.

Las pruebas de CI incluyen análisis/Flutter, Rust, PDF real y GGUF real por plataforma. Esta corrección de distribución no equivale a pruebas físicas en todos los dispositivos ni a notarización con una cuenta de Apple.

Referencias primarias: https://docs.flutter.dev/platform-integration/windows/building y https://learn.microsoft.com/cpp/windows/choosing-a-deployment-method.
