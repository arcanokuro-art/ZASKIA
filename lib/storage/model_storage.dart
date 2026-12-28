import '../core/rust_core.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../settings/app_settings.dart';

class ModelStorage {
  static Future<Directory> root() async {
    final custom = AppSettings.instance.get<String>('modelFolder');
    final root = custom.isEmpty ? Directory('${(await getApplicationSupportDirectory()).path}/huggingface') : Directory(custom);
    return Directory(await RustCore.call({'op':'modelStorage.ensure','path':root.absolute.path}) as String);
  }
  static Future<List<Directory>> roots() async {
    final legacy = Directory('${(await getApplicationSupportDirectory()).path}/huggingface');
    final current = await root();
    final paths=<String>{current.path,legacy.path,...AppSettings.instance.get<List>('modelFolders').cast<String>()};
    return paths.map(Directory.new).toList();
  }
  static Future<int> size(Directory root) async =>
    (await RustCore.call({'op':'modelStorage.size','path':root.absolute.path}) as num).toInt();
  static Future<int> clearPartial() async =>
    (await RustCore.call({'op':'modelStorage.clearPartial',
      'roots':(await roots()).map((root)=>root.path).toList()}) as num).toInt();
}
