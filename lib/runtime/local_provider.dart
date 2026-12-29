import 'dart:async';
import '../core/rust_core.dart';

/// Rust owns validation, HTTP, streaming parsing and cancellation. No SDKs or
/// model code run inside Flutter. Keys stay in memory and never enter runtime.json.
class LocalProvider {
  LocalProvider({required this.provider, required this.address, this.apiKey}):_native=false;
  LocalProvider.native():provider='openai_local',address='',apiKey=null,_native=true;
  final bool _native;
  final String provider, address;
  final String? apiKey;
  int? _session;
  bool _cancelled=false;
  bool get busy => _session != null;
  Map<String, dynamic> get _profile => {
    'provider':provider,'address':address,if(apiKey!=null)'apiKey':apiKey,'allowLocalHttp':true,
  };
  Future<List<String>> models() async => List<String>.from(await RustCore.call({'op':'providers.models',..._profile}) as List);

  Stream<Map<String,dynamic>> chat(String model,List<Map<String,dynamic>> messages,
      {required int maxTokens,required double temperature,required int timeoutSeconds,Map<String,dynamic>? schema}) async* {
    if(busy)throw StateError('Espera a que termine la generación.');
    _cancelled=false;
    final started=await RustCore.call({'op':_native?'native.start':'providers.start',if(!_native)..._profile,'model':model,
      'messages':messages,'maxTokens':maxTokens,'temperature':temperature,
      'timeoutSeconds':timeoutSeconds,if(schema!=null)'schema':schema}) as Map;
    final session=started['session'] as int;
    _session=session;
    if(_cancelled)stop();
    var finished=false;
    try {
      while(!finished) {
        final data=RustCore.callSync({'op':'providers.poll','session':session}) as Map;
        finished=data['finished'] as bool;
        for(final packet in data['packets'] as List) {
          final value=Map<String,dynamic>.from(packet as Map);
          if(_cancelled)continue;
          if(value.containsKey('error')) {
            if(value['error']=='cancelled')return;
            throw CoreException(value['error'] as String);
          }
          yield value;
        }
        if(!finished)await Future<void>.delayed(const Duration(milliseconds:20));
      }
    } finally {
      if(!finished) {
        stop();
        // Drain the worker's terminal state, releasing its bounded session slot.
        for(var i=0;i<200;i++) {
          final data=RustCore.callSync({'op':'providers.poll','session':session}) as Map;
          if(data['finished']==true)break;
          await Future<void>.delayed(const Duration(milliseconds:25));
        }
      }
      if(_session==session)_session=null;
    }
  }
  void stop() {
    _cancelled=true;
    if(_native){RustCore.callSync({'op':'native.stop'});return;}
    final session=_session;
    if(session!=null){
      try{RustCore.callSync({'op':'providers.cancel','session':session});}
      on CoreException catch(e){if(e.code!='unknown_session')rethrow;}
    }
  }
}
