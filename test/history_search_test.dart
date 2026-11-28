import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/chat/chat_navigation.dart';
import 'package:zaskia/workspace/project_store.dart';
void main(){
  testWidgets('history search filters names and selects the original project, including archived projects',(tester)async{
    Project? selected;
    final projects=[Project('a','Ideas de música',1,{}),Project('b','Proyecto Debian',2,{},options:{'archived':true})];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SizedBox(width:308,child:ChatNavigation(
      onNewChat:(){},onOpenPage:(_){},projects:projects,activeId:'a',
      onSelect:(p)=>selected=p,onAction:(_,a){})))));
    await tester.tap(find.byTooltip('Buscar conversaciones'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'DEBIAN');await tester.pumpAndSettle();
    expect(find.text('Ideas de música'),findsNothing);
    expect(find.text('Proyecto Debian'),findsOneWidget);
    await tester.tap(find.text('Proyecto Debian'));await tester.pumpAndSettle();
    expect(selected?.id,'b');
    expect(find.byTooltip('Buscar conversaciones'),findsOneWidget);
  });
  testWidgets('empty search has an explicit result and clearing restores the list',(tester)async{
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SizedBox(width:308,child:ChatNavigation(
      onNewChat:(){},onOpenPage:(_){},projects:[Project('a','Borrador',1,{})],activeId:null,
      onSelect:(_){},onAction:(_,a){})))));
    await tester.tap(find.byTooltip('Buscar conversaciones'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'inexistente');await tester.pumpAndSettle();
    expect(find.text('No se encontraron conversaciones.'),findsOneWidget);
    await tester.tap(find.byTooltip('Limpiar'));await tester.pumpAndSettle();
    expect(find.text('Borrador'),findsOneWidget);
  });
}
