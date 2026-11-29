class GenerationMetrics {
  int? loadMs,firstTokenMs,tokens;
  double? evaluationNs;
  void observe(Map<String,dynamic> event,int elapsedMs){
    if(event['zaskia_load_ms'] is int)loadMs=event['zaskia_load_ms'] as int;
    final content=event['message']?['content'];
    if(content is String&&content.isNotEmpty)firstTokenMs??=elapsedMs;
    if(event['eval_count'] is num)tokens=(event['eval_count'] as num).toInt();
    if(event['eval_duration'] is num)evaluationNs=(event['eval_duration'] as num).toDouble();
  }
  double? get tokensPerSecond=>tokens!=null&&evaluationNs!=null&&evaluationNs!>0?tokens!*1e9/evaluationNs!:null;
  Map<String,dynamic> toJson()=>{'loadMs':loadMs,'firstTokenMs':firstTokenMs,'tokens':tokens,'evaluationNs':evaluationNs};
  static GenerationMetrics fromJson(Map? data){final m=GenerationMetrics();if(data==null)return m;
    m.loadMs=(data['loadMs'] as num?)?.toInt();m.firstTokenMs=(data['firstTokenMs'] as num?)?.toInt();
    m.tokens=(data['tokens'] as num?)?.toInt();m.evaluationNs=(data['evaluationNs'] as num?)?.toDouble();return m;}
  String describe(int totalMs){
    String seconds(int? v)=>v==null?'No disponible':'${(v/1000).toStringAsFixed(2)} s';
    return 'Preparación del modelo: ${seconds(loadMs)}\nPrimera palabra desde Enviar: ${seconds(firstTokenMs)}\nTotal: ${seconds(totalMs)}\nVelocidad: ${tokensPerSecond==null?'No disponible':'${tokensPerSecond!.toStringAsFixed(1)} tokens/s'}\n\nLa primera palabra incluye preparación y procesamiento del contexto. No son tiempos que deban sumarse. La velocidad solo se muestra si el motor proporciona tokens y tiempo de generación.';
  }
}
