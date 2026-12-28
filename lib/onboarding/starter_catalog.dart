import '../core/rust_core.dart';
import '../hardware/hardware_snapshot.dart';
class StarterModel {
  const StarterModel(this.name,this.repo,this.filename,this.approximateBytes);
  final String name,repo,filename;
  final int approximateBytes;
  factory StarterModel.fromJson(Map value)=>StarterModel(value['name'] as String,
    value['repo'] as String,value['filename'] as String,(value['approximateBytes'] as num).toInt());
}
class StarterCatalog {
  static final models=(RustCore.callSync({'op':'starter.models'}) as List).map((v)=>StarterModel.fromJson(v as Map)).toList();
  static StarterModel suggest(HardwareSnapshot hardware) {
    final value=RustCore.callSync({'op':'starter.suggest','hardware':hardware.toJson()}) as Map;
    return models.firstWhere((model)=>model.repo==value['repo']);
  }
  static Future<Map<String,dynamic>> resolve(StarterModel model,{required bool allowNetwork}) async {
    try{return Map<String,dynamic>.from(await RustCore.call({'op':'starter.resolve',
      'repo':model.repo,'filename':model.filename,'allowNetwork':allowNetwork}) as Map);}
    on CoreException catch(error){
      if(error.code=='network_disabled')throw StateError('Acceso a red desactivado.');
      throw const FormatException('No se pudo consultar la ficha del modelo.');
    }
  }
}
