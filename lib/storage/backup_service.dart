import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import '../settings/app_settings.dart';
import '../assistants/assistant_store.dart';
import '../workspace/project_store.dart';
import '../diagnostics/diagnostic_log.dart';
import 'agent_archive.dart';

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
      final attachments = <String,String>{};
      var bytes = 0;
      for (final p in projects) {
        final data = p.data;
        final lists = <List>[data['attachments'] as List? ?? [],data['references'] as List? ?? [],
          for (final m in data['messages'] as List? ?? []) (m as Map)['attachments'] as List? ?? [],
          for (final b in data['branches'] as List? ?? [])
            for(final m in (b as Map)['messages'] as List? ?? []) (m as Map)['attachments'] as List? ?? []];
        for (final list in lists) {
          for (final item in list) {
            final original = (item as Map)['path'] as String?;
            if (original == null || attachments.containsKey(original)) continue;
            final file = File(original);
            if (!await file.exists()) continue;
            if (await file.length()>limit~/2-bytes) throw StateError('El respaldo supera el límite de 32 MB de adjuntos.');
            final content=BytesBuilder(copy:false);
            await for(final chunk in file.openRead()){
              bytes+=chunk.length;
              if(bytes>limit~/2)throw StateError('El respaldo supera el límite de 32 MB de adjuntos.');
              content.add(chunk);
            }
            attachments[original] = base64Encode(content.takeBytes());
          }
        }
      }
      final encoded = utf8.encode(jsonEncode({'format':'ZASKIA-3','agent':agent,'settings':AppSettings.instance.snapshot,'assistants':profiles.map((p)=>p.toJson()).toList(),
        'projects':[for(final p in projects) {'id':p.id,'name':p.name,'data':p.data,'options':p.options}], 'files':attachments}));
      if (encoded.length>limit) throw StateError('El respaldo supera 64 MB.');
      final target = File(path);
      final temporary=await target.parent.createTemp('.zaskia-backup-');
      try {
        final tmp=File('${temporary.path}/archive');
        await tmp.writeAsBytes(gzip.encode(encoded),flush:true);
        await tmp.rename(target.path);
      } finally {await temporary.delete(recursive:true);}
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
      final source = File(path);
      if (await source.length()>limit) throw const FormatException('Respaldo demasiado grande.');
      final bytes = BytesBuilder(copy:false);
      await for (final chunk in gzip.decoder.bind(source.openRead())) {
        if (bytes.length+chunk.length>limit) throw const FormatException('Respaldo demasiado grande.');
        bytes.add(chunk);
      }
      final payload = jsonDecode(utf8.decode(bytes.takeBytes())) as Map<String,dynamic>;
      if (!['ZASKIA-1','ZASKIA-2','ZASKIA-3'].contains(payload['format'])) throw const FormatException('Formato de respaldo desconocido.');
      final profiles=payload['format']!='ZASKIA-1'
        ? AssistantStore.fromArchive(payload['assistants'])
        : <AssistantProfile>[];
      final agentData=payload['format']=='ZASKIA-3' ? await AgentArchive.validate(payload['agent']) : null;
      final projects = (payload['projects'] as List).cast<Map<String,dynamic>>();
      if (projects.length>1000) throw const FormatException('Demasiadas conversaciones.');
      final files = (payload['files'] as Map<String,dynamic>).map((k,v)=>MapEntry(k,base64Decode(v as String)));
      scratch = await (temporaryDirectory ?? await getTemporaryDirectory()).createTemp('zaskia-restore-');
      for (final entry in projects) {
        if(entry['name'] is! String || entry['data'] is! Map)throw const FormatException('Invalid conversation');
        final p = await store.create(entry['name'] as String);
        created.add(p.id);
        if(payload['format']=='ZASKIA-3') {
          final oldId=entry['id'];
          if(oldId is! String || oldId=='standalone' || projectIds.containsKey(oldId))throw const FormatException('Identificador de conversación no válido.');
          projectIds[oldId]=p.id;
        }
        final paths = <String,String>{};
        final data = Map<String,dynamic>.from(entry['data'] as Map);
        Future<List<dynamic>> restoreItems(dynamic value) async {
          final list = <dynamic>[];
          for(final raw in value as List? ?? []) {
            final item = Map<String,dynamic>.from(raw as Map);
            if(item['name'] is! String || item['path'] is! String || item['image'] is! bool)throw const FormatException('Invalid attachment');
            final old = item['path'] as String;
            final content = files[old];
            if(content==null) continue;
            if(!paths.containsKey(old)) {
              final f = File('${scratch!.path}/content');
              await f.writeAsBytes(content);
              paths[old] = await store.copyAttachment(p.id,f.path);
            }
            item['path']=paths[old]; list.add(item);
          }
          return list;
        }
        data['attachments']=await restoreItems(data['attachments']);
        data['references']=await restoreItems(data['references']);
        for(final message in data['messages'] as List? ?? []) {
          (message as Map)['attachments']=await restoreItems(message['attachments']);
        }
        for(final branch in data['branches'] as List? ?? []) {
          for(final message in (branch as Map)['messages'] as List? ?? []) {
            (message as Map)['attachments']=await restoreItems(message['attachments']);
          }
        }
        await store.save(Project(p.id,p.name,DateTime.now().millisecondsSinceEpoch,data,
          options:{for(final o in Map<String,dynamic>.from(entry['options'] as Map? ?? {}).entries)
            if((['pinned','archived','locked'].contains(o.key)&&o.value is bool)||(o.key=='folder'&&o.value is String))o.key:o.value}));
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
