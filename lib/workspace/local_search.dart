import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as paths;

typedef _NativeContains = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _Contains = int Function(Pointer<Utf8>, Pointer<Utf8>);

/// Text matching shared by the conversation list and individual chats.
class LocalSearch {
  static final _Contains? _nativeContains = _load();

  static _Contains? _load() {
    final name = switch (Platform.operatingSystem) {
      'android' || 'linux' => 'libzaskia_search.so',
      'windows' => 'zaskia_search.dll',
      _ => null,
    };
    if (name == null) return null;
    final path = Platform.isAndroid
        ? name
        : paths.join(File(Platform.resolvedExecutable).parent.path, name);
    try {
      return DynamicLibrary.open(path)
          .lookupFunction<_NativeContains, _Contains>('zaskia_search_contains');
    } on ArgumentError {
      return null;
    }
  }

  static bool contains(String text, String query) {
    final normalizedText = text.toLowerCase();
    final normalizedQuery = query.toLowerCase();
    if (normalizedQuery.isEmpty) return true;
    final search = _nativeContains;
    if (search == null ||
        normalizedText.contains('\x00') ||
        normalizedQuery.contains('\x00')) {
      return normalizedText.contains(normalizedQuery);
    }
    return using((arena) {
      final result = search(normalizedText.toNativeUtf8(allocator: arena),
          normalizedQuery.toNativeUtf8(allocator: arena));
      return result < 0 ? normalizedText.contains(normalizedQuery) : result == 1;
    });
  }
}
