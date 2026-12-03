import 'package:zaskia/performance/generation_metrics.dart';
import 'package:zaskia/hardware/hardware_snapshot.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/agent/agent_runner.dart';
import 'package:zaskia/agent/task_store.dart';
import 'package:zaskia/core/inference_broker.dart';
import 'package:zaskia/runtime/linux_text_engine.dart';
import 'package:zaskia/runtime/model_runtime.dart';
import 'package:zaskia/runtime/native_text_engine.dart';
import 'package:zaskia/security/workspace_access.dart';
import 'package:zaskia/settings/app_settings.dart';
import 'package:zaskia/tools/tool_registry.dart';
import 'package:zaskia/tools/workspace_tools.dart';

void main(){
  // Plain integration test: a widgets binding would replace real loopback HTTP.
  // Explicit state files keep cleanup independent of path_provider/plugins.
  final fixture=Platform.environment['ZASKIA_AGENT_FIXTURE'];
  test('real local model creates and verifies a real file with scoped tools',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-native-agent');
    final state=await Directory.systemTemp.createTemp('zaskia-native-state');
    addTearDown(()=>root.delete(recursive:true));addTearDown(()=>state.delete(recursive:true));
    final settings=AppSettings(file:File('${state.path}/settings.json'));
    await settings.update({'context':4096,'maxTokens':256,'temperature':0.2,'threads':4,'allowNetwork':false,'requestTimeoutSeconds':180,'idleMinutes':0});
    final runtime=ModelRuntime(settings:settings,stateFile:File('${state.path}/runtime.json'),engine:NativeTextEngine(linux:LinuxTextEngine(executable:Platform.environment['ZASKIA_AGENT_ENGINE'])))
      ..localPath=fixture!
      ..useLocal=true;
    addTearDown(runtime.unloadLocal);
    final metrics=GenerationMetrics();final chatClock=Stopwatch()..start();
    await for(final event in runtime.stream('/api/chat',{'model':'','messages':[{'role':'user','content':'Say Hola.'}],'stream':true,'options':{'num_predict':32,'temperature':0.0}})){
      metrics.observe(event,chatClock.elapsedMilliseconds);
    }
    final chatMs=chatClock.elapsedMilliseconds;expect(runtime.modelLoaded,true);
    final hardware=await HardwareProbe.read();
    final tools=ToolRegistry();WorkspaceTools(await WorkspaceAccess.open(root),Directory('${state.path}/backups')).register(tools);
    final store=TaskStore(Directory('${state.path}/tasks'));
    final task=AgentTask(id:store.newId(),project:'ci',goal:'Create a file hello.txt containing exactly Hola ZASKIA. First call files.write with path hello.txt and content Hola ZASKIA. Then call files.read with path hello.txt to verify. Finally return a final JSON answer.',workspace:root.path,model:runtime.selectedName);
    var approvals=0;
    final runner=AgentRunner(inference:InferenceBroker.of(runtime),tools:tools,store:store,
      approve:(_,a)async{approvals++;return true;},contextSize:4096,maxTokens:256,
      limits:const AgentLimits(iterations:8,outputBudget:2048,timeout:Duration(minutes:5)));
    final agentClock=Stopwatch()..start();
    await runner.run(task);
    final report=Platform.environment['ZASKIA_AGENT_REPORT'];
    if(report!=null)await File(report).writeAsString(jsonEncode({...task.toJson(),'validation':{'chatMs':chatMs,'chatMetrics':metrics.toJson(),'agentMs':agentClock.elapsedMilliseconds,'hardware':hardware.toJson(),'sameModelStillLoaded':runtime.modelLoaded}}),flush:true);
    expect(runtime.modelLoaded,true);
    expect(task.status,'completed',reason:jsonEncode(task.events));
    expect(await File('${root.path}/hello.txt').readAsString(),'Hola ZASKIA');
    expect(task.events.any((e)=>e['type']=='tool_result'&&e['tool']=='files.read'),true);
    expect(approvals,greaterThanOrEqualTo(2));
  },skip:fixture==null?'Real GGUF fixture supplied by Linux build job.':false,timeout:const Timeout(Duration(minutes:6)));
}
