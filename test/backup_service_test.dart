import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/storage/backup_service.dart';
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
    await BackupService.export(backup,projectStore:store,assistantStore:AssistantStore(file:File('${root.path}/assistants.json')));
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
    await BackupService.export(path,projectStore:store,assistantStore:original);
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

}
