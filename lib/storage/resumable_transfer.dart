import 'dart:async';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../core/rust_core.dart';

/// Range downloads only append a server-confirmed byte interval. No model is
/// published until its length, optional digest and format have been checked.
class ResumableTransfer {
  ResumableTransfer({this.availableBytes = availableDiskBytes});
  final Future<int?> Function(String path) availableBytes;
  static Future<int?> availableDiskBytes(String path) async {
    if (!Platform.isLinux && !Platform.isAndroid) return null;
    try {
      final result = await Process.run('df', [
        '-Pk',
        path,
      ]).timeout(const Duration(seconds: 3));
      if (result.exitCode != 0) return null;
      final lines = (result.stdout as String).trim().split('\n');
      final columns = lines.last.trim().split(RegExp(r'\s+'));
      return columns.length >= 4
          ? int.tryParse(columns[3]) == null
              ? null
              : int.parse(columns[3]) * 1024
          : null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _policy(Map<String, dynamic> request) {
    try {
      return Map<String, dynamic>.from(RustCore.callSync(request) as Map);
    } on CoreException catch (error) {
      if (error.code == 'transfer_http_status') {
        throw HttpException('HTTP ${request['status']}');
      }
      throw FormatException(switch (error.code) {
        'transfer_invalid_sha' => 'El SHA-256 del catálogo no es válido.',
        'transfer_invalid_size' => 'El tamaño de descarga no es válido.',
        'transfer_encoding' =>
          'El servidor devolvió contenido comprimido incompatible.',
        'transfer_size_mismatch' => 'El tamaño no coincide con el catálogo.',
        'transfer_invalid_range' =>
          'El servidor devolvió un rango incompatible.',
        _ => 'No se pudo validar la descarga: ${error.code}',
      });
    }
  }

  void _checkStopped() {
    if (stopped) throw const HttpException('Descarga detenida.');
  }

  HttpClient? _client;
  bool stopped = false;
  void stop() {
    stopped = true;
    _client?.close(force: true);
  }

  Future<void> fetch(
    Uri url,
    File partial, {
    int? expectedSize,
    String? sha,
    bool gguf = false,
    void Function(int received, int? total)? progress,
  }) async {
    if (_client != null) throw StateError('Ya hay una descarga en curso.');
    final validated = _policy({
      'op': 'transfer.validate',
      'expectedSize': expectedSize,
      'sha': sha,
    });
    sha = validated['sha'] as String?;
    stopped = false;
    final client = HttpClient()..autoUncompress = false;
    client.connectionTimeout = const Duration(seconds: 20);
    _client = client;
    IOSink? sink;
    try {
      await partial.parent.create(recursive: true);
      _checkStopped();
      var exists = await partial.exists();
      var offset = exists ? await partial.length() : 0;
      _checkStopped();
      if (expectedSize != null && offset > expectedSize) {
        await partial.delete();
        exists = false;
        offset = 0;
      }
      if (!exists || expectedSize == null || offset != expectedSize) {
        final request = await client.getUrl(url);
        request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        if (offset > 0)
          request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
        final response = await request.close().timeout(
              const Duration(seconds: 45),
            );
        _checkStopped();
        final plan = _policy({
          'op': 'transfer.plan',
          'offset': offset,
          'expectedSize': expectedSize,
          'status': response.statusCode,
          'range': response.headers.value(HttpHeaders.contentRangeHeader),
          'encoding': response.headers.value(HttpHeaders.contentEncodingHeader),
          'contentLength':
              response.contentLength < 0 ? null : response.contentLength,
        });
        offset = plan['offset'] as int;
        final total = plan['total'] as int?;
        if (total != null) {
          final free = await availableBytes(partial.parent.path);
          final remaining = total - offset;
          if (free != null && (free < remaining || free - remaining < 67108864))
            throw const FileSystemException(
              'Espacio insuficiente para completar la descarga.',
            );
        }
        _checkStopped();
        sink = partial.openWrite(
          mode: offset > 0 ? FileMode.append : FileMode.write,
        );
        var received = offset;
        // addStream propagates file errors and applies backpressure to HTTP.
        await sink.addStream(
          response.timeout(const Duration(minutes: 2)).map((chunk) {
            _checkStopped();
            if (total != null && chunk.length > total - received) {
              throw const FormatException('Tamaño excedido.');
            }
            received += chunk.length;
            progress?.call(received, total);
            _checkStopped();
            return chunk;
          }),
        );
        await sink.close();
        sink = null;
        if (total != null && received != total)
          throw const FormatException('Descarga incompleta.');
      }
      _checkStopped();
      if (sha != null) {
        final digest = await sha256
            .bind(
              partial.openRead().map((chunk) {
                _checkStopped();
                return chunk;
              }),
            )
            .first;
        _checkStopped();
        if (digest.toString() != sha.toLowerCase()) {
          await partial.delete();
          throw const FormatException(
            'SHA-256 incorrecto. Reintenta la descarga.',
          );
        }
      }
      if (gguf) {
        final file = await partial.open();
        try {
          if (String.fromCharCodes(await file.read(4)) != 'GGUF') {
            await file.close();
            await partial.delete();
            throw const FormatException('El archivo no es GGUF.');
          }
        } finally {
          try {
            await file.close();
          } catch (_) {}
        }
      }
    } finally {
      try {
        await sink?.close();
      } catch (_) {
        // Successful writes already await close above. Cleanup after a failed
        // stream must preserve its original exception, not a second close error.
      } finally {
        client.close(force: true);
        _client = null;
      }
    }
  }
}
