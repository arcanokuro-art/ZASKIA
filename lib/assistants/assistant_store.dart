import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
class AssistantProfile {
  const AssistantProfile(this.id,this.name,this.instructions,{this.temperature=0.7});
  final String id,name,instructions;
  final double temperature;
  Map<String,dynamic> toJson()=>{'id':id,'name':name,'instructions':instructions,'temperature':temperature};
  factory AssistantProfile.fromJson(Map data)=>AssistantProfile(data['id'] as String,data['name'] as String,data['instructions'] as String,
    temperature:((data['temperature'] as num?)??0.7).toDouble().clamp(0,2).toDouble());
}
class AssistantStore {
  AssistantStore({this.file});
  final File? file;
  static Future<void> _writes=Future.value();
  static const presets=[
    AssistantProfile('study','Estudiar','Eres un tutor paciente. Explica con ejemplos y comprueba la comprensión. Distingue hechos, hipótesis y dudas. No inventes fuentes.'),
    AssistantProfile('write','Escribir','Ayuda a escribir y revisar textos. Respeta el tono solicitado y conserva el significado. Pregunta por datos esenciales que falten. No inventes hechos.',temperature:0.8),
    AssistantProfile('code','Programar','Ayuda a programar. Explica supuestos, propone cambios concretos y distingue código probado de propuestas. No afirmes haber ejecutado herramientas.',temperature:0.2),
  ];
  Future<File> _file()async=>file??File('${(await getApplicationSupportDirectory()).path}/assistants.json');
  Future<List<AssistantProfile>> list()async{
    await _writes;final f=await _file();if(!await f.exists())return List.of(presets);
    final data=jsonDecode(await f.readAsString()) as List;return data.map((e)=>AssistantProfile.fromJson(e as Map)).toList();
  }
  Future<void> save(List<AssistantProfile> profiles){
    for(final p in profiles){if(p.name.trim().isEmpty||p.name.length>80||p.instructions.length>8000||!p.temperature.isFinite)throw const FormatException('Nombre o instrucciones no válidos.');}
    final content=jsonEncode(profiles.map((p)=>p.toJson()).toList());
    final write=_writes.then((_)async{final f=await _file();await f.parent.create(recursive:true);final tmp=File('${f.path}.tmp');await tmp.writeAsString(content,flush:true);await tmp.rename(f.path);});
    _writes=write.catchError((Object _){});return write;
  }
}
