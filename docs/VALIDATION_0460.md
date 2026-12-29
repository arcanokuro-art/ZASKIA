# Validación 0.46.0

Los planes y reglas de protocolo multimedia pasan a Rust: grafos de imagen, lista de modelos, campos de síntesis/transcripción, comprobación de nodos, aceptación de tareas, historial, resultados compatibles y cancelación de la cola propia. Las pruebas usan únicamente JSON y respuestas ficticias; no ejecutan modelos ni generan contenido multimedia.

Siete casos cubren conexiones y tipos numéricos, nodos faltantes y rechazo, identidad de historial y errores, filtrado de extensiones, respuestas tipadas, campos de voz y ausencia de interrupción global. La cancelación cierra las conexiones propias y elimina su entrada de cola. Un trabajo que ya se ejecuta en un motor externo puede continuar; no se usa una interrupción global que pueda detener otro cliente después de una carrera.

También se ajustó la limpieza de descargas: el guardián del parcial solo se activa después de crear el archivo exclusivo, por lo que un fallo al crearlo no elimina un archivo ajeno. Flutter conserva programación de consultas, temporizadores, mensajes y rutas del selector. La limpieza de resultados fallidos y otras operaciones de importación/exportación aún están en revisión.
