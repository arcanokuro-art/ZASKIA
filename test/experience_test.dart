import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/experience/home_panel.dart';
import 'package:zaskia/experience/media_entry_screen.dart';
import 'package:zaskia/experience/my_ai_screen.dart';
import 'package:zaskia/chat/chat_navigation.dart';
import 'package:zaskia/runtime/model_runtime.dart';
import 'package:zaskia/hardware/hardware_snapshot.dart';

class PreparedRuntime extends ModelRuntime {
  @override Future<void> selectLocal(String path)async{localPath=path;useLocal=true;}
}
void main(){
  testWidgets('Home gives an actionable first step and labels all media as needing setup',(tester)async{
    var selected=false;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:HomePanel(ready:false,modelName:'',onChooseAi:(){},onConverse:(){selected=true;},onMedia:(_){}))));
    expect(find.text('Prepara tu primera conversación'),findsOneWidget);
    expect(find.byTooltip('Preparación adicional'),findsNWidgets(4));
    await tester.tap(find.text('Elegir una IA'));expect(selected,true);
    expect(find.text('Gestor de motores'),findsNothing);
  });
  testWidgets('rail keeps destinations separate from the conversation browser', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 320,
      child: ChatNavigation(onNewChat: () {}, onOpenPage: opened.add,
        projects: const [], activeId: null, onSelect: (_) {}, onAction: (_, a) {})))));
    for (final title in ['Inicio', 'Modo Agente', 'Mis IA', 'Estudio multimedia', 'Asistentes', 'Descargas', 'Ajustes']) {
      expect(find.byTooltip(title), findsOneWidget);
    }
    expect(find.text('Conversaciones'), findsOneWidget);
    expect(find.text('Más opciones'), findsNothing);
    await tester.tap(find.byTooltip('Modo Agente'));
    expect(opened, ['Modo Agente']);
    expect(tester.takeException(), isNull);
  });
  testWidgets('media entry explains prerequisites instead of claiming readiness',(tester)async{
    await tester.pumpWidget(const MaterialApp(home:MediaEntryScreen(kind:'music')));
    expect(find.text('Esta tarea necesita preparación adicional'),findsOneWidget);
    expect(find.text('Revisar preparación avanzada'),findsOneWidget);
    expect(find.text('Generar'),findsNothing);
  });
  testWidgets('AI catalog hides file formats from normal discovery cards',(tester)async{
    await tester.pumpWidget(MaterialApp(home:MyAiScreen(runtime:PreparedRuntime(),files:()async=>[],probe:()async=>HardwareSnapshot(os:'linux',abi:'linux_x64',logicalCores:4,usableCores:4,capturedAt:DateTime(2026),availableMemory:4*1073741824))));
    await tester.pumpAndSettle();
    expect(find.text('Mis IA'),findsOneWidget);
    expect(find.text('Qwen2.5 0.5B Instruct'),findsOneWidget);
    await tester.scrollUntilVisible(find.text('Qwen2.5 3B Instruct'),300,scrollable:find.byType(Scrollable).first);
    expect(find.text('Qwen2.5 3B Instruct'),findsOneWidget);
    expect(find.textContaining('Q4_K_M'),findsNothing);
    expect(find.text('Gestor de motores'),findsNothing);
  });
  testWidgets('Use inspects an installed model, prepares it and returns to the conversation',(tester)async{
    final dir=(await tester.runAsync(()=>Directory.systemTemp.createTemp()))!;
    addTearDown(()=>dir.delete(recursive:true));
    final buffer=BytesBuilder()..add(ascii.encode('GGUF'));
    void number(int value,int width){final bytes=ByteData(width);if(width==4){bytes.setUint32(0,value,Endian.little);}else{bytes.setUint64(0,value,Endian.little);}buffer.add(bytes.buffer.asUint8List());}
    void string(String value){final bytes=utf8.encode(value);number(bytes.length,8);buffer.add(bytes);}
    number(3,4);number(1,8);number(1,8);string('general.architecture');number(8,4);string('llama');
    final file=(await tester.runAsync(()=>File('${dir.path}/starter.gguf').writeAsBytes(buffer.takeBytes())))!;
    final runtime=PreparedRuntime();var returned=false;
    final screen=Builder(builder:(ctx){
      return Scaffold(body:TextButton(child:const Text('Abrir'),onPressed:()async{
        returned=await Navigator.push<bool>(ctx,MaterialPageRoute(builder:(_)=>MyAiScreen(
          runtime:runtime,files:()async=>[file],
          probe:()async=>HardwareSnapshot(os:'linux',abi:'linux_x64',logicalCores:4,usableCores:4,capturedAt:DateTime(2026),availableMemory:4*1073741824),
        )))??false;
      }));
    });
    await tester.pumpWidget(MaterialApp(home:screen));
    await tester.tap(find.text('Abrir'));await tester.pumpAndSettle();
    for(var i=0;i<50&&find.text('Usar').evaluate().isEmpty;i++){await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:20)));await tester.pump();}
    await tester.tap(find.text('Usar'));
    for(var i=0;i<50&&!returned;i++){await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:20)));await tester.pump();}
    await tester.pumpAndSettle();
    expect(returned,true);expect(runtime.localPath,file.path);expect(runtime.ready,true);
  });
}
