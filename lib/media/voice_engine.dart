import 'dart:io';
import 'engine_http.dart';

class VoiceEngine {
  VoiceEngine(this.http);
  final EngineHttp http;
  Future<List<String>> models()async{
    final data=await http.json('GET','/v1/models') as Map;
    return (data['data'] as List? ?? []).map((m)=>(m as Map)['id'] as String).toList();
  }
  Future<File> speak(String text,String model,String voice,File destination)async{
    if(text.trim().isEmpty||model.trim().isEmpty)throw const FormatException('Indica texto y modelo de voz.');
    return http.download('POST','/v1/audio/speech',destination,
      body:{'input':text,'model':model,'voice':voice,'response_format':'wav'},rejectJson:true);
  }
  Future<String> transcribe(File file,String model)async{
    if(model.trim().isEmpty)throw const FormatException('Indica el modelo de transcripción.');
    final data=await http.upload('/v1/audio/transcriptions',{'model':model,'response_format':'json'},'file',file) as Map;
    if(data['text'] is! String)throw const FormatException('La respuesta no contiene una transcripción.');
    return data['text'] as String;
  }
}
