import '../mcp/mcp_client.dart';
import 'dart:convert';
import 'dart:io';
import 'task_store.dart';

class AgentSkill {
  const AgentSkill(this.id,this.name,this.instructions,{this.enabled=true});
  final String id,name,instructions;
  final bool enabled;
  Map<String,dynamic> toJson()=>{'id':id,'name':name,'instructions':instructions,'enabled':enabled};
  factory AgentSkill.parse(Map<String,dynamic> value){
    if(value.keys.any((k)=>!['id','name','instructions','enabled'].contains(k))||value['id'] is! String||value['name'] is! String||value['instructions'] is! String||value['enabled'] is! bool)throw const FormatException('skill-schema');
    final skill=AgentSkill(value['id'] as String,value['name'] as String,value['instructions'] as String,enabled:value['enabled'] as bool);
    if(!RegExp(r'^[a-zA-Z0-9_-]{1,80}$').hasMatch(skill.id)||skill.name.trim().isEmpty||skill.name.length>80||skill.instructions.length>4000)throw const FormatException('skill-limit');
    return skill;
  }
}
class AgentSchedule {
  AgentSchedule({required this.id,required this.project,required this.goal,required this.due,this.repeatMinutes=0,this.enabled=true});
  final String id,project,goal;
  int due;
  final int repeatMinutes;
  bool enabled;
  Map<String,dynamic> toJson()=>{'id':id,'project':project,'goal':goal,'due':due,'repeatMinutes':repeatMinutes,'enabled':enabled};
  factory AgentSchedule.parse(Map<String,dynamic> d){
    final s=AgentSchedule(id:d['id'] as String,project:d['project'] as String,goal:d['goal'] as String,due:d['due'] as int,
      repeatMinutes:d['repeatMinutes'] as int,enabled:d['enabled'] as bool);
    if(s.goal.trim().isEmpty||s.goal.length>4000||s.due<0||s.repeatMinutes!=0&&(s.repeatMinutes<15||s.repeatMinutes>10080))throw const FormatException('schedule-limit');
    return s;
  }
}

/// Procedures are plain instructions: they cannot register code or grant permissions.
class AgentLibrary {
  AgentLibrary(this.file);
  final File file;
  final skills=<AgentSkill>[];
  final schedules=<AgentSchedule>[];
  final memory=<String,String>{};
  String mcpEndpoint='';
  Future<void> _writes=Future.value();
  Future<void> load()async{
    if(!await file.exists())return;
    if(await file.length()>2*1024*1024)throw const FormatException('library-limit');
    final data=jsonDecode(await file.readAsString()) as Map;
    if(data['version']!=1)throw const FormatException('library-version');
    skills.clear();skills.addAll((data['skills'] as List).take(100).map((s)=>AgentSkill.parse(Map<String,dynamic>.from(s as Map))));
    schedules.clear();schedules.addAll((data['schedules'] as List? ?? []).take(100).map((s)=>AgentSchedule.parse(Map<String,dynamic>.from(s as Map))));
    memory.clear();memory.addAll(Map<String,String>.from(data['memory'] as Map? ?? {}));
    if(memory.length>100||memory.values.any((v)=>v.length>4000))throw const FormatException('memory-limit');
    mcpEndpoint=data['mcpEndpoint'] as String? ?? '';
    if(mcpEndpoint.length>2048||skills.map((s)=>s.id).toSet().length!=skills.length)throw const FormatException('library-invalid');
  }
  Future<void> save(){
    if(mcpEndpoint.length>2048||skills.length>100||schedules.length>100||memory.length>100||memory.values.any((v)=>v.length>4000))throw const FormatException('library-limit');
    if(mcpEndpoint.isNotEmpty)McpClient.validate(mcpEndpoint);
    final content=jsonEncode({'version':1,'skills':skills.map((s)=>s.toJson()).toList(),'schedules':schedules.map((s)=>s.toJson()).toList(),'memory':memory,'mcpEndpoint':mcpEndpoint});
    final write=_writes.then((_)async{await file.parent.create(recursive:true);final tmp=File('${file.path}.tmp');await tmp.writeAsString(content,flush:true);await tmp.rename(file.path);});
    _writes=write.catchError((Object _){});return write;
  }
  Future<void> importSkill(String text)async{
    if(text.length>16000)throw const FormatException('skill-limit');
    final data=jsonDecode(text) as Map;
    if(data['format']!='ZASKIA-SKILL-1')throw const FormatException('skill-format');
    final skill=AgentSkill.parse(Map<String,dynamic>.from(data['skill'] as Map));
    final id=TaskStore(Directory('.')).newId();
    skills.add(AgentSkill(id,skill.name,skill.instructions,enabled:false));
    await save();
  }
  String exportSkill(AgentSkill skill)=>jsonEncode({'format':'ZASKIA-SKILL-1','skill':skill.toJson()});
  /// Called only while the app's agent panel is foreground. No background promise.
  List<AgentSchedule> takeDue(String project,int now){
    final due=schedules.where((s)=>s.enabled&&s.project==project&&s.due<=now).take(1).toList();
    for(final s in due){if(s.repeatMinutes==0){s.enabled=false;}else{s.due=now+s.repeatMinutes*60000;}}
    return due;
  }
}
