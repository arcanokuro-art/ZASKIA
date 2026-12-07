import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/chat/chat_screen.dart';
import 'package:zaskia/platform/android_tablet.dart';
import 'package:zaskia/workspace/project_store.dart';

void tablet(WidgetTester tester, Size window, {Size? display}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = window;
  tester.view.display.devicePixelRatio = 1;
  tester.view.display.size = display ?? window;
  addTearDown(tester.view.reset);
  addTearDown(tester.view.display.reset);
}

void main() {
  testWidgets('restored responses expose total duration without inventing missing timings',(tester)async{
    tablet(tester,const Size(1200,800));
    final project=Project('timing','Prueba de tiempos',1,{'messages':[{'text':'hola','answer':'Hola','attachments':[],'mode':'chat','model':'local.gguf','status':'Completada','elapsedMs':155000}]});
    await tester.pumpWidget(MaterialApp(home:ChatScreen(project:project,projects:[project])));await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Total 155.0 s'));await tester.pumpAndSettle();
    expect(find.text('Tiempos de respuesta'),findsOneWidget);
    expect(find.textContaining('Preparación del modelo: No disponible'),findsOneWidget);
    expect(find.textContaining('Total: 155.00 s'),findsOneWidget);
  });

  testWidgets('Home preserves the active conversation and history reopens it',(tester)async{
    tablet(tester,const Size(1200,800));
    final project=Project('active','Mi conversación',1,{'messages':[{'text':'Pregunta guardada','answer':'Respuesta','attachments':[],'mode':'chat'}]});
    await tester.pumpWidget(MaterialApp(home:ChatScreen(project:project,projects:[project])));
    await tester.pumpAndSettle();
    expect(find.text('Pregunta guardada'),findsOneWidget);
    await tester.tap(find.byTooltip('Inicio'));await tester.pumpAndSettle();
    expect(find.text('Pregunta guardada'),findsNothing);
    await tester.tap(find.text('Mi conversación'));await tester.pumpAndSettle();
    expect(find.text('Pregunta guardada'),findsOneWidget);
  });

  testWidgets('opens the chat and shows the five attachment actions', (tester) async {
    tablet(tester, const Size(800, 900));
    await tester.pumpWidget(const MaterialApp(home: AndroidTablet(child: ChatScreen())));
    await tester.pumpAndSettle();
    expect(find.text('¿En qué te ayudo?'), findsOneWidget);
    await tester.tap(find.byTooltip('Adjuntar o elegir herramienta'));
    await tester.pumpAndSettle();
    for (final label in ['Cámara', 'Fotos', 'Archivos', 'Crear imagen', 'Editar imagen']) {
      expect(find.descendant(of: find.byWidgetPredicate((widget) => widget is PopupMenuItem), matching: find.text(label)), findsOneWidget);
    }
    expect(find.text('Complementos'), findsNothing);
  });

  testWidgets('asks the user to choose an AI before sending and preserves their draft', (tester) async {
    tablet(tester, const Size(800, 900));
    await tester.pumpWidget(const MaterialApp(home: AndroidTablet(child: ChatScreen())));
    await tester.enterText(find.byType(TextField), 'Hola, ZASKIA');
    await tester.pump();
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(find.text('Mis IA'),findsOneWidget);
    await tester.pageBack();await tester.pumpAndSettle();
    expect(find.text('Hola, ZASKIA'), findsOneWidget);
    expect(find.text('Sin respuesta'),findsNothing);
  });
  testWidgets('switches sidebar on resize and preserves the draft', (tester) async {
    tablet(tester, const Size(1200, 800));
    await tester.pumpWidget(const MaterialApp(home: AndroidTablet(child: ChatScreen())));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Ajustes'), findsOneWidget);
    expect(find.byTooltip('Abrir menú'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Borrador');
    tester.view.physicalSize = const Size(500, 800);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Ajustes'), findsNothing);
    expect(find.text('Borrador'), findsOneWidget);
    await tester.tap(find.byTooltip('Abrir menú'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Ajustes'), findsOneWidget);
  });

  testWidgets('shows the tablet requirement on a phone display', (tester) async {
    tablet(tester, const Size(400, 850));
    await tester.pumpWidget(const MaterialApp(home: AndroidTablet(child: ChatScreen())));
    expect(find.textContaining('diseñada para tablets Android'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
  testWidgets('Linux accepts a narrow desktop window and hides Android camera', (tester) async {
    tablet(tester, const Size(500, 800));
    await tester.pumpWidget(const MaterialApp(home: AndroidTablet(child: ChatScreen())));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.byTooltip('Adjuntar o elegir herramienta'));
    await tester.pumpAndSettle();
    expect(find.text('Cámara'), findsNothing);
    expect(find.text('Archivos'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

}
