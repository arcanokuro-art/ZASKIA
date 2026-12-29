import 'dart:io';
import '../core/rust_core.dart';

/// A request scope shared by one job; cancelling closes only this client's I/O.
class EngineHttp {
  EngineHttp(String address,{this.allowed=true}) : base=validateAddress(address);
  final Uri base;
  final bool allowed;
  bool cancelled=false;
  static Uri validateAddress(String text) {
    try{return Uri.parse(RustCore.callSync({'op':'mediaHttp.validate','address':text}) as String);}
    on CoreException catch(_){throw const FormatException('Dirección del motor no válida.');}
  }
  final _nativeJobs=<String>{};
  final _downloaded=<String,Map>{};
  Uri uri(String path,{Map<String,String>? query})=>base.replace(path:'${base.path}$path',queryParameters:query);
  Future<dynamic> json(String method,String path,{Object? body,Map<String,String>? query})=>_request(method,path,body:body,query:query);
  Future<File> download(String method,String path,File target,{Object? body,Map<String,String>? query,bool rejectJson=false}) async {
    final value=await _request(method,path,body:body,query:query,target:target.absolute.path,rejectJson:rejectJson) as Map;
    _downloaded[value['path'] as String]=value;
    return File(value['path'] as String);
  }
  Future<dynamic> _request(String method,String path,{Object? body,Map<String,String>? query,String? target,bool rejectJson=false,Map<String,dynamic>? upload})async{
    if(!allowed)throw StateError('Acceso a red desactivado.');
    if(cancelled)throw StateError('Operación cancelada.');
    String? id;var done=false;
    try {
      final started=await RustCore.call({'op':'mediaHttp.start','url':uri(path,query:query).toString(),
        'method':method,'body':body,'allowed':allowed,if(target!=null)'target':target,'rejectJson':rejectJson,if(upload!=null)'upload':upload}) as Map;
      id=started['id'] as String;_nativeJobs.add(id);
      if(cancelled)RustCore.callSync({'op':'mediaHttp.cancel','id':id});
      while(!done) {
        final state=RustCore.callSync({'op':'mediaHttp.poll','id':id}) as Map;
        done=state['done']==true;
        if(state['error'] is String)throw CoreException(state['error'] as String);
        if(done)return state['result'];
        await Future<void>.delayed(const Duration(milliseconds:20));
      }
      throw const CoreException('media_state');
    } on CoreException catch(error) {
      if(error.code=='network_disabled')throw StateError('Acceso a red desactivado.');
      if(error.code=='media_cancelled')throw StateError('Operación cancelada.');
      if(error.code=='media_not_binary')throw const FormatException('El motor no devolvió audio.');
      if(error.code=='media_incomplete')throw const FormatException('Archivo incompleto.');
      if(error.code=='media_output_limit')throw const FormatException('Respuesta demasiado grande.');
      if(error.code.startsWith('media_http_'))throw HttpException('El motor devolvió HTTP ${error.code.substring(11)}.');
      throw const HttpException('No se pudo completar la solicitud al motor.');
    } finally {
      if(id!=null) {
        if(!done){
          RustCore.callSync({'op':'mediaHttp.cancel','id':id});
          do {done=(RustCore.callSync({'op':'mediaHttp.poll','id':id}) as Map)['done']==true;
            if(!done)await Future<void>.delayed(const Duration(milliseconds:20));
          }while(!done);
        }
        RustCore.callSync({'op':'mediaHttp.release','id':id});_nativeJobs.remove(id);
      }
    }
  }
  Future<void> cleanupDownloads(List<File> files) async {
    final outputs=[for(final file in files)if(_downloaded.containsKey(file.path))_downloaded[file.path]];
    if(outputs.isNotEmpty)await RustCore.call({'op':'mediaHttp.cleanup','outputs':outputs});
    for(final file in files){_downloaded.remove(file.path);}
  }
  Future<dynamic> upload(String path,Map<String,String> fields,String key,File file)=>
    _request('POST',path,upload:{'fields':fields,'key':key,'path':file.absolute.path});
  void cancel(){cancelled=true;for(final id in _nativeJobs){RustCore.callSync({'op':'mediaHttp.cancel','id':id});}}
  void close(){cancel();}
}
