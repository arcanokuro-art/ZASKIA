import '../core/rust_core.dart';
import 'dart:async';
import '../core/cancellation.dart';
import '../tools/tool_registry.dart';

/// Explicit initial transport profile: loopback Streamable HTTP, MCP 2025-11-25.
/// No credentials, stdio launch, roots, sampling, elicitation or server instructions.
class McpClient {
  McpClient(String address,{required this.networkAllowed}):endpoint=validate(address);
  final Uri endpoint;
  final bool Function() networkAllowed;
  String? _session;
  int _next=0;
  static const protocol='2025-11-25';
  static Uri validate(String address){
    try{return Uri.parse(RustCore.callSync({'op':'mcp.endpoint','address':address}) as String);}
    on CoreException catch(e){throw FormatException(e.code);}
  }

  Future<Map<String,dynamic>> _post(String method,Map<String,dynamic> params,Cancellation token,{bool notification=false})async{
    token.check();if(!networkAllowed())throw StateError('network-denied');
    final id=notification?null:++_next;
    String? job;var done=false;
    final unlisten=token.listen((){if(job!=null)RustCore.callSync({'op':'mcpHttp.cancel','id':job});});
    try{
      final started=await RustCore.call({'op':'mcpHttp.start','address':endpoint.toString(),
        'method':method,'params':params,'allowNetwork':networkAllowed(),'notification':notification,'requestId':id,'session':_session}) as Map;
      job=started['id'] as String;
      if(token.cancelled)RustCore.callSync({'op':'mcpHttp.cancel','id':job});
      while(!done){
        final state=RustCore.callSync({'op':'mcpHttp.poll','id':job}) as Map;
        done=state['done']==true;token.check();
        if(state['error'] is String)throw FormatException(state['error'] as String);
        for(final raw in state['packets'] as List){
          final packet=raw as Map;
          if(packet['session'] is String)_session=packet['session'] as String;
          return Map<String,dynamic>.from(packet['result'] as Map);
        }
        if(!done)await Future<void>.delayed(const Duration(milliseconds:20));
      }
      throw const FormatException('mcp-incomplete');
    }finally{
      unlisten();
      if(job!=null){
        if(!done){
          RustCore.callSync({'op':'mcpHttp.cancel','id':job});
          do{
            final state=RustCore.callSync({'op':'mcpHttp.poll','id':job}) as Map;done=state['done']==true;
            if(!done)await Future<void>.delayed(const Duration(milliseconds:20));
          }while(!done);
        }
        RustCore.callSync({'op':'mcpHttp.release','id':job});
      }
    }
  }

  Future<int> register(ToolRegistry registry,Cancellation token)async{
    final init=await _post('initialize',{'protocolVersion':protocol,'capabilities':<String,dynamic>{},'clientInfo':{'name':'ZASKIA','version':'0.20.0'}},token);
    RustCore.callSync({'op':'mcp.initialized','result':init});
    await _post('notifications/initialized',{},token,notification:true);
    final result=await _post('tools/list',{},token);
    var count=0;
    final candidates=RustCore.callSync({'op':'mcp.catalog','result':result}) as List;
    for(final raw in candidates){
      final candidate=raw as Map;
      final name=candidate['name'] as String;
      final schema=Map<String,dynamic>.from(candidate['schema'] as Map);
      final id='mcp.tool_$count';count++;
      registry.register(ToolSpec(id,'MCP $endpoint · $name',schema,ToolRisk.external,timeout:const Duration(seconds:50)),(args,callToken)async{
        final requestId=_next+1;
        final unlisten=callToken.listen((){
          if(networkAllowed())unawaited(_post('notifications/cancelled',{'requestId':requestId,'reason':'Cancelled by user'},Cancellation(),notification:true).catchError((Object _) => <String,dynamic>{}));
        });
        try{return await _post('tools/call',{'name':name,'arguments':args},callToken);}
        finally{unlisten();}
      });
    }
    return count;
  }
}
