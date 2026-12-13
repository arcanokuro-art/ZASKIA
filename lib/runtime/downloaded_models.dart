import 'dart:io';
import '../core/rust_core.dart';

import '../storage/model_storage.dart';

class DownloadedModels {
  DownloadedModels({this.directory});
  final Directory? directory;

  Future<List<File>> list({bool includeExternal=false}) async {
    final roots=directory!=null?[directory!]:await ModelStorage.roots();
    final result=await RustCore.call({'op':'library.scan','roots':roots.map((r)=>r.path).toList(),'external':includeExternal}) as Map;
    return (result['files'] as List).cast<String>().map(File.new).toList();
  }

  String name(File file) => file.uri.pathSegments.last;

  bool singleFile(File file) => !RegExp(r'-\d{5}-of-\d{5}\.gguf$', caseSensitive: false)
      .hasMatch(name(file));

  Future<File> import(String source) async {
    final input = await File(source).open();
    try {
      if (String.fromCharCodes(await input.read(4)) != 'GGUF') {
        throw const FormatException('Elige un archivo GGUF válido.');
      }
    } finally {
      await input.close();
    }
    final root = directory ?? await ModelStorage.root();
    final imports = await Directory('${root.path}/imports').create(recursive: true);
    final folder = await imports.createTemp('model-');
    final name = File(source).uri.pathSegments.last;
    final target = File('${folder.path}/$name');
    try {
      await File(source).copy('${target.path}.part');
      return await File('${target.path}.part').rename(target.path);
    } catch (_) {
      await folder.delete(recursive: true);
      rethrow;
    }
  }
}
