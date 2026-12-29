# Validación 0.25.0

Código: `769bf1ed94422bf00ef37bf2d1730a0cbfe2dc31`; correcciones del harness: `4cc4ba1f4a4d6155d11243c4d97c954d35f1ab95`. Rama existente y PR #2, sin fusión ni publicación comercial.

| Plataforma | Ejecución aprobada | Artefacto de aplicación |
|---|---|---|
| Android ARM64 | [52038343542](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52038343542) | [APK](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52038343542/artifacts/17946734894) |
| Debian amd64 | [52038343552](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52038343552) | [DEB](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52038343552/artifacts/17947012673) |
| Windows x64 | [52038349009](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52038349009) | [Portable](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52038349009/artifacts/17947492061) |
| macOS ARM64 / Intel | [52038343534](https://github.com/arcanokuro-art/ZASKIA/actions/runs/52038343534) | Artefactos por arquitectura en esa ejecución |

Cada trabajo completó análisis, 114 pruebas Flutter y 49 fixtures ABI del núcleo real. La prueba nativa dependiente de GGUF se omite en la suite genérica porque requiere pesos/motor; se ejecutó después, separadamente y sin omisión, en Debian con archivo real. Inferencia GGUF, ciclo de vida del proceso y generación se comprobaron en los trabajos de escritorio; no son pruebas de GPU ni mediciones físicas de 4 GB.

La primera revisión falló por separadores numéricos del fixture no admitidos en Dart language level 3.4 y por la lectura Python del JSON UTF-8 con la codificación predeterminada de Windows. Se corrigieron ambos casos; no se desactivaron asserts ni se aumentó el requisito de SDK. El fixture Windows añade además un nombre de archivo chino.

Catálogo/cola persistentes y validación son Rust; HTTP, IO reanudable y hash de transferencias aún son Dart. Listado de historiales bajo demanda hasta 32 MiB y respaldo que preserva el archivo anterior ante datos ilegibles. No se declara la migración completa. La extracción PDF Windows y la caché de encabezados se implementan después, no forman parte de estos resultados 0.25.
