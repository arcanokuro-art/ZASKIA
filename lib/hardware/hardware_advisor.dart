import '../core/rust_core.dart';
import 'hardware_snapshot.dart';

class HardwareAdvice {
  const HardwareAdvice({required this.threads,required this.context,required this.maxTokens,
    required this.weightBudgetBytes,required this.memoryKnown,required this.modelMayExceedBudget});
  final int threads,context,maxTokens;
  final int? weightBudgetBytes;
  final bool memoryKnown,modelMayExceedBudget;
  Map<String,dynamic> get settings=>{'threads':threads,'context':context,'maxTokens':maxTokens};
  Map<String,dynamic> toJson()=>{...settings,'weightBudgetBytes':weightBudgetBytes,
    'memoryKnown':memoryKnown,'modelMayExceedBudget':modelMayExceedBudget};
}

class HardwareAdvisor {
  static const gib=1024*1024*1024;
  static HardwareAdvice recommend(HardwareSnapshot h,{int? modelBytes}) {
    final value=RustCore.callSync({'op':'hardware.advice','hardware':h.toJson(),'modelBytes':modelBytes}) as Map;
    return HardwareAdvice(threads:(value['threads'] as num).toInt(),
      context:(value['context'] as num).toInt(),maxTokens:(value['maxTokens'] as num).toInt(),
      weightBudgetBytes:(value['weightBudgetBytes'] as num?)?.toInt(),
      memoryKnown:value['memoryKnown']==true,modelMayExceedBudget:value['modelMayExceedBudget']==true);
  }
}
