import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/runtime/model_runtime.dart';
import 'package:zaskia/settings/app_settings.dart';

void main() {
  test('runtime persistence can be isolated without path provider or corrupting preferences',()async{
    final root=await Directory.systemTemp.createTemp('runtime-state');addTearDown(()=>root.delete(recursive:true));
    final preferences=AppSettings(file:File('${root.path}/preferences.json'));
    await preferences.set('context',1024);
    final state=File('${root.path}/isolated/runtime.json');
    final runtime=ModelRuntime(settings:preferences,stateFile:state);
    await runtime.unloadLocal();
    expect((jsonDecode(await state.readAsString()) as Map)['useLocal'],false);
    expect((jsonDecode(await preferences.file!.readAsString()) as Map)['context'],1024);
  });
  test('lists models and consumes streamed chat from an HTTP engine', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final folder=await Directory.systemTemp.createTemp('zaskia-inference-settings-');
    addTearDown(()=>folder.delete(recursive:true));
    final settings=AppSettings(file:File('${folder.path}/settings.json'));
    await settings.update({'temperature':0.2,'context':4096,'threads':2,'maxTokens':128});
    final runtime = ModelRuntime(settings:settings);
    runtime.configure('http://127.0.0.1:${server.port}');
    server.listen((request) async {
      if (request.uri.path == '/api/tags') {
        request.response.write(jsonEncode({'models': [{'name': 'test:small', 'size': 100}]}));
      } else {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        expect(body['model'], 'test:small');
        expect(body['options'],containsPair('temperature',0.2));
        expect(body['options'],containsPair('num_ctx',4096));
        expect(body['options'],containsPair('num_thread',2));
        expect(body['options'],containsPair('num_predict',128));
        request.response.write('${jsonEncode({'message': {'content': 'Hola '}, 'done': false})}\n');
        request.response.write('${jsonEncode({'message': {'content': 'mundo'}, 'done': true})}\n');
      }
      await request.response.close();
    });
    expect((await runtime.models()).single['name'], 'test:small');
    final packets = await runtime.stream('/api/chat', {'model': 'test:small'}).toList();
    expect(packets.map((item) => item['message']['content']).join(), 'Hola mundo');
    expect(() => runtime.configure('file:///private'), throwsFormatException);
  });
  test('network permission blocks requests before connecting',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-policy-');
    addTearDown(()=>root.delete(recursive:true));
    final settings=AppSettings(file:File('${root.path}/settings.json'));
    await settings.set('allowNetwork',false);
    final runtime=ModelRuntime(settings:settings);
    runtime.configure('http://127.0.0.1:1');
    await expectLater(runtime.models(),throwsStateError);
    await expectLater(runtime.stream('/api/chat',{'messages':[]}).toList(),throwsStateError);
  });

  test('per-request measurement limits override preferences without changing them',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-benchmark-options-');
    addTearDown(()=>root.delete(recursive:true));
    final settings=AppSettings(file:File('${root.path}/settings.json'));
    await settings.update({'maxTokens':1024,'temperature':0.7});
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    addTearDown(()=>server.close(force:true));
    server.listen((request)async{
      final body=jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      expect(body['options']['num_predict'],128);expect(body['options']['temperature'],0.0);
      request.response.write('${jsonEncode({'done':true,'message':{'content':'ok'}})}\n');
      await request.response.close();
    });
    final runtime=ModelRuntime(settings:settings);runtime.configure('http://127.0.0.1:${server.port}');
    await runtime.stream('/api/chat',{'options':{'num_predict':128,'temperature':0.0}}).toList();
    expect(settings.get<int>('maxTokens'),1024);expect(settings.get<double>('temperature'),0.7);
    expect(runtime.isBusy,false);expect(runtime.engineStatus['acceleration'],'unknown');
  });

  test('Ollama rejects a truncated chat even after receiving partial output',()async{
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    addTearDown(()=>server.close(force:true));
    server.listen((request)async{
      request.response.write('{"message":{"content":"partial"},"done":false}\n');
      await request.response.close();
    });
    final runtime=ModelRuntime();runtime.configure('http://127.0.0.1:${server.port}');
    await expectLater(runtime.stream('/api/chat',{'messages':[]}).toList(),
      throwsA(predicate<Object>((error)=>error.toString().contains('ollama-interrupted'))));
    expect(runtime.isBusy,false);
  });
  test('stopping Ollama during headers releases it for the next request',()async{
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    addTearDown(()=>server.close(force:true));
    final entered=Completer<void>();var calls=0;
    server.listen((request)async{
      calls++;
      if(calls==1){entered.complete();return;}
      request.response.write('{"message":{"content":"Hola"},"done":true}\n');
      await request.response.close();
    });
    final runtime=ModelRuntime();runtime.configure('http://127.0.0.1:${server.port}');
    final first=runtime.stream('/api/chat',{'messages':[]}).toList();
    await entered.future.timeout(const Duration(seconds:5));runtime.stop();
    await first.timeout(const Duration(seconds:3));expect(runtime.isBusy,false);
    final second=await runtime.stream('/api/chat',{'messages':[]}).toList();
    expect(second.single['message']['content'],'Hola');expect(runtime.isBusy,false);
  });

}
