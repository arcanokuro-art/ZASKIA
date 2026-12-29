import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/chat/chat_screen.dart';
import 'package:zaskia/shell/desktop_menus.dart';
import 'package:zaskia/shell/workspace_commands.dart';

void main() {
  testWidgets('welcome composer stays beside the greeting and mode switch is centered', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1366,768);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await tester.pumpAndSettle();
    final greeting = tester.getRect(find.text('¿En qué te ayudo?'));
    final input = tester.getRect(find.byType(TextField));
    expect(input.top - greeting.bottom, lessThan(100));
    expect(input.bottom, lessThan(600));
    final mode = tester.getRect(find.byKey(const ValueKey('work-mode-switch')));
    // Main pane begins at x320 and ends just inside x1366.
    expect((mode.center.dx - 840).abs(), lessThan(8));
    await tester.enterText(find.byType(TextField), 'Borrador intacto');
    await tester.tap(find.byTooltip('Descargas'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Inicio'), findsOneWidget);
    expect(find.byTooltip('Ajustes'), findsOneWidget);
    expect(find.text('Descargas'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Borrador intacto'), findsOneWidget);
    await tester.tap(find.byTooltip('Descargas'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Inicio'));
    await tester.pumpAndSettle();
    expect(find.text('Borrador intacto'), findsOneWidget);
    tester.view.physicalSize = const Size(600,768);
    await tester.pumpAndSettle();
    WorkspaceCommands.instance.run(WorkspaceCommand.sidebar);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Ajustes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('desktop File menu dispatches the existing new-chat command', (tester) async {
    var count = 0;
    final owner = Object();
    WorkspaceCommands.instance.attach(owner, {WorkspaceCommand.newChat: () => count++});
    addTearDown(() => WorkspaceCommands.instance.detach(owner));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.topLeft,
      child: DesktopMenus(onWindow: (_) {})))));
    for (final menu in ['Archivo','Edición','Ver','Ayuda']) expect(find.text(menu), findsOneWidget);
    await tester.tap(find.text('Archivo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nuevo chat'));
    await tester.pumpAndSettle();
    expect(count, 1);
  });
  testWidgets('edit menu copies the selected text from the previously focused field', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final controller = TextEditingController(text:'Seleccionado');
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children:[
      DesktopMenus(onWindow: (_) {}), TextField(controller: controller),
    ]))));
    await tester.tap(find.byType(TextField));
    controller.selection = const TextSelection(baseOffset:0, extentOffset:12);
    await tester.pump();
    await tester.tap(find.text('Edición')); await tester.pumpAndSettle();
    await tester.tap(find.text('Copiar')); await tester.pumpAndSettle();
    expect(copied, 'Seleccionado');
  });
}
