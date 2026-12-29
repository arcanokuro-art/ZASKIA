# Comprobación local de encabezados 0.27

Se crearon mediante la ABI Rust 25 conversaciones reales de 1 MiB de cuerpo cada una. La primera consulta de resúmenes leyó 25 archivos; siete consultas posteriores tuvieron 25 aciertos de caché y cero lecturas del cuerpo. Los metadatos del sistema de archivos se siguen comprobando.

Medición en el entorno de desarrollo Linux: 17.303 ms con la caché de encabezados vacía, mediana 0.240 ms caliente. No se vació la caché del sistema operativo: se escribieron los archivos antes de medir. No mide toda la UI, inferencia, disco frío ni hardware físico de 4 GB. Datos en evidence/project-header-benchmark-0270-local.json.

El criterio de regresión en tool/test_rust_core.py exige lecturas cero en caliente, invalidación por escritura/cambio externo y lectura completa al abrir. La caché no autoriza acceso. Límite de 8 MiB de JSON / 2048 encabezados / 64 KiB por entrada, TTL 30 s; el límite de JSON no es una medición exacta de todos los gastos de memoria del proceso.
