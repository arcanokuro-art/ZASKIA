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
    final plan=RustCore.callSync({'op':'backupService.schedule','settings':s.snapshot,
      'now':DateTime.now().millisecondsSinceEpoch,'working':_working}) as Map;
    if(plan['due']!=true)return;
    try {
      final path=plan['path'] as String;
      await export(path);
      await s.set('lastBackup',DateTime.now().millisecondsSinceEpoch);
    } catch (e) { await DiagnosticLog.record('scheduled-backup',e); }
  }
  static Never _failure(CoreException error,{bool exporting=false}) {
    final code=error.code;
    if(code=='backup-working')throw StateError('Hay un respaldo en curso.');
    if(code=='backup-rollback-failed')throw StateError('No se pudo revertir completamente el respaldo.');
    if(code=='backup-unreadable-projects')throw const FormatException('Hay conversaciones que no se pudieron leer; el respaldo se conserva sin cambios.');
    if(exporting)throw StateError(switch(code){
      'backup-attachment-limit'=>'El respaldo supera el límite de 32 MB de adjuntos.',
      'backup-size-limit'=>'El respaldo supera 64 MB.',
      'backup-file-count'=>'El respaldo supera el límite de 20 000 referencias o archivos.',
      _=>'No se pudo crear el respaldo; se conservó el archivo anterior.',
    });
    throw FormatException(switch(code){
      'backup-format'=>'Formato de respaldo desconocido.',
      'backup-size-limit'=>'Respaldo demasiado grande.',
      'backup-file-count'=>'El respaldo supera el límite de 20 000 referencias o archivos.',
      _=>'No se pudo restaurar el respaldo: $code',
    });
  }
  static Future<void> export(String path,{ProjectStore? projectStore,AssistantStore? assistantStore,Directory? agentDirectory}) async {
    if(_working)throw StateError('Hay un respaldo en curso.');
    _working=true;
    try {
      await (projectStore??ProjectStore()).withNativeStorage((projectsRoot) async {
        await (assistantStore??AssistantStore()).withNativeStorage((assistantsPath) async {
          await RustCore.call({'op':'backupService.export','path':path,
            'projectsRoot':projectsRoot,'assistantsPath':assistantsPath,
            'agentRoot':(await AgentArchive.directory(agentDirectory)).path,
            'currentSettings':AppSettings.instance.snapshot});
        });
      });
    } on CoreException catch(error){_failure(error,exporting:true);}
    finally{_working=false;}
  }
  static Future<int> restore(String path,{bool settings=false,bool assistants=false,bool agent=false,
    Directory? agentDirectory,ProjectStore? projectStore,AssistantStore? assistantStore,Directory? temporaryDirectory}) async {
    if(_working)throw StateError('Hay un respaldo en curso.');
    _working=true;
    try {
      final temporary=(temporaryDirectory??await getTemporaryDirectory()).path;
      final agentRoot=agent?(await AgentArchive.directory(agentDirectory)).path:null;
      return await (projectStore??ProjectStore()).withNativeStorage((projectsRoot) async {
        Future<int> perform(String? assistantsPath) async {
          Future<int> native(String? settingsPath,Map<String,dynamic> snapshot,int? generation) async {
            final result=await RustCore.call({'op':'backupService.restore','path':path,
              'projectsRoot':projectsRoot,'temporaryRoot':temporary,'agentRoot':agentRoot,
              'assistantsPath':assistantsPath,'settingsPath':settingsPath,
              'settings':settings,'assistants':assistants,'agent':agent,'currentSettings':snapshot}) as Map;
            if(result['settings'] is Map && generation!=null) {
              AppSettings.instance.adoptRestored(Map<String,dynamic>.from(result['settings'] as Map),generation);
            }
            return (result['created'] as num).toInt();
          }
          if(settings)return AppSettings.instance.withNativeStorage(native);
          return native(null,AppSettings.instance.snapshot,null);
        }
        if(assistants)return (assistantStore??AssistantStore()).withNativeStorage(perform);
        return perform(null);
      });
    } on CoreException catch(error){_failure(error);}
    finally{_working=false;}
  }
}
