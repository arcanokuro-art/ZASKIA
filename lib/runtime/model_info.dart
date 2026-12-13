import 'dart:io';
import '../core/rust_core.dart';

class ModelInfo {
  const ModelInfo({
    required this.path, required this.bytes, required this.format,
    required this.capabilities, required this.engine, required this.metadata,
  });

  final String path;
  final int bytes;
  final String format;
  final String capabilities;
  final String engine;
  final Map<String, String> metadata;

  static Future<ModelInfo> inspect(File file) => inspectPath(file.path);

  /// A model package may be a directory; Flutter only converts the Rust DTO.
  static Future<ModelInfo> inspectPath(String path) async {
    final data=await RustCore.call({'op':'models.inspect','path':path}) as Map;
    return ModelInfo(path:data['path'] as String,bytes:data['bytes'] as int,
      format:data['format'] as String,capabilities:data['capabilities'] as String,
      engine:data['engine'] as String,metadata:Map<String,String>.from(data['metadata'] as Map));
  }

  Map<String,dynamic> toJson()=>{'path':path,'bytes':bytes,'format':format,'capabilities':capabilities,'engine':engine,'metadata':metadata};

  String get size => bytes >= 1000000000
    ? '${(bytes / 1000000000).toStringAsFixed(2)} GB'
    : '${(bytes / 1000000).toStringAsFixed(1)} MB';
}
