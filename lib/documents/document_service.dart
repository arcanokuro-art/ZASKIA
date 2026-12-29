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
  static const textExtensions={'txt','md','csv','json','dart','py','js','ts','html','css','log'};
  static Future<List<DocumentSource>> read(String path,{String? name}) async {
    final request=<String,dynamic>{'path':path,if(name!=null)'name':name};
    try {
      final probe=await RustCore.call({'op':'documentFiles.inspect',...request}) as Map;
      if(probe['cached'] is List)return _sources(probe['cached']);
      if(probe['pdf']==true && (Platform.isAndroid || Platform.isMacOS)) {
        final pages=await channel.invokeListMethod<String>('extractPdf',{'path':path})??<String>[];
        return _sources(await RustCore.call({'op':'documentFiles.complete',...request,
          'stamp':probe['stamp'],'pages':pages}));
      }
      return _sources(await RustCore.call({'op':'documentFiles.read',...request,
        'system':Platform.operatingSystem,
        if(Platform.isWindows)'worker':Platform.environment['ZASKIA_PDF_WORKER']??'${File(Platform.resolvedExecutable).parent.path}/zaskia-pdf.exe'}));
    } on CoreException catch(error) {
      throw FormatException(switch(error.code){
        'document_file_limit'=>'El documento supera 10 MB.',
        'document_text_limit'=>'Demasiado texto. Divide el documento.',
        'document_extension'=>'Formato no compatible. Usa PDF, TXT, Markdown, CSV o JSON.',
        'document_empty'=>'No se encontró texto. Los PDF escaneados necesitan OCR, aún no incluido.',
        'document_platform_required'=>'La lectura PDF aún no está disponible en este sistema.',
        _=>'No se pudo leer el documento. Puede estar protegido, dañado o haber cambiado.',
      });
    }
  }
  static List<DocumentSource> _sources(dynamic data)=>(data as List).map((s)=>DocumentSource.fromJson(s as Map)).toList();
  static Set<String> words(String text)=>(RustCore.callSync({'op':'documents.words','text':text}) as List).cast<String>().toSet();
  static Map<String,dynamic> _query(String question,List<DocumentSource> chunks,int budget,int limit)=>{
    'op':'documents.retrieve','question':question,'sources':chunks.map((s)=>s.toJson()).toList(),'budget':budget,'limit':limit};
  static List<DocumentSource> retrieve(String question,List<DocumentSource> chunks,{int budget=3000,int limit=4})=>
    budget<=0||limit<=0?[]:_sources(RustCore.callSync(_query(question,chunks,budget,limit)));
  static Future<List<DocumentSource>> retrieveAsync(String question,List<DocumentSource> chunks,{int budget=3000,int limit=4})async=>
    budget<=0||limit<=0?[]:_sources(await RustCore.call(_query(question,chunks,budget,limit)));
  static String context(List<DocumentSource> sources)=>RustCore.callSync({
    'op':'documents.context','sources':sources.map((s)=>s.toJson()).toList()}) as String;
  static List<DocumentSource> cited(String answer,List<DocumentSource> sources)=>_sources(RustCore.callSync({
    'op':'documents.cited','answer':answer,'sources':sources.map((s)=>s.toJson()).toList()}));
}
