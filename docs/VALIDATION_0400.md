# Validación 0.40.0

Detección de recursos, recomendaciones conservadoras, métricas del motor, contadores e informes de rendimiento y registro privado migrados a Rust. Flutter conserva relojes, temporizadores, callbacks del motor, presentación y selección de rutas de plataforma.

Ocho pruebas ABI nuevas aprobadas: arquitectura sin inferir marcas, límites cgroup, sensores desconocidos, presupuesto conservador, tokens/tiempo del motor, caracteres Unicode, rechazo de mediciones incompletas/excesivas, retención de 50 informes, exportación con vecinos intactos y rotación de diagnóstico sin contenido de errores ni inyección de líneas. Tras reiniciar el entorno se repitieron 18 pruebas de hardware/métricas/modelos/documentos y pasaron contra la biblioteca compilada conservada. Clippy y compilación release se aprobaron antes del reinicio; los resultados de la suite Flutter completa interrumpida no se dan por comprobados y quedan sujetos al CI de esta revisión.

Persisten servicios multimedia, instalación de motores, catálogos/actualizaciones y adaptadores de mantenimiento pendientes. Esta revisión no declara la migración completa ni certificación de hardware.
