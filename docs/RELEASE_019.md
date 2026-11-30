# ZASKIA 0.19 — identidad, asistentes, fuentes y rendimiento

> Documento histórico de 0.19. La identidad anterior quedó sustituida en 0.19.1; consulta [BRANDING.md](BRANDING.md).

Identidad: icono proporcionado por el usuario; obsidiana #090D16, blanco #FFFFFF y cian #00A3FF. El nombre ZASKIA es un recurso gráfico generado con Nebula. El archivo de fuente no se distribuye. Los derechos de uso del recurso de marca corresponden a la licencia obtenida por su propietario. La barra de título nativa sigue siendo dibujada por el sistema operativo.

La interfaz toma como referencia los patrones de Jan Desktop: navegación y conversaciones a la izquierda, modelo y asistente arriba, contexto/documentos al lado derecho en ventanas amplias o en un panel en ventanas estrechas. Es una implementación propia en Flutter. No incorpora el agente de Jan ni sus marcas o recursos.

## Prioridad 1: asistentes

Asistentes iniciales Estudiar, Escribir y Programar; crear, editar, eliminar, seleccionar y ajustar creatividad. Son instrucciones para el modelo seleccionado, no nuevos modelos descargados. Cada conversación conserva una copia de sus instrucciones y creatividad; editar o eliminar un perfil no modifica silenciosamente conversaciones anteriores. Los datos se guardan localmente bajo el soporte de la app, cubiertos por la desinstalación de datos.

## Prioridad 2: documentos y citas

PDF con texto en Linux (pdftotext/poppler-utils, dependencia del paquete) y Android (PDFBox Android, procesamiento fuera del hilo de UI). Texto UTF-8: TXT, MD, CSV, JSON y archivos de código admitidos. Hasta 10 MB y un millón de caracteres por archivo, 100 primeras páginas de PDF y 10 documentos por consulta. Los escaneos requieren OCR, aún no incluido. DOCX/XLSX/PPTX no están cubiertos por esta entrega.

Los archivos seleccionados como referencias permanecen en la conversación. Los adjuntos aplican al mensaje actual. La recuperación es léxica y local, sin embeddings ni servicio externo. Se envían fragmentos limitados por presupuesto; los resúmenes utilizan una muestra repartida del documento y se identifican como fragmentos parciales; las citas apuntan a páginas o intervalos de líneas. El panel guarda el fragmento exacto enviado junto al mensaje y permite revisarlo. Solo cuentan como citados los identificadores presentes en la respuesta y pertenecientes al conjunto recuperado. Una cita válida no demuestra que la interpretación del modelo sea correcta. Si no hay coincidencias no se inyectan fragmentos arbitrarios ni se simula cobertura del documento.

## Rendimiento

Catálogo persistido con versión, ámbito de carpetas, ruta, tamaño y fecha de modificación. Se muestra el catálogo previo y se actualiza progresivamente. Se reevalúan archivos nuevos o modificados, se eliminan entradas de archivos desaparecidos y se tolera caché dañada. La preparación real vuelve a comprobar el modelo.

El lector GGUF utiliza búferes de 64 KiB en lugar de consultar posición y hacer una lectura del sistema por cada campo. Se mantienen los límites de seguridad y de inspección existentes. Se eliminó una llamada redundante a descargar el modelo de memoria durante la preparación en Android.

Métricas por respuesta: preparación del modelo, primera palabra desde Enviar, total y tokens/s solo cuando el motor informa tokens y duración. No se confunden fragmentos de streaming con tokens. Los tiempos inicial y total se solapan; no son sumandos. Los mensajes anteriores conservan su total y no reciben métricas inventadas. El motor integrado sigue siendo CPU; esta entrega no promete aceleración GPU universal ni una reducción garantizada de la latencia de un dispositivo concreto.

## Validación

Pruebas de perfiles y copias por conversación; recuperación de texto y localización de citas; extracción de PDF real en Linux; invalidación de caché; lectura GGUF existente; métricas; chat, borradores, selección e historial. CI compila el puente Android PDFBox y los instaladores Android ARM64 y Debian amd64. Las métricas permiten investigar los 155 s reportados; no se afirma haber reproducido ese equipo o ese caso ni solucionado una causa todavía no medida.
