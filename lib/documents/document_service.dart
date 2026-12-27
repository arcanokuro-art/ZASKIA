import 'dart:convert';
import 'dart:io';
import '../core/rust_core.dart';
import 'package:flutter/services.dart';

class DocumentSource {
  const DocumentSource(this.id,this.name,this.location,this.text);
  final int id;final String name,location,text;
  Map<String,dynamic> toJson()=>{'id':id,'name':name,'location':location,'text':text};
  factory DocumentSource.fromJson(Map d)=>DocumentSource(d['id'] as int,d['name'] as String,d['location'] as String,d['text'] as String);
}
class DocumentService {
  static const channel=MethodChannel('com.zaskarstartup.zaskia/documents');
  static final _cache=<String,List<DocumentSource>>{};
  static final _fingerprints=<String,String>{};
  static const textExtensions={'txt','md','csv','json','dart','py','js','ts','html','css','log'};
  static Future<List<DocumentSource>> read(String path,{String? name})async{
    final file=File(path);final stat=await file.stat();
    if(stat.size>10*1024*1024)throw const FormatException('El documento supera 10 MB.');
    name??=file.uri.pathSegments.last;
    final fingerprint='${stat.size}:${stat.modified.microsecondsSinceEpoch}:$name';
    if(_fingerprints[path]==fingerprint)return _cache[path]!;
    final ext=name.split('.').last.toLowerCase();
    List<DocumentSource> result;
    if(ext=='pdf'){
      List<String> pages;
      if(Platform.isAndroid || Platform.isMacOS){pages=(await channel.invokeListMethod<String>('extractPdf',{'path':path}))??[];}
      else if(Platform.isWindows){
        final worker=Platform.environment['ZASKIA_PDF_WORKER'] ?? '${File(Platform.resolvedExecutable).parent.path}/zaskia-pdf.exe';
        try {
          pages=(await RustCore.call({'op':'documents.pdf','worker':worker,'path':path}) as List).cast<String>();
        } on CoreException catch (_) {
          throw const FormatException('No se pudo leer el PDF. Puede estar protegido o dañado.');
        }
      }
      else if(Platform.isLinux){
        final process=await Process.run('pdftotext',['-f','1','-l','100','-layout','-enc','UTF-8',path,'-']).timeout(const Duration(seconds:30));
        if(process.exitCode!=0)throw const FormatException('No se pudo leer el PDF. Puede estar protegido o dañado.');
        pages=(process.stdout as String).split('\f');
      }else{throw const FormatException('La lectura PDF aún no está disponible en este sistema.');}
      result=_sources(await RustCore.call({'op':'documents.chunk','name':name,'pages':pages.take(100).toList()}));
    }else if(textExtensions.contains(ext)){
      final text=utf8.decode(await file.readAsBytes(),allowMalformed:true);
      if(text.length>1000000)throw const FormatException('Demasiado texto. Divide el documento.');
      result=_sources(await RustCore.call({'op':'documents.chunk','name':name,'text':text}));
    }else{throw const FormatException('Formato no compatible. Usa PDF, TXT, Markdown, CSV o JSON.');}
    if(result.isEmpty)throw const FormatException('No se encontró texto. Los PDF escaneados necesitan OCR, aún no incluido.');
    if(_cache.length>=3){final first=_cache.keys.first;_cache.remove(first);_fingerprints.remove(first);}
    _cache[path]=result;_fingerprints[path]=fingerprint;return result;
  }
  static List<DocumentSource> _sources(dynamic data)=>(data as List).map((s)=>DocumentSource.fromJson(s as Map)).toList();
  static Set<String> words(String text)=>(RustCore.callSync({'op':'documents.words','text':text}) as List).cast<String>().toSet();
  static Map<String,dynamic> _query(String question,List<DocumentSource> chunks,int budget,int limit)=>{
    'op':'documents.retrieve','question':question,'sources':chunks.map((s)=>s.toJson()).toList(),'budget':budget,'limit':limit};
  static List<DocumentSource> retrieve(String question,List<DocumentSource> chunks,{int budget=3000,int limit=4})=>
    budget<=0||limit<=0?[]:_sources(RustCore.callSync(_query(question,chunks,budget,limit)));
  static Future<List<DocumentSource>> retrieveAsync(String question,List<DocumentSource> chunks,{int budget=3000,int limit=4})async=>
    budget<=0||limit<=0?[]:_sources(await RustCore.call(_query(question,chunks,budget,limit)));
  static String context(List<DocumentSource> sources)=>sources.map((s)=>'[${s.id}] ${s.name} · ${s.location}\n${s.text}').join('\n\n');
  static List<DocumentSource> cited(String answer,List<DocumentSource> sources){
    final ids=RegExp(r'\[(\d+)\]').allMatches(answer).map((m)=>int.parse(m[1]!)).toSet();return sources.where((s)=>ids.contains(s.id)).toList();
  }
}
