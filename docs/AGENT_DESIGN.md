# Decisiones de arquitectura — piloto 0.20

## Un solo ejecutor

`InferenceBroker.of(runtime)` mantiene una cola FIFO por ModelRuntime. Chat y Agente comparten el objeto que ya estaba en ChatScreen y el NativeTextEngine predeterminado sigue compartido. Cambiar modo no importa ni copia modelos. La cancelación de una solicitud pendiente no detiene al propietario activo. Los subagentes son secuenciales y heredan el mismo broker.

ModelRuntime conserva streaming, CPU, parámetros, contexto, Ollama y cancelación. Se añade inyección de motor solo para la prueba real y salidas JSON con esquema mediante `format` en Ollama y `response_format` en llama-server. Android conserva el plugin nativo; allí el esquema no fuerza el muestreo y el JSON se valida antes de ejecutar acciones. No se declara soporte general de llamadas nativas OpenAI/Ollama `tool_calls`: el protocolo de decisiones del agente es propio y explícito.

## Agente acotado

AgentRunner alterna decisiones `tool`/`final`, resultados observados y corrección de errores. Guarda intención antes de efectos; valida esquema, herramienta y permisos antes de ejecutar. Ocho iteraciones, cinco minutos y presupuesto conservador de salida por defecto; el contexto y los tokens por paso están acotados. El presupuesto se comparte con el analista. Una respuesta mal formada no se interpreta como código ejecutable. Dos errores de formato detienen la tarea con un estado visible.

Los estados y resultados se persisten en JSON atómico bajo la carpeta privada de ZASKIA. Al recuperar una tarea que estaba ejecutándose se marca interrumpida. Retomar crea una nueva ejecución con evidencia anterior y obliga a comprobar el estado actual; no reproduce automáticamente comandos pendientes. La respuesta del modelo no es prueba de corrección semántica: la interfaz distingue texto generado, resultados de herramientas y archivos comprobados mediante SHA-256.

## Herramientas y permisos

`ToolRegistry` declara identificador, descripción, esquema, riesgo, plataformas, timeout y cancelación. Implementa un subconjunto restringido de JSON Schema, con rechazo de restricciones no soportadas. Los argumentos desconocidos se rechazan antes de pedir permiso. La autorización se recibe de la UI y nunca del modelo, del contenido de un documento o de un servidor MCP.

`WorkspaceAccess` admite una raíz elegida por el usuario o una carpeta privada del proyecto. Rechaza rutas absolutas, escapes y enlaces simbólicos en los componentes; `.git` queda protegido frente a los adaptadores de archivos. Las escrituras existentes requieren el hash de una lectura anterior, preservan copia y sustituyen mediante rename; después se comprueba el hash real. No hay herramienta de borrado arbitrario. El exportado es una acción explícita del usuario. La vista previa de resultados es texto: no ejecuta scripts ni abre lanzadores generados.

La cancelación revoca el token y detiene solicitudes de inferencia/procesos/conexiones asociados. Algunas operaciones nativas de lectura o un rename ya iniciado pueden terminar; no se revierte un cambio ya confirmado por fingir que nunca ocurrió. La recuperación muestra el historial y permite inspección. Esta validación de rutas no equivale a una prueba formal frente a modificaciones simultáneas hostiles del directorio por otro proceso con los mismos permisos.

## Terminal

Solo Linux y solo tras una prueba efectiva de bubblewrap. No existe alternativa sin aislamiento. Se utiliza namespace de PID/red/usuario, raíces del sistema de solo lectura y únicamente `/work` como almacenamiento persistente escribible. Se eliminan variables heredadas; HOME y temporales son privados. `prlimit` acota espacio de direcciones a 1 GiB por proceso, procesos a 64 según límites del usuario, tamaño de archivo a 32 MiB y CPU a 30 s; además hay timeout global de 60 s y salida de 32 KiB. Cada comando requiere confirmación, incluso si el usuario permitió lecturas. No es una garantía de consumo agregado de toda la máquina ni sustituye cgroups.

Android no utiliza Termux ni promete terminal de escritorio. Windows/macOS no exponen esta herramienta mientras no exista aislamiento comprobado. Los respaldos de la herramienta de escritura de archivos no son snapshots de todos los efectos de un proceso de terminal.

## MCP

Perfil inicial limitado, no certificación de conformidad completa: Streamable HTTP en `127.0.0.1`/`::1`, revisión 2025-11-25, JSON y SSE para respuesta directa, sesión y descubrimiento de hasta doce herramientas compatibles con el validador. No se permiten redirecciones, credenciales en URL ni destinos elegidos por el modelo. Cada llamada es de riesgo externo y requiere autorización aunque el servidor afirme ser de solo lectura. Las instrucciones del servidor no se ejecutan. Se envía cancelación de mejor esfuerzo; un servidor externo puede haber aplicado efectos antes de recibirla.

No se implementan todavía MCP 2026-07-28, OAuth, muestreo del servidor, elicitation, roots, paginación completa, reanudación SSE ni servidores stdio. Son extensiones pendientes con pruebas y manejo de credenciales específicos. Fuentes: https://modelcontextprotocol.io/specification/2025-11-25/basic/transports y /basic/lifecycle .

## Memoria, habilidades y automatización

