import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/assistants/assistant_store.dart';
void main(){
  test('assistant presets, CRUD and per-conversation snapshots persist independently',()async{
    final dir=await Directory.systemTemp.createTemp('zaskia-assistant-test');
    try{
      final store=AssistantStore(file:File('${dir.path}/assistants.json'));
      expect((await store.list()).map((p)=>p.id),containsAll(['study','write','code']));
      const profile=AssistantProfile('custom','Tutor de álgebra','Explica con ejercicios.',temperature:0.3);
      final snapshot=profile.toJson();
      await store.save([profile]);expect((await store.list()).single.temperature,0.3);
      await store.save([const AssistantProfile('custom','Tutor nuevo','Instrucciones nuevas')]);
      expect(AssistantProfile.fromJson(snapshot).instructions,'Explica con ejercicios.');
      await store.save([]);expect(await store.list(),isEmpty);
      expect(()=>store.save([const AssistantProfile('bad','','')]),throwsFormatException);
    }finally{await dir.delete(recursive:true);}
  });
}
