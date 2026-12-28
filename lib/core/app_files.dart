import 'dart:convert';
import 'dart:typed_data';
import 'rust_core.dart';

/// Trusted file-picker adapter; this does not grant agent filesystem access.
class AppFiles {
  static Future<dynamic> _call(String operation,String path,[Map<String,dynamic> values=const {}]) async {
    try { return await RustCore.call({'op':'appFiles.$operation','path':path,...values}); }
    on CoreException catch (_) { throw const FormatException('No se pudo leer o guardar el archivo. Revisa su tamaño, formato y permisos.'); }
  }
  static Future<String> readText(String path,{int limit=16*1024*1024}) async => await _call('readText',path,{'limit':limit}) as String;
  static Future<Uint8List> readBytes(String path) async => base64Decode(await _call('readBytes',path) as String);
  static Future<void> writeText(String path,String text) async {await _call('writeText',path,{'text':text});}
  static Future<void> writeBytes(String path,List<int> bytes) async {await _call('writeBytes',path,{'bytes':base64Encode(bytes)});}
  static Future<String> directory(String path) async => await _call('directory',path) as String;
  static Future<int> length(String path) async => await _call('length',path) as int;
  static Future<void> checkDirectory(String path) async {await _call('checkDirectory',path);}
  static Future<bool> exists(String path) async => await _call('exists',path) as bool;
}
