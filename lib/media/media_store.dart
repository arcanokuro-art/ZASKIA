import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../core/rust_core.dart';

class MediaStore {
  MediaStore({this.directory});
  final Directory? directory;
  Future<String> _path() async=>directory?.path??'${(await getApplicationSupportDirectory()).path}/media';
  Future<Directory> root() async=>Directory(await RustCore.call({'op':'mediaStore.root','path':await _path()}) as String);
  Future<Directory> create(String kind,String prompt) async=>Directory(await RustCore.call({
    'op':'mediaStore.create','path':await _path(),'kind':kind,'prompt':prompt}) as String);
  Future<void> record(Directory job,Map<String,dynamic> data) async {
    await RustCore.call({'op':'mediaStore.record','path':job.path,'data':data});
  }
  Future<Map<String,dynamic>> read(Directory job) async=>Map<String,dynamic>.from(
    await RustCore.call({'op':'mediaStore.read','path':job.path}) as Map);
  Future<List<Map<String,dynamic>>> list() async=>(await RustCore.call({
    'op':'mediaStore.list','path':await _path()}) as List).map((v)=>Map<String,dynamic>.from(v as Map)).toList();
}
