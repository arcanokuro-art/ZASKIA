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

  bool singleFile(File file)=>RustCore.callSync({'op':'modelStorage.singleFile','name':name(file)}) as bool;
  Future<File> import(String source) async {
    final root=directory??await ModelStorage.root();
    try {
      return File(await RustCore.call({'op':'modelStorage.import',
        'root':root.absolute.path,'source':File(source).absolute.path}) as String);
    } on CoreException catch(error) {
      if(error.code=='model_import_gguf')throw const FormatException('Elige un archivo GGUF válido.');
      throw FileSystemException('No se pudo importar el modelo.',source);
    }
  }
}
