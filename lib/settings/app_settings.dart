import 'dart:convert';
import '../core/rust_core.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../hardware/hardware_snapshot.dart';
import '../hardware/hardware_advisor.dart';

class AppSettings extends ChangeNotifier {
  AppSettings({this.file});
  static final instance = AppSettings();
  final File? file;
  static final defaults = Map<String,dynamic>.from(RustCore.callSync({'op':'settings.defaults'}) as Map);
  Map<String, dynamic> _data = Map.of(defaults);
  Future<void> _writes = Future.value();
  int _generation=0;
  String? error;
  bool freshInstall=false;
  T get<T>(String key) => _data[key] as T;
  Map<String, dynamic> get snapshot => jsonDecode(jsonEncode(_data)) as Map<String, dynamic>;
  Future<File> _file() async => file ?? File('${(await getApplicationSupportDirectory()).path}/settings.json');
  Future<void> load() async {
    try {
      final data=await RustCore.call({'op':'settings.read','path':(await _file()).path}) as Map;
      freshInstall=data['exists']!=true;
      _data=Map<String,dynamic>.from(data['settings'] as Map);
      _generation++;
    } catch (_) { error = 'No se pudo leer la configuración.'; }
    notifyListeners();
  }
  Future<void> initializeHardwareDefaults({HardwareSnapshot? hardware})async {
    if(!freshInstall)return;
    final snapshot=hardware??await HardwareProbe.read();
    await update(HardwareAdvisor.recommend(snapshot).settings);
    freshInstall=false;
  }
  static Map<String, dynamic> validate(Map<String, dynamic> input) {
    return Map<String,dynamic>.from(RustCore.callSync({'op':'settings.validate','settings':input}) as Map);
  }
  Future<void> set(String key, dynamic value) => update({key:value});
  Future<void> update(Map<String, dynamic> changes) {
    final next = validate({..._data, ...changes});
    final operation = _writes.then((_) async {
      await RustCore.call({'op':'settings.save','path':(await _file()).path,'settings':next});
    });
    _writes = operation.then<void>((_) {}, onError:(Object e, StackTrace s) {});
    _data = next;
    _generation++;
    notifyListeners();
    return operation;
  }
  Future<T> withNativeStorage<T>(Future<T> Function(String path,Map<String,dynamic> snapshot,int generation) action) {
    final operation=_writes.then((_)async=>action((await _file()).path,snapshot,_generation));
    _writes=operation.then<void>((_){},onError:(Object error,StackTrace stack){});
    return operation;
  }
  /// Native restore already persisted this snapshot. Later UI edits win.
  void adoptRestored(Map<String,dynamic> restored,int generation) {
    if(_generation!=generation)return;
    _data=validate(restored);_generation++;notifyListeners();
  }
  Future<void> reset(Iterable<String> keys) => update({for (final k in keys) k:defaults[k]});
  Future<void> profile(String id) => update(Map<String,dynamic>.from(RustCore.callSync({'op':'settings.profile','id':id}) as Map));
  ThemeMode get themeMode => switch(get<String>('theme')) {'light'=>ThemeMode.light,'dark'=>ThemeMode.dark,_=>ThemeMode.system};
}
