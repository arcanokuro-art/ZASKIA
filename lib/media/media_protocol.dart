import '../core/rust_core.dart';

/// Maps native protocol failures to presentation messages.
class MediaProtocol {
  static dynamic call(String operation, Map<String, Object?> values) {
    try {
      return RustCore.callSync({'op': 'mediaProtocol.$operation', ...values});
    } on CoreException catch (error) {
      switch (error.code) {
        case 'voice_input':
          throw const FormatException('Indica texto y modelo de voz.');
        case 'voice_model':
          throw const FormatException('Indica el modelo de transcripción.');
        case 'voice_transcription':
          throw const FormatException('La respuesta no contiene una transcripción.');
        case 'comfy_failed':
          throw StateError('El flujo falló. Revisa los modelos y el registro de ComfyUI.');
        case 'comfy_no_files':
          throw StateError('El flujo terminó sin archivos compatibles. Añade un nodo de guardado.');
        case 'comfy_rejected':
          throw StateError('El motor rechazó el flujo. Revisa sus nodos y modelos.');
        default:
          throw const FormatException('Respuesta del motor no válida.');
      }
    }
  }
}
