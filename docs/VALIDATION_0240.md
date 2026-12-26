# Piloto 0.24.0+39 — persistencia Rust y respaldos del agente

Código de aplicación comprobado: `9ec020c77fbf06ed2c3904d1c16212929dd0954f`. El ajuste final de pruebas `faf8a96bc15067ace8ad8a91f866016b610ac3e9` elimina tres omisiones de enlaces en Windows sin modificar la aplicación; [paridad de fuentes](evidence/source-parity-0240.json). Base conservada: `3fe52c0d1435ea731dad89661562083a8ef4cc9d` (0.23.0). Misma rama `codex/zaskia-workspace-rust-windows` y PR #2, sin fusión ni publicación comercial.

## Cambios

- Proyectos/conversaciones y adjuntos: CRUD y copia por flujo del filesystem en Rust; colas/fachada DTO de Flutter conservadas. Se leen los JSON anteriores. IDs seguros por componente, rechazo de enlaces de registros, escritura privada con temporales aleatorios y sincronización.
- Tareas del agente: IDs, persistencia y recuperación de historial en Rust. Las tareas activas se recuperan interrumpidas; no se reproducen efectos ni autorizaciones históricas. Archivos corruptos conservados y omitidos al listar. Límite 2 MiB por tarea; inspección de hasta 1.000 registros recientes y 25 resultados por conversación.
- Biblioteca del agente: validación de habilidades/programaciones/memoria, persistencia e importación en Rust. Importaciones de habilidades desactivadas; programación de primer plano de una tarea por comprobación, sin bucle de recuperación de horarios atrasados. Las validaciones puras no esperan el mutex de operaciones de disco.
- Respaldo ZASKIA-3: habilidades, memoria, programaciones e historial del agente; lectura de ZASKIA-1/2 conservada. Restauración del agente optativa, remapeo a conversaciones nuevas, habilidades/programaciones importadas desactivadas, memoria existente preservada. No importa conexiones MCP, rutas de carpeta ni permisos. Retomar sigue siendo explícito y crea una ejecución nueva con los permisos actuales.
- Fusión y remapeo del respaldo en Rust, compresión/copia/coordinación en Dart. Sello de concurrencia no criptográfico para detectar cambios entre lectura, guardado y reversión. No sobrescribe una edición concurrente; los fallos de rollback se informan. No es una transacción ACID ante apagado o fallo de disco.
- macOS: decodificación PDFKit mediante canal nativo, fuera del hilo gráfico; máximo 10 MiB, 100 páginas y un millón de unidades UTF-16. El código Swift compartido se prueba con un PDF real. Fragmentación/recuperación/citas siguen Rust. Android/Linux conservados; PDF Windows sigue pendiente.

## Validación

Local: cinco pruebas unitarias del núcleo, una de ABI histórica, 44 fixtures ABI de producción y siete Python existentes aprobados. Los fixtures verifican datos antiguos, archivos reales, preservación ante fallos, IDs/rutas inválidas, registros corruptos, enlaces, tareas interrumpidas, restricciones de habilidades, límites Unicode, programación, fusión/remapeo y detección de edición concurrente. No sustituyen pruebas neurales.

Las cuatro plataformas y ambas arquitecturas macOS aprobaron para el código de aplicación indicado. El primer trabajo ARM64 terminó cancelado antes de ejecutar pasos; GitHub rechazó reintentarlo mientras Intel seguía activo y aceptó el reintento al terminar, sin cambios en el código ni las pruebas.

Descargas verificadas:

- [Android ARM64 APK](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52000151647/artifacts/17931768564)
- [Debian amd64](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52000151706/artifacts/17932387932)
- [Windows x64 portable, con comprobación reforzada](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52004391564/artifacts/17933709677)
- [macOS Intel](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52000151708/artifacts/17932944305)
- [macOS Apple Silicon](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52000151708/artifacts/17933348239)

Los ZIP de Actions corresponden al código indicado y caducan según la retención (26 de marzo de 2027); pueden requerir inicio de sesión. No constituyen un release comercial.

