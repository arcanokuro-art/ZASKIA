import 'dart:async';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../settings/app_settings.dart';
import '../assistants/assistant_store.dart';
import '../workspace/project_store.dart';
import '../diagnostics/diagnostic_log.dart';
import 'agent_archive.dart';
import '../core/rust_core.dart';

class BackupService {
  static const limit = 64 * 1024 * 1024;
  static bool _working = false;
  static Timer? _timer;
  static Future<void> stop() async {
    _timer?.cancel(); _timer=null;
    while(_working){await Future<void>.delayed(const Duration(milliseconds:100));}
  }
  static void start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes:1), (_) => scheduled());
    unawaited(scheduled());
  }
  static Future<void> scheduled() async {
    final s = AppSettings.instance;
    final hours = s.get<int>('backupHours');
    final folder = s.get<String>('backupFolder');
    if (_working || hours == 0 || folder.isEmpty || DateTime.now().millisecondsSinceEpoch-s.get<int>('lastBackup')<hours*3600000) return;
    try {
      final path = '$folder/ZASKIA-${DateTime.now().millisecondsSinceEpoch}.zaskia';
      await export(path);
      await s.set('lastBackup',DateTime.now().millisecondsSinceEpoch);
    } catch (e) { await DiagnosticLog.record('scheduled-backup',e); }
  }
  static Future<void> export(String path, {ProjectStore? projectStore, AssistantStore? assistantStore, Directory? agentDirectory}) async {
    if (_working) throw StateError('Hay un respaldo en curso.');
    _working = true;
    try {
      final projects = await (projectStore ?? ProjectStore()).list(strict:true);
      final profiles=await (assistantStore??AssistantStore()).list();
      final agent=await AgentArchive.export(await AgentArchive.directory(agentDirectory));
      try{
        await RustCore.call({'op':'backups.export','path':path,'payload':{
          'format':'ZASKIA-3','agent':agent,'settings':AppSettings.instance.snapshot,
          'assistants':profiles.map((p)=>p.toJson()).toList(),
          'projects':[for(final p in projects){'id':p.id,'name':p.name,'data':p.data,'options':p.options}]}});
      }on CoreException catch(error){
        throw StateError(switch(error.code){
          'backup-attachment-limit'=>'El respaldo supera el límite de 32 MB de adjuntos.',
          'backup-size-limit'=>'El respaldo supera 64 MB.',
          'backup-file-count'=>'El respaldo supera el límite de 20 000 referencias o archivos.',
          _=>'No se pudo crear el respaldo; se conservó el archivo anterior.',
        });
      }
    } finally { _working = false; }
  }
  static Future<int> restore(String path, {bool settings = false, bool assistants = false, bool agent = false, Directory? agentDirectory, ProjectStore? projectStore, AssistantStore? assistantStore, Directory? temporaryDirectory}) async {
    if (_working) throw StateError('Hay un respaldo en curso.');
    _working = true;
    final created = <String>[];
    final store = projectStore ?? ProjectStore();
    Directory? scratch;
    AgentRestore? agentRestore;
    final projectIds=<String,String>{'standalone':'standalone'};
    var attemptedSettings=false;
    final previousSettings=AppSettings.instance.snapshot;
    try {
      scratch=await (temporaryDirectory ?? await getTemporaryDirectory()).createTemp('zaskia-restore-');
      late Map<String,dynamic> payload;
      try{
        payload=Map<String,dynamic>.from(await RustCore.call({
          'op':'backups.unpack','path':path,'directory':scratch.path}) as Map);
      }on CoreException catch(error){
        throw FormatException(switch(error.code){
          'backup-format'=>'Formato de respaldo desconocido.',
          'backup-size-limit'=>'Respaldo demasiado grande.',
          'backup-file-count'=>'El respaldo supera el límite de 20 000 referencias o archivos.',
          _=>'No se pudo leer o validar el respaldo.',
        });
      }
      final profiles=payload['format']!='ZASKIA-1'
        ? AssistantStore.fromArchive(payload['assistants'])
        : <AssistantProfile>[];
      final agentData=payload['format']=='ZASKIA-3' ? await AgentArchive.validate(payload['agent']) : null;
      final projects = (payload['projects'] as List).cast<Map<String,dynamic>>();
      if (projects.length>1000) throw const FormatException('Demasiadas conversaciones.');
      final files=Map<String,String>.from(payload['files'] as Map);
      for (final entry in projects) {
        final p=await store.restoreArchive(entry,files);
        created.add(p.id);
        if(payload['format']=='ZASKIA-3') {
          final oldId=entry['id'];
          if(oldId is! String || oldId=='standalone' || projectIds.containsKey(oldId))throw const FormatException('Identificador de conversación no válido.');
          projectIds[oldId]=p.id;
        }
      }
      if(settings) {
        final saved = AppSettings.validate(Map<String,dynamic>.from(payload['settings'] as Map));
        // Device paths and schedules must be explicitly chosen on the destination.
        for(final key in ['modelFolder','modelFolders','backupFolder','backupHours','lastProject','lastBackup']) { saved.remove(key); }
        attemptedSettings=true;
        await AppSettings.instance.update(saved);
      }
      if(agent&&agentData!=null)agentRestore=await AgentArchive.restore(
        await AgentArchive.directory(agentDirectory),agentData,projectIds);
      if(assistants&&profiles.isNotEmpty)await (assistantStore??AssistantStore()).merge(profiles);
      return created.length;
    } catch (_) {
      Object? rollbackError;
      if(agentRestore!=null) {try{await agentRestore.rollback();}catch(e){rollbackError=e;}}
      for(final id in created) {try{await store.remove(id);}catch(e){rollbackError=e;}}
      if(attemptedSettings) {try{await AppSettings.instance.update(previousSettings);}catch(e){rollbackError=e;}}
      if(rollbackError!=null)throw StateError('No se pudo revertir completamente el respaldo: $rollbackError');
      rethrow;
    } finally {
      try {if(scratch!=null)await scratch.delete(recursive:true);}
      finally {_working=false;}
    }
  }
}
