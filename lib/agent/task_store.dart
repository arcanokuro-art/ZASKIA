import 'dart:convert';
import 'dart:io';
import '../core/rust_core.dart';

class AgentTask {
  AgentTask({required this.id,required this.project,required this.goal,required this.workspace,
    this.status='ready',this.answer='',List<Map<String,dynamic>>? events,this.model='',this.skill=''})
      :events=events??[];
  final String id, project, goal, workspace, model, skill;
  String status,answer;
  final List<Map<String,dynamic>> events;
  Map<String,dynamic> toJson()=>{'version':1,'id':id,'project':project,'goal':goal,'workspace':workspace,
    'status':status,'answer':answer,'events':events,'model':model,'skill':skill};
  factory AgentTask.fromJson(Map<String,dynamic> d){
    if(d['version']!=1)throw const FormatException('task-version');
    return AgentTask(id:d['id'] as String,project:d['project'] as String,goal:d['goal'] as String,workspace:d['workspace'] as String,
      status:d['status'] as String,answer:d['answer'] as String,model:d['model'] as String? ?? '',skill:d['skill'] as String? ?? '',
      events:(d['events'] as List).map((e)=>Map<String,dynamic>.from(e as Map)).toList());
  }
}

class TaskStore {
  TaskStore(this.root);
  final Directory root;
  Future<void> _writes=Future.value();
  String newId() => RustCore.callSync({'op': 'tasks.newId'}) as String;

  void validateId(String id) {
    if (!RegExp(r'^[0-9]+-[0-9]+$').hasMatch(id) || id.length > 160) {
      throw const FormatException('task-id');
    }
  }

  Future<dynamic> _call(String op, [Map<String, dynamic> fields = const {}]) =>
      RustCore.call({'op': op, 'root': root.path, ...fields});

  Future<void> save(AgentTask task) {
    validateId(task.id);
    final content = jsonEncode(task.toJson());
    if (utf8.encode(content).length > 2 * 1024 * 1024) {
      throw const FormatException('task-size');
    }
    final data = jsonDecode(content);
    final write = _writes.then((_) async {
      await _call('tasks.save', {'task': data});
    });
    _writes = write.catchError((Object _) {});
    return write;
  }

  Future<List<AgentTask>> list(String project) async {
    await _writes;
    final data = await _call('tasks.list', {'project': project}) as List;
    return data.map((value) => AgentTask.fromJson(
      Map<String, dynamic>.from(value as Map))).toList();
  }

  Future<void> remove(AgentTask task) async {
    await _writes;
    validateId(task.id);
    await _call('tasks.remove', {'id': task.id});
  }
}
