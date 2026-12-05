import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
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
  testWidgets('production builder supports hovering controls and opening desktop menus', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async => call.method == 'initialize' ? true : null);
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, null));
    // This matches MaterialApp.builder: chrome is outside the root Navigator.
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => DesktopFrame(child: child!),
      home: const Scaffold(body: Text('content')),
    ));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byTooltip('Maximizar o restaurar')));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    await mouse.moveTo(const Offset(10,300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archivo'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo chat'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await mouse.removePointer();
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
