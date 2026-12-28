# Validación 0.42.0

Consulta/selección de actualizaciones y catálogo inicial de modelos migrados a Rust. Se comprueba permiso de red antes de conectar, TLS verificado, timeout y tamaño de respuesta acotado. La consulta no instala paquetes ni descarga pesos. Se conserva la identidad de los DTO de modelos para los controles de selección Flutter. Las URL de actualización deben pertenecer a releases del repositorio oficial.

Seis pruebas ABI nuevas aprobadas: versiones estrictas, selección de paquete y origen, bloqueo de red, recursos desconocidos, presupuesto pequeño y presupuesto mayor. Cargo check y compilación release aprobados. CI comprueba Flutter y plataformas. Se corrigió también el fixture del sandbox: bubblewrap puede derivar PWD=/work sin heredar información del host; se sigue rechazando cualquier otra variable heredada.

El transporte multimedia, instalación de motores y partes de mantenimiento siguen pendientes; esta revisión no declara la migración completa.
