import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/runtime/model_runtime.dart';
import 'package:zaskia/core/rust_core.dart';
import 'package:zaskia/settings/app_settings.dart';

// Real local socket + production Rust ABI. This fixture tests routing, not GPU inference.
void main(){
  test('runtime routes chat through Rust and never persists the provider key',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-rust-provider-');
    addTearDown(()=>root.delete(recursive:true));
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    addTearDown(()=>server.close(force:true));
    final settings=AppSettings(file:File('${root.path}/preferences.json'));
    await settings.update({'maxTokens':64,'temperature':0.2});
    final state=File('${root.path}/runtime.json');
    final runtime=ModelRuntime(settings:settings,stateFile:state);
    final received=<Map>[];
    server.listen((request)async{
      expect(request.headers.value(HttpHeaders.authorizationHeader),'Bearer session-secret');
      if(request.uri.path=='/v1/models'){
        request.response.write(jsonEncode({'data':[{'id':'local-fixture'}]}));
      }else{
        expect(request.uri.path,'/v1/chat/completions');
        final body=jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        received.add(body);
        request.response.headers.contentType=ContentType('text','event-stream');
        request.response.write('data: ${jsonEncode({'choices':[{'index':0,'delta':{'content':'Hola'}}]})}\n\n');
        request.response.write('data: ${jsonEncode({'choices':[{'index':0,'delta':{},'finish_reason':'stop'}],'usage':{'completion_tokens':1}})}\n\n');
        request.response.write('data: [DONE]\n\n');
      }
      await request.response.close();
    });
    print('Rust provider integration: connecting');
    expect(await runtime.connectLocalProvider('vllm','http://127.0.0.1:${server.port}/v1',apiKey:'session-secret'),['local-fixture']);
    runtime.model='local-fixture';await runtime.save();
    expect((await state.readAsString()).contains('session-secret'),false);
    final restored=ModelRuntime(settings:settings,stateFile:state);await restored.load();
    expect((await restored.models()).single['name'],'local-fixture');
    print('Rust provider integration: listing');
    expect((await runtime.models()).single['name'],'local-fixture');
    print('Rust provider integration: streaming');
    final packets=await runtime.stream('/api/chat',{'messages':[{'role':'user','content':'hola'}]}).toList();
    expect(packets.map((p)=>p['message']['content']).join(),'Hola');
    expect(packets.last['eval_count'],1);
    expect(received.single['max_tokens'],64);
    expect(runtime.isBusy,false);
    print('Rust provider transport diagnostics: ${RustCore.callSync({'op':'providers.diagnostics'})}');
    expect(runtime.engineStatus['location'],'local-provider');
    await expectLater(runtime.request('/api/delete',method:'DELETE'),throwsStateError);
    await settings.set('allowNetwork',false);
    await expectLater(runtime.models(),throwsStateError);
    await expectLater(runtime.stream('/api/chat',{'messages':[]}).toList(),throwsStateError);
  });
}
