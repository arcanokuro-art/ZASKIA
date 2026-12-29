import '../core/rust_core.dart';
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
  static List<AssistantProfile> _decode(dynamic data)=>(data as List).map((p)=>AssistantProfile.fromJson(p as Map)).toList();
  static final presets=_decode(RustCore.callSync({'op':'assistants.defaults'}));
  Future<File> _file()async=>file??File('${(await getApplicationSupportDirectory()).path}/assistants.json');
  Future<T> withNativeStorage<T>(Future<T> Function(String path) action) {
    final operation=_writes.then((_)async=>action((await _file()).path));
    _writes=operation.then<void>((_){},onError:(Object error,StackTrace stack){});
    return operation;
  }
  Future<List<AssistantProfile>> list()async{
    await _writes;
    return _decode(await RustCore.call({'op':'assistants.read','path':(await _file()).path}));
  }
  static List<AssistantProfile> fromArchive(dynamic profiles){
    try{return _decode(RustCore.callSync({'op':'assistants.validate','profiles':profiles}));}
    catch(_){throw const FormatException('Asistentes del respaldo no válidos.');}
  }
  static List<AssistantProfile> validate(List<AssistantProfile> profiles){
    try{return _decode(RustCore.callSync({'op':'assistants.validate','profiles':profiles.map((p)=>p.toJson()).toList()}));}
    catch(_){throw const FormatException('Nombre o instrucciones no válidos.');}
  }
  Future<void> save(List<AssistantProfile> profiles){
    final valid=validate(profiles);
    final write=_writes.then((_)async{await RustCore.call({'op':'assistants.save','path':(await _file()).path,'profiles':valid.map((p)=>p.toJson()).toList()});});
    _writes=write.catchError((Object _){});return write;
  }
  Future<void> merge(List<AssistantProfile> profiles){
    final incoming=validate(profiles);
    final write=_writes.then((_)async{
      final path=(await _file()).path;
      final existing=await RustCore.call({'op':'assistants.read','path':path});
      final merged=await RustCore.call({'op':'assistants.merge','existing':existing,'incoming':incoming.map((p)=>p.toJson()).toList()});
      await RustCore.call({'op':'assistants.save','path':path,'profiles':merged});
    });
    _writes=write.catchError((Object _){});return write;
  }
}
