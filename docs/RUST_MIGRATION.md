# Migración incremental del núcleo a Rust — estado 0.48.2

Las secciones registran el avance por etapas; los apartados finales y la frontera Flutter/Rust describen la revisión actual. La validación de cada revisión se registra por separado.

Base: `48d8e956e706b7eda9861d5472c6a81ecdcb41af`, rama existente `codex/zaskia-workspace-rust-windows`, PR #2. Se conserva Flutter para presentación, marca, navegación y plataformas. El objetivo autorizado es trasladar la lógica interna a Rust; los apartados iniciales conservan el registro del primer tramo y las etapas finales describen los servicios ya trasladados.

## Servicios trasladados

- `native/core/native_engine.rs`: arranque y propiedad del proceso llama.cpp de escritorio, clave efímera, loopback, descarga de memoria, captura acotada de diagnóstico y cancelación. Un hilo Rust estable conserva la relación padre/hijo requerida por el wrapper Linux, incluso cuando termina el isolate que llama a FFI.
- Validación del protocolo de decisiones del agente y argumentos de herramientas trasladada a Rust. Rechaza campos extra, tipos/argumentos inválidos y restricciones de esquema no admitidas antes de solicitar autorización. La aprobación y las operaciones de archivos siguen siendo módulos separados; un JSON válido nunca concede permisos.
- `native/core`: inspección GGUF v2/v3 y paquetes Safetensors, detección de cuantización, estimación de memoria/compatibilidad, selección del contexto y búsqueda de texto.
- Adaptador Rust de servidores locales compatibles con `/v1/models` y `/v1/chat/completions`: modelos anunciados por el servidor, SSE incremental, cola acotada, cancelación por cierre de socket y una generación a la vez. Flutter presenta DTO y reenvía los eventos al chat/agente existente.
- `lib/core/rust_core.dart`: puente FFI ABI 1. Se mantiene el nombre empaquetado `zaskia_search` para conservar las rutas Android/Linux/Windows; ahora enlaza los servicios del núcleo. No hay una implementación Dart alternativa que oculte una biblioteca nativa faltante.
- Inspección de archivos y consultas de red se ejecutan fuera del isolate de interfaz. No se cargan los pesos en memoria para reconocerlos. Se limita el tamaño de JSON, metadatos GGUF, cabeceras Safetensors, paquetes, eventos y cola.

## Formatos y pruebas de ejecución

| Entrada | Reconocimiento implementado | Ruta de ejecución | Evidencia necesaria |
|---|---|---|---|
| GGUF | Firma, versión y metadatos acotados | llama.cpp integrado, conservado; transporte Rust adicional contra llama.cpp local | Compilación y prueba real GGUF/Agente en CI de esta revisión |
| EXL2 | Configuración explícita o tensores `q_weight` + `q_scale` | Servidor local compatible que use ExLlamaV2 | GPU, modelo y versión del servidor compatibles; inferencia EXL2 pendiente |
| EXL3 | Configuración explícita o tensores `trellis` + `su/suh` y `sv/svh` | Servidor local compatible que use ExLlamaV3 | GPU, modelo y versión del servidor compatibles; inferencia EXL3 pendiente |
| MLX | Configuración de cuantización MLX dentro de un paquete Safetensors | MLX LM local compatible | Equipo/entorno MLX compatible y compilación de ZASKIA para esa plataforma; pendiente |
| AWQ / GPTQ | `quantization_config.quant_method` | Servidor local compatible, por ejemplo vLLM | Backend, arquitectura del modelo y GPU/CPU compatibles; inferencia pendiente |
| Safetensors sin cuantización reconocida | Contenedor genérico; no inventa arquitectura/capacidad | Motor específico del modelo | No se declara ejecutable automáticamente |

Safetensors es un contenedor, no un motor universal. EXL2/EXL3/MLX/AWQ/GPTQ suelen ser paquetes con configuración, pesos y tokenizador; no se presentan como extensiones intercambiables con GGUF. Las coincidencias de metadatos son indicios, no garantía de carga ni detección completa de todas las variantes. Los tipos de pesos arbitrarios, ONNX, modelos de difusión, audio y vídeo requieren adaptadores específicos; el objetivo no puede certificarse como «todos los formatos».

La pantalla **Motores locales de texto**, accesible desde Mis IA, Modelos y conexión y Gestor de motores, permite revisar una carpeta, comprobar un servidor ya iniciado y elegir uno de los modelos que realmente anuncia. No cambia el modelo a través de rutas arbitrarias, no descarga pesos ni instala/executa código de un repositorio de modelos. Para usar un paquete hay que cargarlo en su motor compatible. Se muestra el motor requerido y se mantiene GGUF como opción integrada.

## Límites de red y permisos

