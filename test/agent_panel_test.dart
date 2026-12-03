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
  test('all agent translations provide the same keys in all five secondary languages',(){
    final keys=agentStrings['en']!.keys.toSet();
    for(final language in ['zh','ko','ja','fr']){
      expect(agentStrings[language]!.keys.toSet(),keys);
      expect(agentStrings[language]!.values.every((v)=>v.isNotEmpty),true);
    }
  });
}
