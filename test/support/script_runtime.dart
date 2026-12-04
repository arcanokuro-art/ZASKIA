import 'package:zaskia/runtime/model_runtime.dart';

class ScriptRuntime extends ModelRuntime {
  ScriptRuntime(this.replies);
  final List<String> replies;
  int active=0,maxActive=0,stops=0;
  final List<Map<String,dynamic>> requests=[];
  @override Stream<Map<String,dynamic>> stream(String endpoint,Map<String,dynamic> body)async*{
    requests.add(body);active++;if(active>maxActive)maxActive=active;
    try{await Future<void>.delayed(const Duration(milliseconds:10));yield {'message':{'content':replies.removeAt(0)},'done':true};}
    finally{active--;}
  }
  @override void stop(){stops++;}
}
