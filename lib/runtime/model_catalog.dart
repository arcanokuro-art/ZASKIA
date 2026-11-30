import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../settings/app_settings.dart';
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
      final f=await _file();if(!await f.exists()||await f.length()>8*1024*1024)return [];
      final data=jsonDecode(await f.readAsString()) as Map;
      if(data['version']!=1||data['scope']!=_scope)return [];
      _entries=Map<String,dynamic>.from(data['entries'] as Map);
      return _entries.values.map((e)=>_decode(e as Map)).toList();
    }catch(_){_entries={};return [];}
  }
  Stream<List<ModelInfo>> refresh()async*{
    final files=await (scan??()=>DownloadedModels().list(includeExternal:true))();
    final result=<ModelInfo>[];final next=<String,dynamic>{};final seen=<String>{};
    for(final f in files){
      final String canonical;
      try{canonical=await f.resolveSymbolicLinks();}on FileSystemException{continue;}
      if(!seen.add(canonical))continue;
      try{
        final stat=await f.stat();final prior=_entries[f.path] as Map?;
        final stamp=stat.modified.microsecondsSinceEpoch;
        final info=prior!=null&&prior['mtime']==stamp&&prior['bytes']==stat.size?_decode(prior):await (inspect??ModelInfo.inspect)(f);
        result.add(info);next[f.path]={..._encode(info),'mtime':stamp};
        yield List.unmodifiable(result);
      }catch(_){/* A missing or unreadable model does not hide the others. */}
    }
    _entries=next;
    try{final f=await _file();await f.parent.create(recursive:true);final tmp=File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode({'version':1,'scope':_scope,'entries':next}),flush:true);await tmp.rename(f.path);
    }catch(_){/* Cache failure never prevents using the library. */}
    yield List.unmodifiable(result);
  }
}
