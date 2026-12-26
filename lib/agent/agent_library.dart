import '../mcp/mcp_client.dart';
import 'dart:convert';
import 'dart:io';
import '../core/rust_core.dart';

dynamic _agentCall(Map<String, dynamic> request) {
  try { return RustCore.callSync(request); }
  on CoreException catch (e) { throw FormatException(e.code); }
}


class AgentSkill {
  const AgentSkill(this.id,this.name,this.instructions,{this.enabled=true});
  final String id,name,instructions;
  final bool enabled;
  Map<String,dynamic> toJson()=>{'id':id,'name':name,'instructions':instructions,'enabled':enabled};
  factory AgentSkill.parse(Map<String,dynamic> value){
    _agentCall({'op': 'agentLibrary.skill', 'skill': value});
    final skill=AgentSkill(value['id'] as String,value['name'] as String,value['instructions'] as String,enabled:value['enabled'] as bool);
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
    _agentCall({'op': 'agentLibrary.schedule', 'schedule': d});
    final s=AgentSchedule(id:d['id'] as String,project:d['project'] as String,goal:d['goal'] as String,due:d['due'] as int,
      repeatMinutes:d['repeatMinutes'] as int,enabled:d['enabled'] as bool);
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
  Map<String, dynamic> toJson() => {'version': 1,
    'skills': skills.map((s) => s.toJson()).toList(),
    'schedules': schedules.map((s) => s.toJson()).toList(),
    'memory': memory, 'mcpEndpoint': mcpEndpoint};

  void _apply(Map data) {
    final parsedSkills = (data['skills'] as List)
      .map((s) => AgentSkill.parse(Map<String,dynamic>.from(s as Map))).toList();
    final parsedSchedules = (data['schedules'] as List)
      .map((s) => AgentSchedule.parse(Map<String,dynamic>.from(s as Map))).toList();
    skills..clear()..addAll(parsedSkills);
    schedules..clear()..addAll(parsedSchedules);
    memory..clear()..addAll(Map<String,String>.from(data['memory'] as Map));
    mcpEndpoint = data['mcpEndpoint'] as String;
  }

  Future<dynamic> _call(Map<String, dynamic> request) async {
    try { return await RustCore.call(request); }
    on CoreException catch (e) { throw FormatException(e.code); }
  }

  Future<void> load() async {
    await _writes;
    final data = await _call({'op': 'agentLibrary.read', 'path': file.path});
    if (data != null) _apply(data as Map);
  }

  Future<void> save() {
    if (mcpEndpoint.isNotEmpty) McpClient.validate(mcpEndpoint);
    // Snapshot before queuing so later edits cannot mutate an earlier save.
    final data = _agentCall({'op': 'agentLibrary.validate', 'library': toJson()});
    final write = _writes.then((_) async {
      await _call({'op': 'agentLibrary.save', 'path': file.path, 'library': data});
    });
    _writes = write.catchError((Object _) {});
    return write;
  }

  Future<void> importSkill(String text) async {
    final skill = AgentSkill.parse(Map<String,dynamic>.from(
      _agentCall({'op': 'agentLibrary.importSkill', 'text': text}) as Map));
    skills.add(skill);
    try { await save(); } catch (_) { skills.remove(skill); rethrow; }
  }

  String exportSkill(AgentSkill skill) {
    _agentCall({'op': 'agentLibrary.skill', 'skill': skill.toJson()});
    return jsonEncode({'format': 'ZASKIA-SKILL-1', 'skill': skill.toJson()});
  }

  /// Called only while the app's agent panel is foreground. No background promise.
  List<AgentSchedule> takeDue(String project, int now) {
    final result = _agentCall({'op': 'agentLibrary.takeDue', 'library': toJson(),
      'project': project, 'now': now}) as Map;
    final updated = (result['library'] as Map)['schedules'] as List;
    // Preserve object identity for callers holding the selected schedule.
    for (var i=0; i<schedules.length; i++) {
      schedules[i].due = (updated[i] as Map)['due'] as int;
      schedules[i].enabled = (updated[i] as Map)['enabled'] as bool;
    }
    return (result['due'] as List).map((s) => schedules.firstWhere(
      (entry) => entry.id == (s as Map)['id'])).toList();
  }
}
