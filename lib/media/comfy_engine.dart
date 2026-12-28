import '../core/rust_core.dart';
import 'dart:io';
import 'engine_http.dart';
import 'media_protocol.dart';

class ComfyEngine {
  ComfyEngine(this.http);
  final EngineHttp http;
  String? jobId;
  static Map<String,dynamic> parseWorkflow(String text) {
    try{return Map<String,dynamic>.from(RustCore.callSync({'op':'workflow.parse','text':text}) as Map);}
    on CoreException catch(_){throw const FormatException('Usa Exportar (API), no el formato visual de ComfyUI.');}
  }
  static dynamic substitute(dynamic value,Map<String,Object> variables)=>RustCore.callSync({
    'op':'workflow.substitute','value':value,'variables':variables});
  Future<List<String>> checkpoints()async => (MediaProtocol.call('checkpoints', {'response':await http.json('GET','/models/checkpoints')}) as List).cast<String>();
  Future<Map<String,dynamic>> capabilities()async=>Map<String,dynamic>.from(await http.json('GET','/object_info') as Map);
  static Map<String,dynamic> imageWorkflow({required String checkpoint,required String prompt,String negative='',int seed=0,int width=512,int height=512,int steps=20,double cfg=7,String? image,double denoise=0.7})=>Map<String,dynamic>.from(MediaProtocol.call('imageWorkflow',{
    'checkpoint':checkpoint,'prompt':prompt,'negative':negative,'seed':seed,'width':width,'height':height,'steps':steps,'cfg':cfg,'image':image,'denoise':denoise}) as Map);
  Future<String> upload(File file)async => MediaProtocol.call('upload',{'response':await http.upload('/upload/image',{'type':'input'},'image',file)}) as String;
  Future<List<File>> generate(Map<String,dynamic> workflow,Directory output,{void Function(String)? status,Duration timeout=const Duration(minutes:30)})async{
    final nodes=await capabilities();
    final missing=(MediaProtocol.call('validateNodes',{'workflow':workflow,'nodes':nodes}) as List).cast<String>();
    if(missing.isNotEmpty)throw StateError('Faltan nodos en el motor: ${missing.join(', ')}');
    final submitted=await http.json('POST','/prompt',body:{'prompt':workflow,'client_id':'zaskia-${DateTime.now().microsecondsSinceEpoch}'});
    jobId=MediaProtocol.call('submitted',{'response':submitted}) as String;status?.call('En cola');
    final deadline=DateTime.now().add(timeout);
    while(DateTime.now().isBefore(deadline)){
      if(http.cancelled)throw StateError('Operación cancelada.');
      final history=await http.json('GET','/history/$jobId') as Map;
      final state=MediaProtocol.call('history',{'response':history,'id':jobId}) as Map;
      if(state['done']==true){
        final results=<File>[];
        try{
          for(final raw in state['files'] as List){
            final descriptor=raw as Map;
            final target=await http.download('GET','/view',File('${output.path}/result-${results.length}.${descriptor['extension']}'),query:Map<String,String>.from(descriptor['query'] as Map));
            results.add(target);
          }
          return results;
        }catch(_){for(final f in results){if(await f.exists())await f.delete();}rethrow;}
      }
      status?.call('Procesando en el motor');
      await Future<void>.delayed(const Duration(seconds:1));
    }
    await cancel();throw const HttpException('Tiempo límite del flujo alcanzado.');
  }
  /// Cancels this client's I/O and queued item. An external running job may finish.
  /// ComfyUI's global interrupt could race with another client, so it is not used.
  Future<void> cancel()async{
    final id=jobId;if(id==null){http.cancel();return;}
    final control=EngineHttp(http.base.toString(),allowed:http.allowed);
    http.cancel();
    try{
      final plan=MediaProtocol.call('cancelPlan',{'id':id}) as Map;
      await control.json('GET','/queue');
      await control.json('POST',plan['path'] as String,body:plan['body']);
    }finally{control.close();}
  }
}
