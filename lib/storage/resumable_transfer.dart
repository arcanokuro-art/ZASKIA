import 'dart:async';
import 'dart:io';
import '../core/rust_core.dart';

/// Presentation/callback facade. Rust owns HTTP/TLS, files, hashing and stop.
class ResumableTransfer {
  ResumableTransfer({this.availableBytes = availableDiskBytes});
  final Future<int?> Function(String path) availableBytes;
  static Future<int?> availableDiskBytes(String path) async =>
      await RustCore.call({
        'op': 'transfer.freeSpace',
        'path': Directory(path).absolute.path
      }) as int?;

  Map<String,dynamic>? publicationReceipt;
  bool stopped = false;
  bool _running = false;
  String? _id;

  void stop() {
    stopped = true;
    final id = _id;
    if (id != null) {
      // This operation only signals an atomic flag/notification; it does no I/O.
      try {
        RustCore.callSync({'op': 'transfer.cancel', 'id': id});
      } on CoreException catch (_) {}
    }
  }

  Never _failure(String code, String path, [int? status]) {
    if (code == 'transfer_cancelled')
      throw const HttpException('Descarga detenida.');
    if (code == 'transfer_http_status') throw HttpException('HTTP $status');
    if (code == 'transfer_network' || code == 'transfer_timeout') {
      throw const HttpException(
          'No se pudo completar la conexión de descarga.');
    }
    if (code == 'transfer_io' ||
        code == 'transfer_conflict' ||
        code == 'transfer_no_space') {
      throw FileSystemException(
          code == 'transfer_no_space'
              ? 'Espacio insuficiente para completar la descarga.'
              : code == 'transfer_conflict'
                  ? 'El archivo parcial cambió durante la descarga.'
                  : 'No se pudo leer o escribir el archivo.',
          path);
    }
    if (code == 'transfer_busy' || code == 'transfer_limit') {
      throw StateError(
          'La descarga ya está activa o se alcanzó el límite de transferencias.');
    }
    throw FormatException(switch (code) {
      'transfer_invalid_sha' => 'El SHA-256 del catálogo no es válido.',
      'transfer_invalid_size' => 'El tamaño de descarga no es válido.',
      'transfer_invalid_url' => 'La dirección de descarga no es válida.',
      'transfer_encoding' =>
        'El servidor devolvió contenido comprimido incompatible.',
      'transfer_size_mismatch' => 'El tamaño no coincide con el catálogo.',
      'transfer_invalid_range' => 'El servidor devolvió un rango incompatible.',
      'transfer_hash_mismatch' => 'SHA-256 incorrecto. Reintenta la descarga.',
      'transfer_not_gguf' => 'El archivo no es GGUF.',
      'transfer_exceeded' => 'Tamaño excedido.',
      'transfer_incomplete' => 'Descarga incompleta.',
      _ => 'No se pudo completar la descarga: $code',
    });
  }

  void _checkStopped() {
    if (stopped) throw const HttpException('Descarga detenida.');
  }

  Future<void> _cancelAndDrain(String id) async {
    RustCore.callSync({'op': 'transfer.cancel', 'id': id});
    while (
        (RustCore.callSync({'op': 'transfer.poll', 'id': id}) as Map)['done'] !=
            true) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  Future<void> fetch(Uri url, File partial,
      {int? expectedSize,
      String? sha,
      bool gguf = false,
      void Function(int received, int? total)? progress}) async {
    if (_running) throw StateError('Ya hay una descarga en curso.');
    _running = true;
    publicationReceipt=null;
    stopped = false;
    final path = partial.absolute.path;
    String? id;
    try {
      RustCore.callSync({
        'op': 'transfer.validate',
        'expectedSize': expectedSize,
        'sha': sha
      });
      final free = await availableBytes(partial.parent.path);
      _checkStopped();
      final started = await RustCore.call({
        'op': 'transfer.start',
        'url': url.toString(),
        'path': path,
        'expectedSize': expectedSize,
        'sha': sha,
        'gguf': gguf,
        'freeBytes': free
      }) as Map;
      id = started['id'] as String;
      _id = id;
      if (stopped) await _cancelAndDrain(id);
      int? previous, previousTotal;
      while (true) {
        // poll only copies bounded progress metadata; no file/network I/O.
        final snapshot =
            RustCore.callSync({'op': 'transfer.poll', 'id': id}) as Map;
        final received = snapshot['received'] as int;
        final total = snapshot['total'] as int?;
        if (!stopped && (previous != received || previousTotal != total)) {
          progress?.call(received, total);
          previous = received;
          previousTotal = total;
        }
        if (snapshot['done'] == true) {
          _checkStopped();
          if (snapshot['phase'] != 'completed') {
            _failure(snapshot['error'] as String? ?? 'transfer_failed', path,
                snapshot['httpStatus'] as int?);
          }
          publicationReceipt=Map<String,dynamic>.from(snapshot['fileStamp'] as Map);
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 75));
      }
    } on CoreException catch (error) {
      _failure(error.code, path);
    } finally {
      if (id != null) {
        try {
          // A throwing progress callback or platform error still relinquishes
          // the native writer before the caller can retry the same file.
          final snapshot =
              RustCore.callSync({'op': 'transfer.poll', 'id': id}) as Map;
          if (snapshot['done'] != true) await _cancelAndDrain(id);
          RustCore.callSync({'op': 'transfer.release', 'id': id});
        } on CoreException catch (_) {}
      }
      _id = null;
      _running = false;
    }
  }
}
