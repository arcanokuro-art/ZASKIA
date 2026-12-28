import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../core/rust_core.dart';
import 'benchmark_result.dart';

class BenchmarkStore {
  BenchmarkStore({this.file});
  final File? file;
  Future<String> _path() async=>file?.path??'${(await getApplicationSupportDirectory()).path}/benchmarks.json';
  Future<List<BenchmarkResult>> list() async=>(await RustCore.call({
    'op':'benchmarks.list','path':await _path()}) as List)
    .map((value)=>BenchmarkResult.fromJson(Map<String,dynamic>.from(value as Map))).toList();
  Future<void> save(BenchmarkResult result) async {
    await RustCore.call({'op':'benchmarks.save','path':await _path(),'result':result.toJson()});
  }
  Future<void> export(String path,List<BenchmarkResult> results) async {
    await RustCore.call({'op':'benchmarks.export','path':path,
      'results':results.map((result)=>result.toJson()).toList()});
  }
}
