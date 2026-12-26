import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../agent/task_store.dart';
import '../core/rust_core.dart';

/// Backup orchestration only. Validation/remapping and persistence are Rust services.
class AgentArchive {
  static Future<Directory> directory(Directory? override) async => override ??
      Directory('${(await getApplicationSupportDirectory()).path}/agent');
  static Map<String,dynamic> get _empty => {'version':1,'skills':[],
    'schedules':[],'memory':{},'mcpEndpoint':''};

  static Future<dynamic> _call(Map<String,dynamic> request) async {
    try { return await RustCore.call(request); }
    on CoreException catch(e) { throw FormatException(e.code); }
  }

  static Future<Map<String,dynamic>> export(Directory root) async {
    final library = Map<String,dynamic>.from((await _call({
      'op':'agentLibrary.read','path':'${root.path}/library.json'})) as Map? ?? _empty);
    library['mcpEndpoint']='';
    final tasks=await _call({'op':'tasks.export','root':'${root.path}/tasks'});
    return {'format':'ZASKIA-AGENT-1','library':library,'tasks':tasks};
  }

  static Future<Map<String,dynamic>> validate(dynamic raw) async {
    if(raw is! Map || raw['format']!='ZASKIA-AGENT-1' || raw['tasks'] is! List ||
      (raw['tasks'] as List).length>1000) {
      throw const FormatException('Datos del agente no válidos.');
    }
    final library=await _call({'op':'agentLibrary.validate','library':raw['library']});
    if((library as Map)['mcpEndpoint']!='') {
      throw const FormatException('Un respaldo no puede importar conexiones MCP.');
    }
    final tasks=<Map<String,dynamic>>[];
    for(final task in raw['tasks'] as List) {
      tasks.add(Map<String,dynamic>.from(await _call({
        'op':'agentArchive.validateTask','task':task}) as Map));
    }
    return {'library':library,'tasks':tasks};
  }

  static Future<AgentRestore> restore(Directory root, Map<String,dynamic> data,
      Map<String,String> projects) async {
    final path='${root.path}/library.json';
    final before=await _call({'op':'agentLibrary.checkpoint','path':path}) as Map;
    final merged=await _call({'op':'agentArchive.library',
      'existing':before['library']??_empty,'incoming':data['library'],'projects':projects});
    final result=AgentRestore(path, before['library'], TaskStore(Directory('${root.path}/tasks')));
    try {
      for(final task in data['tasks'] as List) {
        final mapped=await _call({'op':'agentArchive.task','task':task,'projects':projects});
        if(mapped==null)continue;
        final record=AgentTask.fromJson(Map<String,dynamic>.from(mapped as Map));
        await result.store.save(record);result.created.add(record);
      }
      final saved=await _call({'op':'agentLibrary.compareSave','path':path,
        'stamp':before['stamp'],'library':merged}) as Map;
      result.stamp=saved['stamp'] as String;
      return result;
    } catch (_) { await result.rollback(); rethrow; }
  }
}

/// Rollback changes only records created by this restore. A concurrent edit wins.
class AgentRestore {
  AgentRestore(this.path,this.previous,this.store);
  final String path;
  final dynamic previous;
  final TaskStore store;
  final created=<AgentTask>[];
  String? stamp;
  Future<void> rollback() async {
    Object? failure;
    if(stamp!=null) {
      try { await RustCore.call({'op':'agentLibrary.compareSave','path':path,
        'stamp':stamp,'library':previous}); }
      catch(e) { failure=e; }
    }
    for(final task in created) {
      try { await store.remove(task); } catch(e) { failure=e; }
    }
    if(failure!=null)throw StateError('No se pudo revertir completamente el respaldo: $failure');
  }
}
