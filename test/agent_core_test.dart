import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/agent/agent_runner.dart';
import 'package:zaskia/agent/task_store.dart';
import 'package:zaskia/core/cancellation.dart';
import 'package:zaskia/core/inference_broker.dart';
import 'support/script_runtime.dart';
import 'package:zaskia/security/workspace_access.dart';
import 'package:zaskia/tools/tool_registry.dart';
import 'package:zaskia/tools/workspace_tools.dart';

void main(){
  test('shared budget charges natively and rejects refunds and overflow',(){
    final budget=AgentBudget(10);
    budget.charge(4);expect(budget.used,4);expect(budget.remaining,6);
    expect(()=>budget.charge(-1),throwsStateError);expect(budget.used,4);
    expect(()=>budget.charge(7),throwsStateError);expect(budget.used,11);
    expect(budget.remaining,-1);
    final huge=AgentBudget(0x7fffffffffffffff)..used=0x7fffffffffffffff;
    expect(()=>huge.charge(1),throwsStateError);
    expect(huge.used,0x7fffffffffffffff);
  });
  test('strict structured decisions never execute raw commands or extra fields',(){
    expect(()=>AgentDecision.parse('rm -rf /'),throwsFormatException);
    expect(()=>AgentDecision.parse('{"type":"tool","tool":"files.read","arguments":{},"reason":"x","root":"/"}'),throwsFormatException);
    expect(AgentDecision.parse('{"type":"final","answer":"Hola"}').kind,'final');
  });
  test('FIFO inference shares the same runtime; queued cancellation does not stop owner',()async{
    final runtime=ScriptRuntime(['one','two']);final broker=InferenceBroker(runtime);
    final a=broker.stream({}).toList();
    await Future<void>.delayed(Duration.zero);
    final token=Cancellation();final b=broker.stream({},cancellation:token).toList();
    final cancelled=expectLater(b,throwsA(isA<TaskCancelled>()));
    token.cancel();await cancelled;
    final c=broker.stream({}).toList();await a;await c;
    expect(runtime.maxActive,1);expect(runtime.stops,0);expect(runtime.requests.length,2);
  });
  test('workspace refuses traversal, absolute paths and symlink escapes',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-scope');
    final outside=await Directory.systemTemp.createTemp('zaskia-other');
    addTearDown(()=>root.delete(recursive:true));addTearDown(()=>outside.delete(recursive:true));
    final access=await WorkspaceAccess.open(root);
    await expectLater(access.resolve('../secret',creating:true),throwsFormatException);
    await expectLater(access.resolve(outside.path),throwsFormatException);
    await Link('${root.path}/escape').create(outside.path);
    await expectLater(access.resolve('escape/secret',creating:true),throwsA(isA<FileSystemException>()));
    await expectLater(access.resolve('.git/config',creating:true),throwsFormatException);
  });
  test('writes require approval, preserve neighbors, verify digest and reject stale versions',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-tools');
    final backups=await Directory.systemTemp.createTemp('zaskia-backups');
    addTearDown(()=>root.delete(recursive:true));addTearDown(()=>backups.delete(recursive:true));
    final tools=ToolRegistry();WorkspaceTools(await WorkspaceAccess.open(root),backups).register(tools);
    final file=await File('${root.path}/hello.txt').writeAsString('old');
    final neighbor=await File('${root.path}/neighbor.txt').writeAsString('keep');
    final token=Cancellation();
    await expectLater(tools.execute('files.write',{'path':'hello.txt','content':'bad'},token,approve:(_,a)async=>false),throwsStateError);
    expect(await file.readAsString(),'old');
    final read=await tools.execute('files.read',{'path':'hello.txt'},token,approve:(_,a)async=>true);
    final result=await tools.execute('files.write',{'path':'hello.txt','content':'new','expectedSha256':read['sha256']},token,approve:(_,a)async=>true);
    expect(result['verified'],true);expect(await file.readAsString(),'new');expect(await neighbor.readAsString(),'keep');
    expect(await File('${backups.path}/${read['sha256']}').readAsString(),'old');
    await expectLater(tools.execute('files.write',{'path':'hello.txt','content':'stale','expectedSha256':read['sha256']},token,approve:(_,a)async=>true),throwsFormatException);
    expect(await file.readAsString(),'new');
  });
  test('schema validation happens before approval or side effects',()async{
    final registry=ToolRegistry();var called=false;
    registry.register(ToolSpec('test.run','test',WorkspaceTools.object({'path':WorkspaceTools.string()},['path']),ToolRisk.write),(_,t)async{called=true;return {};});
    await expectLater(registry.execute('test.run',{'path':'x','extra':true},Cancellation(),approve:(_,a)async{called=true;return true;}),throwsFormatException);
    expect(called,false);
    expect(()=>ArgumentSchema.validate({}, {'type':'object','oneOf':[]}),throwsFormatException);
  });
  test('agent completes real file task and persists evidence without a second model',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-agent');
    final state=await Directory.systemTemp.createTemp('zaskia-state');
    addTearDown(()=>root.delete(recursive:true));addTearDown(()=>state.delete(recursive:true));
    final tools=ToolRegistry();WorkspaceTools(await WorkspaceAccess.open(root),Directory('${state.path}/backups')).register(tools);
    final runtime=ScriptRuntime([
      '{"type":"tool","tool":"files.write","arguments":{"path":"result.txt","content":"Hola"},"reason":"Guardar"}',
      '{"type":"tool","tool":"files.read","arguments":{"path":"result.txt"},"reason":"Verificar"}',
      '{"type":"final","answer":"Creé result.txt y comprobé su contenido."}',
    ]);
    final store=TaskStore(Directory('${state.path}/tasks'));
    final task=AgentTask(id:store.newId(),project:'p',goal:'Crea result.txt con Hola y verifica.',workspace:root.path);
    var approvals=0;
    final runner=AgentRunner(inference:InferenceBroker(runtime),tools:tools,store:store,contextSize:4096,
      approve:(_,a)async{approvals++;return true;});
    await runner.run(task);
    expect(task.status,'completed');expect(await File('${root.path}/result.txt').readAsString(),'Hola');expect(approvals,2);
    expect(task.events.where((e)=>e['type']=='tool_result').length,2);
    expect((await store.list('p')).single.status,'completed');expect(runtime.maxActive,1);
  });
  test('a premature final cannot bypass read verification of a written file',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-verify');addTearDown(()=>root.delete(recursive:true));
    final runtime=ScriptRuntime([
      '{"type":"tool","tool":"files.write","arguments":{"path":"result.txt","content":"Hola"},"reason":"Save"}',
      '{"type":"final","answer":"Done"}',
      '{"type":"tool","tool":"files.read","arguments":{"path":"result.txt"},"reason":"Verify"}',
      '{"type":"final","answer":"Created and verified result.txt"}',
    ]);
    final tools=ToolRegistry();WorkspaceTools(await WorkspaceAccess.open(root),Directory('${root.path}/backups')).register(tools);
    final store=TaskStore(Directory('${root.path}/tasks'));final task=AgentTask(id:store.newId(),project:'p',goal:'Create and verify result.txt',workspace:root.path);
    var approvals=0;
    await AgentRunner(inference:InferenceBroker(runtime),tools:tools,store:store,contextSize:4096,approve:(_,a)async{approvals++;return true;}).run(task);
    expect(task.status,'completed');expect(approvals,2);expect(await File('${root.path}/result.txt').readAsString(),'Hola');
    expect(task.events.where((e)=>e['type']=='verification_required').length,1);
    expect(task.events.where((e)=>e['type']=='final').length,1);expect(task.answer,'Created and verified result.txt');
  });
  test('missing-file observations preserve the actionable error without granting writes',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-missing');addTearDown(()=>root.delete(recursive:true));
    final runtime=ScriptRuntime([
      '{"type":"tool","tool":"files.read","arguments":{"path":"missing.txt"},"reason":"Inspect"}',
      '{"type":"final","answer":"The file is missing."}',
    ]);
    final tools=ToolRegistry();WorkspaceTools(await WorkspaceAccess.open(root),Directory('${root.path}/backups')).register(tools);
    final store=TaskStore(Directory('${root.path}/tasks'));final task=AgentTask(id:store.newId(),project:'p',goal:'Read missing.txt',workspace:root.path);
    var approvals=0;
    await AgentRunner(inference:InferenceBroker(runtime),tools:tools,store:store,contextSize:4096,approve:(_,a)async{approvals++;return true;}).run(task);
    expect(task.status,'answer_only');expect(approvals,1);
    expect(task.events.singleWhere((e)=>e['type']=='tool_error')['code'],'file-not-found');
    expect(jsonEncode(runtime.requests.last['messages']),contains('file-not-found'));
    expect(await File('${root.path}/missing.txt').exists(),false);
  });
  test('invalid model decisions fail visibly without touching workspace',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-invalid');addTearDown(()=>root.delete(recursive:true));
    final runtime=ScriptRuntime(['shell commands are not decisions','still not JSON']);final store=TaskStore(root);
    final task=AgentTask(id:store.newId(),project:'p',goal:'test',workspace:root.path);
    await AgentRunner(inference:InferenceBroker(runtime),tools:ToolRegistry(),store:store,approve:(_,a)async=>false).run(task);
    expect(task.status,'error');expect(task.events.where((e)=>e['type']=='tool_start'),isEmpty);
  });
  test('compact protocol can complete a bounded task in a 1024-token context',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-compact');addTearDown(()=>root.delete(recursive:true));
    final runtime=ScriptRuntime(['{"type":"final","answer":"Hola"}']);final store=TaskStore(root);
    final task=AgentTask(id:store.newId(),project:'p',goal:'Saluda.',workspace:root.path);
    await AgentRunner(inference:InferenceBroker(runtime),tools:ToolRegistry(),store:store,approve:(_,a)async=>false,
      contextSize:1024,maxTokens:512).run(task);
    expect(task.status,'answer_only');expect(task.answer,'Hola');
    expect((runtime.requests.single['options'] as Map)['num_predict'],256);
  });
  test('a syntactic final response is not proof that a file action occurred',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-no-actions');addTearDown(()=>root.delete(recursive:true));
    final runtime=ScriptRuntime(['{"type":"final","answer":"Done"}']);final store=TaskStore(root);
    final tools=ToolRegistry();WorkspaceTools(await WorkspaceAccess.open(root),Directory('${root.path}/backups')).register(tools);
    final task=AgentTask(id:store.newId(),project:'p',goal:'Create hello.txt',workspace:root.path);
    await AgentRunner(inference:InferenceBroker(runtime),tools:tools,store:store,approve:(_,a)async=>true,contextSize:4096).run(task);
    expect(task.status,'answer_only');expect(await File('${root.path}/hello.txt').exists(),false);
    expect(()=>AgentDecision.parse('{"type":"final","answer":"{"}'),throwsFormatException);
    final branches=AgentRunner(inference:InferenceBroker(runtime),tools:tools,store:store,approve:(_,a)async=>false).decisionSchema()['oneOf'] as List;
    expect(branches.length,tools.specs.length+1);
    final write=branches.cast<Map>().singleWhere((s)=>(s['properties'] as Map)['tool']?['const']=='files.write');
    expect((write['properties'] as Map)['arguments'],tools.spec('files.write').input);
    final runner=AgentRunner(inference:InferenceBroker(runtime),tools:tools,store:store,approve:(_,a)async=>false);
    Map input(Set<String> hashes){
      final choices=runner.decisionSchema(observedHashes:hashes)['oneOf'] as List;
      return ((choices.cast<Map>().singleWhere((s)=>(s['properties'] as Map)['tool']?['const']=='files.write')['properties'] as Map)['arguments'] as Map)['properties'] as Map;
    }
    expect(input({}).containsKey('expectedSha256'),false);
    expect((input({'observed-digest'})['expectedSha256'] as Map)['enum'],['observed-digest']);

  });
  test('native controller output failure releases the runner for a fresh task',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-controller');
    addTearDown(()=>root.delete(recursive:true));
    final runtime=ScriptRuntime(['x'*32769,'{"type":"final","answer":"Hola"}']);
    final store=TaskStore(root);
    final runner=AgentRunner(inference:InferenceBroker(runtime),tools:ToolRegistry(),store:store,approve:(_,a)async=>false);
    final first=AgentTask(id:store.newId(),project:'p',goal:'Saluda',workspace:root.path);
    await runner.run(first);
    expect(first.status,'error');expect(runner.running,false);
    expect(first.events.singleWhere((e)=>e['type']=='error')['code'],'agent-output-limit');
    final second=AgentTask(id:store.newId(),project:'p',goal:'Saluda',workspace:root.path);
    await runner.run(second);expect(second.status,'answer_only');expect(second.answer,'Hola');
    expect(runtime.active,0);
  });
  test('native controller never retries a denied action through another tool',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-denied');
    addTearDown(()=>root.delete(recursive:true));
    final tools=ToolRegistry();WorkspaceTools(await WorkspaceAccess.open(root),Directory('${root.path}/backups')).register(tools);
    final runtime=ScriptRuntime([
      '{"type":"tool","tool":"files.write","arguments":{"path":"forbidden.txt","content":"Hi"},"reason":"Save"}',
      '{"type":"final","answer":"Invented success"}',
    ]);
    final store=TaskStore(Directory('${root.path}/tasks'));
    final task=AgentTask(id:store.newId(),project:'p',goal:'Save a file',workspace:root.path);
    var approved=0;
    await AgentRunner(inference:InferenceBroker(runtime),tools:tools,store:store,contextSize:4096,
      approve:(_,a)async{approved++;return false;}).run(task);
    expect(task.status,'denied');expect(approved,1);expect(runtime.requests.length,1);
    expect(await File('${root.path}/forbidden.txt').exists(),false);
    expect(task.events.where((e)=>e['type']=='tool_start').length,1);
    expect(task.events.where((e)=>e['type']=='final'),isEmpty);
    expect((await store.list('p')).single.status,'denied');
  });
  test('interrupted tasks recover as interrupted, never replaying effects',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-recover');addTearDown(()=>root.delete(recursive:true));
    final store=TaskStore(root);final task=AgentTask(id:store.newId(),project:'p',goal:'x',workspace:'x',status:'running');
    task.events.add({'type':'tool_start','tool':'files.write'});await store.save(task);
    expect((await store.list('p')).single.status,'interrupted');
    expect((await store.list('p')).single.events.length,1);
  });
}
