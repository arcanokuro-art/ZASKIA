import '../core/rust_core.dart';
import '../hardware/hardware_snapshot.dart';
import 'model_info.dart';

/// A preflight estimate, never a promise that a file will successfully load.
class ModelCompatibility {
  const ModelCompatibility({required this.state,required this.reason,required this.engine,this.estimatedBytes,this.availableBytes});
  final String state,reason,engine;
  final int? estimatedBytes,availableBytes;
  bool get blocked=>state=='unsupported';
  static ModelCompatibility assess(ModelInfo info,HardwareSnapshot hardware,{int context=2048}){
    final data=RustCore.callSync({'op':'models.assess','info':info.toJson(),'hardware':hardware.toJson(),'context':context}) as Map;
    return ModelCompatibility(state:data['state'] as String,reason:data['reason'] as String,engine:data['engine'] as String,
      estimatedBytes:data['estimatedBytes'] as int?,availableBytes:data['availableBytes'] as int?);
  }
  static int estimateMemory(int bytes,int context)=>RustCore.callSync({'op':'models.estimate','bytes':bytes,'context':context}) as int;
  static String bytes(int? value)=>value==null?'—':'${(value/1073741824).toStringAsFixed(2)} GiB';
}
