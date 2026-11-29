import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/documents/document_service.dart';
void main(){
  test('text retrieval preserves line locations, limits prompt, and excludes fabricated citations',()async{
    final root=await Directory.systemTemp.createTemp('zaskia-docs');
    try{
      final f=await File('${root.path}/manual.txt').writeAsString('${List.filled(20,'Matemáticas y álgebra.').join('\n')}\nLa capital de Francia es París.');
      final chunks=await DocumentService.read(f.path);
      final sources=DocumentService.retrieve('¿Cuál es la capital de Francia?',chunks,budget:1000);
      final stored=await File('${root.path}/content').writeAsString('La capital de Francia es París.');
      expect((await DocumentService.read(stored.path,name:'archivo.txt')).single.name,'archivo.txt');
      expect(sources.single.location,'Líneas 21–21');expect(sources.single.text,contains('París'));
      expect(DocumentService.context(sources),contains('[1] manual.txt'));
      expect(DocumentService.cited('París [1]. Referencia falsa [88].',sources).map((s)=>s.id),[1]);
      expect(DocumentService.retrieve('pingüinos antárticos',chunks),isEmpty);
      await f.writeAsString('La capital de Italia es Roma.');
      expect((await DocumentService.read(f.path)).single.text,contains('Roma'));
      await expectLater(DocumentService.read((await File('${root.path}/empty.txt').writeAsString('')).path),throwsFormatException);
    }finally{await root.delete(recursive:true);}
  });
  test('a long source is truncated to the context budget and never used without a match',(){
    final chunk=DocumentSource(0,'manual','Página 4','capital ${List.filled(1000,'x').join()}');
    expect(DocumentService.retrieve('capital',[chunk],budget:300).single.text.length,300);
    expect(DocumentService.retrieve('nada',[chunk]),isEmpty);
  });
}
