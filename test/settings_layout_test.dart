import 'package:zaskia/localization/strings.dart';
import 'package:zaskia/widgets/form_label.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:zaskia/settings/app_settings.dart';
import 'package:zaskia/settings/settings_screen.dart';
import 'package:zaskia/runtime/model_runtime.dart';
import 'package:zaskia/engines/engines_screen.dart';
import 'settings_screen_test.dart' show TestPaths;

void main(){
  Future<void> setup(WidgetTester tester)async{
    final dir=(await tester.runAsync(()=>Directory.systemTemp.createTemp('zaskia-layout')))!;
    final previous=PathProviderPlatform.instance;PathProviderPlatform.instance=TestPaths(dir.path);
    await tester.runAsync(()=>AppSettings.instance.update(AppSettings.defaults));
    addTearDown(()async{await tester.runAsync(()async{
      await AppSettings.instance.update(AppSettings.defaults);PathProviderPlatform.instance=previous;await dir.delete(recursive:true);
    });});
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio=1;
  }
  test('legacy response-language preference is removed on load and restore',(){
    final settings=AppSettings.validate({'language':'fr','responseLanguage':'ja'});
    expect(settings['language'],'fr');expect(settings.containsKey('responseLanguage'),false);
  });
  testWidgets('desktop settings changes categories and exposes only the agreed help menu',(tester)async{
    await setup(tester);tester.view.physicalSize=const Size(1366,768);
    await tester.pumpWidget(MaterialApp(home:SettingsScreen(runtime:ModelRuntime())));await tester.pump();
    expect(find.byKey(const ValueKey('section-Idioma')),findsOneWidget);
    expect(find.text('Idioma de las respuestas'),findsNothing);
    await tester.tap(find.byKey(const ValueKey('settings-nav-Apariencia')));await tester.pump();
    expect(find.byKey(const ValueKey('section-Idioma')),findsNothing);
    expect(find.byKey(const ValueKey('setting-theme')),findsOneWidget);
    await tester.tap(find.byTooltip('Ayuda'));await tester.pumpAndSettle();
    for(final label in ['Centro de ayuda','Solucionar problemas','Notas de la versión','Atajos de teclado','Informar de un error','Acerca de ZASKIA'])expect(find.text(label),findsOneWidget);
    expect(find.text('Enviar una sugerencia'),findsNothing);
    await tester.tap(find.text('Atajos de teclado'));await tester.pumpAndSettle();
    expect(find.byType(AlertDialog),findsOneWidget);expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
  });
  for(final width in [360.0,768.0,1366.0]){
    testWidgets('settings and engine forms fit width $width with enlarged text',(tester)async{
      await setup(tester);tester.view.physicalSize=Size(width,900);
      await tester.runAsync(()=>AppSettings.instance.set('language','fr'));
      Widget app(Widget screen)=>MaterialApp(builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(textScaler:const TextScaler.linear(1.8)),child:child!),home:screen);
      await tester.pumpWidget(app(SettingsScreen(runtime:ModelRuntime())));await tester.pump();
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(app(EnginesScreen(runtime:ModelRuntime())));await tester.pump();
      await tester.scrollUntilVisible(find.text(S.t('Dirección de Ollama')),200,scrollable:find.byType(Scrollable).first);
      final label=find.text(S.t('Dirección de Ollama'));
      final group=find.ancestor(of:label,matching:find.byType(FormLabel));
      final field=find.descendant(of:group,matching:find.byType(TextField));
      expect(tester.getRect(field).top-tester.getRect(label).bottom,greaterThanOrEqualTo(9));
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
