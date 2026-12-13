import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../settings/app_settings.dart';

/// Only app-private roots and recognizable managed model subdirectories.
/// Never deletes a user-selected storage directory itself or follows symlinks.
class UninstallPlan {
  UninstallPlan._(this.paths);
  final List<String> paths;
  static Future<UninstallPlan> discover({List<String>? privateRoots,List<String>? modelRoots,List<String>? backupRoots}) async {
    final roots=privateRoots??[
      (await getApplicationSupportDirectory()).path,
      (await getApplicationCacheDirectory()).path,
      if(Platform.isAndroid)(await getTemporaryDirectory()).path,
    ];
    final paths=<String>{};
    for(final root in roots){
      final normalized=p.normalize(p.absolute(root));
      if(normalized==p.rootPrefix(normalized)||normalized==Platform.environment['HOME']) {
        throw StateError('No se puede borrar una carpeta compartida del sistema.');
      }
      final type=await FileSystemEntity.type(normalized,followLinks:false);
      if(type==FileSystemEntityType.link)throw StateError('No se puede borrar a través de un enlace: $normalized');
      if(type!=FileSystemEntityType.notFound)paths.add(await File(normalized).resolveSymbolicLinks());
    }
    final models=modelRoots??{
      AppSettings.instance.get<String>('modelFolder'),
      ...AppSettings.instance.get<List>('modelFolders').cast<String>(),
    }.where((v)=>v.isNotEmpty).toList();
    for(final root in models){
      if(await FileSystemEntity.type(root,followLinks:false)!=FileSystemEntityType.directory)continue;
      final dir=Directory(await Directory(root).resolveSymbolicLinks());
      await for(final entry in dir.list(followLinks:false)){
        if(entry is! Directory)continue;
        final name=p.basename(entry.path);
        if(name=='imports'){
          await for(final child in entry.list(followLinks:false)){
            if(child is Directory&&RegExp(r'^model-[A-Za-z0-9]+$').hasMatch(p.basename(child.path)))paths.add(p.absolute(child.path));
          }
        }else if(RegExp(r'^[\w.-]+--[\w.-]+$').hasMatch(name)){
          await for(final revision in entry.list(followLinks:false)){
            if(revision is Directory&&RegExp(r'^[a-fA-F0-9]{40}$').hasMatch(p.basename(revision.path)))paths.add(p.absolute(revision.path));
          }
        }
      }
    }
    final backups=backupRoots??[AppSettings.instance.get<String>('backupFolder')];
    for(final root in backups.where((v)=>v.isNotEmpty)){
      if(await FileSystemEntity.type(root,followLinks:false)!=FileSystemEntityType.directory)continue;
      final dir=Directory(await Directory(root).resolveSymbolicLinks());
      await for(final entry in dir.list(followLinks:false)){
        if(entry is File&&RegExp(r'^ZASKIA-[0-9]+\.zaskia(?:\.tmp)?$').hasMatch(p.basename(entry.path)))paths.add(p.absolute(entry.path));
        if(entry is Directory&&RegExp(r'^\.zaskia-backup-[A-Za-z0-9]+$').hasMatch(p.basename(entry.path))){
          final contents=await entry.list(followLinks:false).take(2).toList();
          if(contents.isEmpty||contents.length==1&&contents.single is File&&p.basename(contents.single.path)=='archive')paths.add(p.absolute(entry.path));
        }
      }
    }
    final result=paths.where((a)=>!paths.any((b)=>a!=b&&p.isWithin(b,a))).toList()..sort();
    return UninstallPlan._(result);
  }
  Future<void> erase() async {
    for(final path in paths){
      // Reject symlinked ancestors changed since the preview. Recursive delete
      // itself does not traverse symlinks inside a directory.
      var parent=Directory(p.dirname(path));
      while(parent.path!=parent.parent.path){
        if(await FileSystemEntity.type(parent.path,followLinks:false)==FileSystemEntityType.link) {
          throw StateError('La ruta cambió: $path');
        }
        parent=parent.parent;
      }
      final type=await FileSystemEntity.type(path,followLinks:false);
      if(type==FileSystemEntityType.directory){await Directory(path).delete(recursive:true);}
      else if(type==FileSystemEntityType.link){await Link(path).delete();}
      else if(type==FileSystemEntityType.file){await File(path).delete();}
    }
  }
}
class UninstallService {
  static const channel=MethodChannel('com.zaskarstartup.zaskia/uninstall');
  static Future<void> removeLinuxPackage() async {
    final result=await Process.run('/usr/bin/pkexec',['/usr/bin/dpkg','--purge','zaskia']);
    if(result.exitCode!=0)throw StateError('No se desinstaló el paquete. La autorización se canceló o el gestor de paquetes está ocupado. No se borraron los datos.');
  }
  static Future<void> requestAndroidRemoval()=>channel.invokeMethod<void>('uninstall');
}