El nuevo adaptador solo acepta HTTP a IP numérica de loopback con puerto explícito y ruta vacía o `/v1`. No resuelve DNS, usa proxies, sigue redirecciones ni admite direcciones de Internet/LAN. En Android apunta al propio dispositivo; no permite aprovechar la GPU de otro equipo de forma implícita. Las conexiones existentes de Ollama/otros motores conservan su política anterior. Se respeta `allowNetwork`, incluso para este transporte local.

Las claves del nuevo adaptador solo permanecen en memoria de sesión, en un almacén Rust acotado por motor y dirección local. Se conservan al cambiar de conversación sin escribirlas en el estado persistente. No se guardan en `runtime.json`, registros o evidencias. Tras reiniciar, los motores que exijan clave requieren introducirla otra vez. La inspección no ejecuta pickle, Python ni `trust_remote_code`. Las herramientas, confirmaciones, aislamiento de terminal, límites y verificaciones del agente anterior se conservan. El servidor local sigue siendo una aplicación confiada que el usuario instala y administra; ZASKIA no certifica el aislamiento interno de ese motor.

La cancelación no fuerza la detención del proceso de un servidor externo. Cierra la conexión de ZASKIA; el backend decide cuándo liberar su trabajo/GPU. La UI y el núcleo dejan de aceptar salida de la sesión cancelada. Una conexión TCP inicial puede tardar hasta tres segundos en terminar.

## Frontera Flutter/Rust (actualizada en 0.48.0)

Rust ejecuta reglas de modelos/catálogos, transporte HTTP/TLS y SSE/NDJSON, transferencia y cola de descargas, persistencia, recuperación documental, contextos, protocolo y controlador del agente, operaciones de espacio de trabajo, política de herramientas, MCP, terminal aislada, coordinación de respaldos, gestor de motores y procesos propios, métricas, diagnósticos, protocolos multimedia e intercambio de archivos.

Flutter conserva presentación y navegación, DTO, selección de archivos y rutas privadas de plataforma, diálogos de confirmación, notificaciones, temporizadores de consulta y ciclo de vida de vistas. Las fachadas serializan escrituras, conducen comandos del controlador nativo, conectan aprobaciones/cancelación y adaptadores de delegación. Estos adaptadores no se sustituyen por implementaciones Dart alternativas de los servicios nativos. El guardado móvil mediante el selector, renderizado de imágenes, portapapeles, apertura de archivos y solicitud de desinstalación al sistema permanecen en sus integraciones de plataforma. La solicitud Linux a pkexec/dpkg conserva el orden de autorización anterior al borrado de datos.

La integración C/C++ de llama.cpp, JNI Android y los adaptadores de ventanas/Swift no se reescriben como modelos nuevos: son dependencias o integración de plataforma. La ausencia de llamadas Dart a HTTP/archivos no certifica por sí sola todas las reglas funcionales; la aprobación de la revisión requiere las pruebas Flutter, instaladores e inferencia real de CI del mismo commit. Las pruebas de hardware/formatos externos siguen teniendo los límites documentados.

El objetivo de uso desde 4 GB se conserva evitando runtimes GPU obligatorios, pesos empaquetados o varios modelos cargados por esta capa. Esto no permite ejecutar cualquier tamaño/formato en 4 GB. No se promete una mejora de velocidad sin un benchmark equivalente.

## Referencias y licencias

Consultadas las fuentes oficiales el 2026-12-06 (hora de México):

- https://github.com/turboderp-org/exllamav2 — ExLlamaV2, EXL2 y protocolo externo; upstream indica archivado.
- https://github.com/turboderp-org/exllamav3 — EXL3 y requisitos del motor.
- https://github.com/theroyallab/tabbyAPI — servidor recomendado por ExLlama; la rama actual no prueba soporte retrocompatible EXL2. TabbyAPI declara AGPL-3.0; no se copia, instala ni empaqueta en ZASKIA.
- https://github.com/ml-explore/mlx-lm/blob/main/mlx_lm/SERVER.md — API local MLX LM.
- https://docs.vllm.ai/en/latest/features/quantization/ — la compatibilidad de AWQ/GPTQ depende de la implementación y hardware.

Código propio del adaptador, sin copiar motores de estos proyectos. Nuevas dependencias Rust directas: `windows-sys` 0.59.0 solamente en Windows y `serde` 1.0.219, `serde_json` 1.0.140 y `getrandom` 0.2.16 (MIT OR Apache-2.0); revisiones transitivas fijadas en ambos Cargo.lock y sus avisos se empaquetan junto a los anteriores. No se selecciona licencia propia ni se autoriza distribución comercial.

## Validación

