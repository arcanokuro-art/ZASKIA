import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/runtime/model_catalog.dart';
import 'package:zaskia/runtime/model_info.dart';
import 'package:zaskia/performance/generation_metrics.dart';
void main(){
  test('metadata cache avoids reinspecting unchanged models and removes deleted files',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-catalog');var inspected=0;
    try{
      final model=await File('${root.path}/model.gguf').writeAsString('GGUF');
      var files=[model, File('${root.path}/./model.gguf')];
      final catalog=ModelCatalog(file:File('${root.path}/catalog.json'),scan:()async=>files,inspect:(f)async{inspected++;return ModelInfo(path:f.path,bytes:await f.length(),format:'GGUF',capabilities:'Texto',engine:'CPU',metadata:{});});
      expect(await catalog.cached(),isEmpty);await catalog.refresh().drain<void>();expect(inspected,1);
      expect((await catalog.cached()).single.path,model.path);
      await catalog.refresh().drain<void>();expect(inspected,1);
      await model.writeAsString('GGUF-new');await catalog.refresh().drain<void>();expect(inspected,2);
      files=[];await catalog.refresh().drain<void>();expect(await catalog.cached(),isEmpty);
    }finally{await root.delete(recursive:true);}
  });
  test('metrics separate load, first content and actual backend speed without counting chunks as tokens',(){
    final metrics=GenerationMetrics();metrics.observe({'zaskia_load_ms':1000},1000);
    metrics.observe({'message':{'content':''}},1100);expect(metrics.firstTokenMs,isNull);
    metrics.observe({'message':{'content':'Hola'}},1500);metrics.observe({'message':{'content':' mundo'}},1700);
    expect(metrics.tokensPerSecond,isNull);metrics.observe({'eval_count':10,'eval_duration':2000000000},3500);
    expect(metrics.tokensPerSecond,5);expect(metrics.firstTokenMs,1500);expect(GenerationMetrics.fromJson(metrics.toJson()).loadMs,1000);
  });
}
