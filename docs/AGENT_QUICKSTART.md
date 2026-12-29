# Probar Chat y Agente

Este es un piloto de la rama de integración. La versión estable anterior se conserva en su rama.

1. Instala el APK o DEB generado por los flujos de esta rama.
2. En **Mis IA**, elige un modelo que ya tengas. No se descarga otra copia por usar el agente.
3. En el encabezado, abre **Modo de trabajo** y elige **Modo Agente**.
4. Puedes usar la carpeta de trabajo privada del proyecto o elegir otra carpeta.
5. Escribe un objetivo sencillo, por ejemplo: «Crea estudio.md con un plan de estudio de tres días».
6. Pulsa **Iniciar tarea**. ZASKIA mostrará las acciones que requieren permiso antes de ejecutarlas. Puedes denegarlas o detener la tarea.
7. Abre el resultado en la vista previa o expórtalo. El historial muestra las herramientas utilizadas y las fuentes consultadas.

**Habilidades y memoria** permite guardar procedimientos y notas propias del proyecto. La memoria del proyecto también se utiliza en Chat. Una habilidad importada llega desactivada y no concede permisos.

**Opciones avanzadas** contiene el analista secuencial, MCP local y tareas programadas. La terminal solo aparece en Linux si la prueba de aislamiento funciona. No se utiliza Termux ni se ejecuta una terminal sin aislamiento como alternativa.

Un modelo puede conversar bien y aun así no seguir correctamente un protocolo de agente. Si falla, la tarea termina con un estado visible; no se interpreta texto arbitrario como un comando. El protocolo compacto reduce contexto, pero no garantiza que cualquier modelo funcione con cualquier cantidad de RAM.

Los fragmentos de documentos se muestran como fuentes. Una escritura se comprueba en disco, pero una respuesta del modelo no constituye una demostración automática de que todas sus afirmaciones son correctas.

Las tareas programadas solo se ejecutan con la pantalla del agente abierta, como pantalla activa, y ZASKIA en primer plano. En Ajustes puedes crear un respaldo ZASKIA-3 con conversaciones, adjuntos, asistentes, habilidades, memoria, programaciones e historial del agente. Al restaurar puedes elegir importar también el agente; sus habilidades y programaciones llegan desactivadas. Las conversaciones y registros reciben identificadores nuevos; se conservan los datos del destino. La conexión MCP no se importa.

El historial restaurado no lleva sus carpetas ni archivos de trabajo. Conserva los resultados como historial, pero no permite abrir/exportar esos archivos desde rutas del equipo anterior. Retomar una tarea crea una ejecución nueva en la carpeta elegida actualmente y vuelve a pedir los permisos necesarios. Usa la exportación explícita de archivos para conservar sus resultados. Los modelos y binarios de motores tampoco se incluyen en el respaldo. Los respaldos antiguos ZASKIA-1/2 siguen siendo legibles.
