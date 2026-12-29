import 'dart:async';
import '../core/rust_core.dart';
import 'benchmark_result.dart';

class BenchmarkCancelled implements Exception {}

/// Measures delivered text separately from authoritative backend token counts.
class BenchmarkRunner {
  static const protocol='zaskia-text-128-v1';
  static const prompt='Write a numbered list of simple everyday objects, from 1 to 80. Use one short item per line. Do not add an introduction.';
  bool running=false,cancelled=false;
  void Function()? _stop;
  void cancel(){cancelled=true;_stop?.call();}

  Future<BenchmarkResult> run({required Stream<Map<String,dynamic>> Function() generate,
      required void Function() stop,required Map<String,dynamic> metadata,
      Duration timeout=const Duration(minutes:2)})async {
    if(running)throw StateError('Benchmark busy');
    running=true;cancelled=false;_stop=stop;
    final watch=Stopwatch()..start();
    var timedOut=false;
    Map<String,dynamic> state={};
    final deadline=Timer(timeout,(){timedOut=true;stop();});
    try {
      state=Map<String,dynamic>.from(RustCore.callSync({'op':'benchmark.initial'}) as Map);
      await for(final event in generate().timeout(timeout)) {
        if(timedOut)throw TimeoutException('Benchmark deadline');
        if(cancelled)throw BenchmarkCancelled();
        state=Map<String,dynamic>.from(RustCore.callSync({'op':'benchmark.observe',
          'state':state,'event':event,'elapsedMicros':watch.elapsedMicroseconds}) as Map);
      }
      if(timedOut)throw TimeoutException('Benchmark deadline');
      if(cancelled)throw BenchmarkCancelled();
      watch.stop();
      return BenchmarkResult(Map<String,dynamic>.from(RustCore.callSync({
        'op':'benchmark.finish','state':state,'metadata':metadata,
        'elapsedMicros':watch.elapsedMicroseconds,'id':'${DateTime.now().microsecondsSinceEpoch}',
        'createdAt':DateTime.now().toUtc().toIso8601String()}) as Map));
    } on CoreException catch(error) {
      stop();throw StateError(switch(error.code){
        'benchmark_output_limit'=>'La salida de la prueba supera el límite.',
        'benchmark_incomplete'=>'La prueba de rendimiento quedó incompleta.',
        _=>'No se pudo completar la prueba de rendimiento.',
      });
    }catch(_) {stop();rethrow;}
    finally{deadline.cancel();watch.stop();running=false;_stop=null;}
  }
}
