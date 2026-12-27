import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/storage/backup_service.dart';
import 'package:zaskia/agent/agent_library.dart';
import 'package:zaskia/agent/task_store.dart';
import 'package:zaskia/assistants/assistant_store.dart';
import 'package:zaskia/workspace/project_store.dart';

void main(){
  test('backup survives original removal and restores attachments to new owned paths',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-backup-test-');
    addTearDown(()=>root.delete(recursive:true));
    final store=ProjectStore(directory:Directory('${root.path}/projects'));
    final p=await store.create('Original');
    final source=await File('${root.path}/text.txt').writeAsString('contenido de prueba');
    final attachment=await store.copyAttachment(p.id,source.path);
    await store.save(Project(p.id,p.name,1,{'draft':'Hola','messages':[],
      'branches':[{'created':1,'messages':[{'attachments':[{'name':'text.txt','path':attachment,'image':false}]}]}],
      'references':[{'name':'text.txt','path':attachment,'image':false,'selected':true}]},options:{'pinned':true}));
    final backup='${root.path}/backup.zaskia';
    final unrelated=await File('$backup.tmp').writeAsString('Conservar archivo vecino');
    await BackupService.export(backup,agentDirectory:Directory('${root.path}/agent'),projectStore:store,assistantStore:AssistantStore(file:File('${root.path}/assistants.json')));
    expect(await unrelated.readAsString(),'Conservar archivo vecino');
    await store.remove(p.id);await source.delete();
    await store.create('Conservar');
    expect(await BackupService.restore(backup,projectStore:store,temporaryDirectory:root),1);
    final restored=(await store.list()).firstWhere((v)=>v.name=='Original');
    final path=(restored.data['references'] as List).single['path'] as String;
    expect(path, isNot(attachment));
    expect(await File(path).readAsString(),'contenido de prueba');
    final branchPath=restored.data['branches'][0]['messages'][0]['attachments'][0]['path'];
    expect(branchPath,path);
    expect(restored.pinned,true);
    expect((await store.list()).any((v)=>v.name=='Conservar'),true);
    final invalid=await File('${root.path}/invalid.zaskia').writeAsBytes(gzip.encode(utf8.encode('{"format":"other"}')));
    await expectLater(BackupService.restore(invalid.path,projectStore:store,temporaryDirectory:root),throwsFormatException);
    expect((await store.list()).length,2);
  });
  test('restores assistants only when chosen, merges collisions and reads legacy backups',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-assistant-backup-');
    addTearDown(()=>root.delete(recursive:true));
    final store=ProjectStore(directory:Directory('${root.path}/projects'));
    final original=AssistantStore(file:File('${root.path}/original-assistants.json'));
    await original.save([const AssistantProfile('tutor','Tutor original','Texto guardado',temperature:0.2)]);
    final path='${root.path}/archive.zaskia';
    await BackupService.export(path,agentDirectory:Directory('${root.path}/agent'),projectStore:store,assistantStore:original);
    await File('${root.path}/original-assistants.json').delete();
    final destination=AssistantStore(file:File('${root.path}/destination.json'));
    await destination.save([const AssistantProfile('tutor','Conservar','No sobrescribir')]);
    await BackupService.restore(path,projectStore:store,assistantStore:destination,temporaryDirectory:root);
    expect((await destination.list()).single.name,'Conservar');
    await BackupService.restore(path,assistants:true,projectStore:store,assistantStore:destination,temporaryDirectory:root);
    final profiles=await destination.list();
    expect(profiles.length,2);expect(profiles.first.instructions,'No sobrescribir');
    expect(profiles.last.id,isNot('tutor'));expect(profiles.last.instructions,'Texto guardado');
    await BackupService.restore(path,assistants:true,projectStore:store,assistantStore:destination,temporaryDirectory:root);
    expect((await destination.list()).length,2);
    final legacy=File('${root.path}/legacy.zaskia');
    await legacy.writeAsBytes(gzip.encode(utf8.encode(jsonEncode({'format':'ZASKIA-1','projects':[],'files':{},'settings':{}}))));
    expect(await BackupService.restore(legacy.path,assistants:true,projectStore:store,assistantStore:destination,temporaryDirectory:root),0);
    expect((await destination.list()).length,2);
    final malformed=File('${root.path}/bad.zaskia');
    await malformed.writeAsBytes(gzip.encode(utf8.encode(jsonEncode({'format':'ZASKIA-2','assistants':[{'id':'x','name':'','instructions':''}],'projects':[{'name':'No crear','data':{}}],'files':{},'settings':{}}))));
    await expectLater(BackupService.restore(malformed.path,assistants:true,projectStore:store,assistantStore:destination,temporaryDirectory:root),throwsFormatException);
    expect(await store.list(),isEmpty);expect((await destination.list()).length,2);
  });

  test('assistant persistence failure rolls back added conversations and releases backup lock',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-backup-rollback-');
    addTearDown(()=>root.delete(recursive:true));
    final store=ProjectStore(directory:Directory('${root.path}/projects'));
    await store.create('Conservar');
    final payload={'format':'ZASKIA-2','settings':{},'files':{},
      'assistants':[{'id':'new','name':'Nuevo','instructions':'Texto','temperature':0.7}],
      'projects':[{'name':'Restaurada','data':{'messages':[]}}]};
    final archive=await File('${root.path}/source.zaskia').writeAsBytes(gzip.encode(utf8.encode(jsonEncode(payload))));
    await File('${root.path}/blocked').writeAsString('Conservar');
    await expectLater(BackupService.restore(archive.path,assistants:true,projectStore:store,
      assistantStore:AssistantStore(file:File('${root.path}/blocked/assistants.json')),temporaryDirectory:root),throwsA(anything));
    expect((await store.list()).map((p)=>p.name),['Conservar']);
    expect(await File('${root.path}/blocked').readAsString(),'Conservar');
    final target=AssistantStore(file:File('${root.path}/restored-assistants.json'));
    expect(await BackupService.restore(archive.path,assistants:true,projectStore:store,assistantStore:target,temporaryDirectory:root),1);
    expect((await target.list()).any((p)=>p.id=='new'),true);
    expect((await store.list()).map((p)=>p.name),containsAll(['Conservar','Restaurada']));
  });

  test('agent archive remaps projects, preserves destination data and restores no permissions',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-agent-archive-');
    addTearDown(()=>root.delete(recursive:true));
    final source=Directory('${root.path}/source-agent');
    final destination=Directory('${root.path}/destination-agent');
    final store=ProjectStore(directory:Directory('${root.path}/projects'));
    final p=await store.create('Estudio');
    final library=AgentLibrary(File('${source.path}/library.json'));
    library.skills.add(const AgentSkill('s','Tutor','Explicar'));
    library.schedules.add(AgentSchedule(id:'schedule',project:p.id,goal:'Estudiar',due:1));
    library.memory['source']='Recuerdo';
    library.mcpEndpoint='http://127.0.0.1:5555/mcp';
    await library.save();
    final tasks=TaskStore(Directory('${source.path}/tasks'));
    final task=AgentTask(id:tasks.newId(),project:p.id,goal:'Crear archivo',workspace:'/original/private',status:'approval',
      events:[{'type':'approval','approved':true},{'type':'tool_result','tool':'files.write','result':{'path':'hello.txt','verified':true}}]);
    await tasks.save(task);
    final profiles=AssistantStore(file:File('${root.path}/profiles.json'));
    final archive='${root.path}/backup.zaskia';
    await BackupService.export(archive,projectStore:store,assistantStore:profiles,agentDirectory:source);
    final payload=jsonDecode(utf8.decode(gzip.decode(await File(archive).readAsBytes()))) as Map;
    expect(payload['format'],'ZASKIA-3');expect(payload['agent']['library']['mcpEndpoint'],'');
    expect(jsonDecode(await File('${source.path}/tasks/${task.id}.json').readAsString())['status'],'approval');
    final existing=AgentLibrary(File('${destination.path}/library.json'));
    existing.skills.add(const AgentSkill('keep','Conservar','Texto'));
    existing.memory['source']='Destino';existing.mcpEndpoint='http://127.0.0.1:1234/mcp';await existing.save();
    await BackupService.restore(archive,projectStore:store,assistantStore:profiles,
      agentDirectory:destination,temporaryDirectory:root);
    expect((await TaskStore(Directory('${destination.path}/tasks')).list(p.id)),isEmpty);
    await existing.load();expect(existing.skills.length,1);
    await BackupService.restore(archive,agent:true,projectStore:store,assistantStore:profiles,
      agentDirectory:destination,temporaryDirectory:root);
    // The optional first restore also added a conversation: find the remapped task's project.
    final records=await Directory('${destination.path}/tasks').list().where((f)=>f is File).toList();
    final record=AgentTask.fromJson(jsonDecode(await (records.single as File).readAsString()) as Map<String,dynamic>);
    expect(record.project,isNot(p.id));expect((await store.list()).any((v)=>v.id==record.project),true);
    expect(record.id,isNot(task.id));expect(record.workspace,'');expect(record.status,'interrupted');
    await existing.load();expect(existing.skills.first.id,'keep');expect(existing.skills.last.enabled,false);
    expect(existing.schedules.single.enabled,false);expect(existing.schedules.single.project,record.project);
    expect(existing.memory['source'],'Destino');expect(existing.mcpEndpoint,'http://127.0.0.1:1234/mcp');
  });

  test('later assistant failure rolls back imported agent records and conversations',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-agent-rollback-');
    addTearDown(()=>root.delete(recursive:true));
    final store=ProjectStore(directory:Directory('${root.path}/projects'));
    final p=await store.create('Conservar');
    final source=Directory('${root.path}/source');
    final library=AgentLibrary(File('${source.path}/library.json'));
    library.skills.add(const AgentSkill('new','Nuevo','Texto'));await library.save();
    final tasks=TaskStore(Directory('${source.path}/tasks'));
    await tasks.save(AgentTask(id:tasks.newId(),project:p.id,goal:'Test',workspace:'/old',status:'running'));
    final profiles=AssistantStore(file:File('${root.path}/profiles.json'));
    await profiles.save([const AssistantProfile('new','Nuevo','Instrucciones')]);
    final archive='${root.path}/backup.zaskia';
    await BackupService.export(archive,projectStore:store,assistantStore:profiles,agentDirectory:source);
    final destination=Directory('${root.path}/destination');
    final prior=AgentLibrary(File('${destination.path}/library.json'));
    prior.skills.add(const AgentSkill('keep','Conservar','Antes'));await prior.save();
    await File('${root.path}/blocked').writeAsString('Keep');
    await expectLater(BackupService.restore(archive,agent:true,assistants:true,projectStore:store,
      agentDirectory:destination,assistantStore:AssistantStore(file:File('${root.path}/blocked/profiles.json')),
      temporaryDirectory:root),throwsA(anything));
    expect((await store.list()).map((v)=>v.id),[p.id]);await prior.load();expect(prior.skills.single.id,'keep');
    expect(await Directory('${destination.path}/tasks').list().toList(),isEmpty);
    expect(await File('${root.path}/blocked').readAsString(),'Keep');
    expect(await BackupService.restore(archive,agent:true,projectStore:store,
      agentDirectory:destination,temporaryDirectory:root),1);
  });

  test('unreadable conversation is listed and prevents replacing a complete backup',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-unreadable-backup-');
    addTearDown(()=>root.delete(recursive:true));
    final projects=Directory('${root.path}/projects');final store=ProjectStore(directory:projects);
    await store.create('Conservar');
    final broken=await Directory('${projects.path}/project-broken').create();
    final original=await File('${broken.path}/project.json').writeAsString('{invalid');
    final rows=await store.list(includeData:false);
    expect(rows.length,2);expect(rows.firstWhere((p)=>p.id=='project-broken').loadError,isNotNull);
    final archive=await File('${root.path}/archive.zaskia').writeAsString('Conservar respaldo anterior');
    final profiles=AssistantStore(file:File('${root.path}/profiles.json'));
    await expectLater(BackupService.export(archive.path,projectStore:store,assistantStore:profiles,
      agentDirectory:Directory('${root.path}/agent')),throwsFormatException);
    expect(await archive.readAsString(),'Conservar respaldo anterior');expect(await original.readAsString(),'{invalid');
    await store.remove('project-broken');
    await BackupService.export(archive.path,projectStore:store,assistantStore:profiles,agentDirectory:Directory('${root.path}/agent'));
    expect((jsonDecode(utf8.decode(gzip.decode(await archive.readAsBytes()))) as Map)['projects'].length,1);
  });

}
