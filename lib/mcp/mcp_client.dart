import 'dart:async';
import 'dart:convert';
import 'dart:io';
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
    final u=Uri.tryParse(address.trim());
    if(u==null||u.scheme!='http'||!['127.0.0.1','::1'].contains(u.host)||u.userInfo.isNotEmpty||u.hasQuery||u.hasFragment)throw const FormatException('mcp-loopback-only');
    return u;
  }
  Future<Map<String,dynamic>> _post(String method,Map<String,dynamic> params,Cancellation token,{bool notification=false})async{
    token.check();if(!networkAllowed())throw StateError('network-denied');
    final client=HttpClient()..connectionTimeout=const Duration(seconds:5);
    final id=notification?null:++_next;
    final cancel=token.listen(()=>client.close(force:true));
    try{
      final request=await client.postUrl(endpoint);request.followRedirects=false;
      request.headers.contentType=ContentType.json;request.headers.set('Accept','application/json, text/event-stream');
      request.headers.set('MCP-Protocol-Version',protocol);
      if(_session!=null)request.headers.set('Mcp-Session-Id',_session!);
      request.write(jsonEncode({'jsonrpc':'2.0',if(id!=null)'id':id,'method':method,'params':params}));
      final response=await request.close().timeout(const Duration(seconds:45));
      token.check();
      if(response.statusCode<200||response.statusCode>=300)throw HttpException('mcp-http-${response.statusCode}');
      final session=response.headers.value('Mcp-Session-Id');
      if(session!=null){if(session.length>512||!RegExp(r'^[\x21-\x7E]+$').hasMatch(session))throw const FormatException('mcp-session');_session=session;}
      if(notification){if(response.statusCode!=202)throw const FormatException('mcp-notification');await response.drain<void>().timeout(const Duration(seconds:5));return {};}
      final sse=response.headers.contentType?.mimeType=='text/event-stream';
      var bytes=0;final body=StringBuffer(),event=StringBuffer();
      Stream<List<int>> bounded()async*{
        await for(final chunk in response.timeout(const Duration(seconds:45))){token.check();bytes+=chunk.length;if(bytes>65536)throw const FormatException('mcp-response-limit');yield chunk;}
      }
      await for(final line in bounded().transform(utf8.decoder).transform(const LineSplitter())){
        token.check();
        if(!sse){body.writeln(line);continue;}
        if(line.startsWith('data:')){event.writeln(line.substring(5).trimLeft());}
        if(line.isEmpty&&event.isNotEmpty){
          final text=event.toString().trim();event.clear();if(text.isEmpty)continue;
          final value=jsonDecode(text);
          if(value is Map<String,dynamic>&&value['id']==id&&value['method']==null)return _result(value,id!);
          // No server-originated requests are honored. No capabilities advertised.
        }
      }
      if(sse&&event.isNotEmpty){final value=jsonDecode(event.toString());if(value is Map<String,dynamic>)return _result(value,id!);}
      if(sse)throw const FormatException('mcp-incomplete');
      return _result(Map<String,dynamic>.from(jsonDecode(body.toString()) as Map),id!);
    }finally{cancel();client.close(force:true);}
  }
  Map<String,dynamic> _result(Map<String,dynamic> data,int id){
    if(data['jsonrpc']!='2.0'||data['id']!=id||data.containsKey('error')||data['result'] is! Map)throw const FormatException('mcp-rpc');
    return Map<String,dynamic>.from(data['result'] as Map);
  }
  Future<int> register(ToolRegistry registry,Cancellation token)async{
    final init=await _post('initialize',{'protocolVersion':protocol,'capabilities':<String,dynamic>{},'clientInfo':{'name':'ZASKIA','version':'0.20.0'}},token);
    if(init['protocolVersion']!=protocol||(init['capabilities'] as Map?)?['tools']==null)throw const FormatException('mcp-capabilities');
    await _post('notifications/initialized',{},token,notification:true);
    final result=await _post('tools/list',{},token);
    var count=0;
    for(final raw in (result['tools'] as List? ?? []).take(12)){
      if(raw is! Map||raw['name'] is! String||raw['inputSchema'] is! Map)continue;
      final name=raw['name'] as String;
      if(!RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(name))continue;
      final schema=Map<String,dynamic>.from(raw['inputSchema'] as Map);
      // Registration is restricted to the validator's explicit schema vocabulary.
      if(schema['type']!='object'||!_supported(schema))continue;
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
  static bool _supported(Map<String,dynamic> schema,[int depth=0]){
    const keys={'type','properties','required','additionalProperties','items','enum','maxLength','minimum','maximum','maxItems','description'};
    if(depth>8||schema.keys.any((k)=>!keys.contains(k)))return false;
    if(!['object','string','integer','number','boolean','array'].contains(schema['type']))return false;
    if(schema['type']=='array'&&(schema['items'] is! Map||!_supported(Map<String,dynamic>.from(schema['items'] as Map),depth+1)))return false;
    if(schema['required']!=null&&(schema['required'] is! List||(schema['required'] as List).any((k)=>k is! String||!(schema['properties'] as Map? ?? {}).containsKey(k))))return false;
    if(schema['properties'] is Map){if((schema['properties'] as Map).keys.any((k)=>k is! String||!RegExp(r'^[A-Za-z_][A-Za-z0-9_-]{0,63}$').hasMatch(k)))return false;for(final s in (schema['properties'] as Map).values){if(s is! Map||!_supported(Map<String,dynamic>.from(s),depth+1))return false;}}
    return true;
  }
}