`tool/test_rust_core.py` contiene fixtures de archivos/protocolo; no simula evidencia de inferencia. `tool/rust_provider_gguf_smoke.py` utiliza el servidor llama.cpp real y un GGUF real a través de la ABI Rust; genera `build/audit/rust-provider-gguf.json`. La prueba real anterior de agente/archivo y las compilaciones Android/Linux/Windows siguen siendo obligatorias. Consultar resultados de CI de esta revisión; todavía no se declaran completadas las pruebas físicas de EXL2/EXL3/MLX/AWQ/GPTQ ni la migración total.

## Hallazgos de integración durante la migración

- La revisión `2344c29` falló al conectar el núcleo con el servidor Dart de la prueba. La lectura TCP ahora reintenta `ErrorKind::Interrupted` además de los tiempos de espera parciales, dentro del plazo global y comprobando la cancelación. Las interrupciones del sistema no equivalen a una conexión rota. Se registra un contador local sin credenciales para verificar este diagnóstico en CI. La prueba original sigue activa.
- Al ejecutar por primera vez la suite completa en Windows, seis casos de cinco archivos fallaron por comparaciones de cadenas de ruta: nombres cortos 8.3 frente a nombres resueltos, barras `/` frente a `\`, y `split('/')` para basename. Se corrigieron esas expectativas para exigir la ruta canónica o normalizada correspondiente, conservando los asserts de borrado real, cancelación, archivos vecinos preservados, revisiones anteriores y enlaces externos intactos. No se omiten pruebas ni se relaja la política del producto.
- La revisión `22ec498` pasó GGUF real (incluido proceso administrado desde Rust), pero el agente devolvió `answer_only` sin escribir el archivo. Se detectó que `serde_json` ordenaba alfabéticamente las propiedades del esquema: `arguments, reason, tool, type`, en lugar del orden original `type, tool, arguments, reason`. Ese esquema se transforma en una gramática de generación; preservar su orden es parte de la paridad del motor. La nueva regresión falla contra la biblioteca anterior y exige recibir el orden original en el servidor. Se habilita `preserve_order` y se mantiene intacta la prueba GGUF real del agente para comprobar el resultado; no se cuentan las respuestas sin herramientas como una tarea completada.

El motor Windows se incorpora a un Job Object con `KILL_ON_JOB_CLOSE`; si el sistema no permite asignarlo, se detiene la carga y no se continúa con un proceso sin propietario. Linux conserva el wrapper PDEATHSIG. La prueba real adicional mata deliberadamente un host de prueba que cargó el modelo sin llamar a unload y exige que su motor termine. Esto verifica el cierre observado, no es una certificación formal contra toda carrera posible entre creación y asignación del proceso. Documentación de las APIs de Windows: https://learn.microsoft.com/en-us/windows/win32/procthread/job-objects . La fachada también consulta el estado real del proceso para no seguir mostrando un modelo cargado después de que el motor haya terminado.

También se corrigió la limpieza de descargas parciales en Windows: calcula rutas relativas mediante el contexto de rutas de la plataforma y una raíz resuelta, conservando la lista estricta de ubicaciones administradas. No convierte barras inversas de nombres de archivo Linux en separadores, ni borra archivos `.part` ajenos al patrón administrado.

La adaptación de las dos pruebas de borrado introdujo un bloqueo del harness: un `await resolveSymbolicLinks()` durante la preparación de `testWidgets`, fuera de `tester.runAsync`. Los archivos de ese fixture ya se crean sincrónicamente; se usa `resolveSymbolicLinksSync()` para exigir la misma ruta canónica sin dejar un Future real de disco pendiente en el reloj simulado. La comparación exacta de la ruta y todas las comprobaciones de borrado/cancelación se conservan. Los registros de la revisión anterior muestran las otras 104 pruebas completadas y estas dos sin terminar; no fue una compilación aprobada.

La prueba de caída del host en `36a26cb` confirmó inferencia y terminación del motor, pero el control final `pgrep` detectó su proceso zombi en el contenedor Debian, cuyo PID 1 no lo había recogido. El harness pasa a ser subreaper solo de su propio árbol de pruebas (`PR_SET_CHILD_SUBREAPER`) y hace `waitpid` del motor huérfano después de comprobar que murió por la protección del sistema. Se conserva sin cambios el control estricto que rechaza cualquier `llama-server` restante; no se ignoran zombis para aprobar. No cambia el ejecutable ni la política del agente.

En la revisión final se endurece la inspección de índices de pesos para rechazar nombres con `:` (incluidas rutas de unidad relativas de Windows y streams alternativos), además de separadores, enlaces y `..`. La validación de límites entre enteros utiliza comparación exacta, sin convertir a double y redondear valores superiores a 2^53; una regresión exige rechazar el entero que excede el máximo por una unidad.

## Estado adicional 0.23.0

`preferences.rs`, `assistants.rs` y `persistence.rs` trasladan los ajustes y la biblioteca de asistentes a Rust: defaults, tipos/rangos, perfiles, validación, lectura y escritura JSON con temporales privados exclusivos y reemplazo en la misma carpeta. Las fachadas Flutter mantienen notificaciones, DTO y colas; estos servicios no se exponen al agente como permisos o herramientas nuevas. La antigua enumeración de configuración/asistentes Dart describe la base 0.21.0, no el estado actual de estos módulos.

Los respaldos ZASKIA-2 añaden asistentes y aceptan restaurar ZASKIA-1. Importar perfiles es optativo y no destructivo; proyectos/adjuntos/compresión/coordinación todavía usan la implementación Dart. Límites, evidencia y pendientes en `VALIDATION_0230.md`. Esta etapa no cierra la migración del resto del almacenamiento, descargas, ciclo del agente o JNI Android ni certifica inferencia de nuevos formatos.

## Etapa 0.24.0

`ProjectStore`, `TaskStore` y `AgentLibrary` son ahora fachadas DTO/colas sobre servicios Rust. Persistencia, validación de biblioteca, IDs aleatorios y selección de tareas programadas de primer plano se resuelven en el núcleo. El JSON existente se mantiene. Las guardas de tamaño/ID síncronas de la fachada de tareas se conservan para mantener el contrato de errores y evitar codificar solicitudes gigantes. El formato ZASKIA-3 añade biblioteca e historial del agente, con validación/remapeo/fusión en Rust y orquestación del archivo comprimido en Dart. No incluye modelos, binarios de motores ni archivos de espacios de trabajo externos. El lector PDF macOS es un adaptador de plataforma PDFKit; no implica motor MLX ni migración completa.

## Etapas 0.25–0.27

Catálogo/sondeo de metadatos y cola persistente se trasladan a Rust, con validación estricta, pausa al recuperar y preservación de registros heredados inválidos. Historias existentes de hasta 32 MiB se leen al abrir, no se envían todos sus mensajes a la lista; una caché acotada de encabezados evita repetir esa lectura durante navegación. Respaldos abortan sin reemplazar el archivo anterior si encuentran conversaciones ilegibles.

PDF Windows usa lopdf en un ejecutable Rust separado, con límites de recursos y propiedad por pipe/JobObject; no se incorpora ese grafo al núcleo móvil. El protocolo FIFO de `InferenceBroker` pasa a `broker.rs`: 128 grupos, 1024 tickets globales, esperas con Condvar acotadas a 250 ms fuera de la interfaz, cancelación de espera independiente y conservación del propietario cancelado hasta que el transporte termina. Tickets/grupos vacíos se liberan; no se registran como herramientas del agente. La fachada Dart únicamente conecta su stream/cancelación y actualiza el contador para la interfaz. El resto de la coordinación del agente, MCP, terminal/permisos y transportes pendientes de la sección anterior no se declara migrado.


## Etapa 0.28.0 — política de transferencias

`transfer.rs` valida tamaños enteros, normaliza SHA-256 y decide el intervalo de escritura antes de abrir el archivo. Rechaza rangos cuyo inicio/final/total o Content-Length sean incompatibles, números fuera del rango de archivos de Dart, y contenido comprimido que invalidaría los offsets. El adaptador actual solicita todo el resto del archivo; no soporta intervalos parciales cortos ni multipart. Una respuesta HTTP 200 a una reanudación reinicia el archivo, sin concatenar el cuerpo completo.

La fachada conserva HTTP/TLS, cálculo SHA-256 y streams de disco en Dart; esta etapa no declara migrado ese transporte. `IOSink.addStream` aplica control de flujo y propaga errores. Una pausa mientras se comprueba el espacio libre impide abrir/truncar el parcial. Un objeto de transferencia no admite dos operaciones simultáneas. El tamaño cero crea el archivo incluso si no existía. No se añaden dependencias Rust, motores ni permisos. Ver `VALIDATION_0280.md` para la evidencia de esta revisión.


## Etapa 0.29.0 — verificación y presupuestos del agente

`agent_state.rs` conserva como DTO las versiones leídas y las escrituras pendientes de lectura independiente. El núcleo decide si puede ofrecerse `final` y qué hashes observados puede incluir la gramática. Una lectura de otro archivo o con otro hash no resuelve la obligación; una nueva escritura invalida la observación anterior. Se conserva el orden de inserción de los hashes para mantener la gramática de generación del motor. No se transmiten cuerpos de archivos a este servicio: solo herramienta, ruta, hash y marca de verificación.

El presupuesto compartido y el tamaño de cada paso se calculan en Rust con enteros comprobados. No se admiten cargos negativos ni desbordamientos. La fachada mantiene el DTO compartido por el analista secuencial. Un error de la ABI al actualizar obligaciones aborta la ejecución; no continúa hasta un final sin verificar los efectos.

Esto no traslada todo el bucle ni los permisos/herramientas, temporizadores, cancelación de plataforma, MCP, terminal o JNI/Ollama. Esas operaciones conservan su implementación existente. La inicialización del estado está dentro de la limpieza protegida del runner; no se incorporan motores, dependencias o permisos nuevos. Evidencia en `VALIDATION_0290.md`.


## Etapa 0.30.0 — transporte nativo de descargas

`download_transport.rs` posee el cliente HTTP/HTTPS, respuesta, archivo parcial, hash y cancelación por trabajo. Usa Reqwest/Rustls, Tokio, SHA-2 y fs4, con versiones fijadas y resolución compatible con Rust 1.85. Un runtime compartido tiene dos hilos de red y hasta cuatro hilos de tareas bloqueantes; el registro admite 16 trabajos hasta que el dueño los libera. Los tokens aleatorios y las rutas normalizadas identifican cada transferencia. El cierre del archivo precede al estado terminal; una excepción del callback Flutter cancela y espera al escritor antes de devolver el control.

Los bloques de escritura/hash son de 64 KiB; la ABI solo transporta metadatos, nunca cuerpos de modelos. Se rechazan enlaces simbólicos/reparse points y se usan bloqueos de archivo del sistema para cubrir alias por enlaces duros. El tamaño, mtime e identidad del archivo evitan sobrescribir un parcial reemplazado mientras se esperaban cabeceras. Un cuerpo que exceda el rango revierte los bytes de esa respuesta; interrupciones de red conservan el prefijo descargado para reanudar.

TLS verifica certificados con las raíces de Rustls/WebPKI. Se limitan redirecciones y se rechaza una bajada de HTTPS a HTTP. No hay opción de petición que desactive certificados ni claves/rutas/URL en el progreso. Esta capa interna no se registra como herramienta del agente. La aprobación de red y las notificaciones siguen en sus fachadas existentes.

`DownloadManager` aún coordina/persiste la cola y publica el archivo; la selección/importación de plataforma permanece en Flutter. No se afirma que todo el agente o todos los adaptadores estén migrados. Evidencia local y CI en `VALIDATION_0300.md`.


## Etapa 0.31.0 — controlador del agente

`agent_run.rs` posee sesiones acotadas (32), fases, plazo monotónico, límites de iteraciones/salida, protocolo completo/compacto, contexto, parseo y recuperación JSON, gramática ordenada, presupuestos y evidencia de finalización. Decide cuándo solicitar inferencia o una herramienta; no ejecuta efectos ni concede permisos. El controlador conserva cuatro turnos recientes y salida de hasta 32768 unidades UTF-16, sin cortar caracteres al truncar observaciones.

La fachada de Flutter conduce comandos, transmite fragmentos/fin de inferencia y resultados, persiste los eventos de intención antes de ejecutar y conserva las confirmaciones y cancelaciones existentes. El plazo Rust complementa al temporizador de cancelación del transporte. La liberación de sesión siempre está en `finally`, incluso tras fallos de salida. El presupuesto DTO compartido se debita antes del parseo y permite analistas secuenciales; ninguna sesión conserva un bloqueo mientras espera permiso, inferencia o herramientas.

Pruebas doradas conservan el protocolo anterior y el orden de la gramática. La verificación exige una lectura con el hash escrito antes de ofrecer `final`; negar un permiso termina la tarea sin probar otras herramientas. Una respuesta final sin evidencia conserva `answer_only`. El controlador no se expone como herramienta del modelo.

La corrección de descargas compara también un SHA-256 acotado en memoria del parcial, antes de HTTP y bajo el bloqueo exclusivo antes de escribir: detecta edición de igual tamaño incluso con mtime conservado/almacenado en caché por Windows. Esto añade lectura de disco durante reanudación, sin almacenar el parcial en RAM. Las pruebas respetan el bloqueo obligatorio de lectura de Windows y comprueban el contenido después de cancelar/liberar al escritor. Evidencia en `VALIDATION_0310.md`.


## Etapa 0.32.0 — Ollama y configuración de ejecución

`ollama.rs` posee el cliente HTTP/HTTPS y las respuestas JSON/NDJSON de los endpoints configurados por el usuario, incluyendo LAN/DNS/Internet. Se conserva la autorización `allowNetwork` en la fachada; el transporte no se registra como herramienta del agente. Rustls verifica certificados, no hay proxy implícito y se rechazan redirecciones, credenciales en URL, protocolos distintos de HTTP(S) y compresión inesperada. A diferencia del adaptador local compatible, este transporte mantiene el alcance de red elegido expresamente para Ollama.

El registro admite 16 trabajos, una cola por trabajo de hasta 4 MB/256 paquetes, líneas de hasta 1 MiB y respuestas JSON de hasta 4 MB. La presión de cola espera espacio sin perder paquetes. El timeout absoluto incluye espera HTTP, cuerpo y cola; cancelación interrumpe cabeceras/cuerpo/espera. La fachada cancela, drena y libera en `finally`. Chat/generación requieren `done`; EOF parcial no se convierte en éxito. Los errores no incluyen detalles del backend o URL en registros nativos.

`runtime.read/save` valida opciones, conserva compatibilidad con campos antiguos ausentes/nulos y guarda mediante temporales privados exclusivos y reemplazo atómico. No persiste claves API ni autoridades. Selección de rutas, existencia del modelo y notificaciones continúan como adaptación de plataforma. No cambia el motor GGUF/llama.cpp ni se añade otro runtime o dependencia. Pruebas y límites en `VALIDATION_0320.md`.


## Etapa 0.33.0 — respaldos portátiles y reconstrucción

`backup.rs` conserva el formato gzip/JSON ZASKIA-1/2/3. Rust recorre referencias, lee/codifica adjuntos, serializa con límite de bytes y comprime directamente a un temporal privado exclusivo; solo reemplaza el destino después de cerrar/sincronizar. Se mantiene el tope de 64 MiB descomprimidos/comprimidos y 32 MiB de adjuntos; hasta 20000 referencias/entradas únicas y 1000 conversaciones. No se serializan binarios de modelos, motores o carpetas externas de trabajo completas.

La restauración limita descompresión, comprueba gzip/CRC y JSON y trata los caminos del archivo como claves, nunca destinos. Solo se extraen adjuntos referenciados, con nombres privados generados dentro del temporal de plataforma; las entradas no utilizadas se validan/presupuestan sin escribir archivos. Errores eliminan únicamente temporales creados por la operación. Se rechazan enlaces/reparse points en archivo, destino y raíz temporal.

`backups.project` crea una conversación nueva, copia adjuntos a rutas propias, remapea referencias/mensajes/ramas, filtra opciones y guarda mediante los servicios Rust existentes. Si falla, elimina su propia creación; devuelve solo identidad/opciones, evitando reenviar el cuerpo completo por la ABI. Flutter serializa esta llamada con los guardados de su fachada y conserva el rollback del conjunto si fallan luego ajustes/asistentes/agente. No se afirma una transacción resistente a caída del proceso entre varios registros.

El ABI privado de almacenamiento admite únicamente `backups.export/project` además de sus operaciones anteriores; el ABI general mantiene el límite de 4 MB y no se habilita despacho arbitrario privado para herramientas. `flate2` 1.1.11 usa backend Rust y `base64` 0.22.1; cinco crates nuevos en locks fijados/MSRV 1.85, inventario con 156 avisos comprobados. Evidencia en `VALIDATION_0330.md`.


## Etapa 0.34 — MCP y política de herramientas

MCP HTTP/SSE, validación de destinos, JSON-RPC, catálogos/esquemas, sesiones y cancelación pertenecen ahora a Rust. Flutter mantiene DTO del cliente, callbacks de autorización y registro de adaptadores. El perfil conserva MCP 2025-11-25 sobre loopback sin credenciales, stdio, sampling o elicitation. No se amplía la autoridad del servidor ni se sigue una redirección. La política de identificadores, aprobación y tamaño de salida de herramientas también es Rust.

El registro HTTP admite 16 trabajos; respuestas de 64 KiB y sesiones ASCII de 512 bytes. Timeout absoluto de 45 segundos y cancelación durante cabeceras/cuerpo. El adaptador cancela, drena y libera en finally, incluso al recibir un resultado SSE antes de EOF. Los datos del servidor no conceden permisos. Evidencia en VALIDATION_0340.md. Las menciones anteriores de MCP en Dart describen revisiones históricas.


## Etapa 0.35 — carpeta autorizada y herramientas de archivos

`workspace.rs` valida la identidad del directorio elegido por el usuario, resuelve rutas relativas y rechaza escapes, enlaces/reparse points y nombres protegidos. Posee listado, lectura, hash, respaldo previo, escritura con temporal/sincronización/reemplazo/verificación, mkdir y búsqueda acotada. Flutter mantiene selección de carpeta, DTO y callbacks de cancelación. Documentos conserva la adaptación a sus decodificadores nativos existentes.

Los trabajos se limitan a 16 y se liberan después de detener y drenar; cada escritura conserva exclusión de directorio dentro del proceso. El contenido se limita a 64 KiB, con páginas UTF-16 sin dividir caracteres. Se rechazan archivos especiales antes de leer, con apertura no bloqueante/no-follow en Unix. No se afirma protección formal frente a procesos hostiles del mismo usuario ni reversión automática de cambios ya confirmados. Evidencia en VALIDATION_0350.md.


## Etapa 0.36 — coordinación de descargas y almacenamiento de modelos

`download_queue.rs` selecciona tareas según autorización de red/concurrencia, impide escritores simultáneos del mismo ID/destino, define transiciones y calcula progreso/velocidad. Reconstruye la cola pausada a partir del estado persistido y del parcial. Genera destinos y URL con segmentos escapados. Flutter conserva DTO, ChangeNotifier, selección de carpetas por plataforma y el puente de callbacks; el transporte ya era nativo.

La publicación compara un recibo de identidad/tamaño del archivo abierto y verificado por el transporte contra el parcial actual; el bloqueo de directorio evita intercalado con escritores propios. Identificadores de archivo de 64 bits viajan como cadenas para no perder precisión en JSON/Dart. Una sustitución atómica entre verificación y publicación se rechaza. No se afirma defensa formal frente a modificaciones de procesos hostiles del mismo usuario.

`model_storage.rs` crea/canonicaliza raíces, suma tamaños sin seguir enlaces y elimina únicamente parciales de los patrones administrados anteriores. Deduplica raíces, respeta raíces superpuestas, omite preferencias vacías y parciales bloqueados por otro escritor. Recorrido limitado a 100000 entradas por raíz. La cancelación prevalece sobre una pausa posterior y no se convierte en Pausada al finalizar. Evidencia en VALIDATION_0360.md.

Siguen pendientes coordinación global de respaldos, terminal aislada y partes de ejecución/multimedia, diagnósticos, métricas y mantenimiento. La migración completa y las pruebas físicas no se declaran terminadas.


## Etapa 0.37 — proceso de terminal aislada

`sandbox.rs` valida programa/argumentos y capacidad de carpeta, construye el aislamiento bubblewrap y posee sondeo, proceso, stdout/stderr, cancelación y finalización. El adaptador Flutter solo registra la herramienta aprobable y transforma DTO/cancelaciones. No hay shell implícito ni alternativa sin aislamiento. En Linux se conservan --unshare-all, entorno vacío con PATH/HOME/LANG explícitos, /usr/bin y bibliotecas de solo lectura, /tmp efímero y únicamente la carpeta aprobada en /work como almacenamiento persistente escribible. Otros sistemas devuelven no disponible.

Hasta cuatro trabajos: 32 KiB de salida combinada cruda, 60 segundos (sondeo: 5), prlimit de 1 GiB de direcciones, 64 procesos, archivos de 32 MiB y 30 segundos CPU. El trabajador espera/recolecta el proceso y sus lectores antes de permitir release. La fachada cancela, drena y libera incluso ante errores. La aprobación procede del registro de herramientas, no de los argumentos del modelo; Rust la exige de nuevo en la solicitud interna.

Las pruebas de política no sustituyen ejecución aislada: si el host prohíbe namespaces, sondeo=false y los fixtures reales se omiten explícitamente. No se declara certificación de sandbox ni de sistemas no Linux. Evidencia en VALIDATION_0370.md.


## Etapa 0.38 — coordinación integral de respaldos

`backup_coordinator.rs` decide planificación programada y posee exportación/restauración completa sobre los servicios nativos existentes. Lee conversaciones estrictamente, asistentes y archivo portable del agente; valida registros opcionales aunque no se elijan para importar. Nunca restaura conexiones MCP, espacios externos autorizados ni permisos. Valida identidades duplicadas antes de crear conversaciones. Crea staging privado propio y elimina únicamente ese staging al terminar.

Ante fallo posterior, revierte biblioteca del agente con compare-and-save, tareas/conversaciones creadas por esta restauración y ajustes previamente guardados. Si la reversión falla, devuelve un error explícito. No se afirma una transacción resistente a caída del proceso ni aislamiento global frente a toda edición concurrente de otras instancias. Un mutex nativo impide dos coordinaciones de respaldo simultáneas.

Flutter conserva temporizador de plataforma, selección de opciones/rutas y DTO. Sus fachadas de conversaciones/asistentes serializan las operaciones nativas con sus guardados. La fachada de ajustes publica la configuración restaurada en memoria solo tras éxito completo; una edición UI posterior prevalece y su guardado espera la operación en curso. Se conservan rutas y programación del equipo destino. Evidencia en VALIDATION_0380.md.


## Etapa 0.39 — IO de modelos y documentos

`model_storage.rs` importa mediante descriptor compartido, comprueba magia GGUF, conserva el nombre elegido, copia por streaming a carpeta privada nueva y publica solo tras sincronizar y volver a comprobar la versión. Rust detecta archivos GGUF divididos y planifica la eliminación: coincidencias con cola/modelo elegido, descarga activa, recibo de identidad/tamaño del archivo confirmado y eliminación exclusiva de ese archivo. Flutter mantiene diálogo y descarga del modelo de memoria. Los índices de tareas se aplican a una instantánea de sus DTO.

Se conserva la posibilidad de eliminar un archivo de solo lectura cuando su directorio permite eliminarlo: la exclusión requiere bloqueo, no permiso de escritura del contenido. Los parciales tampoco se eliminan si otro escritor tiene el archivo abierto. La publicación de descargas mantiene el descriptor bloqueado durante el rename para no abrir una ventana entre comprobación y publicación.

`document_files.rs` posee lectura, metadatos, límites de 10 MiB/1 M de unidades UTF-16, extensiones y caché de tres documentos. Un cambio de identidad/tamaño/fecha invalida caché y cualquier handoff de PDF. Rust ejecuta Poppler en Linux con salida acotada y timeout de 30 segundos; Windows mantiene su worker Rust anterior. Android/macOS conservan sus decodificadores de plataforma y devuelven páginas a Rust para comprobar versión y segmentar. Formato de contexto y filtrado de citas también son Rust. No se añade OCR. Evidencia en VALIDATION_0390.md.


## Etapas 0.40–0.44 — recursos, registros y transporte multimedia

Rust posee detección/interpretación de recursos y recomendaciones conservadoras, métricas y contadores de rendimiento, informes y registro privado, persistencia de galería, transformaciones de flujos API, catálogo inicial y selección de actualizaciones. Flutter mantiene relojes, notificaciones, DTO, selección de rutas y aprobación del usuario.

El transporte de motores multimedia es nativo: HTTP(S) verificado, red, cancelación, JSON de 16 MiB, subida multipart de 64 KiB por bloque y descarga a temporal privado con publicación. Las solicitudes están limitadas a 16; la fachada cancela/drena/libera sin detener trabajos ajenos. Hugging Face reutiliza el adaptador de JSON nativo. La dependencia directa futures-core ya existía en los locks. La coordinación ComfyUI, instalación/vida de motores y partes de mantenimiento continúan pendientes. Validación por revisión en VALIDATION_0400.md a VALIDATION_0440.md.


## Etapa 45 — gestión de motores

Registros, publicación y rollback con comparación de versión, planes fijados a commit, componentes y validación de releases se ejecutan en Rust. Linux usa un hilo propietario y wrapper obligatorio para cada proceso, con cancelación del grupo propio, límites, restablecimiento de señales heredadas y cierre al morir la aplicación. Se corrige la representación canónica al comparar rutas de eliminación en Windows. Véase `VALIDATION_0450.md`. El controlador multimedia y partes de importación/exportación siguen en revisión.


## Etapa 46 — protocolos multimedia

Rust interpreta nodos, envío e historial de ComfyUI, selecciona descriptores de archivos compatibles y construye los planes de imagen y solicitudes de voz. Flutter conserva HTTP como fachada al transporte Rust, temporizadores y notificaciones. La cancelación elimina únicamente la entrada propia de la cola y cierra sus conexiones: un trabajo externo ya ejecutándose puede continuar, porque la interrupción global no garantiza propiedad ante carreras. Véase `VALIDATION_0460.md`.


## Etapa 47 — limpieza confirmada

El descubrimiento y borrado de datos propios se ejecutan en Rust. El plan registra identidad de los destinos y sus antecesores, rechaza raíces compartidas y enlaces, deduplica carpetas contenidas y permite reintentar destinos ya borrados. Flutter conserva las rutas privadas proporcionadas por cada plataforma, la confirmación y solicitud de desinstalación al sistema operativo. Véase `VALIDATION_0470.md`.


## Etapa 48 — intercambio de archivos y últimos accesos de datos

Importación y Markdown de conversaciones, lectura/escritura del selector, vistas del espacio de trabajo validadas con su capacidad, exportación de galería con copia de flujo, preparación/semilla de flujos, comprobación de carpetas, instantáneas de tareas y limpieza de respaldos pasan a Rust. La limpieza de descargas compara identidad de carpeta y versión del archivo antes de eliminar; conserva archivos reemplazados o modificados. Véase `VALIDATION_0480.md`.


## Corrección 0.48.1 — auxiliares de motores

Un supervisor Linux permanece en el grupo propio y termina ese grupo si muere la aplicación. El ejecutable conserva su código/señal de salida. La preparación nativa anterior a exec comprueba el padre y establece una señal de cierre para cubrir la transición al supervisor. Se prueban procesos auxiliares reales con fixtures locales. Los procesos que se separen deliberadamente del grupo no forman parte de esta garantía. Véase `VALIDATION_0481.md`.


## Corrección 0.48.2 — paquete portable Windows

El paquete incluye el runtime Visual C++ x64 del directorio redistribuible del constructor. La comprobación PE exige los ejecutables/librerías y sus dependencias CRT locales; no considera suficiente que el constructor ya tenga el runtime instalado. La auditoría registra procedencia, versiones, copyright y hashes. Véase `VALIDATION_0482.md`.
