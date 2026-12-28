import '../core/rust_core.dart';

class BenchmarkResult {
  BenchmarkResult(this.data);
  final Map<String,dynamic> data;
  String get id=>data['id'] as String;
  double get totalSeconds=>(data['totalSeconds'] as num).toDouble();
  int get characters=>data['generatedCharacters'] as int;
  int? get tokens=>data['completionTokens'] as int?;
  Map<String,dynamic> toJson()=>data;
  static BenchmarkResult fromJson(Map<String,dynamic> data) {
    try{return BenchmarkResult(Map<String,dynamic>.from(RustCore.callSync({
      'op':'benchmark.validate','result':data}) as Map));}
    on CoreException catch(_){throw const FormatException('Prueba de rendimiento no válida.');}
  }
}
