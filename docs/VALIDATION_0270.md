# Validación 0.27.0

Código productivo: `1c1185796b5b8b7629454d8164cd046431d4da2b`, que incluye 0.26 `5ab1efcf134540b42bf1b5032166a29f82514945`. Revisión verificada: `a70381ea6b8142fc70ffff8f556ba0e5c191b4ce`. Entre ambas solo cambian la dependencia PDF del runner Android y el formato exacto de checkout del aviso de licencia (.gitattributes); source-parity-0270.json registra los archivos. Los commits finales de informes no cambian la aplicación. Rama y PR #2 existentes, sin fusión ni publicación comercial.

| Destino | Ejecución aprobada | Paquete |
|---|---|---|
| Android ARM64 | [52041682230](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52041682230) | [APK](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52041682230/artifacts/17948987916) |
| Debian amd64 | [52041682240](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52041682240) | [DEB](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52041682240/artifacts/17948438589) |
| Windows x64 | [52041688163](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52041688163) | [Portable](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52041688163/artifacts/17949560463) |
| macOS Intel | [52041682246, intento 1](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52041682246/attempts/1) | [Bundle Intel](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52041682246/artifacts/17949862499) |
| macOS Apple Silicon | [52041682246, intento 2](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52041682246/attempts/2) | [Bundle ARM64](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52041682246/artifacts/17949928191) |

Los ZIP de Actions requieren acceso al repositorio y caducan según la retención. Los hashes del archivo ZIP completo y los IDs de artefactos se conservan en evidence/validation-0270.json; no se confunden con hashes del ejecutable o del DEB interno.

## Pruebas comprobadas

Cada trabajo aprobó análisis, 114 pruebas Flutter y 52 fixtures ABI del núcleo de producción. El núcleo también ejecuta sus pruebas Rust y el flujo Android las siete pruebas Python de configuración/CPU. La suite genérica omite explícitamente la prueba neural si no recibe pesos/motor; Debian la ejecutó después separadamente, sin omisión, con el GGUF y motor reales.

El agente Linux escribió exactamente Hola ZASKIA en hello.txt y volvió a leerlo. Los hashes coincidieron: `250218f962e5a20f4ed4b7a1d82554f9f926a4f463a0d8d4cbcce9699ea2de6d`. Tarea completed y mismo modelo retenido. Informe original en [agent-native-evidence](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52041682240/artifacts/17949101099); resumen explícito en evidence/linux-agent-0270-summary.json. El runner tenía aproximadamente 16 GB de RAM: no es validación física de 4 GB ni una certificación de calidad general de las respuestas.

En escritorios se comprobó GGUF real por ABI Rust, proceso administrado y cierre al morir el host. macOS conserva App Sandbox y firma ad hoc. La prueba del motor por ABI antes de firmar con herencia de sandbox y el arranque del bundle firmado son comprobaciones separadas; falta probar interacción real con archivos/modelos elegidos desde la app sandboxed. Los resultados PDFKit reales también están registrados.

PDF Windows: tres páginas reales, español, cita recuperada de Página 2, fuente sin cambios, rechazo de archivo inválido, más de 10 MiB y expansión comprimida excesiva; cierre del propietario rechazado. El worker verifica JobObject con límite de 256 MiB antes de decodificar. El fixture se repitió sobre DLL/worker empaquetados y sus hashes del helper coincidieron. El informe windows-pdf-0270.json procede del log/artefacto Windows, no de la prueba Linux local. No OCR ni ejecución de scripts; los límites de recursos no se presentan como sandbox de capacidades completo.

Las nuevas regresiones cubren historial heredado superior a 4 MB y ABI privado separado, caché de encabezados e invalidación sin usarla como autorización, catálogo sin cargar pesos, cola que conserva registros inválidos y guarda antes de arrancar, FIFO/cancelación en Rust y scopes independientes. La observación local de 25 conversaciones redujo lecturas del cuerpo de 25 a cero en consultas calientes. HEADER_BENCHMARK_0270.md delimita esos tiempos; no mide toda la UI o la inferencia.

## Fallos y correcciones

- La prueba Linux de PDF ahora exige pdftotext; el runner Android no lo tenía. Se instala en el host de CI, se conserva la prueba y Android continúa usando PDFBox.
- Git convertía el aviso upstream a CRLF en Windows y rompía su SHA-256. .gitattributes conserva bytes exactos; el auditor sigue exigiendo el hash original. Pasaron el inventario de 27 crates del núcleo y 62 del worker Windows, incluidos avisos del toolchain.
- GitHub canceló Apple Silicon sin ejecutar pasos en el intento 1. Después de aprobar Intel se reintentó solo ese trabajo, sin modificar código, permisos ni pruebas. El intento 2 aprobó.

## Alcance y límites

Los pendientes de programación y hardware siguen en ACCEPTANCE_CHECKLIST.md y RUST_MIGRATION.md: transporte/reanudación/hash de descargas, ciclo/herramientas/permisos/MCP del agente, JNI/Ollama, inferencia real de formatos externos y GPU/NPU, dispositivos físicos de 4 GB, firma/notarización y revisión comercial. Reconocer un formato no equivale a ejecutar cualquier modelo. No se declara cerrada toda la migración ni el anterior porcentaje como una medición válida.

El entorno local de desarrollo se desconectó después de guardar la fuente en GitHub. Las verificaciones posteriores continuaron en CI y estos informes se guardan mediante el conector del repositorio; no se atribuyen pruebas locales nuevas a la sesión desconectada.
