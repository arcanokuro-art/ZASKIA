# Validación 0.43.0

Transporte JSON de motores multimedia migrado a Rust: HTTP(S) verificado, sin credenciales en la dirección, redirecciones ni proxy implícito, autorización de red, cancelación durante cabeceras/cuerpo, respuesta de 16 MiB y trabajos limitados a 16. Flutter adapta DTO y cancela/drena/libera cada solicitud.

Cuatro pruebas ABI de HTTP real aprobadas: arrays/Unicode, cancelación de cabeceras sin esperar al servidor, red desactivada y direcciones rechazadas, HTTP fallido/JSON inválido. Compilación release, cargo check y pruebas unitarias aprobadas. Ningún modelo generativo fue invocado.

La subida multipart y el transporte de archivos multimedia todavía conservan su adaptador Dart y continúan pendientes. CI valida la fachada Flutter y las plataformas.
