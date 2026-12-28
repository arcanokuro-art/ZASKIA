import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as paths;

typedef _CallNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _Call = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _Free = void Function(Pointer<Utf8>);

class CoreException implements Exception {
  const CoreException(this.code);
  final String code;
  @override
  String toString() => 'Rust: $code';
}

/// ABI and DTO conversion only. Domain services live in native/core.
/// The historical library filename is retained for existing native packaging.
class RustCore {
  static final DynamicLibrary _library = _open();
  static final _Call _call = _library.lookupFunction<_CallNative, _Call>('zaskia_core_call');
  static final _Call _storageCall = _library.lookupFunction<_CallNative, _Call>('zaskia_storage_call');
  static final _Free _free = _library.lookupFunction<_FreeNative, _Free>('zaskia_core_free');

  static DynamicLibrary _open() {
    final override = Platform.environment['ZASKIA_CORE_LIBRARY'];
    if (override != null && override.isNotEmpty) return DynamicLibrary.open(override);
    final name = switch (Platform.operatingSystem) {
      'linux' || 'android' => 'libzaskia_search.so',
      'windows' => 'zaskia_search.dll',
      'macos' || 'ios' => 'libzaskia_search.dylib',
      _ => throw const CoreException('unsupported_platform'),
    };
    return DynamicLibrary.open(Platform.isAndroid ? name : paths.join(File(Platform.resolvedExecutable).parent.path, name));
  }

  static dynamic callSync(Map<String, dynamic> request) {
    return using((arena) {
      final input = jsonEncode(request).toNativeUtf8(allocator: arena);
      final storage = const {'projects.save','catalog.save','catalog.probe','downloads.save','backups.export','backups.project','downloadQueue.plan','downloadQueue.restore','modelStorage.deletePlan','appFiles.writeText','appFiles.writeBytes','conversation.parse','conversation.markdown'}.contains(request['op']);
      final output = storage ? _storageCall(input) : _call(input);
      if (output == nullptr) throw const CoreException('null_response');
      try {
        final envelope = jsonDecode(output.toDartString()) as Map<String, dynamic>;
        if (envelope['ok'] != true) throw CoreException(envelope['error'] as String? ?? 'core_failed');
        return envelope['data'];
      } finally {
        _free(output);
      }
    });
  }

  /// Filesystem and network calls run outside the UI isolate.
  static Future<dynamic> call(Map<String, dynamic> request) => Isolate.run(() => callSync(request));
}
