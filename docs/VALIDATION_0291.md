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

## Matriz aprobada

Código verificado: 3abb715a5df53079ba38c4844f671a83661550e0. Los informes posteriores no cambian el código de aplicación.

| Destino | Ejecución aprobada | Paquete |
|---|---|---|
| Debian amd64 | [52136165802](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52136165802) | [DEB](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52136165802/artifacts/17986807451) |
| Android ARM64 | [52136165803](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52136165803) | [APK firmado](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52136165803/artifacts/17987286776) |
| Windows x64 | [52136165834](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52136165834) | [Portable](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52136165834/artifacts/17987431549) |
| macOS Apple Silicon | [52136165897](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52136165897) | [Bundle ARM64](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52136165897/artifacts/17986963758) |
| macOS Intel | [52136165897](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52136165897) | [Bundle Intel](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52136165897/artifacts/17986624309) |

Se verificaron inferencia GGUF real y cierre de procesos en escritorios, tarea real de agente con archivos en Linux, lector PDF Windows también empaquetado y PDFKit real en ambos macOS. Apple conserva firma ad hoc: el test de motor por ABI antes de la firma heredada y el arranque del bundle firmado son pruebas separadas; no certifican toda la interacción con modelos elegidos desde la aplicación sandboxed.

IDs, SHA-256 de los ZIP de Actions, pasos aprobados y reportes nativos están en evidence/validation-0291.json. Los hashes del ZIP no son los de los ejecutables internos. Los artefactos pueden requerir acceso al repositorio y caducan según su retención. Los paquetes de revisiones anteriores no incluyen esta corrección.

## Pendientes

No termina la migración de HTTP/hash/IO, del bucle completo de agente, herramientas/permisos/MCP ni Android/Ollama. Tampoco certifica motores multimedia completos, todos los formatos externos, GPU/NPU, dispositivos físicos de 4 GB, firma/notarización Apple o distribución comercial. Se conservan las limitaciones documentadas en ACCEPTANCE_CHECKLIST.md y RUST_MIGRATION.md.
