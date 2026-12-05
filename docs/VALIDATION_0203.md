# Validación del rediseño modular 0.20.3+34

Código comprobado: `94f79fba1292de21a2f4646bab48d1e85120bf86`. Las revisiones posteriores de esta página y capturas no cambian el ejecutable.

- Debian: https://github.com/arcanokuro-art/ZASKIA/actions/runs/47515799383 — aprobado. Análisis sin incidencias, 100 pruebas Flutter aprobadas; el fixture GGUF se ejecuta por separado (la suite general lo omite cuando no hay pesos).
- Rust: una prueba aprobada y biblioteca empaquetada.
- Inferencia GGUF real y variante CPU sin AVX/SSE4.2: aprobadas.
- Tarea real del agente: escritura y lectura de hello.txt, contenido exacto Hola ZASKIA y SHA-256 coincidente; dos permisos concedidos por el harness; mismo modelo cargado. Evidencia: `evidence/agent-native-0203.json`.
- Siete pruebas Python aprobadas localmente.
- Aplicación Debian instalada capturada en claro/oscuro 1366×768 y ancho 800. Revisión visual sin solapamientos en esas vistas. Son capturas nativas, no maquetas. No son una prueba física de Android o Windows.
- Android: https://github.com/arcanokuro-art/ZASKIA/actions/runs/47515799404 — compilación en curso al crear este registro; análisis y tests aprobados.
- Windows: https://github.com/arcanokuro-art/ZASKIA/actions/runs/47515799368 — aplicación compilada; motor/empaquetado en curso al crear este registro.

## Capturas

![Claro](evidence/ui-0203-workspace-light-1366.png)
![Oscuro](evidence/ui-0203-workspace-dark-1366.png)
![Tablet](evidence/ui-0203-workspace-light-800.png)

No se modificaron motores, permisos, modelos ni formatos persistidos. Los controles Linux/Windows requieren los runners configurados por los scripts de tool/. Android mantiene la ventana del sistema; macOS no recibe controles personalizados en este cambio. No se certifica rendimiento en 4 GB ni inferencia Windows por el smoke de arranque. No fusionado ni publicado comercialmente.