Se conservan asistentes, notas, documentos y proyectos existentes. La memoria personal existente y la memoria del proyecto escrita por el usuario se comparten con Chat. Habilidades son instrucciones de datos; se pueden crear, editar, activar, desactivar, importar y exportar. Una habilidad importada está desactivada y no puede registrar ejecutables ni otorgar permisos. Se puede editar/borrar el texto de memoria y exportarlo; el historial de tareas puede exportarse o eliminarse con confirmación sin borrar archivos de trabajo.

Las tareas programadas son optativas y solo se ejecutan con esta pantalla como ruta activa y aplicación en primer plano. No hay servicio en segundo plano ni promesa de notificaciones cuando ZASKIA está cerrada. Al volver se procesa una tarea vencida, sin bucles de recuperación de ejecuciones repetidas. Los permisos no se restauran desde las habilidades o la memoria.

El respaldo clásico de conversaciones no se presenta como respaldo completo de todos los nuevos espacios de trabajo o carpetas externas; se mantienen exportaciones explícitas de tarea, memoria y archivos. La integración de esos datos en un respaldo portable completo requiere migración y pruebas adicionales.

## Perfil compacto y límites de observación

Con contextos de hasta 2048 se utiliza un catálogo compacto y un protocolo más breve. Para contextos de 1024 o menos se limita la salida por paso a una cuarta parte de la ventana. La autorización y la validación no se relajan. Las observaciones se recortan de forma conservadora; las lecturas colocan primero el hash y la ubicación para no perder el control de versiones al truncar texto. Los contextos extremadamente pequeños, instrucciones extensas o archivos grandes pueden requerir un modelo/contexto diferente y producen un error explícito antes de ejecutar acciones no válidas.

## Corrección de la continuación desde 4db9202

La prueba real con Qwen 0.5B demostró que generar JSON válido no equivale a ejecutar una tarea. El modelo eligió `final` con la respuesta «{», sin un solo intento de herramienta. El ejecutor lo aceptó como completado y la siguiente comprobación encontró que hello.txt no existía. No fue una denegación de permisos ni un fallo de carga GGUF. Se conserva la evidencia previa en `docs/evidence/agent-native-before.json`.

Las decisiones se restringen ahora a las herramientas realmente registradas y sus esquemas completos. Se rechazan respuestas finales sin contenido significativo; una respuesta válida sin resultados de herramientas queda en `answer_only`, sin confirmar acciones. Los resultados de error, procesos fallidos o verificaciones negativas tampoco constituyen evidencia de éxito. Se conserva la prueba positiva de crear y leer el archivo con el modelo real, sin crear el archivo desde la prueba ni sustituir el modelo por una simulación.

El error independiente de limpieza era `unloadLocal → save → path_provider` en una prueba sin binding inicializado ni ruta de estado aislada. ModelRuntime admite un archivo de estado inyectado; el harness nativo usa pruebas Dart sin binding de interfaz y limpia únicamente su estado temporal. Un binding de widgets interceptaría HTTP y bloquearía la conexión real al motor local, como confirmó la ejecución 47226270131. La ruta de preferencias se conserva separada de la selección del motor.

Al pausar la app se cancela la tarea si no se autorizó trabajo en segundo plano, incluyendo permisos pendientes. Una aprobación que termina tarde comprueba de nuevo el token antes de cambiar el estado o ejecutar. El test de ciclo de vida comprueba que no se escribió el archivo y que, al volver, el diálogo se cerró y la tarea sigue detenida. No se espera a que termine una animación de progreso indeterminada para probar esa condición.

La publicación de prueba es una prerelease identificada por revisión; solo se habilita tras validación Linux/archivo real y los trabajos Android/auditoría de la misma revisión. No se fusiona la rama ni se publica comercialmente; las versiones piloto con sufijo no se ofrecen como actualización estable por el comparador actual.

El protocolo completo incluye ejemplos de decisiones de archivo únicamente si esas herramientas están registradas. El objetivo permanece en el contexto protegido de truncamiento; no se reenvía la orden completa como una solicitud nueva tras cada resultado. Las observaciones identifican la herramienta que produjo los datos y piden continuar desde ese resultado. Los ejemplos no sustituyen decisiones del modelo, resultados de herramientas ni permisos. Los ensayos directos de prompt son diagnósticos, no se cuentan como la prueba real de archivos.

Las escrituras verificadas por el adaptador crean una obligación de lectura independiente dentro de la tarea. El esquema no ofrece final mientras haya rutas pendientes; si un backend ignora ese esquema, la validación del ejecutor también rechaza la finalización. Solo files.read con la misma ruta y SHA-256 resuelve la obligación. No se ejecuta una lectura automática ni se concede permiso implícito. Los errores ENOENT conservan file-not-found para permitir recuperación sin inventar el estado de disco.

El esquema de muestreo de files.write omite expectedSha256 hasta haber obtenido versiones mediante files.read, y después limita el valor a hashes observados en la tarea. Tras una escritura se invalida su versión observada hasta leer de nuevo. El adaptador sigue comprobando la versión real antes de reemplazar: esta restricción de generación no concede capacidad de escritura ni sustituye el control en disco. Un hash enviado para crear un archivo inexistente sigue siendo rechazado, ahora con file-create-omit-hash para que el modelo pueda corregir sus argumentos.
