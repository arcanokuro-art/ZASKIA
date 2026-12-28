import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../core/rust_core.dart';

/// A request scope shared by one job; cancelling closes only this client's I/O.
class EngineHttp {
  EngineHttp(String address,{this.allowed=true}) : base=validateAddress(address);
  final Uri base;
  final bool allowed;
  final _client=HttpClient()..connectionTimeout=const Duration(seconds:15);
  bool cancelled=false;
  static Uri validateAddress(String text) {
    try{return Uri.parse(RustCore.callSync({'op':'mediaHttp.validate','address':text}) as String);}
    on CoreException catch(_){throw const FormatException('Dirección del motor no válida.');}
  }
  final _nativeJobs=<String>{};
  Uri uri(String path,{Map<String,String>? query})=>base.replace(path:'${base.path}$path',queryParameters:query);
  Future<HttpClientResponse> open(String method,String path,{Object? json,Map<String,String>? query, String? contentType,Stream<List<int>>? body})async{
    if(!allowed)throw StateError('Acceso a red desactivado.');
    if(cancelled)throw StateError('Operación cancelada.');
    final r=await _client.openUrl(method,uri(path,query:query));
    if(json!=null){r.headers.contentType=ContentType.json;r.write(jsonEncode(json));}
    if(contentType!=null)r.headers.set(HttpHeaders.contentTypeHeader,contentType);
    if(body!=null)await r.addStream(body);
    final response=await r.close().timeout(const Duration(minutes:5));
    if(response.statusCode<200||response.statusCode>=300){
      await response.drain<void>();throw HttpException('El motor devolvió HTTP ${response.statusCode}.');
    }
    return response;
  }
  Future<dynamic> json(String method,String path,{Object? body})async{
    if(!allowed)throw StateError('Acceso a red desactivado.');
    if(cancelled)throw StateError('Operación cancelada.');
    String? id;var done=false;
    try {
      final started=await RustCore.call({'op':'mediaHttp.start','url':uri(path).toString(),
        'method':method,'body':body,'allowed':allowed}) as Map;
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
      if(error.code=='network_disabled'||error.code=='media_cancelled')throw StateError('Operación cancelada o acceso a red desactivado.');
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
  Future<File> save(HttpClientResponse response,File target)async{
    final partial=File('${target.path}.part');await target.parent.create(recursive:true);
    final sink=partial.openWrite();var count=0;
    try{
      await for(final c in response.timeout(const Duration(minutes:2))){if(cancelled)throw StateError('Operación cancelada.');sink.add(c);count+=c.length;}
      await sink.close();
      if(count==0||(response.contentLength>=0&&count!=response.contentLength))throw const FormatException('Archivo incompleto.');
      if(cancelled)throw StateError('Operación cancelada.');
      return await partial.rename(target.path);
    }catch(_){try{await sink.close();}catch(_){}if(await partial.exists())await partial.delete();rethrow;}
  }
  Stream<List<int>> multipart(String boundary,Map<String,String> fields,String key,File file)async*{
    for(final e in fields.entries){yield utf8.encode('--$boundary\r\nContent-Disposition: form-data; name="${e.key}"\r\n\r\n${e.value}\r\n');}
    final ext=file.path.split('.').last.toLowerCase();
    final suffix=RegExp(r'^[a-z0-9]{1,8}$').hasMatch(ext)?ext:'bin';
    yield utf8.encode('--$boundary\r\nContent-Disposition: form-data; name="$key"; filename="input.$suffix"\r\nContent-Type: application/octet-stream\r\n\r\n');
    yield* file.openRead();yield utf8.encode('\r\n--$boundary--\r\n');
  }
  void cancel(){cancelled=true;for(final id in _nativeJobs){RustCore.callSync({'op':'mediaHttp.cancel','id':id});}_client.close(force:true);}
  void close(){cancel();}
}
