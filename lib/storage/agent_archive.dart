import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// Platform path selection only. Archive orchestration is owned by Rust.
class AgentArchive {
  static Future<Directory> directory(Directory? override) async => override ??
      Directory('${(await getApplicationSupportDirectory()).path}/agent');
}
