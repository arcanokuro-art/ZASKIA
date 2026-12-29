import 'dart:ffi';
import 'dart:io';
import '../core/rust_core.dart';

typedef HardwareRead = Future<String?> Function(String path);

/// Process ABI and measurable host resources. Missing sensors stay unknown.
class HardwareSnapshot {
  const HardwareSnapshot({required this.os,required this.abi,required this.logicalCores,
    required this.usableCores,required this.capturedAt,this.processor,this.totalMemory,
    this.availableMemory,this.cpuFeatures=const [],this.memoryLimited=false});
  final String os,abi;
  final int logicalCores,usableCores;
  final DateTime capturedAt;
  final String? processor;
  final int? totalMemory,availableMemory;
  final List<String> cpuFeatures;
  final bool memoryLimited;
  String get architecture => architectureOf(abi);
  bool get nativeSupported=>RustCore.callSync({'op':'hardware.supported','system':os,'abi':abi}) as bool;
  static String architectureOf(String abi)=>RustCore.callSync({'op':'hardware.architecture','abi':abi}) as String;
  Map<String,dynamic> toJson()=>{'os':os,'abi':abi,'architecture':architecture,
    'logicalCores':logicalCores,'usableCores':usableCores,'processor':processor,
    'totalMemoryBytes':totalMemory,'availableMemoryBytes':availableMemory,
    'cpuFeatures':cpuFeatures,'memoryLimited':memoryLimited,
    'capturedAt':capturedAt.toUtc().toIso8601String()};
}

class HardwareProbe {
  static bool supportsNativeRuntime()=>RustCore.callSync({'op':'hardware.supported',
    'system':Platform.operatingSystem,'abi':Abi.current().toString()}) as bool;
  static Future<HardwareSnapshot> read({HardwareRead? reader,String? os,String? abi,int? cores}) async {
    final request=<String,dynamic>{'op':reader==null?'hardware.read':'hardware.parse',
      'system':os??Platform.operatingSystem,'abi':abi??Abi.current().toString(),
      'cores':cores??Platform.numberOfProcessors};
    if(reader!=null) {
      // Adapter for deterministic sensor fixtures. Parsing/policy remains native.
      final files=<String,String?>{};
      for(final path in ['/proc/meminfo','/proc/cpuinfo','/sys/fs/cgroup/memory.max',
        '/sys/fs/cgroup/memory.current','/sys/fs/cgroup/cpu.max']) {
        files[path]=await reader(path);
      }
      request['files']=files;
    }
    final data=await RustCore.call(request) as Map;
    return HardwareSnapshot(os:data['os'] as String,abi:data['abi'] as String,
      logicalCores:(data['logicalCores'] as num).toInt(),usableCores:(data['usableCores'] as num).toInt(),
      capturedAt:DateTime.now(),processor:data['processor'] as String?,
      totalMemory:(data['totalMemoryBytes'] as num?)?.toInt(),availableMemory:(data['availableMemoryBytes'] as num?)?.toInt(),
      cpuFeatures:(data['cpuFeatures'] as List).cast<String>(),memoryLimited:data['memoryLimited']==true);
  }
}
