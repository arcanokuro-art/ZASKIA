import 'dart:io';
import '../core/rust_core.dart';
import 'local_provider.dart';

/// Compatibility facade. Rust owns the bundled desktop process and transport.
class LinuxTextEngine {
  LinuxTextEngine({String? executable}):_executable=executable??
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}'
      '${Platform.isWindows?'llama-server.exe':'zaskia-engine'}';
  final String _executable;
  final _transport=LocalProvider.native();
  String? _loadedPath;
  String? get loadedPath {
    if(_loadedPath!=null&&RustCore.callSync({'op':'native.isLoaded'})!=true){_loadedPath=null;cpuBackend=null;}
    return _loadedPath;
  }
  String? cpuBackend;
  bool _loading=false;
  bool _busy=false;
  Future<void> load(String path,{int threads=4,int contextSize=2048})async{
    if(_loading||_busy)throw StateError('Espera a que termine el motor.');
    _loading=true;
    try{
      final data=await RustCore.call({'op':'native.load','executable':_executable,'path':path,'threads':threads,'context':contextSize}) as Map;
      if(data['loaded']!=true)throw StateError('El motor no pudo cargar el modelo.');
      _loadedPath=data['path'] as String?;cpuBackend=data['cpuBackend'] as String?;
    }catch(_){_loadedPath=null;cpuBackend=null;rethrow;}
    finally{_loading=false;}
  }
  Future<void> unload()async{
    if(_loading||_busy)throw StateError('Espera a que termine el motor.');
    await RustCore.call({'op':'native.unload'});_loadedPath=null;cpuBackend=null;
  }
  Stream<Map<String,dynamic>> chat(List<Map<String,dynamic>> messages,{int maxTokens=512,double temperature=0.7,Map<String,dynamic>? schema})async*{
    if(_loading||_busy)throw StateError('El motor está ocupado.');
    if(loadedPath==null)throw StateError('Carga un modelo local primero.');
    _busy=true;
    try{
      yield* _transport.chat('zaskia-local',messages,maxTokens:maxTokens,temperature:temperature,timeoutSeconds:180,schema:schema);
    }finally{_busy=false;}
  }
  void stop()=>_transport.stop();
}
