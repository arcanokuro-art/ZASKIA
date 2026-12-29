import '../core/rust_core.dart';
import 'dart:async';
import 'dart:io';
import '../core/cancellation.dart';
import '../core/inference_broker.dart';
import '../tools/tool_registry.dart';
import 'task_store.dart';

class AgentBudget {
  AgentBudget(this.limit);
  final int limit;
  int used=0;
  int get remaining=>limit-used;
  void charge(int tokens){
    try {
      final result=RustCore.callSync({'op':'agentState.budget','limit':limit,'used':used,'tokens':tokens}) as Map;
      used=result['used'] as int;
      if(result['exhausted']==true)throw StateError('agent-budget');
    } on CoreException {throw StateError('agent-budget');}
  }
}

class AgentLimits {
  const AgentLimits({this.iterations=8,this.outputBudget=4096,this.timeout=const Duration(minutes:5)});
  final int iterations,outputBudget;
  final Duration timeout;
}

class AgentDecision {
  AgentDecision(this.kind,this.data);
  final String kind;
  final Map<String,dynamic> data;
  static AgentDecision parse(String text){
    try {
      final value=Map<String,dynamic>.from(RustCore.callSync({'op':'agent.decision','text':text}) as Map);
      return AgentDecision(value['type'] as String,value);
    } on CoreException catch(e) {throw FormatException(e.code);}

  }
}

class AgentRunner {
  AgentRunner({required this.inference,required this.tools,required this.store,
    required this.approve,this.allowReads=false,this.limits=const AgentLimits(),this.contextSize=2048,
    this.maxTokens=512,this.instructions='',this.memory='',this.onChange,this.budget});
  final InferenceBroker inference;
  final ToolRegistry tools;
  final TaskStore store;
  final ToolApproval approve;
  final bool allowReads;
  final AgentLimits limits;
  final AgentBudget? budget;
  int consumedTokens=0;
  final int contextSize,maxTokens;
  final String instructions,memory;
  final void Function()? onChange;
  List<Map<String,dynamic>> get _specs=>tools.specs.map((s)=>s.toJson()).toList();
  Map<String,dynamic> decisionSchema({bool allowFinal=true,Set<String>? observedHashes})=>
    Map<String,dynamic>.from(RustCore.callSync({'op':'agentRun.schema','tools':_specs,
      'allowFinal':allowFinal,if(observedHashes!=null)'observedHashes':observedHashes.toList()}) as Map);
  Cancellation? _token;
  bool running=false;
  void cancel()=>_token?.cancel();
  Future<void> _event(AgentTask task,String type,Map<String,dynamic> data)async{
    task.events.add({'at':DateTime.now().toUtc().toIso8601String(),'type':type,...data});
    await store.save(task);onChange?.call();
  }
  /// Drives Rust commands through existing inference, approval and tool adapters.
  /// All decisions, prompt assembly, budgets and verification live in Rust.
  Future<void> run(AgentTask task)async{
    if(running)throw StateError('agent-busy');
    running=true;final token=Cancellation();_token=token;
    var timedOut=false;
    final deadline=Timer(limits.timeout,(){timedOut=true;token.cancel();});
    consumedTokens=0;String? session;
    final sharedBudget=budget??AgentBudget(limits.outputBudget);
    Map<String,dynamic> call(String op,[Map<String,dynamic> data=const {}])=>
      Map<String,dynamic>.from(RustCore.callSync({'op':'agentRun.$op','id':session,...data}) as Map);
    Future<void> persist(Map<String,dynamic> command)async{
      if(command['consumedTokens'] is int)consumedTokens=command['consumedTokens'] as int;
      if(command['budgetUsed'] is int)sharedBudget.used=command['budgetUsed'] as int;
      if(command['error'] is String)throw StateError(command['error'] as String);
      if(command['command']=='done'){
        task.status=command['status'] as String;
        if(command['answer'] is String)task.answer=command['answer'] as String;
      }
      for(final raw in command['events'] as List? ?? const []){
        final event=Map<String,dynamic>.from(raw as Map);
        final type=event.remove('type') as String;
        await _event(task,type,event);
      }
    }
    try{
      // Project historical result flags only; old file contents never become
      // controller instructions, nor do prior results grant a permission.
      final prior=<Map<String,dynamic>>[];
      for(final event in task.events){
        if(event['type']=='tool_result'&&event['result'] is Map){
          final result=event['result'] as Map;
          prior.add({for(final key in ['isError','failed','verified','limited','exitCode'])
            if(result.containsKey(key))key:result[key]});
        }
      }
      session=call('create',{'tools':_specs,'goal':task.goal,'model':task.model,
        'instructions':instructions,'memory':memory,'context':contextSize,'maxTokens':maxTokens,
        'iterations':limits.iterations,'outputBudget':limits.outputBudget,
        'timeoutMs':limits.timeout.inMilliseconds,'priorResults':prior})['id'] as String;
      task.status='running';await store.save(task);onChange?.call();
      var command=<String,dynamic>{'command':'next'};
      while(true){
        token.check();
        if(command['command']=='next'){
          command=call('next',{'selectedModel':inference.runtime.selectedName,
            'runtimeModel':inference.runtime.model,'remaining':sharedBudget.remaining});
        }
        if(command['command']=='infer'){
          final request=Map<String,dynamic>.from(command['request'] as Map);
          await for(final event in inference.stream(request,cancellation:token)){
            RustCore.callSync({'op':'agentRun.output','id':session,
              'content':event['message']?['content'] as String? ?? '', 'done':event['done']==true});
          }
          command=call('finish',{'budgetLimit':sharedBudget.limit,'budgetUsed':sharedBudget.used});
          await persist(command);token.check();
        }
        if(command['command']=='tool'){
          final id=command['tool'] as String;
          final args=Map<String,dynamic>.from(command['arguments'] as Map);
          // Rust's decision and tool_start events were persisted before effects.
          try{
            final result=await tools.execute(id,args,token,allowReads:allowReads,approve:(spec,args)async{
              task.status='approval';await store.save(task);token.check();onChange?.call();
              final accepted=await approve(spec,args);token.check();task.status='running';
              await _event(task,'approval',{'tool':spec.id,'granted':accepted});return accepted;
            });
            command=call('result',{'result':result});
          }on CoreException{rethrow;}
          on TaskCancelled{rethrow;}
          catch(error){
            final code=error is FormatException?error.message:error is StateError?error.message:
              error is FileSystemException&&(error.osError?.errorCode==2||error.message=='workspace-missing')?'file-not-found':
              error is FileSystemException&&error.osError?.errorCode==13?'permission-denied':'tool-failed';
            command=call('toolError',{'code':code});
          }
          await persist(command);
        }
        if(command['command']=='done'){task.status=command['status'] as String;await store.save(task);return;}
      }
    }on TaskCancelled{task.status=timedOut?'limit':'cancelled';await store.save(task);}
    catch(error){
      if(token.cancelled){task.status=timedOut?'limit':'cancelled';await store.save(task);}
      else if(error is CoreException&&error.code=='agent-timeout'){task.status='limit';await store.save(task);}
      else{task.status='error';await _event(task,'error',{'code':error is CoreException?error.code:
        error is FormatException?error.message:error is StateError?error.message:error.runtimeType.toString()});}
    }
    finally{
      token.cancel();deadline.cancel();
      try{if(session!=null)RustCore.callSync({'op':'agentRun.release','id':session});}
      finally{_token=null;running=false;onChange?.call();}
    }
  }
}
