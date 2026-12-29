# Validación 0.48.1

Se corrige el cierre de grupos de motores Linux administrados. Un wrapper que solo configura PDEATHSIG y ejecuta el motor puede cerrar el proceso principal al morir la aplicación, pero dejar auxiliares vivos. El nuevo supervisor conserva un manejador que termina el grupo propio cuando desaparece la aplicación. El hijo conserva la señal de muerte de su supervisor y los resultados normales propagan el código/señal reales del motor.

La preparación Rust anterior a exec establece una señal de cierre y comprueba el padre esperado. El supervisor desbloquea su señal de muerte y restablece SIGCHLD antes de crear el ejecutable. La cancelación normal conserva la propiedad del grupo y la espera/recolección nativas.

Nueve pruebas reales de procesos pasan: argumentos y entorno, cancelación aislada, señales heredadas, timeout y límite de salida, hilo propietario, muerte de aplicación con auxiliar, código/señal de salida, exclusión de servidores y red desactivada. Las dos pruebas del wrapper también pasan. Se usan Python y procesos de espera locales, sin instalar motores ni modelos. La garantía abarca el grupo propio; no promete contener procesos que cambien deliberadamente de sesión o grupo.

La revisión 0.48.0 anterior aprobó CI Android, Debian, Windows y macOS (ARM64 e Intel). La validación de los paquetes 0.48.1 se registra por separado: los resultados anteriores no certifican automáticamente esta corrección.
