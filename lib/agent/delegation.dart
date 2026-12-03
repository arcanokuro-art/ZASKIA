import '../core/inference_broker.dart';
import '../tools/tool_registry.dart';
import '../tools/workspace_tools.dart';
import 'agent_runner.dart';
import 'task_store.dart';

/// Sequential, one-level analyst. It inherits only the parent's read tools,
/// workspace, model, cancellation and budget; no writable or external tools.
void registerAnalyst({required ToolRegistry tools,required InferenceBroker inference,
  required TaskStore store,required String project,required String workspace,
  required AgentBudget budget,required ToolApproval approve,required bool allowReads,
  required int contextSize,required int maxTokens}) {
  final readOnly=tools.subset((s)=>s.risk==ToolRisk.read);
  tools.register(ToolSpec('agent.analyze','Delegate a bounded read-only analysis, sequentially, using the same model.',
    WorkspaceTools.object({'goal':WorkspaceTools.string(1000)},['goal']),ToolRisk.read,
    timeout:const Duration(minutes:2)),(args,token)async{
    final task=AgentTask(id:store.newId(),project:project,goal:args['goal'] as String,
      workspace:workspace,model:inference.runtime.selectedName);
    final child=AgentRunner(inference:inference,tools:readOnly,store:store,approve:approve,allowReads:allowReads,
      contextSize:contextSize,maxTokens:maxTokens,budget:budget,
      limits:const AgentLimits(iterations:3,outputBudget:1024,timeout:Duration(minutes:1)),
      instructions:'Analyze only. You cannot modify files, execute processes, access external tools or delegate.');
    final unsubscribe=token.listen(child.cancel);
    try{
      token.check();await child.run(task);token.check();
      return {'task':task.id,'status':task.status,'answer':task.answer,'readOnly':true,'sequential':true};
    }finally{unsubscribe();}
  });
}
