import 'package:path_provider/path_provider.dart';
import '../core/rust_core.dart';

class DiagnosticLog {
  static Future<String> _path() async=>'${(await getApplicationSupportDirectory()).path}/diagnostics.log';
  static Future<void> record(String event,Object error) async {
    try {
      // The error message and model/user content never enter this request.
      await RustCore.call({'op':'diagnostics.record','path':await _path(),
        'event':event,'kind':'${error.runtimeType}','time':DateTime.now().toIso8601String()});
    } catch(_) {}
  }
  static Future<String> read() async=>await RustCore.call({'op':'diagnostics.read','path':await _path()}) as String;
}
