import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/core/rust_core.dart';
import 'package:zaskia/settings/app_settings.dart';

void main() {
  test('later UI edits win over a native restore already in flight', () async {
    final root=await Directory.systemTemp.createTemp('zaskia-settings-native-');
    addTearDown(()=>root.delete(recursive:true));
    final settings=AppSettings(file:File('${root.path}/settings.json'));
    addTearDown(settings.dispose);
    await settings.set('theme','light');
    final entered=Completer<void>(),release=Completer<void>();
    final restore=settings.withNativeStorage((path,snapshot,generation) async {
      entered.complete();await release.future;
      final imported=AppSettings.validate({...snapshot,'theme':'dark'});
      await RustCore.call({'op':'settings.save','path':path,'settings':imported});
      settings.adoptRestored(imported,generation);
    });
    await entered.future;
    final edit=settings.set('language','fr');
    release.complete();await restore;await edit;
    expect(settings.get<String>('language'),'fr');
    expect(settings.get<String>('theme'),'light');
    final saved=await RustCore.call({'op':'settings.read','path':'${root.path}/settings.json'}) as Map;
    expect(saved['settings']['language'],'fr');expect(saved['settings']['theme'],'light');
  });
  test('failed native storage action releases queued settings writes', () async {
    final root=await Directory.systemTemp.createTemp('zaskia-settings-failed-');
    addTearDown(()=>root.delete(recursive:true));
    final settings=AppSettings(file:File('${root.path}/settings.json'));
    addTearDown(settings.dispose);
    await expectLater(settings.withNativeStorage<void>((path,snapshot,generation) async {
      throw const CoreException('fixture-restore-failure');
    }),throwsA(isA<CoreException>()));
    await settings.set('theme','dark');
    final saved=await RustCore.call({'op':'settings.read','path':'${root.path}/settings.json'}) as Map;
    expect(saved['settings']['theme'],'dark');
  });
}
