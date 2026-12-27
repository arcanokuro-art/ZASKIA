import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../settings/app_settings.dart';
import '../core/rust_core.dart';
import 'model_storage.dart';
import 'resumable_transfer.dart';

class ModelDownload {
  ModelDownload(this.repo, this.revision, this.metadata);
  final String repo, revision;
  final Map<String,dynamic> metadata;
  String get name => metadata['rfilename'] as String;
  String get id => '$repo/$revision/$name';
  String status = 'En cola', error = '', destination = '';
  double? progress;
  int received = 0;
  int? total;
  double bytesPerSecond = 0;
  bool cancelled = false, finished = false, running = false, paused = false;
  ResumableTransfer? transfer;
  Map<String,dynamic> toJson() => {'repo':repo,'revision':revision,'metadata':metadata,
    'destination':destination,'finished':finished,'status':status,'error':error,'received':received,'total':total};
}
class DownloadManager extends ChangeNotifier {
  DownloadManager({this.stateFile, AppSettings? settings, this.root}) : settings = settings ?? AppSettings.instance {
    this.settings.addListener(_pump);
  }
  static final instance = DownloadManager();
  final AppSettings settings;
  final File? stateFile;
  final Directory? root;
  final tasks = <ModelDownload>[];
  bool _ready = false, _disposed = false;
  int _pauseVersion = 0;
  Future<void>? _initializing;
  bool _readIncomplete=false, _writeFailed=false;
  String? get persistenceError => _writeFailed ? 'No se pudo guardar el estado de descargas.' :
      _readIncomplete ? 'No se pudieron recuperar algunas descargas.' : null;
  void _notify() { if (!_disposed) notifyListeners(); }
  void _saveSoon() {
    unawaited(_persist().catchError((Object _) {
      _writeFailed=true; _notify();
    }));
  }
  Future<void> _writes = Future.value();
  int get activeCount => tasks.where((t)=>t.running).length;
  bool get busy => tasks.any((t)=>!t.finished);
  Future<File> _state() async => stateFile ?? File('${(await getApplicationSupportDirectory()).path}/downloads.json');
  Future<void> initialize() => _initializing ??= _load();
  Future<void> _load() async {
    try {
      final f = await _state();
      final saved=await RustCore.call({'op':'downloads.read','path':f.path}) as Map;
      for (final raw in saved['items'] as List) {
        final t = ModelDownload(raw['repo'] as String, raw['revision'] as String, Map<String,dynamic>.from(raw['metadata'] as Map));
        _validate(t);
        t.destination = raw['destination'] as String? ?? '';
        t.finished = raw['finished'] == true;
        t.status = t.finished ? raw['status'] as String : 'Pausada';
        t.error = raw['error'] as String? ?? '';
        t.paused = !t.finished;
        t.received=(raw['received'] as num? ?? 0).toInt();t.total=(raw['total'] as num?)?.toInt();
        if (t.destination.isNotEmpty && await File('${t.destination}.part').exists()) t.received = await File('${t.destination}.part').length();
        if(t.total!=null&&t.total!>0)t.progress=(t.received/t.total!).clamp(0.0,1.0).toDouble();
        tasks.add(t);
      }
      if((saved['unreadable'] as List).isNotEmpty)_readIncomplete=true;
    } catch (_) { _readIncomplete=true; }
    _ready=true; _notify();
  }
  static void _validate(ModelDownload t) {
    try { RustCore.callSync({'op':'downloads.validate','download':t.toJson()}); }
    on CoreException catch (_) { throw const FormatException('Ruta o metadatos de descarga no válidos.'); }
  }

