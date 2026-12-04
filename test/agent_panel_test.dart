import 'dart:convert';
import 'support/script_runtime.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/agent/agent_panel.dart';
import 'package:zaskia/localization/agent_strings.dart';
import 'package:zaskia/runtime/model_runtime.dart';

void main(){
  for(final width in [360.0,1024.0]){
    testWidgets('agent panel keeps basic controls usable at width $width',(tester)async{
      tester.view.physicalSize=Size(width,1000);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      final dir=Directory.systemTemp.createTempSync('zaskia-panel');addTearDown(()=>dir.deleteSync(recursive:true));
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:AgentPanel(runtime:ModelRuntime(),project:'p',directory:dir,sandboxProbe:(_)async=>false))));
      for(var n=0;n<30;n++){await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:20)));await tester.pump();}
      await tester.pumpAndSettle();
      expect(find.text('Modo Agente'),findsOneWidget);expect(find.text('¿Qué quieres lograr?'),findsOneWidget);
      expect(find.text('Opciones avanzadas'),findsOneWidget);
      expect(find.text('Herramientas MCP locales').hitTestable(),findsNothing);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('backgrounding cancels a pending approval without writing the file',(tester)async{
    final dir=Directory.systemTemp.createTempSync('zaskia-background');addTearDown(()=>dir.deleteSync(recursive:true));
    final runtime=ScriptRuntime(['{"type":"tool","tool":"files.write","arguments":{"path":"hola.txt","content":"Hola"},"reason":"Save"}'])
      ..model='fixture'..address='http://127.0.0.1:11434';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:AgentPanel(runtime:runtime,project:'p',directory:dir,sandboxProbe:(_)async=>false))));
    for(var n=0;n<40;n++){await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:20)));await tester.pump();}
    await tester.enterText(find.byType(TextField).first,'Crea hola.txt');
    await tester.ensureVisible(find.text('Iniciar tarea'));await tester.tap(find.text('Iniciar tarea'));
    for(var n=0;n<100&&find.byType(AlertDialog).evaluate().isEmpty;n++){await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:20)));await tester.pump(const Duration(milliseconds:20));}
    await tester.pump(const Duration(milliseconds:300));expect(find.byType(AlertDialog),findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(milliseconds:300));
    for(var n=0;n<40;n++){await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:20)));await tester.pump();}
    final files=Directory('${dir.path}/agent/tasks').listSync().whereType<File>().where((f)=>f.path.endsWith('.json')).toList();
    expect(files.length,1);final task=jsonDecode(files.single.readAsStringSync()) as Map;
    expect(task['status'],'cancelled');expect(File('${task['workspace']}/hola.txt').existsSync(),false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);await tester.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('agent-task-status')),200,scrollable:find.byType(Scrollable).first);
    expect(tester.widget<Text>(find.byKey(const ValueKey('agent-task-status'))).data,'Tarea detenida');
    expect(find.text('Trabajando…'),findsNothing);
    await tester.pumpWidget(const SizedBox());tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
  test('all agent translations provide the same keys in all five secondary languages',(){
    final keys=agentStrings['en']!.keys.toSet();
    for(final language in ['zh','ko','ja','fr']){
      expect(agentStrings[language]!.keys.toSet(),keys);
      expect(agentStrings[language]!.values.every((v)=>v.isNotEmpty),true);
    }
  });
}
