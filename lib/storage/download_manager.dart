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
  Future<void>? cleanup;
  Map<String,dynamic> get state => {'id':id,'destination':destination,
    'status':status,'error':error,'progress':progress,'received':received,
    'total':total,'bytesPerSecond':bytesPerSecond,'cancelled':cancelled,
    'finished':finished,'running':running,'paused':paused};
  void apply(Map value) {
    destination=value['destination'] as String? ?? '';
    status=value['status'] as String? ?? 'En cola';
    error=value['error'] as String? ?? '';
    progress=(value['progress'] as num?)?.toDouble();
    received=(value['received'] as num? ?? 0).toInt();
    total=(value['total'] as num?)?.toInt();
    bytesPerSecond=(value['bytesPerSecond'] as num? ?? 0).toDouble();
    cancelled=value['cancelled']==true; finished=value['finished']==true;
    running=value['running']==true; paused=value['paused']==true;
  }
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
      final restored=await RustCore.call({'op':'downloadQueue.restore','items':saved['items']}) as List;
      for(final raw in restored) {
        final task=ModelDownload(raw['repo'] as String,raw['revision'] as String,
          Map<String,dynamic>.from(raw['metadata'] as Map));
        task.apply(raw as Map); tasks.add(task);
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
  List<Map<String,dynamic>> get _rows => tasks.map((task)=>task.state).toList();
  Map _transition(ModelDownload task,String event,[Map<String,dynamic> extra=const {}]) {
    final result=RustCore.callSync({'op':'downloadQueue.transition',
      'state':task.state,'event':event,...extra}) as Map;
    task.apply(result['state'] as Map);
    if(result['stop']==true)task.transfer?.stop();
    return result;
  }
  Future<void> _deletePartial(ModelDownload task) async {
    try {
      await RustCore.call({'op':'downloadQueue.deletePartial','destination':task.destination});
    } catch (_) {
      task.error='No se pudo eliminar el archivo parcial.';
    }
  }
  Future<void> enqueue(String repo, String revision, Map<String,dynamic> metadata) async {
    final pauseVersion=_pauseVersion;
    await initialize();
    final task=ModelDownload(repo,revision,metadata); _validate(task);
    if(RustCore.callSync({'op':'downloadQueue.plan','action':'duplicate',
      'rows':_rows,'id':task.id})==true)return;
    final folder=root ?? await ModelStorage.root();
    final prepared=await RustCore.call({'op':'downloadQueue.prepare',
      'root':folder.absolute.path,'download':task.toJson()}) as Map;
    // Preparation awaits filesystem work; another enqueue may have finished.
    if(RustCore.callSync({'op':'downloadQueue.plan','action':'duplicate',
      'rows':_rows,'id':task.id})==true)return;
    task.destination=prepared['destination'] as String; task.paused=true;
    tasks.add(task);
    try {await _persist();}catch(_){tasks.remove(task);rethrow;}
    _transition(task,'enqueueReady',{'initialGeneration':pauseVersion,
      'generation':_pauseVersion,'disposed':_disposed});
    _notify();_pump();
  }
  void pause(ModelDownload task) {
    final result=_transition(task,'pause');
    if(result['persist']==true)_saveSoon();
    if(result['notify']==true)_notify();
  }
  void pauseAll() {
    _pauseVersion++;
    var changed=false;
    for(final task in tasks) {
      final result=_transition(task,'pause');
      changed=changed || result['persist']==true;
    }
    if(changed){_saveSoon();_notify();}
  }
  void resume(ModelDownload task) {
    final pending=task.cleanup;
    if(pending!=null){unawaited(pending.then((_)=>resume(task)));return;}
    final index=tasks.indexOf(task); if(index<0 || _disposed)return;
    if(RustCore.callSync({'op':'downloadQueue.plan','action':'resume',
      'rows':_rows,'index':index})!=true)return;
    final result=_transition(task,'resume');
    if(result['persist']==true)_saveSoon();
    if(result['pump']==true)_pump();
    _notify();
  }
  void cancel(ModelDownload task) {
    final result=_transition(task,'cancel');
    if(result['delete']==true){
      final pending=_deletePartial(task);
      task.cleanup=pending;
      unawaited(pending.whenComplete((){
        if(identical(task.cleanup,pending))task.cleanup=null;
        _saveSoon();_notify();
      }));
    }
    _saveSoon();_notify();
  }
  void cancelAll() {for(final task in tasks.toList()){if(!task.finished)cancel(task);}}
  Future<void> flush()=>_writes;
  Future<void> remove(ModelDownload task) async {
    if(RustCore.callSync({'op':'downloadQueue.canRemove','state':task.state})!=true)return;
    tasks.remove(task);await _persist();_notify();
  }
  void _pump() {
    if(_disposed)return;
    if(!_ready){unawaited(initialize().then((_)=>_pump()));return;}
    while(true) {
      final plan=RustCore.callSync({'op':'downloadQueue.plan','action':'pick',
        'rows':_rows,'allowNetwork':settings.get<bool>('allowNetwork'),
        'maxActive':settings.get<int>('maxDownloads')}) as Map;
      if(plan['pauseAll']==true){pauseAll();return;}
      final index=plan['index'] as int?; if(index==null)return;
      final task=tasks[index]; _transition(task,'begin');
      unawaited(_download(task));
    }
  }
  Future<void> _download(ModelDownload task) async {
    final transfer=ResumableTransfer(); task.transfer=transfer;
    var priorTime=DateTime.now().millisecondsSinceEpoch;
    var priorBytes=task.received;
    try {
      final prepared=await RustCore.call({'op':'downloadQueue.prepare','download':task.toJson()}) as Map;
      // Preparation crosses an isolate: a pause/cancel can arrive while waiting.
      if(task.paused || task.cancelled)return;
      _notify();
      await transfer.fetch(Uri.parse(prepared['url'] as String),File('${task.destination}.part'),
        expectedSize:(prepared['expectedSize'] as num?)?.toInt(),
        sha:prepared['sha'] as String?,gguf:prepared['gguf']==true,
        progress:(received,total){
          final value=RustCore.callSync({'op':'downloadQueue.progress',
            'received':received,'total':total,'now':DateTime.now().millisecondsSinceEpoch,
            'priorTime':priorTime,'priorBytes':priorBytes,'bytesPerSecond':task.bytesPerSecond}) as Map;
          task.received=(value['received'] as num).toInt();
          task.total=(value['total'] as num?)?.toInt();
          task.progress=(value['progress'] as num?)?.toDouble();
          task.bytesPerSecond=(value['bytesPerSecond'] as num).toDouble();
          priorTime=(value['priorTime'] as num).toInt();priorBytes=(value['priorBytes'] as num).toInt();
          if(value['notify']==true)_notify();
        });
      if(task.cancelled || task.paused)return;
      final published=await RustCore.call({'op':'downloadQueue.publish',
        'destination':task.destination,'receipt':transfer.publicationReceipt}) as Map;
      task.received=(published['received'] as num).toInt();
      _transition(task,'complete');
    }catch(error){_transition(task,'failed',{'error':error.toString()});}
    finally {
      task.transfer=null;
      final result=_transition(task,'settle');
      if(result['delete']==true)await _deletePartial(task);
      try{await _persist();}catch(_){task.error='No se pudo guardar el estado de descargas.';}
      _notify();_pump();
    }
  }
  @override
  void dispose() {
    _disposed=true;_pauseVersion++;settings.removeListener(_pump);
    for(final task in tasks){_transition(task,'pause');task.transfer?.stop();}
    super.dispose();
  }
}
