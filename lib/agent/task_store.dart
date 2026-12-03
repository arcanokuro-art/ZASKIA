import 'dart:convert';
import 'dart:io';
import 'dart:math';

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
  String newId()=> '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1<<32)}';
  void validateId(String id){if(!RegExp(r'^[0-9]+-[0-9]+$').hasMatch(id))throw const FormatException('task-id');}
  Future<void> save(AgentTask task){
    validateId(task.id);final content=jsonEncode(task.toJson());
    if(utf8.encode(content).length>2*1024*1024)throw const FormatException('task-size');
    final write=_writes.then((_)async{
      await root.create(recursive:true);final file=File('${root.path}/${task.id}.json');
      final temp=File('${file.path}.tmp');await temp.writeAsString(content,flush:true);await temp.rename(file.path);
    });_writes=write.catchError((Object _){});return write;
  }
  Future<List<AgentTask>> list(String project)async{
    await _writes;if(!await root.exists())return [];
    final tasks=<AgentTask>[];
    final candidates=await root.list(followLinks:false).where((f)=>f is File&&f.path.endsWith('.json')).toList();
    candidates.sort((a,b)=>b.path.compareTo(a.path));
    for(final file in candidates.take(1000)){
      if(file is! File||await file.length()>2*1024*1024)continue;
      try{
        final task=AgentTask.fromJson(Map<String,dynamic>.from(jsonDecode(await file.readAsString()) as Map));
        if(task.project!=project)continue;
        if(['running','approval'].contains(task.status)){task.status='interrupted';await save(task);}
        tasks.add(task);if(tasks.length>=25)break;
      }catch(_){/* Corrupt task does not erase other tasks or conversations. */}
    }
    tasks.sort((a,b)=>b.id.compareTo(a.id));return tasks;
  }
  Future<void> remove(AgentTask task)async{
    await _writes;validateId(task.id);await File('${root.path}/${task.id}.json').delete();
  }
}
