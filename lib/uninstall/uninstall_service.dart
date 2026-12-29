import 'dart:io';
import 'package:flutter/services.dart';
import '../core/rust_core.dart';
import 'package:path_provider/path_provider.dart';
import '../settings/app_settings.dart';

/// Only app-private roots and recognizable managed model subdirectories.
/// Never deletes a user-selected storage directory itself or follows symlinks.
class UninstallPlan {
  UninstallPlan._(this._plan);
  final Map<String, dynamic> _plan;
  List<String> get paths => (_plan['paths'] as List).cast<String>();
  static Future<dynamic> _call(Map<String, dynamic> request) async {
    try { return await RustCore.call(request); }
    on CoreException catch(error) {
      if (error.code == 'uninstall_shared_root') throw StateError('No se puede borrar una carpeta compartida del sistema.');
      if (error.code == 'uninstall_changed' || error.code == 'uninstall_link') throw StateError('La ruta cambió o contiene un enlace. Vuelve a preparar la limpieza.');
      throw StateError('No se pudo completar la limpieza. Revisa las rutas y sus permisos.');
    }
  }
  static Future<UninstallPlan> discover({List<String>? privateRoots,List<String>? modelRoots,List<String>? backupRoots}) async {
    final roots=privateRoots??[
      (await getApplicationSupportDirectory()).path,
      (await getApplicationCacheDirectory()).path,
      if(Platform.isAndroid)(await getTemporaryDirectory()).path,
    ];
    final models=modelRoots??{
      AppSettings.instance.get<String>('modelFolder'),
      ...AppSettings.instance.get<List>('modelFolders').cast<String>(),
    }.where((v)=>v.isNotEmpty).toList();
    final backups=backupRoots??[AppSettings.instance.get<String>('backupFolder')];
    return UninstallPlan._(Map<String,dynamic>.from(await _call({
      'op':'uninstall.discover','privateRoots':roots,
      'modelRoots':models.where((v)=>v.isNotEmpty).toList(),
      'backupRoots':backups.where((v)=>v.isNotEmpty).toList(),
      'home':Platform.environment['HOME']??Platform.environment['USERPROFILE']??'',
    }) as Map));
  }
  Future<void> erase() async { await _call({'op':'uninstall.erase','plan':_plan}); }
}
class UninstallService {
  static const channel=MethodChannel('com.zaskarstartup.zaskia/uninstall');
  static Future<void> removeLinuxPackage() async {
    final result=await Process.run('/usr/bin/pkexec',['/usr/bin/dpkg','--purge','zaskia']);
    if(result.exitCode!=0)throw StateError('No se desinstaló el paquete. La autorización se canceló o el gestor de paquetes está ocupado. No se borraron los datos.');
  }
  static Future<void> requestAndroidRemoval()=>channel.invokeMethod<void>('uninstall');
}
