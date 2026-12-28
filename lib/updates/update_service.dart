import 'dart:io';
import '../core/rust_core.dart';
import '../hardware/hardware_snapshot.dart';
import '../settings/app_settings.dart';

class UpdateService {
  static const version='0.44.0';
  static const releases='https://github.com/arcanokuro-art/ZASKIA/releases';
  static Future<Map<String,dynamic>?> check() async {
    try {
      final value=await RustCore.call({'op':'updates.check','version':version,
        'system':Platform.operatingSystem,'architecture':(await HardwareProbe.read()).architecture,
        'allowNetwork':AppSettings.instance.get<bool>('allowNetwork')});
      return value==null?null:Map<String,dynamic>.from(value as Map);
    } on CoreException catch(error) {
      if(error.code=='network_disabled')throw StateError('Acceso a red desactivado.');
      throw const HttpException('No se pudieron consultar las actualizaciones.');
    }
  }
  static bool newer(String a,String b)=>RustCore.callSync({'op':'updates.newer','a':a,'b':b}) as bool;
}
