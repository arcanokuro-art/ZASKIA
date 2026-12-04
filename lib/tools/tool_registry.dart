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
    if (depth>8) throw const FormatException('schema-depth');
    const supported={'type','properties','required','additionalProperties','items','enum','maxLength','minimum','maximum','maxItems','description'};
    if(schema.keys.any((k)=>!supported.contains(k)))throw const FormatException('schema-unsupported');
    final valid=switch(schema['type']) {
      'object'=>value is Map<String,dynamic>, 'string'=>value is String,
      'integer'=>value is int, 'number'=>value is num && value.isFinite,
      'boolean'=>value is bool, 'array'=>value is List, _=>false,
    };
    if(!valid)throw const FormatException('schema-type');
    if(schema['enum'] is List && !(schema['enum'] as List).contains(value))throw const FormatException('schema-enum');
    if(value is String && value.length>(schema['maxLength'] as int? ?? 65536))throw const FormatException('schema-length');
    if(value is num && (value<(schema['minimum'] as num? ?? -double.maxFinite)||value>(schema['maximum'] as num? ?? double.maxFinite)))throw const FormatException('schema-range');
    if(value is List){
      if(value.length>(schema['maxItems'] as int? ?? 100))throw const FormatException('schema-items');
      if(schema['items'] is! Map<String,dynamic>)throw const FormatException('schema-items');
      for(final item in value){validate(item,schema['items'] as Map<String,dynamic>,depth+1);}
    }
    if(value is Map<String,dynamic>){
      final properties=Map<String,dynamic>.from(schema['properties'] as Map? ?? {});
      for(final key in schema['required'] as List? ?? []){if(!value.containsKey(key))throw const FormatException('schema-required');}
      for(final e in value.entries){
        if(!properties.containsKey(e.key)){if(schema['additionalProperties']!=true)throw const FormatException('schema-extra');}
        else {validate(e.value,Map<String,dynamic>.from(properties[e.key] as Map),depth+1);}
      }
    }
  }
}

class ToolRegistry {
  final _tools=<String,(ToolSpec,ToolHandler)>{};
  List<ToolSpec> get specs=>_tools.values.map((t)=>t.$1).toList(growable:false);
  void register(ToolSpec spec, ToolHandler handler) {
    if(!RegExp(r'^[a-z][a-z0-9_.-]{0,79}$').hasMatch(spec.id)||_tools.containsKey(spec.id))throw const FormatException('tool-id');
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
    if(!(allowReads&&tool.$1.risk==ToolRisk.read)) {
      final accepted=await Future.any([approve(tool.$1,arguments),token.whenCancelled.then((_)=>false)]);
      token.check();if(!accepted)throw StateError('permission-denied');
    }
    token.check();
    // Cooperative cancellation is passed to every adapter; timeout revokes the run.
    final result=await Future.any<Map<String,dynamic>>([tool.$2(arguments,token),token.whenCancelled.then<Map<String,dynamic>>((_)=>throw TaskCancelled())]).timeout(tool.$1.timeout,onTimeout:(){token.cancel();throw TimeoutException('tool-timeout');});
    token.check();
    if(utf8.encode(jsonEncode(result)).length>65536)throw const FormatException('tool-output-limit');
    return result;
  }
}
