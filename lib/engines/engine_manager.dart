import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../settings/app_settings.dart';
import '../core/rust_core.dart';
import '../hardware/hardware_snapshot.dart';
import '../storage/resumable_transfer.dart';
import '../media/engine_http.dart';

enum EngineKind { ollama, comfy }
class EngineRelease {
  const EngineRelease(this.kind,this.version,this.revision,{this.url,this.sha256,this.bytes});
  final EngineKind kind;
  final String version,revision;
  final String? url,sha256;
  final int? bytes;
}
typedef CommandRun = Future<void> Function(String executable,List<String> arguments,String cwd);

/// Installs in user-owned directories. Switching one JSON pointer publishes an
/// installation; the old environment remains usable if a later install fails.
class EngineManager extends ChangeNotifier {
  EngineManager({this.directory,this.commandRunner,this.supported}) ;
  static final instance=EngineManager();
  final Directory? directory;
  final CommandRun? commandRunner;
  final bool? supported;
  bool get canManage=>supported??(Platform.isLinux&&HardwareProbe.supportsNativeRuntime());
  bool busy=false,cancelled=false;
  String status='',log='';
  String? _command;
  bool _disposed=false;
  ResumableTransfer? _transfer;
  final _running=<EngineKind,String>{};
  final _addresses=<EngineKind,String>{};
  final _clients=<EngineHttp>{};
  bool running(EngineKind kind)=>_running.containsKey(kind);
  String address(EngineKind kind)=>_addresses[kind]??(kind==EngineKind.ollama?'http://127.0.0.1:11434':'http://127.0.0.1:8188');
  Future<String> _rootPath() async=>directory?.path??'${(await getApplicationSupportDirectory()).path}/engines';
  Future<dynamic> _storage(String operation,EngineKind? kind,[Map<String,dynamic> fields=const {}]) async {
    try{return await RustCore.call({'op':'engineStorage.$operation','path':await _rootPath(),
      if(kind!=null)'kind':kind.name,...fields});}
    on CoreException catch(error){
      if(['engine_pointer','engine_revision','engine_build'].contains(error.code))throw const FormatException('Instalación no válida.');
      if(error.code=='engine_missing')throw StateError('Primero instala el motor.');
      if(error.code=='engine_no_previous')throw StateError('No hay una versión anterior.');
      if(error.code=='engine_build_missing')throw StateError('La versión anterior ya no existe.');
      if(error.code=='engine_changed')throw StateError('La instalación cambió durante la operación. Reintenta.');
      throw FileSystemException('No se pudo actualizar la instalación.',await _rootPath());
    }
  }
  Future<Directory> root() async=>Directory(await _storage('root',null) as String);
  Future<Map<String,dynamic>?> installation(EngineKind kind) async {
    final data=await _storage('read',kind);
    return data==null?null:Map<String,dynamic>.from(data as Map);
  }
  Future<void> _publish(EngineKind kind,Map<String,dynamic> data) async {
    await _storage('publish',kind,{'data':data});
  }
  Future<Map<String,dynamic>> _github(String path) async {
    if(!AppSettings.instance.get<bool>('allowNetwork'))throw StateError('Acceso a red desactivado.');
    final client=EngineHttp('https://api.github.com');_clients.add(client);
    try{return Map<String,dynamic>.from(await client.json('GET',path) as Map);}
    finally{client.close();_clients.remove(client);}
  }
  Future<EngineRelease> latest(EngineKind kind)async{
    final repo=kind==EngineKind.ollama?'ollama/ollama':'Comfy-Org/ComfyUI';
    final release=await _github('/repos/$repo/releases/latest');
    try {
      var data=RustCore.callSync({'op':'engineRelease.inspect','kind':kind.name,'release':release}) as Map;
      if(data['commitPath'] is String) {
        final commit=await _github(data['commitPath'] as String);
        data=RustCore.callSync({'op':'engineRelease.inspect','kind':kind.name,'release':release,'commit':commit}) as Map;
      }
      return EngineRelease(kind,data['version'] as String,data['revision'] as String,
        url:data['url'] as String?,sha256:data['sha256'] as String?,bytes:(data['bytes'] as num?)?.toInt());
    } on CoreException catch(_){throw const FormatException('Versión, origen o verificación del motor no válidos.');}
  }
  void _changed(){if(!_disposed)super.notifyListeners();}
  void _update(String value){status=value;_changed();}
  void _append(String value){log+=value;if(log.length>12000)log=log.substring(log.length-12000);_changed();}
  String get _launcher=>'${File(Platform.resolvedExecutable).parent.path}/zaskia-managed-engine';
  Future<void> _drain(String id) async {
    try {
      RustCore.callSync({'op':'engineProcess.cancel','id':id});
      while((RustCore.callSync({'op':'engineProcess.poll','id':id}) as Map)['done']!=true) {
        await Future<void>.delayed(const Duration(milliseconds:20));
      }
    } on CoreException catch(error) {if(error.code!='engine_process_state')rethrow;}
  }
  Future<Map> _commandRequest(String executable,List<String> args,String cwd,{bool validateTar=false,int timeoutSeconds=1800}) async {
    if(cancelled)throw StateError('Operación cancelada.');
    if(commandRunner!=null){await commandRunner!(executable,args,cwd);return {'exitCode':0};}
    String? id;var done=false;final priorLog=log;var lastLog='';
    try {
      final started=await RustCore.call({'op':'engineProcess.start','executable':executable,
        'arguments':args,'cwd':cwd,'launcher':_launcher,'cacheRoot':(await root()).path,
        'allowNetwork':AppSettings.instance.get<bool>('allowNetwork'),
        'timeoutSeconds':timeoutSeconds,'validateTar':validateTar}) as Map;
      id=started['id'] as String;_command=id;
      if(cancelled)RustCore.callSync({'op':'engineProcess.cancel','id':id});
      while(!done) {
        final state=RustCore.callSync({'op':'engineProcess.poll','id':id}) as Map;
        done=state['done']==true;
        final output=state['log'] as String;
        if(output!=lastLog){lastLog=output;log=priorLog;_append(output);}
        if(state['error'] is String)throw CoreException(state['error'] as String);
        if(done){if(cancelled)throw StateError('Operación cancelada.');
          if(state['exitCode']!=0)throw StateError('No se completó la instalación. Revisa el registro y los requisitos.');
          return state;
        }
        await Future<void>.delayed(const Duration(milliseconds:50));
      }
      throw const CoreException('engine_process_state');
    } on CoreException catch(error) {
      if(error.code=='engine_launcher_missing')throw StateError('Reinstala el paquete Debian para administrar procesos.');
      if(error.code=='engine_requirement')throw StateError('Falta un requisito: git, python3-venv o zstd.');
      if(error.code.startsWith('engine_archive'))throw const FormatException('Entrada de archivo no admitida.');
      throw StateError(cancelled?'Operación cancelada.':'No se completó la instalación. Revisa el registro y los requisitos.');
    } finally {
      if(id!=null){if(!done)await _drain(id);RustCore.callSync({'op':'engineProcess.release','id':id});if(_command==id)_command=null;}
    }
  }
  Future<void> _run(String executable,List<String> args,String cwd) async {await _commandRequest(executable,args,cwd);}
  Future<void> install(EngineRelease release)async{
    if(!canManage)throw UnsupportedError('La instalación administrada está disponible en Linux.');
    if(!AppSettings.instance.get<bool>('allowNetwork'))throw StateError('Acceso a red desactivado.');
    if(busy||running(release.kind))throw StateError('Detén el motor y espera la operación actual.');
    busy=true;cancelled=false;log='';Directory? build;
    try{
      final previous=await installation(release.kind);
      build=Directory(await _storage('createBuild',release.kind) as String);
      if(release.kind==EngineKind.comfy){
        final steps=await _storage('comfyPlan',release.kind,{'build':build.path,'revision':release.revision}) as List;
        for(final raw in steps) {
          final step=raw as Map;
          if(step['status'] is String)_update(step['status'] as String);
          await _run(step['executable'] as String,(step['arguments'] as List).cast<String>(),step['cwd'] as String);
        }
      }else{
        if(release.url==null||release.sha256==null)throw const FormatException('Falta el archivo verificado del motor.');
        _update('Descargando motor verificado');final archive=File('${build.path}/engine.tar.zst');
        _transfer=ResumableTransfer();await _transfer!.fetch(Uri.parse(release.url!),archive,expectedSize:release.bytes,sha:release.sha256,progress:(n,total){_update('${(n/1048576).toStringAsFixed(0)} MiB / ${total==null?'—':(total/1048576).toStringAsFixed(0)} MiB');});
        if(commandRunner==null){
          await _commandRequest('tar',['--zstd','-tvf',archive.path],build.path,validateTar:true,timeoutSeconds:120);
        }
        await _run('tar',['--zstd','--extract','--file',archive.path,'--directory',build.path,'--no-same-owner','--no-same-permissions'],build.path);
        await _run('${build.path}/bin/ollama',['--version'],build.path);await _storage('removeArchive',release.kind,{'build':build.path});
      }
      if(cancelled)throw StateError('Operación cancelada.');
      final active={'directory':build.uri.pathSegments.where((s)=>s.isNotEmpty).last,'version':release.version,'revision':release.revision};
      await _publish(release.kind,{'active':active,if(previous!=null)'previous':previous['active']});build=null;
      _update('Instalación lista');
    }catch(_){_update(cancelled?'Operación cancelada.':'No se completó la instalación. Revisa el registro y los requisitos.');rethrow;}
    finally{_transfer=null;busy=false;if(build!=null)await _storage('discardBuild',release.kind,{'build':build.path});_changed();}
  }
  Future<String> importComponent(EngineKind kind,String component,String source) async=>
    await _storage('importComponent',kind,{'component':component,'source':source}) as String;
  Future<void> rollback(EngineKind kind)async{
    if(busy||running(kind))throw StateError('Detén el motor y espera la operación actual.');
    await _storage('rollback',kind);_update('Versión anterior recuperada');
  }
  Future<void> _watch(EngineKind kind,String id) async {
    try {
      while(_running[kind]==id) {
        final state=RustCore.callSync({'op':'engineProcess.poll','id':id}) as Map;
        if(state['done']==true){_running.remove(kind);RustCore.callSync({'op':'engineProcess.release','id':id});_update('Motor detenido');return;}
        await Future<void>.delayed(const Duration(milliseconds:200));
      }
    } on CoreException catch(_) {if(_running[kind]==id){_running.remove(kind);_update('Motor detenido');}}
  }
  Future<void> start(EngineKind kind) async {
    if(_disposed)throw StateError('El gestor de motores se cerró.');
    if(!AppSettings.instance.get<bool>('allowNetwork'))throw StateError('Acceso a red desactivado.');
    if(!canManage||busy||running(kind))throw StateError('El motor no está disponible para iniciar.');
    final plan=await _storage('startPlan',kind) as Map;
    final started=await RustCore.call({'op':'engineProcess.start','executable':plan['executable'],
      'arguments':plan['arguments'],'cwd':plan['cwd'],'launcher':_launcher,
      'cacheRoot':(await root()).path,'environment':plan['environment'],'server':true,'engineKind':kind.name,
      'timeoutSeconds':0,'allowNetwork':AppSettings.instance.get<bool>('allowNetwork')}) as Map;
    final id=started['id'] as String;final address=plan['address'] as String;
    if(_disposed){await _drain(id);RustCore.callSync({'op':'engineProcess.release','id':id});throw StateError('El gestor de motores se cerró.');}
    _running[kind]=id;_addresses[kind]=address;unawaited(_watch(kind,id));
    try {
      final deadline=DateTime.now().add(const Duration(minutes:3));
      while(DateTime.now().isBefore(deadline)) {
        if(_running[kind]!=id)throw StateError('El motor no pudo iniciar. Revisa su instalación.');
        final http=EngineHttp(address,allowed:AppSettings.instance.get<bool>('allowNetwork'));
        try {await http.json('GET',plan['readyPath'] as String).timeout(const Duration(seconds:3));_update('Motor listo');return;}
        catch(_){await Future<void>.delayed(const Duration(milliseconds:500));}finally{http.close();}
      }
      throw TimeoutException('El motor no inició a tiempo.');
    } catch(_) {await stop(kind);rethrow;}
  }
  Future<void> stop(EngineKind kind) async {
    final id=_running.remove(kind);
    if(id!=null){await _drain(id);try{RustCore.callSync({'op':'engineProcess.release','id':id});}on CoreException catch(_){}}
    _update('Motor detenido');
  }
  Future<void> cancelInstall() async {
    cancelled=true;_transfer?.stop();for(final client in _clients){client.close();}
    final id=_command;if(id!=null)await _drain(id);
  }
  Future<void> stopAll() async {await cancelInstall();for(final kind in _running.keys.toList()){await stop(kind);}}
  @override void dispose(){_disposed=true;unawaited(stopAll().catchError((Object _){}));super.dispose();}
}
