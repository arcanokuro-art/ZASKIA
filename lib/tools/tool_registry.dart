import '../core/rust_core.dart';
import 'dart:async';
import 'dart:convert';
import '../core/cancellation.dart';

enum ToolRisk { read, write, process, external }

class ToolSpec {
  const ToolSpec(this.id, this.description, this.input, this.risk,
      {this.platforms = const ['android','linux','windows','macos'], this.timeout = const Duration(seconds: 30)});
  final String id, description;
  final Map<String, dynamic> input;
  final ToolRisk risk;
  final List<String> platforms;
  final Duration timeout;
  Map<String, dynamic> toJson() => {'id':id,'description':description,'input':input,
    'output':{'type':'object'},'permissions':[risk.name],'platforms':platforms,
    'timeoutMs':timeout.inMilliseconds,'cancellable':true};
}

typedef ToolHandler = Future<Map<String, dynamic>> Function(Map<String,dynamic>, Cancellation);
typedef ToolApproval = Future<bool> Function(ToolSpec, Map<String,dynamic>);

/// Deliberately restricted JSON Schema subset. Unsupported constraints fail closed.
class ArgumentSchema {
  static void validate(Object? value, Map<String,dynamic> schema, [int depth=0]) {
    try {
      RustCore.callSync({'op':'tools.validate','value':value,'schema':schema,'depth':depth});
    } on CoreException catch(e) {throw FormatException(e.code);}
      on JsonUnsupportedObjectError {throw const FormatException('schema-type');}

  }
}

class ToolRegistry {
  final _tools=<String,(ToolSpec,ToolHandler)>{};
  List<ToolSpec> get specs=>_tools.values.map((t)=>t.$1).toList(growable:false);
  void register(ToolSpec spec, ToolHandler handler) {
    try{RustCore.callSync({'op':'tools.identifier','id':spec.id});}
    on CoreException catch(e){throw FormatException(e.code);}
    if(_tools.containsKey(spec.id))throw const FormatException('tool-id');
    _tools[spec.id]=(spec,handler);
  }
  ToolRegistry subset(bool Function(ToolSpec) include) {
    final result=ToolRegistry();
    for(final entry in _tools.values){if(include(entry.$1))result.register(entry.$1,entry.$2);}
    return result;
  }
  ToolSpec spec(String id)=>_tools[id]?.$1 ?? (throw const FormatException('tool-unknown'));
  Future<Map<String,dynamic>> execute(String id,Map<String,dynamic> arguments,Cancellation token,
      {required ToolApproval approve, bool allowReads=false}) async {
    token.check();
    final tool=_tools[id];if(tool==null)throw const FormatException('tool-unknown');
    ArgumentSchema.validate(arguments,tool.$1.input);
    final required=RustCore.callSync({'op':'tools.approvalRequired','allowReads':allowReads,'risk':tool.$1.risk.name}) as bool;
    if(required) {
      final accepted=await Future.any([approve(tool.$1,arguments),token.whenCancelled.then((_)=>false)]);
      token.check();if(!accepted)throw StateError('permission-denied');
    }
    token.check();
    // Cooperative cancellation is passed to every adapter; timeout revokes the run.
    final result=await Future.any<Map<String,dynamic>>([tool.$2(arguments,token),token.whenCancelled.then<Map<String,dynamic>>((_)=>throw TaskCancelled())]).timeout(tool.$1.timeout,onTimeout:(){token.cancel();throw TimeoutException('tool-timeout');});
    token.check();
    try{RustCore.callSync({'op':'tools.output','result':result});}
    on CoreException catch(e){throw FormatException(e.code);}
    return result;
  }
}
