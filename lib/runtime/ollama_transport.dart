import 'dart:async';
import '../core/rust_core.dart';

/// DTO/stream facade. Rust owns HTTP(S), NDJSON, bounds and socket cancellation.
class OllamaTransport {
  String? _session;
  bool _starting=false,_cancelled=false;
  bool get busy=>_starting||_session!=null;

  Future<Map<String,dynamic>> request(String url,{required String method,Map<String,dynamic>? body})async{
    var response=<String,dynamic>{};
    await for(final packet in events(url,method:method,body:body,stream:false,timeoutSeconds:45)){
      response=packet;
    }
    return response;
  }

  Stream<Map<String,dynamic>> events(String url,{String method='POST',Map<String,dynamic>? body,
      bool stream=true,bool requireDone=false,required int timeoutSeconds})async*{
    if(busy)throw StateError('Espera a que termine la generación.');
    _starting=true;_cancelled=false;
    String? session;var done=false;
    try{
      final started=await RustCore.call({'op':'ollama.start','url':url,'method':method,
        if(body!=null)'body':body,'stream':stream,'requireDone':requireDone,'timeoutSeconds':timeoutSeconds}) as Map;
      session=started['id'] as String;_session=session;_starting=false;
      if(_cancelled)stop();
      while(!done){
        final data=RustCore.callSync({'op':'ollama.poll','id':session}) as Map;
        done=data['done']==true;
        for(final packet in data['packets'] as List){
          if(!_cancelled)yield Map<String,dynamic>.from(packet as Map);
        }
        if(!_cancelled&&data['error'] is String)throw CoreException(data['error'] as String);
        if(!done)await Future<void>.delayed(const Duration(milliseconds:20));
      }
    }finally{
      try{
        if(session!=null){
          if(!done){
            RustCore.callSync({'op':'ollama.cancel','id':session});
            do{
              final data=RustCore.callSync({'op':'ollama.poll','id':session}) as Map;
              done=data['done']==true;
              if(!done)await Future<void>.delayed(const Duration(milliseconds:20));
            }while(!done);
          }
          RustCore.callSync({'op':'ollama.release','id':session});
        }
      }finally{_starting=false;if(_session==session)_session=null;}
    }
  }
  void stop(){
    _cancelled=true;
    final session=_session;
    if(session!=null)RustCore.callSync({'op':'ollama.cancel','id':session});
  }
}
