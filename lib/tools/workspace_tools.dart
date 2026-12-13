import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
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
  String digest(List<int> bytes)=>sha256.convert(bytes).toString();
  void register(ToolRegistry registry) {
    registry.register(ToolSpec('files.list','List directory. Paths are relative to workspace.',
      object({'path':string()},[]),ToolRisk.read), (args,token)async{
      final path=await access.resolve(args['path'] as String? ?? '');
      final entries=<Map<String,dynamic>>[];var truncated=false;
      await for(final e in Directory(path).list(followLinks:false)){
        token.check();if(entries.length>=100){truncated=true;break;}
        if(e is Link||p.basename(e.path)=='.git')continue;
        entries.add({'path':p.relative(e.path,from:access.root),'kind':e is Directory?'directory':'file'});
      }
      entries.sort((a,b)=>(a['path'] as String).compareTo(b['path'] as String));
      return {'entries':entries,'truncated':truncated};
    });
    registry.register(ToolSpec('files.read','Read text, returning sha256 for safe overwrite.',
      object({'path':string(),'offset':{'type':'integer','minimum':0,'maximum':1000000}},['path']),ToolRisk.read), (args,token)async{
      final path=await access.resolve(args['path'] as String);
      final file=File(path);if(await file.length()>65536)throw const FormatException('file-too-large');
      final bytes=await file.readAsBytes();token.check();
      final text=utf8.decode(bytes,allowMalformed:true);final start=min(args['offset'] as int? ?? 0,text.length);
      final end=min(start+4000,text.length);
      return {'sha256':digest(bytes),'path':args['path'],'totalChars':text.length,'nextOffset':end<text.length?end:null,'text':text.substring(start,end)};
    });
    registry.register(ToolSpec('files.write','Create/replace UTF-8 file. Existing files require expectedSha256 from read.',
      object({'path':string(),'content':string(32768),'expectedSha256':{...string(64),'description':'Only for replacing an existing file, using its exact files.read sha256. Omit for a new file. Never invent a hash.'}},['path','content']),ToolRisk.write), (args,token)async{
      final relative=args['path'] as String;
      var path=await access.resolve(relative,creating:true);
      final target=File(path);final bytes=utf8.encode(args['content'] as String);
      if(bytes.length>65536)throw const FormatException('file-too-large');
      final exists=await target.exists();String? before;
      if(exists){
        if(await target.length()>65536)throw const FormatException('file-too-large');
        final original=await target.readAsBytes();before=digest(original);
        if(args['expectedSha256']!=before)throw const FormatException('file-conflict-read-first');
        await backups.create(recursive:true);
        await File('${backups.path}/$before').writeAsBytes(original,flush:true);
      }else if(args['expectedSha256']!=null){throw const FormatException('file-create-omit-hash');}
      final scratch=await target.parent.createTemp('.zaskia-tmp-');
      try {
        final temporary=await File('${scratch.path}/content').writeAsBytes(bytes,flush:true);
        await access.check(token);path=await access.resolve(relative,creating:true);
        final now=File(path);
        if(exists?(!await now.exists()||digest(await now.readAsBytes())!=before):await now.exists())throw const FormatException('file-conflict');
        token.check();await temporary.rename(path);
        final after=digest(await File(path).readAsBytes());
        if(after!=digest(bytes))throw const FileSystemException('file-verification');
        return {'verified':true,'path':relative,'bytes':bytes.length,'sha256':after,if(before!=null)'backup':before};
      }finally{if(await scratch.exists())await scratch.delete(recursive:true);}
    });
    registry.register(ToolSpec('files.mkdir','Create one directory; parent must exist.',
      object({'path':string()},['path']),ToolRisk.write), (args,token)async{
      final path=await access.resolve(args['path'] as String,creating:true);
      await access.check(token);await Directory(path).create();
      return {'path':args['path'],'verified':await Directory(path).exists()};
    });
    registry.register(ToolSpec('files.search','Bounded literal text search; returns actual file and line excerpts.',
      object({'query':string(200)},['query']),ToolRisk.read), (args,token)async{
      final query=args['query'] as String;if(query.isEmpty)throw const FormatException('search-empty');
      final matches=<Map<String,dynamic>>[];var scanned=0;
      final folders=<String>[''];
      while(folders.isNotEmpty&&scanned<200&&matches.length<40){
        final relative=folders.removeAt(0);final dir=Directory(await access.resolve(relative));
        await for(final entity in dir.list(followLinks:false)){
          token.check();final rel=p.relative(entity.path,from:access.root);
          if(p.split(rel).any((x)=>x.startsWith('.')))continue;
          if(entity is Directory&&p.split(rel).length<4){if(folders.length<100)folders.add(rel);continue;}
          if(entity is! File||scanned>=200)continue;scanned++;
          if(await entity.length()>65536)continue;
          final lines=utf8.decode(await File(await access.resolve(rel)).readAsBytes(),allowMalformed:true).split('\n');
          for(var n=0;n<lines.length&&matches.length<40;n++){
            if(lines[n].toLowerCase().contains(query.toLowerCase()))matches.add({'path':rel,'line':n+1,'text':lines[n].substring(0,min(lines[n].length,200))});
          }
          if(matches.length>=40)break;
        }
      }
      return {'matches':matches,'scanned':scanned,'bounded':true};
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