| Plataforma | Ejecución | Estado |
|---|---|---|
| Debian amd64 | [52000151706](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52000151706) | Aprobado: análisis, 110 pruebas Flutter y un fixture neural ejecutado aparte, 44 fixtures ABI, compilación/instalación, controles de ventana, GGUF real, CPU sin AVX/SSE4.2 y agente de archivos |
| Android ARM64 | [52000151647](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52000151647) | Aprobado: análisis, 110 pruebas Flutter, 44 fixtures ABI de host, Rust ARM64, APK release 39.5 MB y firma verificada; sin nueva prueba física |
| Windows x64 | [52004391564](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52004391564) | Aprobado: análisis, 110 pruebas Flutter, 44 fixtures ABI sin omisiones, build/arranque, GGUF real y limpieza al morir el host |
| macOS Intel | [52000151708](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52000151708) | Aprobado: 110 pruebas Flutter, 44 fixtures ABI, PDFKit real con rechazo de archivo inválido/grande, build, GGUF real y limpieza, bundle ad hoc/sandbox y arranque |
| macOS ARM64 | [52000151708](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52000151708) | Aprobado en intento 2: 110 pruebas Flutter, 44 fixtures ABI, PDFKit real, build, GGUF real y limpieza, bundle ad hoc/sandbox y arranque |

El certificado APK se comprueba contra el SHA-256 original `0f3de3ecee703df49d663ed02765aaaa17e37bb0b2497def35c9fdbefc8849bd`; nombre de paquete, versión 0.24.0 y código 39 se validan con aapt. El APK tiene hash SHA-256 `d29113e1fce721ba004ccb2f2a84241be088f9b3f6588c650961e5ed3944d96c`.

La ronda inicial Windows contabilizó 44 fixtures, pero tres comprobaciones de enlaces tenían guardas específicas de sistema (una omisión explícita y dos retornos tempranos). Otra comprobación sí creaba enlaces en el ejecutor, por lo que la razón asumida no estaba justificada. Se retiraron las tres guardas en `faf8a96`; el flujo Windows completo volvió a aprobar, con las tres comprobaciones ejecutadas sobre archivos/enlaces reales y los 44 fixtures sin omisiones. No se modificó la aplicación ni se reemplazaron efectos por simulaciones.

La suite Flutter de host omite únicamente el fixture neural sin pesos; Debian lo ejecuta por separado con pesos y motor reales. Las nuevas pruebas de respaldo usan archivos reales, incluido un fallo de persistencia que verifica rollback y una restauración posterior exitosa. No se debilitan permisos o aislamiento para aprobarlas.

[Informe original del agente](evidence/agent-native-0240.json): creó y leyó `hello.txt` con contenido exacto `Hola ZASKIA`; 11 bytes, hashes SHA-256 coincidentes, dos permisos y mismo modelo retenido. Duración de tarea 7.082 s; chat previo 1.776 s. Equipo CI AMD EPYC, cuatro cores utilizables y unos 16 GB. El texto final del pequeño modelo es una frase incompleta: el éxito se limita a las acciones verificadas en disco, no certifica calidad general de respuestas/agente. No es un benchmark equivalente a la laptop ni una medición en 4 GB; no se atribuye mejora porcentual por cambiar el lenguaje.

## Alcance y pendientes

El respaldo no contiene pesos, motores ni archivos de carpetas de trabajo. Las referencias/adjuntos de conversaciones mantienen el alcance anterior. El historial restaurado es evidencia del equipo de origen: se vacía su carpeta y la interfaz no abre/exporta archivos usando rutas antiguas. Historial o programación de conversaciones eliminadas sin proyecto correspondiente se omiten; `standalone` conserva su ámbito. Los respaldos siguen siendo datos sensibles sin cifrado y con límite 64 MiB descomprimidos/32 MiB de adjuntos.

La migración completa sigue abierta: descargas/HTTP reanudable, catálogo persistente, coordinación/ciclo/herramientas del agente, MCP y transportes Android/Ollama, entre otros. Continúan pendientes PDF Windows, inferencia física EXL2/EXL3/MLX/AWQ/GPTQ y GPU/NPU, dispositivos Android y equipos de 4 GB, y prueba interactiva de la app macOS sandboxed. Firma ad hoc de macOS conserva App Sandbox; no es Developer ID ni notarización. Sin nuevos crates, pesos o bibliotecas PDF empaquetadas. Revisión comercial y fecha objetivo 2027-01-01 conservan las puertas de RELEASE_PLAN_2027.md.

Los commits posteriores de documentación no cambian ejecutables. Los paquetes Android/Debian/macOS están compilados desde `9ec020c`; Windows desde `faf8a96`, con fuentes productivas idénticas. La evidencia es específica de esas compilaciones, no una afirmación de que cualquier ejecución redundante de CI esté cerrada ni de que se haya completado toda la hoja de ruta.
