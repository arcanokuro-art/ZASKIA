import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../core/rust_core.dart';

class Project {
  Project(this.id, this.name, this.updated, this.data, {this.options = const {}, this.loadError});

  final String? loadError;
  final Map<String, dynamic> options;
  bool get pinned => options['pinned'] == true;
  bool get archived => options['archived'] == true;
  bool get locked => options['locked'] == true;
  String? get folder => options['folder'] as String?;

  final String id;
  final String name;
  final int updated;
  final Map<String, dynamic> data;
}

class ProjectStore {
  ProjectStore({Directory? directory}) : _directory = directory;

  final Directory? _directory;
  Future<void> _writes = Future.value();

  Future<Directory> _root() async =>
      _directory ?? Directory('${(await getApplicationSupportDirectory()).path}/projects');

  /// Serialize a native multi-record service with this facade's writes.
  Future<T> withNativeStorage<T>(Future<T> Function(String root) action) {
    final operation=_writes.then((_)async=>action((await _root()).path));
    _writes=operation.then<void>((_){},onError:(Object error,StackTrace stack){});
    return operation;
  }

  Project _decode(dynamic value) {
    final data = Map<String, dynamic>.from(value as Map);
    return Project(data['id'] as String, data['name'] as String,
      data['updated'] as int, Map<String, dynamic>.from(data['data'] as Map),
      loadError: data['loadError'] as String?, options: Map<String, dynamic>.from(data['options'] as Map));
  }

  Future<dynamic> _call(String op, [Map<String, dynamic> fields = const {}]) async =>
      RustCore.call({'op': op, 'root': (await _root()).path, ...fields});

  Future<List<Project>> list({bool includeData = true, bool strict = false}) async {
    await _writes;
    final result = await _call(includeData ? 'projects.list' : 'projects.summaries') as Map;
    if (strict && (result['unreadable'] as List).isNotEmpty) {
      throw const FormatException('Hay conversaciones que no se pudieron leer; el respaldo se conserva sin cambios.');
    }
    return (result['projects'] as List).map(_decode).toList();
  }

  Future<Project> read(String id) async {
    await _writes;
    return _decode(await _call('projects.read', {'id': id}));
  }

  Future<Project> create(String name) async =>
      _decode(await _call('projects.create', {'name': name}));

  Future<void> _queue(Future<void> Function() operation) {
    final write = _writes.then((_) => operation());
    _writes = write.then<void>((_) {}, onError: (Object error, StackTrace stack) {});
    return write;
  }

  Future<void> save(Project project, {bool preserveOptions = false}) => _queue(() async {
    await _call('projects.save', {
      'project': {'id': project.id, 'name': project.name, 'updated': project.updated,
        'data': project.data, 'options': project.options},
      'preserveOptions': preserveOptions,
    });
  });

  /// Native archive remapping/copying; returns a metadata-only project.
  /// Serializes with this facade's saves.
  Future<Project> restoreArchive(Map<String,dynamic> entry,Map<String,String> files){
    final operation=_writes.then((_)async=>_decode(await _call('backups.project',{'entry':entry,'files':files})));
    _writes=operation.then<void>((_) {},onError:(Object error,StackTrace stack){});
    return operation;
  }

  Future<void> configure(String id, {String? name, Map<String, Object?> options = const {}}) =>
      _queue(() async {
        await _call('projects.configure', {'id': id, 'name': name, 'options': options});
      });

  Future<void> remove(String id) => _queue(() async {
    await _call('projects.remove', {'id': id});
  });

  Future<String> copyAttachment(String project, String original) async =>
      await _call('projects.copyAttachment', {'id': project, 'source': original}) as String;
}
