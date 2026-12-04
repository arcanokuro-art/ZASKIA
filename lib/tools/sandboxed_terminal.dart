import '../core/cancellation.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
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
  Future<List<String>> arguments(String command,List<String> args)async{
    final binds=<String>[];
    for(final root in ['/usr','/bin','/lib','/lib64']){
      if(await Directory(root).exists())binds.addAll(['--ro-bind',root,root]);
    }
    return ['--die-with-parent','--new-session','--unshare-all',...binds,
      '--proc','/proc','--dev','/dev','--tmpfs','/tmp','--bind',access.root,'/work','--chdir','/work',
      '--clearenv','--setenv','PATH','/usr/bin:/bin','--setenv','HOME','/tmp','--setenv','LANG','C.UTF-8',
      '--',command,...args];
  }
  Future<bool> probe({Cancellation? cancellation})async{
    if(!Platform.isLinux||!await File(executable).exists()||!await File('/usr/bin/prlimit').exists())return false;
    final token=cancellation??Cancellation();Process? process;Timer? timer;void Function()? unlisten;
    try{
      token.check();
      process=await Process.start(executable,await arguments('/usr/bin/true',[]),includeParentEnvironment:false,environment:{'PATH':'/usr/bin:/bin'});
      final running=process;
      unawaited(running.stdout.drain<void>());unawaited(running.stderr.drain<void>());
      unlisten=token.listen(()=>running.kill(ProcessSignal.sigkill));
      timer=Timer(const Duration(seconds:5),()=>running.kill(ProcessSignal.sigkill));
      final code=await running.exitCode;
      return _available=!token.cancelled&&code==0;
    }catch(_){return false;}
    finally{timer?.cancel();unlisten?.call();process?.kill(ProcessSignal.sigkill);}
  }
  void register(ToolRegistry registry){
    if(!_available)throw StateError('sandbox-unavailable');
    registry.register(ToolSpec('terminal.run','Run a Linux program in an isolated workspace, WITHOUT NETWORK. All effects require approval.',
      WorkspaceTools.object({'program':WorkspaceTools.string(256),'arguments':{'type':'array','maxItems':40,'items':WorkspaceTools.string(2048)}},['program','arguments']),
      ToolRisk.process,platforms:const ['linux'],timeout:const Duration(seconds:65)),(args,token)async{
      await access.check(token);
      final command=args['program'] as String;
      if(!command.startsWith('/usr/bin/')&&!command.startsWith('/bin/'))throw const FormatException('sandbox-command');
      final process=await Process.start('/usr/bin/prlimit',['--as=1073741824','--nproc=64','--fsize=33554432','--cpu=30','--',executable,...await arguments(command,(args['arguments'] as List).cast<String>())],
        includeParentEnvironment:false,environment:{'PATH':'/usr/bin:/bin'});
      var count=0,limited=false;
      final output=StringBuffer(),errors=StringBuffer();
      void collect(List<int> bytes,StringBuffer sink){
        count+=bytes.length;
        if(count>32768){limited=true;process.kill(ProcessSignal.sigkill);return;}
        sink.write(utf8.decode(bytes,allowMalformed:true));
      }
      final outDone=Completer<void>(),errDone=Completer<void>();
      final stdout=process.stdout.listen((bytes)=>collect(bytes,output),onDone:outDone.complete,onError:(Object e){if(!outDone.isCompleted)outDone.complete();});
      final stderr=process.stderr.listen((bytes)=>collect(bytes,errors),onDone:errDone.complete,onError:(Object e){if(!errDone.isCompleted)errDone.complete();});
      final cancel=token.listen(()=>process.kill(ProcessSignal.sigkill));
      final timer=Timer(const Duration(seconds:60),(){limited=true;process.kill(ProcessSignal.sigkill);});
      try{
        final code=await process.exitCode;
        await outDone.future;await errDone.future;token.check();
        return {'exitCode':code,'stdout':output.toString(),'stderr':errors.toString(),'limited':limited,
          'sandbox':'bubblewrap','network':false,'cwd':'/work'};
      }finally{timer.cancel();cancel();await stdout.cancel();await stderr.cancel();process.kill(ProcessSignal.sigkill);}
    });
  }
}
