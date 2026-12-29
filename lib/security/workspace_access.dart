import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import '../core/cancellation.dart';
import '../core/rust_core.dart';

/// DTO for a user-selected directory. Rust owns identity/path validation and IO.
class WorkspaceAccess {
  WorkspaceAccess._(this.root,this._identity);
  final String root,_identity;
  Map<String,dynamic> get capability=>{'root':root,'identity':_identity};
  static Future<WorkspaceAccess> open(Directory directory)async{
    try{
      final value=await RustCore.call({'op':'workspace.open','path':directory.path}) as Map;
      return WorkspaceAccess._(value['root'] as String,value['identity'] as String);
    }on CoreException catch(error){raise(error);}
  }
  static Never raise(CoreException error){
    final code=error.code;
    if(code=='workspace-cancelled')throw TaskCancelled();
    if(['workspace-root','workspace-path','workspace-escape','workspace-protected','search-empty'].contains(code)||
        (code.startsWith('file-')&&code!='file-verification'))throw FormatException(code);
    if(code=='permission-denied')throw const FileSystemException('permission-denied','',OSError('Permission denied',13));
    if(['workspace-missing','workspace-link','workspace-changed','workspace-io','file-verification'].contains(code))throw FileSystemException(code);
    throw error;
  }
  Future<String> resolve(String relative,{bool creating=false})async{
    try{return await RustCore.call({'op':'workspace.resolve',...capability,'path':relative,'creating':creating}) as String;}
    on CoreException catch(error){raise(error);}
  }
  Future<Map<String,dynamic>> view(String relative,{bool text=true}) async {
    try{return Map<String,dynamic>.from(await RustCore.call({'op':'workspace.view',...capability,'path':relative,'text':text}) as Map);}
    on CoreException catch(error){raise(error);}
  }
  static Uint8List viewBytes(Map<String,dynamic> result)=>base64Decode(result['bytes'] as String);
  Future<Map<String,dynamic>> execute(String operation,Map<String,dynamic> arguments,Cancellation token,{required String backups})async{
    token.check();String? id;var done=false;
    final unlisten=token.listen((){if(id!=null)RustCore.callSync({'op':'workspace.cancel','id':id});});
    try{
      final started=await RustCore.call({'op':'workspace.start',...capability,'operation':operation,'arguments':arguments,'backups':backups}) as Map;
      id=started['id'] as String;
      if(token.cancelled)RustCore.callSync({'op':'workspace.cancel','id':id});
      while(!done){
        final state=RustCore.callSync({'op':'workspace.poll','id':id}) as Map;done=state['done']==true;
        token.check();
        if(state['error'] is String)raise(CoreException(state['error'] as String));
        if(done)return Map<String,dynamic>.from(state['result'] as Map);
        await Future<void>.delayed(const Duration(milliseconds:10));
      }
      throw const CoreException('workspace-state');
    }on CoreException catch(error){raise(error);}
    finally{
      unlisten();
      if(id!=null){
        if(!done){
          RustCore.callSync({'op':'workspace.cancel','id':id});
          do{
            final state=RustCore.callSync({'op':'workspace.poll','id':id}) as Map;done=state['done']==true;
            if(!done)await Future<void>.delayed(const Duration(milliseconds:10));
          }while(!done);
        }
        RustCore.callSync({'op':'workspace.release','id':id});
      }
    }
  }
  Future<void> check(Cancellation token)async{token.check();await resolve('');token.check();}
}
