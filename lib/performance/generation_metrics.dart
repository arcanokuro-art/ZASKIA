import '../core/rust_core.dart';

class GenerationMetrics {
  int? loadMs,firstTokenMs,tokens;
  double? evaluationNs;
  void _apply(Map data) {
    loadMs=(data['loadMs'] as num?)?.toInt();firstTokenMs=(data['firstTokenMs'] as num?)?.toInt();
    tokens=(data['tokens'] as num?)?.toInt();evaluationNs=(data['evaluationNs'] as num?)?.toDouble();
  }
  void observe(Map<String,dynamic> event,int elapsedMs)=>_apply(RustCore.callSync({
    'op':'metrics.observe','metrics':toJson(),'event':event,'elapsedMs':elapsedMs}) as Map);
  double? get tokensPerSecond=>(RustCore.callSync({'op':'metrics.rate','metrics':toJson()}) as num?)?.toDouble();
  Map<String,dynamic> toJson()=>{'loadMs':loadMs,'firstTokenMs':firstTokenMs,'tokens':tokens,'evaluationNs':evaluationNs};
  static GenerationMetrics fromJson(Map? data)=>GenerationMetrics().._apply(RustCore.callSync({
    'op':'metrics.normalize','metrics':data}) as Map);
  String describe(int totalMs){
    String seconds(int? v)=>v==null?'No disponible':'${(v/1000).toStringAsFixed(2)} s';
    return 'Preparación del modelo: ${seconds(loadMs)}\nPrimera palabra desde Enviar: ${seconds(firstTokenMs)}\nTotal: ${seconds(totalMs)}\nVelocidad: ${tokensPerSecond==null?'No disponible':'${tokensPerSecond!.toStringAsFixed(1)} tokens/s'}\n\nLa primera palabra incluye preparación y procesamiento del contexto. No son tiempos que deban sumarse. La velocidad solo se muestra si el motor proporciona tokens y tiempo de generación.';
  }
}
