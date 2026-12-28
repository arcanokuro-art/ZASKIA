import 'dart:io';
import '../core/rust_core.dart';
import '../hardware/hardware_snapshot.dart';

class DeviceInfo {
  static Future<Map<String,String>> read() async {
    final data = <String,String>{'Sistema':'${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'Procesadores lógicos':'${Platform.numberOfProcessors}'};
    final hardware=await HardwareProbe.read();
    data['Arquitectura del proceso']=hardware.architecture;
    data['ABI']=hardware.abi;
    data['Procesadores utilizables']='${hardware.usableCores}';
    if(hardware.processor!=null)data['Procesador']=hardware.processor!;
    if(hardware.totalMemory!=null)data['RAM total']='${(hardware.totalMemory!/1073741824).toStringAsFixed(1)} GiB';
    if(hardware.availableMemory!=null)data['RAM disponible']='${(hardware.availableMemory!/1073741824).toStringAsFixed(1)} GiB';
    if (Platform.isLinux) {
      try {
        final free=await RustCore.call({'op':'transfer.freeSpace',
          'path':Directory(Platform.environment['HOME']??'/').absolute.path}) as num?;
        if(free!=null)data['Espacio libre']='${(free/1073741824).toStringAsFixed(1)} GiB';
      } catch (_) {}
    }
    return data;
  }
}
