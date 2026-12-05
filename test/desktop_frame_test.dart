import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/shell/desktop_frame.dart';

void main() {
  const channel = MethodChannel('zaskia/window');
  testWidgets('native controls require runner confirmation and dispatch window actions', (tester) async {
    final actions = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
        actions.add(call.method);
        return call.method == 'initialize' ? true : null;
      });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: DesktopFrame(child: Scaffold(body: Text('content')))));
    await tester.pumpAndSettle();
    expect(find.text('content'), findsOneWidget);
    await tester.tap(find.byTooltip('Minimizar'));
    await tester.tap(find.byTooltip('Maximizar o restaurar'));
    await tester.tap(find.byTooltip('Cerrar'));
    expect(actions, ['initialize', 'minimize', 'maximize', 'close']);
    expect(tester.takeException(), isNull);
  });
  testWidgets('runner without window support retains native chrome', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (_) async => false);
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: DesktopFrame(child: Scaffold(body: Text('content')))));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cerrar'), findsNothing);
    expect(find.text('content'), findsOneWidget);
  });
}
