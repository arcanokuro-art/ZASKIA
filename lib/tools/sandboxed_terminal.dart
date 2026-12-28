import '../core/cancellation.dart';
import '../core/rust_core.dart';
import '../security/workspace_access.dart';
import 'tool_registry.dart';
import 'workspace_tools.dart';

/// Linux-only, explicitly enabled. No fallback to an unrestricted shell.
/// Network is unshared; only /work is writable persistent host storage.
class SandboxedTerminal {
  SandboxedTerminal(this.access,{this.executable='/usr/bin/bwrap'});
  final WorkspaceAccess access;
  final String executable;
  bool _available=false;
  Future<List<String>> arguments(String command,List<String> args) async =>
    (await RustCore.call({'op':'sandbox.arguments',...access.capability,
      'program':command,'arguments':args}) as List).cast<String>();
  Future<dynamic> _execute(Map<String,dynamic> request,Cancellation token) async {
    token.check();String? id;var done=false;
    final unlisten=token.listen((){if(id!=null)RustCore.callSync({'op':'sandbox.cancel','id':id});});
    try {
      final started=await RustCore.call({'op':'sandbox.start',...access.capability,
        'executable':executable,...request}) as Map;
      id=started['id'] as String;
      if(token.cancelled)RustCore.callSync({'op':'sandbox.cancel','id':id});
      while(!done) {
        final state=RustCore.callSync({'op':'sandbox.poll','id':id}) as Map;
        done=state['done']==true;token.check();
        if(state['error'] is String)WorkspaceAccess.raise(CoreException(state['error'] as String));
        if(done)return state['result'];
        await Future<void>.delayed(const Duration(milliseconds:10));
      }
      throw const CoreException('sandbox-state');
    } on CoreException catch(error){WorkspaceAccess.raise(error);}
    finally {
      unlisten();
      if(id!=null) {
        if(!done) {
          RustCore.callSync({'op':'sandbox.cancel','id':id});
          do {
            done=(RustCore.callSync({'op':'sandbox.poll','id':id}) as Map)['done']==true;
            if(!done)await Future<void>.delayed(const Duration(milliseconds:10));
          }while(!done);
        }
        RustCore.callSync({'op':'sandbox.release','id':id});
      }
    }
  }
  Future<bool> probe({Cancellation? cancellation}) async {
    _available=false;
    try {_available=await _execute({'probe':true},cancellation??Cancellation())==true;}
    catch(_){_available=false;}
    return _available;
  }
  void register(ToolRegistry registry){
    if(!_available)throw StateError('sandbox-unavailable');
    registry.register(ToolSpec('terminal.run','Run a Linux program in an isolated workspace, WITHOUT NETWORK. All effects require approval.',
      WorkspaceTools.object({'program':WorkspaceTools.string(256),'arguments':{'type':'array','maxItems':40,'items':WorkspaceTools.string(2048)}},['program','arguments']),
      ToolRisk.process,platforms:const ['linux'],timeout:const Duration(seconds:65)),(args,token)async{
      return Map<String,dynamic>.from(await _execute({'approved':true,
        'program':args['program'],'arguments':args['arguments']},token) as Map);
    });
  }
}
