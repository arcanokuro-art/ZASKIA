# ZASKIA 0.18 — interfaz monocromática

Referencia visual: Jan Desktop. Implementación propia en Flutter, sin copiar código, imágenes, logotipos o recursos de Jan.

- Barra de navegación estrecha y panel independiente para conversaciones.
- Ajustes al pie, Nuevo chat visible, buscador de nombres del historial (incluye archivados y conserva la autenticación existente al seleccionar una conversación bloqueada).
- Selector de IA en el encabezado, enlazado a Mis IA y al motor actual.
- Inicio más ligero con preparación de texto y accesos multimedia que mantienen el aviso de preparación adicional.
- Compositor rectangular con dos líneas iniciales y adjuntos, envío, parada y atajos existentes.
- Blanco, negro y grises en temas claro y oscuro. No hay migración de datos.

Recomendaciones pendientes, no implementadas en este cambio: asistentes personalizados, documentos con búsqueda y citas, progreso/revisión de tareas, memoria editable enriquecida y API local propia. Integración de agentes separada de la interfaz para evitar atribuirles funciones sin probar.

Validación: pruebas existentes de conversación, cambio de tamaño, borradores, modelos y ajustes; búsqueda nueva y estados sin resultados. Las compilaciones de CI validan Android ARM64 y Debian amd64. No se afirma validación en todos los dispositivos ni paridad funcional con Jan.
