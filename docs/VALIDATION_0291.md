# Validación 0.29.1

Incluye la política de descargas de 0.28 y el registro de verificación/presupuestos del agente de 0.29. Rama existente, sin fusión ni publicación comercial.

## Corrección

Al rechazar un bloque HTTP mayor que el intervalo anunciado, el segundo cierre de un sink ya cerrado podía ocultar FormatException: Tamaño excedido con un error secundario FileSystemException: File closed. El bloque de limpieza conserva ahora la excepción original. El camino exitoso sigue esperando el cierre del archivo y propagando cualquier error de escritura/cierre antes de completar la descarga.

Dos regresiones usan servidores HTTP locales reales: el cuerpo chunked excesivo se rechaza sin añadir bytes al parcial y mantiene el mensaje original; un destino que es un directorio produce FileSystemException y conserva el directorio. El harness Dart independiente también ejecutó ambos casos contra el código de producción.

## Validación local

- Flutter 3.32.8/Dart 3.8.1: análisis sin incidencias, 122 pruebas aprobadas y una neural omitida explícitamente por falta de pesos/motor locales.
- Dependencias con las versiones originales de pubspec.lock; http/http_parser coinciden con los SHA-256 fijados. El lockfile permanece intacto.
- El núcleo Rust no cambia respecto de 0.29: 12 pruebas del núcleo y 55 fixtures ABI aprobados, Clippy sin advertencias y biblioteca de producción reconstruida.
- Versionado 0.29.1+45 para distinguir el APK y los paquetes de la revisión anterior.

Las compilaciones de esta revisión se registrarán cuando terminen. Los paquetes de commits anteriores no incluyen esta corrección.

## Pendientes

No termina la migración de HTTP/hash/IO, del bucle completo de agente, herramientas/permisos/MCP ni Android/Ollama. Tampoco certifica motores multimedia completos, todos los formatos externos, GPU/NPU, dispositivos físicos de 4 GB, firma/notarización Apple o distribución comercial. Se conservan las limitaciones documentadas en ACCEPTANCE_CHECKLIST.md y RUST_MIGRATION.md.
