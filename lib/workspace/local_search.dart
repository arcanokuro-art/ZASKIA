import '../core/rust_core.dart';

/// Conversation and message search share the Rust implementation.
class LocalSearch {
  static bool contains(String text, String query) => RustCore.callSync({
    'op': 'search.contains', 'text': text, 'query': query,
  }) as bool;
}