  Future<void> _persist() {
    final data = jsonDecode(jsonEncode(tasks.map((t)=>t.toJson()).toList()));
    final operation = _writes.then((_) async {
      try {
        await RustCore.call({'op':'downloads.save','path':(await _state()).path,'items':data});
        final changed=_writeFailed;_writeFailed=false;if(changed)_notify();
      } catch (_) { _writeFailed=true;_notify();rethrow; }
    });
    _writes = operation.catchError((Object _) {}); return operation;
  }
  Future<void> enqueue(String repo, String revision, Map<String,dynamic> metadata) async {
    final pauseVersion=_pauseVersion;
    await initialize();
    final task = ModelDownload(repo,revision,metadata); _validate(task);
    if (tasks.any((t)=>t.id==task.id && !t.finished)) return;
    final folder = root ?? await ModelStorage.root();
    task.destination = '${folder.path}/${repo.replaceAll('/','--')}/$revision/${task.name}';
    task.paused=true;
    tasks.add(task);
    try { await _persist(); } catch (_) { tasks.remove(task); rethrow; }
    task.paused=_disposed || pauseVersion!=_pauseVersion;
    if(task.paused)task.status='Pausada';
    _notify(); _pump();
  }
  void pause(ModelDownload t) { if(t.finished)return; t.paused=true; t.status='Pausada'; t.transfer?.stop(); _saveSoon(); _notify(); }
  void pauseAll() {
    _pauseVersion++;
    var changed=false;
    for(final t in tasks.where((t)=>!t.finished)) {
      if(!t.paused || t.status!='Pausada')changed=true;
      t.paused=true; t.status='Pausada'; t.transfer?.stop();
    }
    if(changed){_saveSoon();_notify();}
  }
  void resume(ModelDownload t) { if(t.destination.isEmpty){t.error='Ruta de descarga no válida.';_notify();return;} if(t.running||tasks.any((other)=>!identical(other,t)&&other.id==t.id&&!other.finished))return; t.paused=false; t.cancelled=false; t.finished=false; t.error=''; t.status='En cola'; _saveSoon(); _pump(); _notify(); }
  void cancel(ModelDownload t) { t.cancelled=true; t.paused=false; t.transfer?.stop(); if(!t.running){t.finished=true;t.status='Cancelada';if(t.destination.isNotEmpty)unawaited(File('${t.destination}.part').delete().catchError((Object _) => File('${t.destination}.part')));} _saveSoon(); _notify(); }
  void cancelAll() { for(final t in tasks.where((t)=>!t.finished)){cancel(t);} }
  Future<void> flush() => _writes;
  Future<void> remove(ModelDownload t) async { if(t.running || !t.finished)return; tasks.remove(t); await _persist(); _notify(); }
  void _pump() {
    if(_disposed)return;
    if(!_ready){unawaited(initialize().then((_)=>_pump()));return;}
    if(!settings.get<bool>('allowNetwork')) { pauseAll(); return; }
    while(activeCount<settings.get<int>('maxDownloads')) {
      final t=tasks.where((t)=>!t.running&&!t.finished&&!t.paused&&!tasks.any((other)=>other.running&&other.id==t.id)).firstOrNull;
      if(t==null)break;
      t.running=true; unawaited(_download(t));
    }
  }
  Future<void> _download(ModelDownload t) async {
    final partial=File('${t.destination}.part');
    final transfer=ResumableTransfer(); t.transfer=transfer;
    var last=DateTime.now(); var prior=t.received;
    try {
      if(t.destination.isEmpty)throw const FormatException('Ruta de descarga no válida.');
      t.status='Descargando…'; _notify();
      final lfs=t.metadata['lfs'] as Map?;
      await transfer.fetch(Uri.https('huggingface.co','/${t.repo}/resolve/${t.revision}/${t.name}'),partial,
        expectedSize:(t.metadata['size'] as num? ?? lfs?['size'] as num?)?.toInt(),
        sha:lfs?['sha256'] as String?,gguf:t.name.toLowerCase().endsWith('.gguf'),
        progress:(n,total){t.received=n;t.total=total;t.progress=total==null||total==0?null:(n/total).clamp(0.0,1.0).toDouble();
          final now=DateTime.now();final ms=now.difference(last).inMilliseconds;
          if(ms>=300){t.bytesPerSecond=((n-prior)*1000/ms).clamp(0,double.infinity).toDouble();prior=n;last=now;_notify();}});
      if(t.cancelled||t.paused)return;
      await partial.rename(t.destination); t.received=await File(t.destination).length(); t.total=t.received; t.finished=true;t.status='Guardado';t.progress=1;
    } catch(e) {
      if(!t.paused&&!t.cancelled){t.error=e.toString();t.status='Error';t.finished=true;}
    } finally {
      t.running=false;t.transfer=null;t.bytesPerSecond=0;
      if(t.cancelled){t.finished=true;t.status='Cancelada';if(t.destination.isNotEmpty&&await partial.exists())await partial.delete();}
      if(t.paused)t.status='Pausada';
      try{await _persist();}catch(_){t.error='No se pudo guardar el estado de descargas.';}
      _notify();_pump();
    }
  }
  @override
  void dispose(){_disposed=true;_pauseVersion++;settings.removeListener(_pump);for(final t in tasks){if(!t.finished)t.paused=true;t.transfer?.stop();}super.dispose();}
}
