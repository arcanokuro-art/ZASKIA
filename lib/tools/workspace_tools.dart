import 'dart:io';
import '../documents/document_service.dart';
import '../security/workspace_access.dart';
import 'tool_registry.dart';

class WorkspaceTools {
  WorkspaceTools(this.access, this.backups);
  final WorkspaceAccess access;
  final Directory backups;
  static Map<String,dynamic> string([int max=2048])=>{'type':'string','maxLength':max};
  static Map<String,dynamic> object(Map<String,dynamic> props,List<String> required)=>
    {'type':'object','properties':props,'required':required,'additionalProperties':false};
  void register(ToolRegistry registry) {
    registry.register(ToolSpec('files.list','List directory. Paths are relative to workspace.',
      object({'path':string()},[]),ToolRisk.read), (args,token)async{
      return access.execute('files.list',args,token,backups:backups.path);
    });
    registry.register(ToolSpec('files.read','Read text, returning sha256 for safe overwrite.',
      object({'path':string(),'offset':{'type':'integer','minimum':0,'maximum':1000000}},['path']),ToolRisk.read), (args,token)async{
      return access.execute('files.read',args,token,backups:backups.path);
    });
    registry.register(ToolSpec('files.write','Create/replace UTF-8 file. Existing files require expectedSha256 from read.',
      object({'path':string(),'content':string(32768),'expectedSha256':{...string(64),'description':'Only for replacing an existing file, using its exact files.read sha256. Omit for a new file. Never invent a hash.'}},['path','content']),ToolRisk.write), (args,token)async{
      return access.execute('files.write',args,token,backups:backups.path);
    });
    registry.register(ToolSpec('files.mkdir','Create one directory; parent must exist.',
      object({'path':string()},['path']),ToolRisk.write), (args,token)async{
      return access.execute('files.mkdir',args,token,backups:backups.path);
    });
    registry.register(ToolSpec('files.search','Bounded literal text search; returns actual file and line excerpts.',
      object({'query':string(200)},['query']),ToolRisk.read), (args,token)async{
      return access.execute('files.search',args,token,backups:backups.path);
    });
    registry.register(ToolSpec('documents.read','Extract PDF/text fragments with source locations. No OCR.',
      object({'path':string(),'query':string(1000)},['path','query']),ToolRisk.read), (args,token)async{
      final path=await access.resolve(args['path'] as String);
      final chunks=await DocumentService.read(path);token.check();
      final sources=await DocumentService.retrieveAsync(args['query'] as String,chunks,budget:3000);
      return {'sources':sources.map((s)=>s.toJson()).toList(),'partial':true};
    });
  }
}
