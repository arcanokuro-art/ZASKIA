import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../settings/app_settings.dart';
import '../core/rust_core.dart';
import 'model_info.dart';
import 'downloaded_models.dart';

/// A disposable metadata cache; current file stat always decides reuse.
class ModelCatalog {
  ModelCatalog({this.file,this.scan,this.inspect});
  final File? file;
  final Future<List<File>> Function()? scan;
  final Future<ModelInfo> Function(File)? inspect;
  Map<String,dynamic> _entries={};
  Future<File> _file()async=>file??File('${(await getApplicationSupportDirectory()).path}/model-catalog.json');
  String get _scope=>jsonEncode([AppSettings.instance.snapshot['modelFolder'],AppSettings.instance.snapshot['modelFolders']]);
  ModelInfo _decode(Map data)=>ModelInfo(path:data['path'] as String,bytes:data['bytes'] as int,format:data['format'] as String,
    capabilities:data['capabilities'] as String,engine:data['engine'] as String,metadata:Map<String,String>.from(data['metadata'] as Map));
  Map<String,dynamic> _encode(ModelInfo m)=>{'path':m.path,'bytes':m.bytes,'format':m.format,'capabilities':m.capabilities,'engine':m.engine,'metadata':m.metadata};
  Future<List<ModelInfo>> cached()async{
    try{
      final data=await RustCore.call({'op':'catalog.read','path':(await _file()).path,'scope':_scope}) as Map;
      _entries=Map<String,dynamic>.from(data['entries'] as Map);
      return _entries.values.map((e)=>_decode(e as Map)).toList();
    }catch(_){_entries={};return [];}
  }
  Stream<List<ModelInfo>> refresh()async*{
    final files=await (scan??()=>DownloadedModels().list(includeExternal:true))();
    final candidates=await RustCore.call({'op':'catalog.probe','files':files.map((f)=>f.path).toList(),'entries':_entries}) as List;
    final result=<ModelInfo>[];final next=<String,dynamic>{};
    for(final raw in candidates){
      final entry=raw as Map;
      try{
        final prior=entry['cached'] as Map?;
        final info=prior!=null?_decode(prior):await (inspect??ModelInfo.inspect)(File(entry['source'] as String));
        result.add(info);next[entry['key'] as String]={..._encode(info),'mtime':entry['mtime'],'sourceBytes':entry['sourceBytes']};
        yield List.unmodifiable(result);
      }catch(_){/* An unreadable model does not hide the others. */}
    }
    _entries=next;
    try{await RustCore.call({'op':'catalog.save','path':(await _file()).path,
      'catalog':{'version':1,'scope':_scope,'entries':next}});
    }catch(_){/* Cache failure never prevents using the library. */}
    yield List.unmodifiable(result);
  }
}
