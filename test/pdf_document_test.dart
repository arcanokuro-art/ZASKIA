import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/documents/document_service.dart';
void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Desktop PDF extraction keeps the actual page containing the cited text',()async{
    if(!Platform.isLinux && !Platform.isWindows)return;
    if(Platform.isWindows)expect(Platform.environment['ZASKIA_PDF_WORKER'],isNotEmpty);
    if(Platform.isLinux){final available=await Process.run('sh',['-c','command -v pdftotext']);expect(available.exitCode,0,reason:'Real PDF extraction requires pdftotext');}
    final dir=await Directory.systemTemp.createTemp('zaskia-pdf');
    try{
      const stream='BT /F1 14 Tf 40 700 Td (La capital de Francia es Paris.) Tj ET\n';
      final objects=[
        '<< /Type /Catalog /Pages 2 0 R >>',
        '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
        '<< /Length ${stream.length} >>\nstream\n${stream}endstream',
      ];
      var text='%PDF-1.4\n';final offsets=<int>[];
      for(var i=0;i<objects.length;i++){offsets.add(text.length);text+='${i+1} 0 obj\n${objects[i]}\nendobj\n';}
      final xref=text.length;text+='xref\n0 6\n0000000000 65535 f \n';
      for(final offset in offsets){text+='${offset.toString().padLeft(10,'0')} 00000 n \n';}
      text+='trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n$xref\n%%EOF';
      final f=await File('${dir.path}/sample.pdf').writeAsString(text);
      final sources=DocumentService.retrieve('Francia capital',await DocumentService.read(f.path));
      expect(sources.single.location,'Página 1');expect(sources.single.text,contains('Paris'));
    }finally{await dir.delete(recursive:true);}
  });
}
