import 'dart:convert';
import 'dart:io';
import 'dart:math';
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
    final result=<DocumentSource>[];
    if(ext=='pdf'){
      List<String> pages;
      if(Platform.isAndroid){pages=(await channel.invokeListMethod<String>('extractPdf',{'path':path}))??[];}
      else if(Platform.isLinux){
        final process=await Process.run('pdftotext',['-f','1','-l','100','-layout','-enc','UTF-8',path,'-']).timeout(const Duration(seconds:30));
        if(process.exitCode!=0)throw const FormatException('No se pudo leer el PDF. Puede estar protegido o dañado.');
        pages=(process.stdout as String).split('\f');
      }else{throw const FormatException('La lectura PDF aún no está disponible en este sistema.');}
      var total=0;
      for(var page=0;page<pages.length&&page<100;page++){
        total+=pages[page].length;if(total>1000000)throw const FormatException('Demasiado texto. Divide el documento.');
        _chunks(pages[page],'Página ${page+1}',name,result);
      }
    }else if(textExtensions.contains(ext)){
      final text=utf8.decode(await file.readAsBytes(),allowMalformed:true);
      if(text.length>1000000)throw const FormatException('Demasiado texto. Divide el documento.');
      final lines=text.split('\n');
      for(var start=0;start<lines.length;start+=20){final end=min(start+20,lines.length);
        _chunks(lines.sublist(start,end).join('\n'),'Líneas ${start+1}–$end',name,result);}
    }else{throw const FormatException('Formato no compatible. Usa PDF, TXT, Markdown, CSV o JSON.');}
    if(result.isEmpty)throw const FormatException('No se encontró texto. Los PDF escaneados necesitan OCR, aún no incluido.');
    if(_cache.length>=3){final first=_cache.keys.first;_cache.remove(first);_fingerprints.remove(first);}
    _cache[path]=result;_fingerprints[path]=fingerprint;return result;
  }
  static void _chunks(String text,String location,String name,List<DocumentSource> result){
    for(var start=0;start<text.length;start+=1000){final part=text.substring(start,min(start+1200,text.length)).trim();if(part.isNotEmpty)result.add(DocumentSource(0,name,location,part));}
  }
  static Set<String> words(String text)=>RegExp(r'[a-záéíóúüñ0-9]{3,}',caseSensitive:false).allMatches(text.toLowerCase()).map((m)=>m[0]!).where((w)=>!const {'que','para','con','los','las','del','una','por','como','qué','este','esta','the','and','how','documento','archivo'}.contains(w)).toSet();
  static List<DocumentSource> retrieve(String question,List<DocumentSource> chunks,{int budget=3000,int limit=4}){
    if(budget<=0||limit<=0)return [];
    if(RegExp(r'\b(resume|resumen|resumir|summari[sz]e|summary)\b',caseSensitive:false).hasMatch(question)&&chunks.isNotEmpty){
      final count=min(limit,chunks.length),perChunk=max(1,budget~/min(limit,chunks.length));
      return [for(var i=0;i<count;i++)DocumentSource(i+1,chunks[i*chunks.length~/count].name,chunks[i*chunks.length~/count].location,
        chunks[i*chunks.length~/count].text.substring(0,min(perChunk,chunks[i*chunks.length~/count].text.length)))];
    }
    final terms=words(question);if(terms.isEmpty)return [];
    final scores=[for(final chunk in chunks)(chunk,words(chunk.text).intersection(terms).length)];
    scores.sort((a,b)=>b.$2.compareTo(a.$2));final result=<DocumentSource>[];var used=0;
    for(final item in scores){if(item.$2==0||result.length>=limit)break;final size=item.$1.text.length;
      if(used+size>budget){if(result.isNotEmpty)continue;result.add(DocumentSource(1,item.$1.name,item.$1.location,item.$1.text.substring(0,budget)));break;}used+=size;result.add(DocumentSource(result.length+1,item.$1.name,item.$1.location,item.$1.text));}
    return result;
  }
  static String context(List<DocumentSource> sources)=>sources.map((s)=>'[${s.id}] ${s.name} · ${s.location}\n${s.text}').join('\n\n');
  static List<DocumentSource> cited(String answer,List<DocumentSource> sources){
    final ids=RegExp(r'\[(\d+)\]').allMatches(answer).map((m)=>int.parse(m[1]!)).toSet();return sources.where((s)=>ids.contains(s.id)).toList();
  }
}
