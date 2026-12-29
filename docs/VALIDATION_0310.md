# Validación 0.31.0

Continuación sobre d74f0ec (0.30). Esta etapa traslada el controlador del agente a Rust y corrige la detección de conflictos de archivos parciales. No cierra todos los motores, adaptadores o validaciones físicas del proyecto.

## Implementación y límites

- Rust posee las sesiones (máximo 32), fases, iteraciones/plazo, protocolo, contexto, gramática, salida (32768 unidades UTF-16), recuperación JSON, decisiones, presupuestos, obligaciones de lectura y evidencia de finalización.
- Flutter mantiene conducción de streams, diálogos de permiso, persistencia/notificación de eventos y ejecución mediante los adaptadores existentes. La intención se guarda antes de efectos. El núcleo no concede permisos ni ejecuta una herramienta por sí mismo.
- El mensaje completo y compacto del modelo conserva su contrato anterior; prueba dorada y orden de propiedades de gramática. La truncación conserva Unicode válido. El presupuesto se carga antes del parseo y se comparte con analistas secuenciales; una denegación es terminal.
- Un error de salida libera la sesión, cancela el transporte y permite otra tarea. Un fallo nativo aborta, sin sustituir verificación o permisos con una respuesta de éxito.
- Descargas: SHA-256 del parcial antes de HTTP y bajo bloqueo exclusivo antes de escribir detecta ediciones de igual tamaño incluso con mtime conservado. Añade lectura de disco al reanudar, usando bloques de 64 KiB y cancelación. El harness comprueba alias tras liberar el bloqueo obligatorio Windows.
- No se incorporan motores, pesos ni dependencias nuevas. Se conservan lockfiles y avisos de 0.30. Se reubica el módulo de pruebas de providers para que Clippy --all-targets pueda comprobarlo sin suprimir advertencias.

## Pruebas locales

125 pruebas Flutter aprobadas; una neural omitida explícitamente por falta de GGUF/motor en el entorno local. Incluyen tareas reales de archivos con runtime de respuestas controladas, verificación tras escritura, denegación sin reintento, presupuesto de analista, cancelación de aprobación y recuperación tras salida excesiva. Estas pruebas no se presentan como inferencia neural.

55 fixtures ABI existentes y 13 regresiones de HTTP/TLS/archivos aprobaron. La comparación independiente del protocolo completo contra el Dart anterior fue idéntica byte a byte. Núcleo Rust, puente ABI, Clippy con advertencias como error y análisis Flutter se comprueban antes del commit.

## CI

La matriz nueva se inicia al guardar el código. Los éxitos de Android/Debian 0.30 no certifican el controlador nuevo. Windows debe volver a comprobar las dos regresiones; los escritorios deben ejecutar GGUF real y Linux el agente de archivos con el controlador de producción. Se registrarán los resultados y artefactos de la revisión exacta cuando terminen.

## Pendientes externos y de implementación

La orquestación/publicación de descargas, herramientas/permisos/MCP, transporte JNI/Ollama y compresión/coordinación de respaldo conservan adaptadores Dart. No se certifican motores multimedia completos, inferencia de todos los formatos, GPU/NPU, dispositivos físicos de 4 GB ni firma/notarización Apple o distribución comercial. No se fusiona main ni se empaquetan pesos de pruebas.


Windows detectó conversión CRLF en el fixture dorado durante checkout (el protocolo de producción conserva LF). Se fija `-text` para ese fixture en .gitattributes: se mantienen la igualdad exacta y el contrato original, sin normalizar la aserción. La matriz de la corrección se ejecutará de nuevo; el fallo del primer intento no se cuenta como aprobación.
